-- PUBLIC for registered profiles. No new balances outside the existing wallet engine.
create or replace function public.ga_neon_exchange_v1(p_actor uuid,p_action text,p_request uuid default null,p_to text default null,p_receive integer default null,p_cost integer default null)
returns jsonb language plpgsql security definer set search_path = '' as $gx$
declare
 src text; price integer; k text; m jsonb; a record; b record;
 d public.wallet_transactions; c public.wallet_transactions; history jsonb;
begin
 if auth.role() is distinct from 'service_role' or p_actor is null
    or not exists (select 1 from public.profiles where id=p_actor) then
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
do $test$
declare actor uuid := gen_random_uuid(); other uuid := gen_random_uuid(); rid uuid := gen_random_uuid(); hh jsonb; rr jsonb; v record;
begin
 begin
 perform set_config('request.jwt.claim.role','service_role',true);
 insert into auth.users(id,raw_app_meta_data,raw_user_meta_data) values(actor,'{"provider":"twitch"}',jsonb_build_object('provider_id','gx_test_'||actor,'user_name','gx_test_'||actor));
 if geoarmy_owner_private.is_owner(actor) then raise exception 'unexpected OWNER'; end if;
 perform public.wallet_apply_transaction(actor,'OWCOINS',3000,'earn','gx_rollback_test',null,null,null,'gx_test:'||actor||':ow');
 perform public.wallet_apply_transaction(actor,'VBUCKS',10000,'earn','gx_rollback_test',null,null,null,'gx_test:'||actor||':vb');
 for v in select * from (values ('VBUCKS',200,77),('VBUCKS',500,193),('VBUCKS',800,308),('VBUCKS',1000,385),('VBUCKS',1500,577),('VBUCKS',2000,770),('OWCOINS',500,1300),('OWCOINS',1000,2600),('OWCOINS',2000,5200)) as x(dest,qty,cost) loop
 rid:=gen_random_uuid();
 rr:=public.ga_neon_exchange_v1(actor,'convert',rid,v.dest,v.qty,v.cost);
 if rr is distinct from public.ga_neon_exchange_v1(actor,'convert',rid,v.dest,v.qty,v.cost) then raise exception 'retry mismatch';end if;
 if (select count(*) from public.wallet_transactions where profile_id=actor and source='neon_exchange_v1' and metadata->>'id'=rid::text)<>2 then raise exception 'duplicate or no movement'; end if;
 end loop;
 hh:=public.ga_neon_exchange_v1(actor,'history');
 if jsonb_array_length(hh->'history')<>9 then raise exception 'history mismatch';end if;
 begin
 perform public.ga_neon_exchange_v1(actor,'convert',rid,'VBUCKS',200,77);raise exception 'conflict missing';
 exception when raise_exception then if sqlerrm<>'CONFLICT' then raise;end if;end;
 begin
 perform public.ga_neon_exchange_v1(actor,'convert',gen_random_uuid(),'OWCOINS',490,1274);raise exception 'invalid missing';
 exception when raise_exception then if sqlerrm<>'INVALID' then raise;end if;end;
 begin
 perform public.ga_neon_exchange_v1(other,'history');raise exception 'unknown user allowed';
 exception when insufficient_privilege then if sqlerrm<>'LOCKED' then raise;end if;end;
 update public.wallet_balances set reserved=balance where profile_id=actor and currency_code='VBUCKS';
 begin
 perform public.ga_neon_exchange_v1(actor,'convert',gen_random_uuid(),'OWCOINS',500,1300);raise exception 'reserve missing';
 exception when raise_exception then if sqlerrm<>'INSUFFICIENT' then raise;end if;end;
 raise exception 'GX_TEST_ROLLBACK_OK' using errcode='P1234';
 exception when sqlstate 'P1234' then if sqlerrm<>'GX_TEST_ROLLBACK_OK' then raise;end if;
 end;
 if exists(select 1 from auth.users where id=actor) or exists(select 1 from public.wallet_transactions where profile_id=actor) then raise exception 'rollback failed';end if;
end;$test$;