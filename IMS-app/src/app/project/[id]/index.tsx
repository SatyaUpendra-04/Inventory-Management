import { useQuery } from '@tanstack/react-query';
import { router, Stack, useLocalSearchParams } from 'expo-router';
import { View } from 'react-native';

import { api, toApiError } from '../../../lib/api';
import { nextFlight } from '../../../lib/flights';
import { dateText, hoursText, plural, PROJECT_STATUS } from '../../../lib/format';
import { Body, Button, Card, Empty, Loading, Notice, Pill, Screen, Section, Title } from '../../../ui/components';
import { FlightTimeline } from '../../../ui/FlightTimeline';
import { space } from '../../../ui/theme';
import { OutboxBanner } from '../../../ui/outbox';

export default function ProjectScreen() {
  const { id } = useLocalSearchParams<{ id: string }>();
  const query = useQuery({ queryKey: ['project', id], queryFn: () => api.project(id) });
  if (query.isPending) return <Loading />;
  if (query.isError) {
    return <Screen><Notice tone="danger" lines={[toApiError(query.error).message]} /></Screen>;
  }
  const p = query.data;
  const [tone, label] = PROJECT_STATUS[p.status];
  const out = p.deployments.filter((d) => d.state === 'out');
  const back = p.deployments.filter((d) => d.state === 'returned');
  const next = nextFlight(p.flights, [...out, ...back].map((d) => d.id));
  return (
    <Screen refreshing={query.isRefetching} onRefresh={() => void query.refetch()}>
      <OutboxBanner />
      <Stack.Screen options={{ title: p.code }} />
      <Title sub={p.site}>{p.name}</Title>
      <Pill tone={tone}>{label}</Pill>
      <Card>
        <Body muted small>Dates</Body>
        <Body>{p.endsOn ? `${dateText(p.startsOn)} to ${dateText(p.endsOn)}` : `From ${dateText(p.startsOn)}`}</Body>
        <Body muted small>Chief pilot · Lead surveyor</Body>
        <Body>{`${p.chiefPilot ?? '—'} · ${p.leadSurveyor ?? '—'}`}</Body>
        <Body muted small>So far</Body>
        <Body>{`${plural(p.totals.flights, 'flight')} (${hoursText(p.totals.flightHours)}) · ${plural(p.totals.sessions, 'survey session')} (${hoursText(p.totals.surveyHours)})`}</Body>
        {p.totals.gcpIssued ? <Body>{`GCP banners: ${p.totals.gcpIssued} issued, ${p.totals.gcpUsed} used`}</Body> : null}
      </Card>
      {p.canCheckOut ? (
        <Button title="Check out equipment" onPress={() => router.push({ pathname: '/project/[id]/checkout', params: { id: p.id } })} />
      ) : null}

      <Section title="Equipment out">
        {out.length === 0 ? <Body muted>Nothing is out on this project.</Body> : null}
        {out.map((d) => (
          <Card key={d.id}>
            <Body strong>{`Out since ${dateText(d.deployedOn)}`}</Body>
            <Body small>{d.items.map((i) => i.tag).join(', ')}</Body>
            <Body muted small>{`Crew: ${d.crew.join(', ')}${d.gcpQuantity ? ` · ${d.gcpQuantity} GCP banners` : ''}`}</Body>
            <View style={{ flexDirection: 'row', flexWrap: 'wrap', gap: space.sm }}>
              {p.canLog ? (
                <>
                  <View style={{ flexGrow: 1 }}>
                    <Button title="Log flight" variant="secondary"
                            onPress={() => router.push({ pathname: '/deployment/[id]/flight', params: { id: d.id } })} />
                  </View>
                  <View style={{ flexGrow: 1 }}>
                    <Button title="Log survey" variant="secondary"
                            onPress={() => router.push({ pathname: '/deployment/[id]/survey', params: { id: d.id } })} />
                  </View>
                </>
              ) : null}
            </View>
            <Button title="Return…" onPress={() => router.push({ pathname: '/deployment/[id]/return', params: { id: d.id } })} />
          </Card>
        ))}
        {back.length ? <Body muted small>{`${plural(back.length, 'earlier deployment')} returned.`}</Body> : null}
      </Section>

      <Section title="Flights">
        {p.flights.length === 0 ? <Empty title="No flights yet" message="Log each flight after it lands." /> : null}
        {next && p.canLog ? (
          <Button title={`Next flight (same setup as ${next.after})`} variant="secondary"
                  onPress={() => router.push({ pathname: '/deployment/[id]/flight', params: {
                    id: next.deploymentId, drone: next.droneId, pilot: next.pilotId, batteries: next.batteryIds.join(','),
                    media: next.mediaIds.join(','), base: next.ppkBaseId ?? '', mission: next.mission, after: next.after,
                  } })} />
        ) : null}
        <FlightTimeline flights={p.flights} />
      </Section>

      <Section title="Survey sessions">
        {p.sessions.length === 0 ? <Body muted>No survey sessions yet.</Body> : null}
        {p.sessions.map((s) => (
          <Card key={s.id}>
            <View style={{ flexDirection: 'row', justifyContent: 'space-between' }}>
              <Body strong>{`${dateText(s.surveyedOn)} · ${s.mode.toUpperCase()}`}</Body>
              {s.void ? <Pill tone="neutral">Cancelled</Pill> : null}
            </View>
            <Body small>{`${hoursText(s.hours)}${s.areaHa !== null ? ` · ${s.areaHa} ha` : ''} · ${s.points} points${s.fixRate !== null ? ` · ${s.fixRate}% fixed` : ''} · ${s.surveyor}`}</Body>
          </Card>
        ))}
      </Section>
    </Screen>
  );
}
