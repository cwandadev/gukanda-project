-- =====================================================================
-- GUKANDA 006: booking (open slots, book, cancel, reschedule, my appointments)
-- Run AFTER 005. One transaction: all or nothing.
-- Why functions: clients may NOT write appointments directly. They call these functions, which
-- run with the database owner's rights but check everything themselves (who you are, whether
-- the slot is really free, the notice rule) so the rules cannot be skipped from the app.
-- =====================================================================
begin;

-- ---------------------------------------------------------------------
-- 1) one more business rule: how long before the start a NEW booking is still allowed
-- ---------------------------------------------------------------------
alter table public.business_settings
  add column booking_lead_hours int not null default 2 check (booking_lead_hours between 0 and 168);
grant update (booking_lead_hours) on public.business_settings to authenticated;

-- ---------------------------------------------------------------------
-- 2) flags computed by the database (the app cannot set or fake them)
--    client_intake.is_minor       : under 18 on the day of saving
--    health_screening.needs_review: at least one "yes" -> the practitioner reviews before the session
-- ---------------------------------------------------------------------
alter table public.client_intake add column is_minor boolean not null default false;
alter table public.health_screening add column needs_review boolean not null default false;

create or replace function private.validate_intake()
returns trigger language plpgsql set search_path = '' as $$
declare
  v_today date := (now() at time zone (select timezone from public.business_settings))::date;
begin
  if new.date_of_birth > v_today or new.date_of_birth < date '1900-01-01' then
    raise exception 'invalid date of birth' using errcode = '23514';
  end if;
  new.is_minor := age(v_today, new.date_of_birth) < interval '18 years';
  if new.is_minor and coalesce(btrim(new.guardian_name), '') = '' then
    raise exception 'guardian name is required for clients under 18' using errcode = '23514';
  end if;
  return new;
end $$;

create function private.flag_screening()
returns trigger language plpgsql set search_path = '' as $$
begin
  new.needs_review :=
       coalesce(new.answers ->> 'pregnancy', '') = 'true'
    or coalesce(new.answers ->> 'recent_surgery', '') = 'true'
    or coalesce(new.answers ->> 'fractures', '') = 'true'
    or coalesce(new.answers ->> 'blood_clots', '') = 'true'
    or coalesce(new.answers ->> 'medications', '') = 'true'
    or coalesce(new.answers ->> 'other', '') = 'true';
  return new;
end $$;
revoke execute on function private.flag_screening() from public;
create trigger health_screening_flag before insert or update on public.health_screening
  for each row execute function private.flag_screening();

-- the treatment consent is its own type now
alter table public.consents drop constraint consents_consent_type_check;
alter table public.consents add constraint consents_consent_type_check
  check (consent_type in ('terms', 'privacy', 'health_data', 'assessment', 'guardian', 'treatment'));

-- ---------------------------------------------------------------------
-- 3) open_slots: every bookable start time. The ONE place that knows the rules:
--    weekly hours (business time zone) + service length + the slot grid, minus time off,
--    minus existing non-cancelled appointments, minus anything sooner than the lead time
--    or beyond the booking horizon. "security definer" because a client must not be able to
--    read other clients' appointments, yet the slots must account for them.
--    p_exclude = an appointment to ignore (used when moving that very appointment).
-- ---------------------------------------------------------------------
create function private.open_slots(
  p_service uuid, p_practitioner uuid, p_from date, p_to date, p_exclude uuid default null
)
returns table (practitioner_id uuid, starts_at timestamptz, ends_at timestamptz, local_date date)
language sql stable security definer set search_path = '' as $$
  with cfg as (
    select bs.timezone as tz, bs.slot_step_minutes as step, bs.booking_horizon_days as horizon, bs.booking_lead_hours as lead
    from public.business_settings bs
  ),
  svc as (
    select s.duration_minutes as dur from public.services s where s.id = p_service and s.active
  ),
  bounds as (
    select greatest(p_from, (now() at time zone cfg.tz)::date) as d_from,
           least(p_to, (now() at time zone cfg.tz)::date + cfg.horizon, p_from + 120) as d_to
    from cfg
  ),
  days as (
    select d::date as day from bounds, generate_series(bounds.d_from, bounds.d_to, interval '1 day') d
  ),
  cand as (
    select a.practitioner_id, days.day, days.day + make_interval(mins => m) as local_start, svc.dur, cfg.tz
    from days
    cross join cfg
    cross join svc
    join public.availability a on a.weekday = extract(dow from days.day)::smallint
    join public.profiles pr on pr.id = a.practitioner_id and pr.role = 'practitioner'
    cross join lateral generate_series(
      (ceil(extract(epoch from a.start_time) / 60.0 / cfg.step) * cfg.step)::int,
      (extract(epoch from a.end_time) / 60)::int - svc.dur,
      cfg.step
    ) as m
    where p_practitioner is null or a.practitioner_id = p_practitioner
  ),
  slots as (
    select distinct c.practitioner_id,
           (c.local_start at time zone c.tz) as s_start,
           (c.local_start at time zone c.tz) + make_interval(mins => c.dur) as s_end,
           c.day as s_day
    from cand c
  )
  select s.practitioner_id, s.s_start, s.s_end, s.s_day
  from slots s
  cross join cfg
  where s.s_start >= now() + make_interval(hours => cfg.lead)
    and not exists (
      select 1 from public.time_off t
      where t.practitioner_id = s.practitioner_id
        and tstzrange(t.starts_at, t.ends_at, '[)') && tstzrange(s.s_start, s.s_end, '[)')
    )
    and not exists (
      select 1 from public.appointments ap
      where ap.practitioner_id = s.practitioner_id
        and ap.status <> 'cancelled'
        and (p_exclude is null or ap.id <> p_exclude)
        and tstzrange(ap.starts_at, ap.ends_at, '[)') && tstzrange(s.s_start, s.s_end, '[)')
    )
  order by s.s_start, s.practitioner_id
