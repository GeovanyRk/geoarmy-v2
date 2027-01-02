-- OWNER only. No new balances outside the existing wallet engine.
create function public.ga_neon_exchange_v1(p_actor uuid,p_action text,p_request uuid default null,p_to text default null,p_receive integer default null,p_cost integer default null)
returns jsonb language plpgsql security definer set search_path = '' as $gx$
declare
 src text; price integer; k text; m jsonb; a record; b record;
 d public.wallet_transactions; c public.wallet_transactions; history jsonb;
begin
 if auth.role() is distinct from 'service_role' or p_actor is null
    or geoarmy_owner_private.is_owner(p_actor) is not true then
    raise exception 'LOCKED' using errcode='42501';
 end if;
 if p_action='history' then
   select coalesce(jsonb_agg(x.item order by x.ts desc),'[]'::jsonb) into history
   from (select t.created_at ts, t.metadata || jsonb_build_object('at',t.created_at) item
     from public.wallet_transactions t where t.profile_id=p_actor and t.source='neon_exchange_v1'
       and t.type='spend' order by t.created_at desc,t.id desc limit 50) x;
   return jsonb_build_object('history',history);
 end if;
 if p_action is distinct from 'convert' or p_request is null then raise exception 'INVALID'; end if;
 if p_to='VBUCKS' and p_receive in (200,500,800,1000,1500,2000) then
   src:='OWCOINS'; price:=(p_receive*5+12)/13;
 elsif p_to='OWCOINS' and p_receive in (500,1000,2000) then
   src:='VBUCKS'; price:=p_receive*13/5;
 else raise exception 'INVALID'; end if;
 if p_cost is distinct from price then raise exception 'REQUOTE'; end if;
 k:='gx1:'||p_actor::text||':'||p_request::text;
 m:=jsonb_build_object('id',p_request,'to',p_to,'received',p_receive,'cost',price,'from',src);
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('ga_owner:'||p_actor::text,0));
 select * into d from public.wallet_transactions where idempotency_key=k||':d';
 select * into c from public.wallet_transactions where idempotency_key=k||':c';
 if d.id is not null or c.id is not null then
   if d.metadata is distinct from m or c.metadata is distinct from m or d.profile_id is distinct from p_actor
      or c.profile_id is distinct from p_actor or d.amount is distinct from -price or c.amount is distinct from p_receive
      or d.currency_code is distinct from src or c.currency_code is distinct from p_to then raise exception 'CONFLICT'; end if;
   return m || jsonb_build_object('at',d.created_at);
 end if;
 perform 1 from public.wallet_balances where profile_id=p_actor and currency_code in ('OWCOINS','VBUCKS')
   order by currency_code for update;
 select * into strict a from public.debt_net_position(p_actor,src);
 select * into strict b from public.debt_net_position(p_actor,p_to);
 if a.debt is distinct from 0 or b.debt is distinct from 0 or a.pending is distinct from 0 or b.pending is distinct from 0 then
   raise exception 'REVIEW'; end if;
 if a.can_redeem is not true or a.libre is null or a.libre<price or a.balance-a.reserved<price then
   raise exception 'INSUFFICIENT'; end if;
 d:=public.wallet_apply_transaction(p_actor,src,-price,'spend','neon_exchange_v1','NEON EXCHANGE',m,p_actor,k||':d');
 c:=public.wallet_apply_transaction(p_actor,p_to,p_receive,'earn','neon_exchange_v1','NEON EXCHANGE',m,p_actor,k||':c');
 if d.id is null or c.id is null or not exists(select 1 from public.wallet_balances
    where profile_id=p_actor and currency_code=src and balance=a.balance-price and reserved=a.reserved)
    or not exists(select 1 from public.wallet_balances
    where profile_id=p_actor and currency_code=p_to and balance=b.balance+p_receive and reserved=b.reserved)
    then raise exception 'INTEGRITY'; end if;
 return m || jsonb_build_object('at',d.created_at);
end;
$gx$;
revoke all on function public.ga_neon_exchange_v1(uuid,text,uuid,text,integer,integer) from public, anon, authenticated;
grant execute on function public.ga_neon_exchange_v1(uuid,text,uuid,text,integer,integer) to service_role;