"""The desktop on the shared database: an administrator signs in with their own login and
works through the same services; others are refused; the column map is up to date.

Needs IMS_TEST_PG_URL (see tests/postgres_support.py); skipped without it.
"""

from __future__ import annotations

import uuid
from collections.abc import Iterator
from dataclasses import dataclass
from datetime import UTC, datetime
from pathlib import Path

import psycopg
import pytest
from sqlalchemy import create_engine
from sqlalchemy.engine import make_url

from ims.adapters.files import LocalFileStore, MemoryFileStore
from ims.adapters.local_auth import LocalAuthProvider, fast_hasher
from ims.adapters.postgres import (
    ConnectionSettings,
    PostgresAuth,
    PostgresSession,
    open_postgres_storage,
)
from ims.adapters.postgres.backup import SupabaseData, restore_from_sqlite
from ims.adapters.postgres.column_types import COLUMN_TYPES
from ims.adapters.postgres.files import PostgresFileStore
from ims.adapters.sqlite import open_sqlite_storage
from ims.adapters.sqlite.repositories import SqliteCredentialStore
from ims.application.accounts import AccountService, SignInStatus
from ims.application.alerts import AlertService
from ims.application.assets import AssetService
from ims.application.context import Actor, CommandContext
from ims.application.equipment_import import EquipmentImportService, rows_from_grid
from ims.application.registry import RegistryService
from ims.application.reports import ReportService
from ims.application.runner import CommandRunner
from ims.application.sites import SiteService
from ims.application.users import UserService
from ims.domain.common.ids import new_command_id
from ims.domain.files import FileKind
from ims.domain.identity.roles import Role
from ims.ui.imports import read_grid
from tests.fakes import FixedClock, make_user
from tests.postgres_support import pg_url, server_url, sqlalchemy_url  # noqa: F401

pytestmark = pytest.mark.integration


@dataclass
class Desk:
    session: PostgresSession
    accounts: AccountService
    users: UserService
    sites: SiteService
    admin: str
    pilot: str


@pytest.fixture
def desk(pg_url: str, tmp_path) -> Iterator[Desk]:  # noqa: F811
    tag = uuid.uuid4().hex[:6]
    admin = make_user(Role.ADMIN, username=f"boss{tag}")
    pilot = make_user(Role.PILOT, username=f"pilot{tag}")
    with psycopg.connect(pg_url, autocommit=True) as conn:  # the owner, in the SQL editor
        for u in (admin, pilot):
            conn.execute(
                "insert into ims.users (id, username, full_name, role, employee_id, email, phone)"
                " values (%s, %s, %s, %s, %s, %s, %s)",
                (u.id, u.username, u.full_name, u.role.value, u.employee_id, u.email, u.phone),
            )
        conn.execute("select ims.add_desktop_login(%s, 'a-long-password-1')", (admin.username,))
        # a pilot's login made by hand still gets nothing: the database checks the role
        conn.execute(f"drop role if exists ims_desk_{pilot.username}")
        conn.execute(
            f"create role ims_desk_{pilot.username} login password 'a-long-password-2'"
            " in role ims_desktop"
        )
    url = make_url(sqlalchemy_url(pg_url)).set(username=None, password=None)
    session = PostgresSession(
        ConnectionSettings(host="localhost", require_ssl=False),
        engine_url=url.render_as_string(hide_password=False),
    )
    storage = open_postgres_storage(session)
    clock = FixedClock()
    runner = CommandRunner(storage, clock)
    users = UserService(storage, runner, clock)
    accounts = AccountService(
        storage, PostgresAuth(session), LocalFileStore(tmp_path), users, runner, clock
    )
    yield Desk(session, accounts, users, SiteService(storage, runner, clock),
               admin.username, pilot.username)  # fmt: skip
    session.close()
    with psycopg.connect(pg_url, autocommit=True) as conn:
        for name in (admin.username, pilot.username):
            conn.execute(f"drop role if exists ims_desk_{name}")


