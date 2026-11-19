"""Importing equipment from a spreadsheet: check every row first, then register the good ones.

The file is read elsewhere (``ui/imports.py``) into a grid of cells. Here:

1. :func:`rows_from_grid` finds the header row and maps its columns, forgiving about
   capital letters, ``*`` marks and common alternative names ("S/N", "Type", "Store").
2. :meth:`EquipmentImportService.check` turns each row into a planned asset and lists every
   problem in plain words, *without writing anything*. Rows already in the app (same tag,
   or same serial number for that kind) are recognised and will be skipped, so importing
   the same file twice never makes duplicates.
3. :meth:`EquipmentImportService.run` registers the rows that are ready, each as its own
   command (usage so far as opening balances, then its documents). A row that fails is
   reported and the rest carry on.
"""

from __future__ import annotations

import re
import time
from collections.abc import Callable, Iterable, Sequence
from dataclasses import dataclass, field
from datetime import date, datetime
from decimal import Decimal, InvalidOperation
from typing import Any

from ims.application.assets import AssetService
from ims.application.context import Actor, CommandContext
from ims.application.registry import RegistryService
from ims.domain.assets.asset import Asset, check_asset_against_type
from ims.domain.assets.catalogue import Category, ItemType, Meter, TrackingMode
from ims.domain.assets.documents import DocumentKind
from ims.domain.batteries import policy_id
from ims.domain.common.errors import DomainError
from ims.domain.common.ids import AssetId, ItemTypeId, LocationId, uuid7
from ims.domain.common.text import plural
from ims.domain.identity.roles import Permission
from ims.domain.sites.site import Site
from ims.ports.repository import Storage

MAX_ROWS = 2000


@dataclass(frozen=True, slots=True)
class Column:
    key: str
    header: str  # as written in the template
    required: str  # "yes", "drones", "serialised", ... (shown in the instructions)
    help: str
    example: str
    aliases: tuple[str, ...] = ()


COLUMNS: tuple[Column, ...] = (
    Column("kind", "Kind of equipment *", "yes",
           "Exactly as listed on the Kinds sheet (pick from the drop-down).",
           "Drone flight battery", ("kind", "type", "item type", "equipment type", "equipment")),
    Column("tag", "Asset tag", "no",
           "Leave blank and the next free tag is given (e.g. BAT-0013). If you fill it, it "
           "must start with the kind's prefix from the Kinds sheet.",
           "BAT-0013", ("tag", "asset tag", "asset no", "asset number")),
    Column("serial", "Serial number", "for serialised kinds",
           "Required where the Kinds sheet says so (drones, batteries, receivers...).",
           "TB65-2391", ("serial", "serial no", "serial number", "s/n", "sn")),
    Column("make", "Make", "no", "The manufacturer.", "DJI", ("make", "manufacturer", "brand")),
    Column("model", "Model", "no", "The model name.", "TB65", ("model",)),
    Column("home_site", "Home site", "no",
           "The store where it is kept: a site code or name from the Sites sheet.",
           "MAIN-STORE", ("home site", "site", "store", "location", "home store")),
    Column("acquired_on", "Acquired on", "no", "Date bought, e.g. 15-03-2025 (day first).",
           "15-03-2025",
           ("acquired on", "acquired", "purchase date", "bought on", "date acquired")),
    Column("warranty_until", "Warranty until", "no", "Last day of the warranty (day first).",
           "14-03-2027", ("warranty until", "warranty", "warranty expiry", "warranty end")),
    Column("hours", "Flight hours so far", "no",
           "Hours already used, if not new. Only for kinds that count hours.",
           "12.5", ("flight hours so far", "hours", "flight hours", "hours so far")),
    Column("cycles", "Cycles so far", "no",
           "Cycles already used, if not new (batteries: charge cycles). Whole number.",
           "42", ("cycles so far", "cycles", "charge cycles")),
    Column("landings", "Landings so far", "no",
           "Landings already made, if not new. Whole number.", "",
           ("landings so far", "landings")),
    Column("uin", "UIN (Digital Sky)", "drones",
           "Drone airframes only. Without it the drone cannot go out.", "",
           ("uin", "uin (digital sky)", "digital sky uin")),
    Column("insurance", "Insurance policy number", "drones",
           "Drone airframes only. Fill the valid-until date too.", "",
           ("insurance", "insurance policy", "insurance policy number", "policy number")),
    Column("insurance_until", "Insurance valid until", "with a policy number",
           "Last day the insurance covers (day first).", "",
           ("insurance valid until", "insurance until", "insurance expiry")),
    Column("calibration", "Calibration certificate number", "receivers",
           "DGPS receivers and PPK bases. Fill the valid-until date too.", "",
           ("calibration", "calibration certificate", "calibration certificate number",
            "calibration number")),
    Column("calibration_until", "Calibration valid until", "with a certificate number",
           "Last day the calibration is valid (day first).", "",
           ("calibration valid until", "calibration until", "calibration expiry")),
    Column("notes", "Notes", "no", "Anything else worth keeping.", "Spare pack",
           ("notes", "note", "remarks", "comments")),
)  # fmt: skip
_BY_KEY = {c.key: c for c in COLUMNS}


