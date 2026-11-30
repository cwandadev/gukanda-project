// Pure booking logic (no React): the draft, step rules, and the data sent to the database.
import { ageOn, isValidDate } from '../../lib/time';

export const CONCERNS = ['neck', 'shoulder', 'upper_back', 'lower_back', 'hip_pelvis', 'leg', 'other'] as const;
export const DURATIONS = ['under_1_month', '1_3_months', '3_6_months', '6_12_months', 'over_12_months'] as const;
export const ACTIVITY = ['low', 'moderate', 'high'] as const;
export const SCREENING_KEYS = ['pregnancy', 'recent_surgery', 'fractures', 'blood_clots', 'medications', 'other'] as const;
export type ScreeningKey = (typeof SCREENING_KEYS)[number];

// Bump when the question list or the consent wording changes: it is saved with every answer.
export const SCREENING_VERSION = 'v1';
export const CONSENT_VERSION = 'v0-draft';

export type StepId = 'service' | 'slot' | 'details' | 'concerns' | 'lifestyle' | 'screening' | 'consent' | 'confirm';
export const STEPS: StepId[] = ['service', 'slot', 'details', 'concerns', 'lifestyle', 'screening', 'consent', 'confirm'];

export type Draft = {
  serviceId: string | null;
  practitionerId: string; // a practitioner's id, or 'any'
  slotStart: string | null; // ISO instant of the chosen slot
  fullName: string;
  dobDay: string;
  dobMonth: string;
  dobYear: string;
  guardianName: string;
  concerns: string[];
  concernsOther: string;
  issueDuration: string | null;
  aggravating: string;
  activityLevel: string | null;
  injuries: string;
  screening: Record<ScreeningKey, boolean | null>;
  screeningDetails: string;
  consents: { treatment: boolean; privacy: boolean; guardian: boolean };
};

export function emptyDraft(fullName = ''): Draft {
  return {
    serviceId: null,
    practitionerId: 'any',
    slotStart: null,
    fullName,
    dobDay: '',
    dobMonth: '',
    dobYear: '',
    guardianName: '',
    concerns: [],
    concernsOther: '',
    issueDuration: null,
    aggravating: '',
    activityLevel: null,
    injuries: '',
    screening: { pregnancy: null, recent_surgery: null, fractures: null, blood_clots: null, medications: null, other: null },
    screeningDetails: '',
    consents: { treatment: false, privacy: false, guardian: false },
  };
}

const pad = (n: number) => String(n).padStart(2, '0');

/** 'YYYY-MM-DD', or null if the three parts are not a real date. */
export function dobString(d: Pick<Draft, 'dobDay' | 'dobMonth' | 'dobYear'>): string | null {
  const [dd, mm, yy] = [Number(d.dobDay), Number(d.dobMonth), Number(d.dobYear)];
  if (!d.dobDay || !d.dobMonth || !d.dobYear || !isValidDate(yy, mm, dd)) return null;
  return `${yy}-${pad(mm)}-${pad(dd)}`;
}

export function isMinor(d: Draft, today: string): boolean {
  const dob = dobString(d);
  return dob !== null && ageOn(dob, today) < 18;
}

export const anyYes = (d: Draft) => SCREENING_KEYS.some((k) => d.screening[k] === true);

/** An error translation key if the step is not complete, otherwise null. */
export function stepProblem(step: StepId, d: Draft, today: string): string | null {
  switch (step) {
    case 'service':
      return d.serviceId ? null : 'booking.error.service';
    case 'slot':
      return d.slotStart ? null : 'booking.error.slot';
    case 'details': {
      if (!d.fullName.trim()) return 'booking.error.name';
      const dob = dobString(d);
      if (!dob || dob > today || dob < '1900-01-01') return 'booking.error.dob';
      if (isMinor(d, today) && !d.guardianName.trim()) return 'booking.error.guardian';
      return null;
    }
    case 'concerns':
      if (d.concerns.length === 0) return 'booking.error.concerns';
      if (d.concerns.includes('other') && !d.concernsOther.trim()) return 'booking.error.otherText';
      return null;
    case 'lifestyle':
      if (!d.issueDuration) return 'booking.error.duration';
      if (!d.activityLevel) return 'booking.error.activity';
      return null;
    case 'screening':
      return SCREENING_KEYS.every((k) => d.screening[k] !== null) ? null : 'booking.error.screeningAll';
    case 'consent':
      if (!d.consents.treatment || !d.consents.privacy) return 'booking.error.consentRequired';
      if (isMinor(d, today) && !d.consents.guardian) return 'booking.error.consentRequired';
      return null;
    default:
      return null;
  }
}

/** The arguments of the book_appointment database function. */
export function buildPayload(d: Draft, lang: 'en' | 'fr', today: string) {
  const minor = isMinor(d, today);
  const nullIfEmpty = (s: string) => (s.trim() ? s.trim() : null);
  return {
    p_service: d.serviceId,
    p_practitioner: d.practitionerId === 'any' ? null : d.practitionerId,
    p_starts_at: d.slotStart,
    p_intake: {
      full_name: d.fullName.trim(),
      date_of_birth: dobString(d),
      guardian_name: minor ? nullIfEmpty(d.guardianName) : null,
      concerns: d.concerns,
      concerns_other: d.concerns.includes('other') ? nullIfEmpty(d.concernsOther) : null,
      issue_duration: d.issueDuration,
      aggravating_factor: nullIfEmpty(d.aggravating),
      activity_level: d.activityLevel,
      injuries: nullIfEmpty(d.injuries),
    },
    p_screening: {
      version: SCREENING_VERSION,
      answers: { ...Object.fromEntries(SCREENING_KEYS.map((k) => [k, d.screening[k] === true])), details: nullIfEmpty(d.screeningDetails) },
    },
    p_consents: { version: CONSENT_VERSION, accepted: ['treatment', 'privacy', ...(minor ? ['guardian'] : [])] },
    p_language: lang,
  };
}

// Database error codes -> translation keys.
const ERROR_KEYS: Record<string, string> = {
  slot_taken: 'booking.error.slotTaken',
  client_busy: 'booking.error.clientBusy',
  guardian_required: 'booking.error.guardian',
  consent_required: 'booking.error.consentRequired',
  not_a_client: 'booking.error.notClient',
  invalid_input: 'booking.error.invalid',
  too_late: 'bookings.error.tooLate',
  not_cancellable: 'bookings.error.notChangeable',
  not_reschedulable: 'bookings.error.notChangeable',
  not_found: 'bookings.error.notFound',
  same_time: 'bookings.error.sameTime',
};
export const errorKeyFor = (message?: string | null) => ERROR_KEYS[message ?? ''] ?? 'common.error';
