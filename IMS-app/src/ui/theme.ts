/**
 * Colours, type and spacing. The proportions follow the 60-30-10 rule: a calm neutral
 * canvas (60%), white or raised surfaces for content (30%), and one accent for what can
 * be tapped or is selected (10%). The accent is the app icon's teal and heroes use its
 * graphite, so the status colour on them reads first. Status colours always come with an icon or a word, never colour alone;
 * light and dark are separate, checked palettes, and text meets WCAG AA on both.
 */
import { Platform, useColorScheme, type ViewStyle } from 'react-native';

import type { Tone } from '../lib/format';

export type Palette = {
  scheme: 'light' | 'dark';
  background: string;
  surface: string;
  raised: string;
  sunken: string;
  border: string;
  hairline: string;
  text: string;
  muted: string;
  faint: string;
  accent: string;
  onAccent: string;
  accentSoft: string;
  /** The deep header behind heroes: two stops for a soft vertical gradient. */
  hero: [string, string];
  onHero: string;
  heroMuted: string;
  /** Series colours for charts, in order of use; distinct in hue and lightness. */
  chart: string[];
  tones: Record<Tone, { bg: string; border: string; text: string; solid: string }>;
};

const light: Palette = {
  scheme: 'light',
  background: '#f3f5f9',
  surface: '#ffffff',
  raised: '#ffffff',
  sunken: '#eaeef4',
  border: '#dfe4ec',
  hairline: '#edf0f5',
  text: '#0f172a',
  muted: '#566173',
  faint: '#8a94a6',
  accent: '#0f766e',
  onAccent: '#ffffff',
  accentSoft: '#e0f2ef',
  hero: ['#232826', '#11403a'],
  onHero: '#ffffff',
  heroMuted: '#b5cec7',
  chart: ['#0f766e', '#2563eb', '#d97706', '#7c3aed', '#db2777'],
  tones: {
    success: { bg: '#e7f6ec', border: '#a8d9b8', text: '#17663a', solid: '#22a052' },
    warning: { bg: '#fdf3dc', border: '#efcd7f', text: '#7a5100', solid: '#e5a00d' },
    danger: { bg: '#fdecec', border: '#f1b3b0', text: '#a3241e', solid: '#dc3a32' },
    info: { bg: '#e8f0fe', border: '#aec8f5', text: '#1d4fae', solid: '#2563eb' },
    neutral: { bg: '#eef1f5', border: '#d3d9e2', text: '#475163', solid: '#8a94a6' },
  },
};

const dark: Palette = {
  scheme: 'dark',
  background: '#0a0e15',
  surface: '#131924',
  raised: '#19212e',
  sunken: '#0e131b',
  border: '#263042',
  hairline: '#1c2433',
  text: '#e9eef6',
  muted: '#9aa6b8',
  faint: '#6b778a',
  accent: '#2dd4bf',
  onAccent: '#04201c',
  accentSoft: '#0f2c28',
  hero: ['#1b2120', '#0d2a26'],
  onHero: '#ffffff',
  heroMuted: '#a6c2ba',
  chart: ['#2dd4bf', '#5b9bff', '#fbbf24', '#a78bfa', '#f472b6'],
  tones: {
    success: { bg: '#11281a', border: '#2b5a3a', text: '#7fd99d', solid: '#3fbf6e' },
    warning: { bg: '#2b2210', border: '#5f4a1b', text: '#f3c766', solid: '#f0b429' },
    danger: { bg: '#2f1515', border: '#68302d', text: '#f59a94', solid: '#ef5b52' },
    info: { bg: '#14223a', border: '#2e4a78', text: '#9ec0f7', solid: '#5b9bff' },
    neutral: { bg: '#1d2430', border: '#343d4b', text: '#c3cad5', solid: '#6b778a' },
  },
};

export const space = { xs: 4, sm: 8, md: 12, lg: 16, xl: 24, xxl: 32 } as const;
export const radius = { sm: 8, md: 12, lg: 16, xl: 22, pill: 999 } as const;
export const type = { micro: 11, caption: 13, body: 16, headline: 18, title: 24, display: 30 } as const;
/** Smallest touch target (Material and Apple guidance). */
export const TOUCH = 48;

/** Motion: short and calm, ease-out; nothing longer than a third of a second. */
export const motion = { quick: 140, base: 220, slow: 320, stagger: 45 } as const;

/** A soft lift for cards in light mode; dark mode relies on the surface colour instead. */
export function elevation(p: Palette, level: 1 | 2 = 1): ViewStyle {
  if (p.scheme === 'dark') return {};
  return Platform.select<ViewStyle>({
    android: { elevation: level === 1 ? 1.5 : 4 },
    default: {
      shadowColor: '#0f172a',
      shadowOpacity: level === 1 ? 0.06 : 0.1,
      shadowRadius: level === 1 ? 10 : 18,
      shadowOffset: { width: 0, height: level === 1 ? 3 : 8 },
    },
  }) as ViewStyle;
}

export function usePalette(): Palette {
  return useColorScheme() === 'dark' ? dark : light;
}

export const palettes = { light, dark };
