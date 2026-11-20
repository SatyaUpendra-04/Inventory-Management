"""The desktop's connection to Supabase, opened with the administrator's own login.

Nothing is stored: the administrator types their username and password at sign-in; the
connection uses the database login ``ims_desk_<username>`` with that password and keeps
it in memory only until sign-out. The database itself lets the login in only while the
IMS person is an active administrator (migration 20261120000010).
"""

from __future__ import annotations

import threading
import time
from dataclasses import dataclass
from datetime import datetime
from typing import Any

import psycopg
import structlog
from sqlalchemy import Engine, create_engine, event, text
from sqlalchemy.exc import DBAPIError, DisconnectionError, OperationalError

from ims.domain.common.errors import RuleViolation
from ims.domain.common.ids import UserId
from ims.domain.identity.lockout import LockoutState
from ims.ports.auth import Verification, VerifyOutcome

log = structlog.get_logger(__name__)
LOGIN_PREFIX = "ims_desk_"


@dataclass(frozen=True, slots=True)
class ConnectionSettings:
    """Where the database is. Not secret: shown in the Supabase dashboard.

    ``host`` is the session pooler (``aws-0-<region>.pooler.supabase.com``) or the
    direct host (``db.<ref>.supabase.co``). With the pooler, ``project_ref`` is added to
    the login name, as Supabase requires.
    """

    host: str
    project_ref: str = ""
    port: int = 5432
    database: str = "postgres"
    require_ssl: bool = True


class NotSignedIn(Exception):
    """The desktop tried to use the database before an administrator signed in."""


class PostgresSession:
    """The signed-in administrator's credentials, and the engine that uses them."""

    def __init__(self, settings: ConnectionSettings, *, engine_url: str | None = None) -> None:
        self._settings = settings
        self._lock = threading.Lock()
        self._login: str | None = None
        self._password: str | None = None
        # ``engine_url`` lets tests point at a local PostgreSQL (login names unchanged).
        # Every round trip to the database crosses the internet, so each costs tens of
        # milliseconds. The repositories write one record per call (ports.repository), so
        # autocommit is safe and saves the BEGIN and COMMIT/ROLLBACK trips; and a
        # connection is checked only after it has sat idle, not before every query.
        self.engine: Engine = create_engine(
            engine_url
            or f"postgresql+psycopg://{settings.host}:{settings.port}/{settings.database}",
            isolation_level="AUTOCOMMIT",
            pool_size=4,
            max_overflow=2,
            pool_recycle=1800,
        )
        event.listen(self.engine, "do_connect", self._credentials)
        event.listen(self.engine, "checkin", _stamp)
        event.listen(self.engine, "checkout", _ping_if_idle)

    # ------------------------------------------------------------------ connection

    def _user(self, login: str) -> str:
        pooled = "pooler.supabase.com" in self._settings.host and self._settings.project_ref
        return f"{login}.{self._settings.project_ref}" if pooled else login

    def _credentials(self, _dialect: Any, _record: Any, _args: Any, params: dict[str, Any]) -> None:
        with self._lock:
            if self._login is None or self._password is None:
                raise NotSignedIn("Sign in first.")
            params["user"] = self._user(self._login)
            params["password"] = self._password
        params.setdefault("connect_timeout", 10)
        params.setdefault("application_name", "IMS desktop")
        if self._settings.require_ssl:
            params.setdefault("sslmode", "require")

    @property
    def signed_in(self) -> bool:
        return self._login is not None

    def open(self, username: str, password: str) -> str | None:
        """Signs in to the database. Returns a message to show, or None when it worked."""
        login = LOGIN_PREFIX + username.strip().lower()
        self.close()
        with self._lock:
            self._login, self._password = login, password
        try:
            with self.engine.connect() as conn:
                allowed = conn.execute(text("select ims.desktop_admin()")).scalar_one()
        except OperationalError as exc:
            self.close()
            if _is_auth_failure(exc):
                return "The username or password is not correct."
            log.warning("database_unreachable", error=str(exc.orig))
            return "Cannot reach the IMS database. Check the internet connection and try again."
        except DBAPIError as exc:
            self.close()
            log.warning("database_refused", error=str(exc.orig))
            return "The username or password is not correct."
        if not allowed:
            self.close()
            return "Only active administrators can use the desktop app. Use the phone app instead."
        log.info("database_signed_in", login=login)
        return None

    def close(self) -> None:
        with self._lock:
            self._login = self._password = None
        self.engine.dispose()

    def set_password(self, new: str) -> None:
        """Sets a new password on the signed-in login (the person checked their current one)."""
        if not self.signed_in:
            raise NotSignedIn("Sign in first.")
        with self.engine.connect() as conn:
            raw: Any = conn.connection.driver_connection  # the psycopg connection
            raw.execute(
                psycopg.sql.SQL("alter role current_user with password {}").format(
                    psycopg.sql.Literal(new)
                )
            )
            raw.commit()
        with self._lock:
            self._password = new
        self.engine.dispose()

    def call(self, statement: str, **params: Any) -> Any:
        """Runs one database function and returns its value. A refusal from the database
        (its own message, code IMS01-IMS05) comes back as a RuleViolation to show as is."""
        try:
            with self.engine.connect() as conn:
                return conn.execute(text(statement), params).scalar()
        except DBAPIError as exc:
            sqlstate = getattr(exc.orig, "sqlstate", "") or ""
            if sqlstate.startswith("IMS"):
                diag = getattr(exc.orig, "diag", None)
                raise RuleViolation(
                    getattr(diag, "message_primary", None) or str(exc.orig)
                ) from exc
            raise

    def credentials(self) -> tuple[str, str]:
        """The signed-in IMS username and password (for a backup the person can open)."""
        with self._lock:
            if self._login is None or self._password is None:
                raise NotSignedIn("Sign in first.")
            return self._login.removeprefix(LOGIN_PREFIX), self._password

    def checks(self, password: str) -> bool:
        with self._lock:
            return self._password is not None and password == self._password


