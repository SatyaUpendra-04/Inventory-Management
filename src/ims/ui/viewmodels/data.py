"""Settings > Data: where the data lives and, on the shared database, "Back up now"."""

from __future__ import annotations

from PySide6.QtCore import Property, QObject, Signal, Slot

from ims.ports.backup import DataLocation
from ims.ui.tasks import TaskQueue
from ims.ui.viewmodels.forms import describe_error
from ims.ui.viewmodels.session import SessionViewModel


class DataViewModel(QObject):
    changed = Signal()
    backedUp = Signal(str)  # noqa: N815

    def __init__(
        self,
        session: SessionViewModel,
        location: DataLocation | None,
        tasks: TaskQueue,
        parent: QObject | None = None,
    ) -> None:
        super().__init__(parent)
        self._session = session
        self._location = location
        self._tasks = tasks
        self._busy = False
        self._last = ""
        self._error = ""

    def _shared_get(self) -> bool:
        return self._location is not None and self._location.shared

    def _where_get(self) -> str:
        return self._location.description if self._location else "This PC (a local file)"

    def _folder_get(self) -> str:
        return self._location.backup_folder if self._location else ""

    def _busy_get(self) -> bool:
        return self._busy

    def _last_get(self) -> str:
        return self._last

    def _error_get(self) -> str:
        return self._error

    shared = Property(bool, _shared_get, notify=changed)
    where = Property(str, _where_get, notify=changed)
    folder = Property(str, _folder_get, notify=changed)
    busy = Property(bool, _busy_get, notify=changed)
    last = Property(str, _last_get, notify=changed)
    error = Property(str, _error_get, notify=changed)

    @Slot()
    def backupNow(self) -> None:  # noqa: N802
        location = self._location
        if location is None or self._busy or not self._session.can("user.manage"):
            return
        self._busy, self._error = True, ""
        self.changed.emit()

        def done(path: object) -> None:
            self._busy, self._last = False, str(path)
            self.changed.emit()
            self.backedUp.emit(f"Backup saved: {path}")

        def failed(error: Exception) -> None:
            self._busy, self._error = False, describe_error(error)
            self.changed.emit()

        self._tasks.submit(location.backup, done, failed)
