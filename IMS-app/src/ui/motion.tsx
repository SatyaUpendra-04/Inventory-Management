/**
 * Motion that helps rather than decorates: content rises gently into place (staggered
 * a little, so the eye follows the order), buttons give under the finger with a light
 * tick, and numbers count up once. Everything runs on the native driver and respects
 * the phone's "remove animations" setting.
 */
import * as Haptics from 'expo-haptics';
import { type ReactNode, useEffect, useState } from 'react';
import {
  AccessibilityInfo,
  Animated,
  Easing,
  Pressable,
  type PressableProps,
  type StyleProp,
  Text,
  type TextStyle,
  type ViewStyle,
} from 'react-native';

import { motion } from './theme';

// Tests check the end state, so nothing moves under Jest.
export const STILL = process.env.NODE_ENV === 'test';

function useReducedMotion(): boolean {
  const [reduced, setReduced] = useState(STILL);
  useEffect(() => {
    if (STILL) return undefined;
    let alive = true;
    AccessibilityInfo.isReduceMotionEnabled?.().then((r) => { if (alive) setReduced(!!r); }).catch(() => undefined);
    return () => { alive = false; };
  }, []);
  return reduced;
}

/** Fades and lifts its children into place once, after `index` steps of stagger. */
export function Rise({ children, index = 0, style }: { children: ReactNode; index?: number; style?: StyleProp<ViewStyle> }) {
  const reduced = useReducedMotion();
  const value = useState(() => new Animated.Value(0))[0];
  useEffect(() => {
    if (STILL) return undefined;
    const run = Animated.timing(value, {
      toValue: 1, duration: motion.slow, delay: Math.min(index, 10) * motion.stagger,
      easing: Easing.out(Easing.cubic), useNativeDriver: true,
    });
    run.start();
    return () => run.stop();
  }, [value, index]);
  if (reduced) return <Animated.View style={style}>{children}</Animated.View>;
  const translateY = value.interpolate({ inputRange: [0, 1], outputRange: [12, 0] });
  return <Animated.View style={[style, { opacity: value, transform: [{ translateY }] }]}>{children}</Animated.View>;
}

/** A light tick under the finger, for taps that choose or change something. */
export function tick(): void {
  void Haptics.selectionAsync().catch(() => undefined);
}

/** Good news (saved, logged) or a refusal, felt as well as seen. */
export function feel(kind: 'success' | 'warning' | 'error'): void {
  const map = {
    success: Haptics.NotificationFeedbackType.Success,
    warning: Haptics.NotificationFeedbackType.Warning,
    error: Haptics.NotificationFeedbackType.Error,
  } as const;
  void Haptics.notificationAsync(map[kind]).catch(() => undefined);
}

/** A Pressable that gives a little under the finger (scale 0.97) and ticks. */
export function PressScale({ children, style, onPress, haptic = true, ...rest }: Omit<PressableProps, 'style' | 'children'> & {
  children: ReactNode;
  style?: StyleProp<ViewStyle>;
  haptic?: boolean;
}) {
  const scale = useState(() => new Animated.Value(1))[0];
  const to = (v: number) => Animated.spring(scale, { toValue: v, speed: 40, bounciness: 4, useNativeDriver: true }).start();
  return (
    <Pressable
      {...rest}
      onPressIn={(e) => { to(0.97); rest.onPressIn?.(e); }}
      onPressOut={(e) => { to(1); rest.onPressOut?.(e); }}
      onPress={(e) => { if (haptic) tick(); onPress?.(e); }}
    >
      <Animated.View style={[style, { transform: [{ scale }] }]}>{children}</Animated.View>
    </Pressable>
  );
}

/** A number that counts up to its value once (decimals kept as given). */
export function CountUp({ value, decimals = 0, suffix = '', style }: {
  value: number;
  decimals?: number;
  suffix?: string;
  style?: StyleProp<TextStyle>;
}) {
  const reduced = useReducedMotion();
  const [shown, setShown] = useState(0);
  const anim = useState(() => new Animated.Value(0))[0];
  const instant = reduced || !Number.isFinite(value) || value === 0;
  useEffect(() => {
    if (instant) return undefined;
    anim.setValue(0);
    const id = anim.addListener(({ value: v }) => setShown(v * value));
    const run = Animated.timing(anim, { toValue: 1, duration: 700, easing: Easing.out(Easing.cubic), useNativeDriver: false });
    run.start(() => setShown(value));
    return () => { run.stop(); anim.removeListener(id); };
  }, [anim, value, instant]);
  const text = (instant ? value : shown).toLocaleString('en-IN', { minimumFractionDigits: decimals, maximumFractionDigits: decimals });
  return <Text style={style}>{`${text}${suffix}`}</Text>;
}

/** A 0..1 value that eases from 0 to `to` once: for bars and rings growing into place. */
export function useGrow(to: number, delay = 0): Animated.Value {
  const value = useState(() => new Animated.Value(0))[0];
  useEffect(() => {
    if (STILL) {
      value.setValue(to);
      return undefined;
    }
    const run = Animated.timing(value, {
      toValue: to, duration: 650, delay, easing: Easing.out(Easing.cubic), useNativeDriver: false,
    });
    run.start();
    return () => run.stop();
  }, [value, to, delay]);
  return value;
}
