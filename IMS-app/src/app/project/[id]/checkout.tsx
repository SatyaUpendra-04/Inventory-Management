/**
 * Check equipment out to a project, like a shop and a cart (the desktop's check-out works
 * the same way): pick a category tile, or scan labels, and add kits and items; the cart
 * shows each item with its problem on the item itself and a ready one to swap in, then
 * the crew, GCP banners and one Check out button. The server checks everything again,
 * under lock, when it is pressed.
 */
import { keepPreviousData, useQuery } from '@tanstack/react-query';
import { router, useLocalSearchParams } from 'expo-router';
import { useEffect, useMemo, useState } from 'react';
import { Pressable, ScrollView, StyleSheet, Text, View } from 'react-native';

import { useAuth } from '../../../auth/AuthProvider';
import { api, type CheckoutRequest, toApiError } from '../../../lib/api';
import { allIds, cartRows, shopItems, TILES } from '../../../lib/cart';
import { wholeNumber } from '../../../lib/format';
import type { Tile } from '../../../lib/types';
import { useAction } from '../../../lib/useAction';
import { Body, Button, CheckRow, Choice, Field, Loading, Notice, Screen, Section, Title } from '../../../ui/components';
import { DateField } from '../../../ui/DateField';
import { Icon, ItemRow, KitCardView, TileBar } from '../../../ui/looks';
import { ScanSheet } from '../../../ui/ScanSheet';
import { radius, space, TOUCH, type, usePalette } from '../../../ui/theme';

function useDebounced<T>(value: T, ms: number): T {
  const [v, setV] = useState(value);
  useEffect(() => {
    const t = setTimeout(() => setV(value), ms);
    return () => clearTimeout(t);
  }, [value, ms]);
  return v;
}

const toggle = (list: string[], id: string) => (list.includes(id) ? list.filter((x) => x !== id) : [...list, id]);
const plural = (n: number, one: string, many: string) => `${n} ${n === 1 ? one : many}`;

