"""
AI service security middleware.

Implements:
1. Internal service authentication — validates the X-Internal-Token header
   using HMAC-SHA256 with a shared secret injected via environment variable.
   This prevents direct public access to the AI service (defence-in-depth
   since the service should also be in a private subnet).

2. Request size limiting — rejects bodies > 512 KB. Clinical context payloads
   are never large; oversized requests indicate abuse.

3. PHI guard — scans incoming request payloads for patterns matching common
   PHI identifiers (SSN, DOB, full name patterns). Rejects if detected and
   logs a security event. This is a best-effort heuristic — the Phoenix
   backend is responsible for stripping PHI before calling the AI service.

4. Structured request logging — attaches a request ID to every response
   for correlation with the Phoenix backend logs.
"""

import hashlib
import hmac
import json
import re
import time
from typing import Callable

import structlog
from fastapi import Request, Response
from starlette.middleware.base import BaseHTTPMiddleware
from starlette.responses import JSONResponse

logger = structlog.get_logger(__name__)

# PHI heuristic patterns — minimal set to catch accidental PHI leakage
_SSN_PATTERN = re.compile(r"\b\d{3}-\d{2}-\d{4}\b")
_DOB_PATTERN = re.compile(r"\b(19|20)\d{2}[-/](0[1-9]|1[0-2])[-/](0[1-9]|[12]\d|3[01])\b")

# Maximum request body size: 512 KB
_MAX_BODY_BYTES = 512 * 1024


class InternalAuthMiddleware(BaseHTTPMiddleware):
    """
    Validates X-Internal-Token header on all non-health requests.

    The token is the HMAC-SHA256 of the request timestamp (minute-rounded,
    as a string) keyed with INTERNAL_SERVICE_SECRET. This provides a
    time-bounded credential without requiring a key exchange protocol.

    Token format: "<unix_minute>.<hmac_hex>"
    Valid window: ±2 minutes (to allow for clock skew between ECS tasks).
    """

    def __init__(self, app, secret: str):
        super().__init__(app)
        self._secret = secret.encode()

    async def dispatch(self, request: Request, call_next: Callable) -> Response:
        # Health check endpoint is always public
        if request.url.path == "/health":
            return await call_next(request)

        token_header = request.headers.get("x-internal-token")
        if not token_header or not self._validate_token(token_header):
            logger.warning(
                "ai_service.auth.rejected",
                path=request.url.path,
                ip=request.client.host if request.client else "unknown",
            )
            return JSONResponse(
                status_code=401,
                content={
                    "errors": [{"code": "UNAUTHORIZED", "message": "Invalid or missing internal service token."}]
                },
            )

        return await call_next(request)

    def _validate_token(self, token: str) -> bool:
        try:
            minute_str, provided_mac = token.split(".", 1)
            token_minute = int(minute_str)
        except (ValueError, AttributeError):
            return False

        current_minute = int(time.time()) // 60

        # Allow ±2 minute window
        for candidate_minute in range(current_minute - 2, current_minute + 3):
            expected_mac = hmac.new(
                self._secret,
                str(candidate_minute).encode(),
                hashlib.sha256,
            ).hexdigest()

            if hmac.compare_digest(expected_mac, provided_mac) and candidate_minute == token_minute:
                return True

        return False


class RequestSizeLimitMiddleware(BaseHTTPMiddleware):
    """Rejects requests with Content-Length > _MAX_BODY_BYTES."""

    async def dispatch(self, request: Request, call_next: Callable) -> Response:
        content_length = request.headers.get("content-length")
        if content_length and int(content_length) > _MAX_BODY_BYTES:
            return JSONResponse(
                status_code=413,
                content={
                    "errors": [{
                        "code": "PAYLOAD_TOO_LARGE",
                        "message": f"Request body exceeds {_MAX_BODY_BYTES // 1024} KB limit."
                    }]
                },
            )
        return await call_next(request)


class PHIGuardMiddleware(BaseHTTPMiddleware):
    """
    Best-effort PHI pattern scanner on incoming POST/PUT request bodies.
    Rejects and logs if common PHI identifiers (SSN, DOB) are detected.
    """

    async def dispatch(self, request: Request, call_next: Callable) -> Response:
        if request.method in ("POST", "PUT", "PATCH"):
            body_bytes = await request.body()

            if body_bytes:
                body_str = body_bytes.decode("utf-8", errors="replace")
                phi_detected = []

                if _SSN_PATTERN.search(body_str):
                    phi_detected.append("ssn_pattern")
                if _DOB_PATTERN.search(body_str):
                    phi_detected.append("dob_pattern")

                if phi_detected:
                    logger.error(
                        "ai_service.phi_guard.detected",
                        path=request.url.path,
                        phi_patterns=phi_detected,
                        ip=request.client.host if request.client else "unknown",
                    )
                    return JSONResponse(
                        status_code=400,
                        content={
                            "errors": [{
                                "code": "PHI_DETECTED",
                                "message": "Request payload contains potential PHI. Strip identifiers before calling the AI service."
                            }]
                        },
                    )

        return await call_next(request)


class RequestLoggingMiddleware(BaseHTTPMiddleware):
    """Structured request/response logging with timing."""

    async def dispatch(self, request: Request, call_next: Callable) -> Response:
        start = time.monotonic()
        request_id = request.headers.get("x-request-id", "")

        response = await call_next(request)

        duration_ms = round((time.monotonic() - start) * 1000, 2)

        logger.info(
            "ai_service.request",
            method=request.method,
            path=request.url.path,
            status=response.status_code,
            duration_ms=duration_ms,
            request_id=request_id,
        )

        response.headers["x-request-id"] = request_id
        response.headers["x-duration-ms"] = str(duration_ms)

        return response
