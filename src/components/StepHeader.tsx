import { StyleSheet, View } from 'react-native';
import { useI18n } from '../lib/i18n';
import { colors, spacing } from '../theme';
import { AppText } from './AppText';
import { IconButton } from './IconButton';

type Props = { title: string; step: number; total: number; onBack?: () => void };

// Back button, "Step 3 of 8", the step title and a segmented progress bar.
export function StepHeader({ title, step, total, onBack }: Props) {
  const { t } = useI18n();
  return (
    <View style={{ gap: spacing.md }}>
      <View style={styles.row}>
        {onBack ? <IconButton icon="chevronLeft" label={t('common.back')} onPress={onBack} color={colors.plum} /> : null}
        <View style={{ flex: 1 }}>
          <AppText variant="caption" color="muted">
            {t('booking.progress', { current: step, total })}
          </AppText>
          <AppText variant="h2" color="plumDark">
            {title}
          </AppText>
        </View>
      </View>
      <View style={styles.bar} accessibilityRole="progressbar" accessibilityValue={{ min: 0, max: total, now: step }}>
        {Array.from({ length: total }, (_, i) => (
          <View key={i} style={[styles.seg, i < step && styles.segOn]} />
        ))}
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  row: { flexDirection: 'row', alignItems: 'center', gap: spacing.sm },
  bar: { flexDirection: 'row', gap: 4 },
  seg: { flex: 1, height: 4, borderRadius: 2, backgroundColor: colors.creamDark },
  segOn: { backgroundColor: colors.plum },
});
