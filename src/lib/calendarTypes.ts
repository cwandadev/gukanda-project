// What "Add to calendar" needs. addToCalendar.ts (phone) and addToCalendar.web.ts (browser) both use it.
export type CalendarEvent = {
  id: string; // appointment id (used as the calendar file's unique id)
  title: string;
  notes?: string;
  start: Date;
  end: Date;
  timeZone: string; // business time zone, e.g. Europe/Paris
};
