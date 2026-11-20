/**
 * How an item and a kit look wherever they are listed, the same as on the desktop
 * (src/ims/ui/qml/components/ItemRow.qml): a status mark, the tag, make and model, and
 * the one thing worth knowing in its tone's colour; category tiles for the shop.
 */
import { MaterialCommunityIcons } from '@expo/vector-icons';
import type { ComponentProps } from 'react';
import { Pressable, ScrollView, StyleSheet, Text, View } from 'react-native';

import type { AssetBrief, KitCard, LookTone, Tile } from '../lib/types';
import { radius, space, TOUCH, type, usePalette } from './theme';

type IconName = ComponentProps<typeof MaterialCommunityIcons>['name'];

export const TILE_ICONS: Record<Tile | 'layers' | 'satellite', IconName> = {
  kits: 'layers-outline',
  layers: 'layers-outline',
  drone: 'quadcopter',
  battery: 'battery-high',
  gnss: 'satellite-variant',
  satellite: 'satellite-variant',
  field: 'toolbox-outline',
};
const MARKS: Record<LookTone, IconName> = {
  success: 'check-circle-outline',
  warning: 'alert-outline',
  danger: 'close-circle-outline',
  neutral: 'minus-circle-outline',
};

export function Icon({ name, size = 20, color }: { name: IconName; size?: number; color: string }) {
  return <MaterialCommunityIcons name={name} size={size} color={color} accessibilityElementsHidden importantForAccessibility="no" />;
}

function useTone(tone: LookTone | undefined) {
  const p = usePalette();
  return p.tones[tone ?? 'neutral'].text;
}

/** One item: mark, tag, make/model, note; an optional action on the right. */
export function ItemRow({ item, action, onAction, prominent, selected }: {
  item: AssetBrief;
  action?: string;
  onAction?: () => void;
  prominent?: boolean;
  selected?: boolean;
}) {
  const p = usePalette();
  const toneColor = useTone(item.tone);
  const model = [item.make, item.model].filter(Boolean).join(' ') || item.type;
  const long = (item.note ?? '').length > 22;
  return (
    <View
      accessible={!onAction}
      accessibilityLabel={`${item.tag}, ${model}, ${item.note ?? ''}`}
      style={[styles.row, { backgroundColor: selected ? p.accentSoft : p.surface, borderColor: selected ? p.accent : p.border }]}
    >
      <Icon name={MARKS[item.tone ?? 'neutral']} color={toneColor} />
      <View style={{ flex: 1 }}>
        <View style={styles.line}>
          <Text style={[styles.tag, { color: p.text }]}>{item.tag}</Text>
          <Text numberOfLines={1} style={[styles.muted, { color: p.muted, flex: 1 }]}>{model}</Text>
          {!long && item.note ? <Text style={[styles.note, { color: toneColor }]}>{item.note}</Text> : null}
        </View>
        {long ? <Text style={[styles.note, { color: toneColor }]}>{item.note}</Text> : null}
      </View>
      {action && onAction ? (
        <Pressable
          accessibilityRole="button"
          accessibilityLabel={`${action} ${item.tag}`}
          onPress={onAction}
          hitSlop={8}
          style={({ pressed }) => [styles.action, {
            borderColor: prominent ? p.accent : p.border,
            backgroundColor: prominent ? p.accentSoft : 'transparent',
          }, pressed && { opacity: 0.6 }]}
        >
          <Text style={[styles.actionText, { color: prominent ? p.accent : p.text }]}>{action}</Text>
        </Pressable>
      ) : null}
    </View>
  );
}

/** A kit in the shop: what it is, its packing state, and Add / Added. */
export function KitCardView({ kit, added, onToggle }: { kit: KitCard; added: boolean; onToggle: () => void }) {
  const p = usePalette();
  const toneColor = useTone(kit.tone);
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityState={{ selected: added }}
      accessibilityLabel={`${kit.code}, ${kit.name}, ${kit.note}. ${added ? 'In the cart' : 'Add to the cart'}`}
      onPress={onToggle}
      style={({ pressed }) => [styles.kit, {
        backgroundColor: added ? p.accentSoft : p.surface, borderColor: added ? p.accent : p.border,
      }, pressed && { opacity: 0.7 }]}
    >
      <Icon name={TILE_ICONS[kit.icon]} size={28} color={p.accent} />
      <View style={{ flex: 1, gap: 2 }}>
        <Text style={[styles.tag, { color: p.text }]}>{`${kit.code} · ${kit.name}`}</Text>
        <Text style={[styles.note, { color: toneColor }]}>{kit.note}</Text>
        <Text numberOfLines={1} style={[styles.muted, { color: p.muted }]}>{kit.summary}</Text>
      </View>
      <Icon name={added ? 'check-circle' : 'plus-circle-outline'} size={26} color={added ? p.accent : p.muted} />
    </Pressable>
  );
}

/** The category tiles across the top of the shop. */
export function TileBar({ tiles, value, onChange }: {
  tiles: { key: Tile; label: string; count: number }[];
  value: Tile;
  onChange: (t: Tile) => void;
}) {
  const p = usePalette();
  return (
    <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{ gap: space.sm, paddingVertical: space.xs }}>
      {tiles.map((t) => {
        const on = t.key === value;
        return (
          <Pressable
            key={t.key}
            accessibilityRole="tab"
            accessibilityState={{ selected: on }}
            accessibilityLabel={`${t.label}, ${t.count}`}
            onPress={() => onChange(t.key)}
            style={[styles.tile, { backgroundColor: on ? p.accent : p.surface, borderColor: on ? p.accent : p.border }]}
          >
            <Icon name={TILE_ICONS[t.key]} size={18} color={on ? p.onAccent : p.text} />
            <Text style={[styles.tileText, { color: on ? p.onAccent : p.text }]}>{t.label}</Text>
            <Text style={[styles.muted, { color: on ? p.onAccent : p.muted }]}>{t.count}</Text>
          </Pressable>
        );
      })}
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  row: { minHeight: TOUCH + 8, flexDirection: 'row', alignItems: 'center', gap: space.md, borderWidth: 1, borderRadius: radius.md, paddingHorizontal: space.md, paddingVertical: space.sm, marginBottom: space.sm },
  line: { flexDirection: 'row', alignItems: 'center', gap: space.sm },
  tag: { fontSize: type.body, fontWeight: '600' },
  muted: { fontSize: type.caption },
  note: { fontSize: type.caption, fontWeight: '600' },
  action: { minHeight: 36, justifyContent: 'center', borderWidth: 1, borderRadius: radius.sm, paddingHorizontal: space.md },
  actionText: { fontSize: type.caption, fontWeight: '600' },
  kit: { minHeight: 76, flexDirection: 'row', alignItems: 'center', gap: space.md, borderWidth: 1, borderRadius: radius.lg, padding: space.md, marginBottom: space.sm },
  tile: { minHeight: 40, flexDirection: 'row', alignItems: 'center', gap: 6, borderWidth: 1, borderRadius: radius.pill, paddingHorizontal: space.md },
  tileText: { fontSize: type.caption, fontWeight: '600' },
});
