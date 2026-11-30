import { useState } from 'react';
import { Platform, StyleSheet, View } from 'react-native';
import { AppText } from '../../components/AppText';
import { Banner } from '../../components/Banner';
import { Button } from '../../components/Button';
import { Card } from '../../components/Card';
import { Icon } from '../../components/Icon';
import { addToCalendar } from '../../lib/addToCalendar';
import { useBusinessSettings } from '../../lib/business';
import { useI18n } from '../../lib/i18n';
import { DEFAULT_TIMEZONE, formatWhen } from '../../lib/time';
import { colors, radius, spacing } from '../../theme';
import { usePractitioners } from '../availability/usePractitioners';
import { serviceName, useServices } from './useServices';

export type BookingResult = { appointment_id: string; practitioner_id: string; starts_at: string; ends_at: string };

type Props = { result: BookingResult; serviceId: string | null; onViewBookings: () => void; onDone: () => void };

export function SuccessStep({ result, serviceId, onViewBookings, onDone }: Props) {
  const { t, lang } = useI18n();
  const { settings } = useBusinessSettings();
  const tz = settings?.timezone ?? DEFAULT_TIMEZONE;
  const { list: services } = useServices();
  const { list: practitioners } = usePractitioners();
  const [calendar, setCalendar] = useState<'idle' | 'downloaded' | 'error'>('idle');

  const service = services.find((s) => s.id === serviceId);
  const practitioner = practitioners.find((p) => p.id === result.practitioner_id);
  const title = service ? serviceName(service, lang) : t('bookings.appointment');

  async function addEvent() {
    try {
      const r = await addToCalendar({
        id: result.appointment_id,
        title: `${title} – GUKANDA`,
        notes: practitioner?.full_name ? t('bookings.with', { name: practitioner.full_name }) : undefined,
        start: new Date(result.starts_at),
        end: new Date(result.ends_at),
        timeZone: tz,
      });
      setCalendar(r === 'done' ? (Platform.OS === 'web' ? 'downloaded' : 'idle') : 'error');
    } catch {
      setCalendar('error');
    }
  }

  return (
    <View style={{ gap: spacing.lg, alignItems: 'stretch' }}>
      <View style={{ alignItems: 'center', gap: spacing.sm }}>
        <View style={styles.badge}>
          <Icon name="calendarCheck" size={40} color={colors.success} />
        </View>
        <AppText variant="h2" color="plumDark" style={{ textAlign: 'center' }}>
          {t('booking.success.title')}
        </AppText>
        <AppText color="muted" style={{ textAlign: 'center' }}>
          {t('booking.success.text')}
        </AppText>
      </View>

      <Card style={{ gap: spacing.xs }}>
        <AppText variant="bodyMedium">{title}</AppText>
        {practitioner?.full_name ? <AppText color="muted">{t('bookings.with', { name: practitioner.full_name })}</AppText> : null}
        <AppText>{formatWhen(result.starts_at, result.ends_at, lang, tz)}</AppText>
      </Card>

      {calendar === 'downloaded' ? <Banner tone="success">{t('booking.success.icsDownloaded')}</Banner> : null}
      {calendar === 'error' ? <Banner tone="error">{t('booking.success.calendarError')}</Banner> : null}

      <Button icon="calendarPlus" label={t('booking.success.addToCalendar')} onPress={addEvent} />
      <Button variant="secondary" label={t('booking.success.viewBookings')} onPress={onViewBookings} />
      <Button variant="ghost" label={t('booking.success.done')} onPress={onDone} />
    </View>
  );
}

const styles = StyleSheet.create({
  badge: { width: 84, height: 84, borderRadius: radius.pill, backgroundColor: colors.successSoft, alignItems: 'center', justifyContent: 'center' },
});
