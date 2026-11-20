/**
 * The larger pieces that give screens their shape: the hero header, stat tiles, avatars,
 * chips, section tabs and the timeline. Built on the palette in theme.ts so desktop and
 * phone keep one look (the desktop's banner, tiles and timeline match these).
 */
import { type ComponentProps, type ReactNode, useEffect, useState } from 'react';
import { Animated, Easing, type LayoutChangeEvent, Pressable, StyleSheet, Text, View } from 'react-native';
import Svg, { Defs, LinearGradient, Rect, Stop } from 'react-native-svg';

import type { Tone } from '../lib/format';
import { Icon } from './looks';
import { CountUp, PressScale, Rise, STILL, tick } from './motion';
import { elevation, motion, type Palette, radius, space, type, usePalette } from './theme';

type IconName = ComponentProps<typeof Icon>['name'];

export const TONE_ICON: Record<Tone, IconName> = {
  success: 'check-circle',
  warning: 'alert',
  danger: 'close-octagon',
  info: 'information',
  neutral: 'minus-circle',
};

/** The deep header at the top of a detail screen: who or what, and its state. */
export function Hero({ icon, initials, eyebrow, title, subtitle, status, children }: {
  icon?: IconName;
  initials?: string;
  eyebrow?: string;
  title: string;
  subtitle?: string | null;
  status?: { tone: Tone; text: string } | null;
  children?: ReactNode;
}) {
  const p = usePalette();
  const [size, setSize] = useState({ w: 0, h: 0 });
  const onLayout = (e: LayoutChangeEvent) => setSize({ w: e.nativeEvent.layout.width, h: e.nativeEvent.layout.height });
  const t = status ? p.tones[status.tone] : null;
  return (
    <Rise>
      <View onLayout={onLayout} style={[styles.hero, { backgroundColor: p.hero[0] }, elevation(p, 2)]}>
        {size.w > 0 ? (
          <Svg width={size.w} height={size.h} style={StyleSheet.absoluteFill}>
            <Defs>
              <LinearGradient id="hero" x1="0" y1="0" x2="1" y2="1">
                <Stop offset="0" stopColor={p.hero[0]} />
                <Stop offset="1" stopColor={p.hero[1]} />
              </LinearGradient>
            </Defs>
            <Rect width={size.w} height={size.h} rx={radius.xl} fill="url(#hero)" />
          </Svg>
        ) : null}
        <View style={styles.heroHead}>
          <View style={[styles.heroBadge, { backgroundColor: 'rgba(255,255,255,0.12)' }]}>
            {initials ? (
              <Text style={[styles.initials, { color: p.onHero }]}>{initials}</Text>
            ) : (
              <Icon name={icon ?? 'cube-outline'} size={30} color={p.onHero} />
            )}
          </View>
          <View style={{ flex: 1 }}>
            {eyebrow ? <Text style={[styles.eyebrow, { color: p.heroMuted }]}>{eyebrow}</Text> : null}
            <Text accessibilityRole="header" numberOfLines={2} style={[styles.heroTitle, { color: p.onHero }]}>{title}</Text>
            {subtitle ? <Text numberOfLines={2} style={[styles.heroSub, { color: p.heroMuted }]}>{subtitle}</Text> : null}
          </View>
        </View>
        {status && t ? (
          <View accessible accessibilityRole="summary" style={[styles.heroStatus, { backgroundColor: t.bg, borderColor: t.border }]}>
            <Icon name={TONE_ICON[status.tone]} size={20} color={t.text} />
            <Text style={[styles.heroStatusText, { color: t.text }]}>{status.text}</Text>
          </View>
        ) : null}
        {children}
      </View>
    </Rise>
  );
}

