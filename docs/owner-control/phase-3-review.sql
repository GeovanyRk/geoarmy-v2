-- Phase 3 review candidate. Apply with phases 1 and 2 only after staging.
-- Protect automatic award paths; owner simulations are NOT implemented yet.
begin;
-- Authority is by verified Twitch ID only. Never pass a caller-supplied login as authority.
create function geoarmy_owner_private.is_owner_twitch(p_twitch text)
returns boolean language sql stable security invoker set search_path='' as $$
select exists(select 1 from geoarmy_owner_private.owner_account o join public.profiles p on p.id=o.profile_id
where p_twitch ~ '^[0-9]{1,20}$' and p.twitch_id::text=p_twitch) $$;
revoke all on function geoarmy_owner_private.is_owner_twitch(text) from public,anon,authenticated;
grant execute on function geoarmy_owner_private.is_owner_twitch(text) to service_role;
create function public.ga_owner_by_twitch_v1(p_twitch_id text)
returns boolean language sql stable security invoker set search_path='' as $$
select geoarmy_owner_private.is_owner_twitch(p_twitch_id) $$;
revoke all on function public.ga_owner_by_twitch_v1(text) from public,anon,authenticated;
grant execute on function public.ga_owner_by_twitch_v1(text) to service_role;
-- Compatibility for exclusion of historical entries with no Twitch ID.
-- Resolve through stored profiles; not an authorization or identity assertion.
create function geoarmy_owner_private.excluded_legacy_candidate(p_twitch text,p_login text)
returns boolean language sql stable security invoker set search_path='' as $$
select geoarmy_owner_private.is_owner_twitch(p_twitch) or
(p_twitch is null and exists(select 1 from public.profiles p join geoarmy_owner_private.owner_account o on o.profile_id=p.id
where lower(p.twitch_login)=lower(btrim(p_login)))) $$;
revoke all on function geoarmy_owner_private.excluded_legacy_candidate(text,text) from public,anon,authenticated;
CREATE OR REPLACE FUNCTION public.service_record_winner(p_twitch_login text, p_currency_code text, p_amount numeric, p_event text, p_idempotency_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_login text := lower(btrim(p_twitch_login));
  v_currency text := upper(btrim(p_currency_code));
  v_event text := coalesce(nullif(btrim(p_event), ''), 'General');

  v_matches integer;
  v_profile public.profiles;
  v_winner public.winner_records;
  v_existing public.winner_records;
  v_tx public.wallet_transactions;

  v_balance numeric(14,2);

  v_curse_active boolean := false;
  v_withheld numeric(14,2) := 0;
  v_credit numeric(14,2);
  v_rate numeric(5,4) := 0;
begin
  if auth.role() <> 'service_role' then
    raise exception 'Solo el backend puede registrar ganadores';
  end if;

  if v_login is null or v_login = '' then
    raise exception 'twitch_login es obligatorio';
  end if;

  if p_amount is null or p_amount <= 0 then
    raise exception 'amount debe ser mayor a 0';
  end if;

  if p_idempotency_key is null or btrim(p_idempotency_key) = '' then
    raise exception 'idempotency_key es obligatorio';
  end if;

  -- Legacy login input: resolve against stored identity before any award or replay.
  -- A service must verify the winner's Twitch ID upstream before selection.
  if geoarmy_owner_private.excluded_legacy_candidate(null,v_login) then raise exception 'owner_ineligible' using errcode='42501'; end if;
  if v_currency not in ('VBUCKS', 'OWCOINS', 'PAYPAL_USD') then
    raise exception 'Tipo de recompensa no permitido para ganador: %', v_currency;
  end if;

  -- Maldición activa solamente durante Halloween 2026.
  v_curse_active :=
    v_currency in ('VBUCKS', 'OWCOINS')
    and now() >= timestamptz '2026-10-01 19:00:00-04'
    and now() <  timestamptz '2026-11-01 00:00:00-04';

  if v_curse_active then
    v_rate := 0.20;
    v_withheld := round(p_amount * v_rate, 0);
    v_credit := p_amount - v_withheld;
  else
    v_rate := 0;
    v_withheld := 0;
    v_credit := p_amount;
  end if;

  select *
  into v_existing
  from public.winner_records
  where idempotency_key = p_idempotency_key;

  if found then
    if lower(v_existing.twitch_login) is distinct from v_login
       or v_existing.currency_code is distinct from v_currency
       or v_existing.amount is distinct from p_amount
       or v_existing.event is distinct from v_event
    then
      raise exception
        'idempotency_key % ya pertenece a un ganador distinto',
        p_idempotency_key;
    end if;

    select balance
    into v_balance
    from public.wallet_balances
    where profile_id = v_existing.profile_id
      and currency_code = v_existing.currency_code;

    return jsonb_build_object(
      'duplicate', true,
      'winner_id', v_existing.id,
      'linked', v_existing.profile_id is not null,
      'profile_id', v_existing.profile_id,
      'twitch_login', v_existing.twitch_login,
      'currency_code', v_existing.currency_code,
      'amount', v_existing.amount,
      'morvanna_curse_applied', v_existing.morvanna_curse_applied,
      'morvanna_withheld_amount', v_existing.morvanna_withheld_amount,
      'wallet_credit_amount', v_existing.wallet_credit_amount,
      'balance', v_balance,
      'wallet_transaction_id', v_existing.wallet_transaction_id
    );
  end if;

  select count(*)
  into v_matches
  from public.profiles
  where lower(twitch_login) = v_login;

  if v_matches > 1 then
    raise exception
      'Hay más de un perfil con twitch_login %, operación cancelada',
      v_login;
  end if;

  if v_matches = 1 then
    select *
    into v_profile
    from public.profiles
    where lower(twitch_login) = v_login;
    if geoarmy_owner_private.is_owner(v_profile.id) then raise exception 'owner_ineligible' using errcode='42501'; end if;
  end if;

  insert into public.winner_records (
    profile_id,
    twitch_login,
    display_name,
    currency_code,
    amount,
    event,
    delivered,
    rankable,
    piggybank,
    source,
    idempotency_key,
    morvanna_curse_applied,
    morvanna_withheld_amount,
    wallet_credit_amount,
    morvanna_curse_rate
  )
  values (
    case when v_matches = 1 then v_profile.id else null end,
    v_login,
    case
      when v_matches = 1 then coalesce(v_profile.display_name, v_profile.twitch_login)
      else p_twitch_login
    end,
    v_currency,
    p_amount,
    v_event,
    false,
    true,
    false,
    'discord',
    p_idempotency_key,
    v_curse_active,
    v_withheld,
    v_credit,
    v_rate
  )
  returning *
  into v_winner;

  if v_winner.profile_id is not null then
    v_tx := public.wallet_apply_transaction(
      p_profile_id      => v_winner.profile_id,
      p_currency_code   => v_currency,
      p_amount          => v_credit,
      p_type            => 'earn',
      p_source          => 'discord_winner',
      p_description     => 'Premio ganado: ' || v_event,
      p_metadata        => jsonb_build_object(
        'winner_record_id', v_winner.id,
        'twitch_login', v_login,
        'event', v_event,
        'original_amount', p_amount,
        'morvanna_withheld_amount', v_withheld,
        'morvanna_curse_applied', v_curse_active
      ),
      p_created_by      => null,
      p_idempotency_key => 'winner:' || p_idempotency_key
    );

    update public.winner_records
    set
      wallet_transaction_id = v_tx.id,
      wallet_credited_at = v_tx.created_at,
      updated_at = now()
    where id = v_winner.id
    returning *
    into v_winner;

    select balance
    into v_balance
    from public.wallet_balances
    where profile_id = v_winner.profile_id
      and currency_code = v_currency;
  end if;

  return jsonb_build_object(
    'duplicate', false,
    'winner_id', v_winner.id,
    'linked', v_winner.profile_id is not null,
    'profile_id', v_winner.profile_id,
    'twitch_login', v_winner.twitch_login,
    'currency_code', v_winner.currency_code,
    'amount', v_winner.amount,
    'morvanna_curse_applied', v_winner.morvanna_curse_applied,
    'morvanna_withheld_amount', v_winner.morvanna_withheld_amount,
    'wallet_credit_amount', v_winner.wallet_credit_amount,
    'balance', v_balance,
    'wallet_transaction_id', v_winner.wallet_transaction_id
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION public.geo_plus_daily_gcoin_claim_v1(p_profile_id uuid)
 RETURNS TABLE(status text, amount numeric, claim_day date, next_reset_at timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
#variable_conflict use_column
declare
  c_amount   constant numeric := 10;
  c_currency constant text    := 'GCOIN';
  v_now      timestamptz := plus_daily.clock_v1();
  v_day      date := plus_daily.day_v1(plus_daily.clock_v1());
  v_reset    timestamptz := ((plus_daily.day_v1(plus_daily.clock_v1()) + 1)::timestamp at time zone 'America/New_York');
  v_acc      record;
  v_key      text;
  v_ins      integer;
begin
  if p_profile_id is null then
    raise exception 'p_profile_id es obligatorio';
  end if;
  if geoarmy_owner_private.is_owner(p_profile_id) then
    return query select 'disabled'::text,null::numeric,null::date,null::timestamptz; return;
  end if;
  -- 1) interruptor (apagado → no toca nada)
  if coalesce((select c.value_seconds from public.plus_config c where c.key = 'daily_gcoin_enabled'), 0) <> 1 then
    return query select 'disabled'::text, null::numeric, null::date, null::timestamptz; return;
  end if;
  -- 1b) FILTRO DE PRUEBA (temporal): mientras plus_config.daily_gcoin_test_only <> 0, solo la cuenta de la lista de prueba (identidad Twitch real
  --     verificada por Supabase Auth) puede avanzar. Cualquier otra persona recibe exactamente la misma respuesta que con la misión apagada
  --     ('disabled'): no se registra nada, no se toca la billetera y la web no muestra tarjeta ni mensaje.
  if not plus_daily.test_gate_v1(p_profile_id) then
    return query select 'disabled'::text, null::numeric, null::date, null::timestamptz; return;
  end if;
  -- 2) el perfil existe
  if not exists (select 1 from public.profiles p where p.id = p_profile_id) then
    return query select 'profile_not_found'::text, null::numeric, null::date, null::timestamptz; return;
  end if;
  -- 3) Plus ACTIVO en este momento (la misma decisión única que usa la apariencia; VIP no cuenta ni resta)
  select a.access, a.status, a.seconds_left into v_acc from public.geo_plus_access_v1(p_profile_id) a;
  if not coalesce(v_acc.access, false) then
    return query select 'no_plus'::text, null::numeric, null::date, null::timestamptz; return;
  end if;
  -- 4) reclamo del día (una fila por perfil y día) + 5) crédito en la billetera, TODO en esta misma transacción
  v_key := 'plus_daily_gcoin:' || p_profile_id::text || ':' || to_char(v_day, 'YYYY-MM-DD');
  insert into plus_daily.claim_v1 (profile_id, claim_day, currency_code, amount, idempotency_key, plus_status, plus_seconds_left, claimed_at)
  values (p_profile_id, v_day, c_currency, c_amount, v_key, v_acc.status, v_acc.seconds_left, v_now)
  on conflict (profile_id, claim_day) do nothing;
  get diagnostics v_ins = row_count;
  if v_ins = 0 then
    return query select 'already_claimed'::text, c_amount, v_day, v_reset; return;
  end if;
  perform public.wallet_apply_transaction(
    p_profile_id      := p_profile_id,
    p_currency_code   := c_currency,
    p_amount          := c_amount,
    p_type            := 'earn',
    p_source          := 'plus_daily_gcoin',
    p_description     := 'Misión diaria Plus: entrar a Geo Army',
    p_metadata        := pg_catalog.jsonb_build_object('mission', 'plus_daily_gcoin', 'claim_day', v_day),
    p_created_by      := null,
    p_idempotency_key := v_key);
  return query select 'granted'::text, c_amount, v_day, v_reset;
