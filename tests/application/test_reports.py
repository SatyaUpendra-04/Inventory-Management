"""Reports, forecasts, predictive maintenance and the dashboard."""

from __future__ import annotations

from datetime import date, timedelta
from decimal import Decimal

import pytest

from ims.domain.assets.catalogue import Meter
from ims.domain.batteries import ChargeState
from ims.domain.common.errors import PermissionDenied
from ims.domain.operations.deployment import ReturnCondition, ReturnLine
from ims.domain.operations.field_logs import SurveyMode
from ims.domain.reporting import financial_year
from tests.application.conftest import App
from tests.application.test_operations import TODAY, TYPES, Fleet, deploy

D = timedelta(days=1)


@pytest.fixture
def fleet(app: App) -> Fleet:
    fleet = Fleet(app)
    app.maintenance.install_default_programme(app.ctx(app.admin))
    app.batteries.install_default_policies(app.ctx(app.admin))
    return fleet


def busy_project(app: App, fleet: Fleet) -> None:
    """A deployment with two flights, a survey session and a return using 6 banners."""
    deployment = deploy(app, fleet)
    for hours, images in (("1.5", 420), ("0.75", 180)):
        app.logs.log_sortie(
            app.ctx(app.pilot),
            deployment_id=deployment,
            drone_id=fleet.drone,
            pilot_id=app.pilot.id,
            flown_on=TODAY,
            hours=Decimal(hours),
            landings=2,
            battery_ids=[fleet.bat1],
            images=images,
        )
    app.logs.log_session(
        app.ctx(app.surveyor),
        deployment_id=deployment,
        surveyor_id=app.surveyor.id,
        surveyed_on=TODAY,
        hours=Decimal(3),
        mode=SurveyMode.PPK,
        base_id=fleet.base,
        rover_ids=[fleet.rover],
        area_ha=Decimal("42.5"),
        points=380,
        fix_rate=Decimal("97.5"),
    )
    d = app.deployments.get(app.actor(app.admin), deployment)
    app.deployments.return_equipment(
        app.ctx(app.pilot),
        deployment,
        d.version,
        lines=[ReturnLine(asset_id=a, condition=ReturnCondition.OK) for a in d.asset_ids],
        gcp_returned=14,
        gcp_consumed=6,
        return_site_id=fleet.store,
    )


class TestPeopleAndProjects:
    def test_pilot_surveyor_and_project_stats(self, app: App, fleet: Fleet) -> None:
        busy_project(app, fleet)
        year = financial_year(TODAY)
        assert year.label == "FY 2026-27" and year.months()[0] == date(2026, 4, 1)
        assert year in app.reports.years(app.actor(app.admin))
        pilots = app.reports.pilot_stats(app.actor(app.admin), year)
        ravi = next(p for p in pilots if p.user.id == app.pilot.id)
        assert (ravi.flights, ravi.hours, ravi.landings, ravi.images) == (
            2,
            Decimal("2.25"),
            4,
            600,
        )
        assert ravi.by_month[year.months().index(date(2026, 11, 1))] == Decimal("2.25")
        assert ravi.drones == ["Drone airframe"] and ravi.projects == 1
        assert ravi.certificate == "valid"
        surveyors = app.reports.surveyor_stats(app.actor(app.admin), year)
        (anita,) = surveyors
        assert (anita.sessions, anita.area_ha, anita.points, anita.fix_rate) == (
            1,
            Decimal("42.5"),
            380,
            Decimal("97.5"),
        )
        (project,) = app.reports.project_stats(app.actor(app.admin), year)
        assert project.items_used == 7 and project.flight_hours == Decimal("2.25")
        assert (project.images, project.gcp_issued, project.gcp_returned, project.gcp_consumed) == (
            600,
            20,
            14,
            6,
        )
        assert (
            app.reports.project_stats(app.actor(app.admin), financial_year(date(2025, 6, 1))) == []
        )
        with pytest.raises(PermissionDenied):
            app.reports.pilot_stats(app.actor(app.pilot), year)


class TestForecasts:
    def test_gcp_forecast(self, app: App, fleet: Fleet) -> None:
        busy_project(app, fleet)  # 6 banners used, 44 in store
        app.reservations.request(
            app.ctx(app.admin),
            project_id=fleet.project,
            starts_on=TODAY + D,
            ends_on=TODAY + 3 * D,
            gcp_quantity=8,
            gcp_site_id=fleet.store,
        )
        total, store = app.reports.gcp_forecast(app.actor(app.pilot))
        assert total.name == "All stores" and store.location_id == fleet.store
        f = store.forecast
        assert (f.on_hand, f.booked, f.free) == (44, 8, 36)
        assert f.used_per_day == Decimal(6) / 90 and f.days_left == 540

    def test_predictions_and_risk(self, app: App, fleet: Fleet) -> None:
        busy_project(app, fleet)
        worn = app.assets.register(
            app.ctx(app.admin),
            item_type_id=TYPES["DRONE_BATTERY"].id,
            asset_tag="BAT-0050",
            serial_number="SN-50",
            opening_balances={Meter.CYCLES: Decimal(185)},
        )
        for days_ago, health in ((60, 90), (30, 84), (0, 78)):
            app.batteries.record_check(
                app.ctx(app.admin),
                worn,
                checked_on=TODAY - days_ago * D,
                health_pct=health,
                charge_state=ChargeState.STORAGE,
            )
        rows = {p.asset.asset_tag: p for p in app.reports.predictions(app.actor(app.pilot))}
        battery = rows["BAT-0050"]
        assert battery.battery_trend == "-6.0 pts / month, limit in ~40 days"
        assert battery.score == 60 and battery.reason.startswith("Health falling")
        drone = rows["DRN-0001"]
        assert drone.next_task == "Routine inspection" and drone.next_in_days is not None
        assert "h/day" in drone.rate
        assert next(iter(rows)) == "BAT-0050"  # worst first


class TestDashboard:
    def test_dashboard(self, app: App, fleet: Fleet) -> None:
        busy_project(app, fleet)
        app.maintenance.report_defect(
            app.ctx(app.pilot), fleet.tripod, description="Wobbles", unsafe=True
        )
        board = app.reports.dashboard(app.actor(app.pilot))
        assert board.total == 8 and board.grounded == 1 and board.open_defects == 1
        assert board.by_category["drone"] == 1 and board.out == 0
        assert board.hours_by_month[-1] == (date(2026, 11, 1), Decimal("2.25"))
        assert board.flight_hours_30d == Decimal("2.25") and board.projects_active == 1
        assert board.utilisation == Decimal(100)  # the drone and both receivers were used
        assert board.gcp is not None and board.gcp.on_hand == 44
        assert board.available == 7
        app.reservations.request(
            app.ctx(app.admin),
            project_id=fleet.project,
            starts_on=TODAY + D,
            ends_on=TODAY + 2 * D,
            asset_ids=[fleet.sd],
        )
        assert app.reports.dashboard(app.actor(app.pilot)).upcoming[0][1] == "PRJ-KJR-2611: 1 item"
