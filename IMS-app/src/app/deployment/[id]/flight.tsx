import { useQuery } from '@tanstack/react-query';
import { router, useLocalSearchParams } from 'expo-router';
import { useState } from 'react';

import { useAuth } from '../../../auth/AuthProvider';
import { api, toApiError } from '../../../lib/api';
import { hoursText, minutesToHours, wholeNumber } from '../../../lib/format';
import { useAction } from '../../../lib/useAction';
import { Body, Button, CheckRow, Choice, Field, Loading, Notice, Screen, Section, Title } from '../../../ui/components';
import { DateField } from '../../../ui/DateField';

const toggle = (list: string[], id: string) => (list.includes(id) ? list.filter((x) => x !== id) : [...list, id]);

export default function LogFlight() {
  const { id } = useLocalSearchParams<{ id: string }>();
  const { me } = useAuth();
  const query = useQuery({ queryKey: ['deployment', id], queryFn: () => api.deployment(id) });
  const [droneId, setDroneId] = useState<string | null>(null);
  const [pilotId, setPilotId] = useState<string | null>(null);
  const [day, setDay] = useState<string | null>(null);
  const [minutes, setMinutes] = useState('');
  const [landings, setLandings] = useState('1');
  const [cycles, setCycles] = useState('1');
  const [images, setImages] = useState('');
  const [batteries, setBatteries] = useState<string[]>([]);
  const [media, setMedia] = useState<string[]>([]);
  const [baseId, setBaseId] = useState('none');
  const [notes, setNotes] = useState('');
  const action = useAction(api.logFlight);

  if (query.isPending) return <Loading />;
  if (query.isError) return <Screen><Notice tone="danger" lines={[toApiError(query.error).message]} /></Screen>;
  const d = query.data;
  const drones = d.items.filter((i) => i.category === 'drone');
  const packs = d.items.filter((i) => i.typeCode === 'DRONE_BATTERY');
  const cards = d.items.filter((i) => i.category === 'data_media');
  const bases = d.items.filter((i) => i.category === 'gnss' && i.meters.includes('hours'));
  const pilots = d.crew.filter((c) => c.licenceValid);
  const drone = droneId ?? drones[0]?.id ?? null;
  const pilot = pilotId ?? (pilots.find((c) => c.id === me?.id) ?? pilots[0])?.id ?? null;
  const hours = minutesToHours(minutes);
  const nLandings = wholeNumber(landings, 0, 100);
  const nCycles = wholeNumber(cycles, 0, 100);
  const nImages = images.trim() ? wholeNumber(images, 0, 100000) : 0;
  const flownOn = day ?? d.today;
  const valid = drone && pilot && hours && Number(hours) > 0 && Number(hours) <= 8 && nLandings !== null && nCycles !== null && nImages !== null;

  const submit = async () => {
    if (!valid || !drone || !pilot || !hours) return;
    const done = await action.run({
      deploymentId: d.id, droneId: drone, pilotId: pilot, flownOn, hours,
      landings: nLandings ?? 1, cycles: nCycles ?? 1, images: nImages ?? 0,
      batteryIds: batteries, mediaIds: media, ppkBaseId: baseId === 'none' ? null : baseId, notes,
    });
    if (done) router.back();
  };

  if (!d.canLog) return <Screen><Notice tone="info" lines={['Flights can be logged once equipment has gone out.']} /></Screen>;
  if (drones.length === 0) return <Screen><Notice tone="info" lines={['No drone went out on this deployment.']} /></Screen>;
  return (
    <Screen>
      <Title sub={d.project}>Log a flight</Title>
      <Notice tone="warning" lines={pilots.length ? [] : ['No one in this crew has a valid DGCA certificate, so no flight can be logged.']} />
      <DateField label="Flown on" value={flownOn} min={d.deployedOn} max={d.returnedOn ?? d.today} onChange={setDay} />
      <Choice label="Drone" value={drone ?? ''} onChange={setDroneId} options={drones.map((i) => ({ value: i.id, label: i.tag }))} />
      {pilots.length ? (
        <Choice label="Pilot" value={pilot ?? ''} onChange={setPilotId} options={pilots.map((c) => ({ value: c.id, label: c.name.split(' ')[0] }))} />
      ) : null}
      <Field label="Flight time (minutes)" keyboardType="number-pad" value={minutes} onChangeText={setMinutes} maxLength={3}
             error={minutes && (!hours || Number(hours) <= 0 || Number(hours) > 8) ? 'Whole minutes, up to 480.' : null}
             hint={hours ? `${hoursText(hours)} (${hours} h)` : 'For example 38.'} />
      <Field label="Landings" keyboardType="number-pad" value={landings} onChangeText={setLandings} maxLength={3}
             error={nLandings === null ? '0 to 100.' : null} />
      <Field label="Cycles" keyboardType="number-pad" value={cycles} onChangeText={setCycles} maxLength={3}
             error={nCycles === null ? '0 to 100.' : null} />
      <Field label="Images (optional)" keyboardType="number-pad" value={images} onChangeText={setImages} maxLength={6}
             error={nImages === null ? 'A whole number.' : null} />
      {packs.length ? (
        <Section title="Batteries used">
          {packs.map((b) => <CheckRow key={b.id} title={b.tag} checked={batteries.includes(b.id)} onToggle={() => setBatteries((l) => toggle(l, b.id))} />)}
        </Section>
      ) : null}
      {cards.length ? (
        <Section title="SD cards / disks that carried the data">
          {cards.map((c) => <CheckRow key={c.id} title={c.tag} checked={media.includes(c.id)} onToggle={() => setMedia((l) => toggle(l, c.id))} />)}
        </Section>
      ) : null}
      {bases.length ? (
        <Section title="PPK base (if used)">
          <Choice label="PPK base" value={baseId} onChange={setBaseId}
                  options={[{ value: 'none', label: 'Not used' }, ...bases.map((b) => ({ value: b.id, label: b.tag }))]} />
        </Section>
      ) : null}
      <Field label="Notes (optional)" value={notes} onChangeText={setNotes} multiline maxLength={2000} />
      <Body muted small>If this flight takes the drone or a part past a maintenance limit, it is grounded straight away.</Body>
      <Notice tone="danger" lines={action.error ? action.error.split('\n') : []} />
      <Button title="Log flight" busy={action.busy} disabled={!valid} onPress={() => void submit()} />
    </Screen>
  );
}