def _norm(header: object) -> str:
    text = str(header or "").lower().replace("*", " ")
    return re.sub(r"\s+", " ", re.sub(r"[^a-z0-9/() ]", " ", text)).strip()


_HEADER_NAMES: dict[str, str] = {}
for _c in COLUMNS:
    for _name in (_c.header, *_c.aliases):
        _HEADER_NAMES[_norm(_name)] = _c.key


class ImportFileError(DomainError):
    """The file cannot be used at all (no header row, too many rows ...)."""


@dataclass(frozen=True, slots=True)
class GridRows:
    rows: list[tuple[int, dict[str, Any]]]  # (row number in the file, values by column key)
    ignored_columns: list[str]
    header_row: int = 1  # row number of the column names in the file
    columns: dict[str, int] = field(default_factory=dict)  # column key -> 1-based position


def rows_from_grid(grid: Sequence[Sequence[Any]]) -> GridRows:
    """Finds the header row (within the first 10) and reads the rows under it."""
    header_index = next(
        (
            i
            for i, row in enumerate(grid[:10])
            if any(_HEADER_NAMES.get(_norm(c)) == "kind" for c in row)
        ),
        None,
    )
    if header_index is None:
        raise ImportFileError(
            "No column called 'Kind of equipment' was found in the first 10 rows. "
            "Start from the template (Download template) and keep its first row."
        )
    keys: list[str | None] = []
    ignored: list[str] = []
    for cell in grid[header_index]:
        key = _HEADER_NAMES.get(_norm(cell))
        if key in keys:
            key = None  # a second column with the same meaning is ignored
        keys.append(key)
        if key is None and str(cell or "").strip():
            ignored.append(str(cell).strip())
    rows: list[tuple[int, dict[str, Any]]] = []
    for offset, row in enumerate(grid[header_index + 1 :], start=header_index + 2):
        values = {k: v for k, v in zip(keys, row, strict=False) if k and _blank(v) is False}
        if values:
            rows.append((offset, values))
    if len(rows) > MAX_ROWS:
        raise ImportFileError(
            f"The file has {len(rows)} rows; import at most {MAX_ROWS} at a time."
        )
    columns = {k: i for i, k in enumerate(keys, start=1) if k}
    return GridRows(rows, ignored, header_index + 1, columns)


def _blank(value: Any) -> bool:
    return value is None or (isinstance(value, str) and not value.strip())


# ------------------------------------------------------------------------- cell values


def cell_text(value: Any) -> str:
    """Text as a person would read it: 12345.0 from Excel becomes "12345"."""
    if value is None:
        return ""
    if isinstance(value, float) and value.is_integer():
        return str(int(value))
    if isinstance(value, datetime):
        return value.date().isoformat()
    return str(value).strip()


_DATE_FORMATS = ("%d-%m-%Y", "%d/%m/%Y", "%d.%m.%Y", "%Y-%m-%d", "%d %b %Y", "%d-%b-%Y",
                 "%d %B %Y", "%d-%m-%y", "%d/%m/%y")  # fmt: skip


def cell_date(value: Any) -> date | None:
    """A date from an Excel date cell or text such as 15-03-2025 (day first, as in India)."""
    if _blank(value):
        return None
    if isinstance(value, datetime):
        return value.date()
    if isinstance(value, date):
        return value
    text = cell_text(value)
    for fmt in _DATE_FORMATS:
        try:
            parsed = time.strptime(text, fmt)  # a calendar date: no time zone involved
            return date(parsed.tm_year, parsed.tm_mon, parsed.tm_mday)
        except ValueError:
            continue
    raise ValueError(f"'{text}' is not a date; write it day first, e.g. 15-03-2025")


