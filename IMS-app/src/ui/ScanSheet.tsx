/** A full-screen camera that reads one IMS label and hands back its tag. */
import { CameraView, useCameraPermissions } from 'expo-camera';
import { useRef } from 'react';
import { Modal, StyleSheet, View } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';

import { tagFromLabel } from '../lib/qr';
import { Body, Button } from './components';
import { space, usePalette } from './theme';

export function ScanSheet({ visible, onTag, onClose, hint }: {
  visible: boolean;
  onTag: (tag: string) => void;
  onClose: () => void;
  hint?: string;
}) {
  const p = usePalette();
  const [permission, requestPermission] = useCameraPermissions();
  const last = useRef<{ tag: string; at: number } | null>(null);
  return (
    <Modal visible={visible} animationType="slide" onRequestClose={onClose}>
      <SafeAreaView style={{ flex: 1, backgroundColor: p.background, padding: space.lg }}>
        <Body strong>{hint ?? 'Scan an equipment label'}</Body>
        <View style={{ flex: 1, marginVertical: space.md, borderRadius: 16, overflow: 'hidden' }}>
          {permission?.granted ? (
            <CameraView
              style={StyleSheet.absoluteFill}
              facing="back"
              barcodeScannerSettings={{ barcodeTypes: ['qr'] }}
              onBarcodeScanned={({ data }) => {
                const tag = tagFromLabel(data);
                const now = Date.now();
                if (!tag) return; // not an IMS label: ignored, never opened
                if (last.current && last.current.tag === tag && now - last.current.at < 2000) return;
                last.current = { tag, at: now };
                onTag(tag);
              }}
            />
          ) : (
            <View style={{ padding: space.lg }}>
              <Body muted>The camera is used only to read equipment labels.</Body>
              <Button title="Allow the camera" onPress={() => void requestPermission()} />
            </View>
          )}
        </View>
        <Button title="Done" variant="secondary" onPress={onClose} />
      </SafeAreaView>
    </Modal>
  );
}
