/** Building blocks shared by every screen. */
import { type ReactNode, useState } from 'react';
import {
  ActivityIndicator,
  Pressable,
  RefreshControl,
  ScrollView,
  StyleSheet,
  Text,
  TextInput,
  type TextInputProps,
  View,
} from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';

import type { Tone } from '../lib/format';
import { PressScale } from './motion';
import { elevation, radius, space, TOUCH, type, usePalette } from './theme';

export function Screen({ children, refreshing, onRefresh, scroll = true }: {
  children: ReactNode;
  refreshing?: boolean;
  onRefresh?: () => void;
  scroll?: boolean;
}) {
  const p = usePalette();
  const body = scroll ? (
    <ScrollView
      contentContainerStyle={styles.screen}
      keyboardShouldPersistTaps="handled"
      refreshControl={onRefresh ? <RefreshControl refreshing={!!refreshing} onRefresh={onRefresh} /> : undefined}
    >
      {children}
    </ScrollView>
  ) : (
    <View style={[styles.screen, { flex: 1 }]}>{children}</View>
  );
  return (
    <SafeAreaView edges={['bottom', 'left', 'right']} style={{ flex: 1, backgroundColor: p.background }}>
      {body}
    </SafeAreaView>
  );
}

export function Title({ children, sub }: { children: ReactNode; sub?: string | null }) {
  const p = usePalette();
  return (
    <View style={{ marginBottom: space.md }}>
      <Text accessibilityRole="header" style={[styles.title, { color: p.text }]}>{children}</Text>
      {sub ? <Text style={[styles.body, { color: p.muted }]}>{sub}</Text> : null}
    </View>
  );
}

export function Section({ title, children, action, sub }: { title: string; children: ReactNode; action?: ReactNode; sub?: string }) {
  const p = usePalette();
  return (
    <View style={{ marginTop: space.xl }}>
      <View style={styles.sectionHead}>
        <View style={{ flex: 1 }}>
          <Text accessibilityRole="header" style={[styles.headline, { color: p.text }]}>{title}</Text>
          {sub ? <Text style={[styles.caption, { color: p.muted }]}>{sub}</Text> : null}
        </View>
        {action}
      </View>
      {children}
    </View>
  );
}

export function Card({ children, onPress, label, accent }: { children: ReactNode; onPress?: () => void; label?: string; accent?: string }) {
  const p = usePalette();
  const style = [styles.card, { backgroundColor: p.surface, borderColor: p.hairline }, elevation(p),
                 accent ? { borderLeftWidth: 4, borderLeftColor: accent } : null];
  if (!onPress) return <View style={style}>{children}</View>;
  return (
    <PressScale accessibilityRole="button" accessibilityLabel={label} onPress={onPress} style={style}>
      {children}
    </PressScale>
  );
}

export function Body({ children, muted, strong, small }: { children: ReactNode; muted?: boolean; strong?: boolean; small?: boolean }) {
  const p = usePalette();
  return (
    <Text
      style={[
        small ? styles.caption : styles.body,
        { color: muted ? p.muted : p.text },
        strong && { fontWeight: '600' },
      ]}
    >
      {children}
    </Text>
  );
}

export function Pill({ tone, children }: { tone: Tone; children: string }) {
  const p = usePalette();
  const t = p.tones[tone];
  const mark = { success: '✓', warning: '!', danger: '✕', info: 'i', neutral: '–' }[tone];
  return (
    <View
      accessible
      accessibilityLabel={children}
      style={[styles.pill, { backgroundColor: t.bg, borderColor: t.border }]}
    >
      <Text style={[styles.caption, { color: t.text, fontWeight: '600' }]}>{`${mark}  ${children}`}</Text>
    </View>
  );
}

