import { ActivityIndicator, View } from 'react-native';
import { Banner } from '../../../components/Banner';
import { OptionCard } from '../../../components/OptionCard';
import { useI18n } from '../../../lib/i18n';
import { colors, spacing } from '../../../theme';
import { serviceName, useServices } from '../useServices';
import type { StepProps } from './types';

export function ServiceStep({ draft, patch }: StepProps) {
  const { t, lang } = useI18n();
  const { list, loading, error } = useServices();
  if (loading) return <ActivityIndicator color={colors.plum} />;
  if (error) return <Banner tone="error">{t('booking.error.load')}</Banner>;
  return (
    <View style={{ gap: spacing.sm + 4 }}>
      {list.map((s) => (
        <OptionCard
          key={s.id}
          title={serviceName(s, lang)}
          subtitle={t('booking.minutes', { n: s.duration_minutes })}
          selected={draft.serviceId === s.id}
          onPress={() => patch({ serviceId: s.id, slotStart: null })}
        />
      ))}
    </View>
  );
}
