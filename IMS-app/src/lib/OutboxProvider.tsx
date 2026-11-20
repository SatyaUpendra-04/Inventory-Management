/**
 * Keeps the outbox (lib/outbox.ts) moving: sends what is waiting when the app starts or
 * comes back to the front, every 30 seconds while something waits, and when asked. The
 * screens see what is waiting through useOutbox().
 */
import { useQueryClient } from '@tanstack/react-query';
import { createContext, type ReactNode, useCallback, useContext, useEffect, useMemo, useRef, useState } from 'react';
import { AppState } from 'react-native';

import { useAuth } from '../auth/AuthProvider';
import { enqueue, flush, type OutboxEntry, readOutbox, removeEntry } from './outbox';

export const RETRY_MS = 30_000;

export type OutboxState = {
  entries: OutboxEntry[];
  waiting: number;
  failed: number;
  sending: boolean;
  lastSent: number;
  save: (entry: Omit<OutboxEntry, 'savedAt'>) => Promise<void>;
  sendNow: () => Promise<void>;
  remove: (commandId: string) => Promise<void>;
};

const OutboxContext = createContext<OutboxState | null>(null);

/** The outbox, or null when the screen is shown without one (as in some tests). */
export function useOutbox(): OutboxState | null {
  return useContext(OutboxContext);
}

export function OutboxProvider({ children }: { children: ReactNode }) {
  const { me } = useAuth();
  const userId = me?.id ?? null;
  const queryClient = useQueryClient();
  const [entries, setEntries] = useState<OutboxEntry[]>([]);
  const [sending, setSending] = useState(false);
  const [lastSent, setLastSent] = useState(0);
  const busy = useRef(false);

  const sendNow = useCallback(async () => {
    if (!userId || busy.current) return;
    busy.current = true;
    setSending(true);
    try {
      const result = await flush(userId);
      setEntries(result.entries);
      if (result.sent) {
        setLastSent(result.sent);
        await queryClient.invalidateQueries();
      }
    } finally {
      busy.current = false;
      setSending(false);
    }
  }, [userId, queryClient]);

  const save = useCallback(async (entry: Omit<OutboxEntry, 'savedAt'>) => {
    if (!userId) return;
    setEntries(await enqueue(userId, entry));
  }, [userId]);

  const remove = useCallback(async (commandId: string) => {
    if (!userId) return;
    setEntries(await removeEntry(userId, commandId));
  }, [userId]);

  // on sign-in: load this person's outbox and try to send it
  useEffect(() => {
    let alive = true;
    if (!userId) return undefined;
    readOutbox(userId).then((loaded) => {
      if (!alive) return;
      setEntries(loaded);
      if (loaded.some((e) => !e.failed)) void sendNow();
    }).catch(() => undefined);
    return () => { alive = false; };
  }, [userId, sendNow]);

  const shown = useMemo(() => (userId ? entries : []), [userId, entries]); // never someone else's
  const waiting = shown.filter((e) => !e.failed).length;
  // while something waits: every 30 seconds, and whenever the app comes back to the front
  useEffect(() => {
    if (!waiting) return undefined;
    const timer = setInterval(() => void sendNow(), RETRY_MS);
    const sub = AppState.addEventListener('change', (s) => { if (s === 'active') void sendNow(); });
    return () => { clearInterval(timer); sub.remove(); };
  }, [waiting, sendNow]);

  const value = useMemo<OutboxState>(() => ({
    entries: shown, waiting, failed: shown.length - waiting, sending, lastSent, save, sendNow, remove,
  }), [shown, waiting, sending, lastSent, save, sendNow, remove]);
  return <OutboxContext.Provider value={value}>{children}</OutboxContext.Provider>;
}
