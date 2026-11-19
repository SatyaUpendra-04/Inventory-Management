"""Reporting and forecasting maths, kept pure so it can be tested on its own.

* **Financial year** is the Indian one: 1 April to 31 March ("FY 2026-27").
* **Usage rate** is the average use per day over a recent window, from the usage ledger.
* **Predicted days to due** divides what is left of each interval by that rate and takes
  the soonest (calendar intervals count down by themselves).
* **Battery health trend** is a least-squares line through the measured health readings;
  it projects when the pack will reach its health limit.
* **Risk score** (0-100) is the worst of a few plain, explainable signals; the reason that
  produced it is always shown with it.
"""

from __future__ import annotations

from collections.abc import Iterable, Sequence
from dataclasses import dataclass
from datetime import date, timedelta
from decimal import ROUND_HALF_UP, Decimal

from ims.domain.assets.catalogue import Meter
from ims.domain.maintenance.programme import DueState, TaskDue
from ims.domain.usage.ledger import UsageEntry, UsageSource

RATE_WINDOW_DAYS = 60
GCP_WINDOW_DAYS = 90
_COUNTED = frozenset({UsageSource.SORTIE, UsageSource.RETURN, UsageSource.CHARGE})


@dataclass(frozen=True, slots=True)
class FinancialYear:
    start: date
    end: date

    @property
    def label(self) -> str:
        return f"FY {self.start.year}-{str(self.end.year)[2:]}"

    def months(self) -> list[date]:
        """The first day of each of the twelve months, April first."""
        return [
            date(
                self.start.year + (self.start.month + i - 1) // 12,
                (self.start.month + i - 1) % 12 + 1,
                1,
            )
            for i in range(12)
        ]

    def contains(self, day: date) -> bool:
        return self.start <= day <= self.end


def financial_year(day: date) -> FinancialYear:
    first = day.year if day.month >= 4 else day.year - 1
    return FinancialYear(date(first, 4, 1), date(first + 1, 3, 31))


def month_key(day: date) -> date:
    return date(day.year, day.month, 1)


# ---------------------------------------------------------------------- usage rate


def usage_rate(
    entries: Iterable[UsageEntry], meter: Meter, today: date, window_days: int = RATE_WINDOW_DAYS
) -> Decimal:
    """Average use per day over the last ``window_days`` (net of reversals)."""
    since = today - timedelta(days=window_days)
    total = Decimal(0)
    for entry in entries:
        if entry.meter is not meter or entry.occurred_on <= since or entry.occurred_on > today:
            continue
        if entry.source in _COUNTED or entry.source is UsageSource.REVERSAL:
            total += entry.amount
    return max(Decimal(0), total) / Decimal(window_days)


def predicted_days(due: TaskDue, rates: dict[Meter, Decimal]) -> int | None:
    """Days until this task falls due at the current rate of use (None if it never will)."""
    if due.state in {DueState.DUE, DueState.OVERDUE}:
        return 0
    candidates: list[Decimal] = []
    for unit, left in due.remaining.items():
        if unit == "days":
            candidates.append(left)
            continue
        rate = rates.get(Meter(unit), Decimal(0))
        if rate > 0:
            candidates.append(left / rate)
    if not candidates:
        return None
    return max(0, int(min(candidates).to_integral_value(ROUND_HALF_UP)))


# ---------------------------------------------------------------------- battery trend


@dataclass(frozen=True, slots=True)
class HealthTrend:
    per_month: Decimal  # change in health points per 30 days (negative = falling)
    days_to_floor: int | None  # when the line reaches the health limit (None if not falling)


def health_trend(
    readings: Sequence[tuple[date, int]], floor: int, today: date
) -> HealthTrend | None:
    """Least-squares line through (date, health %) readings; needs two on different days."""
    if len({d for d, _ in readings}) < 2:
        return None
    origin = min(d for d, _ in readings)
    xs = [Decimal((d - origin).days) for d, _ in readings]
    ys = [Decimal(h) for _, h in readings]
    n = Decimal(len(xs))
    mean_x, mean_y = sum(xs, Decimal(0)) / n, sum(ys, Decimal(0)) / n
    spread = sum(((x - mean_x) ** 2 for x in xs), Decimal(0))
    slope = (
        sum(((x - mean_x) * (y - mean_y) for x, y in zip(xs, ys, strict=True)), Decimal(0)) / spread
    )
    intercept = mean_y - slope * mean_x
    per_month = (slope * 30).quantize(Decimal("0.1"), ROUND_HALF_UP)
    if slope >= 0:
        return HealthTrend(per_month, None)
    now_x = Decimal((today - origin).days)
    level_now = intercept + slope * now_x
    if level_now <= floor:
        return HealthTrend(per_month, 0)
    days = (Decimal(floor) - level_now) / slope
    return HealthTrend(per_month, int(days.to_integral_value(ROUND_HALF_UP)))


# ---------------------------------------------------------------------- risk


@dataclass(frozen=True, slots=True)
class Risk:
    score: int  # 0 (fine) to 100 (must not be used)
    reason: str


def risk(signals: Iterable[tuple[int, str]]) -> Risk:
    """The worst signal decides the score; its reason is the explanation."""
    worst = max(signals, key=lambda s: s[0], default=(0, "No concerns"))
    return Risk(max(0, min(100, worst[0])), worst[1])


def due_signal(name: str, days: int | None) -> tuple[int, str] | None:
    if days is None:
        return None
    if days <= 0:
        return 100, f"{name} due now"
    if days <= 7:
        return 75, f"{name} due in about {days} days"
    if days <= 30:
        return 45, f"{name} due in about {days} days"
    if days <= 60:
        return 20, f"{name} due in about {days} days"
    return None


# ---------------------------------------------------------------------- GCP forecast


@dataclass(frozen=True, slots=True)
class StockForecast:
    on_hand: int
    booked: int
    used_per_day: Decimal
    days_left: int | None  # None when nothing has been used recently

    @property
    def free(self) -> int:
        return self.on_hand - self.booked


def stock_forecast(
    on_hand: int, booked: int, consumed_in_window: int, window_days: int = GCP_WINDOW_DAYS
) -> StockForecast:
    rate = Decimal(consumed_in_window) / Decimal(window_days)
    if rate <= 0:
        return StockForecast(on_hand, booked, rate, None)
    free = Decimal(max(0, on_hand - booked))
    return StockForecast(on_hand, booked, rate, int((free / rate).to_integral_value(ROUND_HALF_UP)))
