/**
 * Small, honest charts: bars per month or day, a trend line, a progress ring and a
 * segmented bar. Each says what it shows in words for screen readers, labels values
 * directly instead of using a legend where it can, and grows into place once.
 */
import { useState } from 'react';
import { Animated, type LayoutChangeEvent, StyleSheet, Text, View } from 'react-native';
import Svg, { Circle, Defs, LinearGradient, Path, Stop } from 'react-native-svg';

import { useGrow } from './motion';
import { radius, space, type, usePalette } from './theme';

const AnimatedCircle = Animated.createAnimatedComponent(Circle);
const fmt = (n: number, decimals: number) => (Math.round(n * 10 ** decimals) / 10 ** decimals).toString();

export type BarDatum = { label: string; values: number[]; highlight?: boolean };

/** Vertical bars, stacked when a datum has several values (one colour per series). */
export function Bars({ data, colors, height = 120, unit = '', decimals = 1, summary }: {
  data: BarDatum[];
  colors: string[];
  height?: number;
  unit?: string;
  decimals?: number;
  summary: string;
}) {
  const p = usePalette();
  const totals = data.map((d) => d.values.reduce((a, b) => a + b, 0));
  const max = Math.max(...totals, 0);
  const grow = useGrow(1);
  const peak = totals.indexOf(max);
  return (
    <View accessible accessibilityRole="image" accessibilityLabel={summary}>
      <View style={[styles.barRow, { height }]}>
        {data.map((d, i) => {
          const total = totals[i];
          const share = max > 0 ? total / max : 0;
          const label = (d.highlight || (i === peak && total > 0)) && total > 0 ? `${fmt(total, decimals)}${unit}` : '';
          return (
            <View key={`${d.label}-${i}`} style={styles.barCol}>
              <Text numberOfLines={1} style={[styles.barValue, { color: d.highlight ? p.accent : p.muted }]}>{label}</Text>
              <Animated.View
                style={[styles.barTrack, {
                  height: grow.interpolate({ inputRange: [0, 1], outputRange: [0, Math.max(total > 0 ? 3 : 0, share * (height - 18))] }),
                }]}
              >
                {d.values.map((v, s) => (v > 0 ? (
                  <View key={s} style={{ flex: v, backgroundColor: colors[s % colors.length], opacity: d.highlight || !data.some((x) => x.highlight) ? 1 : 0.55 }} />
                ) : null))}
              </Animated.View>
            </View>
          );
        })}
      </View>
      <View style={[styles.axis, { borderTopColor: p.border }]}>
        {data.map((d, i) => (
          <Text key={`${d.label}-${i}`} numberOfLines={1} style={[styles.axisLabel, { color: d.highlight ? p.text : p.faint, fontWeight: d.highlight ? '700' : '500' }]}>
            {d.label}
          </Text>
        ))}
      </View>
    </View>
  );
}

/** A trend line with dots and a soft area under it (battery health over time). */
export function TrendLine({ points, color, min = 0, max = 100, unit = '', height = 130, summary }: {
  points: { label: string; value: number }[];
  color: string;
  min?: number;
  max?: number;
  unit?: string;
  height?: number;
  summary: string;
}) {
  const p = usePalette();
  const [width, setWidth] = useState(0);
  const onLayout = (e: LayoutChangeEvent) => setWidth(e.nativeEvent.layout.width);
  const pad = 14;
  const x = (i: number) => (points.length <= 1 ? width / 2 : pad + (i * (width - pad * 2)) / (points.length - 1));
  const y = (v: number) => pad + (1 - (v - min) / Math.max(1, max - min)) * (height - pad * 2);
  const line = points.map((pt, i) => `${i ? 'L' : 'M'}${x(i).toFixed(1)},${y(pt.value).toFixed(1)}`).join(' ');
  const area = points.length ? `${line} L${x(points.length - 1).toFixed(1)},${height} L${x(0).toFixed(1)},${height} Z` : '';
  const last = points[points.length - 1];
  return (
    <View accessible accessibilityRole="image" accessibilityLabel={summary} onLayout={onLayout}>
      {width > 0 && points.length ? (
        <Svg width={width} height={height}>
          <Defs>
            <LinearGradient id="area" x1="0" y1="0" x2="0" y2="1">
              <Stop offset="0" stopColor={color} stopOpacity={0.25} />
              <Stop offset="1" stopColor={color} stopOpacity={0} />
            </LinearGradient>
          </Defs>
          <Path d={area} fill="url(#area)" />
          <Path d={line} stroke={color} strokeWidth={2.5} fill="none" strokeLinejoin="round" strokeLinecap="round" />
          {points.map((pt, i) => (
            <Circle key={`${pt.label}-${i}`} cx={x(i)} cy={y(pt.value)} r={i === points.length - 1 ? 5 : 3.5}
                    fill={i === points.length - 1 ? color : p.surface} stroke={color} strokeWidth={2} />
          ))}
        </Svg>
      ) : <View style={{ height }} />}
      <View style={styles.trendLabels}>
        <Text style={[styles.axisLabel, { color: p.faint, textAlign: 'left' }]}>{points[0]?.label ?? ''}</Text>
        {last ? <Text style={[styles.trendLast, { color }]}>{`${fmt(last.value, 1)}${unit} · ${last.label}`}</Text> : null}
      </View>
    </View>
  );
}

