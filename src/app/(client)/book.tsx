import { useLocalSearchParams } from 'expo-router';
import { useEffect, useState } from 'react';
import { StyleSheet, View } from 'react-native';
import { SegmentedControl } from '../../components/SegmentedControl';
import { BookingFlow } from '../../features/booking/BookingFlow';
import { MyBookings } from '../../features/booking/MyBookings';
import { useI18n } from '../../lib/i18n';
import { colors, spacing } from '../../theme';

type View_ = 'new' | 'bookings';

// Two views in one tab: "New booking" (the stepper) and "My bookings".
// Both stay mounted, so a half-filled booking is not lost when you peek at your bookings.
export default function BookScreen() {
  const { t } = useI18n();
  const params = useLocalSearchParams<{ view?: string }>();
  const [view, setView] = useState<View_>('new');
  const [round, setRound] = useState(0); // bumping it reloads the bookings list

  const change = (next: View_) => {
    if (next === 'bookings') setRound((n) => n + 1);
    setView(next);
  };

  useEffect(() => {
    if (params.view === 'bookings') change('bookings');
  }, [params.view]);

  return (
    <View style={styles.root}>
      <View style={styles.tabs}>
        <SegmentedControl
          value={view}
          onChange={(v) => change(v as View_)}
          options={[
            { value: 'new', label: t('booking.tabNew') },
            { value: 'bookings', label: t('bookings.title') },
          ]}
        />
      </View>
      <View style={[styles.pane, view !== 'new' && styles.hidden]}>
        <BookingFlow onViewBookings={() => change('bookings')} />
      </View>
      <View style={[styles.pane, view !== 'bookings' && styles.hidden]}>
        <MyBookings key={round} onBookNew={() => change('new')} />
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.cream },
  tabs: { padding: spacing.lg, paddingBottom: spacing.sm, width: '100%', maxWidth: 640, alignSelf: 'center' },
  pane: { flex: 1 },
  hidden: { display: 'none' },
});