$$;
revoke execute on function private.open_slots(uuid, uuid, date, date, uuid) from public;
grant execute on function private.open_slots(uuid, uuid, date, date, uuid) to authenticated;

-- What the app calls. (p_exclude only counts if the caller can see that appointment.)
create function public.get_available_days(
  p_service uuid, p_practitioner uuid, p_from date, p_to date, p_exclude uuid default null
)
returns table (day date) language sql stable set search_path = '' as $$
  select distinct o.local_date
  from private.open_slots(p_service, p_practitioner, p_from, p_to,
         (select a.id from public.appointments a where a.id = p_exclude)) o
  order by 1
$$;

create function public.get_available_slots(
  p_service uuid, p_practitioner uuid, p_date date, p_exclude uuid default null
)
returns table (practitioner_id uuid, starts_at timestamptz) language sql stable set search_path = '' as $$
  select o.practitioner_id, o.starts_at
  from private.open_slots(p_service, p_practitioner, p_date, p_date,
         (select a.id from public.appointments a where a.id = p_exclude)) o
  order by 2, 1
$$;
revoke execute on function public.get_available_days(uuid, uuid, date, date, uuid) from public, anon;
revoke execute on function public.get_available_slots(uuid, uuid, date, uuid) from public, anon;
grant execute on function public.get_available_days(uuid, uuid, date, date, uuid) to authenticated;
grant execute on function public.get_available_slots(uuid, uuid, date, uuid) to authenticated;

