/**
 * The item passport. At the top, a hero: what it is, one sentence on whether it can be
 * used (and why not), and its headline numbers. Then the next sensible thing to do as a
 * big button (return it, log a flight, check it out ...). Below, four tabs hold every
 * detail the database has, drawn so it reads at a glance:
 *   Overview  next check and battery rings, use per month, where it is, papers, parts
 *   Work      the projects it went on, who used it most, every flight and survey
 *   Care      maintenance due and done, defects, work orders, battery trend, calibration
 *   History   one timeline of everything that happened to it
 * Opened by id, or by a scanned label (id "tag" + ?code=TAG).
 */
import { useQuery } from '@tanstack/react-query';
import { router, Stack, useLocalSearchParams } from 'expo-router';
import { useState } from 'react';
import { StyleSheet, Text, View } from 'react-native';

import { useAuth } from '../../../auth/AuthProvider';
import { api, toApiError } from '../../../lib/api';
import { CUSTODY, dateText, hoursText, plural, SERVICEABILITY, type Tone } from '../../../lib/format';
import {
  DEFECT_STATE, healthTrend, itemStats, shortDate, timelineEntries, usageBars, WORK_ORDER_STATE,
} from '../../../lib/history';
import { ACTION_LABEL, bars, nextActions, type PassportAction } from '../../../lib/passport';
import type { AssetDetail, AssetHistory } from '../../../lib/types';
import { Chip, Hero, IconDot, Panel, Row, SegmentTabs, Stat, StatRow, Timeline } from '../../../ui/blocks';
import { Bars, Meter, Ring, TrendLine } from '../../../ui/charts';
import { Body, Button, Card, Loading, Notice, Screen } from '../../../ui/components';
import { Icon, TILE_ICONS } from '../../../ui/looks';
import { PressScale, Rise } from '../../../ui/motion';
import { radius, space, type, usePalette } from '../../../ui/theme';

type TabKey = 'overview' | 'work' | 'care' | 'history';
const ACTION_ICON = {
  return: 'keyboard-return', flight: 'airplane-takeoff', checkout: 'cart-arrow-right',
  battery: 'battery-heart-variant', defect: 'alert-circle-outline',
} as const;
const METER_LABEL: Record<string, string> = { hours: 'Hours', cycles: 'Cycles', landings: 'Landings' };

