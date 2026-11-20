/**
 * Home. Administrators get the operation at a glance: the fleet split into ready, out,
 * in maintenance and grounded, flying over the last two weeks, this month's numbers,
 * the most urgent alerts and the projects. Pilots and surveyors get their own month
 * (hours, flights, a chart), their licence and their projects.
 */
import { useQuery } from '@tanstack/react-query';
import { router } from 'expo-router';
import { useMemo, useState } from 'react';
import { StyleSheet, Text, View } from 'react-native';

import { useAuth } from '../../auth/AuthProvider';
import { api, toApiError } from '../../lib/api';
import { dateText, hoursText, plural, PROJECT_STATUS, workLine } from '../../lib/format';
import { LICENCE, personBars } from '../../lib/history';
import type { ProjectSummary } from '../../lib/types';
import { Chip, Hero, IconDot, Panel, Row, SegmentTabs, Stat, StatRow, TONE_ICON } from '../../ui/blocks';
import { Bars, Ring, Segments } from '../../ui/charts';
import { Empty, Loading, Notice, Screen } from '../../ui/components';
import { Rise } from '../../ui/motion';
import { OutboxBanner } from '../../ui/outbox';
import { space, type, usePalette } from '../../ui/theme';

type Filter = 'open' | 'completed' | 'all';

function greeting(): string {
  const h = new Date().getHours();
  return h < 12 ? 'Good morning' : h < 17 ? 'Good afternoon' : 'Good evening';
}

export default function Home() {
  const { me } = useAuth();
  if (!me) return <Loading />;
  return me.role === 'admin' ? <AdminHome /> : <CrewHome />;
}

function Projects({ admin }: { admin: boolean }) {
  const pal = usePalette();
  const [filter, setFilter] = useState<Filter>('open');
  const query = useQuery({ queryKey: ['my-projects'], queryFn: api.myProjects });
  const all = useMemo(() => query.data ?? [], [query.data]);
  const counts = {
    open: all.filter((p) => ['planned', 'active'].includes(p.status)).length,
    completed: all.filter((p) => p.status === 'completed').length,
  };
  const shown = useMemo(() => all.filter((p) =>
    filter === 'all' || (filter === 'open' ? ['planned', 'active'].includes(p.status) : p.status === 'completed')),
  [all, filter]);
  return (
    <View style={{ marginTop: space.xl }}>
      <Text accessibilityRole="header" style={[styles.h2, { color: pal.text }]}>{admin ? 'Projects' : 'Your projects'}</Text>
      <SegmentTabs<Filter> label="Show" value={filter} onChange={setFilter} tabs={[
        { value: 'open', label: admin ? 'Open' : 'Assigned', count: counts.open },
        { value: 'completed', label: 'Completed', count: counts.completed },
        { value: 'all', label: 'All', count: all.length },
      ]} />
      {query.isPending ? <Loading /> : null}
      {query.isError ? <Notice tone="danger" lines={[toApiError(query.error).message]} /> : null}
      {!query.isPending && shown.length === 0 && !query.isError ? (
        <Empty
          title={filter === 'completed' ? 'No completed projects yet' : 'Nothing assigned right now'}
          message="Projects show here when you are the chief pilot or lead surveyor, are in a crew that took equipment out, or are on a log."
        />
      ) : null}
      {shown.map((p, i) => <ProjectRow key={p.id} p={p} index={i} />)}
    </View>
  );
}

function ProjectRow({ p, index }: { p: ProjectSummary; index: number }) {
  const [tone, label] = PROJECT_STATUS[p.status];
  const work = workLine(p);
  return (
    <Rise index={index}>
      <Row label={`${p.code}, ${p.name}`} title={`${p.code} · ${p.name}`}
           detail={[p.site, `from ${dateText(p.startsOn)}`, p.roles.length ? `You: ${p.roles.join(', ')}` : null, work || null,
             p.openDeployments ? `${plural(p.openDeployments, 'deployment')} out` : null].filter(Boolean).join(' · ')}
           leading={<IconDot name={p.openDeployments ? 'progress-clock' : 'briefcase-outline'} tone={p.openDeployments ? 'info' : tone} />}
           trailing={label} trailingTone={tone}
           onPress={() => router.push({ pathname: '/project/[id]', params: { id: p.id } })} />
    </Rise>
  );
}

