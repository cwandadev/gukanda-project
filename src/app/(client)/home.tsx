import { useRouter, type Href } from 'expo-router';
import { StyleSheet, View } from 'react-native';
import { AppText } from '../../components/AppText';
import { Button } from '../../components/Button';
import { Card } from '../../components/Card';
import { Screen } from '../../components/Screen';
import { isUpcoming, useMyBookings } from '../../features/booking/useMyBookings';
import { serviceName } from '../../features/booking/useServices';
import { useAuth } from '../../lib/auth';
import { useBusinessSettings } from '../../lib/business';
import { useI18n } from '../../lib/i18n';
import { DEFAULT_TIMEZONE, formatWhen } from '../../lib/time';
import { colors, radius, spacing } from '../../theme';

const STEPS = ['home.step1', 'home.step2', 'home.step3'] as const;

export default function Home() {
  const { t, lang } = useI18n();
  const { profile } = useAuth();
  const { settings } = useBusinessSettings();
  const { rows } = useMyBookings();
  const router = useRouter();
  const first = profile?.full_name.trim().split(/\s+/)[0];
  const tz = settings?.timezone ?? DEFAULT_TIMEZONE;
  const next = rows.filter((a) => isUpcoming(a)).sort((a, b) => a.starts_at.localeCompare(b.starts_at))[0];

  return (
    <Screen title={first ? t('home.greeting', { name: first }) : t('home.greetingNoName')} subtitle={t('home.subtitle')}>
      {next ? (
        <View style={styles.hero}>
          <AppText variant="overline" color="onPlum" style={{ opacity: 0.8 }}>
            {t('home.nextTitle')}
          </AppText>
          <AppText variant="h2" color="onPlum">
            {serviceName({ name_en: next.service_name_en, name_fr: next.service_name_fr }, lang)}
          </AppText>
          <AppText color="onPlum" style={{ opacity: 0.9 }}>
            {formatWhen(next.starts_at, next.ends_at, lang, tz)}
          </AppText>
          {next.practitioner_name ? (
            <AppText color="onPlum" style={{ opacity: 0.9 }}>
              {t('bookings.with', { name: next.practitioner_name })}
            </AppText>
          ) : null}
          <View style={{ marginTop: spacing.sm }}>
            <Button variant="light" icon="calendarCheck" label={t('home.manage')} onPress={() => router.push('/book?view=bookings' as Href)} fullWidth={false} />
          </View>
        </View>
      ) : (
        <View style={styles.hero}>
          <AppText variant="overline" color="onPlum" style={{ opacity: 0.8 }}>
            {t('home.heroLabel')}
          </AppText>
          <AppText variant="h2" color="onPlum">
            {t('home.heroTitle')}
          </AppText>
          <AppText color="onPlum" style={{ opacity: 0.9 }}>
            {t('home.heroText')}
          </AppText>
          <View style={{ marginTop: spacing.sm }}>
            <Button variant="light" icon="calendarPlus" label={t('home.heroCta')} onPress={() => router.push('/book' as Href)} fullWidth={false} />
          </View>
        </View>
      )}

      <Card style={{ gap: spacing.md }}>
        <AppText variant="h3">{t('home.expectTitle')}</AppText>
        {STEPS.map((key, i) => (
          <View key={key} style={styles.step}>
            <View style={styles.num}>
              <AppText variant="label" color="plum">
                {i + 1}
              </AppText>
            </View>
            <AppText style={{ flex: 1 }}>{t(key)}</AppText>
          </View>
        ))}
      </Card>
    </Screen>
  );
}

const styles = StyleSheet.create({
  hero: { backgroundColor: colors.plum, borderRadius: radius.lg, padding: spacing.lg, gap: spacing.sm },
  step: { flexDirection: 'row', alignItems: 'center', gap: spacing.md },
  num: { width: 32, height: 32, borderRadius: radius.pill, backgroundColor: colors.plumSoft, alignItems: 'center', justifyContent: 'center' },
});
