/** The item passport: the sentence, the bars and the next sensible action. */
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { fireEvent, render, screen } from '@testing-library/react-native';

import AssetScreen from '../src/app/asset/[id]/index';
import { bars, nextActions } from '../src/lib/passport';
import type { AssetDetail, AssetHistory } from '../src/lib/types';

const mockPush = jest.fn();
let mockAsset: AssetDetail;
let mockHistory: AssetHistory;

jest.mock('expo-crypto', () => ({ randomUUID: () => 'id' }));
jest.mock('expo-local-authentication', () => ({}));
jest.mock('@expo/vector-icons', () => ({ MaterialCommunityIcons: () => null }));
jest.mock('../src/lib/supabase', () => ({ supabase: jest.fn() }));
jest.mock('expo-haptics', () => ({ selectionAsync: () => Promise.resolve(), notificationAsync: () => Promise.resolve(), NotificationFeedbackType: {} }));
jest.mock('../src/auth/AuthProvider', () => ({ useAuth: () => ({ me: { id: 'u1', role: 'pilot', today: '2026-11-20' } }) }));
jest.mock('expo-router', () => ({
  router: { push: (...a: unknown[]) => mockPush(...a) },
  Stack: { Screen: () => null },
  useLocalSearchParams: () => ({ id: 'tag', code: 'IMS:DRN-0001' }),
}));
jest.mock('react-native-safe-area-context', () => {
  const { View } = jest.requireActual('react-native');
  return { SafeAreaView: View, SafeAreaProvider: View };
});
jest.mock('../src/lib/api', () => {
  const actual = jest.requireActual('../src/lib/api');
  return {
    ...actual,
    api: {
      assetByLabel: () => Promise.resolve(mockAsset),
      assetById: () => Promise.resolve(mockAsset),
      assetHistory: () => Promise.resolve(mockHistory),
      myProjects: () => Promise.resolve([
        { id: 'p1', code: 'PRJ-KJR-2611', name: 'Pit survey', status: 'active' },
        { id: 'p0', code: 'PRJ-OLD-2501', name: 'Done', status: 'completed' },
      ]),
    },
  };
});

const drone = (extra: Partial<AssetDetail> = {}): AssetDetail => ({
  id: 'a1', tag: 'DRN-0001', type: 'Drone airframe', category: 'drone', serial: 'SN', make: 'DJI', model: 'Matrice 350 RTK',
  homeSite: 'MAIN-STORE · Main store', serviceability: 'serviceable', custody: 'in_store', project: null,
  meters: { hours: 46.5 }, groundingReasons: [], documents: [], maintenance: [], defects: [], battery: null,
  fittedParts: [], canReportDefect: true, canRecordCheck: false, tile: 'drone', isDrone: true,
  headline: { tone: 'success', text: 'Ready to fly · in MAIN-STORE' }, nextCheck: { name: '50 h inspection', used: 46.5, every: 50, unit: 'h' },
  kit: { id: 'k1', code: 'KIT-DRN-01', name: 'Mapping kit 1' }, deployment: null,
  canReturn: true, canLog: true, canCheckOut: true, ...extra,
});

