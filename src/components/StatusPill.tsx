import { StyleSheet, View } from 'react-native';
import { colors, radius, spacing } from '../theme';
import { AppText } from './AppText';

type Tone = 'booked' | 'completed' | 'cancelled' | 'review';
const LOOK: Record<Tone, { bg: string; fg: keyof typeof colors }> = {
  booked: { bg: colors.plumSoft, fg: 'plum' },
  completed: { bg: colors.successSoft, fg: 'success' },
  cancelled: { bg: colors.creamDark, fg: 'muted' },
  review: { bg: colors.warningSoft, fg: 'warning' },
};

// Small coloured label, e.g. "Booked".
export function StatusPill({ tone, label }: { tone: Tone; label: string }) {
  const look = LOOK[tone];
  return (
    <View style={[styles.pill, { backgroundColor: look.bg }]}>
      <AppText variant="caption" color={look.fg}>
        {label}
      </AppText>
    </View>
  );
}

const styles = StyleSheet.create({ pill: { alignSelf: 'flex-start', paddingHorizontal: spacing.sm + 2, paddingVertical: 3, borderRadius: radius.pill } });