export function Button({ title, onPress, variant = 'primary', disabled, busy }: {
  title: string;
  onPress: () => void;
  variant?: 'primary' | 'secondary' | 'danger';
  disabled?: boolean;
  busy?: boolean;
}) {
  const p = usePalette();
  const off = disabled || busy;
  const bg = variant === 'primary' ? p.accent : variant === 'danger' ? p.tones.danger.text : p.surface;
  const fg = variant === 'secondary' ? p.text : p.onAccent;
  return (
    <PressScale
      accessibilityRole="button"
      accessibilityLabel={title}
      accessibilityState={{ disabled: !!off, busy: !!busy }}
      disabled={off}
      onPress={onPress}
      style={[
        styles.button,
        { backgroundColor: bg, borderColor: variant === 'secondary' ? p.border : bg, opacity: off ? 0.5 : 1 },
        variant === 'primary' && !off ? elevation(p) : null,
      ]}
    >
      {busy ? <ActivityIndicator color={fg} /> : <Text style={[styles.buttonText, { color: fg }]}>{title}</Text>}
    </PressScale>
  );
}

export function Field({ label, hint, error, ...input }: TextInputProps & { label: string; hint?: string; error?: string | null }) {
  const p = usePalette();
  const [focused, setFocused] = useState(false);
  return (
    <View style={{ marginBottom: space.md }}>
      <Text style={[styles.label, { color: p.text }]}>{label}</Text>
      <TextInput
        accessibilityLabel={label}
        placeholderTextColor={p.muted}
        {...input}
        onFocus={(e) => { setFocused(true); input.onFocus?.(e); }}
        onBlur={(e) => { setFocused(false); input.onBlur?.(e); }}
        style={[
          styles.input,
          { color: p.text, backgroundColor: p.surface, borderColor: error ? p.tones.danger.text : focused ? p.accent : p.border },
          input.multiline && { minHeight: 88, textAlignVertical: 'top' },
        ]}
      />
      {error ? <Text style={[styles.caption, { color: p.tones.danger.text }]}>{error}</Text> : hint ? (
        <Text style={[styles.caption, { color: p.muted }]}>{hint}</Text>
      ) : null}
    </View>
  );
}

/** A message box: problems, warnings or good news, listed one per line. */
export function Notice({ tone, title, lines }: { tone: Tone; title?: string; lines: string[] }) {
  const p = usePalette();
  if (lines.length === 0 && !title) return null;
  const t = p.tones[tone];
  return (
    <View accessibilityLiveRegion="polite" style={[styles.notice, { backgroundColor: t.bg, borderColor: t.border }]}>
      {title ? <Text style={[styles.body, { color: t.text, fontWeight: '600' }]}>{title}</Text> : null}
      {lines.map((line, i) => (
        <Text key={`${i}-${line}`} style={[styles.body, { color: t.text }]}>{lines.length > 1 ? `•  ${line}` : line}</Text>
      ))}
    </View>
  );
}

/** A row that can be ticked; used for choosing equipment, crew and batteries. */
export function CheckRow({ title, detail, checked, onToggle, disabled, tone }: {
  title: string;
  detail?: string;
  checked: boolean;
  onToggle: () => void;
  disabled?: boolean;
  tone?: Tone;
}) {
  const p = usePalette();
  return (
    <Pressable
      accessibilityRole="checkbox"
      accessibilityState={{ checked, disabled: !!disabled }}
      accessibilityLabel={detail ? `${title}, ${detail}` : title}
      disabled={disabled}
      onPress={onToggle}
      style={({ pressed }) => [
        styles.checkRow,
        { borderColor: checked ? p.accent : p.border, backgroundColor: checked ? p.accentSoft : p.surface, opacity: disabled ? 0.5 : pressed ? 0.8 : 1 },
      ]}
    >
      <View style={[styles.box, { borderColor: checked ? p.accent : p.muted, backgroundColor: checked ? p.accent : 'transparent' }]}>
        {checked ? <Text style={{ color: p.onAccent, fontWeight: '700' }}>✓</Text> : null}
      </View>
      <View style={{ flex: 1 }}>
        <Text style={[styles.body, { color: p.text, fontWeight: '600' }]}>{title}</Text>
        {detail ? <Text style={[styles.caption, { color: tone ? p.tones[tone].text : p.muted }]}>{detail}</Text> : null}
      </View>
    </Pressable>
  );
}

