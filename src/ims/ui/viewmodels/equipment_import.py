"""The Import equipment sheet: download the template, choose a file, check it, import it."""

from __future__ import annotations

from pathlib import Path
from typing import Any

from PySide6.QtCore import Property, QObject, QUrl, Signal, Slot
from PySide6.QtGui import QDesktopServices

from ims.application.equipment_import import (
    GridRows,
    ImportPlan,
    ImportResult,
    ImportRow,
    kinds_for_template,
    rows_from_grid,
    summary,
)
from ims.domain.assets.documents import DocumentKind
from ims.domain.common.text import plural
from ims.ui.app_services import Services
from ims.ui.imports import read_grid, write_tags, write_template
from ims.ui.tasks import TaskQueue
from ims.ui.viewmodels.forms import describe_error, local_path
from ims.ui.viewmodels.session import SessionViewModel

SITE_KINDS = {
    "store": "Store", "mine_site": "Mine site", "workshop": "Workshop", "office": "Office",
}  # fmt: skip

DOCUMENT_WORDS = {
    DocumentKind.UIN: "UIN",
    DocumentKind.INSURANCE: "insurance",
    DocumentKind.CALIBRATION: "calibration",
    DocumentKind.TYPE_CERTIFICATE: "type certificate",
    DocumentKind.OTHER: "document",
}


