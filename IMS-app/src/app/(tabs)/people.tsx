/**
 * People (administrators). Two views: everyone (who is in the field now, licences, hours
 * in the last 30 days), and the open projects with who is on each. Tap a person for
 * their page.
 */
import { useQuery } from '@tanstack/react-query';
import { router } from 'expo-router';
import { useMemo, useState } from 'react';
import { StyleSheet, Text, TextInput, View } from 'react-native';

import { api, toApiError } from '../../lib/api';
import { dateText, hoursText, PROJECT_STATUS } from '../../lib/format';
import { LICENCE } from '../../lib/history';
import { Avatar, Chip, Panel, Row, SegmentTabs, Stat, StatRow } from '../../ui/blocks';
import { Empty, Loading, Notice, Screen } from '../../ui/components';
import { Icon } from '../../ui/looks';
import { Rise } from '../../ui/motion';
import { radius, space, type, usePalette } from '../../ui/theme';

const ROLE = { admin: 'Administrator', pilot: 'Pilot', surveyor: 'Surveyor' } as const;

export default function People() {
  const p = usePalette();
  const query = useQuery({ queryKey: ['people'], queryFn: api.people });
  const [view, setView] = useState<'people' | 'projects'>('people');
  const [search, setSearch] = useState('');
  const people = useMemo(() => {
    const q = search.trim().toLowerCase();
    return (query.data?.people ?? []).filter((x) => !q || `${x.name} ${x.employeeId} ${x.role} ${x.projects.join(' ')}`.toLowerCase().includes(q));
  }, [query.data, search]);
  if (query.isPending) return <Loading />;
  if (query.isError) return <Screen><Notice tone="danger" lines={[toApiError(query.error).message]} /></Screen>;
  const d = query.data;
  const open = (id: string) => router.push({ pathname: '/person/[id]', params: { id } });
  return (
    <Screen refreshing={query.isRefetching} onRefresh={() => void query.refetch()}>
      <Rise>
        <StatRow>
          <Stat label="People" value={d.counts.people} icon="account-group-outline" />
          <Stat label="In the field" value={d.counts.inField} icon="map-marker-radius-outline" tone="info" />
          <Stat label="Licence issues" value={d.counts.licenceIssues} icon="card-account-details-outline"
                tone={d.counts.licenceIssues ? 'warning' : 'success'} />
        </StatRow>
      </Rise>
      <View style={{ height: space.lg }} />
      <SegmentTabs label="View" value={view} onChange={setView} tabs={[
        { value: 'people', label: 'Everyone', count: d.people.length },
        { value: 'projects', label: 'By project', count: d.projects.length },
      ]} />
      {view === 'people' ? (
        <>
          <View style={[styles.search, { backgroundColor: p.surface, borderColor: p.border }]}>
            <Icon name="magnify" size={20} color={p.faint} />
            <TextInput accessibilityLabel="Search people" placeholder="Name, ID, role or project" placeholderTextColor={p.faint}
                       value={search} onChangeText={setSearch} style={[styles.searchInput, { color: p.text }]} />
          </View>
          {people.length === 0 ? <Empty title="No one matches" message="Try a name, an employee ID or a project code." /> : null}
          {people.map((x, i) => {
            const [lTone, lText] = LICENCE[x.licence];
            return (
              <Rise key={x.id} index={i}>
                <Row leading={<Avatar name={x.name} />} title={x.name} label={`${x.name}, ${ROLE[x.role]}`}
                     detail={[ROLE[x.role], x.outOn ? `In the field on ${x.outOn}` : x.projects.length ? `On ${x.projects.join(', ')}` : 'Not on a project',
                       x.jobs30 ? `${hoursText(x.hours30)} in 30 days` : x.lastWorked ? `Last worked ${dateText(x.lastWorked)}` : null,
                       !x.active ? 'Deactivated' : null].filter(Boolean).join(' · ')}
                     trailing={x.licence === 'expired' || x.licence === 'expiring' ? lText.replace('Licence ', '') : x.outOn ? 'Field' : null}
                     trailingTone={x.licence === 'expired' || x.licence === 'expiring' ? lTone : 'info'}
                     onPress={() => open(x.id)} />
              </Rise>
            );
          })}
        </>
      ) : (
        <>
          {d.projects.length === 0 ? <Empty title="No open projects" message="Planned and active projects show here with their people." /> : null}
          {d.projects.map((x, i) => {
            const [tone, label] = PROJECT_STATUS[x.status];
            return (
              <Rise key={x.id} index={i}>
                <Panel title={`${x.code} · ${x.name}`} sub={`${x.site} · ${dateText(x.startsOn)}${x.endsOn ? ` – ${dateText(x.endsOn)}` : ''}`}
                       right={<Chip tone={x.out ? 'info' : tone} icon={x.out ? 'map-marker-radius' : undefined}>{x.out ? 'In the field' : label}</Chip>}>
                  {x.people.length === 0 ? <Text style={{ color: p.muted }}>No one assigned yet.</Text> : null}
                  {x.people.map((m) => (
                    <Row key={m.id} leading={<Avatar name={m.name} size={36} />} title={m.name} detail={m.role} onPress={() => open(m.id)} />
                  ))}
                  <Row title="Open the project" leading={<Icon name="briefcase-outline" size={22} color={p.accent} />}
                       onPress={() => router.push({ pathname: '/project/[id]', params: { id: x.id } })} />
                </Panel>
              </Rise>
            );
          })}
        </>
      )}
    </Screen>
  );
}

const styles = StyleSheet.create({
  search: { flexDirection: 'row', alignItems: 'center', gap: space.sm, borderWidth: 1, borderRadius: radius.md, paddingHorizontal: space.md, minHeight: 48, marginBottom: space.md },
  searchInput: { flex: 1, fontSize: type.body, paddingVertical: space.sm },
});
