"""The Supabase reference-data migration is generated from the desktop app's definitions;
this fails if someone changes the catalogue, programme, templates or battery limits
without regenerating it (uv run python IMS-app/supabase/generate_reference_data.py)."""

from __future__ import annotations

import importlib.util
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "IMS-app" / "supabase" / "generate_reference_data.py"


def test_reference_data_migration_is_up_to_date() -> None:
    spec = importlib.util.spec_from_file_location("generate_reference_data", SCRIPT)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    on_disk = module.TARGET.read_text(encoding="utf-8")
    fix = "regenerate: uv run python IMS-app/supabase/generate_reference_data.py"
    assert on_disk == module.render(), fix
