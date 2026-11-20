/** Flight numbers, the day timeline, "Next flight" and the live flight timer. */
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { act, fireEvent, render, screen, waitFor } from '@testing-library/react-native';

import LogFlight from '../src/app/deployment/[id]/flight';
import { clockMinutes, clockText, flightDays, flightLabel, nextFlight, stopwatch } from '../src/lib/flights';
import type { ProjectFlight } from '../src/lib/types';

const mockLog = jest.fn();
const mockStore: Record<string, string> = {};

jest.mock('expo-crypto', () => ({ randomUUID: () => 'id' }));
jest.mock('expo-local-authentication', () => ({}));
jest.mock('@expo/vector-icons', () => ({ MaterialCommunityIcons: () => null }));
jest.mock('expo-secure-store', () => ({
  getItemAsync: (k: string) => Promise.resolve(mockStore[k] ?? null),
  setItemAsync: (k: string, v: string) => { mockStore[k] = v; return Promise.resolve(); },
  deleteItemAsync: (k: string) => { delete mockStore[k]; return Promise.resolve(); },
}));
jest.mock('../src/lib/supabase', () => ({ supabase: jest.fn() }));
jest.mock('expo-router', () => ({ router: { back: jest.fn() }, useLocalSearchParams: () => ({ id: 'd1', after: 'F-02', batteries: 'b2' }) }));
jest.mock('../src/auth/AuthProvider', () => ({ useAuth: () => ({ me: { id: 'u1' }, signOut: jest.fn() }) }));
jest.mock('../src/ui/DateField', () => ({ DateField: () => null }));
jest.mock('react-native-safe-area-context', () => {
  const { View } = jest.requireActual('react-native');
  return { SafeAreaView: View, SafeAreaProvider: View };
});
jest.mock('../src/lib/api', () => {
  const actual = jest.requireActual('../src/lib/api');
  const brief = (id: string, tag: string, category: string, typeCode: string, meters: string[]) =>
    ({ id, tag, category, typeCode, meters, type: tag, serial: null, serviceability: 'serviceable', custody: 'deployed' });
  return {
    ...actual,
    api: {
      deployment: () => Promise.resolve({
        id: 'd1', project: 'PRJ-KJR-2611 · Pit survey', deployedOn: '2026-11-19', returnedOn: null, today: '2026-11-20',
        canLog: true, canReturn: true, gcpQuantity: 0, stores: [], state: 'out',
        items: [brief('dr', 'DRN-0001', 'drone', 'DRONE_AIRFRAME', ['hours']), brief('b1', 'BAT-0001', 'battery', 'DRONE_BATTERY', ['cycles']),
                brief('b2', 'BAT-0002', 'battery', 'DRONE_BATTERY', ['cycles'])],
        crew: [{ id: 'u1', name: 'Ravi Kumar', role: 'pilot', licenceValid: true }],
      }),
      logFlight: (...a: unknown[]) => mockLog(...a),
    },
  };
});

const flight = (n: number, extra: Partial<ProjectFlight> = {}): ProjectFlight => ({
  id: `f${n}`, flightNo: n, mission: '', flownOn: '2026-11-20', tookOffAt: null, landedAt: null, hours: 0.5,
  landings: 1, images: 0, void: false, voidReason: '', drone: 'DRN-0001', pilot: 'Ravi Kumar',
  deploymentId: 'd1', droneId: 'dr', pilotId: 'u1', batteryIds: ['b1'], mediaIds: [], ppkBaseId: null, batteries: ['BAT-0001'],
  ...extra,
});

describe('flights', () => {
  it('numbers, groups by day and sums the day without cancelled flights', () => {
    expect([flightLabel(3), flightLabel(12), flightLabel(0)]).toEqual(['F-03', 'F-12', 'Flight']);
    const days = flightDays([flight(3), flight(1, { flownOn: '2026-11-19' }), flight(2, { void: true }), flight(4, { hours: 0.25 })]);
    expect(days.map((d) => d.day)).toEqual(['2026-11-20', '2026-11-19']);
    expect(days[0].flights.map((f) => f.flightNo)).toEqual([2, 3, 4]);
    expect(days[0].summary).toBe('2 flights · 45 min');
  });

  it('starts the next flight from the last one still open for logging', () => {
    const next = nextFlight([flight(1), flight(2, { batteryIds: ['b2'], mission: 'North pit' }), flight(3, { void: true }), flight(4, { deploymentId: 'old' })], ['d1']);
    expect(next).toMatchObject({ after: 'F-02', batteryIds: ['b2'], mission: 'North pit', droneId: 'dr' });
    expect(nextFlight([flight(1)], [])).toBeNull();
  });

  it('counts clock minutes like the server', () => {
    expect(clockMinutes('10:05', '10:38')).toBe(33);
    expect(clockMinutes('10:05', '10:05')).toBeNull();
    expect(clockText(new Date(2026, 10, 20, 9, 7, 59))).toBe('09:07');
    expect(stopwatch(23 * 60_000 + 41_000)).toBe('00:23:41');
  });
});

it('times a flight with Take off and Landed and sends the clock times', async () => {
  jest.useFakeTimers({ now: new Date(2026, 10, 20, 10, 5, 10) });
  mockLog.mockResolvedValue({ sortieId: 's', flightNo: 3 });
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  await render(<QueryClientProvider client={client}><LogFlight /></QueryClientProvider>);

  expect(await screen.findByText('Next flight')).toBeTruthy();
  await fireEvent.press(screen.getByRole('button', { name: 'Take off' }));
  expect(mockStore['ims.flightTimer.d1']).toBeTruthy(); // kept if the app is closed mid-flight
  expect(screen.getByRole('button', { name: 'Land first, then log' }).props.accessibilityState.disabled).toBe(true);
  jest.setSystemTime(new Date(2026, 10, 20, 10, 38, 10)); // 33 minutes later
  await act(async () => { await jest.advanceTimersByTimeAsync(1000); });
  await fireEvent.press(screen.getByRole('button', { name: 'Landed' }));
  expect(screen.getByText('00:33:00')).toBeTruthy();
  expect(screen.getByText(/10:05 – 10:38 · 33 min/)).toBeTruthy();
  await fireEvent.changeText(screen.getByLabelText('Mission (optional)'), 'North pit, block A');
  await fireEvent.press(screen.getByRole('button', { name: 'Log flight' }));

  await waitFor(() => expect(mockLog).toHaveBeenCalled());
  expect(mockLog.mock.calls[0][1]).toMatchObject({
    tookOffAt: '10:05', landedAt: '10:38', hours: null, mission: 'North pit, block A',
    flownOn: '2026-11-20', batteryIds: ['b2'], droneId: 'dr', pilotId: 'u1',
  });
  await waitFor(() => expect(mockStore['ims.flightTimer.d1']).toBeUndefined());
  jest.useRealTimers();
});
