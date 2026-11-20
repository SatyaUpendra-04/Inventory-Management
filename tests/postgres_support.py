"""A PostgreSQL database shaped like the Supabase project, for the desktop's tests.

Set ``IMS_TEST_PG_URL`` to a PostgreSQL server where you may create databases (CI uses
a postgres service; locally, any PostgreSQL 15+). Without it the PostgreSQL tests skip.
Each test gets a fresh copy of a template built once from the IMS-app migrations.
"""

from __future__ import annotations

import os
import uuid
from collections.abc import Iterator
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
SUPABASE = ROOT / "IMS-app" / "supabase"
TEMPLATE = "ims_desktop_template"


def server_url() -> str | None:
    return os.environ.get("IMS_TEST_PG_URL") or None


def _with_db(url: str, name: str) -> str:
    base = url.split("?")[0].rpartition("/")[0]
    return f"{base}/{name}"


def _build_template(url: str) -> None:
    import psycopg

    with psycopg.connect(url, autocommit=True) as conn:
        if conn.execute("select 1 from pg_database where datname = %s", (TEMPLATE,)).fetchone():
            return
        conn.execute(f"create database {TEMPLATE}")
    with psycopg.connect(_with_db(url, TEMPLATE), autocommit=True) as conn:
        stub = (SUPABASE / "tests" / "supabase_stub.sql").read_text(encoding="utf-8")
        if conn.execute("select 1 from pg_roles where rolname = 'authenticated'").fetchone():
            # roles are cluster-wide and already there; the rest of the stub is per database
            stub = "\n".join(x for x in stub.splitlines() if not x.startswith("create role"))
        conn.execute(stub)
        for migration in sorted((SUPABASE / "migrations").glob("*.sql")):
            conn.execute(migration.read_text(encoding="utf-8"))


@pytest.fixture
def pg_url() -> Iterator[str]:
    """A fresh, migrated database; yields its URL (as the server's superuser)."""
    url = server_url()
    if url is None:
        pytest.skip("IMS_TEST_PG_URL is not set")
    import psycopg

    _build_template(url)
    name = f"ims_desk_{uuid.uuid4().hex[:10]}"
    with psycopg.connect(url, autocommit=True) as conn:
        conn.execute(f"create database {name} template {TEMPLATE}")
    try:
        yield _with_db(url, name)
    finally:
        with psycopg.connect(url, autocommit=True) as conn:
            conn.execute(f"drop database if exists {name} with (force)")


def sqlalchemy_url(url: str) -> str:
    return url.replace("postgresql://", "postgresql+psycopg://", 1)
