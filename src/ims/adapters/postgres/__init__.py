"""The shared database (Supabase, PostgreSQL) for the administrators' desktop (ADR-0013).

The same repositories as the local SQLite file, over the ims tables on Supabase, with
each administrator signed in through their own database login.
"""

from __future__ import annotations

import dataclasses
from typing import Any

from ims.adapters.postgres.session import ConnectionSettings, PostgresAuth, PostgresSession
from ims.adapters.postgres.tables import postgres_tables
from ims.adapters.sqlite.repositories import SqliteUsers, build_storage
from ims.ports.repository import Storage


class PostgresUsers(SqliteUsers):
    def __init__(self, session: PostgresSession, tables: Any) -> None:
        super().__init__(session.engine, tables)
        self._session = session

    def count_active_admins(self) -> int:
        # Before sign-in there is no connection. A shared database is set up by its owner,
        # so the desktop's "create the first administrator" step never applies to it.
        if not self._session.signed_in:
            return 1
        return super().count_active_admins()


def open_postgres_storage(session: PostgresSession) -> Storage:
    tables = postgres_tables()
    storage = build_storage(session.engine, tables)
    return dataclasses.replace(storage, users=PostgresUsers(session, tables))


__all__ = ["ConnectionSettings", "PostgresAuth", "PostgresSession", "open_postgres_storage"]
