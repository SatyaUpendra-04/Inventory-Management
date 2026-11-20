"""The ims tables on PostgreSQL (Supabase), seen exactly as the SQLite tables are.

The repositories in ``ims.adapters.sqlite.repositories`` read and write plain strings:
UUIDs, ISO dates and times, decimals as text, lists as JSON text. On PostgreSQL the same
columns have proper types (uuid, date, timestamptz, numeric, uuid[], jsonb ...). Each
column here carries a :class:`PgValue` type that converts between the two, so the very
same, tested repositories run on both databases.
"""

from __future__ import annotations

import json
import uuid
from datetime import UTC, date, datetime, time
from decimal import Decimal
from types import SimpleNamespace
from typing import Any

from sqlalchemy import (
    Boolean,
    Column,
    Date,
    DateTime,
    Dialect,
    Integer,
    MetaData,
    Numeric,
    Table,
    Text,
    Time,
)
from sqlalchemy.dialects.postgresql import ARRAY, JSONB, UUID
from sqlalchemy.types import TypeDecorator, TypeEngine

from ims.adapters.postgres.column_types import COLUMN_TYPES
from ims.adapters.sqlite import schema as sqlite_schema

SCHEMA = "ims"


def _ts(value: datetime) -> str:
    return value.astimezone(UTC).isoformat().replace("+00:00", "Z")


class PgValue(TypeDecorator[Any]):
    """A PostgreSQL column that the repositories see as the SQLite string they expect."""

    impl = Text
    cache_ok = True

    def __init__(self, udt: str) -> None:
        super().__init__()
        self.udt = udt

    def load_dialect_impl(self, dialect: Dialect) -> TypeEngine[Any]:
        impls: dict[str, TypeEngine[Any]] = {
            "uuid": UUID(as_uuid=True),
            "date": Date(),
            "timestamptz": DateTime(timezone=True),
            "time": Time(),
            "numeric": Numeric(asdecimal=True),
            "int4": Integer(),
            "bool": Boolean(),
            "jsonb": JSONB(),
            "_uuid": ARRAY(UUID(as_uuid=True)),
            "_text": ARRAY(Text()),
        }
        return dialect.type_descriptor(impls.get(self.udt, Text()))

    def process_bind_param(self, value: Any, dialect: Dialect) -> Any:
        if value is None or not isinstance(value, str):
            return value  # already the right Python type (ints, booleans) or empty
        match self.udt:
            case "uuid":
                return uuid.UUID(value)
            case "date":
                return date.fromisoformat(value)
            case "timestamptz":
                return datetime.fromisoformat(value)
            case "time":
                return time.fromisoformat(value)
            case "numeric":
                return Decimal(value)
            case "jsonb":
                return json.loads(value)
            case "_uuid":
                return [uuid.UUID(v) for v in json.loads(value)]
            case "_text":
                return [v for v in value.split(",") if v]
        return value

    def process_result_value(self, value: Any, dialect: Dialect) -> Any:
        if value is None:
            return None
        match self.udt:
            case "uuid":
                return str(value)
            case "date" | "time":
                return value.isoformat()
            case "timestamptz":
                return _ts(value)
            case "numeric":
                return str(value)
            case "jsonb":
                return json.dumps(value)
            case "_uuid":
                return json.dumps([str(v) for v in value])
            case "_text":
                return ",".join(sorted(value))
        return value


def _column_type(plain: dict[str, TypeEngine[Any]], udt: str) -> TypeEngine[Any]:
    return plain.get(udt) or PgValue(udt)


def postgres_tables() -> SimpleNamespace:
    """The ims tables under the same attribute names as the SQLite schema module."""
    metadata = MetaData(schema=SCHEMA)
    tables: dict[str, Table] = {}
    for name, value in vars(sqlite_schema).items():
        if (
            not isinstance(value, Table) or value.name == "local_credentials"
        ):  # Supabase Auth instead
            continue
        types = COLUMN_TYPES.get(value.name, {})
        plain: dict[str, TypeEngine[Any]] = {"bool": Boolean(), "int4": Integer()}  # as is
        tables[name] = Table(
            value.name,
            metadata,
            *(
                Column(
                    c.name,
                    _column_type(plain, types.get(c.name, "text")),
                    primary_key=c.primary_key,
                    nullable=c.nullable,
                )
                for c in value.columns
            ),
        )
    return SimpleNamespace(**tables, metadata=metadata)