/** A number with a label, for a row of two to four. On a hero, pass `onHero`. */
export function Stat({ value, label, decimals = 0, suffix = '', icon, onHero, tone }: {
  value: number;
  label: string;
  decimals?: number;
  suffix?: string;
  icon?: IconName;
  onHero?: boolean;
  tone?: Tone;
}) {
  const p = usePalette();
  const fg = onHero ? p.onHero : tone ? p.tones[tone].text : p.text;
  const sub = onHero ? p.heroMuted : p.muted;
  return (
    <View accessible accessibilityLabel={`${label}: ${value}${suffix}`}
          style={[styles.stat, onHero ? { backgroundColor: 'rgba(255,255,255,0.08)' } : [{ backgroundColor: p.surface, borderColor: p.hairline, borderWidth: 1 }, elevation(p)]]}>
      {icon ? <Icon name={icon} size={18} color={onHero ? p.heroMuted : tone ? p.tones[tone].solid : p.accent} /> : null}
      <CountUp value={value} decimals={decimals} suffix={suffix} style={[styles.statValue, { color: fg }]} />
      <Text numberOfLines={1} style={[styles.statLabel, { color: sub }]}>{label}</Text>
    </View>
  );
}

export function StatRow({ children }: { children: ReactNode }) {
  return <View style={styles.statRow}>{children}</View>;
}

const AVATAR_HUES = ['#2563eb', '#0d9488', '#d97706', '#7c3aed', '#db2777', '#0891b2'];

export function initialsOf(name: string): string {
  return name.split(/\s+/).filter(Boolean).slice(0, 2).map((w) => w[0]!.toUpperCase()).join('');
}

/** A person's initials on a colour that is always the same for them. */
export function Avatar({ name, size = 44 }: { name: string; size?: number }) {
  const hue = AVATAR_HUES[[...name].reduce((a, c) => a + c.charCodeAt(0), 0) % AVATAR_HUES.length];
  return (
    <View accessibilityElementsHidden importantForAccessibility="no"
          style={{ width: size, height: size, borderRadius: size / 2, backgroundColor: hue, alignItems: 'center', justifyContent: 'center' }}>
      <Text style={{ color: '#ffffff', fontWeight: '800', fontSize: size * 0.38 }}>{initialsOf(name)}</Text>
    </View>
  );
}

/** A small label in a tone: "Expiring", "In the field", "F-03". */
export function Chip({ tone = 'neutral', icon, children }: { tone?: Tone; icon?: IconName; children: string }) {
  const p = usePalette();
  const t = p.tones[tone];
  return (
    <View accessible accessibilityLabel={children} style={[styles.chip, { backgroundColor: t.bg }]}>
      {icon ? <Icon name={icon} size={14} color={t.text} /> : null}
      <Text style={[styles.chipText, { color: t.text }]}>{children}</Text>
    </View>
  );
}

/** Tabs within a screen, with a pill that slides to the chosen one. */
export function SegmentTabs<T extends string>({ tabs, value, onChange, label }: {
  tabs: { value: T; label: string; count?: number }[];
  value: T;
  onChange: (v: T) => void;
  label: string;
}) {
  const p = usePalette();
  const [width, setWidth] = useState(0);
  const index = Math.max(0, tabs.findIndex((t) => t.value === value));
  const x = useState(() => new Animated.Value(0))[0];
  const each = tabs.length ? (width - 6) / tabs.length : 0;
  useEffect(() => {
    if (STILL) {
      x.setValue(index * each);
      return;
    }
    Animated.timing(x, { toValue: index * each, duration: motion.base, easing: Easing.out(Easing.cubic), useNativeDriver: true }).start();
  }, [x, index, each]);
  return (
    <View accessibilityRole="tablist" accessibilityLabel={label} onLayout={(e) => setWidth(e.nativeEvent.layout.width)}
          style={[styles.tabs, { backgroundColor: p.sunken }]}>
      {width > 0 ? (
        <Animated.View style={[styles.tabPill, { width: each, backgroundColor: p.surface, transform: [{ translateX: x }] }, elevation(p)]} />
      ) : null}
      {tabs.map((t) => {
        const on = t.value === value;
        return (
          <Pressable key={t.value} accessibilityRole="tab" accessibilityState={{ selected: on }}
                     accessibilityLabel={t.count !== undefined ? `${t.label}, ${t.count}` : t.label}
                     onPress={() => { if (!on) { tick(); onChange(t.value); } }} style={styles.tab}>
            <Text numberOfLines={1} style={[styles.tabText, { color: on ? p.text : p.muted }]}>
              {t.label}{t.count !== undefined ? <Text style={{ color: on ? p.accent : p.faint }}>{`  ${t.count}`}</Text> : null}
            </Text>
          </Pressable>
        );
      })}
    </View>
  );
}

