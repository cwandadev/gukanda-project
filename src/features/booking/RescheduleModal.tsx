// Full-screen sheet to move an appointment to another free time (same practitioner).
import { useState } from 'react';
import { Modal, ScrollView, StyleSheet, View } from 'react-native';
import { AppText } from '../../components/AppText';
import { Banner } from '../../components/Banner';
import { Button } from '../../components/Button';
import { Card } from '../../components/Card';
import { IconButton } from '../../components/IconButton';
import { useBusinessSettings } from '../../lib/business';
import { useI18n } from '../../lib/i18n';
import { supabase } from '../../lib/supabase';
import { DEFAULT_TIMEZONE, formatWhen } from '../../lib/time';
import { colors, spacing } from '../../theme';
import { SlotPicker } from './SlotPicker';
import { errorKeyFor } from './validation';
import { serviceName } from './useServices';
import type { Appt } from './useMyBookings';

type Props = { appt: Appt; onClose: () => void; onMoved: () => void | Promise<void> };

export function RescheduleModal({ appt, onClose, onMoved }: Props) {
  const { t, lang } = useI18n();
  const { settings } = useBusinessSettings();
  const tz = settings?.timezone ?? DEFAULT_TIMEZONE;
  const [chosen, setChosen] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [errorKey, setErrorKey] = useState<string | null>(null);
  const [round, setRound] = useState(0); // bumping it reloads the free times

  async function confirm() {
    if (!chosen) return;
    setBusy(true);
    setErrorKey(null);
    const { error } = await supabase.rpc('reschedule_appointment', { p_appointment: appt.id, p_new_starts_at: chosen });
    setBusy(false);
    if (error) {
      setErrorKey(errorKeyFor(error.message));
      if (error.message === 'slot_taken') {
        setChosen(null);
        setRound((n) => n + 1);
      }
      return;
    }
    await onMoved();
  }

  return (
    <Modal visible animationType="slide" onRequestClose={onClose}>
      <View style={styles.root}>
        <View style={styles.head}>
          <AppText variant="h2" color="plumDark" style={{ flex: 1 }}>
            {t('bookings.rescheduleTitle')}
          </AppText>
          <IconButton icon="close" label={t('common.close')} onPress={onClose} color={colors.ink} />
        </View>
        <ScrollView contentContainerStyle={styles.content}>
          <Card style={{ gap: spacing.xs }}>
            <AppText variant="caption" color="muted">
              {t('bookings.currentTime')}
            </AppText>
            <AppText variant="bodyMedium">{serviceName({ name_en: appt.service_name_en, name_fr: appt.service_name_fr }, lang)}</AppText>
            <AppText>{formatWhen(appt.starts_at, appt.ends_at, lang, tz)}</AppText>
          </Card>
          <SlotPicker
            key={round}
            serviceId={appt.service_id}
            practitionerId={appt.practitioner_id}
            excludeAppointmentId={appt.id}
            selected={chosen}
            onSelect={(iso) => {
              setChosen(iso);
              setErrorKey(null);
            }}
          />
          {errorKey ? <Banner tone="error">{t(errorKey)}</Banner> : null}
        </ScrollView>
        <View style={styles.footer}>
          <Button label={t('bookings.rescheduleConfirm')} onPress={confirm} busy={busy} disabled={!chosen} />
        </View>
      </View>
    </Modal>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.cream, width: '100%', maxWidth: 640, alignSelf: 'center' },
  head: { flexDirection: 'row', alignItems: 'center', padding: spacing.lg, paddingBottom: spacing.sm },
  content: { padding: spacing.lg, paddingTop: spacing.sm, gap: spacing.lg },
  footer: { padding: spacing.lg, borderTopWidth: 1, borderTopColor: colors.border },
});