class EquipmentImportViewModel(QObject):
    changed = Signal()
    saved = Signal(str)  # equipment was imported (the equipment list refreshes)
    templateSaved = Signal(str)  # noqa: N815

    def __init__(
        self,
        session: SessionViewModel,
        services: Services,
        tasks: TaskQueue,
        parent: QObject | None = None,
    ) -> None:
        super().__init__(parent)
        self._session = session
        self._sv = services
        self._tasks = tasks
        self._stage = "start"  # start | preview | done
        self._file = ""
        self._source: Path | None = None
        self._grid: GridRows | None = None
        self._plan: ImportPlan | None = None
        self._result: ImportResult | None = None
        self._error = ""
        self._busy = False

    # ------------------------------------------------------------------ helpers

    def _fail(self, exc: BaseException) -> None:
        self._busy = False
        self._error = describe_error(exc)
        self.changed.emit()

    @staticmethod
    def _row(r: ImportRow, imported: bool = False) -> dict[str, Any]:
        if imported:
            kind, label = "success", f"Imported as {r.imported_tag}"
        elif r.status == "ready":
            kind, label = "info", "Ready"
        elif r.status == "exists":
            kind, label = "neutral", f"Already in the app ({r.existing_tag})"
        else:
            kind, label = "danger", "Needs fixing"
        return {
            "row": r.number,
            "statusKind": kind,
            "statusLabel": label,
            "kind": r.kind.name if r.kind else "",
            "tag": r.imported_tag or r.tag or r.existing_tag or r.preview_tag,
            "newTag": not r.tag and not r.existing_tag,
            "serial": r.serial or "",
            "makeModel": " ".join(x for x in (r.make, r.model) if x),
            "site": r.site.code if r.site else "",
            "usage": ", ".join(f"{v:f} {m.value}" for m, v in r.usage.items()),
            "documents": ", ".join(DOCUMENT_WORDS[d.kind] for d in r.documents),
            "problems": r.problems,
            "warnings": [] if imported else r.warnings,
        }

    # ------------------------------------------------------------------ properties

    def _stage_get(self) -> str:
        return self._stage

    def _file_get(self) -> str:
        return self._file

    def _error_get(self) -> str:
        return self._error

    def _busy_get(self) -> bool:
        return self._busy

    def _can_get(self) -> bool:
        return self._session.can("asset.manage")

    def _rows_get(self) -> list[dict[str, Any]]:
        if self._plan is None:
            return []
        done = {id(r) for r in self._result.imported} if self._result else set()
        rows = [self._row(r, id(r) in done) for r in self._plan.rows]
        # Problems first, so they are seen; then the rest in file order.
        return sorted(rows, key=lambda r: (r["statusKind"] != "danger", r["row"]))

    def _counts_get(self) -> dict[str, int]:
        plan = self._plan
        if plan is None:
            return {"ready": 0, "exists": 0, "problem": 0, "imported": 0, "total": 0}
        return {
            "ready": plan.count("ready"),
            "exists": plan.count("exists"),
            "problem": plan.count("problem"),
            "imported": len(self._result.imported) if self._result else 0,
            "total": len(plan.rows),
        }

    def _summary_get(self) -> str:
        if self._plan is None:
            return ""
        if self._result is not None:
            r = self._result
            text = f"Imported {plural(len(r.imported), 'item')}"
            if r.failed:
                text += f"; {plural(len(r.failed), 'row')} could not be imported"
            if r.skipped:
                text += f"; {r.skipped} skipped (already in the app or needing fixes)"
            return text + "."
        if not self._plan.rows:
            return "The file has no rows of equipment under the column names."
        return summary(self._plan)

    def _new_tags(self) -> dict[int, str]:
        """Rows that were given a tag by the import (the file had none for them)."""
        if self._result is None:
            return {}
        return {r.number: r.imported_tag for r in self._result.imported if not r.tag}

    def _can_save_tags_get(self) -> bool:
        return bool(self._new_tags())

    def _ignored_get(self) -> str:
        cols = self._plan.ignored_columns if self._plan else []
        return ", ".join(cols)

    stage = Property(str, _stage_get, notify=changed)
    fileName = Property(str, _file_get, notify=changed)  # noqa: N815
    error = Property(str, _error_get, notify=changed)
    busy = Property(bool, _busy_get, notify=changed)
    canImport = Property(bool, _can_get, notify=changed)  # noqa: N815
    rows = Property(list, _rows_get, notify=changed)
    counts = Property(dict, _counts_get, notify=changed)
    summary = Property(str, _summary_get, notify=changed)
    ignoredColumns = Property(str, _ignored_get, notify=changed)  # noqa: N815
    canSaveTags = Property(bool, _can_save_tags_get, notify=changed)  # noqa: N815

    # ------------------------------------------------------------------ slots

    @Slot()
    def reset(self) -> None:
        self._stage, self._file, self._plan, self._result = "start", "", None, None
        self._source, self._grid = None, None
        self._error, self._busy = "", False
        self.changed.emit()

    @Slot(str)
    def downloadTemplate(self, save_url: str) -> None:  # noqa: N802
        """Writes the template (with this app's kinds and sites) and opens it."""
        path = Path(local_path(save_url))
        if path.suffix.lower() != ".xlsx":
            path = path.with_suffix(".xlsx")
        actor = self._session.actor()

        def work() -> Path:
            kinds = kinds_for_template(self._sv.catalogue.list_item_types(actor))
            sites = [
                (s.code, s.name, SITE_KINDS.get(s.kind.value, s.kind.value))
                for s in self._sv.sites.list_sites(actor)
            ]
            return write_template(path, kinds, sites)

        def done(written: Path) -> None:
            self.templateSaved.emit(f"Saved {written.name}")
            QDesktopServices.openUrl(QUrl.fromLocalFile(str(written)))

        self._tasks.submit(work, done, self._fail)

    @Slot(str)
    def check(self, file_url: str) -> None:
        """Reads the file and checks every row; nothing is saved yet."""
        path = Path(local_path(file_url))
        actor = self._session.actor()
        self._busy, self._error, self._file = True, "", path.name
        self._plan, self._result = None, None
        self.changed.emit()

        def work() -> tuple[GridRows, ImportPlan]:
            grid = rows_from_grid(read_grid(path))
            return grid, self._sv.equipment_import.check(actor, grid)

        def done(checked: tuple[GridRows, ImportPlan]) -> None:
            self._grid, self._plan = checked
            self._source, self._busy, self._stage = path, False, "preview"
            self.changed.emit()

        self._tasks.submit(work, done, self._fail)

    @Slot(str)
    def saveWithTags(self, save_url: str) -> None:  # noqa: N802
        """Saves a copy of the imported file with the new tags filled in, and opens it."""
        source, grid, tags = self._source, self._grid, self._new_tags()
        if source is None or grid is None or not tags:
            return
        target = Path(local_path(save_url))

        def work() -> Path:
            return write_tags(source, target, grid, tags)

        def done(written: Path) -> None:
            self.templateSaved.emit(f"Saved {written.name} with the new tags")
            QDesktopServices.openUrl(QUrl.fromLocalFile(str(written)))

        self._tasks.submit(work, done, self._fail)

    @Slot()
    def importReady(self) -> None:  # noqa: N802
        """Registers every row marked Ready."""
        plan = self._plan
        if plan is None or not plan.count("ready"):
            return
        self._busy, self._error = True, ""
        self.changed.emit()

        def work() -> ImportResult:
            return self._sv.equipment_import.run(self._session.context, plan)

        def done(result: ImportResult) -> None:
            self._result, self._busy, self._stage = result, False, "done"
            self.changed.emit()
            if result.imported:
                self.saved.emit(f"Imported {plural(len(result.imported), 'item')}")

        self._tasks.submit(work, done, self._fail)
