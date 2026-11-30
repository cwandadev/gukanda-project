import { View } from 'react-native';
import { Banner } from '../../../components/Banner';
import { DobField } from '../../../components/DobField';
import { TextField } from '../../../components/TextField';
import { useI18n } from '../../../lib/i18n';
import { spacing } from '../../../theme';
import type { StepProps } from './types';

export function DetailsStep({ draft, patch, minor }: StepProps) {
  const { t } = useI18n();
  return (
    <View style={{ gap: spacing.md }}>
      <TextField label={t('booking.fullName')} value={draft.fullName} onChangeText={(v) => patch({ fullName: v })} autoComplete="name" maxLength={120} />
      <DobField
        label={t('booking.dob')}
        day={draft.dobDay}
        month={draft.dobMonth}
        year={draft.dobYear}
        onChange={(part, v) => patch(part === 'day' ? { dobDay: v } : part === 'month' ? { dobMonth: v } : { dobYear: v })}
      />
      {minor ? (
        <>
          <Banner tone="warning">{t('booking.minorNotice')}</Banner>
          <TextField label={t('booking.guardianName')} value={draft.guardianName} onChangeText={(v) => patch({ guardianName: v })} maxLength={120} />
        </>
      ) : null}
    </View>
  );
}
