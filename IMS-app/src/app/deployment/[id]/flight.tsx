/**
 * Log a flight. The flight timer is the quick way: tap Take off as the drone lifts and
 * Landed when it is down; the take-off and landing times are sent and the server works
 * out the flight time and gives the flight the project's next number (F-01, F-02 ...).
 * The timer is kept on the phone, so closing the app mid-flight loses nothing. Or type
 * the minutes. "Next flight" opens with the last flight's drone, pilot, batteries and cards.
 */
import { useQuery } from '@tanstack/react-query';
import { router, useLocalSearchParams } from 'expo-router';
import * as SecureStore from 'expo-secure-store';
import { useCallback, useEffect, useState } from 'react';
import { Pressable, StyleSheet, Text, View } from 'react-native';

import { useAuth } from '../../../auth/AuthProvider';
import { api, toApiError } from '../../../lib/api';
import { clockMinutes, clockText, stopwatch } from '../../../lib/flights';
import { hoursText, isoDay, minutesToHours, wholeNumber } from '../../../lib/format';
import { useAction } from '../../../lib/useAction';
import { Body, Button, CheckRow, Choice, Field, Loading, Notice, Screen, Section, Title } from '../../../ui/components';
import { DateField } from '../../../ui/DateField';
import { Icon } from '../../../ui/looks';
import { radius, space, type, usePalette } from '../../../ui/theme';

const toggle = (list: string[], id: string) => (list.includes(id) ? list.filter((x) => x !== id) : [...list, id]);
const split = (v: string | string[] | undefined) => (typeof v === 'string' && v ? v.split(',') : []);

type Timer = { tookOff: number; landed: number | null };
const timerKey = (deploymentId: string) => `ims.flightTimer.${deploymentId}`;

