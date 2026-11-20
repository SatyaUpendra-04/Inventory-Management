"""How one item of equipment looks wherever it is listed (kit checklist, check-out cart,
item passport): its category icon, a status colour and one short line that says the most
useful thing about it. The phone app uses the same icons, colours and words
(IMS-app/src/ui/looks.ts)."""

from __future__ import annotations

from collections.abc import Sequence
from decimal import ROUND_HALF_UP, Decimal
from typing import Any

from ims.application.registry import AssetSummary
from ims.domain.assets.catalogue import Category, Meter
from ims.domain.assets.status import AssetStatus, Custody, Serviceability
from ims.domain.maintenance.programme import TaskDue
from ims.ui.viewmodels.equipment import CUSTODY

CATEGORY_ICONS = {
    Category.DRONE: "drone",
    Category.DRONE_COMPONENT: "wrench",
    Category.BATTERY: "battery",
    Category.GNSS: "satellite",
    Category.FIELD_ELECTRONICS: "monitor",
    Category.SURVEY_ACCESSORY: "box",
    Category.DATA_MEDIA: "layers",
    Category.CONSUMABLE: "flag",
}


def number(value: Decimal) -> str:
    """48.25 -> '48.3', 130 -> '130' (half away from zero, as PostgreSQL's round)."""
    rounded = value.quantize(Decimal("0.1"), rounding=ROUND_HALF_UP)
    return f"{rounded:f}".removesuffix(".0")


def item_look(summary: AssetSummary) -> tuple[str, str]:
    """(tone, note): tone is success / warning / danger / neutral; the note is the one
    thing worth knowing at a glance."""
    status = summary.status
    danger = [m for severity, m in summary.problems if severity == "danger"]
    warning = [m for severity, m in summary.problems if severity != "danger"]
    if status.serviceability is Serviceability.RETIRED:
        return "neutral", "Retired"
    if status.serviceability is Serviceability.UNSERVICEABLE:
        return "danger", "Grounded"
    if danger:
        return "danger", danger[0]
    if status.custody not in (Custody.IN_STORE, Custody.RESERVED):
        return "warning", CUSTODY[status.custody]
    if status.serviceability is Serviceability.LIMITED:
        return "warning", "Has a recorded limitation"
    if warning:
        return "warning", warning[0]
    meters = summary.meters
    if summary.item_type.category is Category.BATTERY and Meter.CYCLES in meters:
        return "success", f"{number(meters[Meter.CYCLES])} cycles"
    if Meter.HOURS in meters:
        return "success", f"{number(meters[Meter.HOURS])} h"
    return "success", "Ready"


def item_row(summary: AssetSummary) -> dict[str, Any]:
    tone, note = item_look(summary)
    asset = summary.asset
    return {
        "assetId": str(asset.id),
        "tag": asset.asset_tag,
        "kind": summary.item_type.name,
        "model": " ".join(x for x in (asset.make, asset.model) if x),
        "icon": CATEGORY_ICONS.get(summary.item_type.category, "box"),
        "tone": tone,
        "note": note,
    }


_AWAY = {
    Custody.IN_MAINTENANCE: "In maintenance",
    Custody.IN_TRANSIT: "In transit",
    Custody.DISPOSED: "Disposed",
}


def _bar_tone(share: Decimal) -> str:
    return "danger" if share >= 1 else "warning" if share >= Decimal("0.9") else "success"


def headline(
    *,
    status: AssetStatus,
    category: Category,
    grounding: Sequence[str],
    problems: Sequence[tuple[str, str]],
    last_reason: str = "",
    project_code: str | None = None,
    site_code: str | None = None,
) -> tuple[str, str]:
    """(tone, sentence): can it be used, and if not, why. The phone shows the same
    sentence (Supabase ims.asset_headline)."""
    danger = next((m for s, m in problems if s == "danger"), None)
    warning = next((m for s, m in problems if s != "danger"), None)
    if status.serviceability is Serviceability.RETIRED:
        return "neutral", "Retired"
    if status.serviceability is Serviceability.UNSERVICEABLE:
        reason = grounding[0] if grounding else last_reason
        return "danger", f"Grounded: {reason}" if reason else "Grounded"
    if grounding:
        return "danger", f"Must not be used: {grounding[0]}"
    if status.custody is Custody.DEPLOYED:
        return "info", f"Out on {project_code or 'a project'}"
    if status.custody in (Custody.IN_MAINTENANCE, Custody.IN_TRANSIT, Custody.DISPOSED):
        return "warning", _AWAY[status.custody]
    if danger:
        return "danger", f"Cannot go out: {danger}"
    if status.serviceability is Serviceability.LIMITED:
        return "warning", "Usable, with a recorded limitation"
    if warning:
        return "warning", warning
    ready = "Ready to fly" if category is Category.DRONE else "Ready to go"
    if status.custody is Custody.RESERVED:
        return "success", f"{ready} · reserved"
    return "success", f"{ready} · in {site_code}" if site_code else ready


def next_check(due: Sequence[TaskDue]) -> dict[str, Any] | None:
    """How far the item is toward the check closest by its meters, e.g. 46.5 of 50 h,
    as a bar: share used and a tone (Supabase ims.next_check)."""
    best: tuple[Decimal, dict[str, Any]] | None = None
    for d in due:
        for meter, interval in d.task.limits().items():
            if interval <= 0 or meter.value not in d.remaining:
                continue
            used = interval - d.remaining[meter.value]
            share = used / interval
            if best is None or share > best[0]:
                unit = "h" if meter is Meter.HOURS else meter.value
                best = (share, {
                    "label": f"Next: {d.task.name}",
                    "value": f"{number(max(used, Decimal(0)))} of {number(interval)} {unit}",
                    "share": float(share),
                    "tone": _bar_tone(share),
                })  # fmt: skip
    return best[1] if best else None
