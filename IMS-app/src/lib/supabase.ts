/**
 * The one Supabase client. Sessions live in the secure store; tokens refresh only while
 * the app is in the foreground (as Supabase recommends for mobile).
 */
import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import { AppState } from 'react-native';

import { readConfig } from './config';
import { secureStorage } from './secureStorage';

let client: SupabaseClient | null = null;

export function supabase(): SupabaseClient {
  if (client === null) {
    const { url, anonKey } = readConfig();
    client = createClient(url, anonKey, {
      auth: {
        storage: secureStorage,
        autoRefreshToken: true,
        persistSession: true,
        detectSessionInUrl: false, // phones have no URL to read a session from
        flowType: 'pkce',
      },
      global: { headers: { 'x-client-info': 'ims-field-app' } },
    });
    AppState.addEventListener('change', (state) => {
      if (state === 'active') client?.auth.startAutoRefresh();
      else client?.auth.stopAutoRefresh();
    });
  }
  return client;
}
