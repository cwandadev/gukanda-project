-- =====================================================================
-- GUKANDA 900: SECURITY TEST. Safe to run any time, on the real project.
-- Paste the whole file in Supabase SQL Editor and press Run.
-- It creates fake users and fake data INSIDE a temporary block, acts as each
-- of them (client A, client B, two practitioners, an admin, a visitor), tries
-- to break the rules, then throws every fake row away. Nothing is left behind.
-- Read the result table: every row must say passed = true.
-- (Need to run it again? Just run it again.)
-- =====================================================================

-- ---- helpers: they act "as" a user by setting the same values Supabase sets for a real request ----
create function pg_temp.t_count(label text, uid uuid, rl text, q text, expected bigint) returns jsonb
language plpgsql as $$
declare n bigint;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', rl)::text, true);
  execute format('set local role %I', rl);
  begin
    execute q into n;
  exception when others then
    reset role; perform set_config('request.jwt.claims', '', true);
    return jsonb_build_object('test', label, 'passed', false, 'detail', 'ERROR: ' || sqlerrm);
  end;
  reset role; perform set_config('request.jwt.claims', '', true);
  return jsonb_build_object('test', label, 'passed', n = expected, 'detail', 'got ' || n || ', expected ' || expected);
end $$;

-- expects the statement to be REFUSED
create function pg_temp.t_refused(label text, uid uuid, rl text, q text) returns jsonb
language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', rl)::text, true);
  execute format('set local role %I', rl);
  begin
    execute q;
  exception when others then
    reset role; perform set_config('request.jwt.claims', '', true);
    return jsonb_build_object('test', label, 'passed', true, 'detail', 'refused: ' || sqlerrm);
  end;
  reset role; perform set_config('request.jwt.claims', '', true);
  return jsonb_build_object('test', label, 'passed', false, 'detail', 'WAS ALLOWED (should be refused)');
end $$;

-- expects the statement to WORK
create function pg_temp.t_allowed(label text, uid uuid, rl text, q text) returns jsonb
language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', rl)::text, true);
  execute format('set local role %I', rl);
  begin
    execute q;
  exception when others then
    reset role; perform set_config('request.jwt.claims', '', true);
    return jsonb_build_object('test', label, 'passed', false, 'detail', 'ERROR: ' || sqlerrm);
  end;
  reset role; perform set_config('request.jwt.claims', '', true);
  return jsonb_build_object('test', label, 'passed', true, 'detail', 'ok');
end $$;

-- expects the statement to be REFUSED with one exact error message (the codes the app translates)
create function pg_temp.t_refused_msg(label text, uid uuid, rl text, q text, expected text) returns jsonb
language plpgsql as $$
declare m text;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', rl)::text, true);
  execute format('set local role %I', rl);
  begin
    execute q;
  exception when others then
    m := sqlerrm;
    reset role; perform set_config('request.jwt.claims', '', true);
    return jsonb_build_object('test', label, 'passed', m = expected, 'detail', 'refused with: ' || m || case when m = expected then '' else ' (expected ' || expected || ')' end);
  end;
  reset role; perform set_config('request.jwt.claims', '', true);
  return jsonb_build_object('test', label, 'passed', false, 'detail', 'WAS ALLOWED (should be refused with ' || expected || ')');
end $$;

create function pg_temp.run_security_tests() returns table (test text, passed boolean, detail text)
language plpgsql as $fn$
declare
  r jsonb := '[]'::jsonb;
  ca uuid := gen_random_uuid();   -- client A
  cb uuid := gen_random_uuid();   -- client B
  pa uuid := gen_random_uuid();   -- practitioner assigned to A
  pq uuid := gen_random_uuid();   -- practitioner assigned to B only
  ad uuid := gen_random_uuid();   -- admin
  ex uuid := gen_random_uuid();   -- sneaky sign-up that asks to be admin
  svc uuid; appt_a uuid; appt_b uuid; asm uuid; asm2 uuid;
  t0 timestamptz := date_trunc('hour', now()) + interval '2 days';
  ids text;
  cc uuid := gen_random_uuid();   -- client C (becomes a minor in the tests)
  cd uuid := gen_random_uuid();   -- client D (books with "any practitioner")
  v_mon date; ts09 timestamptz; ts10 timestamptz; ts1030 timestamptz; ts11 timestamptz;
  j_adult text; j_minor text; j_minor_noguard text; j_scr_yes text; j_scr_no text; j_cons text; j_cons_g text;
  a_cb uuid; a_cc uuid; a_late uuid; a_cd_late uuid;
