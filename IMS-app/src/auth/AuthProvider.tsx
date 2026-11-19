/**
 * Signing in and out, the signed-in person's IMS profile, and the app lock.
 *
 * - Sessions are Supabase Auth sessions kept in the phone's secure store.
 * - After signing in, the IMS profile is loaded at once: an account that is not set up in
 *   IMS, or has been deactivated, is signed straight back out with the reason.
 * - App lock: after 5 minutes in the background the app asks for the phone's own
 *   fingerprint, face or PIN before showing anything again.
 * - Signing out clears the session and every cached answer.
 */
import type { Session } from '@supabase/supabase-js';
import { useQueryClient } from '@tanstack/react-query';
import * as LocalAuthentication from 'expo-local-authentication';
import { createContext, type ReactNode, useCallback, useContext, useEffect, useMemo, useRef, useState } from 'react';
import { AppState } from 'react-native';

import { api, ApiError, toApiError } from '../lib/api';
import { supabase } from '../lib/supabase';
import type { Me } from '../lib/types';

export const LOCK_AFTER_MS = 5 * 60 * 1000;

type AuthState = {
  ready: boolean;
  session: Session | null;
  me: Me | null;
  locked: boolean;
  error: string | null;
  signIn: (email: string, password: string) => Promise<void>;
  signOut: (reason?: string) => Promise<void>;
  unlock: () => Promise<void>;
  refreshMe: () => Promise<void>;
  changePassword: (current: string, next: string) => Promise<void>;
};

const AuthContext = createContext<AuthState | null>(null);

/** Supabase Auth errors as plain sentences (never revealing whether an email exists). */
export function signInMessage(error: { message?: string; status?: number } | null): string {
  const message = error?.message ?? '';
  if (error?.status === 429 || /rate limit|too many/i.test(message)) {
    return 'Too many attempts. Wait a few minutes, then try again.';
  }
  if (/invalid login credentials|invalid.*(email|password)/i.test(message)) return 'Wrong email or password.';
  if (/email not confirmed/i.test(message)) return 'Your email address is not confirmed yet. Check your inbox.';
  if (/network|fetch/i.test(message)) return 'No connection. Check your signal and try again.';
  return 'Could not sign in. Please try again.';
}

export function AuthProvider({ children }: { children: ReactNode }) {
  const queryClient = useQueryClient();
  const [ready, setReady] = useState(false);
  const [session, setSession] = useState<Session | null>(null);
  const [me, setMe] = useState<Me | null>(null);
  const [locked, setLocked] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const backgroundSince = useRef<number | null>(null);

  const signOut = useCallback(async (reason?: string) => {
    await supabase().auth.signOut({ scope: 'local' }).catch(() => undefined);
    queryClient.clear();
    setMe(null);
    setSession(null);
    setLocked(false);
    setError(reason ?? null);
  }, [queryClient]);

  const loadMe = useCallback(async () => {
    try {
      setMe(await api.me());
    } catch (e) {
      const err = toApiError(e);
      if (err.kind === 'forbidden' || err.kind === 'signedOut') await signOut(err.message);
      else setError(err.message);
    }
  }, [signOut]);

  useEffect(() => {
    let alive = true;
    supabase().auth.getSession().then(({ data }) => {
      if (!alive) return;
      setSession(data.session);
      setReady(true);
      if (data.session) void loadMe();
    }).catch(() => setReady(true));
    const { data } = supabase().auth.onAuthStateChange((event, next) => {
      setSession(next);
      if (!next) setMe(null);
      else if (event === 'SIGNED_IN') void loadMe(); // a fresh sign-in: check the IMS profile at once
    });
    return () => {
      alive = false;
      data.subscription.unsubscribe();
    };
  }, [loadMe]);

  // App lock after time in the background.
  useEffect(() => {
    const sub = AppState.addEventListener('change', (state) => {
      if (state === 'background' || state === 'inactive') {
        backgroundSince.current ??= Date.now();
      } else if (state === 'active') {
        const since = backgroundSince.current;
        backgroundSince.current = null;
        if (session && since !== null && Date.now() - since > LOCK_AFTER_MS) setLocked(true);
      }
    });
    return () => sub.remove();
  }, [session]);

  const unlock = useCallback(async () => {
    const level = await LocalAuthentication.getEnrolledLevelAsync();
    if (level === LocalAuthentication.SecurityLevel.NONE) {
      // No screen lock on this phone: fall back to signing in again.
      await signOut('This phone has no screen lock, so please sign in again. Set a PIN or fingerprint to stay signed in.');
      return;
    }
    const result = await LocalAuthentication.authenticateAsync({
      promptMessage: 'Unlock IMS Field',
      cancelLabel: 'Cancel',
      disableDeviceFallback: false,
    });
    if (result.success) setLocked(false);
  }, [signOut]);

  const signIn = useCallback(async (email: string, password: string) => {
    setError(null);
    const { data, error: authError } = await supabase().auth.signInWithPassword({
      email: email.trim().toLowerCase(),
      password,
    });
    if (authError || !data.session) throw new ApiError(signInMessage(authError), 'signedOut');
    setSession(data.session);
  }, []);

  const changePassword = useCallback(async (current: string, next: string) => {
    const email = session?.user.email;
    if (!email) throw new ApiError('Please sign in again.', 'signedOut');
    // Prove it is really you before changing the password (re-authenticate).
    const check = await supabase().auth.signInWithPassword({ email, password: current });
    if (check.error) throw new ApiError('Your current password is not right.', 'rule');
    const { error: updateError } = await supabase().auth.updateUser({ password: next });
    if (updateError) {
      throw new ApiError(
        /weak|short|pwned|leaked/i.test(updateError.message)
          ? 'Choose a stronger password: it was refused as too weak or found in a data breach.'
          : 'Could not change the password. Please try again.',
        'rule',
      );
    }
  }, [session]);

  const value = useMemo<AuthState>(() => ({
    ready, session, me, locked, error, signIn, signOut, unlock, refreshMe: loadMe, changePassword,
  }), [ready, session, me, locked, error, signIn, signOut, unlock, loadMe, changePassword]);

  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>;
}

export function useAuth(): AuthState {
  const value = useContext(AuthContext);
  if (!value) throw new Error('useAuth must be used inside <AuthProvider>');
  return value;
}
