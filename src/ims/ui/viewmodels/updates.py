"""Settings > About: is there a newer version of the desktop app?"""

from __future__ import annotations

from PySide6.QtCore import Property, QObject, Signal, Slot

from ims.domain.common.versions import is_newer
from ims.ports.updates import UpdateInfo, UpdateSource
from ims.ui.tasks import TaskQueue


class UpdatesViewModel(QObject):
    changed = Signal()

    def __init__(
        self, source: UpdateSource | None, current: str, tasks: TaskQueue,
        parent: QObject | None = None,
    ) -> None:  # fmt: skip
        super().__init__(parent)
        self._source = source
        self._current = current
        self._tasks = tasks
        self._latest: UpdateInfo | None = None
        self._checked = False
        self._checking = False

    def _enabled_get(self) -> bool:
        return self._source is not None

    def _available_get(self) -> bool:
        return self._latest is not None and is_newer(self._latest.version, self._current)

    def _latest_get(self) -> str:
        return self._latest.version if self._latest else ""

    def _url_get(self) -> str:
        return self._latest.url if self._latest else ""

    def _notes_get(self) -> str:
        return self._latest.notes if self._latest else ""

    def _status_get(self) -> str:
        if self._source is None:
            return "Update checks are off (no update address is set)."
        if self._checking:
            return "Checking for updates…"
        if not self._checked:
            return ""
        if self._latest is None:
            return "Could not check for updates right now."
        if self._available_get():
            return f"Version {self._latest.version} is available."
        return "You have the latest version."

    enabled = Property(bool, _enabled_get, notify=changed)
    available = Property(bool, _available_get, notify=changed)
    latest = Property(str, _latest_get, notify=changed)
    url = Property(str, _url_get, notify=changed)
    notes = Property(str, _notes_get, notify=changed)
    status = Property(str, _status_get, notify=changed)

    @Slot()
    def check(self) -> None:
        source = self._source
        if source is None or self._checking:
            return
        self._checking = True
        self.changed.emit()

        def done(info: object) -> None:
            self._latest = info if isinstance(info, UpdateInfo) else None
            self._checking, self._checked = False, True
            self.changed.emit()

        def failed(_error: object) -> None:
            self._latest, self._checking, self._checked = None, False, True
            self.changed.emit()

        self._tasks.submit(source.latest, done, failed, background=True)
