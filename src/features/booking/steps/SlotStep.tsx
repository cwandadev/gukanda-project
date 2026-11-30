import { ActivityIndicator, View } from 'react-native';
import { AppText } from '../../../components/AppText';
import { Avatar } from '../../../components/Avatar';
import { Banner } from '../../../components/Banner';
import { OptionCard } from '../../../components/OptionCard';
import { useI18n } from '../../../lib/i18n';
import { colors, spacing } from '../../../theme';
import { usePractitioners } from '../../availability/usePractitioners';
import { SlotPicker } from '../SlotPicker';
import type { StepProps } from './types';

// Who, then when. "Any practitioner" is the first option.
export function SlotStep({ draft, patch }: StepProps) {
  const { t } = useI18n();
  const { list, loading, error } = usePractitioners();
  if (!draft.serviceId) return null;
  if (loading) return <ActivityIndicator color={colors.plum} />;
  if (error) return <Banner tone="error">{t('booking.error.load')}</Banner>;

  return (
    <View style={{ gap: spacing.lg }}>
      <View style={{ gap: spacing.sm }}>
        <AppText variant="label">{t('booking.who')}</AppText>
        <OptionCard
          title={t('booking.any')}
          subtitle={t('booking.anyHint')}
          selected={draft.practitionerId === 'any'}
          onPress={() => patch({ practitionerId: 'any', slotStart: null })}
        />
        {list.map((p) => (
          <OptionCard
            key={p.id}
            title={p.full_name || '—'}
            leading={<Avatar name={p.full_name} size={40} />}
            selected={draft.practitionerId === p.id}
            onPress={() => patch({ practitionerId: p.id, slotStart: null })}
          />
        ))}
      </View>
      <SlotPicker
        key={`${draft.serviceId}:${draft.practitionerId}`}
        serviceId={draft.serviceId}
        practitionerId={draft.practitionerId}
        selected={draft.slotStart}
        onSelect={(iso) => patch({ slotStart: iso })}
      />
    </View>
  );
}
