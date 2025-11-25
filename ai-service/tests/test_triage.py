"""
Tests for the AI triage endpoint.
Uses the heuristic fallback (no real model required) to test business logic.
"""

import pytest
from datetime import datetime
from fastapi.testclient import TestClient
from unittest.mock import AsyncMock, patch, MagicMock

from app.main import app
from app.dependencies import ModelManager, get_model_manager


@pytest.fixture
def mock_model_manager() -> ModelManager:
    """Fixture that provides a pre-initialized ModelManager in fallback mode."""
    manager = ModelManager()
    manager._is_ready = True
    manager._model_version = "fallback-v0.1"
    manager._use_fallback = True
    return manager


@pytest.fixture
def client(mock_model_manager: ModelManager) -> TestClient:
    app.dependency_overrides[get_model_manager] = lambda: mock_model_manager
    with TestClient(app) as c:
        yield c
    app.dependency_overrides.clear()


# ---------------------------------------------------------------------------
# Health check tests
# ---------------------------------------------------------------------------

class TestHealthCheck:
    def test_health_returns_200_when_model_ready(self, client: TestClient) -> None:
        response = client.get("/health")
        assert response.status_code == 200
        body = response.json()
        assert body["status"] == "healthy"
        assert body["model_loaded"] is True
        assert body["model_version"] == "fallback-v0.1"

    def test_health_returns_datetime_timestamp(self, client: TestClient) -> None:
        response = client.get("/health")
        body = response.json()
        # Validate timestamp is a parseable ISO datetime
        datetime.fromisoformat(body["timestamp"].replace("Z", "+00:00"))


# ---------------------------------------------------------------------------
# Triage endpoint tests
# ---------------------------------------------------------------------------

class TestTriageEndpoint:
    SAMPLE_VITALS = [
        {
            "heart_rate_bpm": 75,
            "spo2_pct": 98.0,
            "systolic_bp_mmhg": 120,
            "diastolic_bp_mmhg": 80,
            "respiratory_rate_rpm": 16,
            "temperature_celsius": 36.8,
            "glucose_mgdl": 95,
            "recorded_at": "2025-11-15T10:00:00Z",
        }
    ]

    CRITICAL_VITALS = [
        {
            "heart_rate_bpm": 145,
            "spo2_pct": 85.0,
            "systolic_bp_mmhg": 88,
            "diastolic_bp_mmhg": 55,
            "respiratory_rate_rpm": 28,
            "temperature_celsius": 39.5,
            "glucose_mgdl": 280,
            "recorded_at": "2025-11-15T10:00:00Z",
        }
    ]

    def test_triage_returns_routine_for_normal_vitals(self, client: TestClient) -> None:
        response = client.post(
            "/triage/patient-001",
            json={"vitals": self.SAMPLE_VITALS, "medications": []},
        )
        assert response.status_code == 200
        body = response.json()
        assert body["urgency_level"] == "routine"
        assert "model_version" in body
        assert "generated_at" in body
        assert "disclaimer" in body
        assert len(body["key_observations"]) >= 1

    def test_triage_returns_critical_for_severely_abnormal_vitals(
        self, client: TestClient
    ) -> None:
        response = client.post(
            "/triage/patient-002",
            json={"vitals": self.CRITICAL_VITALS, "medications": []},
        )
        assert response.status_code == 200
        body = response.json()
        # With SpO2 85%, HR 145, and BP 88/55, should be critical or emergent
        assert body["urgency_level"] in ("critical", "emergent")
        # At least some observations should be concerning
        concerning = [o for o in body["key_observations"] if o["is_concerning"]]
        assert len(concerning) >= 2

    def test_triage_includes_medication_context_in_summary(
        self, client: TestClient
    ) -> None:
        medications = [
            {
                "drug_name": "Furosemide",
                "dosage_amount": 40.0,
                "dosage_unit": "mg",
                "frequency": "twice_daily",
            }
        ]
        response = client.post(
            "/triage/patient-003",
            json={"vitals": self.SAMPLE_VITALS, "medications": medications},
        )
        assert response.status_code == 200
        body = response.json()
        assert "Furosemide" in body["summary"]

    def test_triage_returns_422_when_no_vitals_provided(
        self, client: TestClient
    ) -> None:
        response = client.post(
            "/triage/patient-004",
            json={"vitals": [], "medications": []},
        )
        assert response.status_code == 422

    def test_triage_response_includes_disclaimer(self, client: TestClient) -> None:
        response = client.post(
            "/triage/patient-005",
            json={"vitals": self.SAMPLE_VITALS},
        )
        assert response.status_code == 200
        body = response.json()
        assert "licensed clinician" in body["disclaimer"]

    def test_triage_spo2_observation_detected(self, client: TestClient) -> None:
        low_spo2_vitals = [
            {
                **self.SAMPLE_VITALS[0],
                "spo2_pct": 89.0,
            }
        ]
        response = client.post(
            "/triage/patient-006",
            json={"vitals": low_spo2_vitals},
        )
        assert response.status_code == 200
        body = response.json()
        spo2_obs = next(
            (o for o in body["key_observations"] if o["vital_sign"] == "spo2_pct"),
            None,
        )
        assert spo2_obs is not None
        assert spo2_obs["is_concerning"] is True