function AdminHome() {
  const { me } = useAuth();
  const p = usePalette();
  const fleet = useQuery({ queryKey: ['fleet'], queryFn: api.fleet });
  const alerts = useQuery({ queryKey: ['alerts'], queryFn: api.alerts });
  const f = fleet.data;
  const urgent = (alerts.data?.items ?? []).filter((a) => a.tone === 'danger' || a.tone === 'warning').slice(0, 3);
  return (
    <Screen refreshing={fleet.isRefetching} onRefresh={() => { void fleet.refetch(); void alerts.refetch(); }}>
      <OutboxBanner />
      <Hero initials={me!.fullName.split(' ').map((w) => w[0]).slice(0, 2).join('')} eyebrow={greeting()}
            title={me!.fullName.split(' ')[0]} subtitle="Administrator · the whole operation at a glance">
        {f ? (
          <StatRow>
            <Stat onHero label="Ready" value={f.ready} icon="check-circle-outline" />
            <Stat onHero label="In the field" value={f.out} icon="map-marker-radius-outline" />
            <Stat onHero label="Grounded" value={f.grounded} icon="close-octagon-outline" />
          </StatRow>
        ) : null}
      </Hero>
      {fleet.isError ? <Notice tone="danger" lines={[toApiError(fleet.error).message]} /> : null}
      {fleet.isPending ? <Loading /> : null}
      {f ? (
        <>
          <Rise index={1}>
            <Panel title="Fleet" sub={`${plural(f.total, 'item')} in use (parts fitted to drones not counted)`}>
              <Segments summary={`${f.ready} ready, ${f.out} out, ${f.maintenance} in maintenance, ${f.grounded} grounded.`} parts={[
                { label: 'ready', value: f.ready, color: p.tones.success.solid },
                { label: 'out', value: f.out, color: p.tones.info.solid },
                { label: 'in maintenance', value: f.maintenance, color: p.tones.warning.solid },
                { label: 'grounded', value: f.grounded, color: p.tones.danger.solid },
              ]} />
              <View style={styles.tiles}>
                {f.tiles.map((t) => (
                  <View key={t.tile} style={[styles.tile, { backgroundColor: p.sunken }]} accessible
                        accessibilityLabel={`${TILE_LABEL[t.tile]}: ${t.ready} of ${t.total} ready`}>
                    <Ring share={t.total ? t.ready / t.total : 0} size={54} stroke={6} color={p.tones.success.solid} label={`${TILE_LABEL[t.tile]} ready`}>
                      <Text style={[styles.tileNum, { color: p.text }]}>{t.ready}</Text>
                    </Ring>
                    <Text style={[styles.tileLabel, { color: p.text }]}>{TILE_LABEL[t.tile]}</Text>
                    <Text style={[styles.tileSub, { color: p.muted }]}>{`of ${t.total}`}</Text>
                  </View>
                ))}
              </View>
            </Panel>
          </Rise>
          <Rise index={2}>
            <Panel title="Field hours, last 14 days" sub={`${plural(f.month.flights, 'flight')} and ${plural(f.month.surveys, 'survey')} in 30 days · ${hoursText(f.month.hours)} flown`}>
              <Bars data={f.days.map((d, i) => ({ label: i % 2 ? '' : d.label.slice(0, 2), values: [Number(d.hours)], highlight: i === f.days.length - 1 }))}
                    colors={[p.chart[0]]} unit=" h" summary={`Field hours per day for the last 14 days.`} />
            </Panel>
          </Rise>
        </>
      ) : null}
      <Rise index={3}>
        <Panel title="Needs attention" right={alerts.data ? <Chip tone={alerts.data.counts.danger ? 'danger' : 'success'}>
          {alerts.data.counts.danger ? `${alerts.data.counts.danger} urgent` : 'All clear'}</Chip> : undefined}>
          {urgent.map((a, i) => (
            <Row key={`${a.kind}-${i}`} title={a.title} detail={a.detail} leading={<IconDot name={TONE_ICON[a.tone]} tone={a.tone} />}
                 onPress={() => router.push('/alerts')} />
          ))}
          {alerts.data && !urgent.length ? <Text style={{ color: p.muted }}>Nothing urgent. Everything reported has been dealt with.</Text> : null}
          {alerts.data && alerts.data.items.length > urgent.length ? (
            <Row title={`See all ${alerts.data.items.length} alerts`} leading={<IconDot name="bell-outline" />} onPress={() => router.push('/alerts')} />
          ) : null}
        </Panel>
      </Rise>
      <Projects admin />
    </Screen>
  );
}

const TILE_LABEL = { drone: 'Drones', battery: 'Batteries', gnss: 'DGPS', field: 'Field kit' } as const;

