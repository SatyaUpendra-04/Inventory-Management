/**
 * The app shell: data cache, sign-in state, and which screens are reachable.
 * Signed-out people can reach only the sign-in screen; everything else is guarded.
 */
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { Stack } from 'expo-router';
import { StatusBar } from 'expo-status-bar';
import { useState } from 'react';
import { View } from 'react-native';
import { SafeAreaProvider } from 'react-native-safe-area-context';

import { AuthProvider, useAuth } from '../auth/AuthProvider';
import { ApiError } from '../lib/api';
import { ConfigError, readConfig } from '../lib/config';
import { OutboxProvider } from '../lib/OutboxProvider';
import { Body, Button, Empty, Loading, Title } from '../ui/components';
import { space, usePalette } from '../ui/theme';

function makeQueryClient(): QueryClient {
  return new QueryClient({
    defaultOptions: {
      queries: {
        staleTime: 30_000,
        // Retry only when it may help (no signal); never repeat a refused request.
        retry: (count, error) => count < 2 && error instanceof ApiError && error.kind === 'offline',
      },
    },
  });
}

function LockScreen() {
  const { unlock, signOut } = useAuth();
  const p = usePalette();
  return (
    <View style={{ flex: 1, justifyContent: 'center', padding: space.xl, backgroundColor: p.background }}>
      <Title sub="For your security, unlock with your fingerprint, face or phone PIN.">IMS Field is locked</Title>
      <Button title="Unlock" onPress={() => void unlock()} />
      <Button title="Sign out" variant="secondary" onPress={() => void signOut()} />
    </View>
  );
}

function Navigator() {
  const { ready, session, locked } = useAuth();
  const p = usePalette();
  if (!ready) return <Loading />;
  if (session && locked) return <LockScreen />;
  return (
    <Stack
      screenOptions={{
        animation: 'ios_from_right',
        animationDuration: 280,
        gestureEnabled: true,
        headerStyle: { backgroundColor: p.background },
        headerShadowVisible: false,
        headerTitleStyle: { fontWeight: '800' },
        headerTintColor: p.text,
        contentStyle: { backgroundColor: p.background },
        headerBackButtonDisplayMode: 'minimal',
      }}
    >
      <Stack.Protected guard={!!session}>
        <Stack.Screen name="(tabs)" options={{ headerShown: false }} />
        <Stack.Screen name="project/[id]/index" options={{ title: 'Project' }} />
        <Stack.Screen name="project/[id]/checkout" options={{ title: 'Check out' }} />
        <Stack.Screen name="deployment/[id]/return" options={{ title: 'Return' }} />
        <Stack.Screen name="deployment/[id]/flight" options={{ title: 'Log flight' }} />
        <Stack.Screen name="deployment/[id]/survey" options={{ title: 'Log survey' }} />
        <Stack.Screen name="asset/[id]/index" options={{ title: 'Equipment' }} />
        <Stack.Screen name="person/[id]" options={{ title: 'Person' }} />
        <Stack.Screen name="asset/[id]/defect" options={{ title: 'Report a defect', animation: 'slide_from_bottom' }} />
        <Stack.Screen name="asset/[id]/battery-check" options={{ title: 'Battery check', animation: 'slide_from_bottom' }} />
      </Stack.Protected>
      <Stack.Protected guard={!session}>
        <Stack.Screen name="sign-in" options={{ headerShown: false }} />
      </Stack.Protected>
    </Stack>
  );
}

function NotConfigured({ message }: { message: string }) {
  return (
    <View style={{ flex: 1, justifyContent: 'center' }}>
      <Empty title="Not connected" message={message} />
      <View style={{ padding: space.xl }}>
        <Body muted small>An administrator sets this when the app is built.</Body>
      </View>
    </View>
  );
}

export default function RootLayout() {
  const [queryClient] = useState(makeQueryClient);
  let configProblem: string | null = null;
  try {
    readConfig();
  } catch (e) {
    configProblem = e instanceof ConfigError ? e.message : 'The app is not set up correctly.';
  }
  return (
    <SafeAreaProvider>
      <StatusBar style="auto" />
      {configProblem ? (
        <NotConfigured message={configProblem} />
      ) : (
        <QueryClientProvider client={queryClient}>
          <AuthProvider>
            <OutboxProvider>
              <Navigator />
            </OutboxProvider>
          </AuthProvider>
        </QueryClientProvider>
      )}
    </SafeAreaProvider>
  );
}