export default function LogFlight() {
  const params = useLocalSearchParams<{
    id: string; drone?: string; pilot?: string; batteries?: string; media?: string; base?: string; mission?: string; after?: string;
  }>();
  const { id } = params;
  const { me } = useAuth();
  const p = usePalette();
  const query = useQuery({ queryKey: ['deployment', id], queryFn: () => api.deployment(id) });
  const [mode, setMode] = useState<'timer' | 'manual'>('timer');
  const [timer, setTimer] = useState<Timer | null>(null);
  const [now, setNow] = useState(() => Date.now());
  const [droneId, setDroneId] = useState<string | null>(params.drone ?? null);
  const [pilotId, setPilotId] = useState<string | null>(params.pilot ?? null);
  const [day, setDay] = useState<string | null>(null);
  const [mission, setMission] = useState(params.mission ?? '');
  const [minutes, setMinutes] = useState('');
  const [landings, setLandings] = useState('1');
  const [cycles, setCycles] = useState('1');
  const [images, setImages] = useState('');
  const [batteries, setBatteries] = useState<string[]>(split(params.batteries));
  const [media, setMedia] = useState<string[]>(split(params.media));
  const [baseId, setBaseId] = useState(params.base || 'none');
  const [notes, setNotes] = useState('');
  const action = useAction(api.logFlight, {
    action: 'logFlight', label: (a) => `Flight on ${query.data?.items.find((i) => i.id === a.droneId)?.tag ?? 'a drone'} · ${a.flownOn}${a.mission ? ` · ${a.mission}` : ''}`,
  });

  // a timer left running (the app was closed mid-flight) comes back as it was
  useEffect(() => {
    let alive = true;
    SecureStore.getItemAsync(timerKey(id)).then((saved) => {
      if (alive && saved) setTimer(JSON.parse(saved) as Timer);
    }).catch(() => undefined);
    return () => { alive = false; };
  }, [id]);
  const flying = !!timer && timer.landed === null;
  useEffect(() => {
    if (!flying) return undefined;
    const tick = setInterval(() => setNow(Date.now()), 1000);
    return () => clearInterval(tick);
  }, [flying]);
  const saveTimer = useCallback((t: Timer | null) => {
    setTimer(t);
    const key = timerKey(id);
    void (t ? SecureStore.setItemAsync(key, JSON.stringify(t)) : SecureStore.deleteItemAsync(key)).catch(() => undefined);
  }, [id]);
  const takeOff = useCallback(() => {
    const at = Date.now();
    setNow(at);
    saveTimer({ tookOff: at, landed: null });
  }, [saveTimer]);
  const land = useCallback(() => {
    if (timer) saveTimer({ tookOff: timer.tookOff, landed: Date.now() });
  }, [timer, saveTimer]);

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

  const tookOffAt = timer ? clockText(new Date(timer.tookOff)) : null;
  const landedAt = timer?.landed ? clockText(new Date(timer.landed)) : null;
  const timed = mode === 'timer' && tookOffAt && landedAt ? clockMinutes(tookOffAt, landedAt) : null;
  const typedHours = minutesToHours(minutes);
  const hours = mode === 'manual' ? typedHours : timed ? (timed / 60).toFixed(2) : null;
  const nLandings = wholeNumber(landings, 0, 100);
  const nCycles = wholeNumber(cycles, 0, 100);
  const nImages = images.trim() ? wholeNumber(images, 0, 100000) : 0;
  const flownOn = day ?? (mode === 'timer' && timer ? isoDay(new Date(timer.tookOff)) : d.today);
  const valid = drone && pilot && hours && Number(hours) > 0 && Number(hours) <= 8
    && nLandings !== null && nCycles !== null && nImages !== null;

  const submit = async () => {
    if (!valid || !drone || !pilot || !hours) return;
    const done = await action.run({
      deploymentId: d.id, droneId: drone, pilotId: pilot, flownOn, mission: mission.trim(),
      hours: mode === 'manual' ? hours : null,
      tookOffAt: mode === 'timer' ? tookOffAt : null,
      landedAt: mode === 'timer' ? landedAt : null,
      landings: nLandings ?? 1, cycles: nCycles ?? 1, images: nImages ?? 0,
      batteryIds: batteries, mediaIds: media, ppkBaseId: baseId === 'none' ? null : baseId, notes,
    });
    if (done) {
      if (mode === 'timer') saveTimer(null);
      router.back();
    }
  };

  if (!d.canLog) return <Screen><Notice tone="info" lines={['Flights can be logged once equipment has gone out.']} /></Screen>;
  if (drones.length === 0) return <Screen><Notice tone="info" lines={['No drone went out on this deployment.']} /></Screen>;
  return (
    <Screen>
      <Title sub={params.after ? `Same site and setup as ${params.after}. Swap the batteries or PPK base if they changed.` : d.project}>
        {params.after ? 'Next flight' : 'Log a flight'}
      </Title>
      <Notice tone="warning" lines={pilots.length ? [] : ['No one in this crew has a valid DGCA certificate, so no flight can be logged.']} />

      <Choice label="Flight time" value={mode} onChange={setMode}
              options={[{ value: 'timer', label: 'Flight timer' }, { value: 'manual', label: 'Type minutes' }]} />
      {mode === 'timer' ? (
        <View style={[styles.timer, { backgroundColor: p.surface, borderColor: flying ? p.accent : p.border }]}>
          <Text accessibilityRole="timer" accessibilityLabel={`Flight time ${stopwatch((timer?.landed ?? now) - (timer?.tookOff ?? now))}`}
                style={[styles.clock, { color: p.text }]}>
            {stopwatch(timer ? (timer.landed ?? now) - timer.tookOff : 0)}
          </Text>
          <Text style={[styles.timerNote, { color: p.muted }]}>
            {!timer ? 'Tap Take off as the drone lifts.'
              : flying ? `In the air since ${tookOffAt}`
              : timed ? `${tookOffAt} – ${landedAt} · ${hoursText(timed / 60)}` : 'The landing time must be after the take-off time.'}
          </Text>
          {!timer ? (
            <TimerButton label="Take off" icon="airplane-takeoff" color={p.accent} onPress={takeOff} />
          ) : flying ? (
            <TimerButton label="Landed" icon="airplane-landing" color={p.tones.danger.text} onPress={land} />
          ) : (
            <Pressable accessibilityRole="button" onPress={() => saveTimer(null)} hitSlop={8}>
              <Text style={[styles.reset, { color: p.accent }]}>Start again</Text>
            </Pressable>
          )}
        </View>
      ) : (
        <Field label="Flight time (minutes)" keyboardType="number-pad" value={minutes} onChangeText={setMinutes} maxLength={3}
               error={minutes && (!typedHours || Number(typedHours) <= 0 || Number(typedHours) > 8) ? 'Whole minutes, up to 480.' : null}
               hint={typedHours ? `${hoursText(typedHours)} (${typedHours} h)` : 'For example 38.'} />
      )}

      <Field label="Mission (optional)" placeholder="North pit, block A" value={mission} onChangeText={setMission} maxLength={80} />
      <DateField label="Flown on" value={flownOn} min={d.deployedOn} max={d.returnedOn ?? d.today} onChange={setDay} />
      <Choice label="Drone" value={drone ?? ''} onChange={setDroneId} options={drones.map((i) => ({ value: i.id, label: i.tag }))} />
      {pilots.length ? (
        <Choice label="Pilot" value={pilot ?? ''} onChange={setPilotId} options={pilots.map((c) => ({ value: c.id, label: c.name.split(' ')[0] }))} />
      ) : null}
      <Field label="Landings" keyboardType="number-pad" value={landings} onChangeText={setLandings} maxLength={3}
             error={nLandings === null ? '0 to 100.' : null} />
      <Field label="Cycles" keyboardType="number-pad" value={cycles} onChangeText={setCycles} maxLength={3}
             error={nCycles === null ? '0 to 100.' : null} />
      <Field label="Images (optional)" keyboardType="number-pad" value={images} onChangeText={setImages} maxLength={6}
             error={nImages === null ? 'A whole number.' : null} />
      {packs.length ? (
        <Section title="Batteries used">
          {packs.map((b) => <CheckRow key={b.id} title={b.tag} detail={b.note} checked={batteries.includes(b.id)} onToggle={() => setBatteries((l) => toggle(l, b.id))} />)}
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
      <Button title={flying ? 'Land first, then log' : 'Log flight'} busy={action.busy} disabled={!valid || flying} onPress={() => void submit()} />
    </Screen>
  );
}

function TimerButton({ label, icon, color, onPress }: { label: string; icon: 'airplane-takeoff' | 'airplane-landing'; color: string; onPress: () => void }) {
  const p = usePalette();
  return (
    <Pressable accessibilityRole="button" accessibilityLabel={label} onPress={onPress}
               style={({ pressed }) => [styles.big, { backgroundColor: color }, pressed && { opacity: 0.8 }]}>
      <Icon name={icon} size={28} color={p.onAccent} />
      <Text style={[styles.bigText, { color: p.onAccent }]}>{label}</Text>
    </Pressable>
  );
}

const styles = StyleSheet.create({
  timer: { borderWidth: 2, borderRadius: radius.lg, padding: space.lg, alignItems: 'center', gap: space.sm, marginBottom: space.md },
  clock: { fontSize: 44, fontWeight: '700', fontVariant: ['tabular-nums'] },
  timerNote: { fontSize: type.caption, textAlign: 'center' },
  big: { minHeight: 64, alignSelf: 'stretch', flexDirection: 'row', alignItems: 'center', justifyContent: 'center', gap: space.sm, borderRadius: radius.lg },
  bigText: { fontSize: type.headline, fontWeight: '700' },
  reset: { fontSize: type.body, fontWeight: '600', paddingVertical: space.sm },
});
