import { useQuery } from '@tanstack/react-query';
import { router } from 'expo-router';
import { useMemo, useState } from 'react';
import { View } from 'react-native';

import { useAuth } from '../../auth/AuthProvider';
import { api, toApiError } from '../../lib/api';
import { dateText, plural, PROJECT_STATUS, workLine } from '../../lib/format';
import { Body, Card, Choice, Empty, Loading, Notice, Pill, Screen, Title } from '../../ui/components';
import { space } from '../../ui/theme';

type Filter = 'open' | 'completed' | 'all';

export default function Projects() {
  const { me } = useAuth();
  const [filter, setFilter] = useState<Filter>('open');
  const query = useQuery({ queryKey: ['my-projects'], queryFn: api.myProjects, enabled: !!me });
  const shown = useMemo(() => (query.data ?? []).filter((p) =>
    filter === 'all' || (filter === 'open' ? ['planned', 'active'].includes(p.status) : p.status === 'completed')),
  [query.data, filter]);

  if (!me || query.isPending) return <Loading />;
  const admin = me.role === 'admin';
  return (
    <Screen refreshing={query.isRefetching} onRefresh={() => void query.refetch()}>
      <Title sub={admin ? 'All projects' : 'Projects you are part of'}>{`Hello, ${me.fullName.split(' ')[0]}`}</Title>
      {me.licence?.status === 'expiring' ? (
        <Notice tone="warning" lines={[`Your DGCA certificate expires on ${dateText(me.licence.expiresOn)}.`]} />
      ) : me.licence?.status === 'expired' ? (
        <Notice tone="danger" lines={['Your DGCA certificate has expired: you cannot be the pilot on a check-out.']} />
      ) : null}
      <Choice<Filter>
        label="Show"
        value={filter}
        onChange={setFilter}
        options={[{ value: 'open', label: admin ? 'Open' : 'Assigned' }, { value: 'completed', label: 'Completed' }, { value: 'all', label: 'All' }]}
      />
      {query.isError ? <Notice tone="danger" lines={[toApiError(query.error).message]} /> : null}
      {shown.length === 0 && !query.isError ? (
        <Empty
          title={filter === 'completed' ? 'No completed projects yet' : 'Nothing assigned right now'}
          message="Projects show here when you are the chief pilot or lead surveyor, are in a crew that took equipment out, or are on a log."
        />
      ) : null}
      {shown.map((p) => {
        const [tone, label] = PROJECT_STATUS[p.status];
        const work = workLine(p);
        return (
          <Card key={p.id} label={`${p.code}, ${p.name}`} onPress={() => router.push({ pathname: '/project/[id]', params: { id: p.id } })}>
            <View style={{ flexDirection: 'row', justifyContent: 'space-between', gap: space.sm }}>
              <Body strong>{p.code}</Body>
              <Pill tone={tone}>{label}</Pill>
            </View>
            <Body>{p.name}</Body>
            <Body muted small>{`${p.site} · from ${dateText(p.startsOn)}`}</Body>
            {p.roles.length ? <Body small>{`You: ${p.roles.join(', ')}`}</Body> : null}
            {work ? <Body muted small>{work}</Body> : null}
            {p.openDeployments ? <Body small>{`${plural(p.openDeployments, 'deployment')} out`}</Body> : null}
          </Card>
        );
      })}
    </Screen>
  );
}
