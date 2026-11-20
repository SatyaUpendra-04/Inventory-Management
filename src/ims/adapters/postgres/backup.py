"""Backups of the shared database into a local file, and restoring one.

A backup is an ordinary desktop database file (SQLite) with every IMS table copied from
Supabase, and the shared files (pictures, licences, certificates) in a files folder next
to it. The administrator who made it can open it offline with the same password:
start the desktop with IMS_BACKEND=sqlite and IMS_DATA_DIR set to the backup's folder
(the file is named ims.sqlite3 inside its own dated folder).

Restoring copies a backup into an empty Supabase project (after the migrations), as the
project owner; rows that are already there (the reference data) are left as they are.
"""

from __future__ import annotations

from datetime import datetime
from pathlib import Path
from typing import Any

import structlog
from sqlalchemy import Engine, func, insert, select, text
from sqlalchemy.dialects.postgresql import insert as pg_insert

from ims.adapters.files import LocalFileStore
from ims.adapters.local_auth import LocalAuthProvider
from ims.adapters.postgres.session import PostgresSession
from ims.adapters.postgres.tables import postgres_tables
from ims.adapters.sqlite import DB_FILE_NAME, open_sqlite_storage
from ims.adapters.sqlite import schema as sqlite_schema
from ims.adapters.sqlite.repositories import SqliteCredentialStore
from ims.domain.files import FileKind
from ims.ports.clock import Clock
from ims.ports.files import FILE_REF

log = structlog.get_logger(__name__)
SKIP = {"local_credentials"}  # passwords never leave their own system


def _pairs() -> list[tuple[Any, Any]]:
    """(SQLite table, PostgreSQL table), parents before children."""
    pg = postgres_tables()
    by_name = {t.name: t for t in pg.metadata.sorted_tables}
    return [
        (t, by_name[t.name]) for t in sqlite_schema.metadata.sorted_tables if t.name not in SKIP
    ]


def backup_to_sqlite(session: PostgresSession, folder: Path, now: datetime) -> Path:
    """Copies every table into a new file under ``folder``; returns the file's path."""
    target = folder / f"ims-backup-{now:%Y%m%d-%H%M%S}" / DB_FILE_NAME
    storage, engine = open_sqlite_storage(target)
    counts: dict[str, int] = {}
    try:
        with session.engine.connect() as source, engine.begin() as dest:
            for local, shared in _pairs():
                rows = [dict(r._mapping) for r in source.execute(select(shared))]
                if rows:
                    dest.execute(insert(local), rows)
                counts[local.name] = len(rows)
            # the shared files, into the folder the desktop reads files from offline
            files = LocalFileStore(target.parent / "files")
            for ref, content in source.execute(text("select ref, content from ims.files")):
                files.put(bytes(content), FileKind(ref.rsplit(".", 1)[1]))
                counts["files"] = counts.get("files", 0) + 1
        username, password = session.credentials()
        user = storage.users.find_by_username(username)
        if user is not None:  # so the person who made it can open it offline
            LocalAuthProvider(SqliteCredentialStore(engine)).set_password(user.id, password)
    finally:
        engine.dispose()
    log.info("backup_written", path=str(target), rows=sum(counts.values()))
    return target


class SupabaseData:
    """The DataLocation of the shared database (ports.backup)."""

    def __init__(self, session: PostgresSession, project: str, folder: Path, clock: Clock) -> None:
        self._session = session
        self._project = project
        self._folder = folder
        self._clock = clock

    @property
    def description(self) -> str:
        return f"Shared database (Supabase project {self._project})"

    @property
    def shared(self) -> bool:
        return True

    @property
    def backup_folder(self) -> str:
        return str(self._folder)

    def backup(self) -> str:
        return str(backup_to_sqlite(self._session, self._folder, self._clock.now()))


def restore_from_sqlite(backup: Path, owner: Engine) -> dict[str, int]:
    """Copies a backup file into the shared database (as its owner). Returns rows added
    per table; rows already there are kept unchanged."""
    _storage, engine = open_sqlite_storage(backup)
    added: dict[str, int] = {}
    try:
        with engine.connect() as source, owner.begin() as dest:
            for local, shared in _pairs():
                rows = [dict(r._mapping) for r in source.execute(select(local))]
                if not rows:
                    continue
                before = dest.execute(select(func.count()).select_from(shared)).scalar_one()
                dest.execute(pg_insert(shared).on_conflict_do_nothing(), rows)
                after = dest.execute(select(func.count()).select_from(shared)).scalar_one()
                if after > before:
                    added[local.name] = after - before
            # and the files kept next to the backup (pictures, licences, certificates)
            folder = backup.parent / "files"
            for path in sorted(folder.glob("*/*")) if folder.is_dir() else []:
                if not FILE_REF.match(path.name):
                    continue
                content = path.read_bytes()
                result = dest.execute(
                    text("insert into ims.files (ref, kind, size, content) values "
                         "(:ref, :kind, :size, :content) on conflict (ref) do nothing"),
                    {"ref": path.name, "kind": path.name.rsplit(".", 1)[1],
                     "size": len(content), "content": content},
                )  # fmt: skip
                if result.rowcount:
                    added["files"] = added.get("files", 0) + 1
    finally:
        engine.dispose()
    return added
