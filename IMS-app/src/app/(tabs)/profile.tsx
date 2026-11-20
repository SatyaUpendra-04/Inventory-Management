import { router } from 'expo-router';
import { useState } from 'react';

import { useAuth } from '../../auth/AuthProvider';
import { ApiError } from '../../lib/api';
import { dateText } from '../../lib/format';
import { passwordProblems } from '../../lib/password';
import { Avatar, IconDot, Row } from '../../ui/blocks';
import { OutboxList } from '../../ui/outbox';
import { Body, Button, Card, Field, Notice, Pill, Screen, Section } from '../../ui/components';

const ROLE = { admin: 'Administrator', pilot: 'Pilot', surveyor: 'Surveyor' } as const;

export default function Profile() {
  const { me, signOut, changePassword } = useAuth();
  const [current, setCurrent] = useState('');
  const [next, setNext] = useState('');
  const [repeat, setRepeat] = useState('');
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<{ tone: 'success' | 'danger'; text: string } | null>(null);
  if (!me) return null;
  const problems = next ? passwordProblems(next, me.username) : [];

  const save = async () => {
    if (problems.length || next !== repeat || !current) return;
    setBusy(true);
    setMessage(null);
    try {
      await changePassword(current, next);
      setCurrent(''); setNext(''); setRepeat('');
      setMessage({ tone: 'success', text: 'Password changed. Use it next time you sign in.' });
    } catch (e) {
      setMessage({ tone: 'danger', text: e instanceof ApiError ? e.message : 'Could not change the password.' });
    } finally {
      setBusy(false);
    }
  };

  return (
    <Screen>
      <Row leading={<Avatar name={me.fullName} size={52} />} title={me.fullName} detail={`${ROLE[me.role]} · ${me.employeeId}`} />
      <OutboxList />
      <Row title="Your work" detail="Hours per month, projects, recent flights and surveys" leading={<IconDot name="chart-bar" />}
           onPress={() => router.push({ pathname: '/person/[id]', params: { id: me.id } })} />
      <Card>
        <Body muted small>Email</Body>
        <Body>{me.email}</Body>
        <Body muted small>Phone</Body>
        <Body>{me.phone || '—'}</Body>
      </Card>
      {me.licence ? (
        <Section title="DGCA Remote Pilot Certificate">
          <Card>
            <Body>{me.licence.number}</Body>
            <Body muted>{`Valid until ${dateText(me.licence.expiresOn)}`}</Body>
            <Pill tone={me.licence.status === 'valid' ? 'success' : me.licence.status === 'expiring' ? 'warning' : 'danger'}>
              {me.licence.status === 'valid' ? 'Valid' : me.licence.status === 'expiring' ? 'Expiring soon' : 'Expired'}
            </Pill>
          </Card>
        </Section>
      ) : null}
      <Section title="Change password">
        <Field label="Current password" value={current} onChangeText={setCurrent} secureTextEntry autoComplete="current-password" maxLength={128} />
        <Field label="New password" value={next} onChangeText={setNext} secureTextEntry autoComplete="new-password" maxLength={128}
               error={problems.length ? `Still needed: ${problems.join(' ')}` : null}
               hint="12+ characters with capital and small letters, a number and a symbol." />
        <Field label="Repeat new password" value={repeat} onChangeText={setRepeat} secureTextEntry autoComplete="new-password" maxLength={128}
               error={repeat && repeat !== next ? 'The passwords do not match.' : null} />
        <Notice tone={message?.tone ?? 'success'} lines={message ? [message.text] : []} />
        <Button title="Change password" variant="secondary" busy={busy}
                disabled={!current || !next || problems.length > 0 || next !== repeat} onPress={() => void save()} />
      </Section>
      <Section title="This phone">
        <Body muted small>IMS Field locks itself after 5 minutes in the background. Always sign out on a shared phone.</Body>
        <Button title="Sign out" variant="danger" onPress={() => void signOut()} />
      </Section>
    </Screen>
  );
}
