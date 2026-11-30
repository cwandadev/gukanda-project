import { View } from 'react-native';
import { AppText } from '../../../components/AppText';
import { Banner } from '../../../components/Banner';
import { Card } from '../../../components/Card';
import { SegmentedControl } from '../../../components/SegmentedControl';
import { TextField } from '../../../components/TextField';
import { useI18n } from '../../../lib/i18n';
import { spacing } from '../../../theme';
import { SCREENING_KEYS, anyYes } from '../validation';
import type { StepProps } from './types';

export function ScreeningStep({ draft, patch }: StepProps) {
  const { t } = useI18n();
  const answer = (k: (typeof SCREENING_KEYS)[number], yes: boolean) => patch({ screening: { ...draft.screening, [k]: yes } });
  return (
    <View style={{ gap: spacing.md }}>
      <AppText color="muted">{t('booking.screeningIntro')}</AppText>
      {SCREENING_KEYS.map((k) => {
        const v = draft.screening[k];
        return (
          <Card key={k} style={{ gap: spacing.sm + 4 }}>
            <AppText variant="bodyMedium">{t(`booking.screening.${k}`)}</AppText>
            <SegmentedControl
              value={v === null ? '' : v ? 'yes' : 'no'}
              onChange={(x) => answer(k, x === 'yes')}
              options={[
                { value: 'yes', label: t('common.yes') },
                { value: 'no', label: t('common.no') },
              ]}
            />
          </Card>
        );
      })}
      {anyYes(draft) ? (
        <>
          <Banner tone="warning">{t('booking.reviewNotice')}</Banner>
          <TextField label={t('booking.screeningDetails')} hint={t('booking.optional')} value={draft.screeningDetails} onChangeText={(v) => patch({ screeningDetails: v })} multiline maxLength={1000} />
        </>
      ) : null}
    </View>
  );
}
