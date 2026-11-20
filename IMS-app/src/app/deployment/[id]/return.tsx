import { useQuery } from '@tanstack/react-query';
import { router, useLocalSearchParams } from 'expo-router';
import { useState } from 'react';

import { api, toApiError } from '../../../lib/api';
import { dateText, wholeNumber } from '../../../lib/format';
import type { ReturnCondition } from '../../../lib/types';
import { useAction } from '../../../lib/useAction';
import { Body, Button, Card, Choice, Field, Loading, Notice, Screen, Section, Title } from '../../../ui/components';
import { DateField } from '../../../ui/DateField';

const CONDITIONS: { value: ReturnCondition; label: string }[] = [
  { value: 'ok', label: 'OK' },
  { value: 'limited', label: 'With a defect' },
  { value: 'grounded', label: 'Damaged' },
];

export default function ReturnScreen() {
  const { id } = useLocalSearchParams<{ id: string }>();
  const query = useQuery({ queryKey: ['deployment', id], queryFn: () => api.deployment(id) });
  const [conditions, setConditions] = useState<Record<string, ReturnCondition>>({});
  const [notes, setNotes] = useState<Record<string, string>>({});
  const [backText, setBackText] = useState('');
  const [storeId, setStoreId] = useState<string | null>(null);
  const [day, setDay] = useState<string | null>(null);
  const action = useAction(api.returnDeployment, {
    action: 'returnDeployment', label: (a) => `Return to store · ${query.data?.project ?? 'project'} · ${a.returnedOn}`,
  });

  if (query.isPending) return <Loading />;
  if (query.isError) return <Screen><Notice tone="danger" lines={[toApiError(query.error).message]} /></Screen>;
  const d = query.data;
  if (!d.canReturn) {
    return <Screen><Notice tone="info" lines={[d.state === 'returned' ? 'This deployment has already been returned.' : 'You cannot return this deployment.']} /></Screen>;
  }
  const back = d.gcpQuantity ? wholeNumber(backText || '0', 0, d.gcpQuantity) : 0;
  const missingNotes = d.items.filter((i) => (conditions[i.id] ?? 'ok') !== 'ok' && !(notes[i.id] ?? '').trim());
  const returnedOn = day ?? d.today;
  const store = storeId ?? d.gcpSiteId ?? d.stores[0]?.id ?? null; // where they went out from, by default

  const submit = async () => {
    if (back === null || missingNotes.length) return;
    const done = await action.run({
      deploymentId: d.id,
      version: d.version,
      lines: d.items.map((i) => ({ assetId: i.id, condition: conditions[i.id] ?? 'ok', note: (notes[i.id] ?? '').trim() })),
      gcpReturned: back,
      returnSiteId: back > 0 ? store : null,
      returnedOn,
    });
    if (done) router.back();
  };

  return (
    <Screen>
      <Title sub={`${d.project} · out since ${dateText(d.deployedOn)}`}>Return equipment</Title>
      <DateField label="Returned on" value={returnedOn} min={d.deployedOn} max={d.today} onChange={setDay} />
      <Section title="How did each item come back?">
        {d.items.map((i) => {
          const condition = conditions[i.id] ?? 'ok';
          return (
            <Card key={i.id}>
              <Body strong>{`${i.tag} · ${i.type}`}</Body>
              <Choice<ReturnCondition> label={`Condition of ${i.tag}`} value={condition} options={CONDITIONS}
                                       onChange={(v) => setConditions((c) => ({ ...c, [i.id]: v }))} />
              {condition !== 'ok' ? (
                <Field label="Describe the defect or damage" value={notes[i.id] ?? ''} multiline maxLength={1000}
                       onChangeText={(t) => setNotes((n) => ({ ...n, [i.id]: t }))}
                       error={(notes[i.id] ?? '').trim() ? null : 'Required, so the person fixing it knows what to look for.'} />
              ) : null}
            </Card>
          );
        })}
      </Section>
      {d.gcpQuantity ? (
        <Section title="GCP banners">
          <Body muted>{`${d.gcpQuantity} went out.`}</Body>
          <Field label="Brought back" keyboardType="number-pad" value={backText} onChangeText={setBackText} maxLength={5}
                 error={back === null ? `A whole number from 0 to ${d.gcpQuantity}.` : null}
                 hint={back !== null ? `${d.gcpQuantity - back} used or left on site.` : undefined} />
          {back ? (
            <Choice label="Returned to" value={store ?? ''} onChange={setStoreId}
                    options={d.stores.map((s) => ({ value: s.id, label: s.label.split(' · ')[0] }))} />
          ) : null}
        </Section>
      ) : null}
      <Notice tone="warning" lines={['A return can only make an item’s status worse, never better. Be honest about condition.']} />
      <Notice tone="danger" lines={action.error ? action.error.split('\n') : []} />
      <Button title="Return everything" busy={action.busy} disabled={back === null || missingNotes.length > 0}
              onPress={() => void submit()} />
    </Screen>
  );
}
