import { useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';

export type Service = { id: string; name_en: string; name_fr: string; duration_minutes: number };
export const serviceName = (s: { name_en: string; name_fr: string }, lang: string) => (lang === 'fr' ? s.name_fr : s.name_en);

export function useServices() {
  const [list, setList] = useState<Service[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(false);

  useEffect(() => {
    let cancelled = false;
    supabase
      .from('services')
      .select('id, name_en, name_fr, duration_minutes')
      .eq('active', true)
      .order('sort_order')
      .then(({ data, error: err }) => {
        if (cancelled) return;
        if (err) setError(true);
        else setList((data ?? []) as Service[]);
        setLoading(false);
      });
    return () => {
      cancelled = true;
    };
  }, []);

  return { list, loading, error };
}