function CrewHome() {
  const { me } = useAuth();
  const p = usePalette();
  const mine = useQuery({ queryKey: ['person', me!.id], queryFn: () => api.person(me!.id) });
  const d = mine.data;
  const month = d?.monthly[d.monthly.length - 1];
  const [lTone, lText] = LICENCE[d?.licence.state ?? (me!.licence ? me!.licence.status : 'none')];
  return (
    <Screen refreshing={mine.isRefetching} onRefresh={() => void mine.refetch()}>
      <OutboxBanner />
      <Hero initials={me!.fullName.split(' ').map((w) => w[0]).slice(0, 2).join('')} eyebrow={greeting()}
            title={me!.fullName.split(' ')[0]} subtitle={me!.role === 'pilot' ? 'Pilot' : 'Surveyor'}
            status={me!.licence && me!.licence.status !== 'valid' ? {
              tone: me!.licence.status === 'expired' ? 'danger' : 'warning',
              text: me!.licence.status === 'expired' ? 'Your DGCA certificate has expired: you cannot be the pilot on a check-out.'
                : `Your DGCA certificate expires on ${dateText(me!.licence.expiresOn)}.`,
            } : null}>
        {d ? (
          <StatRow>
            <Stat onHero label="Hours this month" value={Number(month?.flightHours ?? 0) + Number(month?.surveyHours ?? 0)} decimals={1} icon="clock-outline" />
            <Stat onHero label="Flights" value={d.totals.flights} icon="airplane" />
            <Stat onHero label="Projects" value={d.totals.projects} icon="briefcase-outline" />
          </StatRow>
        ) : null}
      </Hero>
      {d ? (
        <Rise index={1}>
          <Panel title="Your field hours" sub={`${hoursText(Number(d.totals.flightHours) + Number(d.totals.surveyHours))} in all`}
                 right={d.licence.daysLeft !== null ? (
                   <Ring share={Math.min(1, Math.max(0, d.licence.daysLeft) / 365)} size={58} stroke={6} color={p.tones[lTone].solid}
                         label={`${lText}: ${d.licence.daysLeft} days left`}>
                     <Text style={[styles.tileNum, { color: p.text }]}>{Math.max(0, d.licence.daysLeft)}</Text>
                   </Ring>
                 ) : undefined}>
            <Bars data={personBars(d, me!.today)} colors={[p.chart[0], p.chart[1]]} unit=" h"
                  summary="Your flight and survey hours per month for the last 12 months." />
            <View style={styles.legend}>
              <Key color={p.chart[0]} label="Flying" />
              <Key color={p.chart[1]} label="Surveying" />
              {d.licence.daysLeft !== null ? <Chip tone={lTone}>{`${lText} · ${d.licence.daysLeft} days`}</Chip> : null}
            </View>
          </Panel>
        </Rise>
      ) : null}
      {d?.equipmentOut.length ? (
        <Rise index={2}>
          <Panel title="Equipment with you">
            {d.equipmentOut.map((x) => (
              <Row key={x.deploymentId} title={x.project ?? 'Project'} detail={`${plural(x.count, 'item')} since ${dateText(x.since)} · ${x.tags.join(', ')}`}
                   leading={<IconDot name="bag-personal-outline" tone="info" />}
                   onPress={() => router.push({ pathname: '/deployment/[id]/return', params: { id: x.deploymentId } })} />
            ))}
          </Panel>
        </Rise>
      ) : null}
      <Projects admin={false} />
    </Screen>
  );
}

function Key({ color, label }: { color: string; label: string }) {
  const p = usePalette();
  return (
    <View style={styles.key}>
      <View style={[styles.keyDot, { backgroundColor: color }]} />
      <Text style={{ color: p.muted, fontSize: type.caption }}>{label}</Text>
    </View>
  );
}

const styles = StyleSheet.create({
  key: { flexDirection: 'row', alignItems: 'center', gap: 6 },
  keyDot: { width: 10, height: 10, borderRadius: 5 },
  h2: { fontSize: type.headline + 2, fontWeight: '800', marginBottom: space.md, letterSpacing: -0.3 },
  tiles: { flexDirection: 'row', flexWrap: 'wrap', gap: space.sm, marginTop: space.lg },
  tile: { flexGrow: 1, flexBasis: '22%', alignItems: 'center', borderRadius: 14, paddingVertical: space.md, gap: 4 },
  tileNum: { fontSize: type.body, fontWeight: '800' },
  tileLabel: { fontSize: type.caption, fontWeight: '700' },
  tileSub: { fontSize: type.micro },
  legend: { flexDirection: 'row', flexWrap: 'wrap', gap: space.sm, marginTop: space.md },
});
