-- Manual waitlist: grouped intentions, master-selected proposals and one customer choice; booking remains master-approved.
-- Existing offers and registrations are preserved; the periodic worker now expires only.
alter table pintart_private.portal_waitlist add column desired_times text[] not null default '{}',
 add column offer_times text[] not null default '{}', add column offered_by uuid;
alter table pintart_private.portal_waitlist add constraint wait_time_counts check(cardinality(desired_times)<=12 and cardinality(offer_times)<=12);
create function pintart_private.wait_time_array(j jsonb) returns text[]
language plpgsql immutable set search_path='' as $$
declare r text[];
begin
 if jsonb_typeof(j) is distinct from 'array' or jsonb_array_length(j)>12 then raise exception 'Escolha até 12 horários.' using errcode='22023';end if;
 if exists(select 1 from jsonb_array_elements_text(j) x(t) where t is null or t !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$') then raise exception 'Horário inválido.' using errcode='22023';end if;
 select coalesce(array_agg(distinct t order by t),'{}'::text[]) into r from jsonb_array_elements_text(j) x(t);
 return r;
end $$;
create function pintart_private.manual_wait_candidates(p jsonb,w pintart_private.portal_waitlist,dur int) returns text[]
language sql stable set search_path='' as $$
 select coalesce(array_agg(to_char(t,'HH24:MI') order by t),'{}'::text[])
 from generate_series(w.desired_date+pintart_private.day_start(p,w.desired_date),
 w.desired_date+pintart_private.day_end(p,w.desired_date)-dur*interval '1 minute',interval '30 minutes') x(t)
 where (cardinality(w.desired_times)=0 or to_char(t,'HH24:MI')=any(w.desired_times))
 and (w.desired_time is null or t::time=w.desired_time)
 and (w.period='any' or w.period='morning' and t::time<'12:00'::time or w.period='afternoon' and t::time>='12:00'::time)
 and pintart_private.portal_slot_available(p,w.desired_date,t::time,dur)
 and not exists(select 1 from pintart_private.portal_requests r where r.status='Solicitado' and r.appointment_date=w.desired_date
 and tsrange(r.appointment_date+r.start_time,r.appointment_date+r.start_time+r.duration_minutes*interval '1 minute','[)') && tsrange(t,t+dur*interval '1 minute','[)'))
 and not exists(select 1 from pintart_private.portal_waitlist o cross join lateral unnest(case when cardinality(o.offer_times)>0 then o.offer_times else array[to_char(o.offer_time,'HH24:MI')] end) z(ot)
 where o.id<>w.id and o.status='Ofertada' and o.expires_at>now() and o.desired_date=w.desired_date
 and (o.client_id=w.client_id or tsrange(o.desired_date+z.ot::time,o.desired_date+z.ot::time+o.offer_duration*interval '1 minute','[)') && tsrange(t,t+dur*interval '1 minute','[)')))
$$;
revoke all on function pintart_private.wait_time_array(jsonb),pintart_private.manual_wait_candidates(jsonb,pintart_private.portal_waitlist,int) from public,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION pintart_private.portal_loyalty_wait(action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=(select auth.uid()); cid text; p jsonb; v integer; base jsonb; rows jsonb; rows2 jsonb;
 w pintart_private.portal_waitlist%rowtype; cr pintart_private.cashback_requests%rowtype;
 a pintart_core.appointments%rowtype; ap jsonb; q jsonb; d date; sid text; period text; wanted time; amt numeric; cap numeric;
 wanted_times text[]; options text[]; candidates text[]; choice text; op text; 
 admin_action boolean:=action in ('admin_list','admin_decide','admin_waitlist','admin_wait_refresh');
 today date:=(now() at time zone 'America/Sao_Paulo')::date;
begin
 if action not in ('catalog','mine','wait_join','wait_accept','wait_withdraw','cashback_request','cashback_withdraw','admin_list','admin_decide','admin_waitlist','admin_wait_refresh') then
   return pintart_private.portal_workflow(action,args);
 end if;
 if uid is null then raise exception 'Entre na sua conta.' using errcode='42501'; end if;
 if admin_action then
   if not (select pintart_private.is_admin()) or (select auth.jwt()->>'aal') is distinct from 'aal2'
     then raise exception 'Acesso administrativo com segundo fator obrigatório.' using errcode='42501'; end if;
 else
   cid:=pintart_private.portal_identity();
   if cid is null then raise exception 'Conta não vinculada a uma cliente autorizada.' using errcode='42501'; end if;
 end if;
 if action in ('wait_join','wait_accept','wait_withdraw','cashback_request','cashback_withdraw','admin_decide','admin_wait_refresh','admin_waitlist') then
   perform 1 from pintart_private.state_head where id=1 for update;
    select payload,version into strict p,v from public.pintart_state where id=1;
 else
   perform 1 from pintart_private.state_head where id=1 for share;
    select payload,version into strict p,v from public.pintart_state where id=1;
 end if;
 if not admin_action then
   cid:=pintart_private.portal_identity();
   if cid is null then raise exception 'Conta não vinculada a uma cliente autorizada.' using errcode='42501'; end if;
 end if;
 if action='catalog' then
   return pintart_private.portal_workflow(action,args)||jsonb_build_object('wait_open',pintart_private.wait_enabled(p));
 elsif action='mine' then
   base:=pintart_private.portal_workflow(action,args);
   select coalesce(jsonb_agg(x||jsonb_build_object(
     'cashback_discount',pintart_private.cashback_discount(j),
     'cashback_max',case when p#>'{settings,loyalty}'='true'::jsonb and p#>'{settings,portalCashback}'='true'::jsonb
       and x->>'status' in ('Pendente','Confirmado') and (x->>'date')::date+(x->>'time')::time>now() at time zone 'America/Sao_Paulo'
       and not exists(select 1 from pintart_private.cashback_requests c where c.appointment_id=x->>'id' and c.status in ('Solicitado','Aprovado'))
       and not exists(select 1 from pintart_private.portal_changes c where c.appointment_id=x->>'id' and c.status='Solicitado' and c.kind='cancel')
       then pintart_private.cashback_cap(p,j,cid) else 0 end,
     'can_pix',coalesce((x->>'can_pix')::boolean,false) and (x->>'price')::numeric>pintart_private.cashback_discount(j)
   ) order by ord),'[]'::jsonb) into rows
   from jsonb_array_elements(base->'appointments') with ordinality as items(x,ord)
   join lateral (select a0 j from jsonb_array_elements(p->'appointments') a0 where a0->>'id'=x->>'id') z on true;
   base:=jsonb_set(base,'{appointments}',rows);
   select coalesce(jsonb_agg(x order by x->>'created_at' desc),'[]'::jsonb) into rows from (
     select jsonb_build_object('id',w0.id,'service',coalesce(s.name,'Serviço indisponível'),'date',w0.desired_date,'period',w0.period,'desired_time',to_char(w0.desired_time,'HH24:MI'),
       'status',case when w0.status='Ofertada' and (w0.expires_at<=now() or not pintart_private.wait_enabled(p)) then 'Expirada' else w0.status end,
       'desired_times',to_jsonb(w0.desired_times),'offer_times',to_jsonb(w0.offer_times),'manual',w0.offered_by is not null,'request_id',w0.request_id,'offer_time',to_char(w0.offer_time,'HH24:MI'),'offer_price',w0.offer_price,'expires_at',w0.expires_at,'created_at',w0.created_at) x
     from pintart_private.portal_waitlist w0 left join pintart_core.services s on s.id=w0.service_id
     where w0.client_id=cid order by w0.created_at desc limit 100
   ) z;
   select coalesce(jsonb_agg(x order by x->>'created_at' desc),'[]'::jsonb) into rows2 from (
     select jsonb_build_object('id',c.id,'appointment_id',c.appointment_id,'service',s.name,'date',a0.appointment_date,
       'amount',c.amount,'status',case when c.status='Aprovado' and a0.status='Concluído' then 'Resgatado'
         when c.status='Aprovado' and a0.status in ('Cancelado','No show') then 'Restituído' else c.status end,'created_at',c.created_at) x
     from pintart_private.cashback_requests c join pintart_core.appointments a0 on a0.id=c.appointment_id
       join pintart_core.services s on s.id=a0.service_id
     where c.client_id=cid and a0.client_id=cid order by c.created_at desc limit 100
   ) z;
   return base||jsonb_build_object('waitlist',rows,'cashback_requests',rows2);
 elsif action in ('admin_waitlist','admin_wait_refresh') then
   perform pintart_private.refresh_waitlist();
   op:=coalesce(args->>'operation','list');
   if op not in ('list','options','offer','decline') then raise exception 'Operação inválida.' using errcode='22023';end if;
   if op<>'list' then
     select * into w from pintart_private.portal_waitlist where id=(args->>'id')::uuid and status in ('Aguardando','Ofertada') for update;
     if not found then raise exception 'Inscrição indisponível. Atualize a fila.' using errcode='22023';end if;
     if op='decline' then
       update pintart_private.portal_waitlist set status='Retirada' where id=w.id;
       return jsonb_build_object('status','Retirada');
     end if;
     if not pintart_private.wait_enabled(p) then raise exception 'Lista de espera fechada.' using errcode='22023';end if;
     if not pintart_private.portal_owner_ok(w.client_id,w.owner_uid) then raise exception 'Cadastro da cliente indisponível.' using errcode='22023';end if;
     q:=pintart_private.portal_quote(p,w.client_id,w.service_id,w.desired_date);
     candidates:=pintart_private.manual_wait_candidates(p,w,(q->>'duration')::integer);
     if op='options' then return jsonb_build_object('times',to_jsonb(candidates),'duration',q->'duration','price',q->'price');end if;
     options:=pintart_private.wait_time_array(args->'times');
     if cardinality(options)<1 or not options <@ candidates then raise exception 'Selecione apenas horários disponíveis. Atualize as opções.' using errcode='22023';end if;
     -- Master-approved proposals apply only to these named times, price and duration.
     update pintart_private.portal_waitlist set status='Ofertada',offer_times=options,offer_time=options[1]::time,
       offer_duration=(q->>'duration')::int,offer_price=(q->>'price')::numeric,offered_by=uid,
       expires_at=least(now()+make_interval(mins=>least(1440,greatest(5,coalesce((p#>>'{settings,waitMinutes}')::integer,45)))),
         (w.desired_date+options[1]::time) at time zone 'America/Sao_Paulo') where id=w.id;
     return jsonb_build_object('status','Ofertada');
   end if;
   select coalesce(jsonb_agg(x order by x->>'created_at'),'[]'::jsonb) into rows from (
     select jsonb_build_object('id',w0.id,'client',coalesce(c.name,'Cadastro indisponível'),'service',coalesce(s.name,'Serviço indisponível'),
       'date',w0.desired_date,'period',w0.period,'desired_time',to_char(w0.desired_time,'HH24:MI'),'status',w0.status,
       'segment',case when pintart_private.client_recurring(w0.client_id,today+1) then 'recurring' else 'new' end,'offer_time',to_char(w0.offer_time,'HH24:MI'),
       'desired_times',to_jsonb(w0.desired_times),'offer_times',to_jsonb(w0.offer_times),'manual',w0.offered_by is not null,'request_id',w0.request_id,
       'expires_at',w0.expires_at,'created_at',w0.created_at) x
     from pintart_private.portal_waitlist w0 left join pintart_core.clients c on c.id=w0.client_id
       left join pintart_core.services s on s.id=w0.service_id
     where w0.status in ('Aguardando','Ofertada') or w0.created_at>now()-interval '30 days' order by case when w0.status in ('Aguardando','Ofertada') then 0 else 1 end,w0.created_at desc limit 300
   ) z;
   return jsonb_build_object('waitlist',rows);
 elsif action='admin_list' then
   base:=pintart_private.portal_workflow(action,args);
   select coalesce(jsonb_agg(x order by x->>'created_at'),'[]'::jsonb) into rows from (
     select jsonb_build_object('id',c.id,'kind','cashback','client',cl.name,'service',s.name,'date',a0.appointment_date,
       'time',to_char(a0.start_time,'HH24:MI'),'duration',a0.duration_minutes,'price',a0.price,'amount',c.amount,
       'status',c.status,'appointment_id',a0.id,'created_at',c.created_at) x
     from pintart_private.cashback_requests c join pintart_core.appointments a0 on a0.id=c.appointment_id
     join pintart_core.clients cl on cl.id=a0.client_id join pintart_core.services s on s.id=a0.service_id
     where c.status='Solicitado' order by c.created_at limit 100
   ) z;
   return rows||base;
 elsif action='admin_decide' then
   select * into cr from pintart_private.cashback_requests where id=(args->>'id')::uuid for update;
   if not found then return pintart_private.portal_workflow(action,args); end if;
   if cr.status<>'Solicitado' then raise exception 'Solicitação já finalizada.' using errcode='22023'; end if;
   if args->>'decision'='reject' then
     update pintart_private.cashback_requests set status='Recusado',decided_at=now(),decided_by=uid where id=cr.id;
     return jsonb_build_object('status','Recusado','kind','cashback');
   end if;
   if coalesce(args->>'decision','')<>'approve' then raise exception 'Decisão inválida.' using errcode='22023'; end if;
   if args->>'version' is null or (args->>'version')::integer<>v then raise exception 'Painel desatualizado. Recarregue.' using errcode='40001'; end if;
   if not coalesce(p#>'{settings,loyalty}'='true'::jsonb,false) or not coalesce(p#>'{settings,portalCashback}'='true'::jsonb,false)
     then raise exception 'Resgate de cashback desativado.' using errcode='22023'; end if;
   if not pintart_private.portal_owner_ok(cr.client_id,cr.owner_uid) then raise exception 'Conta da cliente não está mais autorizada.' using errcode='22023'; end if;
   select * into a from pintart_core.appointments where id=cr.appointment_id and client_id=cr.client_id;
   select j into ap from jsonb_array_elements(p->'appointments') j where j->>'id'=a.id;
   if a.id is null or a.status not in ('Pendente','Confirmado') or a.appointment_date+a.start_time<=now() at time zone 'America/Sao_Paulo'
     or ap ? 'cashbackDiscount' or cr.amount>pintart_private.cashback_cap(p,ap,cr.client_id)
     or exists(select 1 from pintart_private.portal_changes c where c.appointment_id=a.id and c.status='Solicitado' and c.kind='cancel')
     then raise exception 'Saldo, sinal ou atendimento mudou. Recuse o resgate e solicite novamente.' using errcode='22023'; end if;
   p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when j->>'id'=a.id then j||jsonb_build_object('cashbackDiscount',cr.amount) else j end order by ord) from jsonb_array_elements(p->'appointments') with ordinality as items(j,ord)));
   p:=jsonb_set(p,'{clients}',(select jsonb_agg(case when j->>'id'=cr.client_id then j||jsonb_build_object('cashback',round((j->>'cashback')::numeric-cr.amount,2)) else j end order by ord) from jsonb_array_elements(p->'clients') with ordinality as items(j,ord)));
   update pintart_private.cashback_requests set status='Aprovado',decided_at=now(),decided_by=uid,applied_version=v+1 where id=cr.id;
   update public.pintart_state set payload=p,version=v+1 where id=1 and version=v;
   if not found then raise exception 'Painel desatualizado.' using errcode='40001'; end if;
   return jsonb_build_object('status','Aprovado','kind','cashback','appointment_id',a.id);
 elsif action='cashback_withdraw' then
   update pintart_private.cashback_requests set status='Retirado',decided_at=now(),decided_by=uid
     where id=(args->>'id')::uuid and client_id=cid and status='Solicitado';
   if not found then raise exception 'Solicitação indisponível.' using errcode='22023'; end if;
   return jsonb_build_object('status','Retirado');
 elsif action='cashback_request' then
   if not coalesce(p#>'{settings,loyalty}'='true'::jsonb,false) or not coalesce(p#>'{settings,portalCashback}'='true'::jsonb,false)
     then raise exception 'Resgate de cashback desativado.' using errcode='22023'; end if;
   select * into a from pintart_core.appointments where id=args->>'appointment_id' and client_id=cid;
   select j into ap from jsonb_array_elements(p->'appointments') j where j->>'id'=a.id;
   if a.id is null or a.status not in ('Pendente','Confirmado') or a.appointment_date+a.start_time<=now() at time zone 'America/Sao_Paulo'
     or ap ? 'cashbackDiscount' or exists(select 1 from pintart_private.cashback_requests c where c.appointment_id=a.id and c.status in ('Solicitado','Aprovado'))
     or exists(select 1 from pintart_private.portal_changes c where c.appointment_id=a.id and c.status='Solicitado' and c.kind='cancel')
     then raise exception 'Atendimento indisponível para resgate.' using errcode='22023'; end if;
   if coalesce(args->>'amount','') !~ '^[0-9]+(\.[0-9]{1,2})?$' then raise exception 'Valor de cashback inválido.' using errcode='22023'; end if;
   amt:=(args->>'amount')::numeric; cap:=pintart_private.cashback_cap(p,ap,cid);
   if amt<=0 or amt>cap then raise exception 'Valor excede o cashback disponível ou o saldo do atendimento.' using errcode='22023'; end if;
   if (select count(*) from pintart_private.cashback_requests where client_id=cid and status='Solicitado')>=3
     or (select count(*) from pintart_private.cashback_requests where client_id=cid and created_at>now()-interval '24 hours')>=10
     then raise exception 'Limite de solicitações atingido.' using errcode='22023'; end if;
   insert into pintart_private.cashback_requests(owner_uid,client_id,appointment_id,amount) values(uid,cid,a.id,amt) returning * into cr;
   return jsonb_build_object('id',cr.id,'status',cr.status);
 elsif action='wait_withdraw' then
   update pintart_private.portal_waitlist set status='Retirada' where id=(args->>'id')::uuid and client_id=cid and status in ('Aguardando','Ofertada');
   if not found then raise exception 'Inscrição indisponível.' using errcode='22023'; end if;
   perform pintart_private.refresh_waitlist();
   return jsonb_build_object('status','Retirada');
 elsif action='wait_join' then
   if not pintart_private.wait_enabled(p) then raise exception 'Lista de espera fechada.' using errcode='22023'; end if;
   sid:=args->>'service_id'; d:=(args->>'date')::date; period:=args->>'period';
   if coalesce(period,'') not in ('morning','afternoon','any') then raise exception 'Período inválido.' using errcode='22023'; end if;
   q:=pintart_private.portal_quote(p,cid,sid,d);
   wanted_times:=pintart_private.wait_time_array(coalesce(args->'desired_times','[]'::jsonb));
   if cardinality(wanted_times)>0 and period<>'any' then raise exception 'Selecione horários específicos ou um período.' using errcode='22023';end if;
   if cardinality(wanted_times)>0 and nullif(args->>'desired_time','') is not null then raise exception 'Escolha um formato de horário.' using errcode='22023';end if;
   foreach choice in array wanted_times loop
     if d+choice::time<=now() at time zone 'America/Sao_Paulo' or choice::time<pintart_private.day_start(p,d)
     or d+choice::time+(q->>'duration')::int*interval '1 minute'>d+pintart_private.day_end(p,d)
     or mod(extract(epoch from choice::time-pintart_private.day_start(p,d))::int,1800)<>0
     then raise exception 'Escolha horários futuros dentro do expediente, em intervalos de 30 minutos.' using errcode='22023';end if;
   end loop;
   if nullif(args->>'desired_time','') is not null then
    if period<>'any' or (args->>'desired_time')!~'^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'Horário desejado inválido.' using errcode='22023';end if;
    wanted:=(args->>'desired_time')::time;
    if d+wanted<=now() at time zone 'America/Sao_Paulo' or wanted<pintart_private.day_start(p,d)
     or d+wanted+(q->>'duration')::int*interval '1 minute'>d+pintart_private.day_end(p,d)
     or mod(extract(epoch from wanted-pintart_private.day_start(p,d))::int,1800)<>0 then raise exception 'Escolha um horário futuro de atendimento, em intervalos de 30 minutos.' using errcode='22023';end if;
   end if;
   if (select count(*) from pintart_private.portal_waitlist where status in ('Aguardando','Ofertada'))>=200
     or (select count(*) from pintart_private.portal_waitlist where client_id=cid and status in ('Aguardando','Ofertada'))>=3
     or (select count(*) from pintart_private.portal_waitlist where client_id=cid and created_at>now()-interval '24 hours')>=10
     then raise exception 'Limite de inscrições atingido. Aguarde as ofertas.' using errcode='22023'; end if;
   perform pintart_private.refresh_waitlist();
   select * into w from pintart_private.portal_waitlist where client_id=cid and service_id=sid and desired_date=d and status in ('Aguardando','Ofertada') for update;
   if found then
     if w.status='Ofertada' then raise exception 'Já existe uma oferta para esta data. Responda ou retire a inscrição.' using errcode='22023';end if;
     update pintart_private.portal_waitlist set period=args->>'period',desired_time=wanted,desired_times=wanted_times where id=w.id;
   else
     insert into pintart_private.portal_waitlist(owner_uid,client_id,service_id,desired_date,period,desired_time,desired_times) values(uid,cid,sid,d,period,wanted,wanted_times) returning * into w;
   end if;
   select * into w from pintart_private.portal_waitlist where id=w.id;
   return jsonb_build_object('id',w.id,'status',w.status);
 elsif action='wait_accept' then
   if not pintart_private.wait_enabled(p) then raise exception 'Lista de espera fechada.' using errcode='22023'; end if;
   select * into w from pintart_private.portal_waitlist where id=(args->>'id')::uuid and client_id=cid for update;
   if w.id is null or w.status<>'Ofertada' or w.expires_at<=now() then raise exception 'Oferta indisponível ou expirada.' using errcode='22023'; end if;
   q:=pintart_private.portal_quote(p,cid,w.service_id,w.desired_date);
   choice:=coalesce(nullif(args->>'time',''),to_char(w.offer_time,'HH24:MI'));
   if choice is null or choice !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or not choice=any(case when cardinality(w.offer_times)>0 then w.offer_times else array[to_char(w.offer_time,'HH24:MI')] end) then raise exception 'Escolha um horário oferecido.' using errcode='22023';end if;
   if w.offered_by is not null then
     if not exists(select 1 from pintart_private.admins where user_id=w.offered_by) then raise exception 'Oferta precisa de nova avaliação.' using errcode='22023';end if;
     if not choice=any(pintart_private.manual_wait_candidates(p,w,(q->>'duration')::int)) then raise exception 'Este horário não está mais disponível. Solicite nova oferta.' using errcode='22023';end if;
   end if;
   w.offer_time:=choice::time;
   if (q->>'price')::numeric<>w.offer_price or (q->>'duration')::integer<>w.offer_duration
     or not coalesce(pintart_private.portal_slot_available(p,w.desired_date,w.offer_time,w.offer_duration),false)
     or exists(select 1 from pintart_private.portal_requests r where r.status='Solicitado' and r.appointment_date=w.desired_date
       and tsrange(r.appointment_date+r.start_time,r.appointment_date+r.start_time+r.duration_minutes*interval '1 minute','[)')
        && tsrange(w.desired_date+w.offer_time,w.desired_date+w.offer_time+w.offer_duration*interval '1 minute','[)'))
     then raise exception 'Vaga ou preço mudou. Atualize a lista de espera.' using errcode='22023'; end if;
   -- Recheck price acknowledgment; this uses the normal customer gate for scheduled price changes.
   if pintart_private.portal_price_item(w.service_id,w.desired_date) is not null and not exists(
     select 1 from pintart_private.portal_acknowledgments ack where ack.client_id=cid and ack.kind='price'
       and ack.subject_id=pintart_private.portal_price_item(w.service_id,w.desired_date)->>'id'
       and ack.version=pintart_private.portal_price_item(w.service_id,w.desired_date)->>'version') then
     if args->>'price_ack' is distinct from (pintart_private.portal_price_item(w.service_id,w.desired_date)->>'version') then
       -- Explicit acceptance of the displayed exact price is required in the updated portal.
       if coalesce(args->>'confirmed_price','') !~ '^[0-9]+([.][0-9]{1,2})?$' or (args->>'confirmed_price')::numeric is distinct from w.offer_price then raise exception 'Confirme o valor exibido na oferta.' using errcode='22023';end if;
     end if;
     insert into pintart_private.portal_acknowledgments(client_id,kind,subject_id,version,content)
     values(cid,'price',pintart_private.portal_price_item(w.service_id,w.desired_date)->>'id',pintart_private.portal_price_item(w.service_id,w.desired_date)->>'version',pintart_private.portal_price_item(w.service_id,w.desired_date))
     on conflict(client_id,kind,subject_id,version) do nothing;
   end if;
   update pintart_private.portal_waitlist set offer_time=w.offer_time where id=w.id;
   base:=pintart_private.portal_dispatch('request',jsonb_build_object('service_id',w.service_id,'date',w.desired_date,'time',to_char(w.offer_time,'HH24:MI'),'price',w.offer_price,'duration',w.offer_duration));
   update pintart_private.portal_waitlist set status='Aceita',request_id=(base->>'id')::uuid where id=w.id;
   return jsonb_build_object('status','Aceita','request_id',base->>'id','confirmed',false);
 end if;
 raise exception 'Operação inválida.' using errcode='22023';
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.refresh_waitlist()
 RETURNS integer LANGUAGE plpgsql SET search_path TO '' AS $$
declare p jsonb; today date:=(now() at time zone 'America/Sao_Paulo')::date;
begin
 perform 1 from pintart_private.state_head where id=1 for update;
 select payload into strict p from public.pintart_state where id=1;
 update pintart_private.portal_waitlist set status='Expirada'
 where status in ('Aguardando','Ofertada') and (desired_date<today or (desired_time is not null and desired_date+desired_time<=now() at time zone 'America/Sao_Paulo'));
 -- Expired offers return to the review queue, unless their requested date passed.
 update pintart_private.portal_waitlist set status='Aguardando',offer_time=null,offer_times='{}',offer_duration=null,offer_price=null,expires_at=null,offered_by=null
 where status='Ofertada' and (expires_at<=now() or not pintart_private.wait_enabled(p));
 return 0;
end $$;
