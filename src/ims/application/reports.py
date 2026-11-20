"""Management reports, forecasts and the fleet dashboard.

Every figure is calculated from the ledgers and records; nothing here is stored, so a
report always agrees with the rest of the app.
"""

from __future__ import annotations

from collections import Counter
from dataclasses import dataclass, field
from datetime import date, timedelta
from decimal import ROUND_HALF_UP, Decimal

from ims.application.airworthiness import battery_state_of, grounding_reasons, task_states
from ims.application.context import Actor
from ims.application.preload import preloaded
from ims.domain.assets.asset import Asset
from ims.domain.assets.catalogue import Category, ItemType, Meter, TrackingMode
from ims.domain.assets.status import USABLE, Custody, Serviceability, replay
from ims.domain.batteries import policy_id
from ims.domain.common.ids import AssetId, LocationId
from ims.domain.common.text import plural
from ims.domain.identity.roles import Permission
from ims.domain.identity.user import User
from ims.domain.maintenance.defects import DefectState
from ims.domain.operations.deployment import DeploymentState
from ims.domain.operations.project import Project
from ims.domain.operations.reservation import ReservationStatus
from ims.domain.reporting import (
    GCP_WINDOW_DAYS,
    FinancialYear,
    StockForecast,
    due_signal,
    financial_year,
    health_trend,
    month_key,
    predicted_days,
    risk,
    stock_forecast,
    usage_rate,
)
from ims.domain.stock.ledger import MovementKind, position
from ims.ports.clock import Clock
from ims.ports.repository import Storage

ZERO = Decimal(0)


@dataclass(frozen=True, slots=True)
class PilotStats:
    user: User
    flights: int
    hours: Decimal
    landings: int
    images: int
    by_month: list[Decimal]  # twelve months, April first
    drones: list[str]  # make and model (or kind) of each drone flown
    projects: int
    certificate: str  # valid | expiring | expired | none


@dataclass(frozen=True, slots=True)
class SurveyorStats:
    user: User
    sessions: int
    hours: Decimal
    area_ha: Decimal
    points: int
    fix_rate: Decimal | None  # average over sessions that recorded one
    by_month: list[Decimal]
    projects: int


@dataclass(frozen=True, slots=True)
class ProjectStats:
    project: Project
    site: str
    items_used: int
    flights: int
    flight_hours: Decimal
    images: int
    sessions: int
    survey_hours: Decimal
    area_ha: Decimal
    points: int
    fix_rate: Decimal | None
    gcp_issued: int
    gcp_returned: int
    gcp_consumed: int


@dataclass(frozen=True, slots=True)
class StoreForecast:
    location_id: LocationId | None  # None for the total across stores
    name: str
    forecast: StockForecast
    reorder_level: int | None


@dataclass(frozen=True, slots=True)
class Prediction:
    asset: Asset
    item_type: ItemType
    score: int
    reason: str
    next_task: str
    next_in_days: int | None
    rate: str  # e.g. "1.2 h/day"
    battery_trend: str  # e.g. "-1.5 pts / month, limit in ~120 days"


@dataclass(frozen=True, slots=True)
class Dashboard:
    total: int
    by_category: dict[str, int]
    available: int
    out: int
    in_maintenance: int
    grounded: int
    open_defects: int
    overdue_tasks: int
    projects_active: int
    flight_hours_30d: Decimal
    hours_by_month: list[tuple[date, Decimal]]  # last twelve months
    utilisation: Decimal  # share of drones and receivers used in the last 30 days
    gcp: StockForecast | None
    upcoming: list[tuple[date, str]] = field(default_factory=list)  # next bookings


def _avg(values: list[Decimal]) -> Decimal | None:
    if not values:
        return None
    return (sum(values, ZERO) / len(values)).quantize(Decimal("0.1"), ROUND_HALF_UP)


