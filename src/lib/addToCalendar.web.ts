// Web: downloads a .ics file. Opening it adds the appointment to Apple, Google or Outlook calendars.
// (expo-calendar does not work on web.)
import type { CalendarResult } from './addToCalendar';
import type { CalendarEvent } from './calendarTypes';
import { buildIcs } from './ics';

export async function addToCalendar(e: CalendarEvent): Promise<CalendarResult> {
  const ics = buildIcs({ uid: `${e.id}@gukanda`, title: e.title, description: e.notes, start: e.start, end: e.end });
  const url = URL.createObjectURL(new Blob([ics], { type: 'text/calendar;charset=utf-8' }));
  const link = document.createElement('a');
  link.href = url;
  link.download = 'gukanda-appointment.ics';
  document.body.appendChild(link);
  link.click();
  link.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
  return 'done';
}
