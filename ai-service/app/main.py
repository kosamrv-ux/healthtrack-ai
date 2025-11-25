"""
HealthTrack AI — Clinical NLP Microservice

FastAPI application providing:
- /triage/{patient_id} — AI triage summary from recent vitals + medication context
- /health — health check endpoint
- /metrics — Prometheus metrics (internal only)

This service is stateless. It receives anonymized clinical context from Phoenix,
runs inference, and returns a structured triage summary. No PHI is stored here.
"""

import logging
from contextlib import asynccontextmanager

import structlog
from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse

from app.config import settings
from app.routers import triage, health
from app.dependencies import get_model_manager

logger = structlog.get_logger(__name__)


@asynccontextmanager
async def lifespan(app: FastAPI):
    """Application lifespan: warm up model on startup, cleanup on shutdown."""
    logger.info(
        "ai_service.starting",
        environment=settings.environment,
        model_path=settings.model_path,
    )

    # Warm up the model (loads weights into memory / GPU)
    model_manager = get_model_manager()
    await model_manager.initialize()

    logger.info("ai_service.ready", model_version=model_manager.model_version)

    yield

    logger.info("ai_service.shutting_down")
    await model_manager.cleanup()


app = FastAPI(
    title="HealthTrack AI — Clinical NLP Service",
    description="Triage suggestions and clinical summaries from patient vital context.",
    version="0.1.0",
    docs_url="/docs" if settings.environment == "development" else None,
    redoc_url=None,
    lifespan=lifespan,
)


# ---------------------------------------------------------------------------
# Global exception handler
# ---------------------------------------------------------------------------

@app.exception_handler(Exception)
async def global_exception_handler(request: Request, exc: Exception) -> JSONResponse:
    logger.error(
        "unhandled_exception",
        path=request.url.path,
        method=request.method,
        error=str(exc),
        exc_info=True,
    )
    return JSONResponse(
        status_code=500,
        content={
            "errors": [
                {
                    "code": "INTERNAL_ERROR",
                    "message": "An unexpected error occurred in the AI service.",
                }
            ]
        },
    )


# ---------------------------------------------------------------------------
# Routers
# ---------------------------------------------------------------------------

app.include_router(health.router)
app.include_router(triage.router, prefix="/triage")


# ---------------------------------------------------------------------------
# Entry point (development)
# ---------------------------------------------------------------------------

if __name__ == "__main__":
    import uvicorn

    uvicorn.run(
        "app.main:app",
        host="0.0.0.0",
        port=8000,
        reload=settings.environment == "development",
        log_level="debug" if settings.environment == "development" else "info",
    )
