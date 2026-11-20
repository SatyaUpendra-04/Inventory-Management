"""Reports page and dashboard: tables for the screen, the same tables for Excel and PDF."""

from __future__ import annotations

from collections.abc import Sequence
from datetime import date
from decimal import ROUND_HALF_UP, Decimal
from pathlib import Path
from typing import Any

from PySide6.QtCore import Property, QObject, QUrl, Signal, Slot
from PySide6.QtGui import QDesktopServices

from ims.application.context import Actor
from ims.application.reports import Dashboard, ReportService
from ims.domain.reporting import FinancialYear, financial_year
from ims.ui.app_services import Services
from ims.ui.exports import Cell, Table, write_pdf, write_xlsx
from ims.ui.tasks import TaskQueue
from ims.ui.viewmodels.forms import describe_error, local_path
from ims.ui.viewmodels.projects import hours_text
from ims.ui.viewmodels.session import SessionViewModel

REPORTS = {
    "pilots": "Pilot hours",
    "surveyors": "Surveyor work",
    "projects": "Projects",
    "gcp": "GCP banner forecast",
    "predictive": "Predictive maintenance",
}
CERTIFICATE = {"valid": "Valid", "expiring": "Expiring", "expired": "Expired", "none": "None"}
CATEGORY = {
    "drone": "Drones",
    "drone_component": "Drone parts",
    "battery": "Batteries",
    "gnss": "GNSS & controllers",
    "field_electronics": "Field electronics",
    "survey_accessory": "Survey accessories",
    "data_media": "Data media",
}


def _h(value: Decimal) -> Decimal:
    return value.quantize(Decimal("0.01"), ROUND_HALF_UP)


def _text(value: Cell) -> str:
    if value is None:
        return "—"
    if isinstance(value, Decimal):
        return f"{value.normalize():f}" if value == value.to_integral_value() else f"{value:f}"
    if isinstance(value, date):
        return value.strftime("%d %b %Y")
    return str(value)


