"""Composition root: reads settings, sets up logging, wires adapters and starts the UI.

This is the only module allowed to import from ``ims.adapters`` (enforced by import-linter).
"""

from __future__ import annotations

import argparse
import dataclasses
import sys
from collections.abc import Callable, Sequence
from pathlib import Path

import structlog
from PySide6.QtCore import QSettings
from PySide6.QtGui import QGuiApplication
from sqlalchemy import create_engine as create_db_engine

from ims import APP_ID, APP_NAME, __version__
from ims.adapters.files import LocalFileStore
from ims.adapters.local_auth import LocalAuthProvider
from ims.adapters.postgres import (
    ConnectionSettings,
    PostgresAuth,
    PostgresSession,
    open_postgres_storage,
)
from ims.adapters.postgres.backup import SupabaseData, restore_from_sqlite
from ims.adapters.postgres.files import PostgresFileStore
from ims.adapters.sqlite import DB_FILE_NAME, open_sqlite_storage
from ims.adapters.sqlite.repositories import SqliteCredentialStore
from ims.adapters.system_clock import SystemClock
from ims.adapters.updates import JsonUpdateSource
from ims.application.accounts import AccountService
from ims.application.alerts import AlertService
from ims.application.assets import AssetService
from ims.application.batteries import BatteryService
from ims.application.calibration import CalibrationService
from ims.application.catalogue import CatalogueService
from ims.application.deployments import DeploymentService
from ims.application.equipment_import import EquipmentImportService
from ims.application.field_logs import FieldLogService
from ims.application.kits import KitService
from ims.application.maintenance import MaintenanceService
from ims.application.projects import ProjectService
from ims.application.registry import RegistryService
from ims.application.reports import ReportService
from ims.application.reservations import ReservationService
from ims.application.runner import CommandRunner
from ims.application.sites import SiteService
from ims.application.stock import StockService
from ims.application.users import UserService
from ims.logging_setup import configure_logging, log_uncaught_exception, shutdown_logging
from ims.ports.auth import AuthProvider
from ims.ports.backup import DataLocation
from ims.ports.files import FileStore
from ims.ports.repository import Storage
from ims.settings import Backend, Settings, settings_file
from ims.ui.app import Services, create_engine


def build_services(data_dir: Path) -> tuple[Services, Callable[[], None]]:
    """Wires the local backend (SQLite, Argon2 accounts, files on disk).

    Returns the services and a ``close`` function that releases the database.
    """
    storage, engine = open_sqlite_storage(data_dir / DB_FILE_NAME)
    auth = LocalAuthProvider(SqliteCredentialStore(engine))
    return _services(storage, auth, data_dir, SystemClock(), None), engine.dispose


def build_shared_services(settings: Settings) -> tuple[Services, Callable[[], None]]:
    """Wires the shared database (Supabase): each administrator signs in with their own
    database login (ADR-0013). Files (pictures, certificates) stay on this PC for now."""
    session = PostgresSession(
        ConnectionSettings(
            host=settings.db_host,
            project_ref=settings.db_project_ref,
            port=settings.db_port,
            database=settings.db_name,
            require_ssl=settings.db_host not in {"localhost", "127.0.0.1", "::1"},
        )
    )
    clock = SystemClock()
    data = SupabaseData(session, settings.db_project_ref or settings.db_host,
                        settings.data_dir / "backups", clock)  # fmt: skip
    storage = open_postgres_storage(session)
    files = PostgresFileStore(session, LocalFileStore(settings.data_dir / "files"))
    services = _services(storage, PostgresAuth(session), settings.data_dir, clock, data, files)
    return services, session.close


def _services(
    storage: Storage, auth: AuthProvider, data_dir: Path, clock: SystemClock,
    data: DataLocation | None, files: FileStore | None = None,
) -> Services:  # fmt: skip
    runner = CommandRunner(storage, clock)
    users = UserService(storage, runner, clock)
    files = files or LocalFileStore(data_dir / "files")
    accounts = AccountService(storage, auth, files, users, runner, clock)
    assets = AssetService(storage, runner, clock)
    registry = RegistryService(storage, runner, clock, files)
    return Services(
        accounts=accounts,
        users=users,
        sites=SiteService(storage, runner, clock),
        catalogue=CatalogueService(storage, runner),
        assets=assets,
        registry=registry,
        kits=KitService(storage, runner, clock),
        stock=StockService(storage, runner, clock),
        projects=ProjectService(storage, runner, clock),
        deployments=DeploymentService(storage, runner, clock),
        logs=FieldLogService(storage, runner, clock),
        reservations=ReservationService(storage, runner, clock),
        maintenance=MaintenanceService(storage, runner, clock),
        batteries=BatteryService(storage, runner, clock),
        calibration=CalibrationService(storage, runner, clock, files),
        alerts=AlertService(storage, clock),
        reports=ReportService(storage, clock),
        equipment_import=EquipmentImportService(storage, assets, registry),
        clock=clock,
        data=data,
    )


