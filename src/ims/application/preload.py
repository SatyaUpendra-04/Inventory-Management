"""A read-only view of the storage for screens that look at all equipment at once (the
alerts, the dashboard, predictions, the overdue sweep).

Functions such as ``task_states`` read a few ledgers per asset. On the local file that
is free; on the shared database every read crosses the internet. This view loads each
ledger once for all equipment and answers per asset from memory, so about 170 round trips
become about 12. Use it only to read: nothing written through it is kept.
"""

from __future__ import annotations

import builtins
from typing import Any, cast

from ims.domain.common.ids import AssetId
from ims.domain.maintenance.defects import Defect
from ims.ports.repository import Storage


class _ByAsset[T]:
    """A ledger read once for all equipment, answering per asset from memory."""

    def __init__(self, rows: dict[AssetId, list[T]]) -> None:
        self._rows = rows

    def for_asset(self, asset_id: AssetId) -> list[T]:
        return list(self._rows.get(asset_id, []))


class _Cached:
    """A whole table read once. ``rows`` holds every row (deleted or inactive ones too),
    so ``get`` answers like the real repository; ``list()`` keeps the repository's
    default filter (``shown``), and ``list(<flag>=True)`` returns everything."""

    def __init__(
        self, source: Any, rows: builtins.list[Any], shown: Any = None, flag: str = ""
    ) -> None:
        self._source = source
        self._rows = rows
        self._shown = shown
        self._flag = flag
        self._by_id = {r.id: r for r in rows}

    def get(self, row_id: Any) -> Any:
        return self._by_id.get(row_id)

    def list(self, **options: Any) -> builtins.list[Any]:
        if not options:
            return [r for r in self._rows if self._shown is None or self._shown(r)]
        if options == {self._flag: True}:
            return builtins.list(self._rows)
        rows: builtins.list[Any] = self._source.list(**options)  # anything else: ask the database
        return rows

    def __getattr__(self, name: str) -> Any:
        return getattr(self._source, name)


class _Defects:
    def __init__(self, rows: builtins.list[Defect]) -> None:
        self._rows = rows

    def list(self) -> builtins.list[Defect]:
        return list(self._rows)

    def for_asset(self, asset_id: AssetId) -> builtins.list[Defect]:
        return [d for d in self._rows if d.asset_id == asset_id]  # newest first, as stored


class _Preloaded:
    """The storage, with everything the alerts read per asset loaded in a few queries:
    on the shared database each query crosses the internet, so one query per ledger
    instead of one per asset turns about 170 round trips into about 12."""

    def __init__(self, storage: Storage) -> None:
        self._s = storage
        self.assets = _Cached(
            storage.assets, storage.assets.list(include_deleted=True),
            lambda a: not a.is_deleted, "include_deleted",
        )  # fmt: skip
        self.item_types = _Cached(
            storage.item_types, storage.item_types.list(include_inactive=True),
            lambda t: t.is_active, "include_inactive",
        )  # fmt: skip
        self.maintenance_tasks = _Cached(
            storage.maintenance_tasks, storage.maintenance_tasks.list()
        )
        self.battery_policies = _Cached(storage.battery_policies, storage.battery_policies.list())
        self.status_events = _ByAsset(storage.status_events.by_asset())
        self.usage = _ByAsset(storage.usage.by_asset())
        self.completions = _ByAsset(storage.completions.by_asset())
        self.battery_checks = _ByAsset(storage.battery_checks.by_asset())
        self.calibrations = _ByAsset(storage.calibrations.by_asset())
        self.defects = _Defects(storage.defects.list())

    def __getattr__(self, name: str) -> Any:
        return getattr(self._s, name)


def preloaded(storage: Storage) -> Storage:
    """``storage`` with the per-asset ledgers loaded in one read each (read-only use)."""
    return cast(Storage, _Preloaded(storage))
