-- OWNER CONTROL phase 2 review candidate. Requires phase-1-review.sql.
-- Never apply to production before staging. Does not modify existing balance/XP or streak history.
begin;
create table geoarmy_owner_private.audit (
  request_id uuid primary key, profile_id uuid not null references public.profiles(id),
  action text not null, input jsonb not null, result jsonb not null,
  created_at timestamptz not null default now()
);
alter table geoarmy_owner_private.audit enable row level security;
revoke all on geoarmy_owner_private.audit from public, anon, authenticated;
create table geoarmy_owner_private.streak_override (
  profile_id uuid primary key references geoarmy_owner_private.owner_account(profile_id),
  current_days integer not null check(current_days between 0 and 1000000),
  best_days integer not null check(best_days >= current_days),
  last_counted date
);
alter table geoarmy_owner_private.streak_override enable row level security;
revoke all on geoarmy_owner_private.streak_override from public, anon, authenticated;
insert into geoarmy_owner_private.streak_override
select o.profile_id,coalesce(s.current_streak,0),coalesce(s.best_streak,0),s.last_checkin_date
from geoarmy_owner_private.owner_account o left join public.streak_state s on s.user_id=o.profile_id;
-- Separate protected counter, preserving actual check-in history and milestone invariants.
create function geoarmy_owner_private.claim_protected_streak(p_uid uuid,p_date date)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare v_result jsonb; v_days integer; v_best integer;
begin
  if auth.uid() is distinct from p_uid or not geoarmy_owner_private.is_owner(p_uid) then
    raise exception 'owner required' using errcode='42501';
  end if;
  v_result:=public._streak_apply(p_uid,p_date);
  update geoarmy_owner_private.streak_override
    set current_days=least(current_days+1,1000000),best_days=greatest(best_days,least(current_days+1,1000000)),last_counted=p_date
    where profile_id=p_uid and (last_counted is null or last_counted<p_date) and v_result->>'status'='claimed';
  select current_days,best_days into strict v_days,v_best from geoarmy_owner_private.streak_override where profile_id=p_uid;
  return v_result || jsonb_build_object('current_streak',v_days,'best_streak',v_best,'owner_protected',true,'new_milestones','[]'::jsonb);
