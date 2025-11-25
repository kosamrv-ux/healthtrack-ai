"""
Triage endpoint — receives clinical context and returns an AI summary.

Input: anonymized vitals history + medication list (no PHI identifiers)
Output: structured triage summary with urgency level and key observations

IMPORTANT: This service outputs *suggestions*, not clinical decisions.
All output must be reviewed by a licensed clinician.
"""

from datetime import datetime
from typing import Any

import structlog
from fastapi import APIRouter, HTTPException, Depends
from pydantic import BaseModel, Field

from app.config import settings
from app.dependencies import get_model_manager, ModelManager

logger = structlog.get_logger(__name__)

router = APIRouter(tags=["triage"])


# ---------------------------------------------------------------------------
# Request / response models
# ---------------------------------------------------------------------------

class VitalDataPoint(BaseModel):
    heart_rate_bpm: int | None = None
    spo2_pct: float | None = None
    systolic_bp_mmhg: int | None = None
    diastolic_bp_mmhg: int | None = None
    respiratory_rate_rpm: int | None = None
    temperature_celsius: float | None = None
    glucose_mgdl: int | None = None
    recorded_at: datetime


class MedicationContext(BaseModel):
    drug_name: str
    dosage_amount: float
    dosage_unit: str
    frequency: str


class TriageRequest(BaseModel):
    """
    Anonymized clinical context sent from Phoenix.
    No patient name, DOB, or SSN — only measurements and medications.
    """

    vitals: list[VitalDataPoint] = Field(
        default_factory=list,
        max_length=settings.max_vitals_history,
        description="Recent vitals readings, newest first",
    )
    medications: list[MedicationContext] = Field(
        default_factory=list,
        max_length=settings.max_medication_count,
    )
    observation_window_hours: int = Field(default=48, ge=1, le=168)


class TriageObservation(BaseModel):
    vital_sign: str
    observation: str
    is_concerning: bool


class TriageResponse(BaseModel):
    urgency_level: str  # "routine" | "urgent" | "emergent" | "critical"
    summary: str
    key_observations: list[TriageObservation]
    model_version: str
    generated_at: datetime
    disclaimer: str = (
        "AI-generated triage suggestion. For clinical decision support only. "
        "Must be reviewed by a licensed clinician before any action is taken."
    )


# ---------------------------------------------------------------------------
# Endpoint
# ---------------------------------------------------------------------------

@router.post("/{patient_id}", response_model=TriageResponse)
async def get_triage_summary(
    patient_id: str,
    request: TriageRequest,
    model_manager: ModelManager = Depends(get_model_manager),
) -> TriageResponse:
    """
    Generate an AI triage summary for the given patient context.

    The patient_id is used only for logging and cache key generation.
    It is not used by the model — the model sees only the clinical measurements.
    """
    log = logger.bind(patient_id=patient_id)

    if not request.vitals:
        raise HTTPException(
            status_code=422,
            detail="At least one vitals reading is required for triage",
        )

    log.info(
        "triage.request",
        vitals_count=len(request.vitals),
        medications_count=len(request.medications),
        window_hours=request.observation_window_hours,
    )

    try:
        result = await model_manager.run_triage(
            vitals=request.vitals,
            medications=request.medications,
        )
        log.info("triage.complete", urgency=result["urgency_level"])
        return TriageResponse(**result)

    except Exception as exc:
        log.error("triage.failed", error=str(exc), exc_info=True)
        raise HTTPException(
            status_code=503,
            detail="Triage inference temporarily unavailable",
        ) from exc
