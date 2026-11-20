/** The check-out screen as a person uses it: shop by category, the cart, a swap. */
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { fireEvent, render, screen, waitFor } from '@testing-library/react-native';

import CheckOut from '../src/app/project/[id]/checkout';
import type { AssetBrief, CheckoutOptions } from '../src/lib/types';

const mockReadiness = jest.fn();
const brief = (tag: string, extra: Partial<AssetBrief> = {}): AssetBrief => ({
  id: tag, tag, type: 'Drone flight battery', typeCode: 'DRONE_BATTERY', category: 'battery', tile: 'battery',
  meters: ['cycles'], serial: null, make: 'DJI', model: 'TB65', serviceability: 'serviceable', custody: 'in_store',
  tone: 'success', note: '40 cycles', ...extra,
});
const mockOptions: CheckoutOptions = {
  today: '2026-11-20',
  kits: [{ id: 'k1', code: 'KIT-DRN-01', name: 'Mapping kit 1', icon: 'drone', tone: 'success', note: 'Ready',
           packed: 2, wanted: 2, memberIds: ['DRN-0001', 'BAT-0001'], members: ['BAT-0001', 'DRN-0001'], summary: 'BAT-0001, DRN-0001' }],
  equipment: [
    brief('DRN-0001', { type: 'Drone airframe', typeCode: 'DRONE_AIRFRAME', tile: 'drone', kitId: 'k1', model: 'M350' }),
    brief('BAT-0001', { kitId: 'k1' }),
    brief('BAT-0005', { tone: 'danger', note: 'Grounded' }),
    brief('BAT-0006'),
  ],
  crew: [{ id: 'u1', name: 'Ravi Kumar', role: 'pilot', licenceValid: true }],
  stores: [],
  canIssueGcp: false,
} as unknown as CheckoutOptions;

jest.mock('expo-crypto', () => ({ randomUUID: () => 'id' }));
jest.mock('expo-local-authentication', () => ({}));
jest.mock('@expo/vector-icons', () => ({ MaterialCommunityIcons: () => null }));
jest.mock('../src/lib/supabase', () => ({ supabase: jest.fn() }));
jest.mock('../src/ui/ScanSheet', () => ({ ScanSheet: () => null }));
jest.mock('expo-router', () => ({ router: { replace: jest.fn() }, useLocalSearchParams: () => ({ id: 'p1' }) }));
jest.mock('../src/auth/AuthProvider', () => ({ useAuth: () => ({ me: { id: 'u1' }, signOut: jest.fn() }) }));
jest.mock('react-native-safe-area-context', () => {
  const { View } = jest.requireActual('react-native');
  return { SafeAreaView: View, SafeAreaProvider: View };
});
jest.mock('../src/lib/api', () => {
  const actual = jest.requireActual('../src/lib/api');
  return {
    ...actual,
    api: {
      checkoutOptions: () => Promise.resolve(mockOptions),
      readiness: (...a: unknown[]) => mockReadiness(...a),
      checkOut: jest.fn(),
    },
  };
});

function screenWithData() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  return render(<QueryClientProvider client={client}><CheckOut /></QueryClientProvider>);
}

beforeEach(() => {
  jest.useFakeTimers();
  mockReadiness.mockReset();
});
afterEach(() => jest.useRealTimers());

it('adds a kit and a single item, shows the problem on the item and swaps it', async () => {
  mockReadiness.mockImplementation(({ assetIds }: { assetIds: string[] }) => Promise.resolve({
    blockers: assetIds.includes('BAT-0005') ? ['BAT-0005 (Drone flight battery) is grounded.'] : [],
    warnings: [], assetIds: [], gcpAvailable: 0, ready: !assetIds.includes('BAT-0005'),
  }));
  await screenWithData();

  // the shop opens on kits; a kit is added whole
  await fireEvent.press(await screen.findByRole('button', { name: /KIT-DRN-01, Mapping kit 1, Ready/ }));
  // batteries tile: kit members are not offered on their own
  await fireEvent.press(screen.getByRole('tab', { name: 'Batteries, 2' }));
  expect(screen.queryByText('BAT-0001')).toBeNull();
  await fireEvent.press(screen.getByRole('button', { name: 'Add BAT-0005' }));
  expect(screen.getByRole('button', { name: /Open the cart: 3 items/ })).toBeTruthy();

  // the cart: the kit grouped, the problem on the item, a ready battery offered
  await fireEvent.press(screen.getByRole('button', { name: /Open the cart/ }));
  await jest.advanceTimersByTimeAsync(500);
  expect(await screen.findByText('KIT-DRN-01')).toBeTruthy();
  expect(screen.getByText('Grounded')).toBeTruthy();
  expect(await screen.findByRole('button', { name: 'Fix 1 problem first' })).toBeTruthy();
  await fireEvent.press(screen.getByRole('button', { name: 'Swap for BAT-0006 BAT-0005' }));
  await jest.advanceTimersByTimeAsync(500);
  expect(screen.queryByText('BAT-0005')).toBeNull();
  await waitFor(() => expect(mockReadiness).toHaveBeenLastCalledWith(
    expect.objectContaining({ assetIds: ['BAT-0006'], kitIds: ['k1'] })));
  const go = await screen.findByRole('button', { name: 'Check out 3 items' });
  await waitFor(() => expect(go.props.accessibilityState.disabled).toBe(false));
});
