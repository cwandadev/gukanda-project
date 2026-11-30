import { View } from 'react-native';
import { AppText } from '../../../components/AppText';
import { OptionCard } from '../../../components/OptionCard';
import { Select } from '../../../components/Select';
import { TextField } from '../../../components/TextField';
import { useI18n } from '../../../lib/i18n';
import { spacing } from '../../../theme';
import { ACTIVITY, DURATIONS } from '../validation';
import type { StepProps } from './types';

export function LifestyleStep({ draft, patch }: StepProps) {
  const { t } = useI18n();
  return (
    <View style={{ gap: spacing.lg }}>
      <Select
        label={t('booking.duration')}
        title={t('booking.duration')}
        placeholder={t('booking.choose')}
        value={draft.issueDuration}
        options={DURATIONS.map((d) => ({ value: d, label: t(`booking.durations.${d}`) }))}
        onChange={(v) => patch({ issueDuration: v })}
      />
      <TextField label={t('booking.aggravating')} placeholder={t('booking.aggravatingExample')} value={draft.aggravating} onChangeText={(v) => patch({ aggravating: v })} maxLength={300} />
      <View style={{ gap: spacing.sm }}>
        <AppText variant="label">{t('booking.activity')}</AppText>
        {ACTIVITY.map((a) => (
          <OptionCard key={a} title={t(`booking.activities.${a}`)} selected={draft.activityLevel === a} onPress={() => patch({ activityLevel: a })} />
        ))}
      </View>
      <TextField label={t('booking.injuries')} hint={t('booking.optional')} value={draft.injuries} onChangeText={(v) => patch({ injuries: v })} multiline maxLength={1000} />
    </View>
  );
}
