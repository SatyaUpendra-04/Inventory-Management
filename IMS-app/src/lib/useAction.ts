/**
 * Runs one action (check out, return, log ...) with its own command id.
 *
 * If the reply is lost (the signal drops after the server did the work) and the person
 * taps again, the same id is sent, so the server returns the first result instead of
 * doing it twice. A fresh id is made only after the action has succeeded.
 */
import { useQueryClient } from '@tanstack/react-query';
import { useCallback, useRef, useState } from 'react';

import { useAuth } from '../auth/AuthProvider';
import { newCommandId, toApiError } from './api';

export function useAction<A, R>(action: (commandId: string, args: A) => Promise<R>) {
  const { signOut } = useAuth();
  const queryClient = useQueryClient();
  const commandId = useRef(newCommandId());
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const run = useCallback(async (args: A): Promise<R | null> => {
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
      if (err.kind === 'signedOut') await signOut(err.message);
      else setError(err.message);
      return null;
    } finally {
      setBusy(false);
    }
  }, [action, busy, queryClient, signOut]);

  return { run, busy, error, setError };
}
