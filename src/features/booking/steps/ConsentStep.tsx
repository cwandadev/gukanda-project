import { View } from 'react-native';
import { AppText } from '../../../components/AppText';
import { Card } from '../../../components/Card';
import { Checkbox } from '../../../components/Checkbox';
import { useI18n } from '../../../lib/i18n';
import { spacing } from '../../../theme';
import { CONSENT_VERSION } from '../validation';
import type { StepProps } from './types';

type Kind = 'treatment' | 'privacy' | 'guardian';

// A separate screen: each consent has its own text and its own checkbox. Saved with a server timestamp,
// the language and the text version (CONSENT_VERSION).
export function ConsentStep({ draft, patch, minor }: StepProps) {
  const { t } = useI18n();
  const kinds: Kind[] = minor ? ['treatment', 'privacy', 'guardian'] : ['treatment', 'privacy'];
  return (
    <View style={{ gap: spacing.md }}>
      <AppText color="muted">{t('booking.consentIntro')}</AppText>
      {kinds.map((k) => (
        <Card key={k} style={{ gap: spacing.sm + 4 }}>
          <AppText variant="h3">{t(`booking.consent.${k}.title`)}</AppText>
          <AppText color="muted">{t(`booking.consent.${k}.body`)}</AppText>
          <Checkbox
            label={t('booking.consent.accept')}
            checked={draft.consents[k]}
            onChange={(v) => patch({ consents: { ...draft.consents, [k]: v } })}
          />
        </Card>
      ))}
      <AppText variant="caption" color="muted">
        {t('booking.consent.version', { v: CONSENT_VERSION })}
      </AppText>
    </View>
  );
}