def cell_number(value: Any, label: str, *, whole: bool) -> Decimal | None:
    if _blank(value):
        return None
    try:
        number = Decimal(cell_text(value).replace(",", ""))
    except InvalidOperation:
        raise ValueError(f"{label} must be a number, not '{cell_text(value)}'") from None
    if number < 0:
        raise ValueError(f"{label} cannot be negative")
    if whole and number != number.to_integral_value():
        raise ValueError(f"{label} must be a whole number")
    if not whole and number != number.quantize(Decimal("0.01")):
        raise ValueError(f"{label} can have at most two decimal places")
    return number.normalize() if number else None


# ------------------------------------------------------------------------- the plan


@dataclass(slots=True)
class PlannedDocument:
    kind: DocumentKind
    reference: str
    valid_until: date | None = None


@dataclass(slots=True)
class ImportRow:
    number: int  # row in the file
    status: str = "ready"  # ready | exists | problem
    problems: list[str] = field(default_factory=list)
    warnings: list[str] = field(default_factory=list)  # imported anyway, but worth knowing
    kind: ItemType | None = None
    tag: str = ""  # as given; "" = next free tag when imported
    serial: str | None = None
    make: str | None = None
    model: str | None = None
    site: Site | None = None
    acquired_on: date | None = None
    warranty_until: date | None = None
    notes: str = ""
    usage: dict[Meter, Decimal] = field(default_factory=dict)
    documents: list[PlannedDocument] = field(default_factory=list)
    existing_tag: str = ""  # when the row is already in the app
    imported_tag: str = ""  # after import
    preview_tag: str = ""  # the tag it will most likely get

    @property
    def ready(self) -> bool:
        return self.status == "ready"


@dataclass(frozen=True, slots=True)
class ImportPlan:
    rows: list[ImportRow]
    ignored_columns: list[str]

    def count(self, status: str) -> int:
        return sum(1 for r in self.rows if r.status == status)


@dataclass(frozen=True, slots=True)
class ImportResult:
    imported: list[ImportRow]
    failed: list[ImportRow]
    skipped: int  # already in the app, or had problems