export type TimelineEntry = { key: string; on: string; title: string; detail?: string; by?: string; tone: Tone; icon: IconName };

/** Events down a line, newest first, each dot in its tone with its icon. */
export function Timeline({ entries }: { entries: TimelineEntry[] }) {
  const p = usePalette();
  return (
    <View>
      {entries.map((e, i) => {
        const t = p.tones[e.tone];
        const last = i === entries.length - 1;
        return (
          <Rise key={e.key} index={i}>
            <View accessible accessibilityLabel={`${e.on}: ${e.title}${e.detail ? `. ${e.detail}` : ''}`} style={styles.tlRow}>
              <View style={styles.tlRail}>
                <View style={[styles.tlDot, { backgroundColor: t.bg, borderColor: t.solid }]}>
                  <Icon name={e.icon} size={14} color={t.text} />
                </View>
                {!last ? <View style={[styles.tlLine, { backgroundColor: p.border }]} /> : null}
              </View>
              <View style={[styles.tlBody, { paddingBottom: last ? 0 : space.lg }]}>
                <Text style={[styles.tlWhen, { color: p.faint }]}>{e.by ? `${e.on} · ${e.by}` : e.on}</Text>
                <Text style={[styles.tlTitle, { color: p.text }]}>{e.title}</Text>
                {e.detail ? <Text style={[styles.tlDetail, { color: p.muted }]}>{e.detail}</Text> : null}
              </View>
            </View>
          </Rise>
        );
      })}
    </View>
  );
}

/** A tappable list row: leading icon or avatar, title, detail, trailing text, chevron. */
export function Row({ leading, title, detail, trailing, trailingTone, onPress, label }: {
  leading?: ReactNode;
  title: string;
  detail?: string | null;
  trailing?: string | null;
  trailingTone?: Tone;
  onPress?: () => void;
  label?: string;
}) {
  const p = usePalette();
  const body = (
    <>
      {leading}
      <View style={{ flex: 1, gap: 2 }}>
        <Text numberOfLines={1} style={[styles.rowTitle, { color: p.text }]}>{title}</Text>
        {detail ? <Text numberOfLines={2} style={[styles.rowDetail, { color: p.muted }]}>{detail}</Text> : null}
      </View>
      {trailing ? <Text style={[styles.rowTrailing, { color: trailingTone ? p.tones[trailingTone].text : p.muted }]}>{trailing}</Text> : null}
      {onPress ? <Icon name="chevron-right" size={20} color={p.faint} /> : null}
    </>
  );
  const style = [styles.row, { backgroundColor: p.surface, borderColor: p.hairline }];
  if (!onPress) return <View accessible accessibilityLabel={label ?? [title, detail, trailing].filter(Boolean).join(', ')} style={style}>{body}</View>;
  return (
    <PressScale accessibilityRole="button" accessibilityLabel={label ?? [title, detail, trailing].filter(Boolean).join(', ')}
                onPress={onPress} style={style}>
      {body}
    </PressScale>
  );
}

/** A round icon in a soft tone, to lead a row. */
export function IconDot({ name, tone = 'info', size = 36 }: { name: IconName; tone?: Tone; size?: number }) {
  const p = usePalette();
  const t = p.tones[tone];
  return (
    <View style={{ width: size, height: size, borderRadius: size / 2, backgroundColor: t.bg, alignItems: 'center', justifyContent: 'center' }}>
      <Icon name={name} size={size * 0.5} color={t.text} />
    </View>
  );
}

