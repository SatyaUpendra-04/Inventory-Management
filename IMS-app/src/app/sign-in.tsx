import { useState } from 'react';
import { KeyboardAvoidingView, Platform, ScrollView, View } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';

import { useAuth } from '../auth/AuthProvider';
import { ApiError } from '../lib/api';
import { Body, Button, Field, Notice, Title } from '../ui/components';
import { space, usePalette } from '../ui/theme';

export default function SignIn() {
  const { signIn, error: sessionError } = useAuth();
  const p = usePalette();
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const submit = async () => {
    if (!email.trim() || !password) {
      setError('Enter your work email and password.');
      return;
    }
    setBusy(true);
    setError(null);
    try {
      await signIn(email, password);
    } catch (e) {
      setError(e instanceof ApiError ? e.message : 'Could not sign in. Please try again.');
      setPassword('');
    } finally {
      setBusy(false);
    }
  };

  return (
    <SafeAreaView style={{ flex: 1, backgroundColor: p.background }}>
      <KeyboardAvoidingView behavior={Platform.OS === 'ios' ? 'padding' : undefined} style={{ flex: 1 }}>
        <ScrollView contentContainerStyle={{ flexGrow: 1, justifyContent: 'center', padding: space.xl }} keyboardShouldPersistTaps="handled">
          <Title sub="Equipment check-outs, returns and field logs.">Sign in to IMS Field</Title>
          <Notice tone="warning" lines={sessionError ? [sessionError] : []} />
          <Field
            label="Work email"
            value={email}
            onChangeText={setEmail}
            autoCapitalize="none"
            autoComplete="email"
            keyboardType="email-address"
            textContentType="username"
            maxLength={254}
            returnKeyType="next"
          />
          <Field
            label="Password"
            value={password}
            onChangeText={setPassword}
            secureTextEntry
            autoComplete="current-password"
            textContentType="password"
            maxLength={128}
            returnKeyType="go"
            onSubmitEditing={() => void submit()}
          />
          <Notice tone="danger" lines={error ? [error] : []} />
          <Button title="Sign in" onPress={() => void submit()} busy={busy} />
          <View style={{ marginTop: space.xl }}>
            <Body muted small>Forgot your password, or no account yet? Ask an IMS administrator.</Body>
          </View>
        </ScrollView>
      </KeyboardAvoidingView>
    </SafeAreaView>
  );
}
