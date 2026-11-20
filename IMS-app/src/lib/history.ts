/**
 * Turning an item's history (asset_history) and a person's work (person_detail) into
 * what the screens draw: the headline numbers, the month bars, the battery trend and
 * the timeline entries. Pure functions, so they are tested on their own.
 */
import type { Tone } from './format';
import type { AssetDetail, AssetHistory, PersonDetail } from './types';

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/** "2026-11-08" -> "08 Nov". */
export function shortDate(iso: string | null | undefined): string {
  if (!iso) return '—';
  const [, m, d] = iso.slice(0, 10).split('-');
  return `${d} ${MONTHS[Number(m) - 1] ?? ''}`.trim();
}

export type HeadStat = { label: string; value: number; decimals?: number; suffix?: string; icon: string };

/** The three numbers on an item's hero: what matters depends on what it is. */
export function itemStats(a: AssetDetail, h: AssetHistory | undefined): HeadStat[] {
  const t = h?.totals;
  const n = (v: number | undefined | null) => Number(v ?? 0);
  if (a.category === 'battery') {
    return [
      { label: 'Cycles', value: n(t?.cycles ?? a.meters?.cycles), icon: 'sync' },
      { label: 'Flights', value: n(t?.flights), icon: 'airplane' },
      { label: 'Health', value: n(a.battery?.health), suffix: a.battery?.health === null ? '' : '%', icon: 'heart-pulse' },
    ];
  }
  if (a.isDrone || a.category === 'drone') {
    return [
      { label: 'Flight hours', value: n(t?.hours ?? a.meters?.hours), decimals: 1, icon: 'clock-outline' },
      { label: 'Flights', value: n(t?.flights), icon: 'airplane' },
      { label: 'Projects', value: n(t?.projects), icon: 'briefcase-outline' },
    ];
  }
  if ((h?.meters ?? []).includes('hours')) {
    return [
      { label: 'Hours', value: n(t?.hours ?? a.meters?.hours), decimals: 1, icon: 'clock-outline' },
      { label: t?.surveys ? 'Surveys' : 'Flights', value: n(t?.surveys || t?.flights), icon: 'map-marker-path' },
      { label: 'Projects', value: n(t?.projects), icon: 'briefcase-outline' },
    ];
  }
  return [
    { label: 'Projects', value: n(t?.projects), icon: 'briefcase-outline' },
    { label: 'Days out', value: n(t?.daysOut), icon: 'calendar-range' },
    { label: 'Defects', value: n(t?.defects), icon: 'alert-circle-outline' },
  ];
}

/** The meter its month bars show: cycles for batteries, else hours, else landings. */
export function usageMeter(h: AssetHistory): 'hours' | 'cycles' | 'landings' | null {
  if (h.meters.includes('hours')) return 'hours';
  if (h.meters.includes('cycles')) return 'cycles';
  if (h.meters.includes('landings')) return 'landings';
  return null;
}

export function usageBars(h: AssetHistory, today: string) {
  const meter = usageMeter(h);
  const current = today.slice(0, 7);
  return {
    meter,
    data: h.usage.map((m) => ({ label: m.label, values: [meter ? Number(m[meter]) : 0], highlight: m.month === current })),
    total: meter ? h.usage.reduce((s, m) => s + Number(m[meter]), 0) : 0,
  };
}

/** Battery health over time, oldest first, from checks that measured it. */
export function healthTrend(h: AssetHistory) {
  return h.batteryChecks.filter((c) => c.health !== null).map((c) => ({ label: shortDate(c.on), value: Number(c.health) }));
}

const TIMELINE_ICON = {
  out: 'logout-variant',
  back: 'login-variant',
  status: 'shield-check-outline',
  move: 'swap-horizontal',
  wrench: 'wrench-outline',
  defect: 'alert-circle-outline',
  battery: 'battery-heart-variant',
  target: 'crosshairs-gps',
  chip: 'chip',
  part: 'puzzle-outline',
} as const;

export function timelineEntries(h: AssetHistory) {
  return h.timeline.map((e, i) => ({
    key: `${e.on}-${i}`, on: shortDate(e.on), title: e.title, detail: e.detail || undefined,
    by: e.by ?? undefined, tone: e.tone as Tone, icon: TIMELINE_ICON[e.icon] ?? 'circle-small',
  }));
}

export const DEFECT_STATE: Record<string, [Tone, string]> = {
  reported: ['warning', 'Reported'],
  grounded: ['danger', 'Grounded'],
  deferred: ['info', 'Deferred'],
  rectified: ['success', 'Fixed'],
  cancelled: ['neutral', 'Cancelled'],
};

export const WORK_ORDER_STATE: Record<string, [Tone, string]> = {
  open: ['info', 'Open'],
  in_progress: ['info', 'In progress'],
  awaiting_parts: ['warning', 'Waiting for parts'],
  completed: ['warning', 'Awaiting sign-off'],
  certified: ['success', 'Signed off'],
  cancelled: ['neutral', 'Cancelled'],
};

/** A person's month bars: flight and survey hours stacked. */
export function personBars(d: PersonDetail, today: string) {
  const current = today.slice(0, 7);
  return d.monthly.map((m) => ({ label: m.label.slice(0, 3), values: [Number(m.flightHours), Number(m.surveyHours)], highlight: m.month === current }));
}

export const LICENCE: Record<string, [Tone, string]> = {
  valid: ['success', 'Licence valid'],
  expiring: ['warning', 'Licence expiring'],
  expired: ['danger', 'Licence expired'],
  none: ['neutral', 'No pilot licence'],
};
