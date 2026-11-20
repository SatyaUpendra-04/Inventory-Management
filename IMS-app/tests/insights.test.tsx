/** The administrator's pages (home, people, a person, alerts) and the history helpers. */
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { fireEvent, render, screen } from '@testing-library/react-native';
import type { ReactElement } from 'react';

import AlertsScreen from '../src/app/(tabs)/alerts';
import Home from '../src/app/(tabs)/index';
import People from '../src/app/(tabs)/people';
import PersonScreen from '../src/app/person/[id]';
import { healthTrend, itemStats, personBars, shortDate, timelineEntries, usageBars } from '../src/lib/history';
import type { Alerts, AssetDetail, AssetHistory, FleetSummary, PeopleOverview, PersonDetail } from '../src/lib/types';

const mockPush = jest.fn();
let mockRole = 'admin';

jest.mock('expo-crypto', () => ({ randomUUID: () => 'id' }));
jest.mock('expo-local-authentication', () => ({}));
jest.mock('expo-haptics', () => ({ selectionAsync: () => Promise.resolve(), notificationAsync: () => Promise.resolve(), NotificationFeedbackType: {} }));
jest.mock('@expo/vector-icons', () => ({ MaterialCommunityIcons: () => null }));
jest.mock('../src/lib/supabase', () => ({ supabase: jest.fn() }));
jest.mock('expo-router', () => ({
  router: { push: (...a: unknown[]) => mockPush(...a) },
  Stack: { Screen: () => null },
  useLocalSearchParams: () => ({ id: 'u2' }),
}));
jest.mock('react-native-safe-area-context', () => {
  const { View } = jest.requireActual('react-native');
  return { SafeAreaView: View, SafeAreaProvider: View };
});
jest.mock('../src/auth/AuthProvider', () => ({
  useAuth: () => ({
    me: { id: 'u1', role: mockRole, fullName: 'Priya Sharma', today: '2026-11-20', licence: null, employeeId: 'EMP-0001' },
  }),
}));

