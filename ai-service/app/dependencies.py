"""
FastAPI dependency providers.

ModelManager is a singleton that loads the clinical NLP model once at startup
and provides inference methods. In development mode (no GPU/model available),
it falls back to a rule-based heuristic that produces plausible output.
"""

from __future__ import annotations

import asyncio
from datetime import datetime
from pathlib import Path
from typing import Any

import structlog

from app.config import settings

logger = structlog.get_logger(__name__)

# ---------------------------------------------------------------------------
# Model Manager
# ---------------------------------------------------------------------------


class ModelManager:
    """
    Manages the lifecycle of the clinical NLP model.

    In production: loads a fine-tuned BioBERT-based model from `model_path`.
    In development: uses a deterministic rule-based fallback when the model
    files are not present (useful for local dev without GPU/model weights).
    """

    def __init__(self) -> None:
        self._model = None
        self._tokenizer = None
        self._is_ready = False
        self._model_version: str | None = None
        self._use_fallback = False

    @property
    def is_ready(self) -> bool:
        return self._is_ready

    @property
    def model_version(self) -> str | None:
        return self._model_version

    async def initialize(self) -> None:
        """Load model weights asynchronously (runs in thread pool to avoid blocking)."""
        model_path = Path(settings.model_path)

        if not model_path.exists():
            logger.warning(
                "model.not_found",
                path=str(model_path),
                fallback="Using rule-based heuristic for development",
            )
            self._use_fallback = True
            self._is_ready = True
            self._model_version = "fallback-v0.1"
            return

        # Load in thread pool to avoid blocking the event loop
        loop = asyncio.get_event_loop()
        await loop.run_in_executor(None, self._load_model, model_path)

    def _load_model(self, model_path: Path) -> None:
        """Synchronous model loading — called from thread pool."""
        try:
            from transformers import AutoTokenizer, AutoModelForSequenceClassification
            import torch

            logger.info("model.loading", path=str(model_path))

            self._tokenizer = AutoTokenizer.from_pretrained(str(model_path))
            self._model = AutoModelForSequenceClassification.from_pretrained(
                str(model_path)
            )

            device = settings.model_device
            if device == "cuda" and not torch.cuda.is_available():
                logger.warning("model.cuda_unavailable", fallback="cpu")
                device = "cpu"

            self._model.to(device)
            self._model.eval()

            # Read version from model config
            import json
            config_path = model_path / "config.json"
            if config_path.exists():
                with open(config_path) as f:
                    config = json.load(f)
                    self._model_version = config.get("model_version", "unknown")
            else:
                self._model_version = "1.0.0"

            self._is_ready = True
            logger.info("model.loaded", version=self._model_version, device=device)

        except Exception as exc:
            logger.error("model.load_failed", error=str(exc), exc_info=True)
            # Fall back to heuristic rather than failing to start
            self._use_fallback = True
            self._is_ready = True
            self._model_version = "fallback-v0.1"

    async def run_triage(
        self,
        vitals: list[Any],
        medications: list[Any],
    ) -> dict[str, Any]:
        """
        Run triage inference on the provided clinical context.
        Returns a dict matching TriageResponse schema.
        """
        if self._use_fallback:
            return await self._run_heuristic_triage(vitals, medications)

        # Real model inference
        loop = asyncio.get_event_loop()
        return await loop.run_in_executor(
            None, self._run_model_inference, vitals, medications
        )

    async def _run_heuristic_triage(
        self,
        vitals: list[Any],
        medications: list[Any],
    ) -> dict[str, Any]:
        """
        Rule-based triage heuristic for development without model weights.
        Produces realistic-looking output based on simple threshold checks.
        """
        observations = []
        urgency_score = 0

        # Analyze the most recent reading
        if vitals:
            latest = vitals[0]

            # SpO2 check
            if latest.spo2_pct is not None:
                if latest.spo2_pct < 88:
                    observations.append({
                        "vital_sign": "spo2_pct",
                        "observation": f"Critical hypoxemia: SpO₂ {latest.spo2_pct:.1f}% (normal ≥95%)",
                        "is_concerning": True,
                    })
                    urgency_score += 3
                elif latest.spo2_pct < 92:
                    observations.append({
                        "vital_sign": "spo2_pct",
                        "observation": f"Significant hypoxemia: SpO₂ {latest.spo2_pct:.1f}%",
                        "is_concerning": True,
                    })
                    urgency_score += 2

            # Heart rate check
            if latest.heart_rate_bpm is not None:
                if latest.heart_rate_bpm > 130 or latest.heart_rate_bpm < 40:
                    observations.append({
                        "vital_sign": "heart_rate_bpm",
                        "observation": f"Significant cardiac dysrhythmia: HR {latest.heart_rate_bpm} bpm",
                        "is_concerning": True,
                    })
                    urgency_score += 2
                elif latest.heart_rate_bpm > 100:
                    observations.append({
                        "vital_sign": "heart_rate_bpm",
                        "observation": f"Tachycardia: HR {latest.heart_rate_bpm} bpm",
                        "is_concerning": True,
                    })
                    urgency_score += 1

            # Temperature check
            if latest.temperature_celsius is not None:
                if latest.temperature_celsius >= 39.0:
                    observations.append({
                        "vital_sign": "temperature_celsius",
                        "observation": f"Fever: {latest.temperature_celsius:.1f}°C",
                        "is_concerning": True,
                    })
                    urgency_score += 1

            # BP check
            if latest.systolic_bp_mmhg is not None:
                if latest.systolic_bp_mmhg < 90:
                    observations.append({
                        "vital_sign": "systolic_bp_mmhg",
                        "observation": f"Hypotension: systolic BP {latest.systolic_bp_mmhg} mmHg",
                        "is_concerning": True,
                    })
                    urgency_score += 2
                elif latest.systolic_bp_mmhg > 180:
                    observations.append({
                        "vital_sign": "systolic_bp_mmhg",
                        "observation": f"Hypertensive urgency: systolic BP {latest.systolic_bp_mmhg} mmHg",
                        "is_concerning": True,
                    })
                    urgency_score += 2

        if not observations:
            observations.append({
                "vital_sign": "overall",
                "observation": "Vital signs within acceptable ranges based on available data",
                "is_concerning": False,
            })

        urgency_level = (
            "critical" if urgency_score >= 5
            else "emergent" if urgency_score >= 3
            else "urgent" if urgency_score >= 1
            else "routine"
        )

        med_note = ""
        if medications:
            med_names = [m.drug_name for m in medications[:3]]
            med_note = f" Patient is on {', '.join(med_names)}"
            if len(medications) > 3:
                med_note += f" and {len(medications) - 3} other medication(s)"
            med_note += "."

        concerning = [o for o in observations if o["is_concerning"]]
        summary = (
            f"{'Multiple concerning findings' if len(concerning) > 1 else 'Concerning finding'}: "
            f"{'; '.join(o['observation'] for o in concerning[:2])}." + med_note
            if concerning
            else f"Patient vitals appear stable at time of assessment.{med_note}"
        )

        return {
            "urgency_level": urgency_level,
            "summary": summary,
            "key_observations": observations,
            "model_version": self._model_version,
            "generated_at": datetime.utcnow(),
        }

    def _run_model_inference(self, vitals: list[Any], medications: list[Any]) -> dict[str, Any]:
        """Real model inference — runs in thread pool."""
        # Serialize vitals to a clinical text representation
        # for the language model
        import torch

        vital_text = self._serialize_vitals_to_text(vitals, medications)

        inputs = self._tokenizer(
            vital_text,
            return_tensors="pt",
            truncation=True,
            max_length=settings.max_sequence_length,
        )

        with torch.no_grad():
            outputs = self._model(**inputs)
            logits = outputs.logits
            predicted_class = logits.argmax(dim=-1).item()

        urgency_map = {0: "routine", 1: "urgent", 2: "emergent", 3: "critical"}
        urgency_level = urgency_map.get(predicted_class, "routine")

        return {
            "urgency_level": urgency_level,
            "summary": f"Clinical assessment based on {len(vitals)} readings. Urgency: {urgency_level}.",
            "key_observations": [],
            "model_version": self._model_version,
            "generated_at": datetime.utcnow(),
        }

    def _serialize_vitals_to_text(self, vitals: list[Any], medications: list[Any]) -> str:
        """Convert vitals data to a text format the NLP model can process."""
        parts = ["Clinical context:"]

        if vitals:
            latest = vitals[0]
            readings = []
            if latest.heart_rate_bpm: readings.append(f"HR {latest.heart_rate_bpm} bpm")
            if latest.spo2_pct: readings.append(f"SpO2 {latest.spo2_pct:.1f}%")
            if latest.systolic_bp_mmhg: readings.append(f"BP {latest.systolic_bp_mmhg}/{latest.diastolic_bp_mmhg} mmHg")
            if latest.respiratory_rate_rpm: readings.append(f"RR {latest.respiratory_rate_rpm} rpm")
            if latest.temperature_celsius: readings.append(f"Temp {latest.temperature_celsius:.1f}C")
            parts.append("Latest vitals: " + ", ".join(readings))

        if medications:
            med_strs = [f"{m.drug_name} {m.dosage_amount}{m.dosage_unit}" for m in medications[:5]]
            parts.append("Medications: " + ", ".join(med_strs))

        return " | ".join(parts)

    async def cleanup(self) -> None:
        """Release model resources on shutdown."""
        self._model = None
        self._tokenizer = None
        self._is_ready = False
        logger.info("model.unloaded")


# ---------------------------------------------------------------------------
# Singleton
# ---------------------------------------------------------------------------

_model_manager: ModelManager | None = None


def get_model_manager() -> ModelManager:
    global _model_manager
    if _model_manager is None:
        _model_manager = ModelManager()
    return _model_manager
