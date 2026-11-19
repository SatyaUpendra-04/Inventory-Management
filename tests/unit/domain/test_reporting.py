"""Reporting maths: financial years, usage rates, due prediction, battery trend, risk, stock."""

from __future__ import annotations

from datetime import date
from decimal import Decimal
from typing import Any, cast

import pytest

from ims.domain.assets.catalogue import Meter
from ims.domain.common.ids import EntryId, uuid7
from ims.domain.maintenance.programme import DueState, MaintenanceTask, TaskDue
from ims.domain.reporting import (
    due_signal,
    financial_year,
    health_trend,
    month_key,
    predicted_days,
    risk,
    stock_forecast,
    usage_rate,
)
from ims.domain.usage.ledger import UsageSource
from tests.unit.domain.test_ledgers import usage

TODAY = date(2026, 11, 8)


class TestFinancialYear:
    @pytest.mark.parametrize(
        ("day", "label", "start"),
        [
            (date(2026, 11, 8), "FY 2026-27", date(2026, 4, 1)),
            (date(2027, 3, 31), "FY 2026-27", date(2026, 4, 1)),
            (date(2026, 4, 1), "FY 2026-27", date(2026, 4, 1)),
            (date(2026, 3, 31), "FY 2025-26", date(2025, 4, 1)),
            (date(2099, 12, 1), "FY 2099-00", date(2099, 4, 1)),
        ],
    )
    def test_april_to_march(self, day: date, label: str, start: date) -> None:
        year = financial_year(day)
        assert (year.label, year.start) == (label, start)
        assert year.contains(day) and not year.contains(date(start.year - 1, 12, 31))

    def test_months_run_april_to_march(self) -> None:
        months = financial_year(TODAY).months()
        assert len(months) == 12
        assert months[0] == date(2026, 4, 1) and months[8] == date(2026, 12, 1)
        assert months[9] == date(2027, 1, 1) and months[-1] == date(2027, 3, 1)
        assert month_key(date(2026, 11, 30)) == date(2026, 11, 1)


class TestUsageRate:
    def test_counts_the_window_net_of_reversals(self) -> None:
        flight = usage(1, "3.00", occurred_on=date(2026, 11, 1))
        entries = [
            flight,
            usage(2, "3.00", occurred_on=date(2026, 10, 1)),
            usage(3, "9.00", occurred_on=date(2026, 8, 1)),  # outside 60 days
            usage(4, "1.00", occurred_on=date(2026, 11, 9)),  # in the future
            usage(5, "-3.00", source=UsageSource.REVERSAL, reverses=flight.id),
            usage(6, "2", meter=Meter.CYCLES, occurred_on=date(2026, 11, 1)),
            usage(7, "4.00", source=UsageSource.OPENING_BALANCE, occurred_on=date(2026, 11, 1)),
        ]
        assert usage_rate(entries, Meter.HOURS, TODAY) == Decimal(3) / Decimal(60)
        assert usage_rate(entries, Meter.CYCLES, TODAY, window_days=10) == Decimal("0.2")

    def test_never_negative(self) -> None:
        stray = usage(1, "-1.00", source=UsageSource.REVERSAL, reverses=EntryId(uuid7()))
        assert usage_rate([stray], Meter.HOURS, TODAY) == 0


def due(state: DueState, **remaining: str) -> TaskDue:
    task = cast(MaintenanceTask, object())  # predicted_days never looks at the task
    return TaskDue(task, state, {k: Decimal(v) for k, v in remaining.items()}, None, None)


class TestPredictedDays:
    def test_soonest_measure_wins(self) -> None:
        rates = {Meter.HOURS: Decimal("0.5"), Meter.CYCLES: Decimal(2)}
        assert predicted_days(due(DueState.OK, hours="10", cycles="100", days="90"), rates) == 20
        assert predicted_days(due(DueState.OK, hours="10", days="9"), rates) == 9

    def test_unused_measures_and_due_tasks(self) -> None:
        assert predicted_days(due(DueState.OK, landings="10"), {}) is None
        assert predicted_days(due(DueState.DUE, hours="0"), {}) == 0
        assert predicted_days(due(DueState.OVERDUE, days="-3"), {}) == 0
        assert predicted_days(due(DueState.DUE_SOON, days="-1"), {}) == 0


class TestHealthTrend:
    def test_falling_health_projects_the_limit(self) -> None:
        readings = [(date(2026, 9, 9), 92), (date(2026, 10, 9), 86), (date(2026, 11, 8), 80)]
        trend = health_trend(readings, floor=72, today=TODAY)
        assert trend is not None and trend.per_month == Decimal("-6.0")
        assert trend.days_to_floor == 40

    def test_flat_rising_past_and_too_few(self) -> None:
        assert health_trend([(TODAY, 90)], 70, TODAY) is None
        assert health_trend([(TODAY, 90), (TODAY, 80)], 70, TODAY) is None
        rising = health_trend([(date(2026, 10, 9), 80), (TODAY, 82)], 70, TODAY)
        assert rising is not None and rising.days_to_floor is None
        assert rising.per_month == Decimal("2.0")
        below = health_trend([(date(2026, 10, 9), 75), (TODAY, 65)], 70, TODAY)
        assert below is not None and below.days_to_floor == 0


class TestRisk:
    def test_worst_signal_explains_the_score(self) -> None:
        assert risk([]) == risk([]) and risk([]).score == 0 and risk([]).reason == "No concerns"
        result = risk([(20, "Inspection due in about 50 days"), (100, "Grounded: swelling")])
        assert (result.score, result.reason) == (100, "Grounded: swelling")
        assert risk([(140, "x")]).score == 100

    @pytest.mark.parametrize(
        ("days", "expected"),
        [
            (None, None),
            (0, (100, "Inspection due now")),
            (-4, (100, "Inspection due now")),
            (7, (75, "Inspection due in about 7 days")),
            (30, (45, "Inspection due in about 30 days")),
            (60, (20, "Inspection due in about 60 days")),
            (61, None),
        ],
    )
    def test_due_signal_bands(self, days: int | None, expected: Any) -> None:
        assert due_signal("Inspection", days) == expected


class TestStockForecast:
    def test_days_left_from_free_stock(self) -> None:
        forecast = stock_forecast(on_hand=44, booked=8, consumed_in_window=6)
        assert forecast.free == 36 and forecast.days_left == 540
        assert forecast.used_per_day == Decimal(6) / Decimal(90)

    def test_no_recent_use_and_overbooked(self) -> None:
        assert stock_forecast(10, 0, 0).days_left is None
        overbooked = stock_forecast(10, 15, 9, window_days=9)
        assert overbooked.free == -5 and overbooked.days_left == 0
