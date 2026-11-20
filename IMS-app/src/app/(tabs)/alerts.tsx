/**
 * Alerts (administrators): everything reported or wrong, most urgent first. Defects
 * from the field, swollen or damaged batteries, equipment that came back damaged,
 * grounded items, maintenance due, papers, pilot licences and equipment kept out past
 * a project's end. Filter by kind; tap one to open the item, person or project.
 */
import { useQuery } from '@tanstack/react-query';
import { router } from 'expo-router';
import { useMemo, useState } from 'react';
import { ScrollView, StyleSheet, Text, View } from 'react-native';

import { api, toApiError } from '../../lib/api';
import { shortDate } from '../../lib/history';
import type { AlertKind, Alerts } from '../../lib/types';
import { IconDot, Stat, StatRow } from '../../ui/blocks';
import { Empty, Loading, Notice, Screen } from '../../ui/components';
import { Icon } from '../../ui/looks';
import { PressScale, Rise, tick } from '../../ui/motion';
import { elevation, radius, space, type, usePalette } from '../../ui/theme';

type Filter = 'all' | 'reports' | 'equipment' | 'people';
const GROUP: Record<AlertKind, Exclude<Filter, 'all'>> = {
  defect: 'reports', battery: 'reports', return: 'reports',
  grounded: 'equipment', maintenance: 'equipment', papers: 'equipment', overdue: 'equipment',
  licence: 'people',
};
const KIND: Record<AlertKind, { icon: string; label: string }> = {
  defect: { icon: 'alert-circle-outline', label: 'Defect' },
  battery: { icon: 'battery-alert-variant-outline', label: 'Battery check' },
  return: { icon: 'package-variant-closed-remove', label: 'Came back damaged' },
  grounded: { icon: 'airplane-off', label: 'Grounded' },
  maintenance: { icon: 'wrench-clock', label: 'Maintenance' },
  papers: { icon: 'file-alert-outline', label: 'Papers' },
  licence: { icon: 'card-account-details-outline', label: 'Licence' },
  overdue: { icon: 'clock-alert-outline', label: 'Not returned' },
};

export default function AlertsScreen() {
  const p = usePalette();
  const query = useQuery({ queryKey: ['alerts'], queryFn: api.alerts });
  const [filter, setFilter] = useState<Filter>('all');
  const items = useMemo(() => (query.data?.items ?? []).filter((a) => filter === 'all' || GROUP[a.kind] === filter), [query.data, filter]);
  if (query.isPending) return <Loading />;
  if (query.isError) return <Screen><Notice tone="danger" lines={[toApiError(query.error).message]} /></Screen>;
  const d = query.data;
  const count = (f: Filter) => d.items.filter((a) => f === 'all' || GROUP[a.kind] === f).length;
  return (
    <Screen refreshing={query.isRefetching} onRefresh={() => void query.refetch()}>
      <Rise>
        <StatRow>
          <Stat label="Urgent" value={d.counts.danger} icon="close-octagon-outline" tone={d.counts.danger ? 'danger' : 'success'} />
          <Stat label="To watch" value={d.counts.warning} icon="alert-outline" tone={d.counts.warning ? 'warning' : 'success'} />
          <Stat label="For info" value={d.counts.other} icon="information-outline" tone="info" />
        </StatRow>
      </Rise>
      <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={styles.filters}>
        {(['all', 'reports', 'equipment', 'people'] as Filter[]).map((f) => {
          const on = f === filter;
          return (
            <PressScale key={f} accessibilityRole="tab" accessibilityState={{ selected: on }} accessibilityLabel={`${FILTER[f]}, ${count(f)}`}
                        onPress={() => { if (!on) { tick(); setFilter(f); } }} haptic={false}
                        style={[styles.filter, { backgroundColor: on ? p.text : p.surface, borderColor: on ? p.text : p.border }]}>
              <Text style={[styles.filterText, { color: on ? p.background : p.text }]}>{`${FILTER[f]}  ${count(f)}`}</Text>
            </PressScale>
          );
        })}
      </ScrollView>
      {items.length === 0 ? <Empty title="All clear" message="Nothing here needs your attention right now." /> : null}
      {items.map((a, i) => <AlertCard key={`${a.kind}-${a.title}-${i}`} a={a} index={i} />)}
    </Screen>
  );
}

const FILTER: Record<Filter, string> = { all: 'All', reports: 'Reported', equipment: 'Equipment', people: 'People' };

function AlertCard({ a, index }: { a: Alerts['items'][number]; index: number }) {
  const p = usePalette();
  const t = p.tones[a.tone];
  const k = KIND[a.kind];
  const go = a.assetId ? () => router.push({ pathname: '/asset/[id]', params: { id: a.assetId as string } })
    : a.userId ? () => router.push({ pathname: '/person/[id]', params: { id: a.userId as string } })
    : a.projectId ? () => router.push({ pathname: '/project/[id]', params: { id: a.projectId as string } }) : undefined;
  return (
    <Rise index={index}>
      <PressScale accessibilityRole={go ? 'button' : undefined} accessibilityLabel={`${k.label}: ${a.title}. ${a.detail}`}
                  onPress={go} disabled={!go}
                  style={[styles.card, { backgroundColor: p.surface, borderColor: p.hairline, borderLeftColor: t.solid }, elevation(p)]}>
        <IconDot name={k.icon as never} tone={a.tone} size={40} />
        <View style={{ flex: 1, gap: 2 }}>
          <View style={styles.head}>
            <Text style={[styles.kind, { color: t.text }]}>{k.label}</Text>
            <Text style={[styles.when, { color: p.faint }]}>{[a.on ? shortDate(a.on) : null, a.by].filter(Boolean).join(' · ')}</Text>
          </View>
          <Text style={[styles.title, { color: p.text }]}>{a.title}</Text>
          {a.detail ? <Text style={[styles.detail, { color: p.muted }]}>{a.detail}</Text> : null}
        </View>
        {go ? <Icon name="chevron-right" size={20} color={p.faint} /> : null}
      </PressScale>
    </Rise>
  );
}

const styles = StyleSheet.create({
  filters: { gap: space.sm, paddingVertical: space.lg },
  filter: { minHeight: 38, justifyContent: 'center', borderWidth: 1, borderRadius: radius.pill, paddingHorizontal: space.lg },
  filterText: { fontSize: type.caption, fontWeight: '700' },
  card: { flexDirection: 'row', alignItems: 'center', gap: space.md, borderWidth: 1, borderLeftWidth: 4, borderRadius: radius.md, padding: space.md, marginBottom: space.sm },
  head: { flexDirection: 'row', justifyContent: 'space-between', gap: space.sm },
  kind: { fontSize: type.micro, fontWeight: '800', letterSpacing: 0.4, textTransform: 'uppercase' },
  when: { fontSize: type.micro, fontWeight: '600' },
  title: { fontSize: type.body - 1, fontWeight: '700' },
  detail: { fontSize: type.caption, lineHeight: 18 },
});
