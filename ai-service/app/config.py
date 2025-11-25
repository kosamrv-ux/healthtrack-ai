"""Application configuration using Pydantic Settings."""

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_file_encoding="utf-8")

    environment: str = "development"
    log_level: str = "info"

    # Model configuration
    model_path: str = "/app/models/clinical-nlp-v1"
    model_device: str = "cpu"  # "cuda" in GPU production environments
    max_sequence_length: int = 512
    inference_batch_size: int = 1

    # Redis (for caching triage results)
    redis_url: str = "redis://localhost:6379"
    triage_cache_ttl_seconds: int = 300  # 5 minutes

    # Service limits
    max_vitals_history: int = 100  # max readings sent for context
    max_medication_count: int = 20
    max_workers: int = 2


settings = Settings()