const months = (hours: number[]) => hours.map((h, i) => ({
  month: `2025-${String(i + 12).padStart(2, '0')}`.replace('2025-12', '2025-12'), label: ['Dec', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov'][i],
  hours: h, cycles: 0, landings: 0,
})).map((m, i) => ({ ...m, month: i === 11 ? '2026-11' : m.month }));

mockHistory = {
  id: 'a1', meters: ['cycles', 'hours', 'landings'], acquiredOn: '2026-05-04',
  totals: { hours: 46.5, cycles: 210, landings: 212, flights: 9, surveys: 0, projects: 2, daysOut: 11, defects: 1, ageDays: 200 },
  usage: months([0, 0, 0, 0, 0, 0, 0, 0, 2.5, 0, 2.75, 0]),
  projects: [{ id: 'p9', code: 'PRJ-JSP-2610', name: 'Jajpur haul road survey', status: 'completed', site: 'JSP-MINE',
    from: '2026-10-15', to: '2026-10-20', out: false, hours: 2.75, jobs: 5 }],
  work: [{ kind: 'flight', id: 'f5', label: 'F-05', on: '2026-10-18', hours: 0.5, person: 'Sunil Patra', part: 'Drone',
    detail: 'Weighbridge', void: false, project: 'PRJ-JSP-2610' }],
  people: [{ name: 'Sunil Patra', hours: 2.75, jobs: 5 }, { name: 'Ravi Kumar', hours: 2.5, jobs: 4 }],
  completions: [{ task: 'Annual service', on: '2026-08-02', by: 'Priya Sharma', notes: 'All checks passed', workOrder: null }],
  workOrders: [{ number: 'WO-0001', title: 'Replace chipped propeller set', state: 'certified', openedOn: '2026-09-09',
    closedOn: '2026-09-11', workDone: 'Propeller set replaced', parts: 'Propeller set' }],
  defects: [{ number: 'DEF-0001', state: 'rectified', description: 'Propeller chipped on landing', foundOn: '2026-09-08',
    by: 'Ravi Kumar', note: 'Replaced', limitation: '' }],
  batteryChecks: [], calibrations: [], firmware: [{ version: 'v10.00.0200', on: '2026-10-06', note: '' }],
  papers: [{ kind: 'insurance', reference: 'POL-77812', issuer: 'New India Assurance', validUntil: '2027-07-28', state: 'ok' }],
  timeline: [
    { on: '2026-10-20', icon: 'back', tone: 'info', title: 'Returned from PRJ-JSP-2610', detail: 'Returned', by: 'Priya Sharma' },
    { on: '2026-09-08', icon: 'status', tone: 'danger', title: 'Grounded', detail: 'DEF-0001: propeller chipped', by: 'Priya Sharma' },
  ],
};

describe('passport rules', () => {
  it('puts the most useful action first', () => {
    expect(nextActions(drone())).toEqual(['checkout', 'defect']);
    const out = drone({ deployment: { id: 'd1', deployedOn: '2026-11-20', project: 'PRJ-KJR-2611' }, headline: { tone: 'info', text: 'Out on PRJ-KJR-2611' } });
    expect(nextActions(out)).toEqual(['return', 'flight', 'defect']);
    expect(nextActions(drone({ headline: { tone: 'danger', text: 'Grounded' } }))).toEqual(['defect']);
    expect(nextActions(drone({ isDrone: false, canRecordCheck: true, canCheckOut: false }))).toEqual(['battery', 'defect']);
  });

  it('colours the bars by how close the limit is', () => {
    expect(bars(drone())[0]).toMatchObject({ value: '46.5 of 50 h', tone: 'warning' });
    const battery = drone({
      nextCheck: null,
      battery: { cycles: 120, cycleLimit: 200, health: 65, healthMeasured: true, condition: 'ok', reasons: [], warnings: [], idleDays: null, lastCheck: null },
    });
    expect(bars(battery).map((b) => [b.label, b.value, b.tone])).toEqual([
      ['Battery cycles', '120 of 200', 'success'], ['Battery health', '65%', 'danger'],
    ]);
  });
});

it('shows the passport and checks the item out for an open project, with its kit', async () => {
  mockAsset = drone();
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  await render(<QueryClientProvider client={client}><AssetScreen /></QueryClientProvider>);
  expect(await screen.findByText('Ready to fly · in MAIN-STORE')).toBeTruthy();
  expect(screen.getByLabelText('Next: 50 h inspection: 46.5 of 50 h')).toBeTruthy();
  await fireEvent.press(screen.getByRole('button', { name: 'Check it out' }));
  await fireEvent.press(await screen.findByRole('button', { name: 'Check out for PRJ-KJR-2611' }));
  expect(screen.queryByText('PRJ-OLD-2501')).toBeNull();
  expect(mockPush).toHaveBeenLastCalledWith({ pathname: '/project/[id]/checkout', params: { id: 'p1', add: 'a1', kit: 'k1' } });
});

it('opens every detail on tabs: work, care and the timeline', async () => {
  mockAsset = drone();
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  await render(<QueryClientProvider client={client}><AssetScreen /></QueryClientProvider>);
  expect(await screen.findByLabelText('Flight hours: 46.5')).toBeTruthy();
  expect(screen.getByText('Hours per month')).toBeTruthy();
  expect(screen.getByLabelText('Hours per month for the last 12 months, 5.25 in all.')).toBeTruthy();
  await fireEvent.press(screen.getByRole('tab', { name: 'Work, 1' }));
  expect(await screen.findByText('F-05 · PRJ-JSP-2610')).toBeTruthy();
  expect(screen.getByLabelText('Sunil Patra: 2 h 45 min · 5 jobs')).toBeTruthy();
  await fireEvent.press(screen.getByRole('tab', { name: 'Care' }));
  expect(await screen.findByText('WO-0001 · Replace chipped propeller set')).toBeTruthy();
  expect(screen.getByText('Signed off')).toBeTruthy();
  await fireEvent.press(screen.getByRole('tab', { name: 'History' }));
  expect(await screen.findByText('Returned from PRJ-JSP-2610')).toBeTruthy();
  expect(screen.getByText('Grounded')).toBeTruthy();
});
