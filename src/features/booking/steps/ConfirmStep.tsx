import { View } from 'react-native';
import { AppText } from '../../../components/AppText';
import { Card } from '../../../components/Card';
import { Icon, type IconName } from '../../../components/Icon';
import { useBusinessSettings } from '../../../lib/business';
import { useI18n } from '../../../lib/i18n';
import { DEFAULT_TIMEZONE, formatLongDate, localDateOf, timeOf } from '../../../lib/time';
import { colors, spacing } from '../../../theme';
import { usePractitioners } from '../../availability/usePractitioners';
import { serviceName, useServices } from '../useServices';
import type { StepProps } from './types';

function Row({ icon, label, value }: { icon: IconName; label: string; value: string }) {
  return (
    <View style={{ flexDirection: 'row', alignItems: 'flex-start', gap: spacing.md }}>
      <Icon name={icon} size={22} color={colors.plum} />
      <View style={{ flex: 1 }}>
        <AppText variant="caption" color="muted">
          {label}
        </AppText>
        <AppText variant="bodyMedium">{value}</AppText>
      </View>
    </View>
  );
}

export function ConfirmStep({ draft }: StepProps) {
  const { t, lang } = useI18n();
  const { settings } = useBusinessSettings();
  const tz = settings?.timezone ?? DEFAULT_TIMEZONE;
  const { list: services } = useServices();
  const { list: practitioners } = usePractitioners();
  const service = services.find((s) => s.id === draft.serviceId);
  const practitioner = practitioners.find((p) => p.id === draft.practitionerId);
  const start = draft.slotStart;

  return (
    <Card style={{ gap: spacing.md }}>
      <Row icon="clipboard" label={t('booking.summary.service')} value={service ? serviceName(service, lang) : ''} />
      <Row icon="user" label={t('booking.summary.practitioner')} value={practitioner?.full_name || t('booking.anyAvailable')} />
      <Row
        icon="calendar"
        label={t('booking.summary.when')}
        value={start ? `${formatLongDate(localDateOf(start, tz), lang)}, ${timeOf(start, tz)}` : ''}
      />
      <Row icon="clock" label={t('booking.summary.length')} value={service ? t('booking.minutes', { n: service.duration_minutes }) : ''} />
      <Row icon="user" label={t('booking.summary.client')} value={draft.fullName} />
    </Card>
  );
}
