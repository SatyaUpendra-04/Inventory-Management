/**
 * Colours and spacing, following the desktop app: one blue accent, quiet neutrals, and
 * status colours that always come with an icon or a word (never colour alone).
 * Light and dark are separate, checked palettes; text meets WCAG AA contrast on both.
 */
import { useColorScheme } from 'react-native';

import type { Tone } from '../lib/format';

export type Palette = {
  background: string;
  surface: string;
  raised: string;
  border: string;
  text: string;
  muted: string;
  accent: string;
  onAccent: string;
  accentSoft: string;
  tones: Record<Tone, { bg: string; border: string; text: string }>;
};

const light: Palette = {
  background: '#f6f7f9',
  surface: '#ffffff',
  raised: '#ffffff',
  border: '#d9dde3',
  text: '#16191d',
  muted: '#5b6470',
  accent: '#2a6fdb',
  onAccent: '#ffffff',
  accentSoft: '#e7effc',
  tones: {
    success: { bg: '#e6f4ea', border: '#a8d5b5', text: '#1d6b35' },
    warning: { bg: '#fdf3dc', border: '#ecc977', text: '#7a5300' },
    danger: { bg: '#fdeaea', border: '#efb0ad', text: '#a52a24' },
    info: { bg: '#e7effc', border: '#a9c4f0', text: '#1f53a8' },
    neutral: { bg: '#eef0f3', border: '#d0d5dc', text: '#4a525d' },
  },
};

const dark: Palette = {
  background: '#0f1114',
  surface: '#171a1e',
  raised: '#1e2227',
  border: '#2c3238',
  text: '#eef1f4',
  muted: '#a3acb7',
  accent: '#5b93f0',
  onAccent: '#0b1220',
  accentSoft: '#1b2a44',
  tones: {
    success: { bg: '#14291b', border: '#2e5a3b', text: '#7fd49a' },
    warning: { bg: '#2c2311', border: '#5e4a1c', text: '#f0c66a' },
    danger: { bg: '#2f1716', border: '#653230', text: '#f39a95' },
    info: { bg: '#162238', border: '#2e4a78', text: '#9ec0f7' },
    neutral: { bg: '#22262b', border: '#363c43', text: '#c3cad2' },
  },
};

export const space = { xs: 4, sm: 8, md: 12, lg: 16, xl: 24, xxl: 32 } as const;
export const radius = { sm: 8, md: 12, lg: 16, pill: 999 } as const;
export const type = { caption: 13, body: 16, headline: 18, title: 22, display: 28 } as const;
/** Smallest touch target (Material and Apple guidance). */
export const TOUCH = 48;

export function usePalette(): Palette {
  return useColorScheme() === 'dark' ? dark : light;
}

export const palettes = { light, dark };
