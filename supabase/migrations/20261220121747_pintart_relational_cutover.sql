-- Stage 10B: relational data becomes the only mutable source of truth.
-- Preserve the original document as a private, inactive archive.
lock table public.pintart_state in access exclusive mode;
do $check$
begin
 if not pintart_core.snapshot_integrity() or pintart_core.reconstruct_state() is distinct from (select payload from public.pintart_state where id=1)
   or (select source_version from pintart_core.sync_cursor where id=1) is distinct from (select version from public.pintart_state where id=1)
 then raise exception 'Pre-cutover parity failed.';end if;
end $check$;
create table pintart_private.state_head(
 id integer primary key check(id=1),
 version integer not null check(version>=0),
 updated_at timestamptz not null,
 updated_by uuid references auth.users(id) on delete set null
);
alter table pintart_private.state_head enable row level security;
revoke all on pintart_private.state_head from public,anon,authenticated,service_role;
insert into pintart_private.state_head(id,version,updated_at,updated_by)
 select id,version,updated_at,updated_by from public.pintart_state;

alter table public.pintart_state set schema pintart_private;
alter table pintart_private.pintart_state rename to legacy_state_archive;
alter table pintart_private.legacy_state_archive disable trigger user;
revoke all on pintart_private.legacy_state_archive from public,anon,authenticated,service_role;
revoke update(version,payload) on pintart_private.legacy_state_archive from authenticated;
-- Retain server-side compatibility for existing business workflow functions.
-- No external role can read or write this compatibility view.
create view public.pintart_state with (security_invoker=true) as
 select h.id,h.version,pintart_core.reconstruct_state() payload,h.updated_at,h.updated_by
 from pintart_private.state_head h;
revoke all on public.pintart_state from public,anon,authenticated,service_role;

create or replace function pintart_private.validate_signal_transition(p jsonb, prior jsonb) returns void
language plpgsql security definer set search_path='' as $$
declare a jsonb; old_a jsonb; required numeric;
begin
  if (select auth.uid()) is null or not (select pintart_private.is_admin()) then raise exception 'Acesso negado' using errcode='42501'; end if;
  perform pintart_private.validate_pix_advances(p,prior);
  for a in select value from jsonb_array_elements(p->'appointments') where value ? 'portalSignalRequired' loop
    if jsonb_typeof(a->'portalSignalRequired') is distinct from 'number' then raise exception 'Sinal exigido inválido' using errcode='23514'; end if;
    required:=(a->>'portalSignalRequired')::numeric;
    if required<=0 or required>(a->>'price')::numeric or required<>round(required,2) then raise exception 'Sinal exigido inválido' using errcode='23514'; end if;
    select value into old_a from jsonb_array_elements(prior->'appointments') where value->>'id'=a->>'id';
    if (a->>'status'='Confirmado' and (old_a->>'status') is distinct from 'Confirmado'
        or a->>'status'='Concluído')
       and pintart_private.net_pix_advance(p,a->>'id')<required then
      raise exception 'Confirme o recebimento do sinal exigido antes de confirmar ou concluir.' using errcode='23514';
    end if;
  end loop;
  return;
