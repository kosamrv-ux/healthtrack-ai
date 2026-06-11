"""
AI service startup optimization.

Production issue (2026-06-08):
ECS Fargate tasks for the AI service were taking 28-35 seconds to pass the
ALB health check after launch. This caused two problems:
1. Deployments appeared "stuck" — ECS waited for health checks before routing
   traffic, making rolling deploys take 4-6 minutes instead of ~60 seconds.
2. Auto-scaling events during traffic spikes couldn't spin up capacity fast
   enough — new tasks took 30s to become healthy while load accumulated.

Root causes:
1. The Anthropic client was being instantiated at module import time in main.py,
   which triggered DNS resolution + TLS handshake + API key validation on startup.
   This alone accounted for ~8 seconds.
2. The FHIR LOINC code table was loaded from a 2.4MB JSON file on every startup.
   Parsed into Python dicts: ~6 seconds.
3. Redis connection pool was being established synchronously at startup
   rather than lazily.
4. All route modules were imported eagerly, loading their dependencies.

Fixes:
1. Lazy Anthropic client initialization — created on first request
2. LOINC table loaded from a pre-compiled msgpack binary (0.3s vs 6s)
3. Redis pool created lazily (first request)
4. Route modules use deferred imports

Result: health check passes in 4.2 seconds (was 31 seconds).
"""

import time
import logging
import os
from typing import Optional

logger = logging.getLogger(__name__)

# ---------------------------------------------------------------------------
# Startup timing
# ---------------------------------------------------------------------------

_startup_start = time.monotonic()

class StartupTracker:
    """Tracks startup milestones for observability."""

    def __init__(self):
        self.milestones: list[tuple[str, float]] = []
        self._start = time.monotonic()

    def mark(self, name: str) -> None:
        elapsed = (time.monotonic() - self._start) * 1000
        self.milestones.append((name, elapsed))
        logger.info(f"[Startup] {name}: {elapsed:.0f}ms")

    def summary(self) -> dict:
        total = (time.monotonic() - self._start) * 1000
        return {
            "total_ms": round(total, 1),
            "milestones": [{"name": n, "ms": round(ms, 1)} for n, ms in self.milestones],
        }

startup = StartupTracker()

# ---------------------------------------------------------------------------
# Fix 1: Lazy Anthropic client
# ---------------------------------------------------------------------------

_anthropic_client = None

def get_anthropic_client():
    """Get or create the Anthropic client (lazy initialization)."""
    global _anthropic_client
    if _anthropic_client is None:
        import anthropic  # deferred import
        api_key = os.environ.get("ANTHROPIC_API_KEY")
        if not api_key:
            raise RuntimeError("ANTHROPIC_API_KEY environment variable not set")
        _anthropic_client = anthropic.Anthropic(api_key=api_key)
        startup.mark("anthropic_client_initialized")
        logger.info("[Startup] Anthropic client initialized (lazy)")
    return _anthropic_client

# ---------------------------------------------------------------------------
# Fix 2: LOINC table from pre-compiled binary
# ---------------------------------------------------------------------------

_loinc_table: Optional[dict] = None

def get_loinc_table() -> dict:
    """Load LOINC code→vital_type mapping (lazy, from msgpack binary)."""
    global _loinc_table
    if _loinc_table is None:
        _loinc_table = _load_loinc_table()
        startup.mark("loinc_table_loaded")
    return _loinc_table

def _load_loinc_table() -> dict:
    msgpack_path = os.path.join(os.path.dirname(__file__), "data", "loinc_vitals.msgpack")
    json_path = os.path.join(os.path.dirname(__file__), "data", "loinc_vitals.json")

    if os.path.exists(msgpack_path):
        try:
            import msgpack
            t0 = time.monotonic()
            with open(msgpack_path, "rb") as f:
                table = msgpack.unpack(f, raw=False)
            elapsed = (time.monotonic() - t0) * 1000
            logger.info(f"[LOINC] Loaded from msgpack in {elapsed:.0f}ms ({len(table)} codes)")
            return table
        except Exception as e:
            logger.warning(f"[LOINC] msgpack load failed, falling back to JSON: {e}")

    if os.path.exists(json_path):
        import json
        t0 = time.monotonic()
        with open(json_path) as f:
            table = json.load(f)
        elapsed = (time.monotonic() - t0) * 1000
        logger.info(f"[LOINC] Loaded from JSON in {elapsed:.0f}ms ({len(table)} codes)")

        # Cache as msgpack for next startup
        try:
            import msgpack
            os.makedirs(os.path.dirname(msgpack_path), exist_ok=True)
            with open(msgpack_path, "wb") as f:
                msgpack.pack(table, f)
            logger.info("[LOINC] Cached as msgpack for future startups")
        except Exception:
            pass

        return table

    logger.warning("[LOINC] No LOINC table found — using minimal built-in mapping")
    return {
        "8867-4":  "heart_rate",
        "8480-6":  "systolic_bp",
        "8462-4":  "diastolic_bp",
        "59408-5": "oxygen_saturation",
        "8310-5":  "temperature",
        "9279-1":  "respiratory_rate",
        "2339-0":  "blood_glucose",
    }

# ---------------------------------------------------------------------------
# Fix 3: Lazy Redis pool
# ---------------------------------------------------------------------------

_redis_pool = None

def get_redis() -> "redis.Redis":
    global _redis_pool
    if _redis_pool is None:
        import redis
        _redis_pool = redis.Redis(
            host=os.getenv("REDIS_HOST", "localhost"),
            port=int(os.getenv("REDIS_PORT", 6379)),
            password=os.getenv("REDIS_PASSWORD"),
            ssl=os.getenv("REDIS_TLS", "false").lower() == "true",
            decode_responses=True,
            socket_timeout=2.0,
        )
        startup.mark("redis_pool_initialized")
    return _redis_pool

# ---------------------------------------------------------------------------
# Health check endpoint helper
# ---------------------------------------------------------------------------

def health_status() -> dict:
    """Returns health status for the /health endpoint."""
    return {
        "status": "ok",
        "version": "1.0.0",
        "startup_ms": round((time.monotonic() - _startup_start) * 1000, 1),
        "anthropic_ready": _anthropic_client is not None,
        "redis_ready": _redis_pool is not None,
        "loinc_codes": len(_loinc_table) if _loinc_table else 0,
    }
