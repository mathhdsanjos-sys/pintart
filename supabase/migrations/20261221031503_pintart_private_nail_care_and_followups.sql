-- Private procedure records extend the existing administrative exam collection.
-- Images are never stored in public editorial media or exposed by the customer portal.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('pintart-private-nail-photos','pintart-private-nail-photos',false,1048576,array['image/jpeg','image/png','image/webp'])
on conflict(id) do nothing;
create policy pintart_nail_photo_insert on storage.objects for insert to authenticated with check
(bucket_id='pintart-private-nail-photos' and (select pintart_private.is_admin()) and (select auth.jwt()->>'aal')='aal2'
 and name ~ '^nail/[a-zA-Z0-9_-]{1,128}/[LR][1-5]/[a-f0-9-]{36}\.(jpg|png|webp)$');
create policy pintart_nail_photo_read on storage.objects for select to authenticated using
(bucket_id='pintart-private-nail-photos' and (select pintart_private.is_admin()) and (select auth.jwt()->>'aal')='aal2');

create function pintart_private.validate_care_payload(p jsonb, prior jsonb) returns void
language plpgsql set search_path='' as $$
declare r jsonb; before_r jsonb; a jsonb; n jsonb; k text; z text; cfg jsonb:=p->'settings'; s jsonb; rule jsonb;
begin
 for r in select value from jsonb_array_elements(p->'exam') where value->'formatVersion'='2'::jsonb loop
  select value into before_r from jsonb_array_elements(prior->'exam') where value->>'id'=r->>'id';
  if r is not distinct from before_r then continue;end if;
  select value into a from jsonb_array_elements(p->'appointments') where value->>'id'=r->>'appointment';
  if a is null or a->>'client' is distinct from r->>'client' or a->>'status' not in ('Pendente','Confirmado','Concluído') or
    (before_r is not null and before_r->>'appointment' is distinct from r->>'appointment') then
    raise exception 'Ficha sem vínculo válido com cliente e atendimento.' using errcode='23514';end if;
  if (select count(*) from jsonb_array_elements(p->'exam') where value->>'appointment'=r->>'appointment')<>1 then raise exception 'Já existe ficha para este atendimento.' using errcode='23514';end if;
  if coalesce(r->>'tech','') not in ('Mão livre','Molde F1','Outra / não se aplica') or length(trim(coalesce(r->>'professional',''))) not between 1 and 120
    or length(coalesce(r->>'color',''))>300 or length(coalesce(r->>'shape',''))>80 or length(coalesce(r->>'length',''))>80
    or length(coalesce(r->>'mold',''))>120 or length(coalesce(r->>'notes',''))>3000
    or jsonb_typeof(r->'nailsMap') is distinct from 'object' then raise exception 'Ficha técnica inválida.' using errcode='23514';end if;
  if (select count(*) from jsonb_object_keys(r->'nailsMap'))<>10 then raise exception 'Registre as dez unhas.' using errcode='23514';end if;
  foreach k in array array['L1','L2','L3','L4','L5','R1','R2','R3','R4','R5'] loop
   n:=r->'nailsMap'->k;
   if jsonb_typeof(n) is distinct from 'object' or coalesce(n->>'status','') not in ('Não avaliada','Íntegra','Com extensor','Reparada','Quebrada','Em recuperação')
     or coalesce(n->>'intervention','') not in ('','Extensor','Troca de tip/molde','Remendo','Reconstrução','Outra')
     or length(coalesce(n->>'size',''))>30 or length(coalesce(n->>'note',''))>350 then raise exception 'Mapa de unhas inválido.' using errcode='23514';end if;
   if r->>'tech'='Molde F1' and n->>'status'<>'Não avaliada' and (coalesce(trim(r->>'mold'),'')='' or coalesce(trim(n->>'size'),'')='') then raise exception 'Informe modelo e numeração dos moldes.' using errcode='23514';end if;
   if n->>'status' in ('Com extensor','Reparada') and (coalesce(n->>'intervention','')='' or coalesce(n->>'date','')='') then raise exception 'Informe intervenção e data de reparo.' using errcode='23514';end if;
   if coalesce(n->>'date','')<>'' and (not pintart_private.valid_date(n->>'date') or (n->>'date')::date>(now() at time zone 'America/Sao_Paulo')::date) then raise exception 'Data de reparo inválida.' using errcode='23514';end if;
   z:=coalesce(n->>'photo','');
   if z<>'' and (z !~ '^nail/[a-zA-Z0-9_-]{1,128}/[LR][1-5]/[a-f0-9-]{36}\.(jpg|png|webp)$' or split_part(z,'/',2)<>r->>'appointment' or split_part(z,'/',3)<>k or not exists(select 1 from storage.objects o where o.bucket_id='pintart-private-nail-photos' and o.name=z)) then raise exception 'Foto privada inválida ou não encontrada.' using errcode='23514';end if;
  end loop;
 end loop;
 -- A v2 record cannot be silently downgraded or removed by an old client.
 if exists(select 1 from jsonb_array_elements(prior->'exam') old where old->'formatVersion'='2'::jsonb and not exists(select 1 from jsonb_array_elements(p->'exam') new where new->>'id'=old->>'id' and new->'formatVersion'='2'::jsonb)) then raise exception 'Não é permitido remover a ficha técnica estruturada.' using errcode='23514';end if;
 for s in select value from jsonb_array_elements(p->'services') where value ? 'application' loop
  if jsonb_typeof(s->'application') is distinct from 'boolean' then raise exception 'Tipo de aplicação inválido.' using errcode='23514';end if;
 end loop;
 for rule in select value from jsonb_array_elements(p->'rules') where value->>'id' in ('r3','r4','r5') loop
  if length(coalesce(rule->>'text',''))>2000 then raise exception 'Mensagem de acompanhamento muito longa.' using errcode='23514';end if;
  if rule ? 'delayHours' and (jsonb_typeof(rule->'delayHours') is distinct from 'number' or (rule->>'delayHours')::numeric not between 1 and 720 or mod((rule->>'delayHours')::numeric,1)<>0) then raise exception 'Prazo de pós-venda inválido.' using errcode='23514';end if;
 end loop;
 if cfg ? 'careStart' or cfg ? 'careEnd' then
  if coalesce(cfg->>'careStart','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or coalesce(cfg->>'careEnd','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or cfg->>'careStart'>=cfg->>'careEnd' then raise exception 'Janela de contato inválida.' using errcode='23514';end if;
 end if;
end $$;
revoke all on function pintart_private.validate_care_payload(jsonb,jsonb) from public,anon,authenticated,service_role;

-- Reuse durable operational backup inventory of automation alerts, with a unique
-- visit/kind guard and separate lifecycle from ephemeral daily reminders.
alter table pintart_private.automation_alerts drop constraint automation_alerts_kind_check;
alter table pintart_private.automation_alerts add constraint automation_alerts_kind_check check(kind in ('stock','appointment','maintenance','birthday','cashback','post_application','retention'));
create unique index pintart_care_once_per_visit on pintart_private.automation_alerts(kind,subject_id) where kind in ('post_application','retention');

create function pintart_private.enqueue_care(p jsonb,prior jsonb) returns void
language plpgsql set search_path='' as $$
declare a jsonb; old_a jsonb; s jsonb; c jsonb; r jsonb; kind text; due timestamptz; delay_h int; at_time timestamptz:=clock_timestamp();
begin
 for a in select value from jsonb_array_elements(p->'appointments') where value->>'status'='Concluído' loop
  select value into old_a from jsonb_array_elements(prior->'appointments') where value->>'id'=a->>'id';
  if old_a is null or old_a->>'status'='Concluído' then continue;end if;
  select value into c from jsonb_array_elements(p->'clients') where value->>'id'=a->>'client';
  if c->'consent' is distinct from 'true'::jsonb or coalesce(c->>'phone','') !~ '^\+55[0-9]{10,11}$' then continue;end if;
  select value into s from jsonb_array_elements(p->'services') where value->>'id'=a->>'service';
  foreach kind in array array['post_application','retention'] loop
   select value into r from jsonb_array_elements(p->'rules') where value->>'id'=case kind when 'post_application' then 'r4' else 'r5' end;
   if r->'on' is distinct from 'true'::jsonb or (kind='post_application' and s->'application' is distinct from 'true'::jsonb) then continue;end if;
   delay_h:=case when kind='retention' then 2 else coalesce((r->>'delayHours')::int,48) end;
   due:=at_time+make_interval(hours=>delay_h);
   insert into pintart_private.automation_alerts(kind,subject_id,due_on,details)
    values(kind,a->>'id',(due at time zone 'America/Sao_Paulo')::date,jsonb_build_object('due_at',due,'completed_at',at_time,'client_id',c->>'id','service_id',s->>'id','service',s->>'name','outcomes','[]'::jsonb))
    on conflict do nothing;
  end loop;
 end loop;
end $$;
revoke all on function pintart_private.enqueue_care(jsonb,jsonb) from public,anon,authenticated,service_role;

-- Returns the current eligibility, not an assertion of delivery.
create function pintart_private.care_eligibility(a pintart_private.automation_alerts,p jsonb) returns text
language plpgsql stable set search_path='' as $$
declare c pintart_core.clients%rowtype; r jsonb; local_time timestamp:=now() at time zone 'America/Sao_Paulo'; visit pintart_core.appointments%rowtype;
begin
 if a.status<>'open' then return a.status;end if;
 select * into c from pintart_core.clients where id=case when a.kind='birthday' then a.subject_id else a.details->>'client_id' end;
 if c.id is null or not c.consent or coalesce(c.phone,'') !~ '^\+55[0-9]{10,11}$' then return 'no_consent';end if;
 select value into r from jsonb_array_elements(p->'rules') where value->>'id'=case a.kind when 'post_application' then 'r4' when 'retention' then 'r5' else 'r3' end;
 if a.kind='birthday' and a.due_on<>local_time::date then return 'expired';end if;
 if a.kind in ('post_application','retention') then
   select * into visit from pintart_core.appointments where id=a.subject_id;
   if visit.id is null or visit.status<>'Concluído' or visit.client_id<>c.id then return 'invalid_visit';end if;
   if (a.details->>'due_at')::timestamptz>now() then return 'scheduled';end if;
   if a.kind='retention' and exists(select 1 from pintart_core.appointments v where v.client_id=c.id and v.status in ('Pendente','Confirmado') and v.appointment_date+v.start_time>local_time) then return 'already_booked';end if;
 end if;
 if r->'on' is distinct from 'true'::jsonb then return 'paused';end if;
 if local_time::time<coalesce((p#>>'{settings,careStart}')::time,'09:00'::time)
   or local_time::time>=coalesce((p#>>'{settings,careEnd}')::time,'18:00'::time) then return 'outside_window';end if;
 return 'ready';
end $$;
revoke all on function pintart_private.care_eligibility(pintart_private.automation_alerts,jsonb) from public,anon,authenticated,service_role;

create function pintart_private.refresh_care() returns integer
language plpgsql set search_path='' as $$
declare p jsonb; n integer;
begin
 perform 1 from pintart_private.state_head where id=1 for share;
 p:=pintart_core.reconstruct_state();
 update pintart_private.automation_alerts a set status='obsolete',resolved_at=now(),
 details=a.details||jsonb_build_object('reason',pintart_private.care_eligibility(a,p))
 where a.kind in ('post_application','retention') and a.status='open'
 and pintart_private.care_eligibility(a,p) in ('already_booked','no_consent','invalid_visit');
 get diagnostics n=row_count;return n;
end $$;
revoke all on function pintart_private.refresh_care() from public,anon,authenticated,service_role;

create function pintart_private.care_dispatch(action text,args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare uid uuid:=(select auth.uid()); p jsonb; row_id uuid; task pintart_private.automation_alerts%rowtype;
 c pintart_core.clients%rowtype; r jsonb; result jsonb; elig text; msg text; cid text:=coalesce(args->>'client','');
begin
 if uid is null or not (select pintart_private.is_admin()) or (select auth.jwt()->>'aal') is distinct from 'aal2' then raise exception 'Acesso administrativo com segundo fator obrigatório.' using errcode='42501';end if;
 perform 1 from pintart_private.state_head where id=1 for share;
 p:=pintart_core.reconstruct_state();
 if action='refresh' then perform pintart_private.refresh_care();return jsonb_build_object('ok',true);end if;
 if action='list' then
  select coalesce(jsonb_agg(x order by (x->>'created_at')::timestamptz desc),'[]'::jsonb) into result from (
   select jsonb_build_object('id',a.id,'kind',a.kind,'status',pintart_private.care_eligibility(a,p),'record_status',a.status,'created_at',a.created_at,
    'due_on',a.due_on,'due_at',a.details->>'due_at','resolved_at',a.resolved_at,'client_id',c.id,'label',c.name,'service',a.details->>'service','appointment',case when a.kind='birthday' then null else a.subject_id end,
    'reason',a.details->>'reason','outcomes',coalesce(a.details->'outcomes','[]'::jsonb),'manual_sent',a.details->'manual_sent') x
   from pintart_private.automation_alerts a join pintart_core.clients c on c.id=case when a.kind='birthday' then a.subject_id else a.details->>'client_id' end
   where a.kind in ('post_application','retention','birthday') and (cid='' or c.id=cid)
   order by (a.status='open') desc,a.created_at desc limit 300
  ) q;
  return result;
 end if;
 if action not in ('preview','sent','dismiss','outcome') then raise exception 'Operação inválida.' using errcode='22023';end if;
 row_id:=(args->>'id')::uuid;
 select * into task from pintart_private.automation_alerts q where q.id=row_id and q.kind in ('post_application','retention','birthday') for update;
 if not found then raise exception 'Acompanhamento indisponível.' using errcode='22023';end if;
 elig:=pintart_private.care_eligibility(task,p);
 if action in ('preview','sent') and elig<>'ready' then raise exception 'Mensagem ainda não está disponível ou cliente já agendou/retirou consentimento.' using errcode='22023';end if;
 if action='preview' then
  select * into strict c from pintart_core.clients where id=case when task.kind='birthday' then task.subject_id else task.details->>'client_id' end;
  select value into r from jsonb_array_elements(p->'rules') where value->>'id'=case task.kind when 'post_application' then 'r4' when 'retention' then 'r5' else 'r3' end;
  msg:=coalesce(nullif(trim(r->>'text'),''),'Olá, {{nome_cliente}}!');
  msg:=replace(replace(msg,'{{nome_cliente}}',split_part(c.name,' ',1)),'{{procedimento}}',coalesce(task.details->>'service','atendimento'));
  return jsonb_build_object('phone',c.phone,'message',msg,'label',c.name);
 elsif action='sent' then
  if args->'confirmed' is distinct from 'true'::jsonb then raise exception 'Confirme o envio manual.' using errcode='22023';end if;
  update pintart_private.automation_alerts set status='done',resolved_at=now(),resolved_by=uid,details=details||jsonb_build_object('manual_sent',true) where id=row_id;
 elsif action='dismiss' then
  if task.status<>'open' then raise exception 'Registro já encerrado.' using errcode='22023';end if;
  update pintart_private.automation_alerts set status='dismissed',resolved_at=now(),resolved_by=uid,details=details||jsonb_build_object('reason','manual') where id=row_id;
 else
  if task.kind='birthday' or task.status<>'done' or task.details->'manual_sent' is distinct from 'true'::jsonb or coalesce(args->>'outcome','') not in ('satisfied','needs_return','no_response') or length(trim(coalesce(args->>'note','')))>500 or jsonb_array_length(coalesce(task.details->'outcomes','[]'::jsonb))>=20 then raise exception 'Retorno inválido.' using errcode='22023';end if;
  update pintart_private.automation_alerts set details=jsonb_set(details,'{outcomes}',coalesce(details->'outcomes','[]'::jsonb)||jsonb_build_array(jsonb_build_object('outcome',args->>'outcome','note',trim(coalesce(args->>'note','')),'at',now(),'by',uid))) where id=row_id;
 end if;
 return jsonb_build_object('ok',true);
end $$;
revoke all on function pintart_private.care_dispatch(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function pintart_private.care_dispatch(text,jsonb) to authenticated;
create function public.pintart_care(action text,args jsonb default '{}'::jsonb) returns jsonb
language sql security invoker set search_path='' return pintart_private.care_dispatch(action,args);
revoke all on function public.pintart_care(text,jsonb) from public,anon,authenticated;
grant execute on function public.pintart_care(text,jsonb) to authenticated;

CREATE OR REPLACE FUNCTION pintart_private.write_relational_state()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
 perform pintart_private.validate_care_payload(new.payload,prior);
 perform pintart_private.validate_phone_format(new.payload,prior);
 perform pintart_private.validate_recurring_metadata(new.payload,prior);
 perform pintart_private.validate_finance_transition(new.payload,prior);
 perform pintart_private.validate_fiscal(new.payload);
 perform pintart_private.validate_directory(new.payload,prior);
 perform pintart_private.validate_stock_packages(new.payload,prior);
 perform pintart_private.validate_signal_transition(new.payload,prior);
 perform pintart_private.validate_cashback_transition(new.payload,prior);
 insert into pintart_private.state_backup(id,version,payload,original_updated_at,original_updated_by,captured_at)
   values(old.id,old.version,prior,old.updated_at,old.updated_by,now())
   on conflict (id) do update set version=excluded.version,payload=excluded.payload,
     original_updated_at=excluded.original_updated_at,original_updated_by=excluded.original_updated_by,captured_at=excluded.captured_at;
 perform pintart_core.sync_state(new.payload,new.version);
 perform pintart_core.sync_pix_document(new.payload);
 perform pintart_core.sync_document_metadata(new.payload);
 perform pintart_private.enqueue_care(new.payload,prior);
 if not pintart_core.snapshot_integrity() or pintart_core.reconstruct_state() is distinct from new.payload
 then raise exception 'Falha de integridade relacional.' using errcode='23514';end if;
 new.updated_at:=now();new.updated_by:=(select auth.uid());
 update pintart_private.state_head set version=new.version,updated_at=new.updated_at,updated_by=new.updated_by where id=1;
 insert into pintart_private.audit(version,actor) values(new.version,new.updated_by);
 return new;
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.refresh_automation()
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
    stock_available as (
      select i.*,
        case when sh.extras->'trackPackages'='true'::jsonb then lot.sealed_valid else i.sealed_units end usable_sealed,
        case when sh.extras->'trackPackages'='true'::jsonb then lot.open_valid else i.open_quantity end usable_open,
        lot.expired,lot.expiring
      from pintart_core.stock_items i
      left join pintart_core.record_shape sh on sh.collection='stock' and sh.row_id=i.id
      left join lateral (
        select count(*) filter(where status='sealed' and (expires_on is null or expires_on>=today) and acquired_on<=today) sealed_valid,
          coalesce(sum(remaining) filter(where status='open' and (expires_on is null or expires_on>=today) and acquired_on<=today),0) open_valid,
          count(*) filter(where status in ('sealed','open') and expires_on<today) expired,
          count(*) filter(where status in ('sealed','open') and expires_on>=today and expires_on<=today+30) expiring
        from pintart_core.stock_packages b where b.product_id=i.id
      ) lot on true
    ),
    stock_metrics as (
      select i.*, floor((i.usable_open+i.usable_sealed*i.pack_size)/i.average_usage) visits,
       greatest(1,coalesce((p#>>'{settings,weekly}')::numeric,9)) weekly
      from stock_available i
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
      select 'stock'::text kind,i.id subject_id,today due_on,jsonb_build_object('visits',i.visits,'sealed',i.usable_sealed,'open',i.usable_open,'expired',i.expired,'expiring',i.expiring,'reason',
        case when i.expired>0 then 'embalagem vencida: descartar'
        when i.expiring>0 then 'validade em até 30 dias'
        when i.usable_sealed=0 then 'sem embalagem lacrada válida'
        when i.usable_sealed<=i.minimum_units then 'estoque mínimo válido'
        else 'autonomia baixa' end) details
      from stock_metrics i
      where i.usable_sealed=0 or i.usable_sealed<=i.minimum_units or i.expired>0 or i.expiring>0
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
    where kind not in ('post_application','retention') and status='open' and last_seen<run_at;
  -- Generated review tasks are ephemeral; business records and financial
  -- history are never modified or deleted by this automation.
  delete from pintart_private.automation_alerts
    where kind not in ('post_application','retention') and status<>'open' and last_seen<now()-interval '90 days';
  return affected;
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.automation_dispatch(action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=(select auth.uid()); result jsonb; row_id uuid;
begin
  if uid is null or not (select pintart_private.is_admin()) or (select auth.jwt()->>'aal') is distinct from 'aal2'
    then raise exception 'Acesso administrativo com segundo fator obrigatório.' using errcode='42501'; end if;
  if action='refresh' then
    perform pintart_private.refresh_automation();
  elsif action in ('done','dismiss') then
    row_id:=(args->>'id')::uuid;
    update pintart_private.automation_alerts a
      set status=case when action='done' then 'done' else 'dismissed' end,resolved_at=now(),resolved_by=uid
      where a.id=row_id and a.status='open' and a.kind not in ('post_application','retention');
    if not found then raise exception 'Alerta já tratado ou indisponível.' using errcode='22023'; end if;
  elsif action is distinct from 'list' then
    raise exception 'Operação inválida.' using errcode='22023';
  end if;
  select coalesce(jsonb_agg(x order by x->>'due_on', x->>'kind'),'[]'::jsonb) into result from (
    select jsonb_build_object('id',a.id,'kind',a.kind,'due_on',a.due_on,'details',a.details,
      'label',coalesce(i.name,cc.name,c.name,'Cadastro indisponível'),
      'service',s.name) as x
    from pintart_private.automation_alerts a
    left join pintart_core.stock_items i on a.kind='stock' and i.id=a.subject_id
    left join pintart_core.appointments ap on a.kind='appointment' and ap.id=a.subject_id
    left join pintart_core.clients cc on cc.id=ap.client_id
    left join pintart_core.services s on s.id=ap.service_id
    left join pintart_core.clients c on a.kind in ('maintenance','birthday','cashback') and c.id=a.subject_id
    where a.status='open'
      and (a.kind='stock' and i.id is not null or a.kind='appointment' and ap.status in ('Pendente','Confirmado') and cc.consent
        or a.kind in ('maintenance','birthday','cashback') and c.consent)
    order by a.due_on,a.kind,a.created_at limit 200
  ) q;
  return jsonb_build_object('alerts',result,'open_count',jsonb_array_length(result));
end $function$;

select cron.schedule('pintart-care-review','*/10 * * * *','select pintart_private.refresh_care();');
