/**
 * The tabs. Everyone has Home, Scan and Me. Administrators also have People (who is on
 * which project, each person in depth) and Alerts (everything reported or wrong), with
 * the number of urgent alerts on the tab. The tabs shift gently when changed.
 */
import { useQuery } from '@tanstack/react-query';
import { Tabs } from 'expo-router';

import { useAuth } from '../../auth/AuthProvider';
import { api } from '../../lib/api';
import { Icon } from '../../ui/looks';
import { tick } from '../../ui/motion';
import { usePalette } from '../../ui/theme';

export default function TabsLayout() {
  const p = usePalette();
  const { me } = useAuth();
  const admin = me?.role === 'admin';
  const alerts = useQuery({ queryKey: ['alerts'], queryFn: api.alerts, enabled: admin, staleTime: 60_000 });
  const urgent = alerts.data?.counts.danger ?? 0;
  return (
    <Tabs
      screenListeners={{ tabPress: () => tick() }}
      screenOptions={{
        animation: 'shift',
        tabBarActiveTintColor: p.accent,
        tabBarInactiveTintColor: p.faint,
        tabBarStyle: { backgroundColor: p.surface, borderTopColor: p.hairline, height: 64, paddingTop: 6 },
        tabBarItemStyle: { paddingBottom: 6 },
        headerStyle: { backgroundColor: p.background },
        headerShadowVisible: false,
        headerTitleStyle: { fontWeight: '800', fontSize: 20 },
        headerTintColor: p.text,
        tabBarLabelStyle: { fontSize: 11, fontWeight: '700' },
        sceneStyle: { backgroundColor: p.background },
      }}
    >
      <Tabs.Screen name="index" options={{
        title: admin ? 'Overview' : 'Home',
        tabBarLabel: 'Home',
        tabBarIcon: ({ color, focused }) => <Icon name={focused ? 'view-dashboard' : 'view-dashboard-outline'} size={24} color={color as string} />,
      }} />
      <Tabs.Screen name="people" options={{
        title: 'People',
        href: admin ? undefined : null,
        tabBarIcon: ({ color, focused }) => <Icon name={focused ? 'account-group' : 'account-group-outline'} size={24} color={color as string} />,
      }} />
      <Tabs.Screen name="scan" options={{
        title: 'Scan',
        tabBarIcon: ({ color }) => <Icon name="qrcode-scan" size={24} color={color as string} />,
      }} />
      <Tabs.Screen name="alerts" options={{
        title: 'Alerts',
        href: admin ? undefined : null,
        tabBarBadge: urgent ? urgent : undefined,
        tabBarBadgeStyle: { backgroundColor: p.tones.danger.solid, color: '#ffffff', fontSize: 10, fontWeight: '800' },
        tabBarIcon: ({ color, focused }) => <Icon name={focused ? 'bell-ring' : 'bell-outline'} size={24} color={color as string} />,
      }} />
      <Tabs.Screen name="profile" options={{
        title: 'Me',
        tabBarIcon: ({ color, focused }) => <Icon name={focused ? 'account-circle' : 'account-circle-outline'} size={24} color={color as string} />,
      }} />
    </Tabs>
  );
}
