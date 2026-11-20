/**
 * Runs one action (check out, return, log ...) with its own command id.
 *
 * If the reply is lost (the signal drops after the server did the work) and the person
 * taps again, the same id is sent, so the server returns the first result instead of
 * doing it twice. A fresh id is made only after the action has succeeded.
 *
 * Field actions may pass ``offline``: when the phone has no signal, the action is saved
 * in the outbox (lib/outbox.ts) with its command id and sent later, and ``run`` returns
 * QUEUED so the screen can close as if done. Anything else (a rule refused it) is shown.
 */
import { useQueryClient } from '@tanstack/react-query';
import { useCallback, useRef, useState } from 'react';

import { useAuth } from '../auth/AuthProvider';
import { newCommandId, toApiError } from './api';
import type { QueueableAction } from './outbox';
import { useOutbox } from './OutboxProvider';

export const QUEUED = 'queued' as const;

export type OfflineOption<A> = { action: QueueableAction; label: (args: A) => string };

export function useAction<A, R>(action: (commandId: string, args: A) => Promise<R>, offline?: OfflineOption<A>) {
  const { signOut } = useAuth();
  const queryClient = useQueryClient();
  const outbox = useOutbox();
  const commandId = useRef(newCommandId());
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const run = useCallback(async (args: A): Promise<R | typeof QUEUED | null> => {
    if (busy) return null; // one tap, one request
    setBusy(true);
    setError(null);
    try {
      const result = await action(commandId.current, args);
      commandId.current = newCommandId();
      await queryClient.invalidateQueries(); // everything shown is refreshed from the server
      return result;
    } catch (e) {
      const err = toApiError(e);
      if (err.kind === 'offline' && offline && outbox) {
        await outbox.save({ commandId: commandId.current, action: offline.action, args, label: offline.label(args) });
        commandId.current = newCommandId();
        return QUEUED;
      }
      if (err.kind === 'signedOut') await signOut(err.message);
      else setError(err.message);
      return null;
    } finally {
      setBusy(false);
    }
  }, [action, busy, queryClient, signOut, offline, outbox]);

  return { run, busy, error, setError };
}
