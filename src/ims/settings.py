"""Application settings.

Values come from defaults, overridden by environment variables prefixed ``IMS_``.
Secrets (tokens, passwords) never live here; they go in the OS credential store.
"""

from __future__ import annotations

import json
import os
from collections.abc import Mapping
from enum import StrEnum
from pathlib import Path
from typing import Any

from platformdirs import user_config_dir, user_data_dir, user_log_dir
from pydantic import BaseModel, ConfigDict, Field

from ims import APP_ID


class Environment(StrEnum):
    DEVELOPMENT = "development"
    TEST = "test"
    PRODUCTION = "production"


class Backend(StrEnum):
    SQLITE = "sqlite"
    SHAREPOINT = "sharepoint"
    SUPABASE = "supabase"


class Settings(BaseModel):
    model_config = ConfigDict(frozen=True, extra="forbid")

    environment: Environment = Environment.DEVELOPMENT
    backend: Backend = Backend.SQLITE
    data_dir: Path = Field(default_factory=lambda: Path(user_data_dir(APP_ID, appauthor=False)))
    log_dir: Path = Field(default_factory=lambda: Path(user_log_dir(APP_ID, appauthor=False)))
    log_level: str = "INFO"
    # The shared database (backend "supabase"): where it is, never a password. Both are
    # on the Supabase dashboard under Connect > Session pooler.
    db_host: str = ""
    db_port: int = 5432
    db_project_ref: str = ""
    db_name: str = "postgres"
    # Where new versions are announced (an HTTPS link to latest.json); empty: no checks.
    update_url: str = ""

    @classmethod
    def from_env(cls, env: Mapping[str, str] | None = None, file: Path | None = None) -> Settings:
        """Builds settings from defaults, then the settings file (if any), then ``IMS_*``
        environment variables, which win."""
        source = os.environ if env is None else env
        overrides: dict[str, Any] = {}
        if file is not None and file.is_file():
            stored = json.loads(file.read_text(encoding="utf-8"))
            overrides.update({k: v for k, v in stored.items() if k in cls.model_fields})
        for field in cls.model_fields:
            key = f"IMS_{field.upper()}"
            if key in source:
                overrides[field] = source[key]
        return cls.model_validate(overrides)

    def save_connection(self, file: Path) -> None:
        """Remembers the backend and database location (no secrets) for next time."""
        file.parent.mkdir(parents=True, exist_ok=True)
        stored = {
            "backend": self.backend.value, "db_host": self.db_host,
            "db_port": self.db_port, "db_project_ref": self.db_project_ref,
            "db_name": self.db_name, "update_url": self.update_url,
        }  # fmt: skip
        file.write_text(json.dumps(stored, indent=2), encoding="utf-8")


def settings_file() -> Path:
    """Where the desktop remembers which database to use."""
    return Path(user_config_dir(APP_ID, appauthor=False)) / "settings.json"
