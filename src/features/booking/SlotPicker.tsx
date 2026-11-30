// Pick a day, then a time. Used by the booking stepper and by "Reschedule".
// The list of free times comes from the database (it knows opening hours, time off, other bookings).
import { useEffect, useState } from 'react';
import { ActivityIndicator, StyleSheet, View } from 'react-native';
import { AppText } from '../../components/AppText';
import { Banner } from '../../components/Banner';
import { Button } from '../../components/Button';
import { ChoiceChip } from '../../components/ChoiceChip';
import { EmptyState } from '../../components/EmptyState';
import { useBusinessSettings } from '../../lib/business';
import { useI18n } from '../../lib/i18n';
import { supabase } from '../../lib/supabase';
import { DEFAULT_TIMEZONE, addDays, formatDateStr, localDateOf, timeOf, todayIn } from '../../lib/time';
import { colors, spacing } from '../../theme';

type Props = {
  serviceId: string;
  practitionerId: string; // a practitioner's id, or 'any'
  excludeAppointmentId?: string; // when moving an appointment, its own time counts as free
  selected: string | null; // ISO instant
  onSelect: (iso: string) => void;
};

const PAGE = 14;

export function SlotPicker({ serviceId, practitionerId, excludeAppointmentId, selected, onSelect }: Props) {
  const { t, lang } = useI18n();
  const { settings, error: settingsError } = useBusinessSettings();
  const tz = settings?.timezone ?? DEFAULT_TIMEZONE;

  const [days, setDays] = useState<string[] | null>(null); // null = still loading
  const [day, setDay] = useState<string | null>(null);
  const [times, setTimes] = useState<string[] | null>(null);
  const [shown, setShown] = useState(PAGE);
  const [failed, setFailed] = useState(false);

  // 1) which days have at least one free time
  useEffect(() => {
    if (!settings) return;
    let cancelled = false;
    setDays(null);
    setTimes(null);
    setFailed(false);
    const from = todayIn(tz);
    supabase
      .rpc('get_available_days', {
        p_service: serviceId,
        p_practitioner: practitionerId === 'any' ? null : practitionerId,
        p_from: from,
        p_to: addDays(from, settings.booking_horizon_days),
        p_exclude: excludeAppointmentId ?? null,
      })
      .then(({ data, error }) => {
        if (cancelled) return;
        if (error) return setFailed(true);
        const list = ((data ?? []) as { day: string }[]).map((r) => r.day);
        setDays(list);
        const wanted = selected ? localDateOf(selected, tz) : null;
        setDay(wanted && list.includes(wanted) ? wanted : null);
      });
    return () => {
      cancelled = true;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [settings, serviceId, practitionerId, excludeAppointmentId]);

  // 2) the free times on the chosen day
  useEffect(() => {
    if (!day) return setTimes(null);
    let cancelled = false;
    setTimes(null);
    supabase
      .rpc('get_available_slots', {
        p_service: serviceId,
        p_practitioner: practitionerId === 'any' ? null : practitionerId,
        p_date: day,
        p_exclude: excludeAppointmentId ?? null,
      })
      .then(({ data, error }) => {
        if (cancelled) return;
        if (error) return setFailed(true);
        const unique = Array.from(new Set(((data ?? []) as { starts_at: string }[]).map((r) => new Date(r.starts_at).toISOString())));
        setTimes(unique);
      });
    return () => {
      cancelled = true;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [day, serviceId, practitionerId, excludeAppointmentId]);

  if (failed || settingsError) return <Banner tone="error">{t('booking.error.load')}</Banner>;
  if (days === null) return <ActivityIndicator color={colors.plum} />;
  if (days.length === 0) {
    return (
      <EmptyState icon="calendar" title={t('booking.noDays')} text={t('booking.noDaysHint')} />
    );
  }

  return (
    <View style={{ gap: spacing.md }}>
      <View style={{ gap: spacing.sm }}>
        <AppText variant="label">{t('booking.pickDay')}</AppText>
        <View style={styles.wrap}>
          {days.slice(0, shown).map((d) => (
            <ChoiceChip
              key={d}
              selected={d === day}
              sublabel={formatDateStr(d, lang, { weekday: 'short' })}
              label={formatDateStr(d, lang, { day: 'numeric', month: 'short' })}
              onPress={() => setDay(d)}
            />
          ))}
        </View>
        {days.length > shown ? (
          <Button size="sm" variant="ghost" fullWidth={false} label={t('booking.moreDates')} onPress={() => setShown((n) => n + PAGE)} />
        ) : null}
      </View>

      {day ? (
        <View style={{ gap: spacing.sm }}>
          <AppText variant="label">{t('booking.pickTime')}</AppText>
          {times === null ? (
            <ActivityIndicator color={colors.plum} />
          ) : times.length === 0 ? (
            <AppText color="muted">{t('booking.noTimes')}</AppText>
          ) : (
            <View style={styles.wrap}>
              {times.map((iso) => (
                <ChoiceChip key={iso} selected={iso === selected} label={timeOf(iso, tz)} onPress={() => onSelect(iso)} />
              ))}
            </View>
          )}
          <AppText variant="small" color="muted">
            {t('booking.timesIn', { tz })}
          </AppText>
        </View>
      ) : null}
    </View>
  );
}

const styles = StyleSheet.create({ wrap: { flexDirection: 'row', flexWrap: 'wrap', gap: spacing.sm } });
