import { useQuery } from '@tanstack/react-query';
import { router, useLocalSearchParams } from 'expo-router';
import { useState } from 'react';

import { useAuth } from '../../../auth/AuthProvider';
import { api, type SurveyRequest, toApiError } from '../../../lib/api';
import { decimal, wholeNumber } from '../../../lib/format';
import { useAction } from '../../../lib/useAction';
import { Button, CheckRow, Choice, Field, Loading, Notice, Screen, Section, Title } from '../../../ui/components';
import { DateField } from '../../../ui/DateField';

const toggle = (list: string[], id: string) => (list.includes(id) ? list.filter((x) => x !== id) : [...list, id]);
type Mode = SurveyRequest['mode'];

export default function LogSurvey() {
  const { id } = useLocalSearchParams<{ id: string }>();
  const { me } = useAuth();
  const query = useQuery({ queryKey: ['deployment', id], queryFn: () => api.deployment(id) });
  const [surveyorId, setSurveyorId] = useState<string | null>(null);
  const [day, setDay] = useState<string | null>(null);
  const [mode, setMode] = useState<Mode>('rtk');
  const [baseId, setBaseId] = useState<string>('none');
  const [rovers, setRovers] = useState<string[]>([]);
  const [controllerId, setControllerId] = useState('none');
  const [batteries, setBatteries] = useState<string[]>([]);
  const [hoursText, setHoursText] = useState('');
  const [areaText, setAreaText] = useState('');
  const [pointsText, setPointsText] = useState('');
  const [fixText, setFixText] = useState('');
  const [notes, setNotes] = useState('');
  const action = useAction(api.logSurvey, {
    action: 'logSurvey', label: (a) => `${a.mode.toUpperCase()} survey · ${query.data?.project ?? 'project'} · ${a.surveyedOn}`,
  });

  if (query.isPending) return <Loading />;
  if (query.isError) return <Screen><Notice tone="danger" lines={[toApiError(query.error).message]} /></Screen>;
  const d = query.data;
  const receivers = d.items.filter((i) => i.category === 'gnss' && i.meters.includes('hours'));
  const controllers = d.items.filter((i) => i.typeCode === 'CONTROLLER');
  const packs = d.items.filter((i) => i.category === 'battery');
  const surveyor = surveyorId ?? (d.crew.find((c) => c.id === me?.id) ?? d.crew[0])?.id ?? null;
  const hours = decimal(hoursText, 2, 0.01, 24);
  const area = areaText.trim() ? decimal(areaText, 2, 0, 100000) : null;
  const points = pointsText.trim() ? wholeNumber(pointsText, 0, 1000000) : 0;
  const fix = fixText.trim() ? decimal(fixText, 1, 0, 100) : null;
  const surveyedOn = day ?? d.today;
  const base = baseId === 'none' ? null : baseId;
  const roverList = rovers.filter((r) => r !== base);
  const valid = surveyor && hours && (base || roverList.length) && points !== null
    && (!areaText.trim() || area) && (!fixText.trim() || fix);

  const submit = async () => {
    if (!valid || !surveyor || !hours) return;
    const done = await action.run({
      deploymentId: d.id, surveyorId: surveyor, surveyedOn, hours, mode, baseId: base, roverIds: roverList,
      controllerId: controllerId === 'none' ? null : controllerId, batteryIds: batteries,
      areaHa: area, points: points ?? 0, fixRate: fix, notes,
    });
    if (done) router.back();
  };

  if (!d.canLog) return <Screen><Notice tone="info" lines={['Survey sessions can be logged once equipment has gone out.']} /></Screen>;
  if (receivers.length === 0) return <Screen><Notice tone="info" lines={['No DGPS receiver went out on this deployment.']} /></Screen>;
  return (
    <Screen>
      <Title sub={d.project}>Log a survey session</Title>
      <DateField label="Surveyed on" value={surveyedOn} min={d.deployedOn} max={d.returnedOn ?? d.today} onChange={setDay} />
      <Choice label="Surveyor" value={surveyor ?? ''} onChange={setSurveyorId}
              options={d.crew.map((c) => ({ value: c.id, label: c.name.split(' ')[0] }))} />
      <Choice<Mode> label="Method" value={mode} onChange={setMode}
                    options={[{ value: 'rtk', label: 'RTK' }, { value: 'ppk', label: 'PPK' }, { value: 'static', label: 'Static' }]} />
      <Section title="Base">
        <Choice label="Base" value={baseId} onChange={setBaseId}
                options={[{ value: 'none', label: 'No base' }, ...receivers.map((r) => ({ value: r.id, label: r.tag }))]} />
      </Section>
      <Section title="Rovers">
        {receivers.filter((r) => r.id !== base).map((r) => (
          <CheckRow key={r.id} title={r.tag} checked={rovers.includes(r.id)} onToggle={() => setRovers((l) => toggle(l, r.id))} />
        ))}
      </Section>
      {controllers.length ? (
        <Choice label="Controller" value={controllerId} onChange={setControllerId}
                options={[{ value: 'none', label: 'Not recorded' }, ...controllers.map((c) => ({ value: c.id, label: c.tag }))]} />
      ) : null}
      <Field label="Hours" keyboardType="decimal-pad" value={hoursText} onChangeText={setHoursText} maxLength={6}
             error={hoursText && !hours ? 'Up to 24, at most two decimals (e.g. 3.5).' : null} />
      <Field label="Area (ha, optional)" keyboardType="decimal-pad" value={areaText} onChangeText={setAreaText} maxLength={10}
             error={areaText && !area ? 'A number with at most two decimals.' : null} />
      <Field label="Points (optional)" keyboardType="number-pad" value={pointsText} onChangeText={setPointsText} maxLength={7}
             error={points === null ? 'A whole number.' : null} />
      <Field label="Fix rate % (optional)" keyboardType="decimal-pad" value={fixText} onChangeText={setFixText} maxLength={5}
             error={fixText && !fix ? '0 to 100, one decimal at most.' : null} />
      {packs.length ? (
        <Section title="Receiver and controller batteries used">
          {packs.map((b) => <CheckRow key={b.id} title={b.tag} detail={b.type} checked={batteries.includes(b.id)} onToggle={() => setBatteries((l) => toggle(l, b.id))} />)}
        </Section>
      ) : null}
      <Field label="Notes (optional)" value={notes} onChangeText={setNotes} multiline maxLength={2000} />
      <Notice tone="danger" lines={action.error ? action.error.split('\n') : []} />
      <Button title="Log session" busy={action.busy} disabled={!valid} onPress={() => void submit()} />
    </Screen>
  );
}