/** A white panel holding a chart or a group of rows, with a small title. */
export function Panel({ title, sub, children, right }: { title?: string; sub?: string; children: ReactNode; right?: ReactNode }) {
  const p = usePalette();
  return (
    <View style={[styles.panel, { backgroundColor: p.surface, borderColor: p.hairline }, elevation(p)]}>
      {title ? (
        <View style={styles.panelHead}>
          <View style={{ flex: 1 }}>
            <Text style={[styles.panelTitle, { color: p.text }]}>{title}</Text>
            {sub ? <Text style={[styles.rowDetail, { color: p.muted }]}>{sub}</Text> : null}
          </View>
          {right}
        </View>
      ) : null}
      {children}
    </View>
  );
}

export function toneColor(p: Palette, tone: Tone): string {
  return p.tones[tone].solid;
}

const styles = StyleSheet.create({
  hero: { borderRadius: radius.xl, padding: space.lg, marginBottom: space.lg, gap: space.md, overflow: 'hidden' },
  heroHead: { flexDirection: 'row', alignItems: 'center', gap: space.md },
  heroBadge: { width: 58, height: 58, borderRadius: radius.lg, alignItems: 'center', justifyContent: 'center' },
  initials: { fontSize: 22, fontWeight: '800' },
  eyebrow: { fontSize: type.micro, fontWeight: '700', letterSpacing: 0.8, textTransform: 'uppercase' },
  heroTitle: { fontSize: type.title, fontWeight: '800', letterSpacing: -0.3 },
  heroSub: { fontSize: type.caption, marginTop: 2 },
  heroStatus: { flexDirection: 'row', alignItems: 'center', gap: space.sm, borderWidth: 1, borderRadius: radius.md, paddingHorizontal: space.md, paddingVertical: space.sm + 2 },
  heroStatusText: { flex: 1, fontSize: type.body, fontWeight: '700' },
  stat: { flex: 1, minWidth: 0, borderRadius: radius.md, padding: space.md, gap: 2 },
  statRow: { flexDirection: 'row', gap: space.sm },
  statValue: { fontSize: 22, fontWeight: '800', letterSpacing: -0.4, fontVariant: ['tabular-nums'] },
  statLabel: { fontSize: type.micro, fontWeight: '600' },
  chip: { flexDirection: 'row', alignItems: 'center', gap: 4, alignSelf: 'flex-start', borderRadius: radius.pill, paddingHorizontal: 10, paddingVertical: 3 },
  chipText: { fontSize: type.micro + 1, fontWeight: '700' },
  tabs: { flexDirection: 'row', borderRadius: radius.md, padding: 3, marginBottom: space.lg },
  tabPill: { position: 'absolute', top: 3, bottom: 3, left: 3, borderRadius: radius.sm + 2 },
  tab: { flex: 1, minHeight: 40, alignItems: 'center', justifyContent: 'center', paddingHorizontal: 4 },
  tabText: { fontSize: type.caption, fontWeight: '700' },
  tlRow: { flexDirection: 'row', gap: space.md },
  tlRail: { width: 28, alignItems: 'center' },
  tlDot: { width: 28, height: 28, borderRadius: 14, borderWidth: 1.5, alignItems: 'center', justifyContent: 'center' },
  tlLine: { width: 2, flex: 1, marginTop: 2, borderRadius: 1 },
  tlBody: { flex: 1, gap: 1 },
  tlWhen: { fontSize: type.micro, fontWeight: '600' },
  tlTitle: { fontSize: type.body - 1, fontWeight: '700' },
  tlDetail: { fontSize: type.caption, lineHeight: 18 },
  row: { minHeight: 60, flexDirection: 'row', alignItems: 'center', gap: space.md, borderWidth: 1, borderRadius: radius.md, paddingHorizontal: space.md, paddingVertical: space.sm + 2, marginBottom: space.sm },
  rowTitle: { fontSize: type.body - 1, fontWeight: '700' },
  rowDetail: { fontSize: type.caption, lineHeight: 18 },
  rowTrailing: { fontSize: type.caption, fontWeight: '700' },
  panel: { borderWidth: 1, borderRadius: radius.lg, padding: space.lg, marginBottom: space.md },
  panelHead: { flexDirection: 'row', alignItems: 'center', marginBottom: space.md },
  panelTitle: { fontSize: type.body, fontWeight: '800' },
});
