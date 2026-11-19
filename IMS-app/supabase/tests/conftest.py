"""Database tests for the IMS Supabase functions, on a real PostgreSQL.

Uses DATABASE_URL when set (CI starts a PostgreSQL service), otherwise starts an embedded
PostgreSQL with the ``pgserver`` package. The migrations are applied once to a template
database; every test gets its own fresh copy, so tests never affect each other.

Calls are made the way Supabase makes them: as the ``authenticated`` role, with the
signed-in person's id in the JWT claim that ``auth.uid()`` reads.
"""

from __future__ import annotations

import os
import tempfile
import uuid
from collections.abc import Iterator
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import psycopg
import pytest
from psycopg.types.json import Jsonb

HERE = Path(__file__).parent
MIGRATIONS = sorted((HERE.parent / "migrations").glob("*.sql"))
TODAY = "2026-11-08"


def _admin_url() -> str:
    url = os.environ.get("DATABASE_URL")
    if url:
        return url
    import pgserver  # type: ignore[import-not-found]

    server = pgserver.get_server(tempfile.mkdtemp(prefix="ims-pg-"), cleanup_mode="stop")
    return str(server.get_uri())


def _with_db(url: str, name: str) -> str:
    base, _, _ = url.rpartition("/")
    return f"{base}/{name}"


@pytest.fixture(scope="session")
def server_url() -> Iterator[str]:
    url = _admin_url()
    with psycopg.connect(url, autocommit=True) as conn:
        conn.execute("drop database if exists ims_template")
        conn.execute("create database ims_template")
    template = _with_db(url, "ims_template")
    with psycopg.connect(template, autocommit=True) as conn:
        conn.execute((HERE / "supabase_stub.sql").read_text(encoding="utf-8"))
        for migration in MIGRATIONS:
            try:
                conn.execute(migration.read_text(encoding="utf-8"))
            except psycopg.Error as e:
                raise RuntimeError(f"{migration.name}: {e}") from e
        # The embedded PostgreSQL on Windows has no time zone data; Supabase (and CI) do.
        zone = "Asia/Kolkata"
        try:
            conn.execute("select now() at time zone 'Asia/Kolkata'")
        except psycopg.Error:
            zone = "UTC"
        conn.execute("update ims.app_settings set test_clock = true, time_zone = %s", (zone,))
    yield url


def _is_json_list(value: Any) -> bool:
    return isinstance(value, list) and bool(value) and isinstance(value[0], dict)


@dataclass
class Db:
    """One fresh database for one test, with helpers to act as a signed-in person."""

    url: str
    owner: psycopg.Connection[Any]

    def sql(self, query: str, *params: Any) -> list[tuple[Any, ...]]:
        """Runs SQL as the database owner (setting up data, checking results)."""
        cur = self.owner.execute(query, params or None)
        return cur.fetchall() if cur.description else []

    def one(self, query: str, *params: Any) -> Any:
        rows = self.sql(query, *params)
        return rows[0][0] if rows else None

    def connect(self) -> psycopg.Connection[Any]:
        return psycopg.connect(self.url, autocommit=True)

    def call(
        self,
        auth_uid: uuid.UUID | None,
        function: str,
        conn: psycopg.Connection[Any] | None = None,
        role: str = "authenticated",
        **args: Any,
    ) -> Any:
        """Calls an API function as the API does: role, JWT subject, named arguments."""
        own = conn is None
        conn = conn or self.connect()
        try:
            with conn.transaction():
                conn.execute(f"set local role {role}")
                conn.execute(
                    "select set_config('request.jwt.claim.sub', %s, true)",
                    (str(auth_uid) if auth_uid else "",),
                )
                conn.execute("select set_config('ims.today', %s, true)", (TODAY,))
                names = ", ".join(f"{k} => %({k})s" for k in args)
                values = {
                    k: (Jsonb(v) if isinstance(v, dict) or _is_json_list(v) else v)
                    for k, v in args.items()
                }
                row = conn.execute(f"select public.{function}({names})", values).fetchone()
                return row[0] if row else None
        finally:
            if own:
                conn.close()


@pytest.fixture
def db(server_url: str) -> Iterator[Db]:
    name = f"ims_{uuid.uuid4().hex[:12]}"
    with psycopg.connect(server_url, autocommit=True) as conn:
        conn.execute(f"create database {name} template ims_template")
    url = _with_db(server_url, name)
    owner = psycopg.connect(url, autocommit=True)
    owner.execute("select set_config('ims.today', %s, false)", (TODAY,))
    try:
        yield Db(url, owner)
    finally:
        owner.close()
        with psycopg.connect(server_url, autocommit=True) as conn:
            conn.execute(f"drop database if exists {name} with (force)")


@pytest.fixture
def world(db: Db) -> Any:
    from world import build

    return build(db)


class Refused:
    """``with refused("IMS01", "is grounded"):`` expects a database error with that code
    (and, optionally, words in its message)."""

    def __init__(self, code: str, *words: str) -> None:
        self.code, self.words = code, words
        self.message = ""

    def __enter__(self) -> Refused:
        return self

    def __exit__(self, kind: Any, error: Any, _tb: Any) -> bool:
        if error is None:
            raise AssertionError(f"expected the database to refuse with {self.code}")
        if not isinstance(error, psycopg.Error):
            return False
        self.message = error.diag.message_primary or str(error)
        assert error.sqlstate == self.code, (error.sqlstate, self.message)
        for word in self.words:
            assert word in self.message, (word, self.message)
        return True


def refused(code: str, *words: str) -> Refused:
    return Refused(code, *words)
