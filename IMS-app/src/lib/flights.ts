/**
 * Flights as the desktop shows them (src/ims/ui/viewmodels/projects.py): numbered F-01,
 * F-02 ... per project, grouped by day in the order flown, and the setup of the last
 * flight for "Next flight". The flight timer works in clock minutes, like the server.
 */
import { dateText, hoursText } from './format';
import type { ProjectFlight } from './types';

export const flightLabel = (n: number) => (n ? `F-${String(n).padStart(2, '0')}` : 'Flight');

/** A Date as the clock time the server stores: "10:05". */
export function clockText(d: Date): string {
  return `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`;
}

/** Whole minutes between two clock times as the server counts them; null if not after. */
export function clockMinutes(tookOff: string, landed: string): number | null {
  const toMin = (t: string) => {
    const m = /^(\d{1,2}):(\d{2})$/.exec(t);
    return m && Number(m[1]) < 24 && Number(m[2]) < 60 ? Number(m[1]) * 60 + Number(m[2]) : null;
  };
  const a = toMin(tookOff);
  const b = toMin(landed);
  return a === null || b === null || b <= a ? null : b - a;
}

/** "00:23:41" for the running timer. */
export function stopwatch(ms: number): string {
  const s = Math.max(0, Math.floor(ms / 1000));
  return [Math.floor(s / 3600), Math.floor(s / 60) % 60, s % 60].map((x) => String(x).padStart(2, '0')).join(':');
}

export type FlightDay = { day: string; when: string; summary: string; flights: ProjectFlight[] };

/** Days newest first; within a day, the flights in the order flown. */
export function flightDays(flights: ProjectFlight[]): FlightDay[] {
  const days: FlightDay[] = [];
  for (const f of flights) {
    let d = days.find((x) => x.day === f.flownOn);
    if (!d) days.push((d = { day: f.flownOn, when: dateText(f.flownOn), summary: '', flights: [] }));
    d.flights.push(f);
  }
  days.sort((a, b) => (a.day < b.day ? 1 : -1));
  for (const d of days) {
    d.flights.sort((a, b) => a.flightNo - b.flightNo);
    const done = d.flights.filter((f) => !f.void);
    const hours = done.reduce((sum, f) => sum + Number(f.hours), 0);
    d.summary = `${done.length} flight${done.length === 1 ? '' : 's'} · ${hoursText(hours)}`;
  }
  return days;
}

export type NextFlight = {
  deploymentId: string;
  droneId: string;
  pilotId: string;
  batteryIds: string[];
  mediaIds: string[];
  ppkBaseId: string | null;
  mission: string;
  after: string;
};

/** The last flight that is not cancelled, on a deployment still open for logging. */
export function nextFlight(flights: ProjectFlight[], loggable: string[]): NextFlight | null {
  const last = [...flights]
    .filter((f) => !f.void && loggable.includes(f.deploymentId))
    .sort((a, b) => (a.flownOn === b.flownOn ? b.flightNo - a.flightNo : a.flownOn < b.flownOn ? 1 : -1))[0];
  return last ? {
    deploymentId: last.deploymentId, droneId: last.droneId, pilotId: last.pilotId,
    batteryIds: last.batteryIds ?? [], mediaIds: last.mediaIds ?? [], ppkBaseId: last.ppkBaseId ?? null, mission: last.mission ?? '',
    after: flightLabel(last.flightNo),
  } : null;
}
