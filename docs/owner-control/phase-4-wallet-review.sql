-- Phase 4 wallet review candidate. Requires phases 1-3.
-- Service-only endpoint. Do not enable client until the server handler is deployed and tested.
begin;
create function geoarmy_owner_private.adjust_wallet(p_actor uuid,p_request uuid,p_currency text,p_delta numeric,p_reason text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_input jsonb; v_result jsonb; v_old geoarmy_owner_private.audit%rowtype; v_tx public.wallet_transactions; v_dec smallint;
begin
  if coalesce(auth.role(),'')<>'service_role' or not geoarmy_owner_private.is_owner(p_actor) then raise exception 'owner required' using errcode='42501';end if;
  if p_request is null or p_currency is null or p_currency not in ('GCOIN','VBUCKS','OWCOINS','PAYPAL_USD','TWITCH_SUB')
      or p_delta is null or p_delta=0 or abs(p_delta)>1000000
      or p_reason is null or length(btrim(p_reason)) not between 1 and 300 then raise exception 'invalid input' using errcode='22023';end if;
  select decimals into v_dec from public.reward_types where code=p_currency and is_active;
  if v_dec is null or round(p_delta,v_dec)<>p_delta then raise exception 'invalid currency or decimals';end if;
  v_input:=jsonb_build_object('currency',p_currency,'delta',p_delta,'reason',btrim(p_reason));
  perform pg_advisory_xact_lock(hashtextextended('ga_owner:'||p_actor::text,0));
  select * into v_old from geoarmy_owner_private.audit where request_id=p_request;
  if found then
    if v_old.profile_id<>p_actor or v_old.action<>'adjust_wallet' or v_old.input<>v_input then raise exception 'request conflict';end if;
    return v_old.result;
  end if;
  v_tx:=public.wallet_apply_transaction(p_actor,p_currency,p_delta,'adjustment','owner_adjustment',btrim(p_reason),
      jsonb_build_object('owner_control',true),p_actor,'ga_owner_wallet:'||p_request::text);
  if v_tx.id is null or v_tx.profile_id<>p_actor or v_tx.amount<>p_delta or v_tx.currency_code<>p_currency then raise exception 'wallet mismatch';end if;
  v_result:=jsonb_build_object('transaction_id',v_tx.id,'currency',p_currency,'delta',p_delta);
  insert into geoarmy_owner_private.audit values(p_request,p_actor,'adjust_wallet',v_input,v_result,now());
  return v_result;
end $$;
revoke all on function geoarmy_owner_private.adjust_wallet(uuid,uuid,text,numeric,text) from public,anon,authenticated;
grant execute on function geoarmy_owner_private.adjust_wallet(uuid,uuid,text,numeric,text) to service_role;
create function public.ga_owner_wallet_adjust_v1(p_actor uuid,p_request uuid,p_currency text,p_delta numeric,p_reason text)
returns jsonb language sql security invoker set search_path='' as $$
select geoarmy_owner_private.adjust_wallet(p_actor,p_request,p_currency,p_delta,p_reason) $$;
revoke all on function public.ga_owner_wallet_adjust_v1(uuid,uuid,text,numeric,text) from public,anon,authenticated;
grant execute on function public.ga_owner_wallet_adjust_v1(uuid,uuid,text,numeric,text) to service_role;
commit;
-- Uses existing balance, reserved and debt guards. Never impersonates a service role from browser SQL.
-- Points are not yet mapped to a ledger; never treat them as GCOIN or Twitch points.