export default function AssetScreen() {
  const { id, code } = useLocalSearchParams<{ id: string; code?: string }>();
  const { me } = useAuth();
  const p = usePalette();
  const byLabel = id === 'tag' && !!code;
  const query = useQuery({
    queryKey: ['asset', byLabel ? `tag:${code}` : id],
    queryFn: () => (byLabel ? api.assetByLabel(code as string) : api.assetById(id)),
  });
  const assetId = query.data?.id;
  const history = useQuery({
    queryKey: ['asset-history', assetId],
    queryFn: () => api.assetHistory(assetId as string),
    enabled: !!assetId,
  });
  const [tab, setTab] = useState<TabKey>('overview');
  const [choosing, setChoosing] = useState(false);
  const projects = useQuery({ queryKey: ['my-projects'], queryFn: api.myProjects, enabled: choosing });
  if (query.isPending) return <Loading />;
  if (query.isError) return <Screen><Notice tone="danger" lines={[toApiError(query.error).message]} /></Screen>;
  const a = query.data;
  const h = history.data;
  const [sTone, sLabel] = SERVICEABILITY[a.serviceability];
  const headline = a.headline ?? { tone: sTone, text: sLabel };
  const actions = nextActions(a);
  const open = (projects.data ?? []).filter((x) => x.status === 'planned' || x.status === 'active');
  const today = me?.today ?? new Date().toISOString().slice(0, 10);

  const run = (action: PassportAction) => {
    if (action === 'return' && a.deployment) router.push({ pathname: '/deployment/[id]/return', params: { id: a.deployment.id } });
    else if (action === 'flight' && a.deployment) router.push({ pathname: '/deployment/[id]/flight', params: { id: a.deployment.id, drone: a.id } });
    else if (action === 'checkout') setChoosing(true);
    else if (action === 'battery') router.push({ pathname: '/asset/[id]/battery-check', params: { id: a.id } });
    else if (action === 'defect') router.push({ pathname: '/asset/[id]/defect', params: { id: a.id, tag: a.tag } });
  };
  const checkOutFor = (projectId: string) => {
    setChoosing(false);
    router.push({ pathname: '/project/[id]/checkout', params: { id: projectId, add: a.id, kit: a.kit?.id ?? '' } });
  };
  const careCount = a.maintenance.length + a.defects.length;

  return (
    <Screen refreshing={query.isRefetching || history.isRefetching}
            onRefresh={() => { void query.refetch(); void history.refetch(); }}>
      <Stack.Screen options={{ title: a.tag }} />

      <Hero icon={TILE_ICONS[a.tile ?? 'field']} eyebrow={a.type} title={a.tag}
            subtitle={[[a.make, a.model].filter(Boolean).join(' '), a.serial ? `S/N ${a.serial}` : null].filter(Boolean).join(' · ')}
            status={{ tone: headline.tone as Tone, text: headline.text }}>
        <StatRow>
          {itemStats(a, h).map((s) => (
            <Stat key={s.label} onHero label={s.label} value={s.value} decimals={s.decimals} suffix={s.suffix}
                  icon={s.icon as never} />
          ))}
        </StatRow>
      </Hero>

      {/* what to do next */}
      {actions.length ? (
        <Rise index={1} style={{ marginBottom: space.md }}>
          <Button title={ACTION_LABEL[actions[0]]} onPress={() => run(actions[0])} />
          <View style={styles.more}>
            {actions.slice(1).map((x) => (
              <PressScale key={x} accessibilityRole="button" accessibilityLabel={ACTION_LABEL[x]} onPress={() => run(x)}
                          style={[styles.action, { borderColor: p.border, backgroundColor: p.surface }]}>
                <Icon name={ACTION_ICON[x]} size={18} color={x === 'defect' ? p.tones.danger.text : p.accent} />
                <Text style={[styles.actionText, { color: x === 'defect' ? p.tones.danger.text : p.accent }]}>{ACTION_LABEL[x]}</Text>
              </PressScale>
            ))}
          </View>
        </Rise>
      ) : null}
      {choosing ? (
        <Panel title="Check it out for" sub={a.kit ? `${a.tag} is in ${a.kit.code}: the whole kit goes with it.` : undefined}>
          {projects.isPending ? <Body muted>Loading your projects…</Body> : null}
          {projects.data && open.length === 0 ? <Body muted>You have no open project to check it out for.</Body> : null}
          {open.map((x) => (
            <Row key={x.id} label={`Check out for ${x.code}`} title={x.code} detail={x.name}
                 leading={<IconDot name="briefcase-outline" />} onPress={() => checkOutFor(x.id)} />
          ))}
        </Panel>
      ) : null}

      <Notice tone="danger" title={a.groundingReasons.length > 1 ? 'All the reasons it must not be used' : undefined}
              lines={a.groundingReasons.length > 1 ? a.groundingReasons : []} />

      <SegmentTabs<TabKey> label="Item details" value={tab} onChange={setTab} tabs={[
        { value: 'overview', label: 'Overview' },
        { value: 'work', label: 'Work', count: h ? h.work.length : undefined },
        { value: 'care', label: 'Care', count: careCount || undefined },
        { value: 'history', label: 'History' },
      ]} />

      {history.isError && tab !== 'overview' ? (
        <Notice tone="warning" lines={[`The full history could not be loaded: ${toApiError(history.error).message}`]} />
      ) : null}
      {tab === 'overview' ? <Overview a={a} h={h} today={today} /> : null}
      {tab === 'work' ? (h ? <Work h={h} /> : <Loading />) : null}
      {tab === 'care' ? <Care a={a} h={h} /> : null}
      {tab === 'history' ? (h ? (
        h.timeline.length ? <Panel><Timeline entries={timelineEntries(h) as never} /></Panel>
          : <Body muted>Nothing has happened to it yet.</Body>
      ) : <Loading />) : null}
    </Screen>
  );
}

