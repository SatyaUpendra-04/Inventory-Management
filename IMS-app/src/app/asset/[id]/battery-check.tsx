import { useQuery } from '@tanstack/react-query';
import { router, useLocalSearchParams } from 'expo-router';
import { useState } from 'react';

import { useAuth } from '../../../auth/AuthProvider';
import { api, type BatteryCheckRequest } from '../../../lib/api';
import { decimal, wholeNumber } from '../../../lib/format';
import { QUEUED, useAction } from '../../../lib/useAction';
import { Button, CheckRow, Choice, Field, Notice, Screen, Title } from '../../../ui/components';
import { DateField } from '../../../ui/DateField';
import { SavedOffline } from '../../../ui/outbox';

type Charge = BatteryCheckRequest['chargeState'];

export default function BatteryCheck() {
  const { id } = useLocalSearchParams<{ id: string }>();
  const { me } = useAuth();
  const asset = useQuery({ queryKey: ['asset', id], queryFn: () => api.assetById(id) });
  const [day, setDay] = useState<string | null>(null);
  const [queued, setQueued] = useState(false);
  const [health, setHealth] = useState('');
  const [resistance, setResistance] = useState('');
  const [imbalance, setImbalance] = useState('');
  const [charge, setCharge] = useState<Charge>('unknown');
  const [swelling, setSwelling] = useState(false);
  const [damage, setDamage] = useState(false);
  const [notes, setNotes] = useState('');
  const [grounded, setGrounded] = useState<boolean | null>(null);
  const action = useAction(api.recordBatteryCheck, {
    action: 'recordBatteryCheck', label: (a) => `Battery check on ${asset.data?.tag ?? 'a battery'} · ${a.checkedOn}`,
  });

  const today = me?.today ?? '';
  const healthPct = health.trim() ? wholeNumber(health, 0, 100) : null;
  const res = resistance.trim() ? decimal(resistance, 1, 0, 10000) : null;
  const imb = imbalance.trim() ? wholeNumber(imbalance, 0, 5000) : null;
  const badNumbers = (health.trim() && healthPct === null) || (resistance.trim() && !res) || (imbalance.trim() && imb === null);
  const needsNotes = (swelling || damage) && !notes.trim();

  const submit = async () => {
    if (badNumbers || needsNotes) return;
    const result = await action.run({
      assetId: id, checkedOn: day ?? today, healthPct, resistanceMohm: res, imbalanceMv: imb,
      swelling, damage, chargeState: charge, notes: notes.trim(),
    });
    if (result === QUEUED) setQueued(true);
    else if (result) setGrounded(result.grounded);
  };

  if (queued) return <SavedOffline what="The battery check" />;
  if (grounded !== null) {
    return (
      <Screen>
        <Notice tone={grounded ? 'danger' : 'success'} title="Check recorded"
                lines={[grounded ? 'This battery is now grounded: do not use or charge it. Store it safely.' : 'The battery can still be used.']} />
        <Button title="Done" onPress={() => router.back()} />
      </Screen>
    );
  }
  return (
    <Screen>
      <Title sub={asset.data ? `${asset.data.tag} · ${asset.data.type}` : undefined}>Battery check</Title>
      {today ? <DateField label="Checked on" value={day ?? today} max={today} onChange={setDay} /> : null}
      <Field label="Health % (from the charger or checker)" keyboardType="number-pad" value={health} onChangeText={setHealth} maxLength={3}
             error={health.trim() && healthPct === null ? '0 to 100.' : null} />
      <Field label="Internal resistance (mΩ, optional)" keyboardType="decimal-pad" value={resistance} onChangeText={setResistance} maxLength={7}
             error={resistance.trim() && !res ? 'A number, one decimal at most.' : null} />
      <Field label="Cell imbalance (mV, optional)" keyboardType="number-pad" value={imbalance} onChangeText={setImbalance} maxLength={4}
             error={imbalance.trim() && imb === null ? '0 to 5000.' : null} />
      <Choice<Charge> label="Left at" value={charge} onChange={setCharge}
                      options={[{ value: 'storage', label: 'Storage' }, { value: 'full', label: 'Full' }, { value: 'low', label: 'Low' }, { value: 'unknown', label: 'Not sure' }]} />
      <CheckRow title="Swelling" detail="Puffed or bulging" tone="danger" checked={swelling} onToggle={() => setSwelling((v) => !v)} />
      <CheckRow title="Damage" detail="Cracks, dents, cut wires" tone="danger" checked={damage} onToggle={() => setDamage((v) => !v)} />
      <Field label={swelling || damage ? 'Describe it (required)' : 'Notes (optional)'} value={notes} onChangeText={setNotes}
             multiline maxLength={1000} error={needsNotes ? 'Describe the swelling or damage.' : null} />
      {swelling ? <Notice tone="danger" lines={['A swollen LiPo battery is a fire risk. Do not charge or fly it.']} /> : null}
      <Notice tone="danger" lines={action.error ? action.error.split('\n') : []} />
      <Button title="Save check" busy={action.busy} disabled={!!badNumbers || needsNotes} onPress={() => void submit()} />
    </Screen>
  );
}