end $$;
create function pintart_private.validate_cashback_transition(p jsonb, prior jsonb) returns void
language plpgsql security definer set search_path='' as $$
declare a jsonb; old_a jsonb; c jsonb; old_c jsonb; disc numeric; net numeric; earned numeric; delta numeric; pct numeric:=0;
begin
 if (select auth.uid()) is null or not (select pintart_private.is_admin()) then raise exception 'Acesso negado' using errcode='42501'; end if;
 if p#>'{settings,loyalty}'='true'::jsonb then
   pct:=coalesce((p#>>'{settings,cashback}')::numeric,0);
   if pct not between 0 and 100 then raise exception 'Percentual de cashback inválido' using errcode='23514'; end if;
 end if;
 for a in select value from jsonb_array_elements(p->'appointments') loop
   disc:=pintart_private.cashback_discount(a);
   if a ? 'cashbackDiscount' and (jsonb_typeof(a->'cashbackDiscount') is distinct from 'number' or disc<=0 or disc<>round(disc,2)) then
     raise exception 'Desconto de cashback inválido' using errcode='23514'; end if;
   net:=(a->>'price')::numeric-disc;
   if net<0 or net<greatest(pintart_private.net_pix_advance(p,a->>'id'),coalesce((a->>'portalSignalRequired')::numeric,0)) then
     raise exception 'Desconto, sinal e saldo incompatíveis' using errcode='23514'; end if;
   select value into old_a from jsonb_array_elements(prior->'appointments') where value->>'id'=a->>'id';
   if disc>0 and old_a is null then raise exception 'Desconto exige atendimento existente' using errcode='23514'; end if;
 end loop;
 for c in select value from jsonb_array_elements(p->'clients') loop
   select value into old_c from jsonb_array_elements(prior->'clients') where value->>'id'=c->>'id';
   if old_c is null then continue; end if;
   delta:=0;
   for a in select value from jsonb_array_elements(p->'appointments') where value->>'client'=c->>'id' loop
     select value into old_a from jsonb_array_elements(prior->'appointments') where value->>'id'=a->>'id';
     disc:=pintart_private.cashback_discount(a);
     if disc>0 and not coalesce(old_a ? 'cashbackDiscount',false) then delta:=delta-disc; end if;
     if a->>'status' in ('Cancelado','No show') and old_a->>'status' in ('Pendente','Confirmado') then delta:=delta+disc; end if;
     if a->>'status'='Concluído' and (old_a->>'status') is distinct from 'Concluído' then
       earned:=round(((a->>'price')::numeric-disc)*pct/100,2); delta:=delta+earned;
     end if;
   end loop;
   if (c->>'cashback')::numeric<> (case when delta=0 then (old_c->>'cashback')::numeric else round((old_c->>'cashback')::numeric+delta,2) end) then
      raise exception 'Saldo de cashback não corresponde a resgates, devoluções e créditos do atendimento.' using errcode='23514'; end if;
 end loop;
 return;
end $$;
create function pintart_core.sync_pix_document(p jsonb) returns void
language plpgsql security definer set search_path='' as $$
begin
  if (select auth.uid()) is null or not (select pintart_private.is_admin()) then raise exception 'Acesso negado' using errcode='42501'; end if;
  insert into pintart_core.pix_movements(ledger_id,appointment_id,movement_type,bank_reference,amount,original_ledger_id)
    select l->>'id',l->>'pixAdvanceFor','advance',l->>'pixBankRef',(l->>'amount')::numeric,null
    from jsonb_array_elements(p->'ledger') l where l ? 'pixAdvanceFor'
    on conflict(ledger_id) do nothing;
  insert into pintart_core.pix_movements(ledger_id,appointment_id,movement_type,bank_reference,amount,original_ledger_id)
    select r->>'id',l->>'pixAdvanceFor','refund',r->>'pixBankRef',(r->>'amount')::numeric,r->>'pixRefundFor'
    from jsonb_array_elements(p->'ledger') r
    join jsonb_array_elements(p->'ledger') l on l->>'id'=r->>'pixRefundFor'
    where r ? 'pixRefundFor' on conflict(ledger_id) do nothing;
  return;
end $$;
revoke all on function pintart_private.validate_signal_transition(jsonb,jsonb),pintart_private.validate_cashback_transition(jsonb,jsonb),pintart_core.sync_pix_document(jsonb) from public,anon,authenticated,service_role;

create function pintart_private.write_relational_state() returns trigger
language plpgsql security definer set search_path='' as $$
declare hv integer; prior jsonb;
begin
 if (select auth.uid()) is null or not (select pintart_private.is_admin()) then raise exception 'Acesso negado' using errcode='42501';end if;
 select version into strict hv from pintart_private.state_head where id=1 for update;
 prior:=pintart_core.reconstruct_state();
 if new.id is distinct from old.id or new.version is distinct from old.version+1 or hv<>old.version or prior is distinct from old.payload
 then raise exception 'Versão inválida. Recarregue os dados.' using errcode='40001';end if;
 if jsonb_typeof(new.payload) is distinct from 'object' or octet_length(new.payload::text)>4000000
 then raise exception 'Documento inválido.' using errcode='23514';end if;
 if not pintart_core.snapshot_integrity() or (select source_version from pintart_core.sync_cursor where id=1) is distinct from hv
 then raise exception 'Dados relacionais inconsistentes.' using errcode='23514';end if;
 perform pintart_private.validate_payload(new.payload,prior);
 perform pintart_private.validate_signal_transition(new.payload,prior);
 perform pintart_private.validate_cashback_transition(new.payload,prior);
 insert into pintart_private.state_backup(id,version,payload,original_updated_at,original_updated_by,captured_at)
   values(old.id,old.version,prior,old.updated_at,old.updated_by,now())
   on conflict (id) do update set version=excluded.version,payload=excluded.payload,
     original_updated_at=excluded.original_updated_at,original_updated_by=excluded.original_updated_by,captured_at=excluded.captured_at;
 perform pintart_core.sync_state(new.payload,new.version);
 perform pintart_core.sync_pix_document(new.payload);
 perform pintart_core.sync_document_metadata(new.payload);
 if not pintart_core.snapshot_integrity() or pintart_core.reconstruct_state() is distinct from new.payload
 then raise exception 'Falha de integridade relacional.' using errcode='23514';end if;
 new.updated_at:=now();new.updated_by:=(select auth.uid());
 update pintart_private.state_head set version=new.version,updated_at=new.updated_at,updated_by=new.updated_by where id=1;
 insert into pintart_private.audit(version,actor) values(new.version,new.updated_by);
 return new;
end $$;
revoke all on function pintart_private.write_relational_state() from public,anon,authenticated,service_role;
create trigger pintart_relational_write instead of update on public.pintart_state
 for each row execute function pintart_private.write_relational_state();


create or replace function pintart_private.admin_state_dispatch(action text,args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare v integer; prior jsonb; p jsonb; removed text[]; uid uuid:=(select auth.uid());
begin
 if uid is null or not (select pintart_private.is_admin())
  then raise exception 'Acesso administrativo com segundo fator obrigatório.' using errcode='42501'; end if;
 if action='load' then
   perform 1 from pintart_private.state_head where id=1 for share;
    select payload,version into strict prior,v from public.pintart_state where id=1;
 elsif action='save' then
   perform 1 from pintart_private.state_head where id=1 for update;
    select payload,version into strict prior,v from public.pintart_state where id=1;
   if args->>'version' is null or (args->>'version')::integer<>v then raise exception 'Outra sessão alterou os dados. Recarregue antes de salvar.' using errcode='40001';end if;
 else raise exception 'Operação inválida.' using errcode='22023';end if;
 p:=pintart_core.reconstruct_state();
 if not pintart_core.snapshot_integrity() or p is distinct from prior or (select source_version from pintart_core.sync_cursor where id=1) is distinct from v
    then raise exception 'Dados relacionais inconsistentes. Não é seguro prosseguir.' using errcode='23514';end if;
 if action='save' then
   if jsonb_typeof(args->'patch') is distinct from 'object' or jsonb_typeof(args->'remove') is distinct from 'array'
     or exists(select 1 from jsonb_array_elements(args->'remove') x where jsonb_typeof(x)<>'string')
     then raise exception 'Alterações inválidas.' using errcode='22023'; end if;
   select coalesce(array_agg(x),'{}'::text[]) into removed from jsonb_array_elements_text(args->'remove') x;
   p:=(p||(args->'patch'))-removed;
   if p=prior then return jsonb_build_object('version',v,'payload',p);end if;
   update public.pintart_state set payload=p,version=v+1 where id=1 and version=v;
   if not found then raise exception 'Outra sessão alterou os dados. Recarregue.' using errcode='40001';end if;
   v:=v+1;
 end if;
 return jsonb_build_object('version',v,'payload',p);
end $$;

create or replace function pintart_private.portal_dispatch(action text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare uid uuid := (select auth.uid()); cid text; p jsonb; v integer; d date; t time; sid text;
  quote jsonb; duration integer; price numeric; req pintart_private.portal_requests%rowtype; result jsonb;
  appt_id text; required_amount numeric := 0; admin_action boolean := action in ('admin_list','admin_decide');
begin
  if uid is null then raise exception 'Entre na sua conta.' using errcode='42501'; end if;
  if admin_action then
    if not (select pintart_private.is_admin()) or (select auth.jwt()->>'aal') is distinct from 'aal2' then
      raise exception 'Acesso administrativo com segundo fator obrigatório.' using errcode='42501';
    end if;
  elsif pintart_private.portal_identity() is null then
    raise exception 'Conta não vinculada a uma cliente autorizada.' using errcode='42501';
  end if;

  -- Serialize requests/decisions with canonical administrative writes. Other
  -- transactions only read the last committed projection.
  if action in ('request','admin_decide','cancel') then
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
    return jsonb_build_object('open',coalesce(p#>>'{settings,publicOpen}','false')='true',
      'today',(now() at time zone 'America/Sao_Paulo')::date,
      'name',(select name from pintart_core.clients where id=cid),
      'services',coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'name',s.name,'category',s.category,'price',s.base_price,'duration',s.duration_minutes) order by s.name)
        from pintart_core.services s where s.active),'[]'::jsonb));
  elsif action='mine' then
    return jsonb_build_object('cashback',(select cashback from pintart_core.clients where id=cid),
      'appointments',coalesce((select jsonb_agg(x order by x->>'date' desc,x->>'time' desc) from
        (select jsonb_build_object('id',a.id,'service',s.name,'date',a.appointment_date,'time',to_char(a.start_time,'HH24:MI'),'price',a.price,'status',a.status) x
         from pintart_core.appointments a join pintart_core.services s on s.id=a.service_id where a.client_id=cid
         order by a.appointment_date desc,a.start_time desc limit 100) q),'[]'::jsonb),
      'requests',coalesce((select jsonb_agg(x order by x->>'created_at' desc) from
        (select jsonb_build_object('id',r.id,'service',r.service_name,'date',r.appointment_date,'time',to_char(r.start_time,'HH24:MI'),'price',r.price,'status',r.status,'created_at',r.created_at) x
         from pintart_private.portal_requests r where r.owner_uid=uid and r.client_id=cid order by r.created_at desc limit 100) q),'[]'::jsonb));
  elsif action in ('slots','request') then
    sid:=args->>'service_id'; d:=(args->>'date')::date;
    quote:=pintart_private.portal_quote(p,cid,sid,d);
    duration:=(quote->>'duration')::integer; price:=(quote->>'price')::numeric;
    if action='slots' then
      select coalesce(jsonb_agg(to_char(x,'HH24:MI') order by x),'[]'::jsonb) into result
      from generate_series(d+coalesce(p#>>'{settings,start}','09:00')::time,
        d+coalesce(p#>>'{settings,end}','18:00')::time-duration*interval '1 minute',interval '30 minutes') x
      where pintart_private.portal_slot_available(p,d,x::time,duration);
      return quote||jsonb_build_object('slots',result);
    end if;
    if coalesce(args->>'time','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'Horário inválido.' using errcode='22023'; end if;
    t:=(args->>'time')::time;
    if not coalesce(pintart_private.portal_slot_available(p,d,t,duration),false) then raise exception 'Horário indisponível. Atualize as vagas.' using errcode='22023'; end if;
    if args->>'price' is null or args->>'duration' is null or (args->>'price')::numeric<>price or (args->>'duration')::integer<>duration then
      raise exception 'Preço ou duração atualizado. Consulte os horários novamente.' using errcode='22023';
    end if;
    if (select count(*) from pintart_private.portal_requests r where r.owner_uid=uid and r.status='Solicitado' and r.appointment_date>= (now() at time zone 'America/Sao_Paulo')::date)>=3 then
      raise exception 'Você já tem três solicitações pendentes. Aguarde o retorno.' using errcode='22023';
    end if;
    if (select count(*) from pintart_private.portal_requests r where r.owner_uid=uid and r.created_at>now()-interval '24 hours')>=10 then
      raise exception 'Limite de solicitações atingido. Tente amanhã.' using errcode='22023';
    end if;
    insert into pintart_private.portal_requests(owner_uid,client_id,service_id,service_name,appointment_date,start_time,duration_minutes,price)
    values(uid,cid,sid,quote->>'name',d,t,duration,price) returning * into req;
    return jsonb_build_object('id',req.id,'status',req.status);
  elsif action='cancel' then
    update pintart_private.portal_requests r set status='Cancelado',decided_at=now(),decided_by=uid
      where r.id=(args->>'id')::uuid and r.owner_uid=uid and r.client_id=cid and r.status='Solicitado';
    if not found then raise exception 'Solicitação não encontrada ou já finalizada.' using errcode='22023'; end if;
    return jsonb_build_object('status','Cancelado');
  elsif action='admin_list' then
    return coalesce((select jsonb_agg(x order by x->>'date',x->>'time') from
      (select jsonb_build_object('id',r.id,'client',coalesce(c.name,'Cadastro indisponível'),'service',r.service_name,'date',r.appointment_date,'time',to_char(r.start_time,'HH24:MI'),
        'duration',r.duration_minutes,'price',r.price,'status',r.status,'requires_review',coalesce(c.no_show_count>=coalesce((p#>>'{settings,maxNoShow}')::integer,3),true)) x
       from pintart_private.portal_requests r left join pintart_core.clients c on c.id=r.client_id where r.status='Solicitado'
       order by r.appointment_date,r.start_time limit 100) q),'[]'::jsonb);
  elsif action='admin_decide' then
    if args->>'decision' not in ('approve','reject') or args->>'decision' is null then raise exception 'Decisão inválida.' using errcode='22023'; end if;
    select * into req from pintart_private.portal_requests r where r.id=(args->>'id')::uuid and r.status='Solicitado' for update;
    if not found then raise exception 'Solicitação já finalizada.' using errcode='22023'; end if;
    if args->>'decision'='reject' then
      update pintart_private.portal_requests set status='Recusado',decided_at=now(),decided_by=uid where id=req.id;
      return jsonb_build_object('status','Recusado');
    end if;
    if args->>'version' is null or (args->>'version')::integer<>v then raise exception 'Painel desatualizado. Recarregue antes de aprovar.' using errcode='40001'; end if;
    if not exists(select 1 from auth.users u join pintart_core.clients c on c.id=req.client_id and c.email=lower(trim(u.email))
      where u.id=req.owner_uid and u.email_confirmed_at is not null and (u.banned_until is null or u.banned_until<now())
      and not exists(select 1 from pintart_private.admins a where a.user_id=u.id))
      then raise exception 'Conta da cliente não está mais autorizada.' using errcode='22023'; end if;
    quote:=pintart_private.portal_quote(p,req.client_id,req.service_id,req.appointment_date);
    duration:=(quote->>'duration')::integer; price:=(quote->>'price')::numeric;
    if duration<>req.duration_minutes or price<>req.price then raise exception 'Preço ou duração mudou. Recuse e solicite um novo pedido.' using errcode='22023'; end if;
    if not coalesce(pintart_private.portal_slot_available(p,req.appointment_date,req.start_time,duration),false) then raise exception 'Horário não está mais disponível.' using errcode='22023'; end if;
    if p#>>'{settings,noShowAction}'='Exigir sinal' and exists(select 1 from pintart_core.clients c where c.id=req.client_id and c.no_show_count>=coalesce((p#>>'{settings,maxNoShow}')::integer,3)) then
      if not pintart_private.portal_pix_config(p) then
        raise exception 'Cliente exige sinal. Configure e ative o Pix no portal ou trate manualmente.' using errcode='22023';
      end if;
      required_amount:=round(price*(p#>>'{settings,signal}')::numeric/100,2);
      if required_amount<=0 then raise exception 'Valor do sinal inválido. Trate manualmente.' using errcode='22023'; end if;
    end if;
    appt_id:=gen_random_uuid()::text;
    p:=jsonb_set(p,'{appointments}',(p->'appointments')||jsonb_build_array(jsonb_build_object(
      'id',appt_id,'client',req.client_id,'service',req.service_id,'date',req.appointment_date,
      'time',to_char(req.start_time,'HH24:MI'),'duration',duration,'price',price,'status',case when required_amount>0 then 'Pendente' else 'Confirmado' end,
      'extras',0,'notes','Solicitação do portal','inspiration','')||case when required_amount>0 then jsonb_build_object('portalSignalRequired',required_amount) else '{}'::jsonb end));
    update public.pintart_state set payload=p,version=v+1 where id=1 and version=v;
    if not found then raise exception 'Painel desatualizado.' using errcode='40001'; end if;
    update pintart_private.portal_requests set status='Aprovado',appointment_id=appt_id,decided_at=now(),decided_by=uid where id=req.id;
    return jsonb_build_object('status','Aprovado','appointment_id',appt_id,'awaiting_signal',required_amount>0);
  end if;
  raise exception 'Operação inválida.' using errcode='22023';
end $$;

create or replace function pintart_private.portal_workflow(action text,args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare uid uuid:=(select auth.uid()); cid text; p jsonb; v integer; base jsonb; out_rows jsonb;
  r pintart_private.portal_changes%rowtype; a pintart_core.appointments%rowtype; ap jsonb;
  d date; t time; q jsonb; paid numeric; required numeric; amount numeric; k text;
  today date:=(now() at time zone 'America/Sao_Paulo')::date;
  admin_action boolean:=action in ('admin_list','admin_decide');
begin
  if action not in ('mine','pix_details','change_slots','change_request','withdraw_change','admin_list','admin_decide') then
    return pintart_private.portal_dispatch(action,args);
  end if;
  if uid is null then raise exception 'Entre na sua conta.' using errcode='42501'; end if;
  if admin_action then
    if not (select pintart_private.is_admin()) or (select auth.jwt()->>'aal') is distinct from 'aal2'
    then raise exception 'Acesso administrativo com segundo fator obrigatório.' using errcode='42501'; end if;
  else
    cid:=pintart_private.portal_identity();
    if cid is null then raise exception 'Conta não vinculada a uma cliente autorizada.' using errcode='42501'; end if;
  end if;
  if action in ('change_request','withdraw_change','admin_decide') then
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
  if action='mine' then
    base:=pintart_private.portal_dispatch('mine',args);
    select coalesce(jsonb_agg(x||jsonb_build_object(
      'signal_required',coalesce((apj->>'portalSignalRequired')::numeric,0),
      'signal_received',pintart_private.net_pix_advance(p,x->>'id'),
      'can_change',x->>'status' in ('Pendente','Confirmado') and (x->>'date')::date+(x->>'time')::time>now() at time zone 'America/Sao_Paulo'
        and not exists(select 1 from pintart_private.portal_changes c where c.appointment_id=x->>'id' and c.status='Solicitado'),
      'can_pix',pintart_private.portal_pix_config(p) and x->>'status' in ('Pendente','Confirmado') and (x->>'date')::date+(x->>'time')::time>now() at time zone 'America/Sao_Paulo'
        and (x->>'price')::numeric>0
        and not exists(select 1 from jsonb_array_elements(p->'ledger') l where l->>'pixAdvanceFor'=x->>'id')
        and not exists(select 1 from pintart_private.portal_changes c where c.appointment_id=x->>'id' and c.status='Solicitado' and c.kind='cancel')
    ) order by ord),'[]'::jsonb) into out_rows
    from jsonb_array_elements(base->'appointments') with ordinality as items(x,ord)
    join lateral (select j apj from jsonb_array_elements(p->'appointments') j where j->>'id'=x->>'id') t on true;
    base:=jsonb_set(base,'{appointments}',out_rows);
    select coalesce(jsonb_agg(x order by x->>'created_at' desc),'[]'::jsonb) into out_rows from (
      select jsonb_build_object('id',c.id,'appointment_id',c.appointment_id,'kind',c.kind,'service',s.name,
       'old_date',c.old_date,'old_time',to_char(c.old_time,'HH24:MI'),'date',coalesce(c.new_date,c.old_date),'time',to_char(coalesce(c.new_time,c.old_time),'HH24:MI'),
       'status',c.status,'created_at',c.created_at) x
      from pintart_private.portal_changes c join pintart_core.appointments a0 on a0.id=c.appointment_id
      join pintart_core.services s on s.id=a0.service_id
      where c.owner_uid=uid and c.client_id=cid and a0.client_id=cid order by c.created_at desc limit 100
    ) z;
    return base||jsonb_build_object('changes',out_rows);
  elsif action='admin_list' then
    base:=pintart_private.portal_dispatch(action,args);
    select coalesce(jsonb_agg(x order by x->>'created_at'),'[]'::jsonb) into out_rows from (
      select jsonb_build_object('id',c.id,'kind',c.kind,'client',cl.name,'service',s.name,'date',coalesce(c.new_date,c.old_date),
        'time',to_char(coalesce(c.new_time,c.old_time),'HH24:MI'),'old_date',c.old_date,'old_time',to_char(c.old_time,'HH24:MI'),
        'price',a0.price,'duration',a0.duration_minutes,'status',c.status,'created_at',c.created_at,
        'signal_received',pintart_private.net_pix_advance(p,a0.id),'appointment_id',a0.id) x
      from pintart_private.portal_changes c join pintart_core.appointments a0 on a0.id=c.appointment_id
      join pintart_core.clients cl on cl.id=a0.client_id join pintart_core.services s on s.id=a0.service_id
      where c.status='Solicitado' order by c.created_at limit 100
    ) z;
    return out_rows||base;
  elsif action='withdraw_change' then
    update pintart_private.portal_changes set status='Cancelado',decided_at=now(),decided_by=uid
      where id=(args->>'id')::uuid and owner_uid=uid and client_id=cid and status='Solicitado';
    if not found then raise exception 'Solicitação não encontrada ou já finalizada.' using errcode='22023'; end if;
    return jsonb_build_object('status','Cancelado');
  elsif action='admin_decide' then
    select * into r from pintart_private.portal_changes where id=(args->>'id')::uuid for update;
    if not found then return pintart_private.portal_dispatch(action,args); end if;
    if r.status<>'Solicitado' then raise exception 'Solicitação já finalizada.' using errcode='22023'; end if;
    if args->>'decision'='reject' then
      update pintart_private.portal_changes set status='Recusado',decided_at=now(),decided_by=uid where id=r.id;
      return jsonb_build_object('status','Recusado','kind',r.kind);
    end if;
    if coalesce(args->>'decision','')<>'approve' then raise exception 'Decisão inválida.' using errcode='22023'; end if;
    if args->>'version' is null or (args->>'version')::integer<>v then raise exception 'Painel desatualizado. Recarregue.' using errcode='40001'; end if;
    select * into a from pintart_core.appointments where id=r.appointment_id and client_id=r.client_id;
    if a.id is null or a.status not in ('Pendente','Confirmado') or a.appointment_date<>r.old_date or a.start_time<>r.old_time
       or a.appointment_date+a.start_time<=now() at time zone 'America/Sao_Paulo' then raise exception 'Atendimento alterado, encerrado ou iniciado. Recuse este pedido.' using errcode='22023'; end if;
    if not exists(select 1 from auth.users u join pintart_core.clients cl on cl.id=r.client_id and cl.email=lower(trim(u.email))
      where u.id=r.owner_uid and u.email_confirmed_at is not null and (u.banned_until is null or u.banned_until<now())
      and not exists(select 1 from pintart_private.admins ad where ad.user_id=u.id)) then raise exception 'Conta da cliente não está mais autorizada.' using errcode='22023'; end if;
    if r.kind='cancel' then
      if pintart_private.net_pix_advance(p,a.id)>0 then raise exception 'Registre o estorno integral do sinal no atendimento antes de aprovar.' using errcode='22023'; end if;
      select j into ap from jsonb_array_elements(p->'appointments') j where j->>'id'=a.id;
      if pintart_private.cashback_discount(ap)>0 then
        p:=jsonb_set(p,'{clients}',(select jsonb_agg(case when j->>'id'=a.client_id then j||jsonb_build_object('cashback',round((j->>'cashback')::numeric+pintart_private.cashback_discount(ap),2)) else j end order by ord) from jsonb_array_elements(p->'clients') with ordinality as items(j,ord)));
      end if;
      p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when j->>'id'=a.id then j||'{"status":"Cancelado"}'::jsonb else j end order by ord) from jsonb_array_elements(p->'appointments') with ordinality as q(j,ord)));
    else
      q:=pintart_private.portal_quote(p,r.client_id,a.service_id,r.new_date);
      if (q->>'price')::numeric<>a.price or (q->>'duration')::integer<>a.duration_minutes or a.repair_count<>0
        or not coalesce(pintart_private.portal_change_slot(p,a.id,r.new_date,r.new_time,a.duration_minutes),false)
      then raise exception 'Novo horário, valor ou duração não é mais compatível. Recuse e trate manualmente.' using errcode='22023'; end if;
      p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when j->>'id'=a.id then j||jsonb_build_object('date',r.new_date,'time',to_char(r.new_time,'HH24:MI')) else j end order by ord) from jsonb_array_elements(p->'appointments') with ordinality as items(j,ord)));
    end if;
    -- This record authorizes only this exact mutation at this exact version; rollback is atomic.
    update pintart_private.portal_changes set status='Aprovado',decided_at=now(),decided_by=uid,applied_version=v+1 where id=r.id;
    update public.pintart_state set payload=p,version=v+1 where id=1 and version=v;
    if not found then raise exception 'Painel desatualizado.' using errcode='40001'; end if;
    return jsonb_build_object('status','Aprovado','kind',r.kind,'appointment_id',a.id);
  end if;

  -- Every customer action below uses the linked customer's own current appointment.
  select * into a from pintart_core.appointments where id=args->>'appointment_id' and client_id=cid;
  if a.id is null or a.status not in ('Pendente','Confirmado') or a.appointment_date+a.start_time<=now() at time zone 'America/Sao_Paulo'
    then raise exception 'Atendimento não disponível para esta operação.' using errcode='22023'; end if;
  select j into ap from jsonb_array_elements(p->'appointments') j where j->>'id'=a.id;
  if action='pix_details' then
    if not pintart_private.portal_pix_config(p)
      or exists(select 1 from jsonb_array_elements(p->'ledger') l where l->>'pixAdvanceFor'=a.id)
      or exists(select 1 from pintart_private.portal_changes c where c.appointment_id=a.id and c.status='Solicitado' and c.kind='cancel')
    then raise exception 'Pix indisponível. Consulte o estúdio.' using errcode='22023'; end if;
    required:=coalesce((ap->>'portalSignalRequired')::numeric,0);
    amount:=case when required>0 then required else round((a.price-pintart_private.cashback_discount(ap))*(p#>>'{settings,signal}')::numeric/100,2) end;
    if amount<=0 or amount>a.price-pintart_private.cashback_discount(ap) then raise exception 'Valor do sinal indisponível. Consulte o estúdio.' using errcode='22023'; end if;
    return jsonb_build_object('amount',amount,'pixKey',p#>>'{settings,pix}','name',p#>>'{settings,pixName}','city',p#>>'{settings,pixCity}','required',required>0);
  end if;
  if exists(select 1 from pintart_private.portal_changes c where c.appointment_id=a.id and c.status='Solicitado')
    then raise exception 'Já existe uma solicitação de alteração pendente.' using errcode='22023'; end if;
  k:=case when action='change_slots' then 'reschedule' else args->>'kind' end;
  if coalesce(k,'') not in ('cancel','reschedule') then raise exception 'Operação inválida.' using errcode='22023'; end if;
  if k='reschedule' then
    d:=(args->>'date')::date;
    q:=pintart_private.portal_quote(p,cid,a.service_id,d);
    if (q->>'price')::numeric<>a.price or (q->>'duration')::integer<>a.duration_minutes or a.repair_count<>0
      then raise exception 'Esta alteração exige revisão de preço ou duração. Consulte o estúdio.' using errcode='22023'; end if;
    if action='change_slots' then
      select coalesce(jsonb_agg(to_char(x,'HH24:MI') order by x),'[]'::jsonb) into out_rows
      from generate_series(d+coalesce(p#>>'{settings,start}','09:00')::time,d+coalesce(p#>>'{settings,end}','18:00')::time-a.duration_minutes*interval '1 minute',interval '30 minutes') x
      where pintart_private.portal_change_slot(p,a.id,d,x::time,a.duration_minutes)
       and (d<>a.appointment_date or x::time<>a.start_time);
      return jsonb_build_object('slots',out_rows,'price',a.price,'duration',a.duration_minutes);
    end if;
    if coalesce(args->>'time','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'Horário inválido.' using errcode='22023'; end if;
    t:=(args->>'time')::time;
    if (d=a.appointment_date and t=a.start_time) or not coalesce(pintart_private.portal_change_slot(p,a.id,d,t,a.duration_minutes),false)
      then raise exception 'Novo horário indisponível.' using errcode='22023'; end if;
  end if;
  if (select count(*) from pintart_private.portal_changes c where c.owner_uid=uid and c.status='Solicitado')>=3
    or (select count(*) from pintart_private.portal_changes c where c.owner_uid=uid and c.created_at>now()-interval '24 hours')>=10
    then raise exception 'Limite de solicitações atingido. Aguarde o estúdio.' using errcode='22023'; end if;
  insert into pintart_private.portal_changes(owner_uid,client_id,appointment_id,kind,old_date,old_time,new_date,new_time)
   values(uid,cid,a.id,k,a.appointment_date,a.start_time,d,t) returning * into r;
  return jsonb_build_object('id',r.id,'status',r.status,'kind',r.kind);
end $$;

create or replace function pintart_private.portal_loyalty_wait(action text,args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare uid uuid:=(select auth.uid()); cid text; p jsonb; v integer; base jsonb; rows jsonb; rows2 jsonb;
 w pintart_private.portal_waitlist%rowtype; cr pintart_private.cashback_requests%rowtype;
 a pintart_core.appointments%rowtype; ap jsonb; q jsonb; d date; sid text; period text; amt numeric; cap numeric;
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
 if action in ('wait_join','wait_accept','wait_withdraw','cashback_request','cashback_withdraw','admin_decide','admin_wait_refresh') then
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
     select jsonb_build_object('id',w0.id,'service',coalesce(s.name,'Serviço indisponível'),'date',w0.desired_date,'period',w0.period,
       'status',case when w0.status='Ofertada' and (w0.expires_at<=now() or not pintart_private.wait_enabled(p)) then 'Expirada' else w0.status end,
       'offer_time',to_char(w0.offer_time,'HH24:MI'),'offer_price',w0.offer_price,'expires_at',w0.expires_at,'created_at',w0.created_at) x
     from pintart_private.portal_waitlist w0 left join pintart_core.services s on s.id=w0.service_id
     where w0.owner_uid=uid and w0.client_id=cid order by w0.created_at desc limit 100
   ) z;
   select coalesce(jsonb_agg(x order by x->>'created_at' desc),'[]'::jsonb) into rows2 from (
     select jsonb_build_object('id',c.id,'appointment_id',c.appointment_id,'service',s.name,'date',a0.appointment_date,
       'amount',c.amount,'status',case when c.status='Aprovado' and a0.status='Concluído' then 'Resgatado'
         when c.status='Aprovado' and a0.status in ('Cancelado','No show') then 'Restituído' else c.status end,'created_at',c.created_at) x
     from pintart_private.cashback_requests c join pintart_core.appointments a0 on a0.id=c.appointment_id
       join pintart_core.services s on s.id=a0.service_id
     where c.owner_uid=uid and c.client_id=cid and a0.client_id=cid order by c.created_at desc limit 100
   ) z;
   return base||jsonb_build_object('waitlist',rows,'cashback_requests',rows2);
 elsif action in ('admin_waitlist','admin_wait_refresh') then
   if action='admin_wait_refresh' then perform pintart_private.refresh_waitlist(); end if;
   select coalesce(jsonb_agg(x order by x->>'created_at'),'[]'::jsonb) into rows from (
     select jsonb_build_object('id',w0.id,'client',coalesce(c.name,'Cadastro indisponível'),'service',coalesce(s.name,'Serviço indisponível'),
       'date',w0.desired_date,'period',w0.period,'status',w0.status,'offer_time',to_char(w0.offer_time,'HH24:MI'),
       'expires_at',w0.expires_at,'created_at',w0.created_at) x
     from pintart_private.portal_waitlist w0 left join pintart_core.clients c on c.id=w0.client_id
       left join pintart_core.services s on s.id=w0.service_id
     where w0.status in ('Aguardando','Ofertada') order by w0.created_at limit 200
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
   if not exists(select 1 from auth.users u join pintart_core.clients cl on cl.id=cr.client_id and cl.email=lower(trim(u.email))
      where u.id=cr.owner_uid and u.email_confirmed_at is not null and (u.banned_until is null or u.banned_until<now())
      and not exists(select 1 from pintart_private.admins ad where ad.user_id=u.id)) then raise exception 'Conta da cliente não está mais autorizada.' using errcode='22023'; end if;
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
     where id=(args->>'id')::uuid and owner_uid=uid and client_id=cid and status='Solicitado';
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
   if (select count(*) from pintart_private.cashback_requests where owner_uid=uid and status='Solicitado')>=3
     or (select count(*) from pintart_private.cashback_requests where owner_uid=uid and created_at>now()-interval '24 hours')>=10
     then raise exception 'Limite de solicitações atingido.' using errcode='22023'; end if;
   insert into pintart_private.cashback_requests(owner_uid,client_id,appointment_id,amount) values(uid,cid,a.id,amt) returning * into cr;
   return jsonb_build_object('id',cr.id,'status',cr.status);
 elsif action='wait_withdraw' then
   update pintart_private.portal_waitlist set status='Retirada' where id=(args->>'id')::uuid and owner_uid=uid and client_id=cid and status in ('Aguardando','Ofertada');
   if not found then raise exception 'Inscrição indisponível.' using errcode='22023'; end if;
   perform pintart_private.refresh_waitlist();
   return jsonb_build_object('status','Retirada');
 elsif action='wait_join' then
   if not pintart_private.wait_enabled(p) then raise exception 'Lista de espera fechada.' using errcode='22023'; end if;
   sid:=args->>'service_id'; d:=(args->>'date')::date; period:=args->>'period';
   if coalesce(period,'') not in ('morning','afternoon','any') then raise exception 'Período inválido.' using errcode='22023'; end if;
   q:=pintart_private.portal_quote(p,cid,sid,d);
   if (select count(*) from pintart_private.portal_waitlist where status in ('Aguardando','Ofertada'))>=200
     or (select count(*) from pintart_private.portal_waitlist where owner_uid=uid and status in ('Aguardando','Ofertada'))>=3
     or (select count(*) from pintart_private.portal_waitlist where owner_uid=uid and created_at>now()-interval '24 hours')>=10
     then raise exception 'Limite de inscrições atingido. Aguarde as ofertas.' using errcode='22023'; end if;
   insert into pintart_private.portal_waitlist(owner_uid,client_id,service_id,desired_date,period) values(uid,cid,sid,d,period) returning * into w;
   perform pintart_private.refresh_waitlist();
   select * into w from pintart_private.portal_waitlist where id=w.id;
   return jsonb_build_object('id',w.id,'status',w.status);
 elsif action='wait_accept' then
   if not pintart_private.wait_enabled(p) then raise exception 'Lista de espera fechada.' using errcode='22023'; end if;
   select * into w from pintart_private.portal_waitlist where id=(args->>'id')::uuid and owner_uid=uid and client_id=cid for update;
   if w.id is null or w.status<>'Ofertada' or w.expires_at<=now() then raise exception 'Oferta indisponível ou expirada.' using errcode='22023'; end if;
   q:=pintart_private.portal_quote(p,cid,w.service_id,w.desired_date);
   if (q->>'price')::numeric<>w.offer_price or (q->>'duration')::integer<>w.offer_duration
     or not coalesce(pintart_private.portal_slot_available(p,w.desired_date,w.offer_time,w.offer_duration),false)
     or exists(select 1 from pintart_private.portal_requests r where r.status='Solicitado' and r.appointment_date=w.desired_date
       and tsrange(r.appointment_date+r.start_time,r.appointment_date+r.start_time+r.duration_minutes*interval '1 minute','[)')
        && tsrange(w.desired_date+w.offer_time,w.desired_date+w.offer_time+w.offer_duration*interval '1 minute','[)'))
     then raise exception 'Vaga ou preço mudou. Atualize a lista de espera.' using errcode='22023'; end if;
   base:=pintart_private.portal_dispatch('request',jsonb_build_object('service_id',w.service_id,'date',w.desired_date,'time',to_char(w.offer_time,'HH24:MI'),'price',w.offer_price,'duration',w.offer_duration));
   update pintart_private.portal_waitlist set status='Aceita',request_id=(base->>'id')::uuid where id=w.id;
   return jsonb_build_object('status','Aceita','request_id',base->>'id');
 end if;
 raise exception 'Operação inválida.' using errcode='22023';
end $$;

create or replace function pintart_private.refresh_waitlist() returns integer
language plpgsql security invoker set search_path='' as $$
declare p jsonb; w pintart_private.portal_waitlist%rowtype; q jsonb; dur integer; t time; n integer:=0;
 today date:=(now() at time zone 'America/Sao_Paulo')::date;
 mins integer;
begin
 perform 1 from pintart_private.state_head where id=1 for update;
    select payload into strict p from public.pintart_state where id=1;
 update pintart_private.portal_waitlist set status='Expirada'
   where status in ('Aguardando','Ofertada') and (desired_date<today or status='Ofertada' and expires_at<=now());
 if not pintart_private.wait_enabled(p) then
   update pintart_private.portal_waitlist set status='Expirada' where status='Ofertada'; return 0;
 end if;
 mins:=least(1440,greatest(5,coalesce((p#>>'{settings,waitMinutes}')::integer,45)));
 for w in select * from pintart_private.portal_waitlist where status in ('Aguardando','Ofertada') order by created_at,id limit 200 for update loop
   if not exists(select 1 from auth.users u join pintart_core.clients c on c.id=w.client_id and c.email=lower(trim(u.email))
     where u.id=w.owner_uid and u.email_confirmed_at is not null and (u.banned_until is null or u.banned_until<now())
     and not exists(select 1 from pintart_private.admins ad where ad.user_id=u.id)) then
     update pintart_private.portal_waitlist set status='Expirada' where id=w.id; continue; end if;
   begin q:=pintart_private.portal_quote(p,w.client_id,w.service_id,w.desired_date);
   exception when invalid_parameter_value then
     update pintart_private.portal_waitlist set status='Expirada' where id=w.id; continue;
   end;
   dur:=(q->>'duration')::integer;
   if w.status='Ofertada' then
     if w.offer_duration<>dur or w.offer_price<>(q->>'price')::numeric
       or not coalesce(pintart_private.portal_slot_available(p,w.desired_date,w.offer_time,dur),false)
       or exists(select 1 from pintart_private.portal_requests r where r.status='Solicitado' and r.appointment_date=w.desired_date
         and tsrange(r.appointment_date+r.start_time,r.appointment_date+r.start_time+r.duration_minutes*interval '1 minute','[)')
          && tsrange(w.desired_date+w.offer_time,w.desired_date+w.offer_time+dur*interval '1 minute','[)'))
       then update pintart_private.portal_waitlist set status='Expirada' where id=w.id; end if;
     continue;
   end if;
   select x::time into t from generate_series(w.desired_date+coalesce(p#>>'{settings,start}','09:00')::time,
     w.desired_date+coalesce(p#>>'{settings,end}','18:00')::time-dur*interval '1 minute',interval '30 minutes') x
   where (w.period='any' or w.period='morning' and x::time<'12:00'::time or w.period='afternoon' and x::time>='12:00'::time)
     and pintart_private.portal_slot_available(p,w.desired_date,x::time,dur)
     and not exists(select 1 from pintart_private.portal_waitlist o where o.status='Ofertada' and o.expires_at>now() and o.desired_date=w.desired_date
       and (o.client_id=w.client_id or tsrange(o.desired_date+o.offer_time,o.desired_date+o.offer_time+o.offer_duration*interval '1 minute','[)')
        && tsrange(x,x+dur*interval '1 minute','[)')))
     and not exists(select 1 from pintart_private.portal_requests r where r.status='Solicitado' and r.appointment_date=w.desired_date
       and tsrange(r.appointment_date+r.start_time,r.appointment_date+r.start_time+r.duration_minutes*interval '1 minute','[)') && tsrange(x,x+dur*interval '1 minute','[)'))
   order by x limit 1;
   if t is not null then
     update pintart_private.portal_waitlist set status='Ofertada',offer_time=t,offer_duration=dur,offer_price=(q->>'price')::numeric,
       expires_at=least(now()+make_interval(mins=>mins),(w.desired_date+t) at time zone 'America/Sao_Paulo') where id=w.id;
     n:=n+1;
   end if;
 end loop;
 return n;
end $$;

create or replace function pintart_private.refresh_automation() returns integer
language plpgsql security invoker set search_path='' as $$
declare p jsonb; today date:=(now() at time zone 'America/Sao_Paulo')::date;
  run_at timestamptz; affected integer;
begin
  -- Serialize refreshes and keep reads consistent with the canonical state/projection.
  perform pg_advisory_xact_lock(hashtextextended('pintart_automation_refresh',0));
  perform 1 from pintart_private.state_head where id=1 for share;
    select payload into strict p from public.pintart_state where id=1;
  run_at:=clock_timestamp();
  with
    flags as (
      select
        exists(select 1 from jsonb_array_elements(p->'rules') x where x->>'id'='r1' and x->'on'='true'::jsonb) appointment,
        exists(select 1 from jsonb_array_elements(p->'rules') x where x->>'id'='r2' and x->'on'='true'::jsonb) maintenance,
        exists(select 1 from jsonb_array_elements(p->'rules') x where x->>'id'='r3' and x->'on'='true'::jsonb) birthday,
        coalesce(p#>'{settings,loyalty}'='true'::jsonb,false) loyalty
    ),
    stock_metrics as (
      select i.*, floor((i.open_quantity+i.sealed_units*i.pack_size)/i.average_usage) visits,
       greatest(1,coalesce((p#>>'{settings,weekly}')::numeric,9)) weekly
      from pintart_core.stock_items i
    ),
    maintenance_due as (
      select c.id,c.consent,coalesce(a.appointment_date,c.last_visit)+coalesce(a.maintenance_days,21) as due
      from pintart_core.clients c left join lateral (
        select ap.appointment_date,s.maintenance_days from pintart_core.appointments ap
        join pintart_core.services s on s.id=ap.service_id
        where ap.client_id=c.id and ap.status='Concluído' and not s.secondary and s.maintenance_days>0
        order by ap.appointment_date desc,ap.start_time desc limit 1
      ) a on true
    ),
    candidates as (
      select 'stock'::text kind,i.id subject_id,today due_on,jsonb_build_object('visits',i.visits,'sealed',i.sealed_units,'open',i.open_quantity,'reason',
        case when i.sealed_units=0 then 'sem embalagem lacrada'
        when i.sealed_units<=i.minimum_units then 'estoque mínimo'
        else 'autonomia baixa' end) details
      from stock_metrics i
      where i.sealed_units=0 or i.sealed_units<=i.minimum_units
         or i.visits<coalesce((p#>>'{settings,stockVisits}')::numeric,10)
         or i.visits/i.weekly<coalesce((p#>>'{settings,stockWeeks}')::numeric,2)
      union all
      select 'appointment',a.id,a.appointment_date,jsonb_build_object('time',to_char(a.start_time,'HH24:MI'))
      from pintart_core.appointments a join pintart_core.clients c on c.id=a.client_id cross join flags f
      where f.appointment and c.consent and a.status in ('Pendente','Confirmado')
        and a.appointment_date between today and today+1 and a.appointment_date+a.start_time > now() at time zone 'America/Sao_Paulo'
      union all
      select 'maintenance',m.id,m.due,jsonb_build_object('due',m.due)
      from maintenance_due m cross join flags f
      where f.maintenance and m.consent and m.due between today-3 and today+7
        and not exists(select 1 from pintart_core.appointments a where a.client_id=m.id and a.status in ('Pendente','Confirmado') and a.appointment_date>=today)
      union all
      select 'birthday',c.id,today,'{}'::jsonb
      from pintart_core.clients c cross join flags f where f.birthday and c.consent
       and extract(month from c.birth_date)=extract(month from today) and extract(day from c.birth_date)=extract(day from today)
      union all
      select 'cashback',c.id,date_trunc('month',today::timestamp)::date,jsonb_build_object('balance',c.cashback)
      from pintart_core.clients c cross join flags f where f.loyalty and c.consent and c.cashback>0
    )
  insert into pintart_private.automation_alerts as a(kind,subject_id,due_on,details,last_seen)
  select kind,subject_id,due_on,details,run_at from candidates
  on conflict(kind,subject_id,due_on) do update
    set details=excluded.details,last_seen=excluded.last_seen,
      status=case when a.status='obsolete' then 'open' else a.status end;
  get diagnostics affected=row_count;
  update pintart_private.automation_alerts set status='obsolete'
    where status='open' and last_seen<run_at;
  -- Generated review tasks are ephemeral; business records and financial
  -- history are never modified or deleted by this automation.
  delete from pintart_private.automation_alerts
    where status<>'open' and last_seen<now()-interval '90 days';
  return affected;
end $$;

-- Reject any direct access to the archive and the compatibility view.
do $check$
begin
 if has_table_privilege('authenticated','public.pintart_state','SELECT') or has_table_privilege('anon','public.pintart_state','SELECT')
  or has_any_column_privilege('authenticated','public.pintart_state','UPDATE')
  or has_table_privilege('authenticated','pintart_private.legacy_state_archive','SELECT')
  or has_any_column_privilege('authenticated','pintart_private.legacy_state_archive','UPDATE')
  or has_function_privilege('anon','public.pintart_admin_state(text,jsonb)','EXECUTE') then raise exception 'Invalid grants';end if;
 if pintart_core.reconstruct_state() is distinct from (select payload from pintart_private.legacy_state_archive where id=1) then raise exception 'Archive parity failed';end if;
 if exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname in ('pintart_core','pintart_private') and p.prosrc like '%from public.pintart_state where id=1 for %') then raise exception 'Unconverted state lock';end if;
end $check$;

do $test$
declare prior jsonb; fixture jsonb; res jsonb; v integer; uid uuid; other uuid:=gen_random_uuid();
begin
 select payload,version into strict prior,v from public.pintart_state where id=1;
 select user_id into strict uid from pintart_private.admins limit 1;
 begin
  fixture:=prior||jsonb_build_object(
    'clients',(prior->'clients')||'[{"id":"shape_fixture_c","name":"Cliente fictícia","email":"shape@example.invalid","phone":"","cashback":0,"noshow":0,"consent":false,"birth":"","custom":{"a":80},"extraNull":null}]'::jsonb,
    'suppliers',(prior->'suppliers')||'[{"id":"shape_fixture_f","name":"Fornecedor","phone":null,"historical":true}]'::jsonb,
    'stock',(prior->'stock')||'[{"id":"shape_fixture_i","name":"Insumo","pack":10,"cost":20,"sealed":2,"open":0,"usage":1,"min":1,"supplier":"shape_fixture_f"}]'::jsonb,
    'services',(prior->'services')||'[{"id":"shape_fixture_s","name":"Teste","price":50,"duration":60,"active":true,"recipe":"shape_fixture_i:1","metadata":{"x":2}}]'::jsonb,
    'revisions',(prior->'revisions')||'[{"id":"shape_fixture_r","service":"shape_fixture_s","date":"2098-01-01","price":50}]'::jsonb,
    'appointments',(prior->'appointments')||'[{"id":"shape_fixture_a","client":"shape_fixture_c","service":"shape_fixture_s","date":"2098-01-01","time":"09:00","duration":60,"price":50,"status":"Confirmado","extras":0,"notes":"Preservar"}]'::jsonb,
    'movements',(prior->'movements')||'[{"id":"shape_fixture_m","date":"2098-01-01","product":"shape_fixture_i","type":"Ajuste","qty":1,"note":"Preservar"}]'::jsonb,
    'ledger',(prior->'ledger')||'[{"id":"shape_fixture_l","date":"2098-01-01","type":"Saída","amount":12.34,"status":"Pago","method":"Pix","desc":"Preservar"}]'::jsonb,
    'wait',(prior->'wait')||'[{"id":"shape_fixture_w","name":"Fictícia","ordered":[null,1,2]}]'::jsonb,
    'settings',(prior->'settings')||'{"shapeTest":{"value":null,"array":[1,2]}}'::jsonb,
    'shopping',(prior->'shopping')||'{"shape_fixture_i":"Pendente"}'::jsonb,
    'newRoot',jsonb_build_object('any',null));
  execute 'set local role authenticated';
  perform set_config('request.jwt.claims',jsonb_build_object('sub',other,'role','authenticated','aal','aal2')::text,true);
  begin perform public.pintart_admin_state('load','{}');raise exception 'Fixture: unauthorized read';exception when insufficient_privilege then null;end;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',uid,'role','authenticated','aal','aal1')::text,true);
  begin perform public.pintart_admin_state('load','{}');raise exception 'Fixture: AAL1 read';exception when insufficient_privilege then null;end;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',uid,'role','authenticated','aal','aal2')::text,true);
  res:=public.pintart_admin_state('load','{}');
  if res->'payload' is distinct from prior then raise exception 'Fixture: load changed existing data';end if;
  res:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',fixture,'remove','[]'::jsonb));
  if res->'payload' is distinct from fixture or (res->>'version')::integer<>v+1 then raise exception 'Fixture: save response mismatch';end if;
  res:=public.pintart_admin_state('load','{}');
  if res->'payload' is distinct from fixture then raise exception 'Fixture: loss of shape or order';end if;
  begin
    perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch','{}'::jsonb,'remove','[]'::jsonb));
    raise exception 'Fixture: stale version accepted';
  exception when serialization_failure then null;end;
  res:=public.pintart_admin_state('save',jsonb_build_object('version',v+1,'patch',jsonb_build_object('settings',(fixture->'settings')||'{"shapeTest":false}'::jsonb),'remove','["newRoot"]'::jsonb));
  if res->'payload' is distinct from ((fixture||jsonb_build_object('settings',(fixture->'settings')||'{"shapeTest":false}'::jsonb))-'newRoot') then raise exception 'Fixture: patch/remove changed unrelated data';end if;
  execute 'reset role';
  set constraints all immediate;
  if not pintart_core.snapshot_integrity() or (select count(*) from pintart_core.record_shape where row_id like 'shape_fixture_%')<>8
    or not exists(select 1 from pintart_core.flex_records where row_id='shape_fixture_w') then raise exception 'Fixture: collection projection missing';end if;
  raise exception 'rollback_shape_fixture' using errcode='P0002';
 exception when no_data_found then if sqlerrm<>'rollback_shape_fixture' then raise;end if;end;
 if (select version from public.pintart_state where id=1)<>v or pintart_core.reconstruct_state() is distinct from prior then raise exception 'Fixture not rolled back';end if;
end $test$;

do $test$
declare pintart_test_result jsonb; p jsonb; draft jsonb; v integer; admin_id uuid; c1 uuid:=gen_random_uuid(); c2 uuid:=gen_random_uuid();
 d date:=(now() at time zone 'America/Sao_Paulo')::date+1; req jsonb; result jsonb; aid text; ch jsonb;
 original jsonb; refund jsonb; basev integer;
begin
  select payload,version into strict p,basev from public.pintart_state where id=1;
  select user_id into strict admin_id from pintart_private.admins limit 1;
  begin
    insert into auth.users(id,email,email_confirmed_at,role,aud) values
      (c1,'pintart-stage8-a@example.invalid',now(),'authenticated','authenticated'),
      (c2,'pintart-stage8-b@example.invalid',now(),'authenticated','authenticated');
    p:=p||jsonb_build_object('clients',(p->'clients')||jsonb_build_array(
      jsonb_build_object('id','stage8_fixture_clienta','name','Fixture A','email','pintart-stage8-a@example.invalid','cashback',0,'noshow',3,'consent',false),
      jsonb_build_object('id','stage8_fixture_clientb','name','Fixture B','email','pintart-stage8-b@example.invalid','cashback',0,'noshow',0,'consent',false)),
      'services',(p->'services')||'[{"id":"stage8_fixture_service","name":"Fixture","price":100,"duration":60,"active":true}]'::jsonb,
      'settings',(p->'settings')||'{"publicOpen":true,"days":"domingo, segunda, terça, quarta, quinta, sexta e sábado","months":3,"start":"09:00","end":"18:00","portalPix":true,"signal":25,"maxNoShow":3,"noShowAction":"Exigir sinal","pix":"fixture@example.invalid","pixName":"Fixture","pixCity":"Cidade"}'::jsonb);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
    perform public.pintart_admin_state('save',jsonb_build_object('version',basev,'patch',p,'remove','[]'::jsonb));
    set constraints all immediate;
    execute 'set local role authenticated';
    perform set_config('request.jwt.claims',jsonb_build_object('sub',c1,'role','authenticated','aal','aal1')::text,true);
    req:=public.pintart_portal('request',jsonb_build_object('service_id','stage8_fixture_service','date',d,'time','09:00','price',100,'duration',60));
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
    result:=public.pintart_portal('admin_decide',jsonb_build_object('id',req->>'id','decision','approve','version',basev+1));
    if result->>'awaiting_signal'<>'true' then raise exception 'Fixture: missing required deposit'; end if;
    aid:=result->>'appointment_id';
    pintart_test_result:=public.pintart_admin_state('load','{}');p:=pintart_test_result->'payload';v:=(pintart_test_result->>'version')::integer;
    if not exists(select 1 from jsonb_array_elements(p->'appointments') x where x->>'id'=aid and x->>'status'='Pendente' and (x->>'portalSignalRequired')::numeric=25)
      then raise exception 'Fixture: signal reservation not pending'; end if;
    draft:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when x->>'id'=aid then x||'{"status":"Confirmado"}'::jsonb else x end) from jsonb_array_elements(p->'appointments') x));
    begin
      perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',draft,'remove','[]'::jsonb));
      raise exception 'Fixture: confirmed without signal';
    exception when check_violation then null; end;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',c2,'role','authenticated','aal','aal1')::text,true);
    begin
      perform public.pintart_portal('pix_details',jsonb_build_object('appointment_id',aid));
      raise exception 'Fixture: another client fetched payment details';
    exception when invalid_parameter_value then null; end;
    begin
      perform public.pintart_portal('change_request',jsonb_build_object('appointment_id',aid,'kind','cancel'));
      raise exception 'Fixture: another client requested cancel';
    exception when invalid_parameter_value then null; end;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',c1,'role','authenticated','aal','aal1')::text,true);
    result:=public.pintart_portal('pix_details',jsonb_build_object('appointment_id',aid));
    if (result->>'amount')::numeric<>25 or result->>'pixKey'<>'fixture@example.invalid' then raise exception 'Fixture: wrong amount'; end if;
    if (public.pintart_portal('mine','{}')->'appointments'->0->>'signal_received')::numeric<>0 then raise exception 'Fixture: Pix quote recorded cash'; end if;
    -- Bank verified advance, followed by admin confirmation.
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
    original:=jsonb_build_object('id','stage8_fixture_advance','date',(now() at time zone 'America/Sao_Paulo')::date,'type','Entrada','status','Pago','method','Pix','amount',25,'pixAdvanceFor',aid,'pixBankRef','STAGE8FIXTURECREDIT');
    p:=jsonb_set(p,'{ledger}',(p->'ledger')||jsonb_build_array(original));
    perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb)); v:=v+1;
    p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when x->>'id'=aid then x||'{"status":"Confirmado"}'::jsonb else x end) from jsonb_array_elements(p->'appointments') x));
    perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb)); v:=v+1;
    -- Arbitrary direct date edit remains forbidden.
    draft:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when x->>'id'=aid then x||'{"time":"09:30"}'::jsonb else x end) from jsonb_array_elements(p->'appointments') x));
    begin
      perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',draft,'remove','[]'::jsonb));
      raise exception 'Fixture: unaudited date edit accepted';
    exception when check_violation then null; end;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',c1,'role','authenticated','aal','aal1')::text,true);
    result:=public.pintart_portal('change_slots',jsonb_build_object('appointment_id',aid,'date',d));
    if not (result->'slots' ? '09:30') or (result->'slots' ? '09:00') then raise exception 'Fixture: incorrect change slots'; end if;
    ch:=public.pintart_portal('change_request',jsonb_build_object('appointment_id',aid,'kind','reschedule','date',d,'time','09:30'));
    perform set_config('request.jwt.claims',jsonb_build_object('sub',c2,'role','authenticated','aal','aal1')::text,true);
    if jsonb_array_length(public.pintart_portal('mine','{}')->'changes')<>0 then raise exception 'Fixture: another client sees changes'; end if;
    begin
      perform public.pintart_portal('withdraw_change',jsonb_build_object('id',ch->>'id'));
      raise exception 'Fixture: other client withdrew request';
    exception when invalid_parameter_value then null; end;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal1')::text,true);
    begin
      perform public.pintart_portal('admin_decide',jsonb_build_object('id',ch->>'id','decision','approve','version',v));
      raise exception 'Fixture: AAL1 approved change';
    exception when insufficient_privilege then null; end;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
    result:=public.pintart_portal('admin_decide',jsonb_build_object('id',ch->>'id','decision','approve','version',v));
    if result->>'kind'<>'reschedule' then raise exception 'Fixture: change not approved'; end if;
    pintart_test_result:=public.pintart_admin_state('load','{}');p:=pintart_test_result->'payload';v:=(pintart_test_result->>'version')::integer;
    execute 'reset role';
    if not exists(select 1 from pintart_core.appointments where id=aid and start_time='09:30'::time and status='Confirmado')
       or not exists(select 1 from pintart_core.pix_movements where appointment_id=aid and amount=25 and movement_type='advance')
    then raise exception 'Fixture: change did not preserve advance'; end if;
    execute 'set local role authenticated';
    perform set_config('request.jwt.claims',jsonb_build_object('sub',c1,'role','authenticated','aal','aal1')::text,true);
    ch:=public.pintart_portal('change_request',jsonb_build_object('appointment_id',aid,'kind','cancel'));
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
    begin
      perform public.pintart_portal('admin_decide',jsonb_build_object('id',ch->>'id','decision','approve','version',v));
      raise exception 'Fixture: cancellation without refund';
    exception when invalid_parameter_value then null; end;
    refund:=jsonb_build_object('id','stage8_fixture_refund','date',(now() at time zone 'America/Sao_Paulo')::date,'type','Saída','status','Pago','method','Pix','amount',25,'pixRefundFor','stage8_fixture_advance','pixBankRef','STAGE8FIXTUREREFUND');
    p:=jsonb_set(p,'{ledger}',(p->'ledger')||jsonb_build_array(refund));
    perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb));v:=v+1;
    result:=public.pintart_portal('admin_decide',jsonb_build_object('id',ch->>'id','decision','approve','version',v));
    execute 'reset role';
    if not exists(select 1 from pintart_core.appointments where id=aid and status='Cancelado') then raise exception 'Fixture: cancellation missing'; end if;
    if (select count(*) from pintart_private.portal_changes where appointment_id=aid and status='Aprovado')<>2 then raise exception 'Fixture: missing change audit'; end if;
    raise exception 'rollback_stage8_fixture' using errcode='P0002';
  exception when no_data_found then
    if sqlerrm<>'rollback_stage8_fixture' then raise; end if;
  end;
  if (select version from public.pintart_state where id=1)<>basev then raise exception 'Fixture was not rolled back'; end if;
end $test$;

do $test$
declare pintart_test_result jsonb; p jsonb; draft jsonb; v integer; basev integer; admin_id uuid; c1 uuid:=gen_random_uuid(); c2 uuid:=gen_random_uuid();
 d date:=(now() at time zone 'America/Sao_Paulo')::date+1; today date:=(now() at time zone 'America/Sao_Paulo')::date;
 w1 jsonb; w2 jsonb; res jsonb; req jsonb; aid text; aid2 text:='stage9_fixture_second';
begin
 select payload,version into strict p,basev from public.pintart_state where id=1;
 select user_id into strict admin_id from pintart_private.admins limit 1;
 begin
   insert into auth.users(id,email,email_confirmed_at,role,aud) values
     (c1,'pintart-stage9-a@example.invalid',now(),'authenticated','authenticated'),
     (c2,'pintart-stage9-b@example.invalid',now(),'authenticated','authenticated');
   p:=p||jsonb_build_object('clients',(p->'clients')||jsonb_build_array(
     jsonb_build_object('id','stage9_fixture_a','name','Fixture A','email','pintart-stage9-a@example.invalid','cashback',0,'noshow',0,'consent',false),
     jsonb_build_object('id','stage9_fixture_b','name','Fixture B','email','pintart-stage9-b@example.invalid','cashback',50,'noshow',0,'consent',false)),
     'services',(p->'services')||'[{"id":"stage9_fixture_service","name":"Fixture","price":100,"duration":60,"active":true}]'::jsonb,
     'appointments',(p->'appointments')||jsonb_build_array(
       jsonb_build_object('id','stage9_fixture_blocker','client','stage9_fixture_a','service','stage9_fixture_service','date',d,'time','09:00','duration',60,'price',100,'status','Confirmado','extras',0),
       jsonb_build_object('id',aid2,'client','stage9_fixture_b','service','stage9_fixture_service','date',d+1,'time','09:00','duration',60,'price',100,'status','Confirmado','extras',0)),
     'settings',(p->'settings')||'{"publicOpen":true,"portalWait":true,"portalCashback":true,"loyalty":true,"cashback":5,"waitMinutes":45,"days":"domingo, segunda, terça, quarta, quinta, sexta e sábado","months":3,"start":"09:00","end":"10:00","noShowAction":"Alerta interno"}'::jsonb);
   perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
   perform public.pintart_admin_state('save',jsonb_build_object('version',basev,'patch',p,'remove','[]'::jsonb));v:=basev+1;
   set constraints all immediate;
   execute 'set local role authenticated';
   perform set_config('request.jwt.claims',jsonb_build_object('sub',c1,'role','authenticated','aal','aal1')::text,true);
   w1:=public.pintart_portal('wait_join',jsonb_build_object('service_id','stage9_fixture_service','date',d,'period','any'));
   if w1->>'status'<>'Aguardando' then raise exception 'Fixture: offered occupied slot'; end if;
   perform set_config('request.jwt.claims',jsonb_build_object('sub',c2,'role','authenticated','aal','aal1')::text,true);
   w2:=public.pintart_portal('wait_join',jsonb_build_object('service_id','stage9_fixture_service','date',d,'period','any'));
   if w2->>'status'<>'Aguardando' or jsonb_array_length(public.pintart_portal('mine','{}')->'waitlist')<>1 then raise exception 'Fixture: queue isolation'; end if;
   execute 'reset role';
   -- All writes in this transaction share now(), so establish explicit FIFO ordering in the fixture.
   update pintart_private.portal_waitlist set created_at=now()-interval '1 second' where id=(w1->>'id')::uuid;
   perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
   p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when x->>'id'='stage9_fixture_blocker' then x||'{"status":"Cancelado"}'::jsonb else x end) from jsonb_array_elements(p->'appointments') x));
   perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb));v:=v+1;
   perform pintart_private.refresh_waitlist();
   if (select status from pintart_private.portal_waitlist where id=(w1->>'id')::uuid)<>'Ofertada' or
      (select status from pintart_private.portal_waitlist where id=(w2->>'id')::uuid)<>'Aguardando' then raise exception 'Fixture: FIFO or overlap failure'; end if;
   execute 'set local role authenticated';
   perform set_config('request.jwt.claims',jsonb_build_object('sub',c2,'role','authenticated','aal','aal1')::text,true);
   begin
     perform public.pintart_portal('wait_accept',jsonb_build_object('id',w1->>'id'));
     raise exception 'Fixture: another customer accepted offer';
   exception when invalid_parameter_value then null; end;
   execute 'reset role';
   update pintart_private.portal_waitlist set expires_at=now()-interval '1 second' where id=(w1->>'id')::uuid;
   perform pintart_private.refresh_waitlist();
   if (select status from pintart_private.portal_waitlist where id=(w1->>'id')::uuid)<>'Expirada'
      or (select status from pintart_private.portal_waitlist where id=(w2->>'id')::uuid)<>'Ofertada' then raise exception 'Fixture: expired slot not reoffered'; end if;
   execute 'set local role authenticated';
   perform set_config('request.jwt.claims',jsonb_build_object('sub',c2,'role','authenticated','aal','aal1')::text,true);
   res:=public.pintart_portal('wait_accept',jsonb_build_object('id',w2->>'id'));
   if res->>'status'<>'Aceita' then raise exception 'Fixture: offer not accepted'; end if;
   perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal1')::text,true);
   begin
     perform public.pintart_portal('admin_waitlist','{}');
     raise exception 'Fixture: AAL1 admin waitlist';
   exception when insufficient_privilege then null; end;
   perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
   res:=public.pintart_portal('admin_decide',jsonb_build_object('id',res->>'request_id','decision','approve','version',v));
   aid:=res->>'appointment_id';pintart_test_result:=public.pintart_admin_state('load','{}');p:=pintart_test_result->'payload';v:=(pintart_test_result->>'version')::integer;
   perform set_config('request.jwt.claims',jsonb_build_object('sub',c2,'role','authenticated','aal','aal1')::text,true);
   req:=public.pintart_portal('cashback_request',jsonb_build_object('appointment_id',aid,'amount',30));
   begin
     perform public.pintart_portal('cashback_request',jsonb_build_object('appointment_id',aid2,'amount',51));
     raise exception 'Fixture: insufficient balance allowed';
   exception when invalid_parameter_value then null; end;
   perform set_config('request.jwt.claims',jsonb_build_object('sub',c1,'role','authenticated','aal','aal1')::text,true);
   begin
     perform public.pintart_portal('cashback_withdraw',jsonb_build_object('id',req->>'id'));
     raise exception 'Fixture: other client withdrew discount';
   exception when invalid_parameter_value then null; end;
   perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
   res:=public.pintart_portal('admin_decide',jsonb_build_object('id',req->>'id','decision','approve','version',v));
   pintart_test_result:=public.pintart_admin_state('load','{}');p:=pintart_test_result->'payload';v:=(pintart_test_result->>'version')::integer;
   if (select (x->>'cashback')::numeric from jsonb_array_elements(p->'clients') x where x->>'id'='stage9_fixture_b')<>20
      then raise exception 'Fixture: balance not deducted'; end if;
   draft:=jsonb_set(p,'{clients}',(select jsonb_agg(case when x->>'id'='stage9_fixture_b' then x||'{"cashback":50}'::jsonb else x end) from jsonb_array_elements(p->'clients') x));
   begin
     perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',draft,'remove','[]'::jsonb));
     raise exception 'Fixture: unaudited balance alteration';
   exception when check_violation then null; end;
   perform set_config('request.jwt.claims',jsonb_build_object('sub',c2,'role','authenticated','aal','aal1')::text,true);
   req:=public.pintart_portal('change_request',jsonb_build_object('appointment_id',aid,'kind','cancel'));
   perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
   perform public.pintart_portal('admin_decide',jsonb_build_object('id',req->>'id','decision','approve','version',v));
   pintart_test_result:=public.pintart_admin_state('load','{}');p:=pintart_test_result->'payload';v:=(pintart_test_result->>'version')::integer;
   if (select (x->>'cashback')::numeric from jsonb_array_elements(p->'clients') x where x->>'id'='stage9_fixture_b')<>50
      then raise exception 'Fixture: discount not restored'; end if;
   perform set_config('request.jwt.claims',jsonb_build_object('sub',c2,'role','authenticated','aal','aal1')::text,true);
   req:=public.pintart_portal('cashback_request',jsonb_build_object('appointment_id',aid2,'amount',10));
   perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
   perform public.pintart_portal('admin_decide',jsonb_build_object('id',req->>'id','decision','approve','version',v));
   pintart_test_result:=public.pintart_admin_state('load','{}');p:=pintart_test_result->'payload';v:=(pintart_test_result->>'version')::integer;
   p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when x->>'id'=aid2 then x||jsonb_build_object('status','Concluído','cost',0,'completedAt',today,'paymentMethod','Pix') else x end) from jsonb_array_elements(p->'appointments') x));
   p:=jsonb_set(p,'{clients}',(select jsonb_agg(case when x->>'id'='stage9_fixture_b' then x||'{"cashback":44.5}'::jsonb else x end) from jsonb_array_elements(p->'clients') x));
   draft:=jsonb_set(p,'{ledger}',(p->'ledger')||jsonb_build_array(jsonb_build_object('id','stage9_fixture_ledger','date',today,'type','Entrada','status','Pago','method','Pix','amount',100,'appointmentId',aid2)));
   begin
     perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',draft,'remove','[]'::jsonb));
     raise exception 'Fixture: gross instead of net received';
   exception when check_violation then null; end;
   p:=jsonb_set(p,'{ledger}',(p->'ledger')||jsonb_build_array(jsonb_build_object('id','stage9_fixture_ledger','date',today,'type','Entrada','status','Pago','method','Pix','amount',90,'appointmentId',aid2)));
   perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb));
   perform set_config('request.jwt.claims',jsonb_build_object('sub',c2,'role','authenticated','aal','aal1')::text,true);
   res:=public.pintart_portal('mine','{}');
   if (res->>'cashback')::numeric<>44.5 or not exists(select 1 from jsonb_array_elements(res->'cashback_requests') x where x->>'status'='Resgatado')
      then raise exception 'Fixture: wrong redemption history'; end if;
   execute 'reset role';
   raise exception 'rollback_stage9_fixture' using errcode='P0002';
 exception when no_data_found then
   if sqlerrm<>'rollback_stage9_fixture' then raise; end if;
 end;
 if (select version from public.pintart_state where id=1)<>basev then raise exception 'Fixture not rolled back';end if;
end $test$;

do $test$
declare pintart_test_result jsonb; p jsonb; v integer; basev integer; uid uuid; c uuid:=gen_random_uuid(); d date:=(now() at time zone 'America/Sao_Paulo')::date; req jsonb; draft jsonb;
begin
 select payload,version into strict p,basev from public.pintart_state where id=1;
 select user_id into strict uid from pintart_private.admins limit 1;
 begin
 insert into auth.users(id,email,email_confirmed_at,role,aud) values(c,'pintart-full-credit@example.invalid',now(),'authenticated','authenticated');
 perform set_config('request.jwt.claims',jsonb_build_object('sub',uid,'role','authenticated','aal','aal2')::text,true);
 p:=p||jsonb_build_object('clients',(p->'clients')||'[{"id":"full_credit_fixture_c","name":"Fixture","email":"pintart-full-credit@example.invalid","cashback":50,"noshow":0,"consent":false}]'::jsonb,
 'services',(p->'services')||'[{"id":"full_credit_fixture_s","name":"Fixture","price":50,"duration":60,"active":true}]'::jsonb,
 'appointments',(p->'appointments')||jsonb_build_array(jsonb_build_object('id','full_credit_fixture_a','client','full_credit_fixture_c','service','full_credit_fixture_s','date',d+1,'time','09:00','duration',60,'price',50,'status','Confirmado','extras',0)),
 'settings',(p->'settings')||'{"loyalty":true,"cashback":5,"portalCashback":true}'::jsonb);
 perform public.pintart_admin_state('save',jsonb_build_object('version',basev,'patch',p,'remove','[]'::jsonb));
 set constraints all immediate;execute 'set local role authenticated';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',c,'role','authenticated','aal','aal1')::text,true);
 req:=public.pintart_portal('cashback_request',jsonb_build_object('appointment_id','full_credit_fixture_a','amount',50));
 perform set_config('request.jwt.claims',jsonb_build_object('sub',uid,'role','authenticated','aal','aal2')::text,true);
 perform public.pintart_portal('admin_decide',jsonb_build_object('id',req->>'id','decision','approve','version',basev+1));
 pintart_test_result:=public.pintart_admin_state('load','{}');p:=pintart_test_result->'payload';v:=(pintart_test_result->>'version')::integer;
 p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when x->>'id'='full_credit_fixture_a' then x||jsonb_build_object('status','Concluído','completedAt',d,'cost',0,'paymentMethod','Cashback') else x end) from jsonb_array_elements(p->'appointments') x));
 p:=jsonb_set(p,'{ledger}',(p->'ledger')||jsonb_build_array(jsonb_build_object('id','full_credit_fixture_l','date',d,'type','Entrada','method','Cashback','status','Pago','amount',0,'appointmentId','full_credit_fixture_a')));
 perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb));
 execute 'reset role';
 if not exists(select 1 from pintart_core.ledger_entries where id='full_credit_fixture_l' and amount=0 and payment_method='Cashback')
 then raise exception 'Fixture: fully redeemed service missing';end if;
 if (select cashback from pintart_core.clients where id='full_credit_fixture_c')<>0 then raise exception 'Fixture: cashback credited on cashback';end if;
 raise exception 'rollback_full_credit_fixture' using errcode='P0002';
 exception when no_data_found then if sqlerrm<>'rollback_full_credit_fixture' then raise;end if;end;
 if (select version from public.pintart_state where id=1)<>basev then raise exception 'Fixture not rolled back';end if;
end $test$;

-- Scheduler reads the same relational data; rollback any generated notices.
do $test$
begin
 begin
  perform pintart_private.refresh_automation();
  perform pintart_private.refresh_waitlist();
  raise exception 'rollback_cron_fixture' using errcode='P0002';
 exception when no_data_found then if sqlerrm<>'rollback_cron_fixture' then raise;end if;end;
end $test$;
do $check$
begin
 if not pintart_core.snapshot_integrity() or pintart_core.reconstruct_state() is distinct from (select payload from pintart_private.legacy_state_archive where id=1)
 or (select version from pintart_private.state_head where id=1) is distinct from (select version from pintart_private.legacy_state_archive where id=1)
 then raise exception 'Final parity failed';end if;
end $check$;