function Overview({ a, h, today }: { a: AssetDetail; h: AssetHistory | undefined; today: string }) {
  const p = usePalette();
  const meters = bars(a);
  const usage = h ? usageBars(h, today) : null;
  return (
    <>
      {meters.length ? (
        <Rise index={2}>
          <Panel title="How far along">
            <View style={styles.rings}>
              {meters.map((b) => (
                <View key={b.label} style={styles.ringCell}>
                  <Ring share={b.share} color={p.tones[b.tone].solid} label={`${b.label}: ${b.value}`}>
                    <Text style={[styles.ringValue, { color: p.text }]}>{`${Math.round(Math.min(9.99, b.share) * 100)}%`}</Text>
                  </Ring>
                  <Text style={[styles.ringLabel, { color: p.text }]}>{b.label.replace(/^Next: /, '')}</Text>
                  <Text style={[styles.ringSub, { color: p.tones[b.tone].text }]}>{b.value}</Text>
                </View>
              ))}
            </View>
          </Panel>
        </Rise>
      ) : null}

      {usage?.meter ? (
        <Rise index={3}>
          <Panel title={`${METER_LABEL[usage.meter]} per month`}
                 sub={usage.total ? `${usage.meter === 'hours' ? hoursText(usage.total) : plural(usage.total, usage.meter.slice(0, -1))} in the last 12 months`
                   : 'Not used in the last 12 months'}>
            <Bars data={usage.data} colors={[p.chart[0]]} unit={usage.meter === 'hours' ? ' h' : ''}
                  decimals={usage.meter === 'hours' ? 1 : 0}
                  summary={`${METER_LABEL[usage.meter]} per month for the last 12 months, ${usage.total} in all.`} />
          </Panel>
        </Rise>
      ) : null}

      <Rise index={4}>
        <Panel title="Where and what">
          <Fact icon="map-marker-outline" label="Where"
                value={a.deployment ? `Out on ${a.deployment.project ?? 'a project'} since ${dateText(a.deployment.deployedOn)}` : CUSTODY[a.custody]} />
          {a.kit ? <Fact icon="bag-personal-outline" label="Kit" value={`${a.kit.code} · ${a.kit.name}`} /> : null}
          <Fact icon="home-outline" label="Home" value={a.homeSite ?? '—'} />
          {a.meters && Object.keys(a.meters).length ? (
            <Fact icon="speedometer" label="Usage"
                  value={Object.entries(a.meters).map(([m, v]) => `${METER_LABEL[m] ?? m} ${v}`).join(' · ')} />
          ) : null}
          {h?.acquiredOn ? <Fact icon="calendar-check-outline" label="In service since" value={dateText(h.acquiredOn)} /> : null}
          {a.battery ? <Fact icon="battery-clock-outline" label="Last battery check" value={dateText(a.battery.lastCheck)} /> : null}
        </Panel>
      </Rise>
      {a.battery ? <Notice tone="warning" lines={a.battery.warnings} /> : null}

      {h?.papers.length || a.documents.length ? (
        <Panel title="Papers">
          {(h?.papers ?? []).map((d) => (
            <Row key={`${d.kind}-${d.reference}`} title={PAPER[d.kind] ?? d.kind} detail={`${d.reference}${d.issuer ? ` · ${d.issuer}` : ''}`}
                 leading={<IconDot name="file-certificate-outline" tone={d.state === 'expired' ? 'danger' : d.state === 'expiring' ? 'warning' : 'success'} />}
                 trailing={d.validUntil ? `to ${shortDate(d.validUntil)}` : 'No expiry'}
                 trailingTone={d.state === 'expired' ? 'danger' : d.state === 'expiring' ? 'warning' : undefined} />
          ))}
          {a.documents.filter((d) => d.message.includes('missing')).map((d) => (
            <Row key={d.message} title={d.message} leading={<IconDot name="file-alert-outline" tone="danger" />} />
          ))}
        </Panel>
      ) : null}

      {a.fittedParts.length ? (
        <Panel title="Fitted parts" sub="Tap a part to open its own passport.">
          <View style={styles.more}>
            {a.fittedParts.map((f) => (
              <PressScale key={f.id} accessibilityRole="button" accessibilityLabel={`${f.tag}, ${f.type}`}
                          onPress={() => router.push({ pathname: '/asset/[id]', params: { id: f.id } })}
                          style={[styles.part, { borderColor: p.border, backgroundColor: p.sunken }]}>
                <Text style={[styles.actionText, { color: p.text }]}>{f.tag}</Text>
                <Text style={[styles.ringSub, { color: p.muted }]}>{f.type}</Text>
              </PressScale>
            ))}
          </View>
        </Panel>
      ) : null}
    </>
  );
}

const PAPER: Record<string, string> = {
  uin: 'UIN (Digital Sky)', type_certificate: 'Type certificate', insurance: 'Third-party insurance',
  calibration: 'Calibration certificate', other: 'Other paper',
};

function Fact({ icon, label, value }: { icon: string; label: string; value: string }) {
  const p = usePalette();
  return (
    <View accessible accessibilityLabel={`${label}: ${value}`} style={styles.fact}>
      <Icon name={icon as never} size={20} color={p.faint} />
      <View style={{ flex: 1 }}>
        <Text style={[styles.factLabel, { color: p.muted }]}>{label}</Text>
        <Text style={[styles.factValue, { color: p.text }]}>{value}</Text>
      </View>
    </View>
  );
}

