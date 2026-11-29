-- OWNER CONTROL phase 1: review candidate. Do not run in production without staging tests.
-- Single transaction. Keeps profiles.role = 'admin'. No wallet/streak data changed.
begin;
create schema geoarmy_owner_private;
revoke all on schema geoarmy_owner_private from public, anon, authenticated;
create table geoarmy_owner_private.owner_account (
  singleton boolean primary key default true check (singleton),
  profile_id uuid not null unique references public.profiles(id) on delete restrict,
  created_at timestamptz not null default now()
);
alter table geoarmy_owner_private.owner_account enable row level security;
revoke all on geoarmy_owner_private.owner_account from public, anon, authenticated;
-- Confirmed against existing Control Room owner identity and live profile.
do $$
declare v_id uuid;
begin
  select id into strict v_id from public.profiles
  where twitch_id::text = '265793827' and lower(twitch_login) = 'geovannyrk' and role = 'admin';
  insert into geoarmy_owner_private.owner_account(profile_id) values (v_id);
end $$;
-- Internal predicate, for trusted database logic only. Never expose arbitrary user ID checks.
create function geoarmy_owner_private.is_owner(p_profile_id uuid)
returns boolean language sql stable security invoker set search_path = ''
as $$ select exists(select 1 from geoarmy_owner_private.owner_account o where o.profile_id = p_profile_id) $$;
revoke all on function geoarmy_owner_private.is_owner(uuid) from public, anon, authenticated;
grant usage on schema geoarmy_owner_private to service_role;
grant select on geoarmy_owner_private.owner_account to service_role;
grant execute on function geoarmy_owner_private.is_owner(uuid) to service_role;
-- Private SECURITY DEFINER implementation binds authorization to session identity.
create function geoarmy_owner_private.is_my_owner()
returns boolean language sql stable security definer set search_path = ''
as $$ select auth.uid() is not null and exists(select 1 from geoarmy_owner_private.owner_account o where o.profile_id = auth.uid()) $$;
revoke all on function geoarmy_owner_private.is_my_owner() from public, anon, authenticated;
grant usage on schema geoarmy_owner_private to authenticated;
grant execute on function geoarmy_owner_private.is_my_owner() to authenticated;
-- Public RPC is invoker only. No caller-supplied profile ID or mutation.
create function public.ga_is_my_owner_v1()
returns boolean language sql stable security invoker set search_path = ''
as $$ select geoarmy_owner_private.is_my_owner() $$;
revoke all on function public.ga_is_my_owner_v1() from public, anon, authenticated;
grant execute on function public.ga_is_my_owner_v1() to authenticated;
-- Existing public rankings intentionally use owner-context views.
-- Preserve existing column types, ordering, grants and security options.
-- Exclude before row_number, not after. No changes to profiles_public.
create or replace view public.xp_leaderboard with (security_invoker=false) as
select row_number() over (order by p.xp desc,p.created_at,p.id)::integer as position,
p.avatar_url,p.display_name,p.country_code,rt.code as rank_code,rt.name as rank_name,p.xp
from public.profiles p
cross join lateral (select rtb.code,rtb.name from public.rank_tiers rtb where rtb.min_xp<=p.xp order by rtb.min_xp desc limit 1) rt
where p.xp>0 and not exists(select 1 from geoarmy_owner_private.owner_account o where o.profile_id=p.id);
create or replace view public.geo_vip_ranking_v1 with (security_invoker=false) as
select row_number() over (order by p.xp desc,p.created_at,p.id)::integer as position,
p.avatar_url,p.display_name,p.country_code,rt.code as rank_code,rt.name as rank_name,p.xp,
case when a.enabled then a.appearance else null::text end as appearance
from public.profiles p
cross join lateral (select r.code,r.name from public.rank_tiers r where r.min_xp<=p.xp order by r.min_xp desc limit 1) rt
left join plus_app_decision.geo_vip_appearance_v1 a on a.profile_id=p.id
where p.xp>0 and not exists(select 1 from geoarmy_owner_private.owner_account o where o.profile_id=p.id);
create or replace view public.gcoin_leaderboard as
select b.profile_id,pp.twitch_login,pp.display_name,pp.avatar_url,pp.level,pp.country_code,
pp.is_subscriber,pp.is_vip,pp.is_moderator,b.balance,row_number() over (order by b.balance desc) as rank
from public.wallet_balances b join public.profiles_public pp on pp.id=b.profile_id
where b.currency_code='GCOIN' and not exists(select 1 from geoarmy_owner_private.owner_account o where o.profile_id=b.profile_id);
-- Fail closed if provisioning or ranking filter fails.
do $$
begin
  if (select count(*) from geoarmy_owner_private.owner_account) <> 1 then raise exception 'owner provisioning failed'; end if;
  if exists(select 1 from public.gcoin_leaderboard l join geoarmy_owner_private.owner_account o on o.profile_id=l.profile_id) then raise exception 'owner appears in GCOIN ranking'; end if;
  if (select count(*) from public.xp_leaderboard) <> (select count(*) from public.profiles p where p.xp>0 and exists(select 1 from public.rank_tiers r where r.min_xp<=p.xp) and not exists(select 1 from geoarmy_owner_private.owner_account o where o.profile_id=p.id)) then raise exception 'XP ranking count mismatch'; end if;
  if has_table_privilege('authenticated','geoarmy_owner_private.owner_account','SELECT') or has_function_privilege('anon','public.ga_is_my_owner_v1()','EXECUTE') then raise exception 'owner ACL failed'; end if;
end $$;
commit;
-- Remaining phases: audit wallet and XP ledger entry points, streak state/check-ins,
-- Plus, passes, bot/VPS, prize eligibility, Christmas, Awards and future event contracts.
-- Do not declare global exclusion complete until all award paths are tested.
