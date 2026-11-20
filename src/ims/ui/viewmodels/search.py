"""The toolbar search: equipment, projects, people, sites, pages and help in one box.

When the box gets focus, :meth:`prepare` builds a small index in the background (what this
person may see). Typing then filters it in memory, so results appear as you type.
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any

from PySide6.QtCore import Property, QObject, Signal, Slot

from ims.domain.assets.catalogue import Category
from ims.ui.app_services import Services
from ims.ui.tasks import TaskQueue
from ims.ui.viewmodels.equipment import CATEGORY_LABELS, SERVICEABILITY
from ims.ui.viewmodels.help import HelpViewModel
from ims.ui.viewmodels.session import SessionViewModel
from ims.ui.viewmodels.shell import ShellViewModel

PER_GROUP = 5
GROUP_ORDER = ("Pages", "Equipment", "Projects", "People", "Sites", "Help")


@dataclass(frozen=True, slots=True)
class Entry:
    group: str
    title: str
    subtitle: str
    icon: str
    section: str  # page that opens it
    item_id: str  # "" just goes to the page
    haystack: str  # lower-case words to match


def matches(entry: Entry, terms: list[str]) -> int:
    """0 if any term is missing; otherwise a rank (higher is better)."""
    title = entry.title.lower()
    score = 1
    for term in terms:
        if term not in entry.haystack:
            return 0
        if title.startswith(term):
            score += 3
        elif term in title:
            score += 2
    return score


class SearchViewModel(QObject):
    changed = Signal()

    def __init__(
        self,
        session: SessionViewModel,
        services: Services,
        tasks: TaskQueue,
        shell: ShellViewModel,
        help_model: HelpViewModel,
        parent: QObject | None = None,
    ) -> None:
        super().__init__(parent)
        self._session = session
        self._sv = services
        self._tasks = tasks
        self._shell = shell
        self._help = help_model
        self._index: list[Entry] = []
        self._query = ""
        self._results: list[dict[str, Any]] = []
        session.signedOut.connect(self._forget)

    def _forget(self) -> None:
        self._index = []
        self._query = ""
        self._results = []
        self.changed.emit()

    # ------------------------------------------------------------------ index

    @Slot()
    def prepare(self) -> None:
        """Builds the index of what this person may see (in the background)."""
        if self._session.property("stage") != "app":
            return
        actor = self._session.actor()
        can = self._session.can

        def work() -> list[Entry]:
            entries: list[Entry] = []
            if can("asset.view"):
                for s in self._sv.registry.summaries(actor):
                    a, t = s.asset, s.item_type
                    battery = t.category is Category.BATTERY
                    words = [
                        a.asset_tag,
                        a.serial_number or "",
                        a.make or "",
                        a.model or "",
                        t.name,
                        CATEGORY_LABELS[t.category],
                    ]
                    entries.append(
                        Entry(
                            "Equipment",
                            f"{a.asset_tag} · {t.name}",
                            " · ".join(
                                x
                                for x in (
                                    a.serial_number or "",
                                    " ".join(filter(None, (a.make, a.model))),
                                    SERVICEABILITY[s.status.serviceability][1],
                                )
                                if x
                            ),
                            "battery" if battery else "drone",
                            "batteries" if battery else "equipment",
                            str(a.id),
                            " ".join(words).lower(),
                        )
                    )
            if can("project.view"):
                sites = {x.id: x for x in self._sv.sites.list_sites(actor)}
                for p in self._sv.projects.list_projects(actor):
                    site = sites.get(p.site_id)
                    entries.append(
                        Entry(
                            "Projects",
                            f"{p.code} · {p.name}",
                            " · ".join(
                                filter(
                                    None,
                                    (
                                        site.label if site else "",
                                        p.client or "",
                                        p.status.value.title(),
                                    ),
                                )
                            ),
                            "briefcase",
                            "projects",
                            str(p.id),
                            " ".join(
                                (p.code, p.name, p.client or "", site.label if site else "")
                            ).lower(),
                        )
                    )
            if can("user.manage"):
                for u in self._sv.users.list_users(actor):
                    entries.append(
                        Entry(
                            "People",
                            u.full_name,
                            f"@{u.username} · {u.employee_id} · {u.role.value.title()}",
                            "user",
                            "people",
                            str(u.id),
                            " ".join((u.full_name, u.username, u.employee_id)).lower(),
                        )
                    )
            if can("site.view"):
                for x in self._sv.sites.list_sites(actor):
                    entries.append(
                        Entry(
                            "Sites",
                            x.label,
                            " · ".join(
                                filter(
                                    None, (x.kind.value.replace("_", " ").title(), x.region or "")
                                )
                            ),
                            "map-pin",
                            "sites",
                            str(x.id),
                            " ".join((x.code, x.name, x.region or "")).lower(),
                        )
                    )
            return entries

        def done(entries: list[Entry]) -> None:
            self._index = entries
            self._run()

        self._tasks.submit(work, done, lambda _error: None, background=True)

    # ------------------------------------------------------------------ query

    def _pages(self) -> list[Entry]:
        return [
            Entry(
                "Pages",
                str(s["title"]),
                str(s["summary"]),
                str(s["icon"]),
                str(s["key"]),
                "",
                f"{s['title']} {s['group']}".lower(),
            )
            for s in self._shell.property("sections")
        ]

    def _run(self) -> None:
        terms = self._query.lower().split()
        results: list[dict[str, Any]] = []
        if terms:
            for group in GROUP_ORDER:
                if group == "Help":
                    for h in self._help.find(self._query)[:3]:
                        results.append(
                            {
                                "group": "Help",
                                "title": h["title"],
                                "icon": "book",
                                "subtitle": h["summary"],
                                "section": "help",
                                "id": h["id"],
                            }
                        )
                    continue
                pool = self._pages() if group == "Pages" else self._index
                ranked = sorted(
                    ((matches(e, terms), i, e) for i, e in enumerate(pool) if e.group == group),
                    key=lambda r: (-r[0], r[1]),
                )
                for score, _i, e in ranked[:PER_GROUP]:
                    if score:
                        results.append(
                            {
                                "group": e.group,
                                "title": e.title,
                                "icon": e.icon,
                                "subtitle": e.subtitle,
                                "section": e.section,
                                "id": e.item_id,
                            }
                        )
        self._results = results
        self.changed.emit()

    def _results_get(self) -> list[dict[str, Any]]:
        return self._results

    def _query_get(self) -> str:
        return self._query

    results = Property(list, _results_get, notify=changed)
    query = Property(str, _query_get, notify=changed)

    @Slot(str)
    def setQuery(self, text: str) -> None:  # noqa: N802
        self._query = text
        self._run()

    @Slot(int)
    def choose(self, index: int) -> None:
        """Opens a result: its page, and the item on it."""
        if 0 <= index < len(self._results):
            r = self._results[index]
            if r["section"] == "help":
                self._help.open(r["id"])
            self._shell.open(r["section"], r["id"])
            self._query = ""
            self._results = []
            self.changed.emit()