function Work({ h }: { h: AssetHistory }) {
  const p = usePalette();
  const top = Math.max(...h.people.map((x) => Number(x.hours)), 0);
  if (!h.projects.length && !h.work.length) return <Body muted>It has not been on a project yet.</Body>;
  return (
    <>
      {h.projects.length ? (
        <Panel title="Projects" sub={`${plural(h.projects.length, 'project')} · ${plural(h.totals.daysOut, 'day')} out in all`}>
          {h.projects.map((x, i) => (
            <Rise key={x.id} index={i}>
              <Row title={`${x.code} · ${x.name}`} label={`${x.code}, ${x.name}`}
                   detail={`${shortDate(x.from)} – ${x.out ? 'now' : shortDate(x.to)} · ${x.site}${x.jobs ? ` · ${plural(x.jobs, 'job')}` : ''}`}
                   leading={<IconDot name={x.out ? 'progress-clock' : 'briefcase-check-outline'} tone={x.out ? 'info' : 'success'} />}
                   trailing={Number(x.hours) ? hoursText(x.hours) : null}
                   onPress={() => router.push({ pathname: '/project/[id]', params: { id: x.id } })} />
            </Rise>
          ))}
        </Panel>
      ) : null}
      {h.people.length ? (
        <Panel title="Who used it most">
          {h.people.map((x, i) => (
            <Meter key={x.name} label={x.name} value={`${hoursText(x.hours)} · ${plural(x.jobs, 'job')}`}
                   share={top ? Number(x.hours) / top : 0} color={p.chart[i % p.chart.length]} />
          ))}
        </Panel>
      ) : null}
      {h.work.length ? (
        <Panel title="Flights and surveys" sub="Newest first">
          {h.work.map((w) => (
            <Row key={w.id} title={`${w.label}${w.project ? ` · ${w.project}` : ''}`}
                 detail={[shortDate(w.on), w.person, w.detail, w.part !== 'Drone' ? `as ${w.part.toLowerCase()}` : null].filter(Boolean).join(' · ')}
                 leading={<IconDot name={w.kind === 'flight' ? 'airplane' : 'crosshairs-gps'} tone={w.void ? 'neutral' : 'info'} />}
                 trailing={w.void ? 'Cancelled' : hoursText(w.hours)} trailingTone={w.void ? 'neutral' : undefined} />
          ))}
        </Panel>
      ) : null}
    </>
  );
}