def test_an_admin_signs_in_and_works_on_the_shared_data(desk: Desk) -> None:
    assert not desk.users.needs_first_admin()  # never the first-run screen on Supabase
    result = desk.accounts.sign_in(desk.admin, "a-long-password-1")
    assert result.status is SignInStatus.OK and result.user is not None
    actor = Actor.from_user(result.user)
    site_id = desk.sites.create(
        CommandContext(new_command_id(), actor), code="TST-MINE", name="Test mine",
        kind="mine_site",
    )  # fmt: skip
    assert desk.sites.get(actor, site_id).code == "TST-MINE"
    desk.accounts.sign_out()
    assert not desk.session.signed_in


def test_pilots_and_strangers_are_refused(desk: Desk) -> None:
    refused = desk.accounts.sign_in(desk.pilot, "a-long-password-2")  # the right password
    assert refused.status is SignInStatus.INVALID
    assert "Only active administrators" in refused.message
    stranger = desk.accounts.sign_in("nobody", "anything-at-all")
    assert stranger.status is SignInStatus.INVALID and not desk.session.signed_in


def test_the_column_map_matches_the_database(pg_url: str) -> None:  # noqa: F811
    with psycopg.connect(pg_url) as conn:
        rows = conn.execute(
            "select table_name, column_name, udt_name from information_schema.columns "
            "where table_schema = 'ims' and udt_name not in ('text', 'varchar')"
        ).fetchall()
    actual: dict[str, dict[str, str]] = {}
    for table, column, udt in rows:
        if table in COLUMN_TYPES or table not in ("app_settings",):
            actual.setdefault(table, {})[column] = udt
    for table, columns in COLUMN_TYPES.items():
        for column, udt in columns.items():
            assert actual[table][column] == udt, (table, column)
    missing = {
        (t, c) for t, cols in actual.items() for c in cols
        if t not in {"app_settings", "files", "keep_alive"} and c not in COLUMN_TYPES.get(t, {})
        and (t, c) not in {("users", "auth_user_id"), ("command_log", "result")}
    }  # fmt: skip
    assert not missing, f"regenerate column_types.py: {sorted(missing)}"


def test_backup_opens_offline_and_restores_into_an_empty_project(desk: Desk, tmp_path) -> None:
    result = desk.accounts.sign_in(desk.admin, "a-long-password-1")
    assert result.user is not None
    actor = Actor.from_user(result.user)
    desk.sites.create(CommandContext(new_command_id(), actor), code="BKP-MINE", name="Backed up",
                      kind="mine_site")  # fmt: skip
    data = SupabaseData(desk.session, "test", tmp_path / "backups", FixedClock())
    assert data.shared and data.description == "Shared database (Supabase project test)"
    path = Path(data.backup())
    assert path.name == "ims.sqlite3" and path.parent.parent == tmp_path / "backups"

    # the copy opens offline: same data, same password
    storage, engine = open_sqlite_storage(path)
    assert storage.sites.find_by_code("BKP-MINE") is not None
    assert len(storage.item_types.list()) > 20  # the reference data came too
    auth = LocalAuthProvider(SqliteCredentialStore(engine), fast_hasher())
    clock = FixedClock()
    runner = CommandRunner(storage, clock)
    users = UserService(storage, runner, clock)
    offline = AccountService(storage, auth, LocalFileStore(tmp_path), users, runner, clock)
    assert offline.sign_in(desk.admin, "a-long-password-1").status is SignInStatus.OK
    engine.dispose()

    # and goes back into an empty project; rows already there are kept
    fresh = f"ims_restore_{uuid.uuid4().hex[:8]}"
    server = make_url(sqlalchemy_url(server_url() or "")).set(database="postgres")
    plain = server.set(drivername="postgresql").render_as_string(hide_password=False)
    with psycopg.connect(plain, autocommit=True) as conn:
        conn.execute(f"create database {fresh} template ims_desktop_template")
    owner = create_engine(server.set(database=fresh).render_as_string(hide_password=False))
    try:
        added = restore_from_sqlite(path, owner)
        assert added["sites"] == 1 and added["users"] == 2 and "item_types" not in added
        added_again = restore_from_sqlite(path, owner)
        assert sum(added_again.values()) == 0  # running it twice adds nothing
    finally:
        owner.dispose()
        with psycopg.connect(plain, autocommit=True) as conn:
            conn.execute(f"drop database if exists {fresh} with (force)")


