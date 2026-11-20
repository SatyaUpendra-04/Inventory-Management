/**
 * The item passport's rules: the next sensible things to do with a scanned item (the
 * first one is the big button), and the progress bars (next check, battery cycles).
 */
import type { AssetDetail, LookTone } from './types';

export type PassportAction = 'return' | 'flight' | 'checkout' | 'battery' | 'defect';

export const ACTION_LABEL: Record<PassportAction, string> = {
  return: 'Return it',
  flight: 'Log a flight',
  checkout: 'Check it out',
  battery: 'Log a battery check',
  defect: 'Report a defect',
};

/** Most useful first: out on a project -> bring it back or log its work; in store and
 * fine -> take it out; a battery -> check it; anything -> report a problem. */
export function nextActions(a: AssetDetail): PassportAction[] {
  const out: PassportAction[] = [];
  if (a.deployment) {
    if (a.canReturn) out.push('return');
    if (a.isDrone && a.canLog) out.push('flight');
  } else if (a.canCheckOut && a.headline?.tone === 'success') {
    out.push('checkout');
  }
  if (a.canRecordCheck) out.push('battery');
  if (a.canReportDefect) out.push('defect');
  return out;
}

export type Bar = { label: string; value: string; share: number; tone: LookTone };

const toneOf = (share: number): LookTone => (share >= 1 ? 'danger' : share >= 0.9 ? 'warning' : 'success');
const num = (n: number) => String(Math.round(n * 10) / 10);

export function bars(a: AssetDetail): Bar[] {
  const out: Bar[] = [];
  if (a.nextCheck) {
    const { name, used, every, unit } = a.nextCheck;
    const share = Number(used) / Number(every);
    out.push({ label: `Next: ${name}`, value: `${num(Number(used))} of ${num(Number(every))} ${unit}`, share, tone: toneOf(share) });
  }
  if (a.battery?.cycleLimit) {
    const share = a.battery.cycles / a.battery.cycleLimit;
    out.push({ label: 'Battery cycles', value: `${a.battery.cycles} of ${a.battery.cycleLimit}`, share, tone: toneOf(share) });
  }
  if (a.battery && a.battery.health !== null) {
    const share = a.battery.health / 100;
    out.push({
      label: a.battery.healthMeasured ? 'Battery health' : 'Battery health (estimated)',
      value: `${a.battery.health}%`, share, tone: share < 0.7 ? 'danger' : share < 0.8 ? 'warning' : 'success',
    });
  }
  return out;
}
