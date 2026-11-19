/**
 * The Supabase address and PUBLIC key, from EXPO_PUBLIC_* environment variables
 * (.env.local, or the build's environment). They are checked before anything connects:
 * the app refuses to start with a secret key or an unencrypted address.
 */

export type Config = { url: string; anonKey: string };

export class ConfigError extends Error {}

const LOCAL_HOSTS = ['localhost', '127.0.0.1', '10.0.2.2']; // 10.0.2.2: the PC, from the Android emulator

function base64UrlDecode(part: string): string {
  const base64 = part.replace(/-/g, '+').replace(/_/g, '/');
  const padded = base64 + '='.repeat((4 - (base64.length % 4)) % 4);
  return atob(padded); // available in Hermes (the app) and Node (tests)
}

/** True for any key that grants more than the public role: never ship those in an app. */
export function isSecretKey(key: string): boolean {
  if (key.startsWith('sb_secret_')) return true;
  const parts = key.split('.');
  if (parts.length === 3) {
    try {
      const payload = JSON.parse(base64UrlDecode(parts[1])) as { role?: string };
      return payload.role !== undefined && payload.role !== 'anon';
    } catch {
      return false;
    }
  }
  return false;
}

export function validateConfig(url: string | undefined, anonKey: string | undefined, dev: boolean): Config {
  if (!url || !anonKey) {
    throw new ConfigError(
      'The app is not connected to a server yet. Set EXPO_PUBLIC_SUPABASE_URL and EXPO_PUBLIC_SUPABASE_ANON_KEY.',
    );
  }
  let parsed: URL;
  try {
    parsed = new URL(url);
  } catch {
    throw new ConfigError('EXPO_PUBLIC_SUPABASE_URL is not a valid address.');
  }
  const local = LOCAL_HOSTS.includes(parsed.hostname);
  if (parsed.protocol !== 'https:' && !(dev && local)) {
    throw new ConfigError('The server address must start with https:// so the connection is encrypted.');
  }
  if (isSecretKey(anonKey)) {
    throw new ConfigError(
      'This is a secret (service role) key. Use the public anon key: a secret key must never be put in an app.',
    );
  }
  return { url: url.replace(/\/+$/, ''), anonKey };
}

/** Expo inlines EXPO_PUBLIC_* only when written out in full like this. */
export function readConfig(): Config {
  return validateConfig(
    process.env.EXPO_PUBLIC_SUPABASE_URL,
    process.env.EXPO_PUBLIC_SUPABASE_ANON_KEY,
    typeof __DEV__ !== 'undefined' && __DEV__,
  );
}
