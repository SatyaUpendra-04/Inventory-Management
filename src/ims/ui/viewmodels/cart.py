"""The check-out cart: what can go out, grouped by category tiles; kits as cards; and the
chosen items with each readiness problem shown on the item it belongs to, plus a ready
replacement of the same kind to swap in. Pure functions, so the phone app's rules
(IMS-app/src/lib/cart.ts) can mirror them exactly."""

from __future__ import annotations

import re
from collections.abc import Iterable, Mapping, Sequence
from typing import Any

from ims.application.kits import KitOverview
from ims.application.registry import AssetSummary
from ims.domain.assets.catalogue import Category
from ims.domain.assets.status import Custody, Serviceability
from ims.domain.common.ids import AssetId
from ims.domain.kits import packed_count, packing_list
from ims.ui.viewmodels.looks import item_row

# Category tiles across the top of the shop (same keys and words on the phone).
TILES = (
    ("kits", "Kits", "layers"),
    ("drone", "Drones", "drone"),
    ("battery", "Batteries", "battery"),
    ("gnss", "DGPS", "satellite"),
    ("field", "Field kit", "box"),
)
_TILE_OF = {Category.DRONE: "drone", Category.BATTERY: "battery", Category.GNSS: "gnss"}
_TAG = re.compile(r"^([A-Z][A-Z0-9]*-\d+)\b")
_FREE = (Custody.IN_STORE, Custody.RESERVED)


def tile_of(category: Category) -> str:
    return _TILE_OF.get(category, "field")


def can_go(summary: AssetSummary) -> bool:
    """Free to check out on its own: in store, not retired, not a part fitted to a drone."""
    return (
        summary.status.custody in _FREE
        and summary.status.serviceability is not Serviceability.RETIRED
        and not summary.item_type.is_component
    )


def shop_items(summaries: Iterable[AssetSummary]) -> list[dict[str, Any]]:
    """Items that can be added one by one (kit members go with their kit)."""
    return [
        {**item_row(s), "typeId": str(s.item_type.id), "tile": tile_of(s.item_type.category)}
        for s in sorted(summaries, key=lambda s: s.asset.asset_tag)
        if can_go(s) and not s.kit_code
    ]


def kit_card(overview: KitOverview, summaries: Mapping[AssetId, AssetSummary]) -> dict[str, Any]:
    members = [summaries[a.id] for a in overview.members if a.id in summaries]
    packed, wanted = packed_count(
        packing_list(overview.template, [(a.id, a.item_type_id) for a in overview.members])
    )
    rows = [item_row(s) for s in members]
    problems = sum(1 for r in rows if r["tone"] == "danger")
    out = sum(1 for s in members if s.status.custody not in _FREE)
    drone = any(s.item_type.category is Category.DRONE for s in members)
    if out:
        tone, note = "warning", f"{out} item{'s' if out != 1 else ''} not in store"
    elif problems:
        tone, note = "danger", f"{problems} problem{'s' if problems != 1 else ''}"
    elif wanted and packed < wanted:
        tone, note = "warning", f"Packed {packed} of {wanted}"
    else:
        tone, note = "success", "Ready"
    return {
        "value": str(overview.kit.id),
        "code": overview.kit.code,
        "name": overview.kit.name,
        "icon": "drone" if drone else "satellite" if members else "layers",
        "tone": tone,
        "note": note,
        "packed": packed,
        "wanted": wanted,
        "memberIds": [str(s.asset.id) for s in members],
        "summary": ", ".join(r["tag"] for r in rows[:4])
        + (f" +{len(rows) - 4}" if len(rows) > 4 else ""),
    }


def _problem_text(line: str, tag: str) -> str:
    """'BAT-0005 (Drone flight battery) is grounded.' -> 'Grounded'."""
    rest = re.sub(r"^\s*(\([^)]*\))?\s*:?\s*", "", line[len(tag) :]).rstrip(".")
    rest = rest.removeprefix("is ")
    return rest[:1].upper() + rest[1:]


def by_tag(lines: Sequence[str]) -> tuple[dict[str, list[str]], list[str]]:
    """Readiness lines split into those about one item (by its tag) and the rest."""
    tagged: dict[str, list[str]] = {}
    other: list[str] = []
    for line in lines:
        m = _TAG.match(line)
        if m:
            tagged.setdefault(m.group(1), []).append(_problem_text(line, m.group(1)))
        else:
            other.append(line)
    return tagged, other


def cart_rows(
    asset_ids: Sequence[AssetId],
    summaries: Mapping[AssetId, AssetSummary],
    kit_of: Mapping[str, tuple[str, str]],  # asset id -> (kit id, kit code)
    blockers: Sequence[str],
    warnings: Sequence[str],
) -> tuple[list[dict[str, Any]], list[str], list[str]]:
    """(rows, other blockers, other warnings)."""
    bad, other_blockers = by_tag(blockers)
    doubtful, other_warnings = by_tag(warnings)
    in_cart = set(asset_ids)
    taken: set[AssetId] = set()
    rows: list[dict[str, Any]] = []
    for asset_id in asset_ids:
        summary = summaries.get(asset_id)
        if summary is None:
            continue
        row = item_row(summary)
        tag = summary.asset.asset_tag
        kit_id, kit_code = kit_of.get(str(asset_id), ("", ""))
        row.update(kitId=kit_id, kit=kit_code, swap=None, problems=bad.get(tag, []))
        if bad.get(tag):
            row.update(tone="danger", note=bad[tag][0])
            spare = next(
                (s for s in sorted(summaries.values(), key=lambda s: s.asset.asset_tag)
                 if s.item_type.id == summary.item_type.id and s.asset.id not in in_cart
                 and s.asset.id not in taken and can_go(s) and not s.kit_code
                 and item_row(s)["tone"] == "success"),
                None,
            )  # fmt: skip
            if spare is not None:
                taken.add(spare.asset.id)
                row["swap"] = {"assetId": str(spare.asset.id), "tag": spare.asset.asset_tag}
        elif doubtful.get(tag):
            row.update(tone="warning", note=doubtful[tag][0])
        rows.append(row)
    return rows, other_blockers, other_warnings