end;
$function$
;

CREATE OR REPLACE FUNCTION christmas_2026.claim_tree(p_profile uuid, p_gift integer, p_day date, p_draw integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  c christmas_2026.tree_config%rowtype;
  prior christmas_2026.tree_claims%rowtype;
  d date;
  twitch text;
  rx text; n int; w int; eligible boolean;
  ux bigint; ug bigint; uv bigint; gx bigint; gg bigint; gv bigint;
  stock100 bigint; stock500 bigint; stock1000 bigint;
  k text; applied boolean; result jsonb;
begin
  if coalesce(auth.role(),'') <> 'service_role' then raise exception 'forbidden' using errcode='42501'; end if;
  if p_profile is null or p_gift is null or p_gift not between 1 and 24 then raise exception 'invalid_request'; end if;
  -- Serializa todas las aperturas: inventario, topes y créditos quedan en la misma transacción.
  if geoarmy_owner_private.is_owner(p_profile) then return jsonb_build_object('status','owner_excluded'); end if;
  select * into c from christmas_2026.tree_config where id for update;
  if not found or not c.enabled then return jsonb_build_object('status','disabled'); end if;
  d := p_day;
  if d not between c.start_day and c.end_day then return jsonb_build_object('status','outside_window'); end if;
  if p_gift <> extract(day from d)::int then return jsonb_build_object('status','gift_not_available'); end if;
  select p.twitch_id into twitch from public.profiles p where p.id=p_profile;
  if not found or twitch is null or btrim(twitch)='' then return jsonb_build_object('status','profile_required'); end if;
  select * into prior from christmas_2026.tree_claims where twitch_id=twitch and claim_day=d;
  if found then
    if prior.profile_id<>p_profile then return jsonb_build_object('status','already_claimed'); end if;
    return jsonb_build_object('status','already_claimed','day',d,'gift',prior.gift,'reward',prior.reward,'amount',prior.amount);
  end if;
  select coalesce(sum(amount) filter(where reward='XP' and twitch_id=twitch),0),
         coalesce(sum(amount) filter(where reward='GCOIN' and twitch_id=twitch),0),
         count(*) filter(where reward='VBUCKS' and twitch_id=twitch),
         coalesce(sum(amount) filter(where reward='XP'),0),
         coalesce(sum(amount) filter(where reward='GCOIN'),0),
         coalesce(sum(amount) filter(where reward='VBUCKS'),0),
         count(*) filter(where reward='VBUCKS' and amount=100),
         count(*) filter(where reward='VBUCKS' and amount=500),
         count(*) filter(where reward='VBUCKS' and amount=1000)
    into ux,ug,uv,gx,gg,gv,stock100,stock500,stock1000 from christmas_2026.tree_claims;
  -- Sorteo base de 10.000 puntos de probabilidad.
  w := p_draw;
  if w is null or w not between 0 and 9999 then raise exception 'invalid_draw'; end if;
  select v.reward,v.amount into rx,n from (values
    ('XP',10,3500),('XP',25,5000),('XP',50,5700),('XP',100,5950),('XP',200,6000),
    ('GCOIN',10,8500),('GCOIN',25,9500),('GCOIN',100,9700),
    ('VBUCKS',100,9900),('VBUCKS',500,9980),('VBUCKS',1000,10000)
  ) v(reward,amount,upper_bound) where w<v.upper_bound order by v.upper_bound limit 1;
  eligible := case rx
    when 'XP' then ux+n<=c.xp_user_cap and gx+n<=c.xp_global_cap
    when 'GCOIN' then ug+n<=c.gcoin_user_cap and gg+n<=c.gcoin_global_cap
    when 'VBUCKS' then uv=0 and gv+n<=c.vb_global_cap and
      case n when 100 then stock100<10 when 500 then stock500<2 when 1000 then stock1000<1 else false end
    else false end;
  -- El agotamiento nunca aumenta la probabilidad de V-Bucks ni permite sobrepasar topes.
  -- Alternativa: 10 XP, luego 10 G-Coins, o recuerdo simbólico sin saldo.
  if not eligible then
    if ux+10<=c.xp_user_cap and gx+10<=c.xp_global_cap then rx:='XP';n:=10;
    elsif ug+10<=c.gcoin_user_cap and gg+10<=c.gcoin_global_cap then rx:='GCOIN';n:=10;
    else rx:='SOUVENIR';n:=0; end if;
  end if;
  k:='christmas_tree_2026:'||p_profile::text||':'||d::text;
  insert into christmas_2026.tree_claims(profile_id,twitch_id,claim_day,gift,reward,amount,idempotency_key)
    values(p_profile,twitch,d,p_gift,rx,n,k);
  if rx='XP' then
    -- El CHECK actual de xp_transactions no admite un source nuevo.
    -- admin_grant es el tipo técnico permitido; el motivo y la clave identifican Navidad.
    select a.applied into applied from public._apply_xp_change(p_profile,n,'admin_grant',k,null,'Árbol de Navidad 2026',null) a;
    if applied is distinct from true then raise exception 'xp_not_applied'; end if;
  elsif rx in ('GCOIN','VBUCKS') then
    perform public.wallet_apply_transaction(p_profile,rx,n,'earn','christmas_tree_2026',
      'Árbol de Navidad 2026',jsonb_build_object('claim_day',d,'gift',p_gift),null,k);
  end if;
  return jsonb_build_object('status','granted','day',d,'gift',p_gift,'reward',rx,'amount',n);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.geo_plus_twitch_claim_v1(p_profile_id uuid, p_mission text, p_week_start date DEFAULT NULL::date)
 RETURNS TABLE(status text, amount numeric, week_start date, next_reset_at timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
#variable_conflict use_column
declare
  c_currency constant text := 'GCOIN';
  v_now timestamptz := plus_twitch.clock_v1();
  v_cur_week date := plus_twitch.week_start_v1(plus_twitch.clock_v1());
  v_week date; v_tw text; v_acc record; v_target bigint; v_amount numeric; v_evidence bigint; v_key text; v_ins integer; v_source text; v_desc text; v_reset timestamptz;
begin
  if p_profile_id is null then raise exception 'p_profile_id es obligatorio'; end if;
  if geoarmy_owner_private.is_owner(p_profile_id) then
    return query select 'disabled'::text,null::numeric,null::date,null::timestamptz; return;
  end if;
  if p_mission is null or p_mission not in ('chat_messages', 'redeem_points') then
    return query select 'bad_mission'::text, null::numeric, null::date, null::timestamptz; return;
  end if;
  if plus_twitch.cfg_v1(case p_mission when 'chat_messages' then 'twitch_chat_claim_enabled' else 'twitch_redeem_claim_enabled' end, 0) <> 1 then
    return query select 'disabled'::text, null::numeric, null::date, null::timestamptz; return;
  end if;
  select p.twitch_id into v_tw from public.profiles p where p.id = p_profile_id;
  if not found then return query select 'profile_not_found'::text, null::numeric, null::date, null::timestamptz; return; end if;
  if v_tw is null or v_tw !~ '^[0-9]{1,20}$' then return query select 'no_twitch_link'::text, null::numeric, null::date, null::timestamptz; return; end if;
  select a.access, a.status into v_acc from public.geo_plus_access_v1(p_profile_id) a;
  if not coalesce(v_acc.access, false) then return query select 'no_plus'::text, null::numeric, null::date, null::timestamptz; return; end if;
  if p_mission = 'redeem_points' and (select count(*) from plus_twitch.redeem_rewards_v1) <> 2 then
    return query select 'not_configured'::text, null::numeric, null::date, null::timestamptz; return;
  end if;
  v_week := coalesce(p_week_start, v_cur_week);
  if v_week <> v_cur_week and not (v_week = v_cur_week - 7 and v_now < plus_twitch.week_end_v1(v_week) + (plus_twitch.cfg_v1('twitch_claim_grace_s', 172800) * interval '1 second')) then
    return query select 'week_closed'::text, null::numeric, null::date, null::timestamptz; return;
  end if;
  v_reset := plus_twitch.week_end_v1(v_week);
  v_amount := plus_twitch.cfg_v1(case p_mission when 'chat_messages' then 'twitch_chat_reward' else 'twitch_redeem_reward' end, 0);
  if v_amount <= 0 then return query select 'reward_not_set'::text, null::numeric, v_week, v_reset; return; end if;
  if exists (select 1 from plus_twitch.claim_v1 c where c.profile_id = p_profile_id and c.mission = p_mission and c.week_start = v_week) then
    return query select 'already_claimed'::text, v_amount, v_week, v_reset; return;
  end if;
  v_target := plus_twitch.cfg_v1(case p_mission when 'chat_messages' then 'twitch_chat_target' else 'twitch_redeem_target' end, 0);
  if p_mission = 'chat_messages' then
    v_evidence := coalesce((select w.counted from plus_twitch.chat_week_v1 w where w.week_start = v_week and w.twitch_user_id = v_tw), 0);
  else
    v_evidence := plus_twitch.redeem_total_v1(v_tw, v_week, v_now);
  end if;
  if v_target <= 0 or v_evidence < v_target then return query select 'not_ready'::text, v_amount, v_week, v_reset; return; end if;
  v_key := 'plus_twitch_' || p_mission || ':' || p_profile_id::text || ':' || pg_catalog.to_char(v_week, 'YYYY-MM-DD');
  insert into plus_twitch.claim_v1 (profile_id, mission, week_start, currency_code, amount, evidence, idempotency_key, plus_status, claimed_at)
  values (p_profile_id, p_mission, v_week, c_currency, v_amount, v_evidence, v_key, v_acc.status, v_now)
  on conflict (profile_id, mission, week_start) do nothing;
  get diagnostics v_ins = row_count;
  if v_ins = 0 then return query select 'already_claimed'::text, v_amount, v_week, v_reset; return; end if;
  v_source := case p_mission when 'chat_messages' then 'plus_twitch_chat' else 'plus_twitch_redeem' end;
  v_desc := case p_mission when 'chat_messages' then 'Misión semanal Plus: mensajes en el chat de Twitch' else 'Misión semanal Plus: canjes de puntos de canal de Twitch' end;
  if p_mission = 'redeem_points' then
    insert into plus_twitch.claim_redemption_v1 (profile_id, mission, week_start, redemption_id, cost, status_at_claim)
    select p_profile_id, p_mission, v_week, r.redemption_id, r.cost, r.status
      from plus_twitch.redemption_v1 r
     where r.twitch_user_id = v_tw and r.week_start = v_week and plus_twitch.redeem_counts_v1(r.status, r.reward_id, r.redeemed_at, v_now);
  end if;
  perform public.wallet_apply_transaction(
    p_profile_id := p_profile_id, p_currency_code := c_currency, p_amount := v_amount, p_type := 'earn', p_source := v_source, p_description := v_desc,
    p_metadata := pg_catalog.jsonb_build_object('mission', p_mission, 'week_start', v_week, 'evidence', v_evidence, 'target', v_target),
    p_created_by := null, p_idempotency_key := v_key);
  return query select 'granted'::text, v_amount, v_week, v_reset;
end;
$function$
;

CREATE OR REPLACE FUNCTION christmas_2026.santa_candidates()
 RETURNS TABLE(profile_id uuid, display_name text, xp integer, general_position integer, workshop_days integer, ranking_points numeric, workshop_points numeric, score numeric, santa_position integer)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 with general as (
 select p.id,row_number() over(order by p.xp desc,p.created_at,p.id)::int gp,count(*) over()::int n from public.profiles p where p.xp>0 and not geoarmy_owner_private.is_owner(p.id)
 ), work as (
 select c.twitch_id,count(*)::int days from christmas_2026.workshop_contributions c group by c.twitch_id
 ), base as (
 select p.id,coalesce(nullif(p.display_name,''),p.twitch_login,'Miembro') nm,p.xp,g.gp,coalesce(w.days,0) days,
 case when g.gp is null then 0::numeric when g.n=1 then 75::numeric else 75::numeric*(g.n-g.gp)/(g.n-1) end rp,
 25::numeric*least(coalesce(w.days,0),24)/24 wp,p.created_at
 from public.profiles p left join general g on g.id=p.id left join work w on w.twitch_id=p.twitch_id
 where p.twitch_id is not null and btrim(p.twitch_id)<>'' and p.role is distinct from 'admin' and upper(btrim(p.country_code)) ~ '^[A-Z]{2}$'
 ), ranked as (
 select b.*,row_number() over(order by b.rp+b.wp desc,b.xp desc,b.days desc,b.created_at,b.id)::int pos from base b
 )
 select id,nm,xp,gp,days,round(rp,2),round(wp,2),round(rp+wp,2),pos from ranked;
$function$
;

CREATE OR REPLACE FUNCTION public.geo_plus_pinata_attempt_v1(p_profile_id uuid, p_pinata text, p_request_id uuid, p_max_cost numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  c_free constant integer := 5; c_cost constant numeric := 5; c_cur constant text := 'GCOIN';
  v_now  timestamptz := plus_daily.clock_v1();
  v_day  date := plus_daily.day_v1(plus_daily.clock_v1());
  v_acc  record; v_ds record; v_att record; v_bal record; v_prize record; v_tx public.wallet_transactions;
  v_n int; v_paid boolean; v_real numeric; v_id uuid; v_code text; v_key text; v_ckey text; v_txid text; v_res jsonb; v_off numeric;
  v_paused boolean; v_msg text; v_det text; v_cls text; v_rec jsonb; v_dec record; v_rep jsonb; v_defer text[]; v_defer_init text[];
begin
  if p_profile_id is null or p_request_id is null then raise exception 'p_profile_id y p_request_id son obligatorios'; end if;
  if p_pinata not in ('fortnite','ow') then raise exception 'piñata desconocida'; end if;
  if p_max_cost is null or p_max_cost not in (0, c_cost) then raise exception 'p_max_cost debe ser 0 (gratis) o % (pago confirmado)', c_cost; end if;
  if geoarmy_owner_private.is_owner(p_profile_id) then
    return pg_catalog.jsonb_build_object('status','disabled','state',public.geo_plus_pinata_status_v1(p_profile_id,p_pinata));
  end if;
  -- 1) interruptor, perfil y Plus ACTIVO (misma decisión única que el resto de Plus). Sin acceso NO se juega, pero la persona sigue viendo sus premios (status/lookup).
  --    OJO: estas negativas se devuelven ANTES de mirar el request_id; por eso 'no_plus'/'disabled' NO significan «ese intento no existe» y la web debe usar lookup().
  if coalesce((select c.value_seconds from public.plus_config c where c.key = 'pinata_' || p_pinata || '_enabled'), 0) <> 1 then
    return pg_catalog.jsonb_build_object('status', 'disabled', 'state', public.geo_plus_pinata_status_v1(p_profile_id, p_pinata));
  end if;
  if not exists (select 1 from public.profiles p where p.id = p_profile_id) then
    return pg_catalog.jsonb_build_object('status', 'error', 'state', public.geo_plus_pinata_status_v1(p_profile_id, p_pinata));
  end if;
  select a.access into v_acc from public.geo_plus_access_v1(p_profile_id) a;
  if not coalesce(v_acc.access, false) then
    return pg_catalog.jsonb_build_object('status', 'no_plus', 'state', public.geo_plus_pinata_status_v1(p_profile_id, p_pinata));
  end if;
  -- 2a) (rev. 6) BLOQUEO 0: fila de PAUSA de la piñata (FOR UPDATE, hasta el final de la transacción). Va PRIMERO y FUERA de la subtransacción de abajo: así sigue tomado cuando
  --     un fallo de crédito revierte la subtransacción y se guarda la pausa. Ningún otro intento de ESTA piñata puede pasar entre el fallo y la pausa. (La otra piñata es independiente.)
  insert into plus_pinata.pause_v1 (pinata) values (p_pinata) on conflict do nothing;
  select z.paused into v_paused from plus_pinata.pause_v1 z where z.pinata = p_pinata for update;
  -- 2) BLOQUEO 1: fila (piñata, día). Serializa a TODAS las personas y pestañas que juegan ESTA piñata; la otra piñata es independiente.
  insert into plus_pinata.day_state_v1 (pinata, day) values (p_pinata, v_day) on conflict do nothing;
  select * into v_ds from plus_pinata.day_state_v1 d where d.pinata = p_pinata and d.day = v_day for update;
  -- 3) mismo request_id => mismo resultado, sin volver a cobrar, sortear ni acreditar (va ANTES del cierre y del costo: si ese intento fue el que ganó, se devuelve su resultado).
  --    La autorización ORIGINAL manda: el p_max_cost de este reintento se ignora.
  select * into v_att from plus_pinata.attempt_v1 a where a.profile_id = p_profile_id and a.pinata = p_pinata and a.request_id = p_request_id;
  if found then
    return pg_catalog.jsonb_build_object('status', 'duplicate', 'attempt_id', v_att.id, 'outcome', v_att.outcome, 'prize_code', v_att.prize_code, 'paid', v_att.paid,
      'cost', v_att.cost, 'authorized_cost', v_att.max_cost, 'credit', plus_pinata.credit_v1(v_att.id), 'state', plus_pinata.state_v1(p_profile_id, p_pinata, v_day));
  end if;
  -- 3a) (rev. 7) DECISIÓN YA TOMADA para este id: se repite TAL CUAL, aunque ahora haya saldo, la piñata esté abierta o la pausa se haya levantado. Así la respuesta definitiva que recibió
  --      la web es verdad también para una petición anterior con ese id que llegue tarde. Se lee BAJO los bloqueos de arriba: quien decidió ya confirmó su transacción.
  select * into v_dec from plus_pinata.decision_v1 d where d.profile_id = p_profile_id and d.pinata = p_pinata and d.request_id = p_request_id;
  if found then
    return plus_pinata.decision_reply_v1(p_profile_id, p_pinata, v_dec.decision, v_dec.max_cost, v_dec.required_cost, v_day);
  end if;
  -- 3b) (rev. 5) PIÑATA EN PAUSA por fallos al acreditar: los intentos NUEVOS se rechazan sin efectos (va DESPUÉS del duplicate: un id ya registrado sigue viéndose)
  if v_paused then       -- leído BAJO el bloqueo de la fila de pausa: no hay ventana entre un fallo y su pausa
    return plus_pinata.decide_v1(p_profile_id, p_pinata, p_request_id, 'paused', p_max_cost, null, v_day);     -- (rev. 7) decisión guardada (decided: true)
  end if;
  -- 4) piñata cerrada: SIN efectos (ni intento, ni gratis consumido, ni cobro)
  if v_ds.winner_profile_id is not null then
    return plus_pinata.decide_v1(p_profile_id, p_pinata, p_request_id, 'closed', p_max_cost, null, v_day);
  end if;
  -- 5) ¿gratis o de pago?  (el conteo se lee BAJO el bloqueo de la piñata: ninguna otra pestaña puede colarse entre esta lectura y el registro)
  select count(*) into v_n from plus_pinata.attempt_v1 a where a.profile_id = p_profile_id and a.pinata = p_pinata and a.day = v_day;
  v_paid := v_n >= c_free;
  v_real := case when v_paid then c_cost else 0 end;
  -- 5b) (rev. 4) AUTORIZACIÓN DE COSTO: si el costo REAL supera lo que ESTE request_id autorizó, se pide confirmación. Todavía NO se ha cobrado, sorteado ni registrado nada.
  if v_real > p_max_cost then
    return plus_pinata.decide_v1(p_profile_id, p_pinata, p_request_id, 'confirm_required', p_max_cost, v_real, v_day);
  end if;
  v_id := gen_random_uuid();
  begin    -- (rev. 6) SUBTRANSACCIÓN: cobro + sorteo + registro + cierre + crédito. Un fallo del crédito (PN001) la revierte ENTERA y lo atiende el handler de abajo.
  if v_paid then
    -- BLOQUEO 2: saldo GCOIN del perfil. Se comprueba BAJO el bloqueo para no depender de que la billetera falle.
    select b.balance, b.reserved into v_bal from public.wallet_balances b where b.profile_id = p_profile_id and b.currency_code = c_cur for update;
    if not found or (v_bal.balance - coalesce(v_bal.reserved, 0)) < c_cost then
      return plus_pinata.decide_v1(p_profile_id, p_pinata, p_request_id, 'insufficient_funds', p_max_cost, null, v_day);   -- (rev. 7) decisión guardada: un intento anterior con este id que llegue tarde NO cobrará aunque el saldo suba
    end if;
    v_key := 'plus_pinata:' || p_pinata || ':' || p_profile_id::text || ':' || p_request_id::text;
    perform public.wallet_apply_transaction(
      p_profile_id      := p_profile_id,
      p_currency_code   := c_cur,
      p_amount          := -c_cost,
      p_type            := 'spend',
      p_source          := 'plus_pinata_attempt',
      p_description     := 'Piñata Plus (' || p_pinata || '): intento extra',
      p_metadata        := pg_catalog.jsonb_build_object('pinata', p_pinata, 'day', v_day, 'attempt_id', v_id, 'request_id', p_request_id),
      p_created_by      := null,
      p_idempotency_key := v_key);
  end if;
  -- 6) sorteo en el SERVIDOR
  v_code := plus_pinata.draw_v1(p_pinata);
  insert into plus_pinata.attempt_v1 (id, profile_id, pinata, day, request_id, seq, paid, cost, max_cost, outcome, prize_code, created_at)
  values (v_id, p_profile_id, p_pinata, v_day, p_request_id, v_n + 1, v_paid, v_real, p_max_cost,
          case when v_code is null then 'lose' else 'win' end, v_code, v_now);
  -- 7) ganar = cerrar ESTA piñata hasta mañana + ACREDITAR el premio en la billetera (misma transacción)
  if v_code is not null then
    update plus_pinata.day_state_v1 set winner_profile_id = p_profile_id, winner_attempt_id = v_id, prize_code = v_code, closed_at = v_now
     where pinata = p_pinata and day = v_day and winner_profile_id is null;
    begin   -- (rev. 5) TODO fallo del crédito sale con el código propio PN001: (rev. 7: comentario corregido) el handler EXCEPTION de la subtransacción externa lo atiende en la misma transacción; solo si eso falla sale a la Edge Function (red de seguridad)
      select z.label, z.currency_code, z.amount into v_prize from plus_pinata.prize_v1 z where z.pinata = p_pinata and z.prize_code = v_code;
      v_ckey := 'plus_pinata:prize:' || p_pinata || ':' || p_profile_id::text || ':' || p_request_id::text;     -- una clave por intento: el crédito no se puede aplicar dos veces
      -- Si esa clave YA está en el libro pero el intento no existe, algo ajeno tocó el libro: NO se acredita otra vez (se aborta todo; conciliar a mano).
      if exists (select 1 from public.wallet_transactions t where t.idempotency_key = v_ckey) then
        raise exception 'plus_pinata_key_already_in_ledger: la clave % ya existe en el libro; no se acredita de nuevo', v_ckey;
      end if;
      -- UNA llamada al motor existente (mismo punto de entrada que cumpleaños y SvV). NO se escribe wallet_balances a mano.
      v_txid := public.debt_wallet_earn(p_profile_id, v_prize.currency_code, v_prize.amount::numeric, 'plus_pinata_prize', v_ckey,
                  'Premio piñata Plus (' || p_pinata || '): ' || v_prize.label,
                  pg_catalog.jsonb_build_object('pinata', p_pinata, 'day', v_day, 'attempt_id', v_id, 'request_id', p_request_id, 'prize_code', v_code), null::uuid);
      select * into v_tx from public.wallet_transactions t where t.idempotency_key = v_ckey;
      if not found or v_tx.profile_id is distinct from p_profile_id or v_tx.currency_code is distinct from v_prize.currency_code
         or v_tx.type is distinct from 'earn' or v_tx.amount is distinct from v_prize.amount::numeric then
        raise exception 'plus_pinata_ledger_mismatch: el asiento del premio no coincide con lo esperado';
      end if;
      -- Reglas de deudas: si el ganador debe en esa moneda, el motor compensa YA con lo disponible (igual que svv_apply_one_payout). Nunca toca lo reservado.
      v_res := debt_private.debt_collect_available(p_profile_id, v_prize.currency_code, 'credit');
      v_off := coalesce((v_res ->> 'collected')::numeric, 0);
      insert into plus_pinata.award_v1 (attempt_id, profile_id, pinata, day, prize_code, label, currency_code, amount, debt_offset, wallet_tx_id, wallet_key, created_at)
      values (v_id, p_profile_id, p_pinata, v_day, v_code, v_prize.label, v_prize.currency_code, v_prize.amount, v_off, coalesce(v_txid, v_tx.id::text), v_ckey, v_now);
      -- (rev. 8.1) DISPARADORES DIFERIDOS DE LA BILLETERA DENTRO DEL BLOQUE. Los reales (debt_wallet_hook_ins / debt_wallet_hook_upd, CONSTRAINT TRIGGER DEFERRABLE INITIALLY DEFERRED
      --   sobre wallet_balances) se ejecutan en el COMMIT y un error allí NO pasa por este bloque (ni por el handler PN001 de abajo): la transacción se revierte entera pero no queda
      --   incidente, pausa ni decisión. Para que sus errores se traten igual que cualquier otro fallo del crédito, se ADELANTAN aquí con SET CONSTRAINTS … IMMEDIATE (efecto
      --   retroactivo: los eventos ya encolados se ejecutan en este mismo instante, DENTRO de la subtransacción, con la fila de pausa todavía bloqueada) y se devuelven a su modo anterior.
      --   Alcance: SOLO las restricciones DEFERRABLE de las tablas que toca el crédito (public: wallet_balances, wallet_transactions, debt_records, debt_movements, debt_pending_obligations,
      --   legacy_gcoin_idempotency_registry_v1), leídas del catálogo en cada ganador con su nombre calificado (la función corre con search_path vacío). NO cubre: otras restricciones
      --   diferidas de otras tablas, errores propios del COMMIT (serialización, corte de red, fallo de disco/replicación) ni nada que ocurra después de esta línea.
      --   Va DESPUÉS de debt_collect_available a propósito: así debt_offset se calcula con la compensación explícita y el disparador (ya sin nada que cobrar) no la cambia.
      select pg_catalog.array_agg(pg_catalog.quote_ident(n.nspname) || '.' || pg_catalog.quote_ident(k.conname) order by n.nspname, k.conname),
             pg_catalog.array_agg(pg_catalog.quote_ident(n.nspname) || '.' || pg_catalog.quote_ident(k.conname) order by n.nspname, k.conname) filter (where k.condeferred)
        into v_defer, v_defer_init
        from pg_catalog.pg_constraint k
        join pg_catalog.pg_class c on c.oid = k.conrelid
        join pg_catalog.pg_namespace n on n.oid = c.relnamespace
       where k.condeferrable and n.nspname = 'public'
         and c.relname in ('wallet_balances', 'wallet_transactions', 'debt_records', 'debt_movements', 'debt_pending_obligations', 'legacy_gcoin_idempotency_registry_v1');
      if v_defer is not null then
        execute 'set constraints ' || pg_catalog.array_to_string(v_defer, ', ') || ' immediate';          -- aquí se ejecutan los disparadores diferidos; si fallan, PN001 (abajo)
        if v_defer_init is not null then
          execute 'set constraints ' || pg_catalog.array_to_string(v_defer_init, ', ') || ' deferred';    -- se restaura el modo inicial de las que eran diferidas
        end if;
      end if;
    exception when others then
      raise exception 'plus_pinata_credit_failed: %', pg_catalog.left(sqlerrm, 160) using errcode = 'PN001', detail = 'inner_sqlstate=' || sqlstate;
    end;
  end if;
  return pg_catalog.jsonb_build_object('status', 'ok', 'attempt_id', v_id, 'outcome', case when v_code is null then 'lose' else 'win' end,
    'prize_code', v_code, 'paid', v_paid, 'cost', v_real, 'authorized_cost', p_max_cost, 'credit', plus_pinata.credit_v1(v_id),
    'state', plus_pinata.state_v1(p_profile_id, p_pinata, v_day));
  exception when sqlstate 'PN001' then
    -- (rev. 6) Aquí la subtransacción YA se revirtió: no quedan cobro, intento, cierre ni premio. La fila de pausa SIGUE bloqueada por esta transacción.
    get stacked diagnostics v_msg = message_text, v_det = pg_exception_detail;
    v_cls := coalesce(substring(v_det from 'inner_sqlstate=([0-9A-Za-z]{5})'), 'unknown');
    begin
      v_rec := plus_pinata.record_failure_v1(p_pinata, p_profile_id, p_request_id, v_cls, v_msg);
      -- (rev. 7) si esta transacción acaba de pausar la piñata (o ya estaba), este id queda DECIDIDO como 'paused' bajo el mismo bloqueo (el intento no existe: se revirtió y ningún otro pudo entrar).
      if (v_rec ->> 'paused')::boolean then
        v_rep := plus_pinata.decide_v1(p_profile_id, p_pinata, p_request_id, 'paused', p_max_cost, null, v_day) || pg_catalog.jsonb_build_object('newly_paused', (v_rec ->> 'newly_paused')::boolean);
      end if;
    exception when others then
      -- No se pudo guardar el incidente/pausa: se revierte TODO y se propaga PN001 (red de seguridad: la Edge Function lo reporta aparte; ver intervalo en las instrucciones).
      raise exception 'plus_pinata_credit_failed: %', pg_catalog.left(v_msg, 160) using errcode = 'PN001', detail = 'inner_sqlstate=' || v_cls;
    end;
    if v_rep is not null then return v_rep; end if;
    -- Bajo el umbral: el intento NO existe (revertido), el incidente SÍ quedó guardado. Reintentar con el mismo id vuelve a sortear.
    return pg_catalog.jsonb_build_object('status', 'credit_failed', 'state', plus_pinata.state_v1(p_profile_id, p_pinata, v_day));
  end;
