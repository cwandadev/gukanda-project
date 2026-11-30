import { View } from 'react-native';
import { useI18n } from '../lib/i18n';
import { formatDateStr } from '../lib/time';
import { spacing } from '../theme';
import { AppText } from './AppText';
import { Select } from './Select';

type Props = {
  label: string;
  day: string;
  month: string;
  year: string;
  onChange: (part: 'day' | 'month' | 'year', value: string) => void;
};

const DAYS = Array.from({ length: 31 }, (_, i) => ({ value: String(i + 1), label: String(i + 1) }));

// Date of birth as three dropdowns (a calendar would take hundreds of taps to reach 1990).
export function DobField({ label, day, month, year, onChange }: Props) {
  const { t, lang } = useI18n();
  const months = Array.from({ length: 12 }, (_, i) => ({
    value: String(i + 1),
    label: formatDateStr(`2000-${String(i + 1).padStart(2, '0')}-01`, lang, { month: 'long' }),
  }));
  const thisYear = new Date().getFullYear();
  const years = Array.from({ length: thisYear - 1899 }, (_, i) => ({ value: String(thisYear - i), label: String(thisYear - i) }));

  return (
    <View style={{ gap: spacing.xs }}>
      <AppText variant="label">{label}</AppText>
      <View style={{ flexDirection: 'row', gap: spacing.sm }}>
        <Select compact title={t('booking.day')} placeholder={t('booking.day')} value={day || null} options={DAYS} onChange={(v) => onChange('day', v)} />
        <Select compact title={t('booking.month')} placeholder={t('booking.month')} value={month || null} options={months} onChange={(v) => onChange('month', v)} />
        <Select compact title={t('booking.year')} placeholder={t('booking.year')} value={year || null} options={years} onChange={(v) => onChange('year', v)} />
      </View>
    </View>
  );
}