function Care({ a, h }: { a: AssetDetail; h: AssetHistory | undefined }) {
  const p = usePalette();
  const trend = h ? healthTrend(h) : [];
  const closedDefects = (h?.defects ?? []).filter((d) => !['reported', 'grounded', 'deferred'].includes(d.state));
  const nothing = !a.maintenance.length && !a.defects.length && !h?.workOrders.length && !h?.completions.length
    && !trend.length && !h?.calibrations.length && !h?.firmware.length && !closedDefects.length;
  return (
    <>
      {nothing ? (
        <Card><Body>Nothing to look after right now, and no maintenance on record.</Body></Card>
      ) : null}
      {a.maintenance.length ? (
        <Panel title="Maintenance coming up">
          {a.maintenance.map((m) => {
            const tone: Tone = m.state === 'overdue' ? 'danger' : m.state === 'due' ? 'warning' : 'info';
            return (
              <Row key={m.name} title={m.name} detail={m.summary} leading={<IconDot name="wrench-clock" tone={tone} />}
                   trailing={m.state === 'overdue' ? (m.lifeLimit ? 'Life limit' : 'Overdue') : m.state === 'due' ? 'Due' : 'Soon'}
                   trailingTone={tone} />
            );
          })}
        </Panel>
      ) : null}
      {a.defects.length ? (
        <Panel title="Open defects">
          {a.defects.map((d) => (
            <Row key={d.number} title={`${d.number} · ${shortDate(d.foundOn)}`} detail={d.state === 'deferred'
              ? `${d.description} Limitation: ${d.limitation} (until ${dateText(d.deferredUntil)})` : d.description}
                 leading={<IconDot name="alert-circle-outline" tone={DEFECT_STATE[d.state]?.[0] ?? 'warning'} />}
                 trailing={DEFECT_STATE[d.state]?.[1]} trailingTone={DEFECT_STATE[d.state]?.[0]} />
          ))}
        </Panel>
      ) : null}
      {trend.length >= 2 ? (
        <Panel title="Battery health" sub="From each battery check">
          <TrendLine points={trend} color={p.chart[1]} min={Math.max(0, Math.min(...trend.map((x) => x.value)) - 10)} max={100} unit="%"
                     summary={`Battery health from ${trend[0].value}% to ${trend[trend.length - 1].value}% over ${trend.length} checks.`} />
        </Panel>
      ) : null}
      {h?.workOrders.length ? (
        <Panel title="Work orders">
          {h.workOrders.map((o) => (
            <Row key={o.number} title={`${o.number} · ${o.title}`}
                 detail={[shortDate(o.openedOn), o.workDone, o.parts ? `Parts: ${o.parts}` : null].filter(Boolean).join(' · ')}
                 leading={<IconDot name="clipboard-text-outline" tone={WORK_ORDER_STATE[o.state]?.[0] ?? 'info'} />}
                 trailing={WORK_ORDER_STATE[o.state]?.[1] ?? o.state} trailingTone={WORK_ORDER_STATE[o.state]?.[0]} />
          ))}
        </Panel>
      ) : null}
      {h?.completions.length ? (
        <Panel title="Maintenance done">
          {h.completions.map((c, i) => (
            <Row key={`${c.task}-${i}`} title={c.task} detail={[shortDate(c.on), c.by, c.notes].filter(Boolean).join(' · ')}
                 leading={<IconDot name="check-decagram-outline" tone="success" />} trailing={c.workOrder} />
          ))}
        </Panel>
      ) : null}
      {closedDefects.length ? (
        <Panel title="Past defects">
          {closedDefects.map((d) => (
            <Row key={d.number} title={`${d.number} · ${shortDate(d.foundOn)}`} detail={[d.description, d.note].filter(Boolean).join(' ')}
                 leading={<IconDot name="alert-circle-check-outline" tone="neutral" />}
                 trailing={DEFECT_STATE[d.state]?.[1]} trailingTone={DEFECT_STATE[d.state]?.[0]} />
          ))}
        </Panel>
      ) : null}
      {h?.calibrations.length ? (
        <Panel title="Calibration">
          {h.calibrations.map((c, i) => (
            <Row key={`${c.on}-${i}`} title={`${c.kind === 'calibration' ? 'Calibration' : 'Verification'} · ${c.result}`}
                 detail={[shortDate(c.on), c.horizontalMm !== null ? `H ${c.horizontalMm} mm` : null,
                   c.verticalMm !== null ? `V ${c.verticalMm} mm` : null, c.reference].filter(Boolean).join(' · ')}
                 leading={<IconDot name="crosshairs-gps" tone={c.result === 'fail' ? 'danger' : 'success'} />}
                 trailing={c.validUntil ? `to ${shortDate(c.validUntil)}` : null} />
          ))}
        </Panel>
      ) : null}
      {h?.firmware.length ? (
        <Panel title="Firmware">
          {h.firmware.map((f, i) => (
            <Row key={`${f.version}-${i}`} title={f.version} detail={[shortDate(f.on), f.note].filter(Boolean).join(' · ')}
                 leading={<IconDot name="chip" tone={i === 0 ? 'info' : 'neutral'} />} trailing={i === 0 ? 'Current' : null} />
          ))}
        </Panel>
      ) : null}
      {!h || h.defects.some((d) => d.state !== 'cancelled') ? null : (
        <View style={[styles.hint, { backgroundColor: p.sunken, borderRadius: radius.md }]}>
          <Chip tone="success" icon="check">No defects on record</Chip>
        </View>
      )}
    </>
  );
}

const styles = StyleSheet.create({
  more: { flexDirection: 'row', flexWrap: 'wrap', gap: space.sm, marginTop: space.sm },
  action: { minHeight: 44, flexDirection: 'row', alignItems: 'center', gap: 6, borderWidth: 1, borderRadius: radius.pill, paddingHorizontal: space.md },
  actionText: { fontSize: type.caption, fontWeight: '700' },
  part: { minHeight: 48, justifyContent: 'center', borderWidth: 1, borderRadius: radius.md, paddingHorizontal: space.md, paddingVertical: space.xs },
  rings: { flexDirection: 'row', flexWrap: 'wrap', justifyContent: 'space-around', gap: space.lg },
  ringCell: { alignItems: 'center', gap: 4, minWidth: 100 },
  ringValue: { fontSize: type.headline, fontWeight: '800' },
  ringLabel: { fontSize: type.caption, fontWeight: '700', textAlign: 'center' },
  ringSub: { fontSize: type.caption, fontWeight: '600', textAlign: 'center' },
  fact: { flexDirection: 'row', alignItems: 'center', gap: space.md, paddingVertical: space.sm },
  factLabel: { fontSize: type.micro, fontWeight: '700', letterSpacing: 0.3 },
  factValue: { fontSize: type.body - 1, fontWeight: '600' },
  hint: { padding: space.md, alignItems: 'flex-start' },
});