begin
  begin  -- everything below is rolled back at the end
    -- ---------- seed (as the database owner) ----------
    insert into auth.users (id, email, raw_user_meta_data) values
      (ca, 'a@test.invalid', '{}'), (cb, 'b@test.invalid', '{}'),
      (pa, 'pa@test.invalid', '{}'), (pq, 'pq@test.invalid', '{}'), (ad, 'ad@test.invalid', '{}'),
      (ex, 'ex@test.invalid', '{"role":"admin","full_name":"Sneaky"}');
    update public.business_settings set timezone = 'Europe/Paris';   -- rolled back with everything else
    update public.profiles set role = 'practitioner' where id in (pa, pq);
    update public.profiles set role = 'admin' where id = ad;
    insert into public.practitioner_clients (practitioner_id, client_id) values (pa, ca), (pq, cb);
    select id into svc from public.services order by sort_order limit 1;
    insert into public.appointments (client_id, practitioner_id, service_id, starts_at, ends_at)
      values (ca, pa, svc, t0, t0 + interval '1 hour') returning id into appt_a;
    insert into public.appointments (client_id, practitioner_id, service_id, starts_at, ends_at)
      values (cb, pq, svc, t0, t0 + interval '1 hour') returning id into appt_b;
    insert into public.client_intake (client_id, date_of_birth, concerns) values (ca, date '1990-01-01', '{neck}'), (cb, date '1991-01-01', '{lower_back}');
    insert into public.health_screening (client_id, question_set_version, answers) values (ca, 'v1', '{"fever":false}'), (cb, 'v1', '{"fever":true}');
    insert into public.consents (client_id, consent_type, text_version, language) values (ca, 'privacy', 'v1', 'en'), (cb, 'privacy', 'v1', 'en');
    insert into public.assessments (client_id, practitioner_id) values (ca, pa) returning id into asm;
    insert into public.assessments (client_id, practitioner_id) values (cb, pq) returning id into asm2;
    insert into public.assessment_findings (assessment_id, body_view, region) values (asm, 'back', 'trapezius_upper'), (asm2, 'back', 'lumbar');
    insert into public.session_notes (client_id, practitioner_id, body) values (ca, pa, 'note A'), (cb, pq, 'note B');
    insert into public.practitioner_notes (practitioner_id, client_id, body) values (pa, ca, 'private pa'), (pq, cb, 'private pq');
    insert into public.reports (client_id, author_id, title, visible_to_client) values (ca, pa, 'A visible', true), (ca, pa, 'A hidden', false), (cb, pq, 'B visible', true);

    -- ---------- 1. sign-up cannot create an admin ----------
    r := r || pg_temp.t_count('1.1 sign-up asking for role=admin still becomes a client', ex, 'authenticated',
      format('select count(*) from public.profiles where id = %L and role = ''client''', ex), 1);

    -- ---------- 2. CLIENT A ----------
    r := r || pg_temp.t_count('2.1 client A sees own profile', ca, 'authenticated', format('select count(*) from public.profiles where id = %L', ca), 1);
    r := r || pg_temp.t_count('2.2 client A cannot see client B profile', ca, 'authenticated', format('select count(*) from public.profiles where id = %L', cb), 0);
    r := r || pg_temp.t_count('2.3 client A sees only own intake', ca, 'authenticated', format('select count(*) from public.client_intake where client_id in (%L,%L)', ca, cb), 1);
    r := r || pg_temp.t_count('2.4 client A cannot read B intake', ca, 'authenticated', format('select count(*) from public.client_intake where client_id = %L', cb), 0);
    r := r || pg_temp.t_count('2.5 client A cannot read B health screening', ca, 'authenticated', format('select count(*) from public.health_screening where client_id = %L', cb), 0);
    r := r || pg_temp.t_count('2.6 client A cannot read B consents', ca, 'authenticated', format('select count(*) from public.consents where client_id = %L', cb), 0);
    r := r || pg_temp.t_count('2.7 client A cannot read B appointments', ca, 'authenticated', format('select count(*) from public.appointments where client_id = %L', cb), 0);
    r := r || pg_temp.t_count('2.8 client A sees own appointment', ca, 'authenticated', format('select count(*) from public.appointments where client_id = %L', ca), 1);
    r := r || pg_temp.t_count('2.9 client A cannot read session notes', ca, 'authenticated', format('select count(*) from public.session_notes where client_id in (%L,%L)', ca, cb), 0);
    r := r || pg_temp.t_count('2.10 client A cannot read practitioner notes', ca, 'authenticated', format('select count(*) from public.practitioner_notes where practitioner_id in (%L,%L)', pa, pq), 0);
    r := r || pg_temp.t_count('2.11 client A cannot read assessments', ca, 'authenticated', format('select count(*) from public.assessments where client_id in (%L,%L)', ca, cb), 0);
    r := r || pg_temp.t_count('2.12 client A cannot read assessment findings', ca, 'authenticated', format('select count(*) from public.assessment_findings where assessment_id in (%L,%L)', asm, asm2), 0);
    r := r || pg_temp.t_count('2.13 client A sees only own VISIBLE report', ca, 'authenticated', format('select count(*) from public.reports where client_id in (%L,%L)', ca, cb), 1);
    r := r || pg_temp.t_count('2.14 client A cannot read the audit log', ca, 'authenticated', 'select count(*) from public.audit_log', 0);
    r := r || pg_temp.t_refused('2.15 client A cannot change own role', ca, 'authenticated', format('update public.profiles set role = ''admin'' where id = %L', ca));
    r := r || pg_temp.t_allowed('2.16 client A can change own name', ca, 'authenticated', format('update public.profiles set full_name = ''Alice'' where id = %L', ca));
    r := r || pg_temp.t_count('2.17 client A cannot edit B profile (0 rows changed)', ca, 'authenticated',
      format('with u as (update public.profiles set full_name = ''hacked'' where id = %L returning 1) select count(*) from u', cb), 0);
    r := r || pg_temp.t_refused('2.18 client A cannot insert a profile', ca, 'authenticated', format('insert into public.profiles (id, role) values (%L, ''admin'')', gen_random_uuid()));
    r := r || pg_temp.t_refused('2.19 client A cannot assign self to a practitioner', ca, 'authenticated', format('insert into public.practitioner_clients (practitioner_id, client_id) values (%L, %L)', pq, ca));
    r := r || pg_temp.t_refused('2.20 client A cannot write appointments directly', ca, 'authenticated',
      format('insert into public.appointments (client_id, practitioner_id, service_id, starts_at, ends_at) values (%L,%L,%L,%L,%L)', ca, pa, svc, t0 + interval '5 days', t0 + interval '5 days 1 hour'));
    r := r || pg_temp.t_count('2.21 client A cannot reschedule or cancel (0 rows changed)', ca, 'authenticated',
      format('with u as (update public.appointments set status = ''cancelled'', cancelled_at = now() where id = %L returning 1) select count(*) from u', appt_a), 0);
    r := r || pg_temp.t_refused('2.22 client A cannot call admin_set_role', ca, 'authenticated', format('select public.admin_set_role(%L, ''admin'')', ca));
    r := r || pg_temp.t_refused('2.23 client A cannot write the audit log', ca, 'authenticated', 'insert into public.audit_log (action) values (''fake'')');
    r := r || pg_temp.t_allowed('2.24 client A can record own consent', ca, 'authenticated', format('insert into public.consents (client_id, consent_type, text_version, language) values (%L, ''terms'', ''v1'', ''fr'')', ca));
    r := r || pg_temp.t_refused('2.25 client A cannot record a consent for B', ca, 'authenticated', format('insert into public.consents (client_id, consent_type, text_version, language) values (%L, ''terms'', ''v1'', ''fr'')', cb));
    r := r || pg_temp.t_refused('2.26 client A cannot forge the consent time', ca, 'authenticated', format('insert into public.consents (client_id, consent_type, text_version, language, accepted_at) values (%L, ''terms'', ''v1'', ''fr'', now() - interval ''1 year'')', ca));
    r := r || pg_temp.t_refused('2.27 client A cannot call the private helper functions through the API schema', ca, 'authenticated', 'select public.is_admin()');

    -- ---------- 3. PRACTITIONER A (assigned to client A only) ----------
    r := r || pg_temp.t_count('3.1 practitioner sees assigned client profile', pa, 'authenticated', format('select count(*) from public.profiles where id = %L', ca), 1);
    r := r || pg_temp.t_count('3.2 practitioner cannot see UNASSIGNED client profile', pa, 'authenticated', format('select count(*) from public.profiles where id = %L', cb), 0);
    r := r || pg_temp.t_count('3.3 practitioner reads assigned client intake', pa, 'authenticated', format('select count(*) from public.client_intake where client_id = %L', ca), 1);
    r := r || pg_temp.t_count('3.4 practitioner cannot read unassigned intake', pa, 'authenticated', format('select count(*) from public.client_intake where client_id = %L', cb), 0);
    r := r || pg_temp.t_count('3.5 practitioner cannot read unassigned health screening', pa, 'authenticated', format('select count(*) from public.health_screening where client_id = %L', cb), 0);
    r := r || pg_temp.t_count('3.6 practitioner cannot read unassigned appointments', pa, 'authenticated', format('select count(*) from public.appointments where client_id = %L', cb), 0);
    r := r || pg_temp.t_count('3.7 practitioner reads session notes of assigned client', pa, 'authenticated', format('select count(*) from public.session_notes where client_id = %L', ca), 1);
    r := r || pg_temp.t_count('3.8 practitioner cannot read session notes of unassigned client', pa, 'authenticated', format('select count(*) from public.session_notes where client_id = %L', cb), 0);
    r := r || pg_temp.t_count('3.9 practitioner sees only OWN private notes', pa, 'authenticated', format('select count(*) from public.practitioner_notes where practitioner_id in (%L,%L)', pa, pq), 1);
    r := r || pg_temp.t_count('3.10 practitioner cannot read unassigned assessments', pa, 'authenticated', format('select count(*) from public.assessments where client_id = %L', cb), 0);
    r := r || pg_temp.t_count('3.11 practitioner cannot read unassigned findings', pa, 'authenticated', format('select count(*) from public.assessment_findings where assessment_id = %L', asm2), 0);
    r := r || pg_temp.t_count('3.12 practitioner cannot read unassigned reports', pa, 'authenticated', format('select count(*) from public.reports where client_id = %L', cb), 0);
    r := r || pg_temp.t_refused('3.13 practitioner cannot make self admin', pa, 'authenticated', format('update public.profiles set role = ''admin'' where id = %L', pa));
    r := r || pg_temp.t_refused('3.14 practitioner cannot call admin_set_role', pa, 'authenticated', format('select public.admin_set_role(%L, ''admin'')', pa));
    r := r || pg_temp.t_refused('3.15 practitioner cannot assign self to client B', pa, 'authenticated', format('insert into public.practitioner_clients (practitioner_id, client_id) values (%L, %L)', pa, cb));
    r := r || pg_temp.t_refused('3.16 practitioner cannot start an assessment for unassigned client', pa, 'authenticated', format('insert into public.assessments (client_id, practitioner_id) values (%L, %L)', cb, pa));
    r := r || pg_temp.t_refused('3.17 practitioner cannot write a note about unassigned client', pa, 'authenticated', format('insert into public.session_notes (client_id, practitioner_id, body) values (%L, %L, ''x'')', cb, pa));
    r := r || pg_temp.t_allowed('3.18 practitioner can add a finding to own draft assessment', pa, 'authenticated', format('insert into public.assessment_findings (assessment_id, body_view, region, intensity) values (%L, ''front'', ''deltoid'', 6)', asm));
    r := r || pg_temp.t_allowed('3.19 practitioner can reschedule own appointment', pa, 'authenticated',
      format('update public.appointments set starts_at = starts_at + interval ''1 day'', ends_at = ends_at + interval ''1 day'' where id = %L', appt_a));
    r := r || pg_temp.t_count('3.20 the reschedule was recorded in the history', pa, 'authenticated', format('select count(*) from public.appointment_reschedules where appointment_id = %L', appt_a), 1);
    r := r || pg_temp.t_allowed('3.21 practitioner can publish a report to own client', pa, 'authenticated',
      format('update public.reports set visible_to_client = true where client_id = %L and title = ''A hidden''', ca));
    r := r || pg_temp.t_allowed('3.22 practitioner can finalize own draft assessment', pa, 'authenticated', format('update public.assessments set status = ''final'' where id = %L', asm));
    r := r || pg_temp.t_count('3.23 a FINAL assessment can no longer be changed (0 rows changed)', pa, 'authenticated',
      format('with u as (update public.assessments set status = ''draft'' where id = %L returning 1) select count(*) from u', asm), 0);
    r := r || pg_temp.t_refused('3.24 findings of a FINAL assessment are locked', pa, 'authenticated', format('insert into public.assessment_findings (assessment_id, body_view, region) values (%L, ''front'', ''x'')', asm));

    -- ---------- 4. client A again: the newly published report now shows ----------
    r := r || pg_temp.t_count('4.1 client A now sees both published reports', ca, 'authenticated', format('select count(*) from public.reports where client_id = %L', ca), 2);
    r := r || pg_temp.t_count('4.2 client A sees the reschedule history of own appointment', ca, 'authenticated', format('select count(*) from public.appointment_reschedules where appointment_id = %L', appt_a), 1);

    -- ---------- 5. PRACTITIONER Q (assigned to B only) ----------
    r := r || pg_temp.t_count('5.1 other practitioner cannot read client A intake', pq, 'authenticated', format('select count(*) from public.client_intake where client_id = %L', ca), 0);
    r := r || pg_temp.t_count('5.2 other practitioner cannot read client A session notes', pq, 'authenticated', format('select count(*) from public.session_notes where client_id = %L', ca), 0);
    r := r || pg_temp.t_count('5.3 other practitioner cannot read the first practitioner''s private notes', pq, 'authenticated', format('select count(*) from public.practitioner_notes where practitioner_id = %L', pa), 0);
    r := r || pg_temp.t_count('5.4 other practitioner reads own assigned client B', pq, 'authenticated', format('select count(*) from public.client_intake where client_id = %L', cb), 1);

    -- ---------- 6. ADMIN ----------
    r := r || pg_temp.t_count('6.1 admin sees all intakes', ad, 'authenticated', format('select count(*) from public.client_intake where client_id in (%L,%L)', ca, cb), 2);
    r := r || pg_temp.t_count('6.2 admin sees all private practitioner notes', ad, 'authenticated', format('select count(*) from public.practitioner_notes where practitioner_id in (%L,%L)', pa, pq), 2);
    r := r || pg_temp.t_count('6.3 admin sees all assessments', ad, 'authenticated', format('select count(*) from public.assessments where client_id in (%L,%L)', ca, cb), 2);
    r := r || pg_temp.t_refused('6.4 admin cannot change own role', ad, 'authenticated', format('select public.admin_set_role(%L, ''client'')', ad));
    r := r || pg_temp.t_refused('6.5 admin cannot change a role with a plain UPDATE (only through admin_set_role)', ad, 'authenticated', format('update public.profiles set role = ''admin'' where id = %L', ca));
    r := r || pg_temp.t_allowed('6.6 admin can promote through admin_set_role', ad, 'authenticated', format('select public.admin_set_role(%L, ''practitioner'')', ca));
    r := r || pg_temp.t_count('6.7 the promotion is in the audit log', ad, 'authenticated', format('select count(*) from public.audit_log where target_id = %L and action = ''set_role''', ca), 1);
    r := r || pg_temp.t_refused('6.8 admin cannot write the audit log from the app', ad, 'authenticated', 'insert into public.audit_log (action) values (''fake'')');
    r := r || pg_temp.t_refused('6.9 admin cannot delete audit log rows', ad, 'authenticated', 'delete from public.audit_log');
    r := r || pg_temp.t_refused('6.10 admin cannot edit audit log rows', ad, 'authenticated', 'update public.audit_log set action = ''x''');

    -- ---------- 7. VISITOR (not logged in) ----------
    r := r || pg_temp.t_refused('7.1 visitor cannot read profiles', null, 'anon', 'select count(*) from public.profiles');
    r := r || pg_temp.t_refused('7.2 visitor cannot read client intake', null, 'anon', 'select count(*) from public.client_intake');
    r := r || pg_temp.t_refused('7.3 visitor cannot read reports', null, 'anon', 'select count(*) from public.reports');
    r := r || pg_temp.t_refused('7.4 visitor cannot read appointments', null, 'anon', 'select count(*) from public.appointments');
    r := r || pg_temp.t_refused('7.5 visitor cannot call admin_set_role', null, 'anon', format('select public.admin_set_role(%L, ''admin'')', ca));

    -- ---------- 8. database rules (checked as the owner) ----------
    r := r || pg_temp.t_refused('8.1 overlapping appointments for the same practitioner are blocked', null, 'postgres',
      format('insert into public.appointments (client_id, practitioner_id, service_id, starts_at, ends_at) values (%L,%L,%L,%L,%L)', ca, pq, svc, t0 + interval '30 minutes', t0 + interval '90 minutes'));
    r := r || pg_temp.t_allowed('8.2 back-to-back appointments are fine', null, 'postgres',
      format('insert into public.appointments (client_id, practitioner_id, service_id, starts_at, ends_at) values (%L,%L,%L,%L,%L)', ca, pq, svc, t0 + interval '1 hour', t0 + interval '2 hours'));
    r := r || pg_temp.t_allowed('8.3 a CANCELLED appointment does not block the slot', null, 'postgres',
      format('update public.appointments set status = ''cancelled'', cancelled_at = now() where id = %L', appt_b));
    r := r || pg_temp.t_allowed('8.4 ...and the freed slot can be booked again', null, 'postgres',
      format('insert into public.appointments (client_id, practitioner_id, service_id, starts_at, ends_at) values (%L,%L,%L,%L,%L)', cb, pq, svc, t0, t0 + interval '1 hour'));
    r := r || pg_temp.t_refused('8.5 an under-18 intake without a guardian name is refused', null, 'postgres',
      format('insert into public.client_intake (client_id, date_of_birth) values (%L, current_date - interval ''10 years'')', ex));
    r := r || pg_temp.t_allowed('8.6 an under-18 intake WITH a guardian name is accepted', null, 'postgres',
      format('insert into public.client_intake (client_id, date_of_birth, guardian_name) values (%L, current_date - interval ''10 years'', ''Parent'')', ex));

    r := r || pg_temp.t_refused('8.7 even the database owner cannot edit a FINAL assessment (trigger)', null, 'postgres',
      format('update public.assessments set status = ''draft'' where id = %L', asm));
    r := r || pg_temp.t_refused('7.6 visitor cannot use the private helper schema', null, 'anon', 'select private.is_admin()');

    r := r || pg_temp.t_allowed('8.8 the server key (service_role) can write the audit log', null, 'service_role',
      'insert into public.audit_log (action, details) values (''test_export'', ''{}''::jsonb)');
    r := r || pg_temp.t_allowed('8.9 the server key (service_role) can read client data', null, 'service_role',
      'select count(*) from public.client_intake');

    -- ---------- 9. working hours, time off, booking rules ----------
    r := r || pg_temp.t_allowed('9.1 practitioner can set own weekly hours', pa, 'authenticated',
      format('select public.set_weekly_hours(%L, %L::jsonb)', pa, '[{"weekday":1,"start_time":"09:00","end_time":"12:00"},{"weekday":1,"start_time":"14:00","end_time":"18:00"}]'));
    r := r || pg_temp.t_count('9.2 the hours were saved (2 ranges)', pa, 'authenticated', format('select count(*) from public.availability where practitioner_id = %L', pa), 2);
    r := r || pg_temp.t_count('9.3 clients can read opening hours (needed to book)', cb, 'authenticated', format('select count(*) from public.availability where practitioner_id = %L', pa), 2);
    r := r || pg_temp.t_refused('9.4 overlapping hours on one day are refused', pa, 'authenticated',
      format('select public.set_weekly_hours(%L, %L::jsonb)', pa, '[{"weekday":2,"start_time":"09:00","end_time":"12:00"},{"weekday":2,"start_time":"11:00","end_time":"13:00"}]'));
    r := r || pg_temp.t_refused('9.5 hours that end before they start are refused', pa, 'authenticated',
      format('select public.set_weekly_hours(%L, %L::jsonb)', pa, '[{"weekday":2,"start_time":"12:00","end_time":"09:00"}]'));
    r := r || pg_temp.t_count('9.6 a refused save changes nothing (still 2 ranges)', pa, 'authenticated', format('select count(*) from public.availability where practitioner_id = %L', pa), 2);
    r := r || pg_temp.t_refused('9.7 another practitioner cannot set these hours', pq, 'authenticated',
      format('select public.set_weekly_hours(%L, %L::jsonb)', pa, '[{"weekday":3,"start_time":"09:00","end_time":"12:00"}]'));
    r := r || pg_temp.t_count('9.8 ...and the hours are untouched', pa, 'authenticated', format('select count(*) from public.availability where practitioner_id = %L', pa), 2);
    r := r || pg_temp.t_refused('9.9 a client cannot set hours', cb, 'authenticated',
      format('select public.set_weekly_hours(%L, %L::jsonb)', cb, '[{"weekday":3,"start_time":"09:00","end_time":"12:00"}]'));
    r := r || pg_temp.t_allowed('9.10 admin can set a practitioner''s hours', ad, 'authenticated',
      format('select public.set_weekly_hours(%L, %L::jsonb)', pq, '[{"weekday":4,"start_time":"10:00","end_time":"16:00"}]'));
    r := r || pg_temp.t_refused('9.11 admin cannot set hours for a non-practitioner', ad, 'authenticated',
      format('select public.set_weekly_hours(%L, %L::jsonb)', cb, '[{"weekday":4,"start_time":"10:00","end_time":"16:00"}]'));
    r := r || pg_temp.t_allowed('9.12 practitioner can add time off (summer)', pa, 'authenticated',
      format('select public.add_time_off(%L, %L, %L, %L)', pa, '2026-07-01 00:00', '2026-07-02 00:00', 'Holiday'));
    r := r || pg_temp.t_allowed('9.13 practitioner can add time off (winter)', pa, 'authenticated',
      format('select public.add_time_off(%L, %L, %L)', pa, '2026-12-01 00:00', '2026-12-02 00:00'));
    r := r || pg_temp.t_count('9.14 France summer time stored correctly in UTC (00:00 Paris = 22:00 UTC)', null, 'postgres',
      format('select count(*) from public.time_off where practitioner_id = %L and starts_at = %L::timestamptz', pa, '2026-06-30 22:00:00+00'), 1);
    r := r || pg_temp.t_count('9.15 France winter time stored correctly in UTC (00:00 Paris = 23:00 UTC)', null, 'postgres',
      format('select count(*) from public.time_off where practitioner_id = %L and starts_at = %L::timestamptz', pa, '2026-11-30 23:00:00+00'), 1);
    r := r || pg_temp.t_refused('9.16 time off that ends before it starts is refused', pa, 'authenticated',
      format('select public.add_time_off(%L, %L, %L)', pa, '2026-08-02 00:00', '2026-08-01 00:00'));
    r := r || pg_temp.t_refused('9.17 another practitioner cannot add time off for someone else', pq, 'authenticated',
      format('select public.add_time_off(%L, %L, %L)', pa, '2026-09-01 00:00', '2026-09-02 00:00'));
    r := r || pg_temp.t_refused('9.18 a client cannot add time off', cb, 'authenticated',
      format('select public.add_time_off(%L, %L, %L)', cb, '2026-09-01 00:00', '2026-09-02 00:00'));
    r := r || pg_temp.t_count('9.19 clients cannot see anyone''s time off', cb, 'authenticated', format('select count(*) from public.time_off where practitioner_id = %L', pa), 0);
    r := r || pg_temp.t_count('9.20 the other practitioner cannot see it either', pq, 'authenticated', format('select count(*) from public.time_off where practitioner_id = %L', pa), 0);
    r := r || pg_temp.t_count('9.21 a client cannot change booking rules (0 rows changed)', cb, 'authenticated',
      'with u as (update public.business_settings set cancel_notice_hours = 1 returning 1) select count(*) from u', 0);
    r := r || pg_temp.t_count('9.22 a practitioner cannot change booking rules (0 rows changed)', pa, 'authenticated',
      'with u as (update public.business_settings set cancel_notice_hours = 1 returning 1) select count(*) from u', 0);
    r := r || pg_temp.t_count('9.23 admin can change booking rules (1 row changed)', ad, 'authenticated',
      'with u as (update public.business_settings set cancel_notice_hours = 48, slot_step_minutes = 15, booking_horizon_days = 90 returning 1) select count(*) from u', 1);
    r := r || pg_temp.t_refused('9.24 an impossible rule value is refused', ad, 'authenticated', 'update public.business_settings set cancel_notice_hours = -5');
    r := r || pg_temp.t_refused('9.25 an unknown time zone name is refused', null, 'postgres', 'update public.business_settings set timezone = ''Mars/Olympus''');
    r := r || pg_temp.t_count('9.26 everyone logged in can read the booking rules', cb, 'authenticated', 'select count(*) from public.business_settings', 1);
    r := r || pg_temp.t_refused('9.27 visitors cannot read the booking rules', null, 'anon', 'select count(*) from public.business_settings');

    -- ---------- 10. booking: slots, book, cancel, reschedule ----------
    update public.business_settings set timezone = 'Europe/Paris', cancel_notice_hours = 24, slot_step_minutes = 30, booking_horizon_days = 60, booking_lead_hours = 2;
    v_mon := (date_trunc('week', (now() at time zone 'Europe/Paris'))::date + 14);     -- a Monday, two weeks ahead
    delete from public.availability where practitioner_id in (pa, pq);
    insert into public.availability (practitioner_id, weekday, start_time, end_time) values (pa, 1, '09:00', '12:00'), (pq, 1, '09:00', '11:30');
    insert into auth.users (id, email) values (cc, 'cc@test.invalid'), (cd, 'cd@test.invalid');
    ts09   := (v_mon + time '09:00') at time zone 'Europe/Paris';
    ts10   := (v_mon + time '10:00') at time zone 'Europe/Paris';
    ts1030 := (v_mon + time '10:30') at time zone 'Europe/Paris';
    ts11   := (v_mon + time '11:00') at time zone 'Europe/Paris';
    j_adult := '{"full_name":"Bea Client","date_of_birth":"1990-05-05","guardian_name":null,"concerns":["neck","lower_back"],"concerns_other":null,"issue_duration":"3_6_months","aggravating_factor":"Sitting","activity_level":"moderate","injuries":"Old ankle sprain"}';
    j_minor := format('{"full_name":"Kid C","date_of_birth":"%s","guardian_name":"Parent C","concerns":["neck"],"concerns_other":null,"issue_duration":"under_1_month","aggravating_factor":null,"activity_level":"high","injuries":null}', to_char((now() at time zone 'Europe/Paris')::date - interval '10 years', 'YYYY-MM-DD'));
    j_minor_noguard := format('{"full_name":"Kid C","date_of_birth":"%s","guardian_name":null,"concerns":[],"concerns_other":null,"issue_duration":null,"aggravating_factor":null,"activity_level":null,"injuries":null}', to_char((now() at time zone 'Europe/Paris')::date - interval '10 years', 'YYYY-MM-DD'));
    j_scr_yes := '{"version":"v1","answers":{"pregnancy":false,"recent_surgery":false,"fractures":false,"blood_clots":false,"medications":true,"other":false,"details":"Ibuprofen"}}';
    j_scr_no  := '{"version":"v1","answers":{"pregnancy":false,"recent_surgery":false,"fractures":false,"blood_clots":false,"medications":false,"other":false}}';
    j_cons    := '{"version":"v0-draft","accepted":["treatment","privacy"]}';
    j_cons_g  := '{"version":"v0-draft","accepted":["treatment","privacy","guardian"]}';

    -- open slots
    r := r || pg_temp.t_count('10.1 a client sees the 5 free 60-minute slots of a 09:00-12:00 morning (30-min grid)', cb, 'authenticated',
      format('select count(*) from public.get_available_slots(%L, %L, %L)', svc, pa, v_mon), 5);
    r := r || pg_temp.t_count('10.2 slots are in France time (first one is 09:00 Paris)', cb, 'authenticated',
      format('select count(*) from public.get_available_slots(%L, %L, %L) where (starts_at at time zone ''Europe/Paris'')::time = time ''09:00''', svc, pa, v_mon), 1);
    r := r || pg_temp.t_count('10.3 "any practitioner" returns both practitioners'' slots (5 + 4)', cb, 'authenticated',
      format('select count(*) from public.get_available_slots(%L, null, %L)', svc, v_mon), 9);
    r := r || pg_temp.t_count('10.4 only the one working day in a week has slots', cb, 'authenticated',
      format('select count(*) from public.get_available_days(%L, %L, %L, %L)', svc, pa, v_mon, v_mon + 6), 1);
    r := r || pg_temp.t_count('10.5 a second week shows two days', cb, 'authenticated',
      format('select count(*) from public.get_available_days(%L, %L, %L, %L)', svc, pa, v_mon, v_mon + 7), 2);
    r := r || pg_temp.t_count('10.6 nothing is offered beyond the booking horizon', cb, 'authenticated',
      format('select count(*) from public.get_available_days(%L, null, current_date + 400, current_date + 410)', svc), 0);
    r := r || pg_temp.t_refused('10.7 visitors cannot see slots', null, 'anon', format('select count(*) from public.get_available_slots(%L, %L, %L)', svc, pa, v_mon));
    insert into public.time_off (practitioner_id, starts_at, ends_at)
      values (pa, (v_mon + time '10:00') at time zone 'Europe/Paris', (v_mon + time '10:30') at time zone 'Europe/Paris');
    r := r || pg_temp.t_count('10.8 time off removes every slot it touches (3 left)', cb, 'authenticated',
      format('select count(*) from public.get_available_slots(%L, %L, %L)', svc, pa, v_mon), 3);

    -- booking
    r := r || pg_temp.t_allowed('10.9 a client can book a free slot', cb, 'authenticated',
      format('select public.book_appointment(%L, %L, %L, %L::jsonb, %L::jsonb, %L::jsonb, %L)', svc, pa, ts09, j_adult, j_scr_yes, j_cons, 'fr'));
    r := r || pg_temp.t_count('10.10 the appointment exists for that client and practitioner', cb, 'authenticated',
      format('select count(*) from public.appointments where client_id = %L and practitioner_id = %L and starts_at = %L', cb, pa, ts09), 1);
    r := r || pg_temp.t_count('10.11 booking created the practitioner assignment', cb, 'authenticated',
      format('select count(*) from public.practitioner_clients where practitioner_id = %L and client_id = %L', pa, cb), 1);
    r := r || pg_temp.t_count('10.12 consents saved with text version, language and a server timestamp', cb, 'authenticated',
      'select count(*) from public.consents where consent_type = ''treatment'' and language = ''fr'' and text_version = ''v0-draft'' and accepted_at is not null', 1);
    r := r || pg_temp.t_count('10.13 a "yes" in the health screening flags it for the practitioner''s review', cb, 'authenticated',
      format('select count(*) from public.health_screening where client_id = %L and needs_review', cb), 1);
    r := r || pg_temp.t_count('10.14 intake saved (concerns, not a minor) and the name updated', cb, 'authenticated',
      format('select count(*) from public.client_intake i join public.profiles p on p.id = i.client_id where i.client_id = %L and ''lower_back'' = any(i.concerns) and not i.is_minor and p.full_name = ''Bea Client''', cb), 1);
    r := r || pg_temp.t_count('10.15 the practitioner can now read that client''s intake (assigned)', pa, 'authenticated',
      format('select count(*) from public.client_intake where client_id = %L', cb), 1);
    r := r || pg_temp.t_count('10.16 the booked slot (and the ones it overlaps) are no longer offered', cb, 'authenticated',
      format('select count(*) from public.get_available_slots(%L, %L, %L)', svc, pa, v_mon), 2);
    r := r || pg_temp.t_refused_msg('10.17 the same slot for another client is refused: slot_taken', cc, 'authenticated',
      format('select public.book_appointment(%L, %L, %L, %L::jsonb, %L::jsonb, %L::jsonb, %L)', svc, pa, ts09, j_adult, j_scr_no, j_cons, 'en'), 'slot_taken');
    r := r || pg_temp.t_refused_msg('10.18 under 18 without a guardian name is refused: guardian_required', cc, 'authenticated',
      format('select public.book_appointment(%L, %L, %L, %L::jsonb, %L::jsonb, %L::jsonb, %L)', svc, pa, ts1030, j_minor_noguard, j_scr_no, j_cons_g, 'en'), 'guardian_required');
    r := r || pg_temp.t_refused_msg('10.19 booking without the treatment consent is refused: consent_required', cc, 'authenticated',
      format('select public.book_appointment(%L, %L, %L, %L::jsonb, %L::jsonb, %L::jsonb, %L)', svc, pa, ts1030, j_adult, j_scr_no, '{"version":"v0-draft","accepted":["privacy"]}', 'en'), 'consent_required');
    r := r || pg_temp.t_refused_msg('10.20 a minor must also give the guardian consent: consent_required', cc, 'authenticated',
      format('select public.book_appointment(%L, %L, %L, %L::jsonb, %L::jsonb, %L::jsonb, %L)', svc, pa, ts1030, j_minor, j_scr_no, j_cons, 'en'), 'consent_required');
    r := r || pg_temp.t_count('10.21 a refused booking saved nothing (no intake, no assignment for that client)', null, 'postgres',
      format('select (select count(*) from public.client_intake where client_id = %L) + (select count(*) from public.practitioner_clients where client_id = %L) + (select count(*) from public.appointments where client_id = %L)', cc, cc, cc), 0);
    r := r || pg_temp.t_allowed('10.22 a minor WITH guardian name and guardian consent can book', cc, 'authenticated',
      format('select public.book_appointment(%L, %L, %L, %L::jsonb, %L::jsonb, %L::jsonb, %L)', svc, pa, ts11, j_minor, j_scr_no, j_cons_g, 'en'));
    r := r || pg_temp.t_count('10.23 the under-18 flag is set by the database', cc, 'authenticated',
      format('select count(*) from public.client_intake where client_id = %L and is_minor and guardian_name = ''Parent C''', cc), 1);
    r := r || pg_temp.t_count('10.24 no "yes" in the screening means no review flag', cc, 'authenticated',
      format('select count(*) from public.health_screening where client_id = %L and not needs_review', cc), 1);
    r := r || pg_temp.t_refused_msg('10.25 a practitioner cannot book as a client: not_a_client', pa, 'authenticated',
      format('select public.book_appointment(%L, %L, %L, %L::jsonb, %L::jsonb, %L::jsonb, %L)', svc, pa, ts1030, j_adult, j_scr_no, j_cons, 'en'), 'not_a_client');
    r := r || pg_temp.t_allowed('10.26 "any practitioner" books whoever is free (10:00: only the second practitioner)', cd, 'authenticated',
      format('select public.book_appointment(%L, null, %L, %L::jsonb, %L::jsonb, %L::jsonb, %L)', svc, ts10, j_adult, j_scr_no, j_cons, 'en'));
    r := r || pg_temp.t_count('10.27 ...and it was assigned to that practitioner', cd, 'authenticated',
      format('select count(*) from public.appointments where client_id = %L and practitioner_id = %L and starts_at = %L', cd, pq, ts10), 1);
    r := r || pg_temp.t_refused_msg('10.28 one client cannot hold two overlapping appointments: client_busy', cb, 'authenticated',
      format('select public.book_appointment(%L, %L, %L, %L::jsonb, %L::jsonb, %L::jsonb, %L)', svc, pq, ts09, j_adult, j_scr_no, j_cons, 'en'), 'client_busy');
    r := r || pg_temp.t_refused('10.29 visitors cannot book', null, 'anon',
      format('select public.book_appointment(%L, %L, %L, %L::jsonb, %L::jsonb, %L::jsonb, %L)', svc, pa, ts1030, j_adult, j_scr_no, j_cons, 'en'));
    r := r || pg_temp.t_refused('10.30 clients still cannot write appointments directly', cb, 'authenticated',
      format('insert into public.appointments (client_id, practitioner_id, service_id, starts_at, ends_at) values (%L, %L, %L, now() + interval ''30 days'', now() + interval ''30 days 1 hour'')', cb, pa, svc));

    -- cancel
    select id into a_cb from public.appointments where client_id = cb and starts_at = ts09 and status = 'booked';
    select id into a_cc from public.appointments where client_id = cc and starts_at = ts11;
    r := r || pg_temp.t_allowed('10.31 a client can cancel own appointment inside the notice rule', cb, 'authenticated', format('select public.cancel_appointment(%L)', a_cb));
    r := r || pg_temp.t_count('10.32 it is marked cancelled', cb, 'authenticated', format('select count(*) from public.appointments where id = %L and status = ''cancelled'' and cancelled_at is not null', a_cb), 1);
    r := r || pg_temp.t_refused_msg('10.33 cancelling twice is refused: not_cancellable', cb, 'authenticated', format('select public.cancel_appointment(%L)', a_cb), 'not_cancellable');
    r := r || pg_temp.t_count('10.34 the freed slot is offered again', cb, 'authenticated', format('select count(*) from public.get_available_slots(%L, %L, %L) where starts_at = %L', svc, pa, v_mon, ts09), 1);
    r := r || pg_temp.t_refused_msg('10.35 another client cannot cancel it: not_found', cd, 'authenticated', format('select public.cancel_appointment(%L)', a_cc), 'not_found');
    insert into public.appointments (client_id, practitioner_id, service_id, starts_at, ends_at)
      values (cb, pq, svc, date_trunc('minute', now()) + interval '3 hours', date_trunc('minute', now()) + interval '4 hours') returning id into a_late;
    r := r || pg_temp.t_refused_msg('10.36 a client cannot cancel inside the 24-hour notice: too_late', cb, 'authenticated', format('select public.cancel_appointment(%L)', a_late), 'too_late');
    r := r || pg_temp.t_allowed('10.37 the practitioner can cancel inside the notice window', pq, 'authenticated', format('select public.cancel_appointment(%L, %L)', a_late, 'Practitioner unwell'));

    -- reschedule
    r := r || pg_temp.t_allowed('10.38 a client can move an appointment to another free slot (even one overlapping its own time)', cc, 'authenticated',
      format('select public.reschedule_appointment(%L, %L)', a_cc, ts1030));
    r := r || pg_temp.t_count('10.39 the new time is saved and the reschedule is in the history', cc, 'authenticated',
      format('select count(*) from public.appointments a join public.appointment_reschedules h on h.appointment_id = a.id where a.id = %L and a.starts_at = %L and h.old_starts_at = %L', a_cc, ts1030, ts11), 1);
    r := r || pg_temp.t_refused_msg('10.40 moving into a blocked time is refused: slot_taken', cc, 'authenticated', format('select public.reschedule_appointment(%L, %L)', a_cc, ts10), 'slot_taken');
    r := r || pg_temp.t_refused_msg('10.41 moving to the same time is refused: same_time', cc, 'authenticated', format('select public.reschedule_appointment(%L, %L)', a_cc, ts1030), 'same_time');
    r := r || pg_temp.t_refused_msg('10.42 another client cannot move it: not_found', cd, 'authenticated', format('select public.reschedule_appointment(%L, %L)', a_cc, ts09), 'not_found');
    insert into public.appointments (client_id, practitioner_id, service_id, starts_at, ends_at)
      values (cd, pa, svc, date_trunc('minute', now()) + interval '5 hours', date_trunc('minute', now()) + interval '6 hours') returning id into a_cd_late;
    r := r || pg_temp.t_refused_msg('10.43 a client cannot move an appointment inside the notice window: too_late', cd, 'authenticated', format('select public.reschedule_appointment(%L, %L)', a_cd_late, ts09), 'too_late');
    r := r || pg_temp.t_refused_msg('10.44 a cancelled appointment cannot be moved: not_reschedulable', cb, 'authenticated', format('select public.reschedule_appointment(%L, %L)', a_cb, ts1030), 'not_reschedulable');

    -- my appointments
    r := r || pg_temp.t_count('10.45 "my appointments" lists only the caller''s own, with readable names', cc, 'authenticated',
      'select count(*) from public.my_appointments() where service_name_en = ''Initial assessment'' and service_name_fr = ''Évaluation initiale''', 1);
    r := r || pg_temp.t_refused('10.46 visitors cannot list appointments', null, 'anon', 'select count(*) from public.my_appointments()');

    -- booking rules
    update public.business_settings set booking_horizon_days = 1;
    r := r || pg_temp.t_count('10.47 the booking horizon rule hides far-away days', cb, 'authenticated',
      format('select count(*) from public.get_available_days(%L, null, %L, %L)', svc, v_mon, v_mon + 6), 0);
    update public.business_settings set booking_horizon_days = 60, booking_lead_hours = 168;
    r := r || pg_temp.t_count('10.48 a 7-day lead time hides the next 3 days', cb, 'authenticated',
      format('select count(*) from public.get_available_days(%L, %L, current_date, current_date + 3)', svc, pq), 0);
    update public.business_settings set booking_lead_hours = 0;
    r := r || pg_temp.t_count('10.49 with no lead time the coming week has bookable days', cb, 'authenticated',
      format('select (count(*) >= 1)::int from public.get_available_days(%L, %L, current_date, current_date + 7)', svc, pq), 1);

    raise exception using errcode = 'P0001', message = 'rollback test data';
  exception when sqlstate 'P0001' then null;
  end;

  return query select x ->> 'test', (x ->> 'passed')::boolean, x ->> 'detail' from jsonb_array_elements(r) x;
end $fn$;

-- Run it. Look at the "passed" column: all true = safe.
select * from pg_temp.run_security_tests();
