/**
 * The outbox: field work saved on the phone while there is no signal, sent later.
 *
 * Mines often have no signal. When logging a flight or survey, reporting a defect,
 * recording a battery check or returning equipment fails only because the phone is
 * offline, the action is kept here with its command id, then sent in the order it was
 * made as soon as the phone is online again. The server runs each command id once, so a
 * send that is repeated (the reply was lost) can never record anything twice.
 *
 * If the server refuses a saved action when it finally arrives (the drone was grounded
 * in the meantime, the equipment was already returned ...), it stays in the outbox
 * with the reason, so the person sees it and decides; nothing is dropped silently.
 *
 * The outbox belongs to the person who saved it: another person signing in on the same
 * phone never sends someone else's work.
 */
import AsyncStorage from '@react-native-async-storage/async-storage';

import { api, toApiError } from './api';

/** The actions that may wait for a signal (check-out needs the live readiness check). */
export const QUEUEABLE = {
  logFlight: api.logFlight,
  logSurvey: api.logSurvey,
  reportDefect: api.reportDefect,
  recordBatteryCheck: api.recordBatteryCheck,
  returnDeployment: api.returnDeployment,
} as const;
export type QueueableAction = keyof typeof QUEUEABLE;

export type OutboxEntry = {
  commandId: string;
  action: QueueableAction;
  args: unknown;
  /** What it is, in words: "Flight on DRN-0001, 20 Nov". */
  label: string;
  savedAt: string;
  /** Set when the server refused it: the reason, to show. */
  failed?: string;
};

const keyFor = (userId: string) => `ims.outbox.${userId}`;

export async function readOutbox(userId: string): Promise<OutboxEntry[]> {
  try {
    const text = await AsyncStorage.getItem(keyFor(userId));
    const parsed: unknown = text ? JSON.parse(text) : [];
    return Array.isArray(parsed) ? (parsed as OutboxEntry[]) : [];
  } catch {
    return [];
  }
}

async function writeOutbox(userId: string, entries: OutboxEntry[]): Promise<void> {
  if (entries.length) await AsyncStorage.setItem(keyFor(userId), JSON.stringify(entries));
  else await AsyncStorage.removeItem(keyFor(userId));
}

export async function enqueue(userId: string, entry: Omit<OutboxEntry, 'savedAt'>, now = new Date()): Promise<OutboxEntry[]> {
  const entries = await readOutbox(userId);
  if (!entries.some((e) => e.commandId === entry.commandId)) entries.push({ ...entry, savedAt: now.toISOString() });
  await writeOutbox(userId, entries);
  return entries;
}

export async function removeEntry(userId: string, commandId: string): Promise<OutboxEntry[]> {
  const entries = (await readOutbox(userId)).filter((e) => e.commandId !== commandId);
  await writeOutbox(userId, entries);
  return entries;
}

export type FlushResult = { sent: number; failed: number; offline: boolean; signedOut: boolean; entries: OutboxEntry[] };

/**
 * Sends waiting actions in order. Stops at the first "still offline" (the rest keep their
 * order for next time); a refusal is recorded on that entry and sending goes on.
 */
export async function flush(userId: string): Promise<FlushResult> {
  const entries = await readOutbox(userId);
  const result: FlushResult = { sent: 0, failed: 0, offline: false, signedOut: false, entries };
  const keep: OutboxEntry[] = [];
  for (let i = 0; i < entries.length; i += 1) {
    const entry = entries[i];
    if (entry.failed || result.offline || result.signedOut) {
      keep.push(entry);
      continue;
    }
    try {
      const send = QUEUEABLE[entry.action] as (id: string, args: unknown) => Promise<unknown>;
      await send(entry.commandId, entry.args);
      result.sent += 1;
    } catch (e) {
      const err = toApiError(e);
      if (err.kind === 'offline' || err.kind === 'unknown') {
        result.offline = true; // try again later, same order
        keep.push(entry);
      } else if (err.kind === 'signedOut') {
        result.signedOut = true;
        keep.push(entry);
      } else {
        result.failed += 1;
        keep.push({ ...entry, failed: err.message });
      }
    }
  }
  await writeOutbox(userId, keep);
  result.entries = keep;
  return result;
}
