/** The outbox: field work saved without signal, sent later in order, never twice, never lost. */
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { act, fireEvent, render, screen } from '@testing-library/react-native';

import DefectScreen from '../src/app/asset/[id]/defect';
import { ApiError } from '../src/lib/api';
import { enqueue, flush, readOutbox, removeEntry } from '../src/lib/outbox';
import { OutboxProvider } from '../src/lib/OutboxProvider';

const mockCalls: { fn: string; id: string }[] = [];
let mockBehaviour: (fn: string, id: string) => Promise<unknown> = () => Promise.resolve({});

jest.mock('expo-crypto', () => {
  let n = 0;
  return { randomUUID: () => `cmd-${(n += 1)}` };
});
jest.mock('expo-local-authentication', () => ({}));
jest.mock('expo-haptics', () => ({ selectionAsync: () => Promise.resolve(), notificationAsync: () => Promise.resolve(), NotificationFeedbackType: {} }));
jest.mock('@expo/vector-icons', () => ({ MaterialCommunityIcons: () => null }));
jest.mock('../src/lib/supabase', () => ({ supabase: jest.fn() }));
jest.mock('expo-router', () => ({
  router: { push: jest.fn(), back: jest.fn() },
  useLocalSearchParams: () => ({ id: 'a1', tag: 'DRN-0001' }),
}));
jest.mock('react-native-safe-area-context', () => {
  const { View } = jest.requireActual('react-native');
  return { SafeAreaView: View, SafeAreaProvider: View };
});
jest.mock('../src/auth/AuthProvider', () => ({ useAuth: () => ({ me: { id: 'ravi' }, signOut: jest.fn() }) }));
jest.mock('../src/lib/api', () => {
  const actual = jest.requireActual('../src/lib/api');
  const make = (fn: string) => (id: string) => {
    mockCalls.push({ fn, id });
    return mockBehaviour(fn, id);
  };
  return {
    ...actual,
    api: {
      logFlight: make('logFlight'), logSurvey: make('logSurvey'), reportDefect: make('reportDefect'),
      recordBatteryCheck: make('recordBatteryCheck'), returnDeployment: make('returnDeployment'),
    },
  };
});

const offline = () => Promise.reject(new ApiError('No connection.', 'offline'));

beforeEach(async () => {
  mockCalls.length = 0;
  mockBehaviour = () => Promise.resolve({});
  for (const user of ['ravi', 'sunil']) {
    for (const e of await readOutbox(user)) await removeEntry(user, e.commandId);
  }
});

describe('the outbox', () => {
  it('sends in the order saved and empties when all went through', async () => {
    await enqueue('ravi', { commandId: 'c1', action: 'logFlight', args: {}, label: 'F1' });
    await enqueue('ravi', { commandId: 'c2', action: 'returnDeployment', args: {}, label: 'Return' });
    await enqueue('ravi', { commandId: 'c1', action: 'logFlight', args: {}, label: 'F1 again' }); // same id: once
    const result = await flush('ravi');
    expect(mockCalls).toEqual([{ fn: 'logFlight', id: 'c1' }, { fn: 'returnDeployment', id: 'c2' }]);
    expect(result).toMatchObject({ sent: 2, failed: 0, offline: false });
    expect(await readOutbox('ravi')).toEqual([]);
  });

  it('stops while offline and keeps the order for next time', async () => {
    await enqueue('ravi', { commandId: 'c1', action: 'logFlight', args: {}, label: 'F1' });
    await enqueue('ravi', { commandId: 'c2', action: 'logFlight', args: {}, label: 'F2' });
    mockBehaviour = offline;
    const result = await flush('ravi');
    expect(result.offline).toBe(true);
    expect(mockCalls).toHaveLength(1); // did not try F2 ahead of F1
    expect((await readOutbox('ravi')).map((e) => e.commandId)).toEqual(['c1', 'c2']);
  });

  it('keeps a refused action with the reason and goes on with the rest', async () => {
    await enqueue('ravi', { commandId: 'c1', action: 'logFlight', args: {}, label: 'F1' });
    await enqueue('ravi', { commandId: 'c2', action: 'reportDefect', args: {}, label: 'Defect' });
    mockBehaviour = (fn) => (fn === 'logFlight'
      ? Promise.reject(new ApiError('DRN-0001 is grounded.', 'rule')) : Promise.resolve({}));
    const result = await flush('ravi');
    expect(result).toMatchObject({ sent: 1, failed: 1 });
    expect(await readOutbox('ravi')).toEqual([expect.objectContaining({ commandId: 'c1', failed: 'DRN-0001 is grounded.' })]);
    mockCalls.length = 0;
    await flush('ravi');
    expect(mockCalls).toEqual([]); // a refused one is not resent until the person decides
  });

  it("never sends someone else's work", async () => {
    await enqueue('sunil', { commandId: 's1', action: 'logFlight', args: {}, label: 'Sunil flight' });
    await flush('ravi');
    expect(mockCalls).toEqual([]);
    expect(await readOutbox('sunil')).toHaveLength(1);
  });
});

it('saves a defect report on the phone when there is no signal', async () => {
  mockBehaviour = offline;
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  await render(
    <QueryClientProvider client={client}><OutboxProvider><DefectScreen /></OutboxProvider></QueryClientProvider>,
  );
  await fireEvent.changeText(screen.getByLabelText('What is wrong?'), 'Cracked arm near motor 2');
  await fireEvent.press(screen.getByRole('button', { name: 'Report' }));
  expect(await screen.findByText('Saved on this phone')).toBeTruthy();
  const saved = await readOutbox('ravi');
  expect(saved).toEqual([expect.objectContaining({ action: 'reportDefect', label: 'Defect on DRN-0001' })]);
  // back online: it goes through with the same command id
  mockBehaviour = () => Promise.resolve({ defectId: 'd1', number: 'DEF-0003' });
  await act(async () => { await flush('ravi'); });
  expect(mockCalls.at(-1)).toEqual({ fn: 'reportDefect', id: saved[0].commandId });
  expect(await readOutbox('ravi')).toEqual([]);
});