-- ---------------------------------------------------------------------
-- 4) book_appointment: the whole booking in ONE transaction.
--    Checks it is a client, the slot is really free (and picks a practitioner for "any"),
--    then saves appointment + assignment + intake + health screening + consents together.
--    If anything fails, nothing is saved. Error messages are short codes the app translates.
--    p_intake    {full_name, date_of_birth, guardian_name, concerns[], concerns_other, issue_duration,
--                 aggravating_factor, activity_level, injuries}
--    p_screening {version, answers:{pregnancy,recent_surgery,fractures,blood_clots,medications,other,details}}
--    p_consents  {version, accepted:["treatment","privacy"(,"guardian")]}
-- ---------------------------------------------------------------------
create function public.book_appointment(
  p_service uuid, p_practitioner uuid, p_starts_at timestamptz,
  p_intake jsonb, p_screening jsonb, p_consents jsonb, p_language text
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := (select auth.uid());
  v_tz text;
  v_dur int;
  v_ends timestamptz;
  v_prac uuid;
  v_appt uuid;
  v_day date;
  v_dob date;
  v_guardian text;
  v_minor boolean;
  v_consents text[];
  v_name text;
begin
  if v_me is null or private.my_role() is distinct from 'client' then
    raise exception 'not_a_client' using errcode = '42501';
  end if;
  if p_language not in ('en', 'fr')
     or jsonb_typeof(p_intake) is distinct from 'object'
     or jsonb_typeof(p_screening) is distinct from 'object'
     or jsonb_typeof(p_consents) is distinct from 'object' then
    raise exception 'invalid_input' using errcode = '22023';
  end if;

  select bs.timezone into v_tz from public.business_settings bs;
  select s.duration_minutes into v_dur from public.services s where s.id = p_service and s.active;
  if v_dur is null then raise exception 'invalid_input' using errcode = '22023'; end if;
  v_ends := p_starts_at + make_interval(mins => v_dur);
  v_day := (p_starts_at at time zone v_tz)::date;

  -- age and guardian
  begin
    v_dob := (p_intake ->> 'date_of_birth')::date;
  exception when others then
    raise exception 'invalid_input' using errcode = '22023';
  end;
  if v_dob is null then raise exception 'invalid_input' using errcode = '22023'; end if;
  v_minor := age((now() at time zone v_tz)::date, v_dob) < interval '18 years';
  v_guardian := nullif(btrim(p_intake ->> 'guardian_name'), '');
  if v_minor and v_guardian is null then
    raise exception 'guardian_required' using errcode = '23514';
  end if;

  -- consents: treatment + privacy always, guardian too for under 18
  select coalesce(array_agg(x), '{}') into v_consents from jsonb_array_elements_text(p_consents -> 'accepted') x;
  if not (v_consents @> array['treatment', 'privacy'])
     or (v_minor and not (v_consents @> array['guardian'])) then
    raise exception 'consent_required' using errcode = '23514';
  end if;

  -- is the slot really open? For "any practitioner" pick one: first the client's own practitioner
  -- (continuity), then the one with the fewest upcoming appointments.
  select o.practitioner_id into v_prac
  from private.open_slots(p_service, p_practitioner, v_day, v_day) o
  where o.starts_at = p_starts_at
  order by
    exists (select 1 from public.practitioner_clients pc where pc.practitioner_id = o.practitioner_id and pc.client_id = v_me) desc,
    (select count(*) from public.appointments a where a.practitioner_id = o.practitioner_id and a.status = 'booked' and a.starts_at >= now()),
    o.practitioner_id
  limit 1;
  if v_prac is null then raise exception 'slot_taken' using errcode = 'P0001'; end if;

  if exists (
    select 1 from public.appointments a
    where a.client_id = v_me and a.status <> 'cancelled'
      and tstzrange(a.starts_at, a.ends_at, '[)') && tstzrange(p_starts_at, v_ends, '[)')
  ) then
    raise exception 'client_busy' using errcode = 'P0001';
  end if;

  v_name := left(btrim(coalesce(p_intake ->> 'full_name', '')), 120);
  if v_name <> '' then update public.profiles set full_name = v_name where id = v_me; end if;

  -- the database itself also refuses an overlap (two people picking the same slot at once)
  begin
    insert into public.appointments (client_id, practitioner_id, service_id, starts_at, ends_at)
    values (v_me, v_prac, p_service, p_starts_at, v_ends)
    returning id into v_appt;
  exception when exclusion_violation then
    raise exception 'slot_taken' using errcode = 'P0001';
  end;

  insert into public.practitioner_clients (practitioner_id, client_id, assigned_by)
  values (v_prac, v_me, v_me)
  on conflict do nothing;

  insert into public.client_intake
    (client_id, date_of_birth, guardian_name, concerns, concerns_other, issue_duration, aggravating_factor, activity_level, injuries)
  values (
    v_me, v_dob, v_guardian,
    coalesce(array(select jsonb_array_elements_text(p_intake -> 'concerns')), '{}'),
    nullif(btrim(p_intake ->> 'concerns_other'), ''),
    nullif(p_intake ->> 'issue_duration', ''),
    nullif(btrim(p_intake ->> 'aggravating_factor'), ''),
    nullif(p_intake ->> 'activity_level', ''),
    nullif(btrim(p_intake ->> 'injuries'), '')
  )
  on conflict (client_id) do update set
    date_of_birth = excluded.date_of_birth, guardian_name = excluded.guardian_name,
    concerns = excluded.concerns, concerns_other = excluded.concerns_other,
    issue_duration = excluded.issue_duration, aggravating_factor = excluded.aggravating_factor,
    activity_level = excluded.activity_level, injuries = excluded.injuries;

  insert into public.health_screening (client_id, appointment_id, question_set_version, answers)
  values (v_me, v_appt, left(coalesce(p_screening ->> 'version', 'v1'), 40), coalesce(p_screening -> 'answers', '{}'::jsonb));

  insert into public.consents (client_id, consent_type, text_version, language)
  select v_me, c, left(coalesce(p_consents ->> 'version', 'v0'), 40), p_language from unnest(v_consents) c;

  return jsonb_build_object('appointment_id', v_appt, 'practitioner_id', v_prac, 'starts_at', p_starts_at, 'ends_at', v_ends);
end $$;
revoke execute on function public.book_appointment(uuid, uuid, timestamptz, jsonb, jsonb, jsonb, text) from public, anon;
grant execute on function public.book_appointment(uuid, uuid, timestamptz, jsonb, jsonb, jsonb, text) to authenticated;

-- ---------------------------------------------------------------------
-- 5) cancel_appointment: the client within the notice rule; staff (admin / the practitioner) any time.
-- ---------------------------------------------------------------------
create function public.cancel_appointment(p_appointment uuid, p_reason text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := (select auth.uid());
  a public.appointments;
  v_staff boolean;
  v_notice int;
begin
  select * into a from public.appointments where id = p_appointment for update;
  if not found then raise exception 'not_found' using errcode = 'P0002'; end if;
  v_staff := private.is_admin() or (a.practitioner_id = v_me and private.my_role() = 'practitioner');
  if not v_staff and a.client_id is distinct from v_me then
    raise exception 'not_found' using errcode = 'P0002';   -- do not reveal that it exists
  end if;
  if a.status <> 'booked' then raise exception 'not_cancellable' using errcode = 'P0001'; end if;
  if not v_staff then
    select bs.cancel_notice_hours into v_notice from public.business_settings bs;
    if a.starts_at - now() < make_interval(hours => v_notice) then
      raise exception 'too_late' using errcode = 'P0001';
    end if;
  end if;
  update public.appointments
     set status = 'cancelled', cancelled_at = now(), cancelled_by = v_me,
         cancel_reason = left(nullif(btrim(p_reason), ''), 500)
   where id = p_appointment;
end $$;
revoke execute on function public.cancel_appointment(uuid, text) from public, anon;
grant execute on function public.cancel_appointment(uuid, text) to authenticated;

-- ---------------------------------------------------------------------
-- 6) reschedule_appointment: same practitioner and length, a new OPEN slot. The reschedule
--    history row is written by the trigger from chunk 3 (who changed it, old and new time).
-- ---------------------------------------------------------------------
create function public.reschedule_appointment(p_appointment uuid, p_new_starts_at timestamptz)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := (select auth.uid());
  a public.appointments;
  v_staff boolean;
  v_notice int;
  v_tz text;
  v_day date;
  v_new_end timestamptz;
