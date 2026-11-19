/**
 * Check equipment out to a project. The live check below the choices runs on the server
 * as things are ticked, so the crew sees every blocker before pressing Check out; the
 * server checks everything again, under lock, when they do.
 */
import { keepPreviousData, useQuery } from '@tanstack/react-query';
import { router, useLocalSearchParams } from 'expo-router';
import { useEffect, useMemo, useState } from 'react';
import { View } from 'react-native';

import { useAuth } from '../../../auth/AuthProvider';
import { api, type CheckoutRequest, toApiError } from '../../../lib/api';
import { CUSTODY, SERVICEABILITY, wholeNumber } from '../../../lib/format';
import { useAction } from '../../../lib/useAction';
import { Body, Button, CheckRow, Choice, Field, Loading, Notice, Screen, Section, Title } from '../../../ui/components';
import { DateField } from '../../../ui/DateField';
import { ScanSheet } from '../../../ui/ScanSheet';

function useDebounced<T>(value: T, ms: number): T {
  const [v, setV] = useState(value);
  useEffect(() => {
    const t = setTimeout(() => setV(value), ms);
    return () => clearTimeout(t);
  }, [value, ms]);
  return v;
}

const toggle = (list: string[], id: string) => (list.includes(id) ? list.filter((x) => x !== id) : [...list, id]);

export default function CheckOut() {
  const { id: projectId } = useLocalSearchParams<{ id: string }>();
  const { me } = useAuth();
  const options = useQuery({ queryKey: ['checkout-options', projectId], queryFn: () => api.checkoutOptions(projectId) });
  const [kitIds, setKitIds] = useState<string[]>([]);
  const [assetIds, setAssetIds] = useState<string[]>([]);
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
  const needle = filter.trim().toLowerCase();
  const equipment = o.equipment.filter((e) => !needle || `${e.tag} ${e.type} ${e.serial ?? ''}`.toLowerCase().includes(needle));
  const chosen = assetIds.length + kitIds.length > 0;
  const fresh = check.data && debounced === request;

  const submit = async () => {
    if (!request) return;
    const done = await action.run({ ...request, notes });
    if (done) router.replace({ pathname: '/project/[id]', params: { id: projectId } });
  };

  return (
    <Screen>
      <Title sub="Tick what is going out and who is going.">Check out</Title>
      <DateField label="Going out on" value={deployedOn} max={today ?? undefined} onChange={setDay} />

      {o.kits.length ? (
        <Section title="Kits (everything in a kit goes)">
          {o.kits.map((k) => (
            <CheckRow key={k.id} title={`${k.code} · ${k.name}`} detail={(k.members ?? []).join(', ')}
                      checked={kitIds.includes(k.id)} onToggle={() => setKitIds((l) => toggle(l, k.id))} />
          ))}
        </Section>
      ) : null}

      <Section title="Equipment">
        <Button title="Scan labels to add" variant="secondary" onPress={() => { setScanNote(null); setScanning(true); }} />
        <Notice tone="info" lines={scanNote ? [scanNote] : []} />
        <Field label="Find" placeholder="Tag, kind or serial" value={filter} onChangeText={setFilter} autoCapitalize="characters" maxLength={40} />
        {equipment.slice(0, 60).map((e) => {
          const [tone, status] = SERVICEABILITY[e.serviceability];
          return (
            <CheckRow key={e.id} title={`${e.tag} · ${e.type}`}
                      detail={`${status} · ${CUSTODY[e.custody]}${e.serial ? ` · ${e.serial}` : ''}`}
                      tone={tone === 'success' ? undefined : tone}
                      checked={assetIds.includes(e.id)} onToggle={() => setAssetIds((l) => toggle(l, e.id))} />
          );
        })}
        {equipment.length > 60 ? <Body muted small>{`${equipment.length - 60} more: type to narrow the list.`}</Body> : null}
      </Section>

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

      {chosen && check.data ? (
        <View>
          <Notice tone="danger" title={check.data.blockers.length ? 'These stop the check-out' : undefined} lines={check.data.blockers} />
          <Notice tone="warning" title={check.data.warnings.length ? 'Worth a second look' : undefined} lines={check.data.warnings} />
          {check.data.ready ? <Notice tone="success" lines={[`Ready: ${check.data.assetIds.length} items can go out.`]} /> : null}
        </View>
      ) : null}
      {check.isError ? <Notice tone="danger" lines={[toApiError(check.error).message]} /> : null}
      <Notice tone="danger" lines={action.error ? action.error.split('\n') : []} />
      <Button title="Check out" busy={action.busy}
              disabled={!request || !chosen || !fresh || !check.data?.ready} onPress={() => void submit()} />

      <ScanSheet
        visible={scanning}
        hint="Scan each label to add it"
        onClose={() => setScanning(false)}
        onTag={(tag) => {
          const item = o.equipment.find((e) => e.tag === tag);
          if (!item) setScanNote(`${tag} cannot go out (not in store, or retired).`);
          else {
            setAssetIds((l) => (l.includes(item.id) ? l : [...l, item.id]));
            setScanNote(`Added ${tag}.`);
          }
        }}
      />
    </Screen>
  );
}
