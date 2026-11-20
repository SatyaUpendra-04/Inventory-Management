"""The desktop on the shared database, through the real UI: an administrator signs in
with their desktop login, works, and backs up from Settings > Data. Needs IMS_TEST_PG_URL."""

from __future__ import annotations

from collections.abc import Iterator
from pathlib import Path

import psycopg
import pytest
from PySide6.QtCore import QSettings
from PySide6.QtWidgets import QApplication
from sqlalchemy.engine import make_url

from ims import main as main_module
from ims.domain.identity.roles import Role
from ims.settings import Settings
from ims.ui.app import UiContext, create_engine
from tests.fakes import make_user
from tests.postgres_support import pg_url  # noqa: F401  (the fixture)
from tests.ui.conftest import settle

pytestmark = pytest.mark.ui


@pytest.fixture
def shared_ui(
    qapp: QApplication,
    pg_url: str,  # noqa: F811
    tmp_path: Path,
) -> Iterator[tuple[UiContext, str]]:
    admin = make_user(Role.ADMIN, username="deskadmin", profile_picture=None)
    with psycopg.connect(pg_url, autocommit=True) as conn:
        conn.execute(
            "insert into ims.users (id, username, full_name, role, employee_id, email, phone,"
            " profile_picture) values (%s, %s, %s, 'admin', %s, %s, %s, 'x.png')",
            (admin.id, admin.username, admin.full_name, admin.employee_id, admin.email,
             admin.phone),
        )  # fmt: skip
        conn.execute("select ims.add_desktop_login('deskadmin', 'a-long-password-1')")
    url = make_url(pg_url)
    settings = Settings(
        backend="supabase", db_host="127.0.0.1", db_port=url.port or 5432,
        db_name=url.database or "postgres", data_dir=tmp_path / "data", log_dir=tmp_path / "logs",
    )  # fmt: skip
    services, close = main_module.build_shared_services(settings)
    context = create_engine(QSettings(str(tmp_path / "s.ini"), QSettings.Format.IniFormat),
                            services, version="0.0.0-test", environment="test",
                            synchronous_tasks=True)  # fmt: skip
    settle(context, 200)
    yield context, admin.username
    for root in context.engine.rootObjects():
        root.deleteLater()
    context.engine.deleteLater()
    settle(None, 50)
    close()
    with psycopg.connect(pg_url, autocommit=True) as conn:
        conn.execute("drop role if exists ims_desk_deskadmin")


def test_sign_in_work_and_back_up(shared_ui: tuple[UiContext, str]) -> None:
    ui, username = shared_ui
    assert ui.session.stage == "signIn"  # never the first-run setup on the shared database
    assert ui.data.shared and "Shared database" in ui.data.where
    ui.session.signIn("nobody", "a-long-password-1")  # no such login (passwords: Supabase's job)
    settle(ui)
    assert ui.session.stage == "signIn" and ui.session.error
    ui.session.signIn(username, "a-long-password-1")
    settle(ui, 300)
    assert ui.session.stage == "app", ui.session.error
    ui.data.backupNow()
    settle(ui, 300)
    assert ui.data.error == "" and ui.data.last.endswith("ims.sqlite3")
    assert Path(ui.data.last).is_file()
    ui.session.signOut()
    settle(ui)
    assert ui.session.stage == "signIn"
