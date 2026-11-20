/**
 * What the outbox shows: the screen after an action was saved without signal, a banner
 * while something waits to be sent, and the list on the Me tab with Send now / Remove.
 */
import { router } from 'expo-router';
import { StyleSheet, Text, View } from 'react-native';

import { useOutbox } from '../lib/OutboxProvider';
import { IconDot, Panel, Row } from './blocks';
import { Body, Button, Notice, Screen } from './components';
import { Icon } from './looks';
import { PressScale } from './motion';
import { radius, space, type, usePalette } from './theme';

/** Shown instead of the usual "done" when the action waits for a signal. */
export function SavedOffline({ what }: { what: string }) {
  return (
    <Screen>
      <Notice tone="info" title="Saved on this phone"
              lines={[`No signal right now. ${what} is kept on this phone and sent by itself when there is signal again. You can carry on working.`]} />
      <Button title="Done" onPress={() => router.back()} />
    </Screen>
  );
}

/** A slim bar at the top of a screen while actions wait (tap: the list on Me). */
export function OutboxBanner() {
  const outbox = useOutbox();
  const p = usePalette();
  if (!outbox || (!outbox.waiting && !outbox.failed)) return null;
  const tone = outbox.failed ? p.tones.danger : p.tones.info;
  const text = outbox.failed
    ? `${outbox.failed} saved action${outbox.failed === 1 ? '' : 's'} could not be recorded: tap to see why`
    : outbox.sending ? 'Sending saved work…'
    : `${outbox.waiting} action${outbox.waiting === 1 ? '' : 's'} saved on this phone, waiting for signal`;
  return (
    <PressScale accessibilityRole="button" accessibilityLabel={text} onPress={() => router.push('/profile')}
                style={[styles.banner, { backgroundColor: tone.bg, borderColor: tone.border }]}>
      <Icon name={outbox.failed ? 'alert-circle-outline' : 'cloud-upload-outline'} size={20} color={tone.text} />
      <Text style={[styles.bannerText, { color: tone.text }]}>{text}</Text>
    </PressScale>
  );
}

/** The outbox on the Me tab. */
export function OutboxList() {
  const outbox = useOutbox();
  if (!outbox || !outbox.entries.length) return null;
  return (
    <Panel title="Saved on this phone" sub="Sent automatically when there is signal, in the order you made them.">
      {outbox.entries.map((e) => (
        <View key={e.commandId}>
          <Row title={e.label} detail={e.failed ? `Not recorded: ${e.failed}` : `Saved ${new Date(e.savedAt).toLocaleString('en-IN')}`}
               leading={<IconDot name={e.failed ? 'alert-circle-outline' : 'cloud-clock-outline'} tone={e.failed ? 'danger' : 'info'} />} />
          {e.failed ? (
            <Button title="Remove it (I have dealt with it)" variant="secondary" onPress={() => void outbox.remove(e.commandId)} />
          ) : null}
        </View>
      ))}
      {outbox.waiting ? (
        <Button title={outbox.sending ? 'Sending…' : 'Send now'} busy={outbox.sending} onPress={() => void outbox.sendNow()} />
      ) : null}
      <Body muted small>Signing out keeps these: they are sent when you sign in again.</Body>
    </Panel>
  );
}

const styles = StyleSheet.create({
  banner: { flexDirection: 'row', alignItems: 'center', gap: space.sm, borderWidth: 1, borderRadius: radius.md, padding: space.md, marginBottom: space.md },
  bannerText: { flex: 1, fontSize: type.caption, fontWeight: '700' },
});