IDLE_CHECK_SECONDS = 30


def _stamp(_dbapi_connection: Any, record: Any) -> None:
    record.info["returned_at"] = time.monotonic()


def _ping_if_idle(dbapi_connection: Any, record: Any, _proxy: Any) -> None:
    """A connection left idle may have been closed by the pooler: check it, and if it is
    gone let the pool open a fresh one (instead of failing the person's action)."""
    returned = record.info.get("returned_at")
    if returned is None or time.monotonic() - returned < IDLE_CHECK_SECONDS:
        return
    try:
        dbapi_connection.execute("select 1")
    except psycopg.Error as exc:
        raise DisconnectionError("stale connection") from exc


def _is_auth_failure(exc: OperationalError) -> bool:
    message = str(exc.orig).lower()
    return (
        "password authentication failed" in message
        or ("role" in message and "does not exist" in message)  # direct connection
        or "user not found" in message  # Supabase's pooler: no such login
    )


class PostgresAuth:
    """The AuthProvider for Supabase mode: the database checks the password.

    People's phone passwords live in Supabase Auth (set by email invitation), and desktop
    logins are given by the project owner, so the desktop never sets other people's
    passwords. Lockout is the database's job.
    """

    def __init__(self, session: PostgresSession) -> None:
        self._session = session
        self._user_id: UserId | None = None

    @property
    def supports_passwords(self) -> bool:
        return False

    def open_session(self, username: str, password: str) -> str | None:
        return self._session.open(username, password)

    def close_session(self) -> None:
        self._user_id = None
        self._session.close()

    def verify(self, user_id: UserId, password: str, now: datetime) -> Verification:
        ok = self._session.signed_in and self._session.checks(password)
        if ok:
            self._user_id = user_id
        return Verification(VerifyOutcome.OK if ok else VerifyOutcome.INVALID)

    def verify_unknown(self, password: str) -> None:
        return None

    def set_password(self, user_id: UserId, password: str) -> None:
        """Your own password here is your desktop login's. Anyone else's (adding them, or
        an administrator's reset) is their phone sign-in, which the database creates or
        updates for an active administrator (migration 20261120000011)."""
        if self._session.signed_in and user_id == self._user_id:
            self._session.set_password(password)  # their own desktop login
            return
        self._session.call("select ims.set_app_password(:id, :password)",
                           id=str(user_id), password=password)  # fmt: skip

    def has_password(self, user_id: UserId) -> bool:
        """True once the person has a phone sign-in account linked."""
        return bool(self._session.call("select ims.has_app_account(:id)", id=str(user_id)))

    def lockout(self, user_id: UserId) -> LockoutState:
        return LockoutState()

    def unlock(self, user_id: UserId) -> None:
        return None