class ReportService:
    def __init__(self, storage: Storage, clock: Clock) -> None:
        self._s = storage
        self._clock = clock

    def current_year(self) -> FinancialYear:
        return financial_year(self._clock.today())

    def years(self, actor: Actor) -> list[FinancialYear]:
        """Financial years that have any flights, surveys or projects, newest first."""
        actor.require(Permission.REPORT_VIEW)
        days = [s.flown_on for s in self._s.sorties.list()]
        days += [v.surveyed_on for v in self._s.survey_sessions.list()]
        days += [p.starts_on for p in self._s.projects.list()]
        years = {financial_year(d).start for d in days} | {self.current_year().start}
        return [financial_year(start) for start in sorted(years, reverse=True)]

    # ------------------------------------------------------------------ people

    def pilot_stats(self, actor: Actor, year: FinancialYear) -> list[PilotStats]:
        actor.require(Permission.REPORT_VIEW)
        today = self._clock.today()
        months = year.months()
        assets = {a.id: a for a in self._s.assets.list(include_deleted=True)}
        types = {t.id: t for t in self._s.item_types.list(include_inactive=True)}
        flights = [s for s in self._s.sorties.list() if not s.is_void and year.contains(s.flown_on)]
        rows = []
        for user in self._s.users.list():
            mine = [s for s in flights if s.pilot_id == user.id]
            if not mine and user.licence is None:
                continue
            by_month = [ZERO] * 12
            for s in mine:
                by_month[months.index(month_key(s.flown_on))] += s.hours
            drones: Counter[str] = Counter()
            for s in mine:
                drone = assets.get(s.drone_id)
                if drone is not None:
                    label = " ".join(p for p in (drone.make, drone.model) if p) or (
                        types[drone.item_type_id].name if drone.item_type_id in types else "Drone"
                    )
                    drones[label] += 1
            rows.append(
                PilotStats(
                    user=user,
                    flights=len(mine),
                    hours=sum((s.hours for s in mine), ZERO),
                    landings=sum(s.landings for s in mine),
                    images=sum(s.images for s in mine),
                    by_month=by_month,
                    drones=[d for d, _ in drones.most_common()],
                    projects=len({s.project_id for s in mine}),
                    certificate=user.licence.status_on(today) if user.licence else "none",
                )
            )
        return sorted(rows, key=lambda r: (-r.hours, r.user.full_name))

    def surveyor_stats(self, actor: Actor, year: FinancialYear) -> list[SurveyorStats]:
        actor.require(Permission.REPORT_VIEW)
        months = year.months()
        sessions = [
            v
            for v in self._s.survey_sessions.list()
            if not v.is_void and year.contains(v.surveyed_on)
        ]
        rows = []
        for user in self._s.users.list():
            mine = [v for v in sessions if v.surveyor_id == user.id]
            if not mine:
                continue
            by_month = [ZERO] * 12
            for v in mine:
                by_month[months.index(month_key(v.surveyed_on))] += v.hours
            rows.append(
                SurveyorStats(
                    user=user,
                    sessions=len(mine),
                    hours=sum((v.hours for v in mine), ZERO),
                    area_ha=sum((v.area_ha or ZERO for v in mine), ZERO),
                    points=sum(v.points for v in mine),
                    fix_rate=_avg([v.fix_rate for v in mine if v.fix_rate is not None]),
                    by_month=by_month,
                    projects=len({v.project_id for v in mine}),
                )
            )
        return sorted(rows, key=lambda r: (-r.hours, r.user.full_name))

    # ------------------------------------------------------------------ projects

    def project_stats(self, actor: Actor, year: FinancialYear) -> list[ProjectStats]:
        actor.require(Permission.REPORT_VIEW)
        sites = {s.id: s.label for s in self._s.sites.list(include_deleted=True)}
        rows = []
        for project in self._s.projects.list():
            ends = project.ends_on or project.starts_on
            if ends < year.start or project.starts_on > year.end:
                continue
            deployments = [
                d
                for d in self._s.deployments.for_project(project.id)
                if d.state in {DeploymentState.OUT, DeploymentState.RETURNED}
            ]
            flights = [s for s in self._s.sorties.for_project(project.id) if not s.is_void]
            sessions = [v for v in self._s.survey_sessions.for_project(project.id) if not v.is_void]
            rows.append(
                ProjectStats(
                    project=project,
                    site=sites.get(project.site_id, ""),
                    items_used=len({a for d in deployments for a in d.asset_ids}),
                    flights=len(flights),
                    flight_hours=sum((s.hours for s in flights), ZERO),
                    images=sum(s.images for s in flights),
                    sessions=len(sessions),
                    survey_hours=sum((v.hours for v in sessions), ZERO),
                    area_ha=sum((v.area_ha or ZERO for v in sessions), ZERO),
                    points=sum(v.points for v in sessions),
                    fix_rate=_avg([v.fix_rate for v in sessions if v.fix_rate is not None]),
                    gcp_issued=sum(d.gcp_quantity for d in deployments),
                    gcp_returned=sum(d.gcp_returned for d in deployments),
                    gcp_consumed=sum(d.gcp_consumed for d in deployments),
                )
            )
        return sorted(rows, key=lambda r: (r.project.starts_on, r.project.code), reverse=True)

    # ------------------------------------------------------------------ GCP forecast

    def gcp_forecast(self, actor: Actor) -> list[StoreForecast]:
        """Days until each store (and the total) runs out at the recent rate of use."""
        actor.require(Permission.STOCK_VIEW)
        gcp = next(
            (t for t in self._s.item_types.list() if t.tracking is TrackingMode.CONSUMABLE), None
        )
        if gcp is None:
            return []
        today = self._clock.today()
        since = today - timedelta(days=GCP_WINDOW_DAYS)
        movements = self._s.stock.for_item_type(gcp.id)
        stock = position(movements)
        used: Counter[LocationId] = Counter()
        for m in movements:
            if m.kind is MovementKind.CONSUMED and m.recorded_at.date() > since:
                used[m.location_id] += m.quantity
        booked: Counter[LocationId] = Counter()
        for r in self._s.reservations.list():
            if r.is_live and r.gcp_site_id is not None:
                booked[r.gcp_site_id] += r.gcp_quantity
        levels = {
            lv.location_id: lv.level
            for lv in self._s.reorder_levels.list()
            if lv.item_type_id == gcp.id
        }
        sites = {s.id: s.label for s in self._s.sites.list(include_deleted=True)}
        stores = sorted(
            set(stock.on_hand) | set(used) | set(booked), key=lambda s: sites.get(s, "")
        )
        rows = [
            StoreForecast(
                s,
                sites.get(s, "Unknown store"),
                stock_forecast(stock.on_hand_at(s), booked[s], used[s]),
                levels.get(s),
            )
            for s in stores
        ]
        if rows:
            total = stock_forecast(
                sum(stock.on_hand.values()), sum(booked.values()), sum(used.values())
            )
            rows.insert(0, StoreForecast(None, "All stores", total, None))
        return rows

    # ------------------------------------------------------------------ predictive

    def predictions(self, actor: Actor) -> list[Prediction]:
        """Risk score per item, with the next task and its predicted date, worst first."""
        actor.require(Permission.ASSET_VIEW)
        view = preloaded(self._s)  # one read per ledger, not one per asset
        today = self._clock.today()
        types = {t.id: t for t in view.item_types.list(include_inactive=True)}
        programmed = {t.item_type_id for t in view.maintenance_tasks.list()}
        defects: dict[AssetId, list[str]] = {}
        for d in view.defects.list():
            if d.state is DefectState.DEFERRED:
                defects.setdefault(d.asset_id, []).append(f"{d.number} deferred: {d.limitation}")
        rows: list[Prediction] = []
        for asset in view.assets.list():
            item_type = types.get(asset.item_type_id)
            if item_type is None:
                continue
            is_battery = item_type.category is Category.BATTERY
            if asset.item_type_id not in programmed and not is_battery:
                continue
            status = replay(view.status_events.for_asset(asset.id))
            if status.serviceability is Serviceability.RETIRED:
                continue
            entries = view.usage.for_asset(asset.id)
            rates = {m: usage_rate(entries, m, today) for m in item_type.meters}
            signals: list[tuple[int, str]] = []
            for reason in grounding_reasons(view, asset.id, today):
                signals.append((100, reason))
            next_task, next_days = "", None
            for due in task_states(view, asset.id, today):
                days = predicted_days(due, rates)
                if days is not None and (next_days is None or days < next_days):
                    next_task, next_days = due.task.name, days
                signal = due_signal(due.task.name, days)
                if signal is not None:
                    signals.append(signal)
            for text in defects.get(asset.id, []):
                signals.append((50, text))
            trend_text = ""
            if is_battery:
                battery = battery_state_of(view, asset.id, today)
                policy = view.battery_policies.get(policy_id(item_type.id))
                readings = [
                    (c.checked_on, int(c.health_pct))
                    for c in view.battery_checks.for_asset(asset.id)
                    if c.health_pct is not None
                ]
                trend = health_trend(readings, policy.health_floor if policy else 70, today)
                if trend is not None:
                    trend_text = f"{trend.per_month:+} pts / month"
                    if trend.days_to_floor is not None:
                        trend_text += f", limit in ~{trend.days_to_floor} days"
                        if trend.days_to_floor <= 60:
                            signals.append(
                                (60, f"Health falling: limit in ~{trend.days_to_floor} days")
                            )
                if battery is not None:
                    for warning in battery.warnings:
                        signals.append((50 if "cycles left" in warning else 25, warning))
            rate_text = " · ".join(
                f"{rate.quantize(Decimal('0.01'), ROUND_HALF_UP).normalize():f} "
                f"{'h' if m is Meter.HOURS else m.value}/day"
                for m, rate in rates.items()
                if rate > 0
            )
            result = risk(signals)
            rows.append(
                Prediction(
                    asset=asset,
                    item_type=item_type,
                    score=result.score,
                    reason=result.reason[0].upper() + result.reason[1:],
                    next_task=next_task,
                    next_in_days=next_days,
                    rate=rate_text,
                    battery_trend=trend_text,
                )
            )
        return sorted(
            rows, key=lambda r: (-r.score, r.next_in_days if r.next_in_days is not None else 10**6)
        )

    # ------------------------------------------------------------------ dashboard

    def dashboard(self, actor: Actor) -> Dashboard:
        actor.require(Permission.ASSET_VIEW)
        view = preloaded(self._s)  # one read per ledger, not one per asset
        today = self._clock.today()
        types = {t.id: t for t in view.item_types.list(include_inactive=True)}
        by_category: Counter[str] = Counter()
        available = out = maintenance = grounded = 0
        tracked: list[Asset] = []
        for asset in view.assets.list():
            item_type = types.get(asset.item_type_id)
            if item_type is None or not item_type.is_individually_tracked:
                continue
            status = replay(view.status_events.for_asset(asset.id))
            if status.serviceability is Serviceability.RETIRED:
                continue
            tracked.append(asset)
            by_category[item_type.category.value] += 1
            # One state per item, so the parts add up: grounded (by status or by any rule
            # that would stop a check-out), then in maintenance, out, available.
            if status.serviceability is Serviceability.UNSERVICEABLE or grounding_reasons(
                view, asset.id, today
            ):
                grounded += 1
            elif status.custody is Custody.IN_MAINTENANCE:
                maintenance += 1
            elif status.custody is Custody.DEPLOYED:
                out += 1
            elif status.serviceability in USABLE and status.custody in {
                Custody.IN_STORE,
                Custody.RESERVED,
            }:
                available += 1
        overdue = sum(
            1
            for asset in tracked
            for due in task_states(view, asset.id, today)
            if due.state.value == "overdue"
        )
        flights = [s for s in view.sorties.list() if not s.is_void]
        month_starts: list[date] = []
        cursor = month_key(today)
        for _ in range(12):
            month_starts.insert(0, cursor)
            cursor = month_key(cursor - timedelta(days=1))
        hours = dict.fromkeys(month_starts, ZERO)
        for s in flights:
            key = month_key(s.flown_on)
            if key in hours:
                hours[key] += s.hours
        recent = today - timedelta(days=30)
        flight_hours_30d = sum((s.hours for s in flights if s.flown_on > recent), ZERO)
        workers = [
            a for a in tracked if types[a.item_type_id].category in {Category.DRONE, Category.GNSS}
        ]
        used_recently = {
            a.id
            for a in workers
            if any(
                e.occurred_on > recent and e.amount > 0 and e.source.value in {"sortie", "return"}
                for e in view.usage.for_asset(a.id)
            )
        }
        utilisation = (
            (Decimal(len(used_recently)) / Decimal(len(workers)) * 100).quantize(Decimal(1))
            if workers
            else ZERO
        )
        forecasts = self.gcp_forecast(actor) if actor.has(Permission.STOCK_VIEW) else []
        projects = {p.id: p for p in view.projects.list()}
        upcoming = sorted(
            (
                r.starts_on,
                f"{projects[r.project_id].code if r.project_id in projects else '?'}: "
                + plural(len(r.asset_ids), "item")
                + (" (waiting for approval)" if r.status is ReservationStatus.REQUESTED else ""),
            )
            for r in view.reservations.list()
            if r.is_live and today <= r.starts_on <= today + timedelta(days=14)
        )[:6]
        return Dashboard(
            total=len(tracked),
            by_category=dict(by_category),
            available=available,
            out=out,
            in_maintenance=maintenance,
            grounded=grounded,
            open_defects=sum(1 for d in view.defects.list() if d.is_open),
            overdue_tasks=overdue,
            projects_active=sum(1 for p in projects.values() if p.status.value == "active"),
            flight_hours_30d=flight_hours_30d,
            hours_by_month=list(hours.items()),
            utilisation=utilisation,
            gcp=forecasts[0].forecast if forecasts else None,
            upcoming=upcoming,
        )