class ReportsViewModel(QObject):
    changed = Signal()
    dashboardChanged = Signal()  # noqa: N815
    exported = Signal(str)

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
        self._kind = "pilots"
        self._year: FinancialYear | None = None
        self._years: list[FinancialYear] = []
        self._table: Table | None = None
        self._export: list[Table] = []
        self._spark: list[list[float]] = []
        self._error = ""
        self._busy = False
        self._dashboard: dict[str, Any] = {}
        session.signedIn.connect(self.refreshDashboard)

    # ------------------------------------------------------------------ properties

    def _error_get(self) -> str:
        return self._error

    def _kind_get(self) -> str:
        return self._kind

    def _kinds_get(self) -> list[dict[str, str]]:
        return [{"value": k, "label": v} for k, v in REPORTS.items()]

    def _years_get(self) -> list[dict[str, str]]:
        return [{"value": y.start.isoformat(), "label": y.label} for y in self._years]

    def _year_get(self) -> str:
        return self._year.start.isoformat() if self._year else ""

    def _table_get(self) -> dict[str, Any]:
        t = self._table
        if t is None:
            return {}
        return {
            "title": t.title,
            "note": t.note,
            "headers": list(t.headers),
            "numeric": sorted(t.numeric),
            "rows": [[_text(v) for v in row] for row in t.rows],
            "spark": self._spark,
            "sparkLabels": [m.strftime("%b") for m in self._year.months()] if self._year else [],
        }

    def _dashboard_get(self) -> dict[str, Any]:
        return self._dashboard

    def _can_report_get(self) -> bool:
        return self._session.can("report.view")

    error = Property(str, _error_get, notify=changed)
    kind = Property(str, _kind_get, notify=changed)
    kinds = Property(list, _kinds_get, constant=True)
    years = Property(list, _years_get, notify=changed)
    year = Property(str, _year_get, notify=changed)
    table = Property(dict, _table_get, notify=changed)
    dashboard = Property(dict, _dashboard_get, notify=dashboardChanged)
    canReport = Property(bool, _can_report_get, notify=changed)  # noqa: N815

    # ------------------------------------------------------------------ reports

    def _fail(self, exc: BaseException) -> None:
        self._error = describe_error(exc)
        self.changed.emit()

    @Slot(str)
    def setKind(self, kind: str) -> None:  # noqa: N802
        self._kind = kind if kind in REPORTS else "pilots"
        self.refresh()

    @Slot(str)
    def setYear(self, start_iso: str) -> None:  # noqa: N802
        self._year = financial_year(date.fromisoformat(start_iso))
        self.refresh()

    @Slot()
    def refresh(self) -> None:
        if not self._session.can("report.view"):
            return
        actor = self._session.actor()
        kind = self._kind

        def work() -> tuple[list[FinancialYear], FinancialYear, list[Table], list[list[float]]]:
            years = self._sv.reports.years(actor)
            year = self._year or self._sv.reports.current_year()
            tables, spark = self._build(self._sv.reports, actor, kind, year)
            return years, year, tables, spark

        def done(
            result: tuple[list[FinancialYear], FinancialYear, list[Table], list[list[float]]],
        ) -> None:
            self._years, self._year, self._export, self._spark = result
            self._table = self._export[0] if self._export else None
            self._error = ""
            self.changed.emit()

        self._tasks.submit(work, done, self._fail, background=True)

    def _build(
        self, reports: ReportService, actor: Actor, kind: str, year: FinancialYear
    ) -> tuple[list[Table], list[list[float]]]:
        months = [m.strftime("%b %Y") for m in year.months()]
        if kind == "pilots":
            rows = reports.pilot_stats(actor, year)
            main = Table(
                f"Pilot hours, {year.label}",
                [
                    "Pilot",
                    "Role",
                    "Flights",
                    "Hours",
                    "Landings",
                    "Images",
                    "Projects",
                    "Drones flown",
                    "DGCA certificate",
                    "Expires",
                ],
                [
                    [
                        r.user.full_name,
                        r.user.role.value.title(),
                        r.flights,
                        _h(r.hours),
                        r.landings,
                        r.images,
                        r.projects,
                        ", ".join(r.drones) or "—",
                        CERTIFICATE[r.certificate],
                        r.user.licence.expires_on if r.user.licence else None,
                    ]
                    for r in rows
                ],
                note="Flights logged in the app; cancelled logs excluded.",
                numeric=frozenset({2, 3, 4, 5, 6}),
            )
            monthly = Table(
                f"Pilot hours by month, {year.label}",
                ["Pilot", *months, "Total"],
                [[r.user.full_name, *(_h(h) for h in r.by_month), _h(r.hours)] for r in rows],
                numeric=frozenset(range(1, 14)),
            )
            return [main, monthly], [[float(h) for h in r.by_month] for r in rows]
        if kind == "surveyors":
            srows = reports.surveyor_stats(actor, year)
            main = Table(
                f"Surveyor work, {year.label}",
                [
                    "Surveyor",
                    "Sessions",
                    "Hours",
                    "Area (ha)",
                    "Points",
                    "Avg fix rate (%)",
                    "Projects",
                ],
                [
                    [
                        r.user.full_name,
                        r.sessions,
                        _h(r.hours),
                        r.area_ha,
                        r.points,
                        r.fix_rate,
                        r.projects,
                    ]
                    for r in srows
                ],
                numeric=frozenset({1, 2, 3, 4, 5, 6}),
            )
            monthly = Table(
                f"Survey hours by month, {year.label}",
                ["Surveyor", *months, "Total"],
                [[r.user.full_name, *(_h(h) for h in r.by_month), _h(r.hours)] for r in srows],
                numeric=frozenset(range(1, 14)),
            )
            return [main, monthly], [[float(h) for h in r.by_month] for r in srows]
        if kind == "projects":
            prows = reports.project_stats(actor, year)
            table = Table(
                f"Projects, {year.label}",
                [
                    "Project",
                    "Name",
                    "Site",
                    "Status",
                    "Starts",
                    "Items used",
                    "Flights",
                    "Flight hours",
                    "Images",
                    "Survey hours",
                    "Area (ha)",
                    "Points",
                    "Avg fix rate (%)",
                    "GCP issued",
                    "GCP back",
                    "GCP used",
                ],
                [
                    [
                        r.project.code,
                        r.project.name,
                        r.site,
                        r.project.status.value.title(),
                        r.project.starts_on,
                        r.items_used,
                        r.flights,
                        _h(r.flight_hours),
                        r.images,
                        _h(r.survey_hours),
                        r.area_ha,
                        r.points,
                        r.fix_rate,
                        r.gcp_issued,
                        r.gcp_returned,
                        r.gcp_consumed,
                    ]
                    for r in prows
                ],
                numeric=frozenset(range(5, 16)),
            )
            return [table], []
        if kind == "gcp":
            today = self._sv.clock.today()
            frows = reports.gcp_forecast(actor)
            table = Table(
                "GCP banner forecast",
                [
                    "Store",
                    "On hand",
                    "Booked",
                    "Free",
                    "Used per week",
                    "Days left",
                    "Runs out",
                    "Reorder level",
                ],
                [
                    [
                        r.name,
                        r.forecast.on_hand,
                        r.forecast.booked,
                        r.forecast.free,
                        (r.forecast.used_per_day * 7).quantize(Decimal("0.1"), ROUND_HALF_UP),
                        r.forecast.days_left,
                        date.fromordinal(today.toordinal() + r.forecast.days_left)
                        if r.forecast.days_left is not None
                        else None,
                        r.reorder_level,
                    ]
                    for r in frows
                ],
                note="Rate from banners used or left on site over the last 90 days; booked "
                "banners are already counted out.",
                numeric=frozenset({1, 2, 3, 4, 5, 7}),
            )
            return [table], []
        prow = reports.predictions(actor)
        table = Table(
            "Predictive maintenance",
            [
                "Item",
                "Kind",
                "Risk",
                "Why",
                "Next task",
                "Due in (days)",
                "Usage rate",
                "Battery health trend",
            ],
            [
                [
                    r.asset.asset_tag,
                    r.item_type.name,
                    r.score,
                    r.reason,
                    r.next_task or "—",
                    r.next_in_days,
                    r.rate or "—",
                    r.battery_trend or "—",
                ]
                for r in prow
            ],
            note="Due dates projected from each item's use over the last 60 days. Risk 100 means "
            "it must not be used.",
            numeric=frozenset({2, 5}),
        )
        return [table], []

    @Slot(str, str)
    def export(self, fmt: str, save_url: str) -> None:
        """Writes the current report as ``xlsx`` or ``pdf`` and opens it."""
        tables = list(self._export)
        if not tables:
            self._fail(ValueError("Open a report first."))
            return
        path = Path(local_path(save_url))
        title = REPORTS[self._kind]
        subtitle = (
            self._year.label
            if self._year and self._kind in {"pilots", "surveyors", "projects"}
            else (f"As of {self._sv.clock.today():%d %b %Y}")
        )

        def work() -> Path:
            if fmt == "pdf":
                return write_pdf(path, title, subtitle, tables)
            return write_xlsx(path, title, subtitle, tables)

        def done(written: Path) -> None:
            self.exported.emit(f"Saved {written.name}")
            QDesktopServices.openUrl(QUrl.fromLocalFile(str(written)))

        self._tasks.submit(work, done, self._fail)

    # ------------------------------------------------------------------ dashboard

    @Slot()
    def refreshDashboard(self) -> None:  # noqa: N802
        if not self._session.can("asset.view"):
            return
        actor = self._session.actor()

        def work() -> dict[str, Any]:
            board = self._sv.reports.dashboard(actor)
            risks = [p for p in self._sv.reports.predictions(actor) if p.score >= 40][:6]
            return self._board(board, risks)

        def done(board: dict[str, Any]) -> None:
            self._dashboard = board
            self.dashboardChanged.emit()

        self._tasks.submit(work, done, self._fail, background=True)

    def _board(self, b: Dashboard, risks: Sequence[Any]) -> dict[str, Any]:
        peak = max((float(h) for _, h in b.hours_by_month), default=0.0) or 1.0
        gcp = b.gcp
        return {
            "total": b.total,
            "available": b.available,
            "availability": round(100 * b.available / b.total) if b.total else 0,
            "out": b.out,
            "inMaintenance": b.in_maintenance,
            "grounded": b.grounded,
            "openDefects": b.open_defects,
            "overdue": b.overdue_tasks,
            "projectsActive": b.projects_active,
            "hours30": hours_text(b.flight_hours_30d) if b.flight_hours_30d else "0 min",
            "utilisation": int(b.utilisation),
            "categories": [
                {"label": CATEGORY.get(k, k), "count": v}
                for k, v in sorted(b.by_category.items(), key=lambda kv: -kv[1])
            ],
            "categoryPeak": max(b.by_category.values(), default=0),
            "months": [
                {
                    "label": m.strftime("%b"),
                    "hours": float(h),
                    "share": float(h) / peak,
                    "text": f"{h.normalize():f} h" if h else "",
                }
                for m, h in b.hours_by_month
            ],
            "gcpOnHand": gcp.on_hand if gcp else 0,
            "gcpFree": gcp.free if gcp else 0,
            "gcpDays": gcp.days_left if gcp and gcp.days_left is not None else -1,
            "risks": [
                {
                    "tag": r.asset.asset_tag,
                    "type": r.item_type.name,
                    "score": r.score,
                    "reason": r.reason,
                    "kind": "danger" if r.score >= 75 else "warning",
                }
                for r in risks
            ],
            "upcoming": [{"when": d.strftime("%d %b"), "what": t} for d, t in b.upcoming],
        }