end $function$
;

CREATE OR REPLACE FUNCTION geo_awards_2026.finalists(p_category text)
 RETURNS TABLE(k text, login text, display_name text, avatar text, twitch_id text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
select 'm:'||f.login,f.login,coalesce(d.display_name,f.login),d.avatar,f.twitch_id
from geo_awards_2026.fixed f left join geo_awards_2026.directory() d on d.twitch_id=f.twitch_id where f.category=p_category and not geoarmy_owner_private.excluded_legacy_candidate(f.twitch_id,f.login)
union all
select d.k,d.login,d.display_name,d.avatar,d.twitch_id from geo_awards_2026.directory() d
join (select b.candidate,rank() over(order by count(*) desc) pos from geo_awards_2026.ballots b
cross join geo_awards_2026.settings s where b.category=p_category and b.stage='nominate' and b.updated_at<s.noms_end group by b.candidate) n on n.candidate=d.k and n.pos<=5
where exists(select 1 from geo_awards_2026.categories c where c.code=p_category and c.kind='nominated')
$function$
;

CREATE OR REPLACE FUNCTION geo_awards_2026.settle()
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare cfg geo_awards_2026.settings%rowtype; cat record; j text; begin
 select * into cfg from geo_awards_2026.settings;
 if not cfg.enabled or clock_timestamp()<cfg.gala_at then return; end if;
 perform pg_catalog.pg_advisory_xact_lock(2026123107);
 for cat in select * from geo_awards_2026.categories c where not exists(select 1 from geo_awards_2026.settled s where s.category=c.code) order by sort loop
  if cat.kind in ('fixed','nominated') then
   select b.candidate into j from geo_awards_2026.ballots b where b.category=cat.code and b.stage='jury' and b.voter_twitch_id=cfg.owner_twitch_id;
   if not exists(select 1 from geo_awards_2026.ballots b where b.category=cat.code and b.stage='vote' and b.updated_at<cfg.closes_at) then
     insert into geo_awards_2026.settled(category,note) values(cat.code,'Sin votos comunitarios válidos');continue;
   end if;
   if j is null then continue;end if;
   with v as (select candidate,count(*) n from geo_awards_2026.ballots where category=cat.code and stage='vote' and updated_at<cfg.closes_at group by candidate),
   q as (select f.*,coalesce(v.n,0) n,coalesce(cfg.community_weight*v.n/nullif(max(coalesce(v.n,0)) over(),0),0) cp,
      cfg.web_weight*coalesce(m.web_fraction,0) wp,case when f.k=j then cfg.jury_weight else 0 end jp
      from geo_awards_2026.finalists(cat.code) f left join v on v.candidate=f.k left join geo_awards_2026.metrics() m on m.twitch_id=f.twitch_id),
   scored as (select q.*,cp+wp+jp total from q), ranked as (select scored.*,dense_rank() over(order by total desc,n desc,wp desc,jp desc) r from scored)
   insert into geo_awards_2026.winners(category,candidate,login,display_name,twitch_id,avatar,community_votes,community_points,web_points,jury_points,total,source,coverage)
   select cat.code,k,login,display_name,twitch_id,avatar,n,round(cp,4),round(wp,4),jp,round(total,4),'Votación + actividad web + jurado','Registros disponibles de 2026' from ranked where r=1;
  elsif cat.kind='web' then
   with q as (select m.*,case cat.code when 'xp' then m.xp when 'streak' then m.best else m.missions end val from geo_awards_2026.metrics() m),
   r as (select q.*,dense_rank() over(order by val desc) pos from q where val>0)
   insert into geo_awards_2026.winners(category,candidate,login,display_name,twitch_id,avatar,metric,source,coverage)
   select cat.code,k,login,display_name,twitch_id,avatar,val,'Registros GEO ARMY',case when cat.code='streak' then 'Rachas disponibles desde 11 oct 2026' else 'XP y misiones disponibles desde 27 ago 2026' end from r where pos=1;
  else
   if not exists(select 1 from geo_awards_2026.external_inputs e where e.category=cat.code and not geoarmy_owner_private.excluded_legacy_candidate(e.twitch_id,e.login)) then continue; end if;
   with q as (select e.*,dense_rank() over(order by value desc) pos from geo_awards_2026.external_inputs e where e.category=cat.code and not geoarmy_owner_private.excluded_legacy_candidate(e.twitch_id,e.login))
   insert into geo_awards_2026.winners(category,candidate,login,display_name,twitch_id,avatar,metric,source,coverage)
   select cat.code,'e:'||q.login,q.login,coalesce(d.display_name,q.login),q.twitch_id,d.avatar,q.value,q.source,q.coverage from q left join geo_awards_2026.directory() d on d.twitch_id=q.twitch_id where q.pos=1;
  end if;
  insert into geo_awards_2026.settled(category,note) values(cat.code,case when exists(select 1 from geo_awards_2026.winners w where w.category=cat.code) then 'Premiado' else 'Sin datos válidos' end);
 end loop;
end $function$
;
commit;
-- Bot must filter candidates before drawing. service_record_winner rejects owner as final guard.
-- Existing awards, balances and pending entries are intentionally not deleted.
-- Remaining: birthday, pass rewards, store restrictions, game losses, all VPS/OBS flows, event simulations, client statuses.