const months = (values: [number, number][]): PersonDetail['monthly'] => values.map(([f, s], i) => ({
  month: i === 0 ? '2025-12' : `2026-${String(i).padStart(2, '0')}`,
  label: ['Dec', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov'][i], flightHours: f, surveyHours: s,
}));

const mockPerson: PersonDetail = {
  id: 'u2', name: 'Sunil Patra', role: 'pilot', employeeId: 'EMP-0107', email: 'sunil@example.com', phone: '9000000003', active: true,
  licence: { number: 'DGCA-RPC-3155', expiresOn: '2026-12-30', state: 'expiring', daysLeft: 40 },
  totals: { flights: 5, flightHours: 2.75, surveys: 0, surveyHours: 0, images: 1733, projects: 2, defectsReported: 1 },
  monthly: months([[0, 0], [0, 0], [0, 0], [0, 0], [0, 0], [0, 0], [0, 0], [0, 0], [0, 0], [0, 0], [2.75, 0], [0, 0]]),
  projects: [{ id: 'p10', code: 'PRJ-JSP-2610', name: 'Jajpur haul road survey', status: 'completed', roles: ['Chief pilot'],
    startsOn: '2026-10-15', endsOn: '2026-10-20', flights: 5, hours: 2.75 }],
  recent: [{ kind: 'flight', label: 'F-05', on: '2026-10-18', hours: 0.5, mission: 'Weighbridge', project: 'PRJ-JSP-2610',
    equipment: 'DRN-0001', equipmentId: 'a1' }],
  equipmentOut: [],
  drones: [{ tag: 'DRN-0001', id: 'a1', hours: 2.75 }],
  defects: [{ number: 'DEF-0002', tag: 'DCH-0001', assetId: 'c1', state: 'reported', foundOn: '2026-11-18', description: 'Charger fan is noisy' }],
};

const mockPeople: PeopleOverview = {
  people: [
    { id: 'u3', name: 'Ravi Kumar', role: 'pilot', employeeId: 'EMP-0102', phone: '', email: '', active: true, licence: 'valid',
      licenceExpiresOn: '2028-01-14', outOn: 'PRJ-KJR-2611', projects: ['PRJ-KJR-2611'], hours30: 0, jobs30: 0, lastWorked: '2026-09-08' },
    { id: 'u2', name: 'Sunil Patra', role: 'pilot', employeeId: 'EMP-0107', phone: '', email: '', active: true, licence: 'expiring',
      licenceExpiresOn: '2026-12-30', outOn: null, projects: [], hours30: 2.75, jobs30: 5, lastWorked: '2026-10-18' },
  ],
  projects: [{ id: 'p1', code: 'PRJ-KJR-2611', name: 'Keonjhar pit volume survey', status: 'active', site: 'KJR-MINE',
    startsOn: '2026-11-20', endsOn: null, out: true, people: [{ id: 'u3', name: 'Ravi Kumar', role: 'Chief pilot' }] }],
  counts: { people: 4, inField: 2, licenceIssues: 1 },
};

const mockAlerts: Alerts = {
  items: [
    { kind: 'battery', tone: 'danger', title: 'BAT-0005: swelling found', detail: 'Pack puffed on one side', on: '2026-11-17', assetId: 'b5', tag: 'BAT-0005' },
    { kind: 'defect', tone: 'warning', title: 'DCH-0001: Charger fan is noisy', detail: 'DEF-0002 · waiting for assessment', on: '2026-11-18', by: 'Sunil Patra', assetId: 'c1', tag: 'DCH-0001' },
    { kind: 'licence', tone: 'warning', title: "Sunil Patra's DGCA certificate expires soon", detail: 'Valid until 30 Dec 2026', on: '2026-12-30', userId: 'u2' },
  ],
  counts: { danger: 1, warning: 2, other: 0 },
};

const mockFleet: FleetSummary = {
  total: 21, ready: 17, out: 2, grounded: 1, maintenance: 1,
  tiles: [{ tile: 'drone', total: 3, ready: 2, out: 1, grounded: 0 }, { tile: 'battery', total: 5, ready: 3, out: 1, grounded: 1 }],
  days: Array.from({ length: 14 }, (_, i) => ({ day: `2026-11-${String(7 + i).padStart(2, '0')}`, label: 'Mon', flights: 0, hours: i === 13 ? 1.5 : 0 })),
  month: { flights: 5, hours: 2.75, surveys: 0, images: 1733 },
  projects: { active: 1, planned: 1 },
};

jest.mock('../src/lib/api', () => {
  const actual = jest.requireActual('../src/lib/api');
  return {
    ...actual,
    api: {
      person: () => Promise.resolve(mockPerson),
      people: () => Promise.resolve(mockPeople),
      alerts: () => Promise.resolve(mockAlerts),
      fleet: () => Promise.resolve(mockFleet),
      myProjects: () => Promise.resolve([]),
    },
  };
});

function show(ui: ReactElement) {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  return render(<QueryClientProvider client={client}>{ui}</QueryClientProvider>);
}

beforeEach(() => { mockPush.mockClear(); mockRole = 'admin'; });

it('gives the administrator the operation at a glance', async () => {
  await show(<Home />);
  expect(await screen.findByLabelText('17 ready, 2 out, 1 in maintenance, 1 grounded.')).toBeTruthy();
  expect(screen.getByLabelText('Drones: 2 of 3 ready')).toBeTruthy();
  expect(screen.getByText('1 urgent')).toBeTruthy();
  expect(screen.getByText('BAT-0005: swelling found')).toBeTruthy();
});

it('gives a pilot their own month instead', async () => {
  mockRole = 'pilot';
  await show(<Home />);
  expect(await screen.findByText('Your field hours')).toBeTruthy();
  expect(screen.queryByText('Needs attention')).toBeNull();
});

it('lists people, finds them and groups them by project', async () => {
  await show(<People />);
  expect(await screen.findByText('Ravi Kumar')).toBeTruthy();
  expect(screen.getByLabelText('Licence issues: 1')).toBeTruthy();
  await fireEvent.changeText(screen.getByLabelText('Search people'), 'sunil');
  expect(screen.queryByText('Ravi Kumar')).toBeNull();
  await fireEvent.press(screen.getByRole('button', { name: 'Sunil Patra, Pilot' }));
  expect(mockPush).toHaveBeenLastCalledWith({ pathname: '/person/[id]', params: { id: 'u2' } });
  await fireEvent.press(screen.getByRole('tab', { name: 'By project, 1' }));
  expect(await screen.findByText('PRJ-KJR-2611 · Keonjhar pit volume survey')).toBeTruthy();
  expect(screen.getAllByText('In the field').length).toBe(2); // the count and the project's chip
});

it("shows a person's work in depth", async () => {
  await show(<PersonScreen />);
  expect(await screen.findByText('Sunil Patra')).toBeTruthy();
  expect(screen.getByText('Licence expiring: 30 Dec 2026')).toBeTruthy();
  expect(screen.getByLabelText('Field hours: 2.75')).toBeTruthy();
  expect(screen.getByLabelText('DRN-0001: 2 h 45 min')).toBeTruthy();
  await fireEvent.press(screen.getByRole('button', { name: 'DEF-0002 · DCH-0001, 18 Nov · Charger fan is noisy, Reported' }));
  expect(mockPush).toHaveBeenLastCalledWith({ pathname: '/asset/[id]', params: { id: 'c1' } });
});

it('lists alerts most urgent first, filters them and opens what they are about', async () => {
  await show(<AlertsScreen />);
  expect(await screen.findByText('BAT-0005: swelling found')).toBeTruthy();
  await fireEvent.press(screen.getByRole('tab', { name: 'People, 1' }));
  expect(screen.queryByText('BAT-0005: swelling found')).toBeNull();
  await fireEvent.press(screen.getByRole('button', { name: "Licence: Sunil Patra's DGCA certificate expires soon. Valid until 30 Dec 2026" }));
  expect(mockPush).toHaveBeenLastCalledWith({ pathname: '/person/[id]', params: { id: 'u2' } });
});

describe('history helpers', () => {
  const history = {
    meters: ['cycles'], totals: { cycles: 44, flights: 4, hours: 0, landings: 0, surveys: 0, projects: 2, daysOut: 11, defects: 0, ageDays: 200 },
    usage: [{ month: '2026-10', label: 'Oct', hours: 0, cycles: 2, landings: 0 }, { month: '2026-11', label: 'Nov', hours: 0, cycles: 1, landings: 0 }],
    batteryChecks: [
      { on: '2026-08-12', health: 99, resistance: 3.5, imbalance: 8, swelling: false, damage: false, by: null, notes: '' },
      { on: '2026-09-07', health: null, resistance: null, imbalance: null, swelling: false, damage: false, by: null, notes: '' },
      { on: '2026-11-08', health: 93, resistance: 4.1, imbalance: 15, swelling: false, damage: false, by: null, notes: '' },
    ],
    timeline: [{ on: '2026-11-08', icon: 'battery', tone: 'info', title: 'Battery check: 93% health', detail: '', by: 'Priya Sharma' }],
  } as unknown as AssetHistory;
  const battery = { category: 'battery', battery: { health: 93 }, meters: { cycles: 44 } } as unknown as AssetDetail;

  it('picks the numbers and series that matter for the kind of item', () => {
    expect(itemStats(battery, history).map((s) => [s.label, s.value, s.suffix ?? ''])).toEqual([
      ['Cycles', 44, ''], ['Flights', 4, ''], ['Health', 93, '%'],
    ]);
    const bars = usageBars(history, '2026-11-20');
    expect(bars.meter).toBe('cycles');
    expect(bars.total).toBe(3);
    expect(bars.data[1]).toEqual({ label: 'Nov', values: [1], highlight: true });
    expect(healthTrend(history)).toEqual([{ label: '12 Aug', value: 99 }, { label: '08 Nov', value: 93 }]);
    expect(timelineEntries(history)[0]).toMatchObject({ on: '08 Nov', icon: 'battery-heart-variant', by: 'Priya Sharma', detail: undefined });
    expect(shortDate(null)).toBe('—');
    expect(personBars(mockPerson, '2026-11-20')[10]).toEqual({ label: 'Oct', values: [2.75, 0], highlight: false });
  });
});
