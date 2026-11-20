/**
 * A project's flights as the desktop shows them: one block per day (newest first) with
 * the day's total, and the numbered flights in the order flown along a timeline.
 */
import { StyleSheet, Text, View } from 'react-native';

import { flightDays, flightLabel } from '../lib/flights';
import { hoursText } from '../lib/format';
import type { ProjectFlight } from '../lib/types';
import { radius, space, type, usePalette } from './theme';

export function FlightTimeline({ flights }: { flights: ProjectFlight[] }) {
  const p = usePalette();
  return (
    <View>
      {flightDays(flights).map((d) => (
        <View key={d.day} style={{ marginBottom: space.md }}>
          <View style={styles.dayHead}>
            <Text style={[styles.day, { color: p.text }]}>{d.when}</Text>
            <Text style={[styles.small, { color: p.muted }]}>{d.summary}</Text>
          </View>
          {d.flights.map((f, i) => {
            const first = i === 0;
            const last = i === d.flights.length - 1;
            const detail = f.void
              ? `Cancelled: ${f.voidReason}`
              : [f.mission ? f.drone : '', f.pilot, (f.batteries ?? []).join(', ')].filter(Boolean).join(' · ');
            return (
              <View key={f.id} style={styles.row} accessible
                    accessibilityLabel={`${flightLabel(f.flightNo)}, ${f.mission || f.drone}, ${hoursText(f.hours)}${f.void ? ', cancelled' : ''}`}>
                <View style={styles.rail}>
                  {d.flights.length > 1 ? (
                    <View style={[styles.line, { backgroundColor: p.border, top: first ? '50%' : 0, bottom: last ? '50%' : 0 }]} />
                  ) : null}
                  <View style={[styles.badge, {
                    backgroundColor: f.void ? p.tones.neutral.bg : p.accentSoft,
                    borderColor: f.void ? p.tones.neutral.border : p.accent,
                  }]}>
                    <Text style={[styles.badgeText, { color: f.void ? p.muted : p.accent, textDecorationLine: f.void ? 'line-through' : 'none' }]}>
                      {flightLabel(f.flightNo)}
                    </Text>
                  </View>
                </View>
                <View style={{ flex: 1, opacity: f.void ? 0.6 : 1 }}>
                  <View style={styles.titleRow}>
                    <Text numberOfLines={1} style={[styles.title, { color: p.text, flexShrink: 1 }]}>{f.mission || f.drone}</Text>
                    <Text style={[styles.small, { color: p.text, fontVariant: ['tabular-nums'] }]}>
                      {f.tookOffAt && f.landedAt ? `${f.tookOffAt}–${f.landedAt} · ${hoursText(f.hours)}` : hoursText(f.hours)}
                    </Text>
                  </View>
                  <Text numberOfLines={1} style={[styles.small, { color: f.void ? p.tones.danger.text : p.muted }]}>{detail}</Text>
                </View>
              </View>
            );
          })}
        </View>
      ))}
    </View>
  );
}

const styles = StyleSheet.create({
  dayHead: { flexDirection: 'row', alignItems: 'baseline', gap: space.sm, marginBottom: space.xs },
  day: { fontSize: type.body, fontWeight: '700' },
  small: { fontSize: type.caption },
  row: { flexDirection: 'row', alignItems: 'center', gap: space.md, minHeight: 56 },
  rail: { width: 52, alignSelf: 'stretch', alignItems: 'center', justifyContent: 'center' },
  line: { position: 'absolute', width: 2, left: 25 },
  badge: { borderWidth: 1, borderRadius: radius.pill, paddingHorizontal: space.sm, paddingVertical: 3 },
  badgeText: { fontSize: type.caption, fontWeight: '700' },
  titleRow: { flexDirection: 'row', justifyContent: 'space-between', gap: space.sm },
  title: { fontSize: type.body, fontWeight: '600' },
});