end $$;
revoke all on function geoarmy_owner_private.claim_protected_streak(uuid,date) from public,anon,authenticated;
-- Owner-only operations. No target argument. Audit and idempotency in same transaction.
create function geoarmy_owner_private.control(p_request uuid,p_action text,p_value integer,p_reason text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_uid uuid:=auth.uid(); v_input jsonb; v_result jsonb; v_old geoarmy_owner_private.audit%rowtype; v_xp integer; v_rec record;
begin
  if not geoarmy_owner_private.is_my_owner() then raise exception 'owner required' using errcode='42501'; end if;
  if p_request is null or p_value is null or p_reason is null or length(btrim(p_reason)) not between 1 and 300 or p_action not in ('set_xp','set_streak') then raise exception 'invalid input' using errcode='22023'; end if;
  if p_value not between 0 and 1000000 then raise exception 'value out of bounds'; end if;
  v_input:=jsonb_build_object('value',p_value,'reason',btrim(p_reason));
  perform pg_advisory_xact_lock(hashtextextended('ga_owner:'||v_uid::text,0));
  select * into v_old from geoarmy_owner_private.audit where request_id=p_request;
  if found then
    if v_old.profile_id<>v_uid or v_old.action<>p_action or v_old.input<>v_input then raise exception 'request conflict'; end if;
    return v_old.result;
  end if;
  if p_action='set_xp' then
    select xp into strict v_xp from public.profiles where id=v_uid for update;
    if p_value<>v_xp then
      select * into v_rec from public._apply_xp_change(v_uid,p_value-v_xp,case when p_value>v_xp then 'admin_grant' else 'admin_correction' end,'ga_owner:'||p_request::text,null,btrim(p_reason),v_uid);
      if not v_rec.applied then raise exception 'XP request conflict'; end if;
    end if;
    v_result:=jsonb_build_object('xp',p_value,'level',public.xp_to_level(p_value));
  else
    perform public._streak_lock(v_uid);
    update geoarmy_owner_private.streak_override set current_days=p_value,best_days=greatest(best_days,p_value) where profile_id=v_uid;
    v_result:=jsonb_build_object('current_streak',p_value,'protected',true);
  end if;
  insert into geoarmy_owner_private.audit values(p_request,v_uid,p_action,v_input,v_result,now());
  return v_result;
end $$;
revoke all on function geoarmy_owner_private.control(uuid,text,integer,text) from public,anon,authenticated;
grant execute on function geoarmy_owner_private.control(uuid,text,integer,text) to authenticated;
create function public.ga_owner_control_v1(p_request uuid,p_action text,p_value integer,p_reason text)
returns jsonb language sql security invoker set search_path='' as $$
select geoarmy_owner_private.control(p_request,p_action,p_value,p_reason) $$;
revoke all on function public.ga_owner_control_v1(uuid,text,integer,text) from public,anon,authenticated;
grant execute on function public.ga_owner_control_v1(uuid,text,integer,text) to authenticated;
CREATE OR REPLACE FUNCTION public.get_my_streak()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_uid        uuid := auth.uid();
  v_today      date := public._streak_today_ny();
  v_week_start date := date_trunc('week', v_today::timestamp)::date;  -- lunes ISO
  v_state      public.streak_state%rowtype;
  v_effective  integer := 0;
  v_claimed    boolean := false;
  v_week       jsonb;
  v_ach        jsonb;
  v_next       integer;
begin
  if v_uid is null then
    raise exception 'Debe estar autenticado' using errcode = '28000';
  end if;

  select * into v_state from public.streak_state where user_id = v_uid;
  if found then
    v_claimed := (v_state.last_checkin_date = v_today);
    if v_state.last_checkin_date >= v_today - 1 then
      v_effective := v_state.current_streak;     -- viva; si no, se muestra 0
    end if;
  end if;

  select coalesce(jsonb_agg(c.checkin_date order by c.checkin_date), '[]'::jsonb)
    into v_week
    from public.streak_checkins c
   where c.user_id = v_uid
     and c.checkin_date between v_week_start and v_week_start + 6;

  select coalesce(jsonb_agg(jsonb_build_object('days', a.milestone_days,
                                               'unlocked_on', a.unlocked_on)
                            order by a.milestone_days), '[]'::jsonb)
    into v_ach
    from public.streak_achievements a
   where a.user_id = v_uid;

  if geoarmy_owner_private.is_owner(v_uid) then
    select current_days, best_days into v_effective, v_state.best_streak
      from geoarmy_owner_private.streak_override where profile_id=v_uid;
  end if;
  select min(t.m) into v_next
    from unnest(public._streak_milestones()) as t(m)
   where t.m > v_effective;

  return jsonb_build_object(
    'today', v_today,
    'claimed_today', v_claimed,
    'current_streak', v_effective,
    'best_streak', coalesce(v_state.best_streak, 0),
    'last_checkin_date', v_state.last_checkin_date,
    'total_checkins', coalesce(v_state.total_checkins, 0),
    'week_start', v_week_start,
    'week_claimed', v_week,
    'next_milestone', v_next,
    'achievements', v_ach);
end
$function$
;
CREATE OR REPLACE FUNCTION public.claim_daily_streak()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
 SET lock_timeout TO '3s'
AS $function$
declare
  v_uid  uuid := auth.uid();
  v_date date;
begin
  if v_uid is null then
    raise exception 'Debe estar autenticado' using errcode = '28000';
  end if;

  -- 1) primero el bloqueo por usuario
  perform public._streak_lock(v_uid);

  -- 2) con el bloqueo tomado, fecha NY de la hora real de registro
  v_date := public._streak_date_ny(clock_timestamp());

  -- 3) lógica con fecha explícita
  if geoarmy_owner_private.is_owner(v_uid) then
    return geoarmy_owner_private.claim_protected_streak(v_uid,v_date);
  end if;
  return public._streak_apply(v_uid, v_date);
end
$function$
;
CREATE OR REPLACE FUNCTION public.geo_plus_access_v1(p_profile_id uuid)
 RETURNS TABLE(access boolean, status text, age_seconds bigint, seconds_left bigint)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
#variable_conflict use_column
begin
  if geoarmy_owner_private.is_owner(p_profile_id) then
    return query select true, 'active'::text, 0::bigint, null::bigint;
    return;
  end if;
  return query
    select d.access, d.status, d.age_seconds, case when d.access then greatest(0, d.limit_seconds - d.age_seconds) end
      from plus_access_decision.decision_v1 d where d.profile_id = p_profile_id;
  if not found then
    return query select false, 'none'::text, null::bigint, null::bigint;
  end if;
end;
$function$
;
commit;
-- Wallet, event access, prize eligibility and service-side claims require separate integration.
-- The Plus access exception does not imply entitlement to automatic awards.
