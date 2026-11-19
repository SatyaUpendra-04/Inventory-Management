/** Words and numbers as people read them, matching the desktop app. */
import type { Custody, ProjectStatus, ProjectSummary, Serviceability } from './types';

export type Tone = 'success' | 'warning' | 'danger' | 'info' | 'neutral';

export const SERVICEABILITY: Record<Serviceability, [Tone, string]> = {
  serviceable: ['success', 'Serviceable'],
  limited: ['warning', 'Limited'],
  unserviceable: ['danger', 'Grounded'],
  retired: ['neutral', 'Retired'],
};

export const CUSTODY: Record<Custody, string> = {
  in_store: 'In store',
  reserved: 'Reserved',
  deployed: 'Out on a project',
  in_maintenance: 'In maintenance',
  in_transit: 'In transit',
  disposed: 'Disposed',
};

export const PROJECT_STATUS: Record<ProjectStatus, [Tone, string]> = {
  planned: ['info', 'Planned'],
  active: ['success', 'Active'],
  completed: ['neutral', 'Completed'],
  cancelled: ['neutral', 'Cancelled'],
};

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/** "2026-11-08" -> "08 Nov 2026" (dates travel as ISO text, never as time-zoned instants). */
export function dateText(iso: string | null | undefined): string {
  if (!iso) return '—';
  const [y, m, d] = iso.slice(0, 10).split('-');
  const month = MONTHS[Number(m) - 1];
  return month ? `${d} ${month} ${y}` : iso;
}

/** A calendar day as ISO text, from a Date in the phone's local time. */
export function isoDay(date: Date): string {
  const pad = (n: number) => String(n).padStart(2, '0');
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`;
}

/** The Date for an ISO day, at local noon (safe from time-zone edge cases). */
export function dayDate(iso: string): Date {
  const [y, m, d] = iso.split('-').map(Number);
  return new Date(y, m - 1, d, 12);
}

/**
 * Minutes typed by the pilot -> hours with two decimals, rounded half up, exactly as the
 * desktop does (45 -> "0.75", 38 -> "0.63"). Null if it is not a whole number of minutes.
 */
export function minutesToHours(minutes: string): string | null {
  const text = minutes.trim();
  if (!/^\d{1,4}$/.test(text)) return null;
  const hundredths = Math.floor((Number(text) * 100 * 2 + 60) / 120); // round(m / 60, 2) half up
  return (hundredths / 100).toFixed(2);
}

/** 0.75 -> "45 min", 1.25 -> "1 h 15 min", 2 -> "2 h". */
export function hoursText(hours: number | string): string {
  const total = Math.round(Number(hours) * 60);
  const h = Math.floor(total / 60);
  const m = total % 60;
  if (h === 0) return `${m} min`;
  return m === 0 ? `${h} h` : `${h} h ${m} min`;
}

/** A whole number in a range, or null if the text is not one. */
export function wholeNumber(text: string, min: number, max: number): number | null {
  const value = text.trim();
  if (!/^\d+$/.test(value)) return null;
  const n = Number(value);
  return n >= min && n <= max ? n : null;
}

/** A decimal with at most `places` decimals in a range, as text for the API, or null. */
export function decimal(text: string, places: number, min: number, max: number): string | null {
  const value = text.trim().replace(',', '.');
  if (!new RegExp(`^\\d+(\\.\\d{1,${places}})?$`).test(value)) return null;
  const n = Number(value);
  return n >= min && n <= max ? value : null;
}

export function plural(count: number, one: string, many = `${one}s`): string {
  return `${count} ${count === 1 ? one : many}`;
}

/** "2 flights, 1 h 15 min · 1 survey session, 3 h": your own work on a project. */
export function workLine(p: ProjectSummary): string {
  const parts: string[] = [];
  if (p.myFlights) parts.push(`${plural(p.myFlights, 'flight')}, ${hoursText(p.myFlightHours)}`);
  if (p.mySessions) parts.push(`${plural(p.mySessions, 'survey session')}, ${hoursText(p.mySurveyHours)}`);
  return parts.join(' · ');
}
