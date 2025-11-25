"""Health check endpoint for ECS task health checks and ALB target groups."""

from datetime import datetime

from fastapi import APIRouter
from pydantic import BaseModel

from app.dependencies import get_model_manager

router = APIRouter(tags=["system"])


class HealthResponse(BaseModel):
    status: str
    model_loaded: bool
    model_version: str | None
    timestamp: datetime


@router.get("/health", response_model=HealthResponse)
async def health_check() -> HealthResponse:
    """
    Unauthenticated health check.
    Returns 200 if the service is ready to serve requests.
    Returns 503 if the model is not loaded.
    """
    model_manager = get_model_manager()

    return HealthResponse(
        status="healthy" if model_manager.is_ready else "degraded",
        model_loaded=model_manager.is_ready,
        model_version=model_manager.model_version if model_manager.is_ready else None,
        timestamp=datetime.utcnow(),
    )
