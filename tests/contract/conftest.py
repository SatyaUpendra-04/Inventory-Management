"""Every storage adapter runs the same contract tests (ADR-0002): the in-memory one, the
local SQLite file, and the shared Supabase tables (skipped unless IMS_TEST_PG_URL is set;
see tests/postgres_support.py)."""

from __future__ import annotations

from collections.abc import Iterator
from pathlib import Path

import pytest
from sqlalchemy import create_engine

from ims.adapters.memory import memory_storage
from ims.adapters.postgres.tables import postgres_tables
from ims.adapters.sqlite import open_sqlite_storage
from ims.adapters.sqlite.repositories import build_storage
from ims.ports.repository import Storage
from tests.postgres_support import sqlalchemy_url

ADAPTERS = ["memory", "sqlite", "postgres"]


@pytest.fixture(params=ADAPTERS)
def storage(request: pytest.FixtureRequest, tmp_path: Path) -> Iterator[Storage]:
    if request.param == "memory":
        yield memory_storage()
        return
    if request.param == "postgres":  # the tables on Supabase, as the table owner
        url = request.getfixturevalue("pg_url")
        engine = create_engine(sqlalchemy_url(url))
        with engine.begin() as conn:  # the contract starts empty: no reference data
            conn.exec_driver_sql(
                "do $$ declare t text; begin for t in select tablename from pg_tables "
                "where schemaname = 'ims' and tablename <> 'app_settings' loop "
                "execute format('truncate ims.%%I cascade', t); end loop; end $$"
            )
        yield build_storage(engine, postgres_tables())
        engine.dispose()
        return
    store, engine = open_sqlite_storage(tmp_path / "contract.sqlite3")
    yield store
    engine.dispose()


from tests.postgres_support import pg_url  # noqa: E402, F401  (the fixture)
