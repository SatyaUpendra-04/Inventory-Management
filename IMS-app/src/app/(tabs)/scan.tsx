/**
 * Scan an equipment QR label (or type its tag) to open the item. Only IMS labels are
 * accepted; any other QR code is ignored and never opened.
 */
import { CameraView, useCameraPermissions } from 'expo-camera';
import { router, useFocusEffect } from 'expo-router';
import { useCallback, useRef, useState } from 'react';
import { StyleSheet, View } from 'react-native';

import { tagFromLabel } from '../../lib/qr';
import { Body, Button, Field, Notice, Screen, Section, Title } from '../../ui/components';
import { radius, space, usePalette } from '../../ui/theme';

export default function Scan() {
  const p = usePalette();
  const [permission, requestPermission] = useCameraPermissions();
  const [active, setActive] = useState(true);
  const [typed, setTyped] = useState('');
  const [problem, setProblem] = useState<string | null>(null);
  const handled = useRef(false);

  // The camera runs only while this tab is on screen.
  useFocusEffect(useCallback(() => {
    handled.current = false;
    setActive(true);
    return () => setActive(false);
  }, []));

  const open = (text: string) => {
    const tag = tagFromLabel(text);
    if (!tag) {
      setProblem('That is not an IMS equipment label. Labels look like IMS:DRN-0001.');
      return false;
    }
    setProblem(null);
    router.push({ pathname: '/asset/[id]', params: { id: 'tag', code: tag } });
    return true;
  };

  return (
    <Screen>
      <Title sub="Point the camera at the QR label on the equipment.">Scan a label</Title>
      {!permission ? null : permission.granted ? (
        <View style={[styles.camera, { borderColor: p.border }]}>
          {active ? (
            <CameraView
              style={StyleSheet.absoluteFill}
              facing="back"
              barcodeScannerSettings={{ barcodeTypes: ['qr'] }}
              onBarcodeScanned={({ data }) => {
                if (handled.current) return;
                if (open(data)) handled.current = true;
              }}
            />
          ) : null}
        </View>
      ) : (
        <View style={{ marginBottom: space.lg }}>
          <Body muted>IMS Field needs the camera only to read equipment labels. Nothing is recorded or saved.</Body>
          <Button title="Allow the camera" onPress={() => void requestPermission()} />
        </View>
      )}
      <Notice tone="warning" lines={problem ? [problem] : []} />
      <Section title="Or type the tag">
        <Field
          label="Asset tag"
          placeholder="e.g. DRN-0001"
          value={typed}
          onChangeText={setTyped}
          autoCapitalize="characters"
          autoCorrect={false}
          maxLength={20}
          returnKeyType="go"
          onSubmitEditing={() => open(typed)}
        />
        <Button title="Open" variant="secondary" disabled={!typed.trim()} onPress={() => open(typed)} />
      </Section>
    </Screen>
  );
}

const styles = StyleSheet.create({
  camera: { height: 300, borderRadius: radius.lg, overflow: 'hidden', borderWidth: 1, marginBottom: space.md },
});
