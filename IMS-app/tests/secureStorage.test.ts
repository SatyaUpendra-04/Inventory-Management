import { CHUNK_SIZE, safeKey, secureStorage } from '../src/lib/secureStorage';

const mockStore = new Map<string, string>();

jest.mock('expo-secure-store', () => ({
  WHEN_UNLOCKED_THIS_DEVICE_ONLY: 'device-only',
  getItemAsync: jest.fn(async (k: string) => mockStore.get(k) ?? null),
  setItemAsync: jest.fn(async (k: string, v: string, o: { keychainAccessible?: string }) => {
    if (!/^[A-Za-z0-9._-]+$/.test(k)) throw new Error(`bad key ${k}`);
    if (o?.keychainAccessible !== 'device-only') throw new Error('must stay on this device');
    mockStore.set(k, v);
  }),
  deleteItemAsync: jest.fn(async (k: string) => { mockStore.delete(k); }),
}));

beforeEach(() => mockStore.clear());

it('round-trips a session larger than one secure-store entry', async () => {
  const session = JSON.stringify({ access_token: 'a'.repeat(5000), refresh_token: 'r'.repeat(300) });
  await secureStorage.setItem('sb-abc-auth-token', session);
  expect(mockStore.get('sb-abc-auth-token.n')).toBe(String(Math.ceil(session.length / CHUNK_SIZE)));
  expect(await secureStorage.getItem('sb-abc-auth-token')).toBe(session);
});

it('shrinking a value leaves no old chunks behind; removing clears everything', async () => {
  await secureStorage.setItem('k', 'x'.repeat(CHUNK_SIZE * 3));
  await secureStorage.setItem('k', 'short');
  expect([...mockStore.keys()].sort()).toEqual(['k.0', 'k.n']);
  await secureStorage.removeItem('k');
  expect(mockStore.size).toBe(0);
  expect(await secureStorage.getItem('k')).toBeNull();
});

it('an incomplete value reads as signed out, not as garbage', async () => {
  await secureStorage.setItem('k', 'y'.repeat(CHUNK_SIZE * 2));
  mockStore.delete('k.1');
  expect(await secureStorage.getItem('k')).toBeNull();
  mockStore.set('k.n', '9999');
  expect(await secureStorage.getItem('k')).toBeNull();
});

it('makes any key acceptable to the secure store', () => {
  expect(safeKey('sb-abc-auth-token')).toBe('sb-abc-auth-token');
  expect(safeKey('sb:abc/auth token')).toBe('sb_abc_auth_token');
});
