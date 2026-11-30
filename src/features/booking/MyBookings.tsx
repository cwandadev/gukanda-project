// The client's appointments: Upcoming / Past, with Add to calendar, Reschedule and Cancel.
import { useState } from 'react';
import { ActivityIndicator, ScrollView, StyleSheet, View } from 'react-native';
import { AppText } from '../../components/AppText';
import { Banner } from '../../components/Banner';
import { Button } from '../../components/Button';
import { Card } from '../../components/Card';
import { ConfirmDialog } from '../../components/ConfirmDialog';
import { EmptyState } from '../../components/EmptyState';
import { SegmentedControl } from '../../components/SegmentedControl';
import { StatusPill } from '../../components/StatusPill';
import { addToCalendar } from '../../lib/addToCalendar';
import { useBusinessSettings } from '../../lib/business';
import { useI18n } from '../../lib/i18n';
import { supabase } from '../../lib/supabase';
import { DEFAULT_TIMEZONE, formatDateStr, formatWhen, localDateOf, timeOf } from '../../lib/time';
import { colors, radius, spacing } from '../../theme';
import { RescheduleModal } from './RescheduleModal';
import { isUpcoming, useMyBookings, type Appt } from './useMyBookings';
import { serviceName } from './useServices';
import { errorKeyFor } from './validation';

