/**
 * Where the signed-in session (the refresh token) is kept: the phone's secure store
 * (Android Keystore / iOS Keychain), never plain files. It is excluded from backups and,
 * on iOS, never leaves this device.
 *
 * Sessions can be larger than some platforms accept in one secure-store entry, so a value
 * is split into chunks under "<key>.0", "<key>.1" ... with the count under "<key>.n".
 */
import * as SecureStore from 'expo-secure-store';

export const CHUNK_SIZE = 1800;

const OPTIONS: SecureStore.SecureStoreOptions = {
  keychainAccessible: SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY,
};

/** Secure-store keys may only contain letters, digits, ".", "-" and "_". */
export function safeKey(key: string): string {
  return key.replace(/[^A-Za-z0-9._-]/g, '_');
}

async function chunkCount(key: string): Promise<number> {
  const n = await SecureStore.getItemAsync(`${key}.n`, OPTIONS);
  const count = n === null ? 0 : Number.parseInt(n, 10);
  return Number.isFinite(count) && count > 0 && count < 100 ? count : 0;
}

export const secureStorage = {
  async getItem(name: string): Promise<string | null> {
    const key = safeKey(name);
    const count = await chunkCount(key);
    if (count === 0) return null;
    const parts: string[] = [];
    for (let i = 0; i < count; i += 1) {
      const part = await SecureStore.getItemAsync(`${key}.${i}`, OPTIONS);
      if (part === null) return null; // incomplete: treat as signed out
      parts.push(part);
    }
    return parts.join('');
  },

  async setItem(name: string, value: string): Promise<void> {
    const key = safeKey(name);
    await secureStorage.removeItem(name);
    const count = Math.max(1, Math.ceil(value.length / CHUNK_SIZE));
    for (let i = 0; i < count; i += 1) {
      await SecureStore.setItemAsync(`${key}.${i}`, value.slice(i * CHUNK_SIZE, (i + 1) * CHUNK_SIZE), OPTIONS);
    }
    await SecureStore.setItemAsync(`${key}.n`, String(count), OPTIONS); // written last: complete or nothing
  },

  async removeItem(name: string): Promise<void> {
    const key = safeKey(name);
    const count = await chunkCount(key);
    await SecureStore.deleteItemAsync(`${key}.n`, OPTIONS);
    for (let i = 0; i < count; i += 1) {
      await SecureStore.deleteItemAsync(`${key}.${i}`, OPTIONS);
    }
  },
};
