// The booking stepper: 8 steps, then the confirmation. The whole booking is saved by ONE database call
// (book_appointment), so a failure never leaves half a booking behind.
import { useEffect, useRef, useState, type ComponentType } from 'react';
import { ScrollView, StyleSheet, View } from 'react-native';
import { Banner } from '../../components/Banner';
import { Button } from '../../components/Button';
import { StepHeader } from '../../components/StepHeader';
import { useAuth } from '../../lib/auth';
import { useBusinessSettings } from '../../lib/business';
import { useI18n } from '../../lib/i18n';
import { supabase } from '../../lib/supabase';
import { DEFAULT_TIMEZONE, todayIn } from '../../lib/time';
import { colors, spacing } from '../../theme';
import { ConcernsStep } from './steps/ConcernsStep';
import { ConfirmStep } from './steps/ConfirmStep';
import { ConsentStep } from './steps/ConsentStep';
import { DetailsStep } from './steps/DetailsStep';
import { LifestyleStep } from './steps/LifestyleStep';
import { ScreeningStep } from './steps/ScreeningStep';
import { ServiceStep } from './steps/ServiceStep';
import { SlotStep } from './steps/SlotStep';
import type { StepProps } from './steps/types';
import { SuccessStep, type BookingResult } from './SuccessStep';
import { STEPS, buildPayload, emptyDraft, errorKeyFor, isMinor, stepProblem, type Draft, type StepId } from './validation';

const VIEW: Record<StepId, ComponentType<StepProps>> = {
  service: ServiceStep,
  slot: SlotStep,
  details: DetailsStep,
  concerns: ConcernsStep,
  lifestyle: LifestyleStep,
  screening: ScreeningStep,
  consent: ConsentStep,
  confirm: ConfirmStep,
};

export function BookingFlow({ onViewBookings }: { onViewBookings: () => void }) {
  const { t, lang } = useI18n();
  const { profile } = useAuth();
  const { settings } = useBusinessSettings();
  const today = todayIn(settings?.timezone ?? DEFAULT_TIMEZONE);

  const [draft, setDraft] = useState<Draft>(() => emptyDraft(profile?.full_name ?? ''));
  const [index, setIndex] = useState(0);
  const [problem, setProblem] = useState<string | null>(null); // what is missing on this step
  const [serverError, setServerError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [result, setResult] = useState<BookingResult | null>(null);
  // (this React Native version has no exported ScrollView ref type, so the ref is untyped)
  const scroller = useRef<any>(null);

  const patch = (p: Partial<Draft>) => {
    setDraft((d) => ({ ...d, ...p }));
    setProblem(null);
    setServerError(null);
  };

  // The name comes from the profile; fill it in as soon as it is known (unless the client already typed one).
  useEffect(() => {
    const name = profile?.full_name;
    if (name) setDraft((d) => (d.fullName ? d : { ...d, fullName: name }));
  }, [profile?.full_name]);

  // A returning client does not have to retype their answers: reuse the saved intake.
  useEffect(() => {
    if (!profile) return;
    let cancelled = false;
    supabase
      .from('client_intake')
      .select('date_of_birth, guardian_name, concerns, concerns_other, issue_duration, aggravating_factor, activity_level, injuries')
      .eq('client_id', profile.id)
      .maybeSingle()
      .then(({ data }) => {
        if (cancelled || !data) return;
        const [y, m, d] = String(data.date_of_birth).split('-');
        setDraft((cur) => ({
          ...cur,
          dobYear: y,
          dobMonth: String(Number(m)),
          dobDay: String(Number(d)),
          guardianName: data.guardian_name ?? '',
          concerns: data.concerns ?? [],
          concernsOther: data.concerns_other ?? '',
          issueDuration: data.issue_duration ?? null,
          aggravating: data.aggravating_factor ?? '',
          activityLevel: data.activity_level ?? null,
          injuries: data.injuries ?? '',
        }));
      });
    return () => {
      cancelled = true;
    };
  }, [profile]);

  useEffect(() => {
    scroller.current?.scrollTo({ y: 0, animated: false });
  }, [index, result]);

  const step = STEPS[index];
  const minor = isMinor(draft, today);
  const View_ = VIEW[step];

  const go = (i: number) => {
    setProblem(null);
    setServerError(null);
    setIndex(i);
  };

  async function submit() {
    setBusy(true);
    setServerError(null);
    const { data, error } = await supabase.rpc('book_appointment', buildPayload(draft, lang, today));
    setBusy(false);
    if (error) {
      setServerError(errorKeyFor(error.message));
      if (error.message === 'slot_taken') setDraft((d) => ({ ...d, slotStart: null }));
      else if (error.message === 'guardian_required') setIndex(STEPS.indexOf('details'));
      else if (error.message === 'consent_required') setIndex(STEPS.indexOf('consent'));
      return;
    }
    setResult(data as BookingResult);
  }

  function next() {
    const missing = stepProblem(step, draft, today);
    if (missing) return setProblem(missing);
    if (step === 'confirm') return void submit();
    go(index + 1);
  }

  function restart() {
    setDraft(emptyDraft(profile?.full_name ?? ''));
    setResult(null);
    setIndex(0);
    setProblem(null);
    setServerError(null);
  }

  if (result) {
    return (
      <View style={styles.root}>
        <ScrollView ref={scroller} contentContainerStyle={styles.content}>
          <SuccessStep
            result={result}
            serviceId={draft.serviceId}
            onViewBookings={() => {
              restart();
              onViewBookings();
            }}
            onDone={restart}
          />
        </ScrollView>
      </View>
    );
  }

  const slotTaken = serverError === 'booking.error.slotTaken';

  return (
    <View style={styles.root}>
      <View style={styles.header}>
        <StepHeader title={t(`booking.step.${step}`)} step={index + 1} total={STEPS.length} onBack={index > 0 ? () => go(index - 1) : undefined} />
      </View>
      <ScrollView ref={scroller} contentContainerStyle={styles.content} keyboardShouldPersistTaps="handled">
        <View_ draft={draft} patch={patch} today={today} minor={minor} />
        {problem ? <Banner tone="error">{t(problem)}</Banner> : null}
        {serverError ? <Banner tone="error">{t(serverError)}</Banner> : null}
      </ScrollView>
      <View style={styles.footer}>
        {slotTaken ? (
          <Button label={t('booking.chooseAnother')} onPress={() => go(STEPS.indexOf('slot'))} />
        ) : (
          <Button label={t(step === 'confirm' ? 'booking.confirm' : 'common.continue')} onPress={next} busy={busy} />
        )}
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, width: '100%', maxWidth: 640, alignSelf: 'center' },
  header: { paddingHorizontal: spacing.lg, paddingBottom: spacing.md },
  content: { padding: spacing.lg, paddingTop: spacing.sm, gap: spacing.md, flexGrow: 1 },
  footer: { padding: spacing.lg, paddingTop: spacing.md, borderTopWidth: 1, borderTopColor: colors.border, backgroundColor: colors.cream },
});
