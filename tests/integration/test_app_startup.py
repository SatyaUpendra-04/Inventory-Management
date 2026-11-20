import json
import sys
from pathlib import Path

import pytest
from PySide6.QtWidgets import QApplication
from pytestqt.qtbot import QtBot
from sqlalchemy.engine import make_url

from ims import main as main_module
from tests.postgres_support import server_url

pytestmark = pytest.mark.integration


def test_app_starts_logs_and_exits_cleanly(
    qtbot: QtBot, tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setenv("IMS_LOG_DIR", str(tmp_path / "logs"))
    monkeypatch.setenv("IMS_DATA_DIR", str(tmp_path / "data"))
    monkeypatch.setenv("IMS_ENVIRONMENT", "test")
    monkeypatch.setattr(main_module, "settings_file", lambda: tmp_path / "settings.json")
    monkeypatch.setattr(sys, "excepthook", sys.excepthook)  # main() replaces it; restore after
    # Return immediately instead of entering the Qt event loop.
    monkeypatch.setattr(QApplication, "exec", lambda self: 0)

    assert main_module.main([]) == 0

    lines = (tmp_path / "logs" / "ims.log").read_text(encoding="utf-8").splitlines()
    events = [json.loads(line) for line in lines]
    started = next(e for e in events if e["event"] == "app_starting")
    assert started["environment"] == "test"
    assert started["backend"] == "sqlite"
    assert any(e["event"] == "app_stopped" for e in events)


def test_connect_remembers_the_shared_database_and_use_local_goes_back(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    file = tmp_path / "settings.json"
    monkeypatch.setattr(main_module, "settings_file", lambda: file)
    host = "aws-0-ap-south-1.pooler.supabase.com"
    assert main_module.main(["connect", "--host", host, "--project-ref", "abcd"]) == 0
    stored = json.loads(file.read_text(encoding="utf-8"))
    assert stored == {"backend": "supabase", "db_host": host, "db_port": 5432,
                      "db_project_ref": "abcd", "db_name": "postgres",
                      "update_url": ""}  # fmt: skip
    assert "password" not in file.read_text(encoding="utf-8")
    assert "Supabase project abcd" in capsys.readouterr().out
    assert main_module.main(["use-local"]) == 0
    assert json.loads(file.read_text(encoding="utf-8"))["backend"] == "sqlite"


def test_the_app_starts_on_the_shared_database_and_waits_for_sign_in(
    qtbot: QtBot, tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    url = server_url()
    if url is None:
        pytest.skip("IMS_TEST_PG_URL is not set")
    parsed = make_url(url)
    monkeypatch.setenv("IMS_LOG_DIR", str(tmp_path / "logs"))
    monkeypatch.setenv("IMS_DATA_DIR", str(tmp_path / "data"))
    monkeypatch.setenv("IMS_ENVIRONMENT", "test")
    monkeypatch.setenv("IMS_BACKEND", "supabase")
    monkeypatch.setenv("IMS_DB_HOST", "127.0.0.1")
    monkeypatch.setenv("IMS_DB_PORT", str(parsed.port))
    monkeypatch.setattr(main_module, "settings_file", lambda: tmp_path / "none.json")
    monkeypatch.setattr(sys, "excepthook", sys.excepthook)
    monkeypatch.setattr(QApplication, "exec", lambda self: 0)
    assert main_module.main([]) == 0  # no connection is made until someone signs in
    lines = (tmp_path / "logs" / "ims.log").read_text(encoding="utf-8").splitlines()
    events = [json.loads(line) for line in lines]
    assert next(e for e in events if e["event"] == "app_starting")["backend"] == "supabase"
    assert not [e for e in events if e.get("level") in {"error", "critical"}]
