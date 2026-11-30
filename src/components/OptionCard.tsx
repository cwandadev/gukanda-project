import type { ReactNode } from 'react';
import { Pressable, StyleSheet, View } from 'react-native';
import { colors, radius, spacing } from '../theme';
import { AppText } from './AppText';
import { Icon } from './Icon';

type Props = {
  title: string;
  subtitle?: string;
  selected: boolean;
  onPress: () => void;
  multi?: boolean; // square tick box (several can be chosen) instead of a round one
  leading?: ReactNode; // e.g. an avatar
};

// A big tappable choice card with a check mark when selected.
export function OptionCard({ title, subtitle, selected, onPress, multi, leading }: Props) {
  return (
    <Pressable
      onPress={onPress}
      accessibilityRole={multi ? 'checkbox' : 'radio'}
      aria-checked={selected}
      style={[styles.card, selected && styles.selected]}
    >
      {leading}
      <View style={{ flex: 1 }}>
        <AppText variant="bodyMedium">{title}</AppText>
        {subtitle ? (
          <AppText variant="small" color="muted">
            {subtitle}
          </AppText>
        ) : null}
      </View>
      <View style={[styles.mark, multi && styles.markSquare, selected && styles.markOn]}>
        {selected ? <Icon name="check" size={16} color={colors.onPlum} /> : null}
      </View>
    </Pressable>
  );
}

const styles = StyleSheet.create({
  card: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: spacing.md,
    padding: spacing.md,
    minHeight: 64,
    backgroundColor: colors.white,
    borderWidth: 1.5,
    borderColor: colors.border,
    borderRadius: radius.lg - 4,
  },
  selected: { borderColor: colors.plum, backgroundColor: colors.plumTint },
  mark: { width: 24, height: 24, borderRadius: radius.pill, borderWidth: 1.5, borderColor: colors.border, alignItems: 'center', justifyContent: 'center', backgroundColor: colors.white },
  markSquare: { borderRadius: 7 },
  markOn: { backgroundColor: colors.plum, borderColor: colors.plum },
});
