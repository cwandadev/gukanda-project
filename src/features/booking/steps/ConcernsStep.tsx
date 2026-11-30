import { View } from 'react-native';
import { AppText } from '../../../components/AppText';
import { OptionCard } from '../../../components/OptionCard';
import { TextField } from '../../../components/TextField';
import { useI18n } from '../../../lib/i18n';
import { spacing } from '../../../theme';
import { CONCERNS } from '../validation';
import type { StepProps } from './types';

export function ConcernsStep({ draft, patch }: StepProps) {
  const { t } = useI18n();
  const toggle = (c: string) =>
    patch({ concerns: draft.concerns.includes(c) ? draft.concerns.filter((x) => x !== c) : [...draft.concerns, c] });
  return (
    <View style={{ gap: spacing.sm + 4 }}>
      <AppText color="muted">{t('booking.concernsHint')}</AppText>
      {CONCERNS.map((c) => (
        <OptionCard key={c} multi title={t(`booking.concern.${c}`)} selected={draft.concerns.includes(c)} onPress={() => toggle(c)} />
      ))}
      {draft.concerns.includes('other') ? (
        <TextField label={t('booking.concernOther')} value={draft.concernsOther} onChangeText={(v) => patch({ concernsOther: v })} maxLength={500} />
      ) : null}
    </View>
  );
}