class EquipmentImportService:
    def __init__(self, storage: Storage, assets: AssetService, registry: RegistryService) -> None:
        self._s = storage
        self._assets = assets
        self._registry = registry

    # ------------------------------------------------------------------ check

    def check(self, actor: Actor, grid: GridRows) -> ImportPlan:
        """Every row as it would be imported, with every problem; writes nothing."""
        actor.require(Permission.ASSET_MANAGE)
        kinds = self._kinds()
        sites = self._sites()
        seen_tags: dict[str, int] = {}
        seen_serials: dict[tuple[ItemTypeId, str], int] = {}
        next_numbers: dict[str, int] = {}
        rows: list[ImportRow] = []
        for number, values in grid.rows:
            row = self._read_row(number, values, kinds, sites)
            if row.kind is not None:
                self._check_identity(row, seen_tags, seen_serials)
            if row.problems:
                row.status = "problem"
            elif row.existing_tag:
                row.status = "exists"
            if row.ready and row.kind is not None:
                row.preview_tag = row.tag or self._next_tag(row.kind, next_numbers, seen_tags)
                self._warn_if_worn(row)
                if not row.tag and not row.serial:
                    row.warnings.append(
                        "No serial number or asset tag, so importing this file again would add "
                        "it again. After importing, save the file with its new tags."
                    )
            rows.append(row)
        return ImportPlan(rows, grid.ignored_columns)

    def _warn_if_worn(self, row: ImportRow) -> None:
        """A battery entered at or past its cycle limit is grounded as soon as it is imported."""
        kind, cycles = row.kind, row.usage.get(Meter.CYCLES)
        if kind is None or cycles is None or kind.category is not Category.BATTERY:
            return
        policy = self._s.battery_policies.get(policy_id(kind.id))
        if policy is not None and cycles >= policy.cycle_limit:
            row.warnings.append(
                f"{cycles:f} cycles is at or past the limit of {policy.cycle_limit}: it will be "
                "grounded straight away."
            )

    def _kinds(self) -> dict[str, ItemType]:
        out: dict[str, ItemType] = {}
        for t in self._s.item_types.list():
            out[t.name.lower()] = t
            out[t.code.lower()] = t
        return out

    def _sites(self) -> dict[str, Site]:
        out: dict[str, Site] = {}
        for s in self._s.sites.list():
            for name in (s.code, s.name, s.label):
                out[name.lower()] = s
        return out

    def _read_row(
        self,
        number: int,
        values: dict[str, Any],
        kinds: dict[str, ItemType],
        sites: dict[str, Site],
    ) -> ImportRow:
        row = ImportRow(number)
        problems = row.problems

        def text(key: str) -> str:
            return cell_text(values.get(key))

        def when(key: str) -> date | None:
            try:
                return cell_date(values.get(key))
            except ValueError as e:
                problems.append(f"{_BY_KEY[key].header}: {e}")
                return None

        # What it is
        kind_text = text("kind")
        kind = kinds.get(kind_text.lower()) if kind_text else None
        if not kind_text:
            problems.append("Kind of equipment is empty.")
        elif kind is None:
            problems.append(
                f"'{kind_text}' is not a kind of equipment; pick one from the Kinds sheet."
            )
        elif kind.tracking is TrackingMode.CONSUMABLE:
            problems.append(
                f"{kind.name}s are counted on the GCP stock page, not registered one by one."
            )
            kind = None
        row.kind = kind

        row.tag = text("tag").upper()
        row.serial = text("serial") or None
        row.make = text("make") or None
        row.model = text("model") or None
        row.notes = text("notes")
        row.acquired_on = when("acquired_on")
        row.warranty_until = when("warranty_until")
        site_text = text("home_site")
        if site_text:
            row.site = sites.get(site_text.lower())
            if row.site is None:
                problems.append(f"Home site '{site_text}' does not exist; use a code from the "
                                "Sites sheet, or add the site first.")  # fmt: skip

        # Usage so far
        for key, meter, whole in (("hours", Meter.HOURS, False), ("cycles", Meter.CYCLES, True),
                                  ("landings", Meter.LANDINGS, True)):  # fmt: skip
            label = _BY_KEY[key].header
            try:
                amount = cell_number(values.get(key), label, whole=whole)
            except ValueError as e:
                problems.append(str(e))
                continue
            if amount is None:
                continue
            if kind is not None and meter not in kind.meters:
                problems.append(f"{kind.name} does not count {meter.value}; leave {label} empty.")
                continue
            row.usage[meter] = amount

        # Documents
        if kind is not None:
            self._read_documents(row, kind, text, when)

        # The asset itself, through the same rules as registering by hand.
        if kind is not None:
            try:
                candidate = Asset.build(
                    id=AssetId(uuid7()), item_type_id=kind.id,
                    asset_tag=row.tag or f"{kind.tag_prefix or 'AST'}-0001",
                    serial_number=row.serial, make=row.make, model=row.model,
                    acquired_on=row.acquired_on, warranty_until=row.warranty_until,
                    home_site_id=row.site.id if row.site else None, notes=row.notes,
                )  # fmt: skip
                check_asset_against_type(candidate, kind)
            except DomainError as e:
                problems.extend(_sentences(e))
        return row

    @staticmethod
    def _read_documents(
        row: ImportRow,
        kind: ItemType,
        text: Callable[[str], str],
        when: Callable[[str], date | None],
    ) -> None:
        problems = row.problems
        drone = kind.category is Category.DRONE
        uin = text("uin")
        if uin:
            if drone:
                row.documents.append(PlannedDocument(DocumentKind.UIN, uin))
            else:
                problems.append("UIN is for drone airframes only; leave it empty.")
        for key, until_key, doc_kind, allowed, who in (
            ("insurance", "insurance_until", DocumentKind.INSURANCE, drone, "drone airframes"),
            ("calibration", "calibration_until", DocumentKind.CALIBRATION,
             kind.tracks_calibration, "DGPS receivers and PPK bases"),
        ):  # fmt: skip
            reference, until = text(key), when(until_key)
            header = _BY_KEY[key].header
            if not reference and until is None:
                continue
            if not allowed:
                problems.append(f"{header} is for {who} only; leave it empty.")
            elif not reference:
                problems.append(f"{_BY_KEY[until_key].header} is filled but {header} is empty.")
            elif until is None:
                problems.append(f"{header} needs {_BY_KEY[until_key].header}.")
            else:
                row.documents.append(PlannedDocument(doc_kind, reference, until))

    def _check_identity(
        self,
        row: ImportRow,
        seen_tags: dict[str, int],
        seen_serials: dict[tuple[ItemTypeId, str], int],
    ) -> None:
        kind = row.kind
        if kind is None:
            return
        by_serial = self._s.assets.find_by_serial(kind.id, row.serial) if row.serial else None
        by_tag = self._s.assets.find_by_tag(row.tag) if row.tag else None
        if by_serial is not None and (by_tag is None or by_tag.id == by_serial.id):
            row.existing_tag = by_serial.asset_tag  # already registered: skip quietly
        elif by_tag is not None:
            if row.serial and by_tag.serial_number and by_tag.serial_number != row.serial:
                row.problems.append(
                    f"Asset tag {row.tag} is already used by another item "
                    f"(serial {by_tag.serial_number})."
                )
            elif by_tag.item_type_id != kind.id:
                row.problems.append(f"Asset tag {row.tag} is already used by another kind of item.")
            else:
                row.existing_tag = by_tag.asset_tag
        if row.existing_tag:
            return
        if row.tag:
            if row.tag in seen_tags:
                row.problems.append(f"Asset tag {row.tag} is also on row {seen_tags[row.tag]}.")
            else:
                seen_tags[row.tag] = row.number
        if row.serial:
            key = (kind.id, row.serial.lower())
            if key in seen_serials:
                row.problems.append(
                    f"Serial number {row.serial} is also on row {seen_serials[key]}."
                )
            else:
                seen_serials[key] = row.number

    def _next_tag(
        self, kind: ItemType, next_numbers: dict[str, int], seen_tags: dict[str, int]
    ) -> str:
        prefix = kind.tag_prefix or "AST"
        if prefix not in next_numbers:
            taken = [
                int(a.asset_tag.split("-", 1)[1])
                for a in self._s.assets.list(include_deleted=True)
                if a.asset_tag.startswith(f"{prefix}-") and a.asset_tag.split("-", 1)[1].isdigit()
            ]
            next_numbers[prefix] = max(taken, default=0)
        while True:
            next_numbers[prefix] += 1
            tag = f"{prefix}-{next_numbers[prefix]:04d}"
            if tag not in seen_tags:
                return tag

    # ------------------------------------------------------------------ run

    def run(self, contexts: Callable[[], CommandContext], plan: ImportPlan) -> ImportResult:
        """Registers every ready row, one command each; problems on one row stop only that row."""
        imported: list[ImportRow] = []
        failed: list[ImportRow] = []
        for row in plan.rows:
            if not row.ready or row.kind is None:
                continue
            try:
                ctx = contexts()
                actor = ctx.require_actor()
                tag = row.tag or self._assets.suggest_tag(actor, row.kind.id)
                asset_id = self._assets.register(
                    ctx, item_type_id=row.kind.id, asset_tag=tag, serial_number=row.serial,
                    make=row.make, model=row.model, acquired_on=row.acquired_on,
                    warranty_until=row.warranty_until, notes=row.notes,
                    home_site_id=LocationId(row.site.id) if row.site else None,
                    opening_balances=row.usage or None,
                )  # fmt: skip
                for doc in row.documents:
                    self._registry.add_document(
                        contexts(), asset_id, kind=doc.kind, reference=doc.reference,
                        valid_until=doc.valid_until,
                    )  # fmt: skip
                row.imported_tag = tag
                imported.append(row)
            except DomainError as e:
                row.status = "problem"
                row.problems = _sentences(e)
                failed.append(row)
        skipped = sum(1 for r in plan.rows if r not in imported and r not in failed)
        return ImportResult(imported, failed, skipped)


