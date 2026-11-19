/**
 * One item: what it is, whether it may be used, where it is, its usage, papers,
 * maintenance and defects. Opened by id, or by a scanned label (id "tag" + ?code=TAG).
 */
import { useQuery } from '@tanstack/react-query';
import { router, Stack, useLocalSearchParams } from 'expo-router';

import { api, toApiError } from '../../../lib/api';
import { CUSTODY, dateText, SERVICEABILITY } from '../../../lib/format';
import { Body, Button, Card, Loading, Notice, Pill, Screen, Section, Title } from '../../../ui/components';

const METER_LABEL: Record<string, string> = { hours: 'Hours', cycles: 'Cycles', landings: 'Landings' };

export default function AssetScreen() {
  const { id, code } = useLocalSearchParams<{ id: string; code?: string }>();
  const byLabel = id === 'tag' && !!code;
  const query = useQuery({
    queryKey: ['asset', byLabel ? `tag:${code}` : id],
    queryFn: () => (byLabel ? api.assetByLabel(code as string) : api.assetById(id)),
  });
  if (query.isPending) return <Loading />;
  if (query.isError) return <Screen><Notice tone="danger" lines={[toApiError(query.error).message]} /></Screen>;
  const a = query.data;
  const [tone, label] = SERVICEABILITY[a.serviceability];
  return (
    <Screen refreshing={query.isRefetching} onRefresh={() => void query.refetch()}>
      <Stack.Screen options={{ title: a.tag }} />
      <Title sub={[a.make, a.model].filter(Boolean).join(' ') || null}>{`${a.tag} · ${a.type}`}</Title>
      <Pill tone={tone}>{label}</Pill>
      <Notice tone="danger" title={a.groundingReasons.length ? 'Must not be used' : undefined} lines={a.groundingReasons} />
      <Card>
        <Body muted small>Where</Body>
        <Body>{a.project ? `${CUSTODY[a.custody]}: ${a.project}` : CUSTODY[a.custody]}</Body>
        <Body muted small>Serial · home</Body>
        <Body>{`${a.serial ?? '—'} · ${a.homeSite ?? '—'}`}</Body>
        {a.meters ? (
          <>
            <Body muted small>Usage</Body>
            <Body>{Object.entries(a.meters).map(([m, v]) => `${METER_LABEL[m] ?? m}: ${v}`).join(' · ') || '—'}</Body>
          </>
        ) : null}
      </Card>

      {a.battery ? (
        <Section title="Battery">
          <Card>
            <Body>{`${a.battery.cycles}${a.battery.cycleLimit ? ` of ${a.battery.cycleLimit}` : ''} cycles`}</Body>
            <Body>{a.battery.health === null ? 'Health not known' : `Health ${a.battery.health}%${a.battery.healthMeasured ? '' : ' (estimated)'}`}</Body>
            <Body muted small>{`Last check: ${dateText(a.battery.lastCheck)}`}</Body>
          </Card>
          <Notice tone="warning" lines={a.battery.warnings} />
        </Section>
      ) : null}

      {a.documents.length ? (
        <Section title="Papers">
          {a.documents.map((d) => <Notice key={d.message} tone={d.severity === 'danger' ? 'danger' : 'warning'} lines={[d.message]} />)}
        </Section>
      ) : null}

      {a.maintenance.length ? (
        <Section title="Maintenance">
          {a.maintenance.map((m) => (
            <Card key={m.name}>
              <Body strong>{m.name}</Body>
              <Pill tone={m.state === 'overdue' ? 'danger' : m.state === 'due' ? 'warning' : 'info'}>
                {m.state === 'overdue' ? (m.lifeLimit ? 'Life limit reached' : 'Overdue') : m.state === 'due' ? 'Due' : 'Due soon'}
              </Pill>
              <Body muted small>{m.summary}</Body>
            </Card>
          ))}
        </Section>
      ) : null}

      {a.defects.length ? (
        <Section title="Open defects">
          {a.defects.map((d) => (
            <Card key={d.number}>
              <Body strong>{`${d.number} · found ${dateText(d.foundOn)}`}</Body>
              <Body>{d.description}</Body>
              {d.state === 'deferred' ? <Body muted small>{`Limitation: ${d.limitation} (until ${dateText(d.deferredUntil)})`}</Body> : null}
            </Card>
          ))}
        </Section>
      ) : null}

      {a.fittedParts.length ? (
        <Section title="Fitted parts">
          {a.fittedParts.map((f) => <Body key={f.id}>{`${f.tag} · ${f.type}`}</Body>)}
        </Section>
      ) : null}

      {a.canRecordCheck ? (
        <Button title="Record a battery check" variant="secondary"
                onPress={() => router.push({ pathname: '/asset/[id]/battery-check', params: { id: a.id } })} />
      ) : null}
      {a.canReportDefect ? (
        <Button title="Report a defect" variant="secondary"
                onPress={() => router.push({ pathname: '/asset/[id]/defect', params: { id: a.id, tag: a.tag } })} />
      ) : null}
    </Screen>
  );
}
