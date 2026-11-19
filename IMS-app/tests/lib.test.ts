import { ApiError, toApiError } from '../src/lib/api';
import { ConfigError, isSecretKey, validateConfig } from '../src/lib/config';
import { dateText, decimal, hoursText, isoDay, minutesToHours, plural, wholeNumber, workLine } from '../src/lib/format';
import { passwordProblems } from '../src/lib/password';
import { tagFromLabel } from '../src/lib/qr';

jest.mock('expo-crypto', () => ({ randomUUID: () => '00000000-0000-4000-8000-000000000000' }));
jest.mock('../src/lib/supabase', () => ({ supabase: jest.fn() }));

const jwt = (payload: object) =>
  ['eyJhbGciOiJIUzI1NiJ9', Buffer.from(JSON.stringify(payload)).toString('base64url'), 'sig'].join('.');

describe('configuration', () => {
  const url = 'https://abc.supabase.co';
  it('accepts an https address and the public key', () => {
    expect(validateConfig(`${url}/`, jwt({ role: 'anon' }), false)).toEqual({ url, anonKey: jwt({ role: 'anon' }) });
    expect(validateConfig(url, 'sb_publishable_abc', false).anonKey).toBe('sb_publishable_abc');
  });
  it('refuses secret keys in any form', () => {
    expect(isSecretKey(jwt({ role: 'service_role' }))).toBe(true);
    expect(isSecretKey('sb_secret_xyz')).toBe(true);
    expect(isSecretKey(jwt({ role: 'anon' }))).toBe(false);
    expect(() => validateConfig(url, jwt({ role: 'service_role' }), false)).toThrow(/never be put in an app/);
  });
  it('refuses unencrypted or missing settings', () => {
    expect(() => validateConfig('http://abc.supabase.co', 'k', false)).toThrow(ConfigError);
    expect(() => validateConfig('http://10.0.2.2:54321', 'k', false)).toThrow(/https/);
    expect(validateConfig('http://10.0.2.2:54321', 'k', true).url).toBe('http://10.0.2.2:54321'); // local dev only
    expect(() => validateConfig(undefined, 'k', false)).toThrow(/not connected/);
    expect(() => validateConfig('not a url', 'k', false)).toThrow(/not a valid address/);
  });
});

describe('QR labels', () => {
  it('reads IMS labels and typed tags', () => {
    expect(tagFromLabel('IMS:DRN-0001')).toBe('DRN-0001');
    expect(tagFromLabel('  ims:bat-0012 ')).toBe('BAT-0012');
    expect(tagFromLabel('GNS-0003')).toBe('GNS-0003');
  });
  it('never accepts anything else', () => {
    for (const text of ['https://evil.example/login', 'IMS:DRN-0001; drop', 'IMS:', 'hello', 'IMS:DRN-1', 'javascript:alert(1)']) {
      expect(tagFromLabel(text)).toBeNull();
    }
  });
});

describe('numbers and dates, as the desktop shows them', () => {
  it('turns minutes into hours exactly like the desktop', () => {
    expect(minutesToHours('45')).toBe('0.75');
    expect(minutesToHours('38')).toBe('0.63');
    expect(minutesToHours('1')).toBe('0.02');
    expect(minutesToHours('480')).toBe('8.00');
    expect(minutesToHours('4.5')).toBeNull();
    expect(minutesToHours('-3')).toBeNull();
  });
  it('writes hours and dates for people', () => {
    expect(hoursText(0.75)).toBe('45 min');
    expect(hoursText('1.25')).toBe('1 h 15 min');
    expect(hoursText(2)).toBe('2 h');
    expect(dateText('2026-11-08')).toBe('08 Nov 2026');
    expect(dateText(null)).toBe('—');
    expect(isoDay(new Date(2026, 0, 5, 23, 59))).toBe('2026-01-05');
    expect(plural(1, 'flight')).toBe('1 flight');
    expect(plural(3, 'battery', 'batteries')).toBe('3 batteries');
  });
  it('checks typed numbers', () => {
    expect(wholeNumber('12', 0, 100)).toBe(12);
    expect(wholeNumber('1.5', 0, 100)).toBeNull();
    expect(wholeNumber('101', 0, 100)).toBeNull();
    expect(decimal('3,5', 2, 0, 24)).toBe('3.5');
    expect(decimal('3.555', 2, 0, 24)).toBeNull();
    expect(decimal('25', 2, 0, 24)).toBeNull();
  });
  it('sums up your own work on a project', () => {
    const p = { myFlights: 2, myFlightHours: 1.25, mySessions: 1, mySurveyHours: 3 } as never;
    expect(workLine(p)).toBe('2 flights, 1 h 15 min · 1 survey session, 3 h');
  });
});

describe('password rules (same as the desktop)', () => {
  it('lists what is still needed', () => {
    expect(passwordProblems('Field-Survey-2026!', 'ravi')).toEqual([]);
    expect(passwordProblems('short', 'ravi')).toEqual(expect.arrayContaining(['At least 12 characters.']));
    expect(passwordProblems('ravi-Survey-2026!', 'ravi')).toEqual(['Not your username.']);
    expect(passwordProblems('aaaaaaaaaaaa', 'x')).toEqual(expect.arrayContaining(['Not one character repeated.']));
  });
});

describe('errors people can act on', () => {
  it('keeps the rule message and its kind', () => {
    const e = toApiError({ code: 'IMS01', message: 'DRN-0001 (Drone airframe) is grounded.' });
    expect(e.kind).toBe('rule');
    expect(e.message).toBe('DRN-0001 (Drone airframe) is grounded.');
    expect(toApiError({ code: 'IMS04', message: 'changed' }).kind).toBe('conflict');
    expect(toApiError({ code: 'IMS05', message: 'x' }).kind).toBe('signedOut');
  });
  it('never shows internal database errors', () => {
    const e = toApiError({ code: '42P01', message: 'relation "ims.secret" does not exist at character 15' });
    expect(e.kind).toBe('unknown');
    expect(e.message).toBe('Something went wrong. Please try again.');
    expect(toApiError({ code: '42501', message: 'permission denied for schema ims' }).message).toBe(
      'You do not have permission to do this.');
  });
  it('recognises a lost connection and an expired session', () => {
    expect(toApiError(new TypeError('Network request failed')).kind).toBe('offline');
    expect(toApiError({ code: 'PGRST303', message: 'JWT expired' }).kind).toBe('signedOut');
    const same = new ApiError('x', 'rule');
    expect(toApiError(same)).toBe(same);
  });
});
