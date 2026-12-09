"""ProfessorOS – Centralized application settings & environment variables.

All configuration defaults are defined here using Pydantic v2 BaseSettings.
Includes provider-agnostic LLM pipelines, FAISS, Celery queues, Judge0 sandbox,
and Docling document ingestion.
"""

from functools import lru_cache
from typing import List, Optional
from pydantic import field_validator, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    """Production configuration schema with sensible local-development defaults."""

    # ── Application Environment ─────────────────────────────────────────
    APP_NAME: str = "ProfessorOS"
    ENVIRONMENT: str = "development"
    DEBUG: bool = False
    TRUST_PROXY_HEADERS: bool = False
    BACKEND_URL: str = "http://localhost:8000"
    FRONTEND_URL: str = "http://localhost:8080"
    ALLOWED_ORIGINS: str = "http://localhost:3000,http://localhost:8080,http://127.0.0.1:8080,https://professoros-dpcpf7bac9cxaygg.uaenorth-01.azurewebsites.net,https://professoros.azurewebsites.net"

    # Set to a mounted persistent volume path (for example /data) in production.
    # Local ./data remains the safe development default.
    STORAGE_ROOT: str = "./data"

    # ── Database (PostgreSQL with asyncpg) ───────────────────────────────
    DATABASE_URL: str = "postgresql+asyncpg://postgres:postgres@localhost:5432/professor_os"
    DB_POOL_SIZE: int = 20
    DB_MAX_OVERFLOW: int = 10
    DB_POOL_TIMEOUT: int = 30

    # ── Message Broker & Caching (Redis) ────────────────────────────────
    REDIS_URL: str = "redis://localhost:6379/0"
    CELERY_ALWAYS_EAGER: bool = False

    # ── Authentication & Cryptography ───────────────────────────────────
    JWT_SECRET_KEY: str = "professor-os-super-secret-jwt-key-minimum-32-chars-for-security"
    JWT_ALGORITHM: str = "HS256"
    ACCESS_TOKEN_EXPIRE_MINUTES: int = 60
    REFRESH_TOKEN_EXPIRE_DAYS: int = 7
    MAX_LOGIN_ATTEMPTS: int = 5
    LOCKOUT_DURATION_MINUTES: int = 15

    # Optional one-time bootstrap value. Never use a source-code default.
    INITIAL_ADMIN_EMAIL: str = ""
    INITIAL_ADMIN_PASSWORD: str = ""

    # ── Outbound Email ──────────────────────────────────────────────────
    EMAIL_BACKEND: str = "smtp"  # "smtp", "resend", or "console"
    EMAIL_FROM: str = "noreply@professor-os.edu.pk"
    RESEND_API_KEY: str = ""
    SMTP_HOST: str = "smtp.gmail.com"
    SMTP_PORT: int = 587
    SMTP_USER: str = ""
    SMTP_PASSWORD: str = ""

    # ── Primary LLM Provider: Groq (LPU Acceleration) ───────────────────
    GROQ_API_KEY: str = ""
    GROQ_BASE_URL: str = "https://api.groq.com/openai/v1"

    # ── Fallback LLM Provider: OpenRouter (Automatic Failover) ──────────
    OPENROUTER_API_KEY: str = ""
    OPENROUTER_BASE_URL: str = "https://openrouter.ai/api/v1"

    # ── Future Local Hardware Migration (Ollama / vLLM / Local Box) ─────
    # When local GPU box is connected, set LLM_BASE_URL (e.g. http://localhost:11434/v1).
    # Setting this overrides both Groq and OpenRouter across all pipelines.
    LLM_BASE_URL: Optional[str] = None
    LLM_API_KEY: str = "ollama"

    # ── Pipeline 1: AI Grading (Deep Reasoning / Accuracy Critical) ─────
    MODEL_GRADING_PRIMARY: str = "qwen/qwen3.8-27b"
    MODEL_GRADING_FALLBACK: str = "meta-llama/llama-3.3-70b-instruct"
    GRADING_MODEL_DEV: Optional[str] = None  # e.g. "llama-3.1-8b-instant" to save quota in development

    # ── Pipeline 2: RAG / AI Teaching Assistant (High Speed + Grounded) ─
    MODEL_RAG_PRIMARY: str = "openai/gpt-oss-120b"
    MODEL_RAG_FALLBACK: str = "meta-llama/llama-3.3-70b-instruct"

    # ── Pipeline 3: Question Generation (Pedagogical Quality & Structure)
    MODEL_QUESTION_GEN_PRIMARY: str = "openai/gpt-oss-120b"
    MODEL_QUESTION_GEN_FALLBACK: str = "meta-llama/llama-3.3-70b-instruct"

    # ── Pipeline 4: Local Embeddings & Vector Storage ───────────────────
    EMBEDDING_MODEL_NAME: str = "all-MiniLM-L6-v2"
    FAISS_STORAGE_PATH: str = "./data/faiss_indexes"

    # ── Document Parsing (IBM Docling) ──────────────────────────────────
    DOCLING_CACHE_PATH: str = "./data/docling_cache"
    DOCLING_MAX_CHUNK_TOKENS: int = 512
    DOCLING_CHUNK_OVERLAP_TOKENS: int = 64

    # ── Celery Task Queues (6 Designated Queues) ────────────────────────
    QUEUE_GRADING_HIGH: str = "grading_high"         # MCQ auto-grade, quiz scoring
    QUEUE_GRADING_NORMAL: str = "grading_normal"     # Essay + code grading via LLM
    QUEUE_XAI: str = "xai_queue"                     # LIME + criterion ablation
    QUEUE_RAG: str = "rag_queue"                     # Docling ingestion -> FAISS indexing
    QUEUE_QUESTION_GEN: str = "question_gen_queue"   # AI question generation from slides
    QUEUE_REPORTING: str = "reporting_queue"         # CLO attainment calc, HEC dossiers

    # ── Code Execution Sandbox (Hosted Zero-Self-Host Providers) ─────────
    CODE_EXECUTION_PROVIDER: str = "auto"  # "auto" | "onlinecompiler" | "e2b" | "judge0" | "mock"
    ONLINECOMPILER_URL: str = "https://api.onlinecompiler.io"
    ONLINECOMPILER_API_KEY: str = ""
    E2B_API_URL: str = "https://api.e2b.dev"
    E2B_API_KEY: str = ""
    E2B_TEMPLATE_ID: str = "base"
    E2B_MAX_CONCURRENT_SANDBOXES: int = 8
    JUDGE0_URL: str = "http://localhost:2358"
    JUDGE0_API_KEY: str = ""
    JUDGE0_RAPIDAPI_HOST: str = ""
    JUDGE0_TIMEOUT_SECONDS: float = 10.0
    CODE_MAX_SOURCE_BYTES: int = 65_536
    CODE_MAX_STDIN_BYTES: int = 16_384
    CODE_MAX_OUTPUT_BYTES: int = 262_144
    CODE_RUN_COOLDOWN_SECONDS: int = 3
    CODE_RUN_HOURLY_LIMIT: int = 30

    # ── Field Normalization & Validators ────────────────────────────────
    @field_validator("DATABASE_URL", mode="before")
    @classmethod
    def fix_database_url(cls, v: str) -> str:
        if not v:
            return "postgresql+asyncpg://postgres:postgres@localhost:5432/professor_os"
        if v.startswith("postgres://"):
            return v.replace("postgres://", "postgresql+asyncpg://", 1)
        if v.startswith("postgresql://") and "+asyncpg" not in v:
            return v.replace("postgresql://", "postgresql+asyncpg://", 1)
        return v

    @field_validator("JWT_SECRET_KEY")
    @classmethod
    def validate_jwt_secret(cls, v: str) -> str:
        if len(v) < 32:
            raise ValueError("JWT_SECRET_KEY must be at least 32 characters for security.")
        return v

    @model_validator(mode="after")
    def validate_production_security(self) -> "Settings":
        """Prevent production from booting with development-only security defaults."""
        if self.ENVIRONMENT.lower() in {"production", "prod"}:
            if self.JWT_SECRET_KEY == "professor-os-super-secret-jwt-key-minimum-32-chars-for-security":
                raise ValueError("JWT_SECRET_KEY must be replaced in production")
            if "*" in self.cors_origins_list:
                raise ValueError("ALLOWED_ORIGINS cannot contain '*' in production")
            if "postgres:postgres@" in self.DATABASE_URL:
                raise ValueError("DATABASE_URL must not use default postgres:postgres credentials in production")
            if self.DEBUG:
                raise ValueError("DEBUG must be False in production")
            if self.INITIAL_ADMIN_PASSWORD and len(self.INITIAL_ADMIN_PASSWORD) < 12:
                raise ValueError("INITIAL_ADMIN_PASSWORD must be at least 12 characters when specified in production")
            if self.CODE_EXECUTION_PROVIDER.lower() == "mock":
                raise ValueError("CODE_EXECUTION_PROVIDER cannot be 'mock' in production")
        return self

    @property
    def cors_origins_list(self) -> List[str]:
        """Returns ALLOWED_ORIGINS as a parsed list."""
        return [origin.strip() for origin in self.ALLOWED_ORIGINS.split(",") if origin.strip()]

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )


@lru_cache()
def get_settings() -> Settings:
    """Cached singleton instance of application settings."""
    return Settings()