def _sentences(error: Exception) -> list[str]:
    """Each problem in an error as its own sentence."""
    raw = getattr(error, "problems", None) or re.split(r";\s*", str(error))
    parts = [p.strip() for p in raw if p and p.strip()]
    return [p[0].upper() + p[1:] + ("" if p.endswith(".") else ".") for p in parts] or [str(error)]


def summary(plan: ImportPlan) -> str:
    """e.g. "12 ready to import · 2 already in the app · 1 with problems"."""
    parts: list[str] = [f"{plural(plan.count('ready'), 'row')} ready to import"]
    if plan.count("exists"):
        parts.append(f"{plan.count('exists')} already in the app")
    if plan.count("problem"):
        parts.append(f"{plural(plan.count('problem'), 'row')} with problems")
    return " · ".join(parts)


def kinds_for_template(types: Iterable[ItemType]) -> list[dict[str, str]]:
    """The Kinds sheet: what each kind needs."""
    out = []
    for t in sorted(types, key=lambda x: (x.category.value, x.name)):
        if not t.is_active or t.tracking is TrackingMode.CONSUMABLE:
            continue
        documents = []
        if t.category is Category.DRONE:
            documents += ["UIN", "insurance"]
        if t.tracks_calibration:
            documents.append("calibration certificate")
        out.append(
            {
                "kind": t.name,
                "prefix": f"{t.tag_prefix}-" if t.tag_prefix else "",
                "serial": "Required" if t.tracking is TrackingMode.SERIALIZED else "If it has one",
                "usage": ", ".join(m.value for m in Meter if m in t.meters) or "None",
                "documents": ", ".join(documents) or "None",
            }
        )
    return out
