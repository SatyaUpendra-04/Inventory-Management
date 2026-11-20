/**
 * The check-out cart, with the same rules as the desktop (src/ims/ui/viewmodels/cart.py):
 * what can go out on its own, readiness problems put on the item they are about (by its
 * tag), and a ready item of the same kind to swap in for one that cannot go.
 */
import type { AssetBrief, KitCard, Tile } from './types';

export const TILES: { key: Tile; label: string }[] = [
  { key: 'kits', label: 'Kits' },
  { key: 'drone', label: 'Drones' },
  { key: 'battery', label: 'Batteries' },
  { key: 'gnss', label: 'DGPS' },
  { key: 'field', label: 'Field kit' },
];

const TAG = /^([A-Z][A-Z0-9]*-\d+)\b/;
const FREE = ['in_store', 'reserved'];

/** Free to check out on its own: in store, not retired, not a part fitted to a drone. */
export function canGo(item: AssetBrief): boolean {
  return FREE.includes(item.custody) && item.serviceability !== 'retired' && !item.isComponent;
}

/** Items that can be added one by one: kit members go with their kit. */
export function shopItems(equipment: AssetBrief[]): AssetBrief[] {
  return equipment.filter((e) => canGo(e) && !e.kitId);
}

/** "BAT-0005 (Drone flight battery) is grounded." -> "Grounded". */
export function problemText(line: string, tag: string): string {
  let rest = line.slice(tag.length).replace(/^\s*(\([^)]*\))?\s*:?\s*/, '').replace(/\.$/, '');
  if (rest.startsWith('is ')) rest = rest.slice(3);
  return rest.charAt(0).toUpperCase() + rest.slice(1);
}

/** Readiness lines split into those about one item (by its tag) and the rest. */
export function byTag(lines: string[]): { tagged: Record<string, string[]>; other: string[] } {
  const tagged: Record<string, string[]> = {};
  const other: string[] = [];
  for (const line of lines) {
    const m = TAG.exec(line);
    if (m) (tagged[m[1]] ??= []).push(problemText(line, m[1]));
    else other.push(line);
  }
  return { tagged, other };
}

export type CartRow = AssetBrief & {
  kitCode: string | null;
  problems: string[];
  swap: { id: string; tag: string } | null;
};

export function cartRows(
  assetIds: string[],
  equipment: AssetBrief[],
  kits: KitCard[],
  kitIds: string[],
  blockers: string[],
  warnings: string[],
): { rows: CartRow[]; otherBlockers: string[]; otherWarnings: string[] } {
  const bad = byTag(blockers);
  const doubtful = byTag(warnings);
  const byId = new Map(equipment.map((e) => [e.id, e]));
  const kitOf = new Map<string, KitCard>();
  for (const k of kits) if (kitIds.includes(k.id)) for (const m of k.memberIds ?? []) kitOf.set(m, k);
  const inCart = new Set(assetIds);
  const taken = new Set<string>();
  const sorted = [...equipment].sort((a, b) => a.tag.localeCompare(b.tag));
  const rows: CartRow[] = [];
  for (const id of assetIds) {
    const item = byId.get(id);
    if (!item) continue;
    const kit = kitOf.get(id);
    const row: CartRow = { ...item, kitId: kit?.id ?? null, kitCode: kit?.code ?? null, problems: bad.tagged[item.tag] ?? [], swap: null };
    if (row.problems.length) {
      row.tone = 'danger';
      row.note = row.problems[0];
      const spare = sorted.find((s) => s.typeCode === item.typeCode && !inCart.has(s.id) && !taken.has(s.id)
        && canGo(s) && !s.kitId && s.tone === 'success');
      if (spare) {
        taken.add(spare.id);
        row.swap = { id: spare.id, tag: spare.tag };
      }
    } else if (doubtful.tagged[item.tag]) {
      row.tone = 'warning';
      row.note = doubtful.tagged[item.tag][0];
    }
    rows.push(row);
  }
  return { rows, otherBlockers: bad.other, otherWarnings: doubtful.other };
}

/** Everything that goes: every member of the chosen kits, then the single items, once each. */
export function allIds(kits: KitCard[], kitIds: string[], assetIds: string[]): string[] {
  const out: string[] = [];
  for (const k of kits) if (kitIds.includes(k.id)) for (const m of k.memberIds ?? []) if (!out.includes(m)) out.push(m);
  for (const a of assetIds) if (!out.includes(a)) out.push(a);
  return out;
}
