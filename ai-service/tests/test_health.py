"""Tests for the AI service health endpoint."""

from datetime import datetime, timezone

import pytest
from fastapi.testclient import TestClient

from app.main import app


@pytest.fixture
def client() -> TestClient:
    return TestClient(app)


class TestHealthEndpoint:
    def test_returns_200(self, client: TestClient) -> None:
        response = client.get("/health")
        assert response.status_code == 200

    def test_status_is_ok(self, client: TestClient) -> None:
        data = client.get("/health").json()
        assert data["status"] == "ok"

    def test_timestamp_is_present(self, client: TestClient) -> None:
        data = client.get("/health").json()
        assert "timestamp" in data
        # Validate it parses as an ISO 8601 datetime
        ts = datetime.fromisoformat(data["timestamp"])
        assert isinstance(ts, datetime)

    def test_model_loaded_field_present(self, client: TestClient) -> None:
        data = client.get("/health").json()
        assert "model_loaded" in data
        assert isinstance(data["model_loaded"], bool)

    def test_version_field_present(self, client: TestClient) -> None:
        data = client.get("/health").json()
        assert "version" in data


class TestRootNotFound:
    def test_root_returns_404(self, client: TestClient) -> None:
        """Root path / should not exist — all endpoints are under /health or /triage."""
        response = client.get("/")
        # Either 404 (no route) or 307 redirect — not 200
        assert response.status_code in (404, 307)