/** A progress ring with something in the middle (the number, a word). */
export function Ring({ share, size = 92, stroke = 9, color, children, label }: {
  share: number;
  size?: number;
  stroke?: number;
  color: string;
  children?: React.ReactNode;
  label: string;
}) {
  const p = usePalette();
  const r = (size - stroke) / 2;
  const c = 2 * Math.PI * r;
  const grow = useGrow(Math.max(0, Math.min(1, share)), 120);
  const offset = grow.interpolate({ inputRange: [0, 1], outputRange: [c, 0] });
  return (
    <View accessible accessibilityRole="progressbar" accessibilityLabel={label}
          accessibilityValue={{ min: 0, max: 100, now: Math.round(Math.max(0, Math.min(1, share)) * 100) }}
          style={{ width: size, height: size, alignItems: 'center', justifyContent: 'center' }}>
      <Svg width={size} height={size} style={StyleSheet.absoluteFill}>
        <Circle cx={size / 2} cy={size / 2} r={r} stroke={p.sunken} strokeWidth={stroke} fill="none" />
        <AnimatedCircle cx={size / 2} cy={size / 2} r={r} stroke={color} strokeWidth={stroke} fill="none"
                        strokeDasharray={`${c} ${c}`} strokeDashoffset={offset} strokeLinecap="round"
                        transform={`rotate(-90 ${size / 2} ${size / 2})`} />
      </Svg>
      {children}
    </View>
  );
}

/** One bar split into labelled parts (the fleet: ready, out, in maintenance, grounded). */
export function Segments({ parts, summary }: {
  parts: { label: string; value: number; color: string }[];
  summary: string;
}) {
  const p = usePalette();
  const total = parts.reduce((a, b) => a + b.value, 0);
  return (
    <View accessible accessibilityRole="image" accessibilityLabel={summary}>
      <View style={[styles.segments, { backgroundColor: p.sunken }]}>
        {total > 0 ? parts.filter((x) => x.value > 0).map((x) => (
          <Grow key={x.label} flex={x.value} color={x.color} />
        )) : null}
      </View>
      <View style={styles.legend}>
        {parts.map((x) => (
          <View key={x.label} style={styles.legendItem}>
            <View style={[styles.dot, { backgroundColor: x.color }]} />
            <Text style={[styles.legendText, { color: p.muted }]}>
              <Text style={{ color: p.text, fontWeight: '700' }}>{x.value}</Text>{` ${x.label}`}
            </Text>
          </View>
        ))}
      </View>
    </View>
  );
}

/** One part of the segmented bar, easing open from nothing. */
function Grow({ flex, color }: { flex: number; color: string }) {
  const grow = useGrow(1);
  return <Animated.View style={{ flex: grow.interpolate({ inputRange: [0, 1], outputRange: [0.001, flex] }), backgroundColor: color }} />;
}

/** A thin horizontal meter with its label and value (used in lists: hours per drone). */
export function Meter({ label, value, share, color }: { label: string; value: string; share: number; color: string }) {
  const p = usePalette();
  const grow = useGrow(Math.max(0.02, Math.min(1, share)));
  return (
    <View accessible accessibilityLabel={`${label}: ${value}`} style={{ marginBottom: space.sm }}>
      <View style={styles.meterHead}>
        <Text style={[styles.legendText, { color: p.text, fontWeight: '600' }]}>{label}</Text>
        <Text style={[styles.legendText, { color: p.muted }]}>{value}</Text>
      </View>
      <View style={[styles.meterTrack, { backgroundColor: p.sunken }]}>
        <Animated.View style={[styles.meterFill, { backgroundColor: color, width: grow.interpolate({ inputRange: [0, 1], outputRange: ['0%', '100%'] }) }]} />
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  barRow: { flexDirection: 'row', alignItems: 'flex-end', gap: 6 },
  barCol: { flex: 1, alignItems: 'center', justifyContent: 'flex-end' },
  barValue: { fontSize: type.micro, fontWeight: '700', marginBottom: 3 },
  barTrack: { width: '78%', maxWidth: 26, borderTopLeftRadius: 6, borderTopRightRadius: 6, overflow: 'hidden', flexDirection: 'column-reverse' },
  axis: { flexDirection: 'row', gap: 6, borderTopWidth: StyleSheet.hairlineWidth, paddingTop: 4 },
  axisLabel: { flex: 1, fontSize: type.micro, textAlign: 'center' },
  trendLabels: { flexDirection: 'row', justifyContent: 'space-between', marginTop: 2 },
  trendLast: { fontSize: type.caption, fontWeight: '700' },
  segments: { height: 14, borderRadius: radius.pill, overflow: 'hidden', flexDirection: 'row', gap: 2 },
  legend: { flexDirection: 'row', flexWrap: 'wrap', gap: space.md, marginTop: space.sm },
  legendItem: { flexDirection: 'row', alignItems: 'center', gap: 6 },
  dot: { width: 10, height: 10, borderRadius: 5 },
  legendText: { fontSize: type.caption },
  meterHead: { flexDirection: 'row', justifyContent: 'space-between', marginBottom: 4 },
  meterTrack: { height: 8, borderRadius: 4, overflow: 'hidden' },
  meterFill: { height: '100%', borderRadius: 4 },
});