def _say(text: str) -> None:
    """Prints a command's result; the installed app has no console, so it shows a box."""
    if sys.stdout is not None:
        sys.stdout.write(text + chr(10))
    elif sys.platform == "win32":
        import ctypes  # Windows only

        ctypes.windll.user32.MessageBoxW(None, text, APP_NAME, 0x40)


def command_line(args: Sequence[str]) -> int | None:
    """``ims connect``, ``ims use-local`` and ``ims restore``; None to start the app."""
    if not args or args[0] not in {"connect", "use-local", "restore"}:
        return None
    parser = argparse.ArgumentParser(prog="ims")
    sub = parser.add_subparsers(dest="command", required=True)
    connect = sub.add_parser("connect", help="use the shared Supabase database")
    connect.add_argument("--host", required=True, help="the session pooler host")
    connect.add_argument("--project-ref", required=True, help="the Supabase project ref")
    connect.add_argument("--port", type=int, default=5432)
    sub.add_parser("use-local", help="go back to the database file on this PC")
    restore = sub.add_parser("restore", help="copy a backup into an empty shared database")
    restore.add_argument("backup", type=Path, help="the backup's ims.sqlite3 file")
    restore.add_argument("--database-url", required=True,
                         help="the owner's connection string (Supabase > Connect)")  # fmt: skip
    options = parser.parse_args(list(args))
    file = settings_file()
    current = Settings.from_env(file=file)
    if options.command == "connect":
        chosen = current.model_copy(update={
            "backend": Backend.SUPABASE, "db_host": options.host,
            "db_project_ref": options.project_ref, "db_port": options.port,
        })  # fmt: skip
        chosen.save_connection(file)
        _say(f"IMS will use Supabase project {options.project_ref}. Settings: {file}")
    elif options.command == "use-local":
        current.model_copy(update={"backend": Backend.SQLITE}).save_connection(file)
        _say(f"IMS will use the database file on this PC. Settings: {file}")
    else:
        url = options.database_url.replace("postgresql://", "postgresql+psycopg://", 1)
        owner = create_db_engine(url)
        added = restore_from_sqlite(options.backup, owner)
        owner.dispose()
        _say(f"Restored {sum(added.values())} rows: " + ", ".join(
            f"{t} {n}" for t, n in added.items() if n))  # fmt: skip
    return 0


def main(argv: Sequence[str] | None = None) -> int:
    handled = command_line(list(argv) if argv is not None else sys.argv[1:])
    if handled is not None:
        return handled
    settings = Settings.from_env(file=settings_file())
    log_path = configure_logging(settings.log_dir, settings.log_level)
    sys.excepthook = log_uncaught_exception
    log = structlog.get_logger(__name__)
    log.info(
        "app_starting",
        version=__version__,
        environment=settings.environment.value,
        backend=settings.backend.value,
        log_file=str(log_path),
    )
    if settings.backend is Backend.SHAREPOINT or (
        settings.backend is Backend.SUPABASE and not settings.db_host
    ):
        log.error("backend_not_available", backend=settings.backend.value)
        _say("This backend is not set up. Run: ims connect --host <host> --project-ref <ref>")
        shutdown_logging()
        return 2

    existing = QGuiApplication.instance()
    app = (
        existing
        if isinstance(existing, QGuiApplication)
        else QGuiApplication(list(argv) if argv is not None else sys.argv)
    )
    app.setApplicationName(APP_NAME)
    app.setOrganizationName(APP_ID)
    app.setApplicationVersion(__version__)

    services, close_backend = (
        build_shared_services(settings)
        if settings.backend is Backend.SUPABASE
        else build_services(settings.data_dir)
    )
    if settings.update_url:
        services = dataclasses.replace(services, updates=JsonUpdateSource(settings.update_url))
    ui = create_engine(
        QSettings(APP_ID, APP_NAME),
        services,
        version=__version__,
        environment=settings.environment.value,
        start_maximized=True,
    )
    ui.engine.warnings.connect(
        lambda warnings: [log.warning("qml_warning", message=w.toString()) for w in warnings]
    )
    if not ui.engine.rootObjects():
        log.error("ui_failed_to_load")
        close_backend()
        shutdown_logging()
        return 1

    ui.updates.check()  # in the background; Settings > About shows the result
    exit_code = app.exec()
    ui.tasks.wait_until_idle()  # let queued saves finish before the database closes
    close_backend()
    log.info("app_stopped", exit_code=exit_code)
    shutdown_logging()
    return exit_code