export function MyBookings({ onBookNew }: { onBookNew: () => void }) {
  const { t, lang } = useI18n();
  const { settings } = useBusinessSettings();
  const tz = settings?.timezone ?? DEFAULT_TIMEZONE;
  const notice = settings?.cancel_notice_hours ?? 24;
  const { rows, loading, error, reload } = useMyBookings();

  const [tab, setTab] = useState<'upcoming' | 'past'>('upcoming');
  const [toCancel, setToCancel] = useState<Appt | null>(null);
  const [cancelling, setCancelling] = useState(false);
  const [cancelError, setCancelError] = useState<string | null>(null);
  const [toMove, setToMove] = useState<Appt | null>(null);
  const [flash, setFlash] = useState<string | null>(null);
  const [calendarError, setCalendarError] = useState(false);

  const now = Date.now();
  const upcoming = rows.filter((a) => isUpcoming(a, now)).sort((a, b) => a.starts_at.localeCompare(b.starts_at));
  const past = rows.filter((a) => !isUpcoming(a, now)).sort((a, b) => b.starts_at.localeCompare(a.starts_at));
  const list = tab === 'upcoming' ? upcoming : past;

  async function cancel() {
    if (!toCancel) return;
    setCancelling(true);
    setCancelError(null);
    const { error: err } = await supabase.rpc('cancel_appointment', { p_appointment: toCancel.id });
    setCancelling(false);
    if (err) return setCancelError(errorKeyFor(err.message));
    setToCancel(null);
    setFlash('bookings.cancelled');
    await reload();
  }

  async function addEvent(a: Appt) {
    setCalendarError(false);
    try {
      const r = await addToCalendar({
        id: a.id,
        title: `${serviceName({ name_en: a.service_name_en, name_fr: a.service_name_fr }, lang)} – GUKANDA`,
        notes: a.practitioner_name ? t('bookings.with', { name: a.practitioner_name }) : undefined,
        start: new Date(a.starts_at),
        end: new Date(a.ends_at),
        timeZone: tz,
      });
      if (r !== 'done') setCalendarError(true);
    } catch {
      setCalendarError(true);
    }
  }

  return (
    <View style={{ flex: 1 }}>
      <ScrollView contentContainerStyle={styles.content}>
        <SegmentedControl
          value={tab}
          onChange={(v) => setTab(v as 'upcoming' | 'past')}
          options={[
            { value: 'upcoming', label: t('bookings.upcoming') },
            { value: 'past', label: t('bookings.past') },
          ]}
        />
        {flash ? <Banner tone="success">{t(flash)}</Banner> : null}
        {calendarError ? <Banner tone="error">{t('booking.success.calendarError')}</Banner> : null}

        {loading ? (
          <ActivityIndicator color={colors.plum} />
        ) : error ? (
          <Banner tone="error">{t('bookings.error.load')}</Banner>
        ) : list.length === 0 ? (
          <Card>
            <EmptyState
              icon="calendar"
              title={t(tab === 'upcoming' ? 'bookings.emptyUpcoming' : 'bookings.emptyPast')}
              text={tab === 'upcoming' ? t('bookings.emptyUpcomingText') : undefined}
              action={tab === 'upcoming' ? <Button fullWidth={false} icon="calendarPlus" label={t('bookings.bookNow')} onPress={onBookNew} /> : undefined}
            />
          </Card>
        ) : (
          list.map((a) => {
            const day = localDateOf(a.starts_at, tz);
            const editable = tab === 'upcoming';
            const canChange = new Date(a.starts_at).getTime() - now >= notice * 3600 * 1000;
            return (
              <Card key={a.id} style={{ gap: spacing.md }}>
                <View style={styles.top}>
                  <View style={styles.dateBlock}>
                    <AppText variant="overline" color="plum">
                      {formatDateStr(day, lang, { month: 'short' })}
                    </AppText>
                    <AppText variant="h3" color="plumDark">
                      {Number(day.slice(8, 10))}
                    </AppText>
                  </View>
                  <View style={{ flex: 1, gap: 2 }}>
                    <AppText variant="bodyMedium">{serviceName({ name_en: a.service_name_en, name_fr: a.service_name_fr }, lang)}</AppText>
                    {a.practitioner_name ? (
                      <AppText variant="small" color="muted">
                        {t('bookings.with', { name: a.practitioner_name })}
                      </AppText>
                    ) : null}
                    <AppText variant="small">{`${formatDateStr(day, lang, { weekday: 'long' })}, ${timeOf(a.starts_at, tz)} – ${timeOf(a.ends_at, tz)}`}</AppText>
                  </View>
                  <StatusPill tone={a.status} label={t(`status.${a.status}`)} />
                </View>

                {editable && a.status === 'booked' ? (
                  <View style={{ gap: spacing.sm }}>
                    {!canChange ? <Banner tone="info">{t('bookings.noticeInfo', { n: notice })}</Banner> : null}
                    <View style={styles.actions}>
                      <Button size="sm" variant="secondary" fullWidth={false} icon="calendarPlus" label={t('booking.success.addToCalendar')} onPress={() => void addEvent(a)} />
                      <Button size="sm" variant="secondary" fullWidth={false} label={t('bookings.reschedule')} disabled={!canChange} onPress={() => setToMove(a)} />
                      <Button size="sm" variant="ghost" fullWidth={false} label={t('bookings.cancel')} disabled={!canChange} onPress={() => setToCancel(a)} />
                    </View>
                  </View>
                ) : null}
              </Card>
            );
          })
        )}
      </ScrollView>

      <ConfirmDialog
        visible={!!toCancel}
        danger
        busy={cancelling}
        title={t('bookings.cancelTitle')}
        message={cancelError ? t(cancelError) : toCancel ? `${formatWhen(toCancel.starts_at, toCancel.ends_at, lang, tz)}. ${t('bookings.cancelText')}` : undefined}
        confirmLabel={t('bookings.cancelConfirm')}
        cancelLabel={t('bookings.keep')}
        onConfirm={cancel}
        onCancel={() => {
          setToCancel(null);
          setCancelError(null);
        }}
      />

      {toMove ? (
        <RescheduleModal
          appt={toMove}
          onClose={() => setToMove(null)}
          onMoved={async () => {
            setToMove(null);
            setFlash('bookings.rescheduled');
            await reload();
          }}
        />
      ) : null}
    </View>
  );
}

const styles = StyleSheet.create({
  content: { padding: spacing.lg, paddingTop: spacing.sm, gap: spacing.md, width: '100%', maxWidth: 640, alignSelf: 'center' },
  top: { flexDirection: 'row', alignItems: 'flex-start', gap: spacing.md },
  dateBlock: { width: 52, paddingVertical: spacing.sm, alignItems: 'center', borderRadius: radius.md, backgroundColor: colors.plumSoft },
  actions: { flexDirection: 'row', flexWrap: 'wrap', gap: spacing.sm },
});
