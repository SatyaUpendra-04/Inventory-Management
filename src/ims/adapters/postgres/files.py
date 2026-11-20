"""Files on the shared database (ims.files), with a copy on this PC as a cache.

* ``put`` stores the file in the database (once: the name is the content's hash) and
  keeps a local copy.
* ``get`` answers from the local copy when there is one, else reads the database and
  keeps a copy. A file that is only on this PC (added before the shared database, or
  while it could not be reached) is uploaded the first time it is read, so it reaches
  everyone without a separate step.
"""

from __future__ import annotations

import threading

import structlog
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError

from ims.adapters.files import LocalFileStore, _ref
from ims.adapters.postgres.session import PostgresSession
from ims.domain.files import FileKind
from ims.ports.files import FILE_REF

log = structlog.get_logger(__name__)

_INSERT = text(
    "insert into ims.files (ref, kind, size, content) values (:ref, :kind, :size, :content) "
    "on conflict (ref) do nothing"
)


class PostgresFileStore:
    def __init__(self, session: PostgresSession, cache: LocalFileStore) -> None:
        self._session = session
        self._cache = cache
        self._shared: set[str] = set()  # refs known to be in the database
        self._lock = threading.Lock()

    def put(self, content: bytes, kind: FileKind) -> str:
        ref = self._cache.put(content, kind)
        self._upload(ref, kind, content)
        return ref

    def get(self, ref: str) -> bytes | None:
        if not FILE_REF.match(ref):
            return None
        local = self._cache.get(ref)
        if local is not None:
            if self._session.signed_in and ref not in self._shared:
                self._share_quietly(ref, local)
            return local
        if not self._session.signed_in:
            return None
        with self._session.engine.connect() as conn:
            content = conn.execute(
                text("select content from ims.files where ref = :ref"), {"ref": ref}
            ).scalar()
        if content is None:
            return None
        data = bytes(content)
        self._cache.put(data, FileKind(ref.rsplit(".", 1)[1]))
        with self._lock:
            self._shared.add(ref)
        return data

    def _upload(self, ref: str, kind: FileKind, content: bytes) -> None:
        with self._session.engine.connect() as conn:
            conn.execute(
                _INSERT, {"ref": ref, "kind": kind.value, "size": len(content), "content": content}
            )
        with self._lock:
            self._shared.add(ref)

    def _share_quietly(self, ref: str, content: bytes) -> None:
        """Uploads a file found only on this PC; a failure only means trying again later."""
        if _ref(content, FileKind(ref.rsplit(".", 1)[1])) != ref:
            return  # a damaged local copy is never shared
        try:
            self._upload(ref, FileKind(ref.rsplit(".", 1)[1]), content)
            log.info("file_shared", ref=ref)
        except SQLAlchemyError as exc:
            log.warning("file_share_failed", ref=ref, error=str(exc))
