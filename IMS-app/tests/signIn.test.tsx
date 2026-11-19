import { fireEvent, render, screen, waitFor } from '@testing-library/react-native';

import SignIn from '../src/app/sign-in';
import { signInMessage } from '../src/auth/AuthProvider';
import { ApiError } from '../src/lib/api';

const mockSignIn = jest.fn();

jest.mock('expo-crypto', () => ({ randomUUID: () => 'id' }));
jest.mock('expo-local-authentication', () => ({}));
jest.mock('../src/lib/supabase', () => ({ supabase: jest.fn() }));
jest.mock('../src/auth/AuthProvider', () => {
  const actual = jest.requireActual('../src/auth/AuthProvider');
  return { ...actual, useAuth: () => ({ signIn: mockSignIn, error: null }) };
});
jest.mock('react-native-safe-area-context', () => {
  const { View } = jest.requireActual('react-native');
  return { SafeAreaView: View, SafeAreaProvider: View };
});

beforeEach(() => mockSignIn.mockReset());

it('asks for both fields before trying', async () => {
  await render(<SignIn />);
  await fireEvent.press(screen.getByRole('button', { name: 'Sign in' }));
  expect(await screen.findByText('Enter your work email and password.')).toBeTruthy();
  expect(mockSignIn).not.toHaveBeenCalled();
});

it('shows why sign-in failed and clears the password', async () => {
  mockSignIn.mockRejectedValue(new ApiError('Wrong email or password.', 'signedOut'));
  await render(<SignIn />);
  await fireEvent.changeText(screen.getByLabelText('Work email'), 'ravi@example.com');
  await fireEvent.changeText(screen.getByLabelText('Password'), 'wrong-password');
  await fireEvent.press(screen.getByRole('button', { name: 'Sign in' }));
  expect(await screen.findByText('Wrong email or password.')).toBeTruthy();
  expect(mockSignIn).toHaveBeenCalledWith('ravi@example.com', 'wrong-password');
  await waitFor(() => expect(screen.getByLabelText('Password').props.value).toBe(''));
});

it('turns Supabase sign-in errors into plain sentences without saying which part was wrong', () => {
  expect(signInMessage({ message: 'Invalid login credentials', status: 400 })).toBe('Wrong email or password.');
  expect(signInMessage({ message: 'Request rate limit reached', status: 429 })).toMatch(/Too many attempts/);
  expect(signInMessage({ message: 'Email not confirmed' })).toMatch(/not confirmed/);
  expect(signInMessage({ message: 'something internal' })).toBe('Could not sign in. Please try again.');
});
