// Phone: opens the phone's own "new event" screen, already filled in. The person taps Save there.
// This API needs NO calendar permission (Expo SDK 58 docs: expo-calendar/legacy, createEventInCalendarAsync).
import * as Calendar from 'expo-calendar/legacy';
import type { CalendarEvent } from './calendarTypes';

export type CalendarResult = 'done' | 'unavailable';

export async function addToCalendar(e: CalendarEvent): Promise<CalendarResult> {
  if (!(await Calendar.isAvailableAsync())) return 'unavailable';
  await Calendar.createEventInCalendarAsync({
    title: e.title,
    notes: e.notes,
    startDate: e.start,
    endDate: e.end,
    timeZone: e.timeZone,
  });
  return 'done';
}
