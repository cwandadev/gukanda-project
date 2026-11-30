import { Pressable, StyleSheet } from 'react-native';
import { colors, radius, spacing } from '../theme';
import { AppText } from './AppText';

type Props = { label: string; sublabel?: string; selected: boolean; onPress: () => void };

// A pill for picking a day or a time.
export function ChoiceChip({ label, sublabel, selected, onPress }: Props) {
  return (
    <Pressable onPress={onPress} accessibilityRole="button" aria-selected={selected} style={[styles.chip, selected && styles.on]}>
      {sublabel ? (
        <AppText variant="caption" color={selected ? 'onPlum' : 'muted'}>
          {sublabel}
        </AppText>
      ) : null}
      <AppText variant="bodyMedium" color={selected ? 'onPlum' : 'ink'}>
        {label}
      </AppText>
    </Pressable>
  );
}

const styles = StyleSheet.create({
  chip: { minWidth: 72, alignItems: 'center', justifyContent: 'center', paddingHorizontal: spacing.md, paddingVertical: spacing.sm, borderRadius: radius.md, borderWidth: 1.5, borderColor: colors.border, backgroundColor: colors.white },
  on: { backgroundColor: colors.plum, borderColor: colors.plum },
});