begin
  select * into a from public.appointments where id = p_appointment for update;
  if not found then raise exception 'not_found' using errcode = 'P0002'; end if;
  v_staff := private.is_admin() or (a.practitioner_id = v_me and private.my_role() = 'practitioner');
  if not v_staff and a.client_id is distinct from v_me then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  if a.status <> 'booked' then raise exception 'not_reschedulable' using errcode = 'P0001'; end if;
  if not v_staff then
    select bs.cancel_notice_hours into v_notice from public.business_settings bs;
    if a.starts_at - now() < make_interval(hours => v_notice) then
      raise exception 'too_late' using errcode = 'P0001';
    end if;
  end if;
  if p_new_starts_at = a.starts_at then raise exception 'same_time' using errcode = 'P0001'; end if;

  select bs.timezone into v_tz from public.business_settings bs;
  v_day := (p_new_starts_at at time zone v_tz)::date;
  if not exists (
    select 1 from private.open_slots(a.service_id, a.practitioner_id, v_day, v_day, a.id) o
    where o.starts_at = p_new_starts_at
  ) then
    raise exception 'slot_taken' using errcode = 'P0001';
  end if;

  v_new_end := p_new_starts_at + (a.ends_at - a.starts_at);
  if exists (
    select 1 from public.appointments x
    where x.client_id = a.client_id and x.id <> a.id and x.status <> 'cancelled'
      and tstzrange(x.starts_at, x.ends_at, '[)') && tstzrange(p_new_starts_at, v_new_end, '[)')
  ) then
    raise exception 'client_busy' using errcode = 'P0001';
  end if;

  begin
    update public.appointments set starts_at = p_new_starts_at, ends_at = v_new_end where id = a.id;
  exception when exclusion_violation then
    raise exception 'slot_taken' using errcode = 'P0001';
  end;
  return jsonb_build_object('appointment_id', a.id, 'starts_at', p_new_starts_at, 'ends_at', v_new_end);
end $$;
revoke execute on function public.reschedule_appointment(uuid, timestamptz) from public, anon;
grant execute on function public.reschedule_appointment(uuid, timestamptz) to authenticated;

-- ---------------------------------------------------------------------
-- 7) my_appointments: the caller's own appointments with readable names.
--    (security definer so a deactivated service or a staff profile never hides a booking;
--     it only ever returns rows where the client is the caller.)
-- ---------------------------------------------------------------------
create function public.my_appointments()
returns table (
  id uuid, starts_at timestamptz, ends_at timestamptz, status public.appointment_status,
  practitioner_id uuid, practitioner_name text, service_id uuid,
  service_name_en text, service_name_fr text, duration_minutes int
)
language sql stable security definer set search_path = '' as $$
  select a.id, a.starts_at, a.ends_at, a.status, a.practitioner_id, p.full_name, a.service_id,
         s.name_en, s.name_fr, s.duration_minutes
  from public.appointments a
  join public.profiles p on p.id = a.practitioner_id
  join public.services s on s.id = a.service_id
  where a.client_id = (select auth.uid())
  order by a.starts_at desc
  limit 200
$$;
revoke execute on function public.my_appointments() from public, anon;
grant execute on function public.my_appointments() to authenticated;

commit;
