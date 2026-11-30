// The caller's own appointments, with readable names (database function my_appointments).
import { useCallback, useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';

export type Appt = {
  id: string;
  starts_at: string;
  ends_at: string;
  status: 'booked' | 'cancelled' | 'completed';
  practitioner_id: string;
  practitioner_name: string;
  service_id: string;
  service_name_en: string;
  service_name_fr: string;
  duration_minutes: number;
};

/** Booked and not over yet. */
export const isUpcoming = (a: Appt, now = Date.now()) => a.status === 'booked' && new Date(a.ends_at).getTime() >= now;

export function useMyBookings() {
  const [rows, setRows] = useState<Appt[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(false);

  const reload = useCallback(async () => {
    const { data, error: err } = await supabase.rpc('my_appointments');
    if (err) setError(true);
    else {
      setRows((data ?? []) as Appt[]);
      setError(false);
    }
    setLoading(false);
  }, []);

  useEffect(() => {
    void reload();
  }, [reload]);

  return { rows, loading, error, reload };
}