def test_adding_and_resetting_a_person_sets_their_phone_password(desk: Desk, pg_url: str) -> None:  # noqa: F811
    result = desk.accounts.sign_in(desk.admin, "a-long-password-1")
    assert result.user is not None
    actor = Actor.from_user(result.user)
    new_id = desk.accounts.onboard(
        CommandContext(new_command_id(), actor), temporary_password="Temp-Pass-2026!a",
        username="ajith", full_name="Ajith Kumar", role=Role.SURVEYOR, employee_id="808951",
        email="ajith@example.com", phone="9031031012",
    )  # fmt: skip
    check = (
        "select a.encrypted_password = extensions.crypt(%s, a.encrypted_password) "
        "from ims.users u join auth.users a on a.id = u.auth_user_id where u.id = %s"
    )
    with psycopg.connect(pg_url) as conn:
        assert conn.execute(check, ("Temp-Pass-2026!a", new_id)).fetchone() == (True,)
    desk.accounts.reset_password(
        CommandContext(new_command_id(), actor), new_id, "Fresh-Pass-2026!b"
    )
    with psycopg.connect(pg_url) as conn:
        assert conn.execute(check, ("Fresh-Pass-2026!b", new_id)).fetchone() == (True,)
        assert conn.execute("select count(*) from auth.users where email = 'ajith@example.com'"
                            ).fetchone() == (1,)  # fmt: skip


def test_files_are_shared_between_pcs_and_kept_in_backups(
    desk: Desk,
    tmp_path,
    pg_url: str,  # noqa: F811
) -> None:
    assert desk.accounts.sign_in(desk.admin, "a-long-password-1").user is not None
    picture = b"\x89PNG\r\n\x1a\n" + b"pixels" * 50
    this_pc = PostgresFileStore(desk.session, LocalFileStore(tmp_path / "pc1"))
    other_pc = PostgresFileStore(desk.session, LocalFileStore(tmp_path / "pc2"))
    ref = this_pc.put(picture, FileKind.PNG)
    assert other_pc.get(ref) == picture  # read from the shared database...
    assert (tmp_path / "pc2" / ref[:2] / ref).is_file()  # ...and kept locally
    assert other_pc.get("not-a-ref") is None and other_pc.get("c" * 64 + ".png") is None

    # a file that was only on one PC is shared the first time it is read there
    certificate = b"%PDF-1.7 calibration"
    old_ref = LocalFileStore(tmp_path / "pc3").put(certificate, FileKind.PDF)
    PostgresFileStore(desk.session, LocalFileStore(tmp_path / "pc3")).get(old_ref)
    assert other_pc.get(old_ref) == certificate

    # backups carry the files next to the data, and a restore puts them back
    backup = Path(SupabaseData(desk.session, "t", tmp_path / "backups", FixedClock()).backup())
    assert LocalFileStore(backup.parent / "files").get(ref) == picture
    fresh = f"ims_files_{uuid.uuid4().hex[:8]}"
    server = make_url(sqlalchemy_url(server_url() or "")).set(database="postgres")
    plain = server.set(drivername="postgresql").render_as_string(hide_password=False)
    with psycopg.connect(plain, autocommit=True) as conn:
        conn.execute(f"create database {fresh} template ims_desktop_template")
    owner = create_engine(server.set(database=fresh).render_as_string(hide_password=False))
    try:
        assert restore_from_sqlite(backup, owner)["files"] == 2
    finally:
        owner.dispose()
        with psycopg.connect(plain, autocommit=True) as conn:
            conn.execute(f"drop database if exists {fresh} with (force)")


