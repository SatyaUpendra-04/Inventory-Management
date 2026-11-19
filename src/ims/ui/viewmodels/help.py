"""The Help page: articles grouped for the sidebar list, the open article, search and F1."""

from __future__ import annotations

from typing import Any

from PySide6.QtCore import Property, QObject, Signal, Slot

from ims.ui.help_docs import GROUPS, Topic, load_topics, search
from ims.ui.viewmodels.session import SessionViewModel


class HelpViewModel(QObject):
    changed = Signal()
    currentChanged = Signal()  # noqa: N815

    def __init__(
        self,
        session: SessionViewModel,
        topics: list[Topic] | None = None,
        parent: QObject | None = None,
    ) -> None:
        super().__init__(parent)
        self._session = session
        self._all = topics if topics is not None else load_topics()
        self._query = ""
        self._current: Topic | None = None
        session.signedIn.connect(self._reset)
        session.signedOut.connect(self._reset)

    # ------------------------------------------------------------------ helpers

    def _admin(self) -> bool:
        return self._session.can("user.manage")

    def _visible(self) -> list[Topic]:
        admin = self._admin()
        return [t for t in self._all if t.visible_to(admin)]

    def _find(self, topic_id: str) -> Topic | None:
        return next((t for t in self._visible() if t.id == topic_id), None)

    def _reset(self) -> None:
        self._query = ""
        self._current = None
        self.changed.emit()
        self.currentChanged.emit()

    @staticmethod
    def _row(t: Topic) -> dict[str, Any]:
        return {"id": t.id, "title": t.title, "summary": t.summary, "group": t.group}

    # ------------------------------------------------------------------ properties

    def _groups_get(self) -> list[dict[str, Any]]:
        visible = self._visible()
        return [
            {"group": g, "topics": [self._row(t) for t in visible if t.group == g]}
            for g in GROUPS
            if any(t.group == g for t in visible)
        ]

    def _results_get(self) -> list[dict[str, Any]]:
        if not self._query.strip():
            return []
        return [
            {**self._row(t), "snippet": snip} for t, snip in search(self._visible(), self._query)
        ]

    def _query_get(self) -> str:
        return self._query

    def _current_get(self) -> dict[str, Any]:
        t = self._current or (self._visible()[0] if self._visible() else None)
        if t is None:
            return {}
        visible = self._visible()
        index = visible.index(t) if t in visible else 0
        following = self._find(t.next) or (visible[index + 1] if index + 1 < len(visible) else None)
        previous = visible[index - 1] if index > 0 else None
        return {
            **self._row(t),
            "blocks": list(t.blocks),
            "next": self._row(following) if following else {},
            "previous": self._row(previous) if previous else {},
            "position": index + 1,
            "count": len(visible),
        }

    groups = Property(list, _groups_get, notify=changed)
    results = Property(list, _results_get, notify=changed)
    query = Property(str, _query_get, notify=changed)
    current = Property(dict, _current_get, notify=currentChanged)

    # ------------------------------------------------------------------ slots

    @Slot(str)
    def open(self, topic_id: str) -> None:
        """Shows an article; an unknown id (or one hidden from this role) shows the first."""
        visible = self._visible()
        self._current = self._find(topic_id) or (visible[0] if visible else None)
        self.currentChanged.emit()

    @Slot(str)
    def setQuery(self, text: str) -> None:  # noqa: N802
        if text != self._query:
            self._query = text
            self.changed.emit()

    @Slot(str, result=str)
    def contextFor(self, section: str) -> str:  # noqa: N802
        """The article that explains this page (F1), or the welcome article."""
        visible = self._visible()
        match = next((t for t in visible if section in t.pages), None)
        return (match or (visible[0] if visible else None) or self._all[0]).id

    @Slot(str, result="QVariantList")
    def find(self, text: str) -> list[dict[str, Any]]:
        """Articles matching a question, for the toolbar search (best few)."""
        return [{**self._row(t), "snippet": snip} for t, snip in search(self._visible(), text, 4)]