export default function CheckOut() {
  // add / kit: started from a scanned item's passport (its kit goes whole)
  const { id: projectId, add, kit } = useLocalSearchParams<{ id: string; add?: string; kit?: string }>();
  const { me } = useAuth();
  const p = usePalette();
  const options = useQuery({ queryKey: ['checkout-options', projectId], queryFn: () => api.checkoutOptions(projectId) });
  const [view, setView] = useState<'shop' | 'cart'>('shop');
  const [tile, setTile] = useState<Tile>('kits');
  const [kitIds, setKitIds] = useState<string[]>(kit ? [kit] : []);
  const [assetIds, setAssetIds] = useState<string[]>(add && !kit ? [add] : []);
  const [crewIds, setCrewIds] = useState<string[]>(me ? [me.id] : []);
  const [gcpText, setGcpText] = useState('');
  const [storeId, setStoreId] = useState<string | null>(null);
  const [day, setDay] = useState<string | null>(null);
  const [notes, setNotes] = useState('');
  const [filter, setFilter] = useState('');
  const [scanning, setScanning] = useState(false);
  const [scanNote, setScanNote] = useState<string | null>(null);
  const action = useAction(api.checkOut);

  const today = options.data?.today ?? null;
  const deployedOn = day ?? today ?? '';
  const gcp = gcpText.trim() === '' ? 0 : wholeNumber(gcpText, 0, 10000);
  const request: CheckoutRequest | null = useMemo(() => (gcp === null || !deployedOn ? null : {
    projectId, assetIds, kitIds, crewIds, gcpQuantity: gcp,
    gcpSiteId: gcp > 0 ? storeId : null, deployedOn,
  }), [projectId, assetIds, kitIds, crewIds, gcp, storeId, deployedOn]);
  const debounced = useDebounced(request, 400);
  const check = useQuery({
    queryKey: ['readiness', debounced],
    queryFn: () => api.readiness(debounced as CheckoutRequest),
    enabled: debounced !== null && (debounced.assetIds.length > 0 || debounced.kitIds.length > 0),
    placeholderData: keepPreviousData,
    staleTime: 0,
  });

  if (options.isPending) return <Loading />;
  if (options.isError) return <Screen><Notice tone="danger" lines={[toApiError(options.error).message]} /></Screen>;
  const o = options.data;
  const shop = shopItems(o.equipment);
  const ids = allIds(o.kits, kitIds, assetIds);
  const fresh = !!check.data && debounced === request;
  const verdict = check.data ?? { blockers: [], warnings: [], ready: false };
  const { rows, otherBlockers, otherWarnings } = cartRows(ids, o.equipment, o.kits, kitIds, verdict.blockers, verdict.warnings);
  const problems = rows.filter((r) => r.tone === 'danger').length + otherBlockers.length;
  const counts: Record<Tile, number> = { kits: o.kits.length, drone: 0, battery: 0, gnss: 0, field: 0 };
  for (const e of shop) if (e.tile) counts[e.tile] += 1;
  const needle = filter.trim().toLowerCase();
  const matches = (text: string) => !needle || text.toLowerCase().includes(needle);
  const status = ids.length === 0 ? 'Empty'
    : !fresh ? 'Checking…'
    : problems ? plural(problems, 'problem', 'problems')
    : verdict.ready ? 'Ready' : 'Choose the crew';
  const statusTone = ids.length === 0 || !fresh ? 'neutral' : problems ? 'danger' : verdict.ready ? 'success' : 'warning';

  const submit = async () => {
    if (!request) return;
    const done = await action.run({ ...request, notes });
    if (done) router.replace({ pathname: '/project/[id]', params: { id: projectId } });
  };

  // ------------------------------------------------------------------ the shop
  if (view === 'shop') {
    return (
      <Screen scroll={false}>
        <ScrollView style={{ flex: 1 }} contentContainerStyle={{ paddingBottom: space.lg }} keyboardShouldPersistTaps="handled">
          <Title sub="Add kits and items; everything is checked in the cart.">Check out</Title>
          <TileBar tiles={TILES.map((t) => ({ ...t, count: counts[t.key] }))} value={tile} onChange={setTile} />
          <View style={styles.searchRow}>
            <View style={{ flex: 1 }}>
              <Field label="Find" placeholder="Tag, kind or make" value={filter} onChangeText={setFilter} autoCapitalize="characters" maxLength={40} />
            </View>
            <Pressable
              accessibilityRole="button"
              accessibilityLabel="Scan labels to add"
              onPress={() => { setScanNote(null); setScanning(true); }}
              style={({ pressed }) => [styles.scan, { borderColor: p.accent, backgroundColor: p.accentSoft }, pressed && { opacity: 0.7 }]}
            >
              <Icon name="qrcode-scan" color={p.accent} size={24} />
            </Pressable>
          </View>
          <Notice tone="info" lines={scanNote ? [scanNote] : []} />
          {tile === 'kits'
            ? o.kits.filter((k) => matches(`${k.code} ${k.name} ${(k.members ?? []).join(' ')}`)).map((k) => (
                <KitCardView key={k.id} kit={k} added={kitIds.includes(k.id)} onToggle={() => setKitIds((l) => toggle(l, k.id))} />
              ))
            : shop.filter((e) => e.tile === tile && matches(`${e.tag} ${e.type} ${e.make ?? ''} ${e.model ?? ''} ${e.serial ?? ''}`)).map((e) => {
                const added = assetIds.includes(e.id);
                return (
                  <ItemRow key={e.id} item={e} selected={added} action={added ? 'Added' : 'Add'}
                           onAction={() => setAssetIds((l) => toggle(l, e.id))} />
                );
              })}
          {tile === 'kits' && o.kits.length === 0 ? <Body muted>No kits set up yet.</Body> : null}
          {tile !== 'kits' && counts[tile] === 0 ? <Body muted>Nothing of this kind is free in store.</Body> : null}
        </ScrollView>

        <Pressable
          accessibilityRole="button"
          accessibilityLabel={`Open the cart: ${plural(ids.length, 'item', 'items')}, ${status}`}
          onPress={() => setView('cart')}
          style={({ pressed }) => [styles.cartBar, { backgroundColor: p.accent }, pressed && { opacity: 0.85 }]}
        >
          <Icon name="cart-outline" color={p.onAccent} size={24} />
          <Text style={[styles.cartBarText, { color: p.onAccent }]}>{`Cart · ${plural(ids.length, 'item', 'items')}`}</Text>
          <View style={[styles.cartBarStatus, { backgroundColor: p.tones[statusTone].bg }]}>
            <Text style={[styles.cartBarStatusText, { color: p.tones[statusTone].text }]}>{status}</Text>
          </View>
          <Icon name="chevron-right" color={p.onAccent} size={24} />
        </Pressable>

        <ScanSheet
          visible={scanning}
          hint="Scan each label to add it"
          onClose={() => setScanning(false)}
          onTag={(tag) => {
            const item = o.equipment.find((e) => e.tag === tag);
            const kit = item?.kitId ? o.kits.find((k) => k.id === item.kitId) : undefined;
            if (!item) setScanNote(`${tag} cannot go out (not in store, or retired).`);
            else if (kit) {
              setKitIds((l) => (l.includes(kit.id) ? l : [...l, kit.id]));
              setScanNote(`${tag} is in ${kit.code}: added the whole kit.`);
            } else if (item.isComponent) setScanNote(`${tag} is fitted to a drone: it goes with the drone.`);
            else {
              setAssetIds((l) => (l.includes(item.id) ? l : [...l, item.id]));
              setScanNote(`Added ${tag}.`);
            }
          }}
        />
      </Screen>
    );
  }

  // ------------------------------------------------------------------ the cart
  const groups: { key: string; title: string; kitId: string | null; rows: typeof rows }[] = [];
  for (const r of rows) {
    const key = r.kitId ?? '';
    let g = groups.find((x) => x.key === key);
    if (!g) groups.push((g = { key, title: r.kitCode ?? 'Single items', kitId: r.kitId ?? null, rows: [] }));
    g.rows.push(r);
  }
  groups.sort((a, b) => (a.kitId ? 0 : 1) - (b.kitId ? 0 : 1));

  return (
    <Screen>
      <Pressable accessibilityRole="button" onPress={() => setView('shop')} style={styles.back} hitSlop={8}>
        <Icon name="chevron-left" color={p.accent} size={22} />
        <Text style={[styles.backText, { color: p.accent }]}>Add more</Text>
      </Pressable>
      <Title sub={plural(ids.length, 'item', 'items')}>Cart</Title>
      {ids.length === 0 ? <Body muted>Nothing yet. Add a kit, or pick items by category.</Body> : null}
      {groups.map((g) => (
        <View key={g.key} style={{ marginBottom: space.sm }}>
          <View style={styles.groupHead}>
            <Text style={[styles.groupTitle, { color: p.muted }]}>{g.title}</Text>
            {g.kitId ? (
              <Pressable accessibilityRole="button" accessibilityLabel={`Remove ${g.title}`} hitSlop={8}
                         onPress={() => setKitIds((l) => l.filter((k) => k !== g.kitId))}>
                <Text style={[styles.groupAction, { color: p.accent }]}>Remove kit</Text>
              </Pressable>
            ) : null}
          </View>
          {g.rows.map((r) => (
            <ItemRow
              key={r.id}
              item={r}
              prominent={!!r.swap && !r.kitId}
              action={r.swap && !r.kitId ? `Swap for ${r.swap.tag}` : r.kitId ? undefined : 'Remove'}
              onAction={() => {
                const swap = r.swap;
                if (swap && !r.kitId) setAssetIds((l) => l.map((x) => (x === r.id ? swap.id : x)));
                else setAssetIds((l) => l.filter((x) => x !== r.id));
              }}
            />
          ))}
        </View>
      ))}

      <DateField label="Going out on" value={deployedOn} max={today ?? undefined} onChange={setDay} />

      <Section title="Crew">
        {o.crew.map((c) => (
          <CheckRow key={c.id} title={c.name}
                    detail={c.role === 'pilot' ? (c.licenceValid ? 'Pilot · certificate valid' : 'Pilot · certificate expired') : c.role === 'admin' ? 'Administrator' : 'Surveyor'}
                    tone={c.role === 'pilot' && !c.licenceValid ? 'danger' : undefined}
                    checked={crewIds.includes(c.id)} onToggle={() => setCrewIds((l) => toggle(l, c.id))} />
        ))}
      </Section>

      {o.canIssueGcp && o.stores.length ? (
        <Section title="GCP banners">
          <Field label="How many" keyboardType="number-pad" value={gcpText} onChangeText={setGcpText} maxLength={5}
                 error={gcp === null ? 'Enter a whole number.' : null} />
          {gcp ? (
            <Choice label="From store" value={storeId ?? ''} onChange={setStoreId}
                    options={o.stores.map((s) => ({ value: s.id, label: `${s.label.split(' · ')[0]} (${s.gcpOnHand ?? 0})` }))} />
          ) : null}
        </Section>
      ) : null}

      <Field label="Notes (optional)" value={notes} onChangeText={setNotes} multiline maxLength={2000} />

      {ids.length && fresh ? (
        <View>
          <Notice tone="danger" title={otherBlockers.length ? 'Still to sort out' : undefined} lines={otherBlockers} />
          <Notice tone="warning" title={otherWarnings.length ? 'Worth a second look' : undefined} lines={otherWarnings} />
          {verdict.ready ? <Notice tone="success" lines={[`Ready: ${plural(ids.length, 'item', 'items')} can go out.`]} /> : null}
        </View>
      ) : null}
      {check.isError ? <Notice tone="danger" lines={[toApiError(check.error).message]} /> : null}
      <Notice tone="danger" lines={action.error ? action.error.split('\n') : []} />
      <Button
        title={problems && fresh ? `Fix ${plural(problems, 'problem', 'problems')} first` : `Check out ${plural(ids.length, 'item', 'items')}`}
        busy={action.busy}
        disabled={!request || ids.length === 0 || !fresh || !verdict.ready}
        onPress={() => void submit()}
      />
    </Screen>
  );
}

const styles = StyleSheet.create({
  searchRow: { flexDirection: 'row', alignItems: 'flex-end', gap: space.sm, marginTop: space.sm },
  scan: { width: TOUCH, height: TOUCH, borderWidth: 1, borderRadius: radius.md, alignItems: 'center', justifyContent: 'center', marginBottom: space.md },
  cartBar: { minHeight: TOUCH + 12, flexDirection: 'row', alignItems: 'center', gap: space.sm, borderRadius: radius.lg, paddingHorizontal: space.lg, marginTop: space.sm },
  cartBarText: { flex: 1, fontSize: type.body, fontWeight: '700' },
  cartBarStatus: { borderRadius: radius.pill, paddingHorizontal: space.sm, paddingVertical: 2 },
  cartBarStatusText: { fontSize: type.caption, fontWeight: '600' },
  back: { flexDirection: 'row', alignItems: 'center', minHeight: 40 },
  backText: { fontSize: type.body, fontWeight: '600' },
  groupHead: { flexDirection: 'row', justifyContent: 'space-between', alignItems: 'center', marginBottom: space.xs },
  groupTitle: { fontSize: type.caption, fontWeight: '700' },
  groupAction: { fontSize: type.caption, fontWeight: '600' },
});