def test_the_excel_import_works_on_the_shared_database(desk: Desk) -> None:
    """The real trial workbook (121 items with usage, papers and calibration) imports."""
    result = desk.accounts.sign_in(desk.admin, "a-long-password-1")
    assert result.user is not None
    actor = Actor.from_user(result.user)
    storage = open_postgres_storage(desk.session)
    clock = FixedClock()
    runner = CommandRunner(storage, clock)
    assets = AssetService(storage, runner, clock)
    registry = RegistryService(storage, runner, clock, MemoryFileStore())
    importer = EquipmentImportService(storage, assets, registry)
    workbook = Path(__file__).resolve().parents[2] / "docs/templates/equipment-trial-data.xlsx"
    plan = importer.check(actor, rows_from_grid(read_grid(workbook)))
    problems = [(r.line, r.problems) for r in plan.rows if not r.ready]
    assert not problems, problems[:5]
    done = importer.run(lambda: CommandContext(new_command_id(), actor), plan)
    assert (len(done.imported), len(done.failed)) == (121, 0)

    drone = storage.assets.find_by_tag("DRN-0901")
    assert drone is not None and drone.serial_number == "1581F5FHD23A1"
    hours = sum(e.amount for e in storage.usage.for_asset(drone.id) if e.meter.value == "hours")
    assert str(hours) in {"48.25", "48.2500"}
    papers = {d.kind.value for d in storage.documents.for_asset(drone.id)}
    assert {"uin", "insurance"} <= papers
    # importing the same workbook again finds every tag already taken: nothing doubles
    again = importer.check(actor, rows_from_grid(read_grid(workbook)))
    assert not any(r.ready for r in again.rows)


def test_the_presentation_data_reads_cleanly_on_the_desktop(pg_url: str, tmp_path) -> None:  # noqa: F811
    """Every demo record passes the desktop's own data rules, and its screens compute."""
    demo = Path(__file__).resolve().parents[2] / "IMS-app/supabase/demo/demo_presentation_data.sql"
    remove = Path(__file__).resolve().parents[2] / "IMS-app/supabase/poc/poc_remove_all_data.sql"
    with psycopg.connect(pg_url, autocommit=True) as conn:
        conn.execute("update ims.app_settings set test_clock = false")
        cur = conn.execute(demo.read_text(encoding="utf-8"))
        while cur.nextset():
            pass
    url = make_url(sqlalchemy_url(pg_url)).set(username=None, password=None)
    session = PostgresSession(ConnectionSettings(host="localhost", require_ssl=False),
                              engine_url=url.render_as_string(hide_password=False))  # fmt: skip
    try:
        storage = open_postgres_storage(session)
        clock = FixedClock(datetime.now(UTC))
        runner = CommandRunner(storage, clock)
        users = UserService(storage, runner, clock)
        accounts = AccountService(
            storage, PostgresAuth(session), LocalFileStore(tmp_path), users, runner, clock
        )
        result = accounts.sign_in("priya", "Demo-Field-2026!")
        assert result.status is SignInStatus.OK and result.user is not None
        actor = Actor.from_user(result.user)

        # every table through the desktop's models (a bad row would fail validation here)
        assert len(storage.users.list(include_deleted=True)) == 11
        assets = storage.assets.list(include_deleted=True)
        assert len(assets) >= 65
        assert len(storage.sites.list()) == 6 and len(storage.kits.list()) == 4
        assert len(storage.projects.list()) == 6 and len(storage.deployments.list()) == 4
        assert len(storage.sorties.list()) == 21 and len(storage.survey_sessions.list()) == 6
        assert len(storage.reservations.list()) == 2 and len(storage.defects.list()) == 4
        assert len(storage.work_orders.list()) == 2
        for ledger in ("status_events", "usage", "completions", "battery_checks", "calibrations"):
            assert getattr(storage, ledger).by_asset(), ledger
        for asset in assets:
            storage.documents.for_asset(asset.id)
            storage.firmware.for_asset(asset.id)
            storage.bookings.for_asset(asset.id)
            storage.configuration.for_component(asset.id)

        # and the screens built on them
        alerts = AlertService(storage, clock).alerts(actor)
        assert any(a.category == "battery" for a in alerts)
        assert any("DRN-0003" in a.title for a in alerts)
        reports = ReportService(storage, clock)
        board = reports.dashboard(actor)
        assert board.grounded >= 2 and board.out >= 10
        assert reports.predictions(actor)
        year = reports.current_year()
        assert reports.pilot_stats(actor, year) and reports.project_stats(actor, year)
        summaries = RegistryService(storage, runner, clock, MemoryFileStore()).summaries(actor)
        assert {s.asset.asset_tag for s in summaries} >= {"DRN-0001", "GNS-0005", "BAT-0010"}
    finally:
        session.close()
        with psycopg.connect(pg_url, autocommit=True) as conn:
            conn.execute(remove.read_text(encoding="utf-8"))  # drops the demo's desktop logins too
