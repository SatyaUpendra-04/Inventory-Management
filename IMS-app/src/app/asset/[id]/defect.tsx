import { router, useLocalSearchParams } from 'expo-router';
import { useState } from 'react';

import { api } from '../../../lib/api';
import { QUEUED, useAction } from '../../../lib/useAction';
import { Body, Button, CheckRow, Field, Notice, Screen, Title } from '../../../ui/components';
import { SavedOffline } from '../../../ui/outbox';

export default function ReportDefect() {
  const { id, tag } = useLocalSearchParams<{ id: string; tag?: string }>();
  const [description, setDescription] = useState('');
  const [unsafe, setUnsafe] = useState(false);
  const action = useAction(api.reportDefect, {
    action: 'reportDefect', label: () => `Defect on ${tag ?? 'an item'}`,
  });
  const [queued, setQueued] = useState(false);
  const [done, setDone] = useState<string | null>(null);

  const submit = async () => {
    const result = await action.run({ assetId: id, description: description.trim(), unsafe });
    if (result === QUEUED) setQueued(true);
    else if (result) setDone(result.number);
  };

  if (queued) return <SavedOffline what="The defect report" />;
  if (done) {
    return (
      <Screen>
        <Notice tone="success" title={`Reported as ${done}`} lines={[unsafe ? 'The item is grounded until it is fixed and signed off.' : 'An administrator will assess it.']} />
        <Button title="Done" onPress={() => router.back()} />
      </Screen>
    );
  }
  return (
    <Screen>
      <Title sub={tag ?? undefined}>Report a defect</Title>
      <Field label="What is wrong?" placeholder="e.g. Arm 3 creaks under load" value={description}
             onChangeText={setDescription} multiline maxLength={2000} />
      <CheckRow title="Unsafe: ground it now" detail="It will not be able to go out until it is fixed and signed off."
                tone="danger" checked={unsafe} onToggle={() => setUnsafe((u) => !u)} />
      <Body muted small>Defects are seen by administrators on the desktop app straight away.</Body>
      <Notice tone="danger" lines={action.error ? action.error.split('\n') : []} />
      <Button title="Report" variant={unsafe ? 'danger' : 'primary'} busy={action.busy} disabled={!description.trim()}
              onPress={() => void submit()} />
    </Screen>
  );
}
