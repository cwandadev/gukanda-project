import { Pressable, StyleSheet, View } from 'react-native';
import { colors, spacing } from '../theme';
import { AppText } from './AppText';
import { Icon } from './Icon';

type Props = { checked: boolean; onChange: (v: boolean) => void; label: string };

export function Checkbox({ checked, onChange, label }: Props) {
  return (
    <Pressable onPress={() => onChange(!checked)} accessibilityRole="checkbox" aria-checked={checked} accessibilityLabel={label} style={styles.row}>
      <View style={[styles.box, checked && styles.on]}>{checked ? <Icon name="check" size={16} color={colors.onPlum} /> : null}</View>
      <AppText variant="bodyMedium" style={{ flex: 1 }}>
        {label}
      </AppText>
    </Pressable>
  );
}

const styles = StyleSheet.create({
  row: { flexDirection: 'row', alignItems: 'center', gap: spacing.md, minHeight: 44 },
  box: { width: 24, height: 24, borderRadius: 7, borderWidth: 1.5, borderColor: colors.muted, alignItems: 'center', justifyContent: 'center', backgroundColor: colors.white },
  on: { backgroundColor: colors.plum, borderColor: colors.plum },
});
