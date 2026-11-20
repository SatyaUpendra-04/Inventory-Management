/** The phone's cart follows the same rules as the desktop's (tests/application/test_operations.py). */
import { allIds, byTag, canGo, cartRows, problemText, shopItems } from '../src/lib/cart';
import type { AssetBrief, KitCard } from '../src/lib/types';

const item = (tag: string, extra: Partial<AssetBrief> = {}): AssetBrief => ({
  id: tag, tag, type: 'Drone flight battery', typeCode: 'DRONE_BATTERY', category: 'battery', tile: 'battery',
  meters: ['cycles'], serial: null, serviceability: 'serviceable', custody: 'in_store', tone: 'success', note: 'Ready',
  ...extra,
});
const kit = (id: string, memberIds: string[]): KitCard => ({
  id, code: `KIT-${id}`, name: id, icon: 'drone', tone: 'success', note: 'Ready', packed: 1, wanted: 1,
  memberIds, members: memberIds, summary: '',
});

describe('cart', () => {
  it('puts each problem on its item and keeps the rest general', () => {
    const { tagged, other } = byTag([
      'BAT-0001 (Drone flight battery) is grounded.',
      'DRN-0001: Third-party insurance missing',
      'DRN-0001: fitted motor MOT-0001: overdue',
      'KIT-DGPS-01 is incomplete.',
      'Choose the crew.',
    ]);
    expect(tagged['BAT-0001']).toEqual(['Grounded']);
    expect(tagged['DRN-0001']).toEqual(['Third-party insurance missing', 'Fitted motor MOT-0001: overdue']);
    expect(other).toEqual(['KIT-DGPS-01 is incomplete.', 'Choose the crew.']);
    expect(problemText('BAT-0002 is booked for PRJ-1, 10 Dec.', 'BAT-0002')).toBe('Booked for PRJ-1, 10 Dec');
  });

  it('offers a ready item of the same kind to swap in, never one already taken', () => {
    const equipment = [item('BAT-0001'), item('BAT-0002'), item('BAT-0003', { kitId: 'k' }), item('SDC-0001', { typeCode: 'SD_CARD' })];
    const { rows, otherBlockers, otherWarnings } = cartRows(
      ['BAT-0001', 'SDC-0001'], equipment, [], [],
      ['BAT-0001 (Drone flight battery) is grounded.'], ['SDC-0001: worth a look', 'A warning for everyone'],
    );
    const [battery, card] = rows;
    expect([battery.tone, battery.note, battery.swap]).toEqual(['danger', 'Grounded', { id: 'BAT-0002', tag: 'BAT-0002' }]);
    expect([card.tone, card.swap]).toEqual(['warning', null]);
    expect(otherBlockers).toEqual([]);
    expect(otherWarnings).toEqual(['A warning for everyone']);
  });

  it('lists only what can go on its own, and expands kits once', () => {
    const equipment = [
      item('BAT-0001'), item('BAT-0002', { kitId: 'k' }), item('MOT-0001', { isComponent: true }),
      item('BAT-0003', { custody: 'deployed' }), item('BAT-0004', { serviceability: 'retired' }),
    ];
    expect(shopItems(equipment).map((e) => e.tag)).toEqual(['BAT-0001']);
    expect(canGo(item('X-1', { custody: 'reserved' }))).toBe(true);
    expect(allIds([kit('k', ['a', 'b'])], ['k'], ['b', 'c'])).toEqual(['a', 'b', 'c']);
  });
});
