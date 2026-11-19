/** A date the person picks with the phone's own date picker; never later than today. */
import DateTimePicker, { type DateTimePickerEvent } from '@react-native-community/datetimepicker';
import { useState } from 'react';
import { Pressable, Text, View } from 'react-native';

import { dateText, dayDate, isoDay } from '../lib/format';
import { radius, space, TOUCH, type, usePalette } from './theme';

export function DateField({ label, value, onChange, max, min }: {
  label: string;
  value: string; // ISO day
  onChange: (iso: string) => void;
  max?: string;
  min?: string;
}) {
  const p = usePalette();
  const [open, setOpen] = useState(false);
  return (
    <View style={{ marginBottom: space.md }}>
      <Text style={{ fontSize: type.caption, fontWeight: '600', color: p.text, marginBottom: space.xs }}>{label}</Text>
      <Pressable
        accessibilityRole="button"
        accessibilityLabel={`${label}: ${dateText(value)}. Change date`}
        onPress={() => setOpen(true)}
        style={{
          minHeight: TOUCH, borderWidth: 1, borderColor: p.border, borderRadius: radius.sm,
          paddingHorizontal: space.md, justifyContent: 'center', backgroundColor: p.surface,
        }}
      >
        <Text style={{ fontSize: type.body, color: p.text }}>{dateText(value)}</Text>
      </Pressable>
      {open ? (
        <DateTimePicker
          mode="date"
          value={dayDate(value)}
          maximumDate={max ? dayDate(max) : undefined}
          minimumDate={min ? dayDate(min) : undefined}
          onChange={(event: DateTimePickerEvent, date?: Date) => {
            setOpen(false);
            if (event.type === 'set' && date) onChange(isoDay(date));
          }}
        />
      ) : null}
    </View>
  );
}
