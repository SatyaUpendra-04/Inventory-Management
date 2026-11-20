/**
 * One person in depth (administrators; anyone may open their own): licence and how long
 * it has left, totals, hours per month, the projects they were on and in what role,
 * equipment with them now, the drones they fly most, recent flights and surveys, and
 * the defects they reported. Phone and email open the dialler or mail app.
 */
import { useQuery } from '@tanstack/react-query';
import { router, Stack, useLocalSearchParams } from 'expo-router';
import { Linking, StyleSheet, Text, View } from 'react-native';

import { useAuth } from '../../auth/AuthProvider';
import { api, toApiError } from '../../lib/api';
import { dateText, hoursText, plural, PROJECT_STATUS } from '../../lib/format';
import { DEFECT_STATE, LICENCE, personBars, shortDate } from '../../lib/history';
import { Hero, IconDot, initialsOf, Panel, Row, Stat, StatRow } from '../../ui/blocks';
import { Bars, Meter, Ring } from '../../ui/charts';
import { Loading, Notice, Screen } from '../../ui/components';
import { Rise } from '../../ui/motion';
import { space, type, usePalette } from '../../ui/theme';

const ROLE = { admin: 'Administrator', pilot: 'Pilot', surveyor: 'Surveyor' } as const;

export default function PersonScreen() {
  const { id } = useLocalSearchParams<{ id: string }>();
  const { me } = useAuth();
  const p = usePalette();
  const query = useQuery({ queryKey: ['person', id], queryFn: () => api.person(id) });
  if (query.isPending) return <Loading />;
  if (query.isError) return <Screen><Notice tone="danger" lines={[toApiError(query.error).message]} /></Screen>;
  const d = query.data;
  const [lTone, lText] = LICENCE[d.licence.state];
  const top = Math.max(...d.drones.map((x) => Number(x.hours)), 0);
  const totalHours = Number(d.totals.flightHours) + Number(d.totals.surveyHours);
  return (
    <Screen refreshing={query.isRefetching} onRefresh={() => void query.refetch()}>
      <Stack.Screen options={{ title: d.name.split(' ')[0] }} />
      <Hero initials={initialsOf(d.name)} eyebrow={`${ROLE[d.role]} · ${d.employeeId}`} title={d.name}
            subtitle={[d.phone, d.email].filter(Boolean).join(' · ')}
            status={!d.active ? { tone: 'neutral', text: 'Account deactivated' }
              : d.licence.state === 'expired' || d.licence.state === 'expiring'
                ? { tone: lTone, text: `${lText}: ${dateText(d.licence.expiresOn)}` } : null}>
        <StatRow>
          <Stat onHero label="Field hours" value={totalHours} decimals={1} icon="clock-outline" />
          <Stat onHero label={d.totals.surveys > d.totals.flights ? 'Surveys' : 'Flights'}
                value={Math.max(d.totals.flights, d.totals.surveys)} icon={d.totals.surveys > d.totals.flights ? 'crosshairs-gps' : 'airplane'} />
          <Stat onHero label="Projects" value={d.totals.projects} icon="briefcase-outline" />
        </StatRow>
      </Hero>

      <View style={styles.contact}>
        {d.phone ? <Row title="Call" detail={d.phone} leading={<IconDot name="phone-outline" tone="success" />}
                        onPress={() => void Linking.openURL(`tel:${d.phone}`)} /> : null}
        <Row title="Email" detail={d.email} leading={<IconDot name="email-outline" />}
             onPress={() => void Linking.openURL(`mailto:${d.email}`)} />
      </View>

      <Rise index={2}>
        <Panel title="Field hours per month" sub={`${hoursText(totalHours)} in all · ${d.totals.images.toLocaleString('en-IN')} images`}
               right={d.licence.daysLeft !== null ? (
                 <Ring share={Math.min(1, Math.max(0, d.licence.daysLeft) / 365)} size={58} stroke={6} color={p.tones[lTone].solid}
                       label={`${lText}: ${d.licence.daysLeft} days left`}>
                   <Text style={[styles.ringNum, { color: p.text }]}>{Math.max(0, d.licence.daysLeft)}</Text>
                 </Ring>
               ) : undefined}>
          <Bars data={personBars(d, me?.today ?? '')} colors={[p.chart[0], p.chart[1]]} unit=" h"
                summary={`${d.name}'s flight and survey hours per month for the last 12 months.`} />
          <View style={styles.keys}>
            <Key color={p.chart[0]} label="Flying" />
            <Key color={p.chart[1]} label="Surveying" />
            {d.licence.daysLeft !== null ? <Text style={{ color: p.muted, fontSize: type.caption }}>{`Licence: ${d.licence.daysLeft} days left`}</Text> : null}
          </View>
        </Panel>
      </Rise>

      {d.equipmentOut.length ? (
        <Panel title="Equipment with them now">
          {d.equipmentOut.map((x) => (
            <Row key={x.deploymentId} title={x.project ?? 'Project'} detail={`${plural(x.count, 'item')} since ${dateText(x.since)} · ${x.tags.join(', ')}`}
                 leading={<IconDot name="bag-personal-outline" tone="info" />} />
          ))}
        </Panel>
      ) : null}

      {d.projects.length ? (
        <Panel title="Projects" sub={plural(d.projects.length, 'project')}>
          {d.projects.map((x) => {
            const [tone, label] = PROJECT_STATUS[x.status];
            return (
              <Row key={x.id} title={`${x.code} · ${x.name}`} label={`${x.code}, ${x.name}`}
                   detail={[x.roles.join(', '), `${shortDate(x.startsOn)}${x.endsOn ? ` – ${shortDate(x.endsOn)}` : ''}`,
                     Number(x.hours) ? hoursText(x.hours) : null].filter(Boolean).join(' · ')}
                   leading={<IconDot name="briefcase-outline" tone={tone} />} trailing={label} trailingTone={tone}
                   onPress={() => router.push({ pathname: '/project/[id]', params: { id: x.id } })} />
            );
          })}
        </Panel>
      ) : null}

      {d.drones.length ? (
        <Panel title="Drones flown">
          {d.drones.map((x, i) => (
            <Meter key={x.id} label={x.tag} value={hoursText(x.hours)} share={top ? Number(x.hours) / top : 0} color={p.chart[i % p.chart.length]} />
          ))}
        </Panel>
      ) : null}

      {d.recent.length ? (
        <Panel title="Recent work">
          {d.recent.map((x, i) => (
            <Row key={`${x.label}-${x.on}-${i}`} title={`${x.label}${x.project ? ` · ${x.project}` : ''}`}
                 detail={[shortDate(x.on), x.equipment, x.mission].filter(Boolean).join(' · ')}
                 leading={<IconDot name={x.kind === 'flight' ? 'airplane' : 'crosshairs-gps'} />} trailing={hoursText(x.hours)}
                 onPress={x.equipmentId ? () => router.push({ pathname: '/asset/[id]', params: { id: x.equipmentId as string } }) : undefined} />
          ))}
        </Panel>
      ) : null}

      {d.defects.length ? (
        <Panel title="Defects reported" sub={plural(d.totals.defectsReported, 'report')}>
          {d.defects.map((x) => (
            <Row key={x.number} title={`${x.number} · ${x.tag}`} detail={`${shortDate(x.foundOn)} · ${x.description}`}
                 leading={<IconDot name="alert-circle-outline" tone={DEFECT_STATE[x.state]?.[0] ?? 'warning'} />}
                 trailing={DEFECT_STATE[x.state]?.[1]} trailingTone={DEFECT_STATE[x.state]?.[0]}
                 onPress={() => router.push({ pathname: '/asset/[id]', params: { id: x.assetId } })} />
          ))}
        </Panel>
      ) : null}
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
  contact: { marginBottom: space.sm },
  ringNum: { fontSize: type.body, fontWeight: '800' },
  keys: { flexDirection: 'row', flexWrap: 'wrap', alignItems: 'center', gap: space.md, marginTop: space.md },
  key: { flexDirection: 'row', alignItems: 'center', gap: 6 },
  keyDot: { width: 10, height: 10, borderRadius: 5 },
});