/** One choice out of a few (method, condition, filter). */
export function Choice<T extends string>({ options, value, onChange, label }: {
  options: { value: T; label: string }[];
  value: T;
  onChange: (value: T) => void;
  label: string;
}) {
  const p = usePalette();
  return (
    <View accessibilityRole="radiogroup" accessibilityLabel={label} style={[styles.choice, { borderColor: p.border, backgroundColor: p.surface }]}>
      {options.map((o) => {
        const on = o.value === value;
        return (
          <Pressable
            key={o.value}
            accessibilityRole="radio"
            accessibilityState={{ selected: on }}
            onPress={() => onChange(o.value)}
            style={[styles.choiceItem, on && { backgroundColor: p.accent }]}
          >
            <Text style={[styles.caption, { color: on ? p.onAccent : p.text, fontWeight: '600' }]}>{o.label}</Text>
          </Pressable>
        );
      })}
    </View>
  );
}

export function Loading() {
  const p = usePalette();
  return (
    <View style={styles.center}>
      <ActivityIndicator color={p.accent} size="large" />
    </View>
  );
}

export function Empty({ title, message }: { title: string; message: string }) {
  const p = usePalette();
  return (
    <View style={[styles.center, { paddingVertical: space.xxl }]}>
      <Text style={[styles.headline, { color: p.text, textAlign: 'center' }]}>{title}</Text>
      <Text style={[styles.body, { color: p.muted, textAlign: 'center', marginTop: space.sm }]}>{message}</Text>
    </View>
  );
}

const styles = StyleSheet.create({
  screen: { padding: space.lg, paddingBottom: space.xxl },
  title: { fontSize: type.title, fontWeight: '800', letterSpacing: -0.3 },
  headline: { fontSize: type.headline, fontWeight: '700', letterSpacing: -0.2 },
  body: { fontSize: type.body, lineHeight: 22 },
  caption: { fontSize: type.caption, lineHeight: 18 },
  label: { fontSize: type.caption, fontWeight: '600', marginBottom: space.xs },
  sectionHead: { flexDirection: 'row', justifyContent: 'space-between', alignItems: 'center', marginBottom: space.sm },
  card: { borderWidth: 1, borderRadius: radius.lg, padding: space.lg, marginBottom: space.md, gap: space.xs },
  pill: { alignSelf: 'flex-start', borderWidth: 1, borderRadius: radius.pill, paddingHorizontal: space.sm, paddingVertical: 2 },
  button: { minHeight: TOUCH + 4, borderRadius: radius.md, borderWidth: 1, alignItems: 'center', justifyContent: 'center', paddingHorizontal: space.lg, marginTop: space.sm },
  buttonText: { fontSize: type.body, fontWeight: '700', letterSpacing: 0.2 },
  input: { minHeight: TOUCH, borderWidth: 1, borderRadius: radius.sm, paddingHorizontal: space.md, fontSize: type.body },
  notice: { borderWidth: 1, borderRadius: radius.md, padding: space.md, gap: space.xs, marginVertical: space.sm },
  checkRow: { minHeight: TOUCH + 8, flexDirection: 'row', alignItems: 'center', gap: space.md, borderWidth: 1, borderRadius: radius.md, padding: space.md, marginBottom: space.sm },
  box: { width: 24, height: 24, borderRadius: 6, borderWidth: 2, alignItems: 'center', justifyContent: 'center' },
  choice: { flexDirection: 'row', borderWidth: 1, borderRadius: radius.md, padding: 3, marginBottom: space.md },
  choiceItem: { flex: 1, minHeight: TOUCH - 8, alignItems: 'center', justifyContent: 'center', borderRadius: radius.sm },
  center: { flex: 1, alignItems: 'center', justifyContent: 'center', padding: space.xl },
});
