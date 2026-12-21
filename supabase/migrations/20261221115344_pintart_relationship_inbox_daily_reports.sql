-- Reliable zero-provider-cost inbox, manual contact audit and daily report.
create table pintart_private.relationship_notices(
 id uuid primary key default gen_random_uuid(), event_key text unique not null,
 kind text not null check(kind in ('confirmation','cancellation','reschedule','reminder_24h','reminder_2h','maintenance_7d','maintenance_due','maintenance_3d','birthday','post_application','retention','wait_offer','payment_due')),
 client_id text not null, subject_id text, slot timestamp, previous_slot timestamp, expected_status text, due_on date,
 created_at timestamptz not null default now(), expires_at timestamptz not null,
 withdrawn_at timestamptz, read_at timestamptz, manual_sent_at timestamptz, manual_sent_by uuid,
 manual_dismissed_at timestamptz, manual_dismissed_by uuid
);
alter table pintart_private.relationship_notices enable row level security;
revoke all on pintart_private.relationship_notices from public,anon,authenticated,service_role;
create index relationship_notices_client_idx on pintart_private.relationship_notices(client_id,created_at desc);
create index relationship_notices_subject_idx on pintart_private.relationship_notices(subject_id) where withdrawn_at is null;
create index relationship_notices_pending_idx on pintart_private.relationship_notices(expires_at) where withdrawn_at is null and manual_sent_at is null and manual_dismissed_at is null;

create table pintart_private.relationship_daily_config(
 id integer primary key check(id=1), enabled boolean not null default true, report_at time not null default time '18:30',
 start_on date not null default (now() at time zone 'America/Sao_Paulo')::date,
 updated_at timestamptz not null default now(), updated_by uuid
);
insert into pintart_private.relationship_daily_config(id) values(1);
create table pintart_private.relationship_daily_reports(
 id uuid primary key default gen_random_uuid(), report_date date not null, source_version integer not null,
 generated_at timestamptz not null default now(), generated_by uuid, automatic boolean not null default true, summary jsonb not null
);
create unique index relationship_daily_auto_once on pintart_private.relationship_daily_reports(report_date) where automatic;
create index relationship_daily_reports_date on pintart_private.relationship_daily_reports(report_date,generated_at desc);
alter table pintart_private.relationship_daily_config enable row level security;
alter table pintart_private.relationship_daily_reports enable row level security;
revoke all on pintart_private.relationship_daily_config,pintart_private.relationship_daily_reports from public,anon,authenticated,service_role;

create function pintart_private.relationship_rule(rule_id text) returns boolean
language sql stable set search_path='' return exists(select 1 from pintart_core.flex_records where collection='rules' and row_id=rule_id and attributes->'on'='true'::jsonb);
-- State rows for rules are held in flex_records; verify against actual reconstruction.
create function pintart_private.relationship_appointment_event() returns trigger
language plpgsql set search_path='' as $$
declare k text; ns timestamp; os timestamp; ntime timestamptz;
begin
 if tg_op='DELETE' then
   update pintart_private.relationship_notices set withdrawn_at=now() where subject_id=old.id and kind in ('confirmation','cancellation','reschedule','reminder_24h','reminder_2h') and withdrawn_at is null;
   return old;
 end if;
 ns:=new.appointment_date+new.start_time; ntime:=ns at time zone 'America/Sao_Paulo';
 if tg_op='UPDATE' then
   os:=old.appointment_date+old.start_time;
   if (old.status,os,old.client_id,old.service_id) is not distinct from (new.status,ns,new.client_id,new.service_id) then return new;end if;
   update pintart_private.relationship_notices set withdrawn_at=now() where subject_id=new.id and kind in ('confirmation','cancellation','reschedule','reminder_24h','reminder_2h') and withdrawn_at is null;
   if old.client_id is distinct from new.client_id then
     if new.status='Confirmado' and ntime>now() then k:='confirmation';end if;
   elsif new.status='Cancelado' and old.status in ('Pendente','Confirmado','Pré-agendado') and ntime>now() then k:='cancellation';
   elsif new.status in ('Pendente','Confirmado') and old.status in ('Pendente','Confirmado') and os is distinct from ns and ntime>now() then k:='reschedule';
   elsif new.status='Confirmado' and old.status is distinct from 'Confirmado' and ntime>now() then k:='confirmation';end if;
 elsif new.status='Confirmado' and ntime>now() then k:='confirmation';
 end if;
 if k is not null then
  insert into pintart_private.relationship_notices(event_key,kind,client_id,subject_id,slot,previous_slot,expected_status,expires_at)
  values(k||':'||new.id||':'||gen_random_uuid(),k,new.client_id,new.id,ns,os,new.status,
    case when k='cancellation' then now()+interval '7 days' else least(ntime,now()+interval '30 days') end);
 end if;
 return new;
end $$;
create trigger relationship_appointment_event_trigger after insert or update or delete on pintart_core.appointments for each row execute function pintart_private.relationship_appointment_event();

-- Eligibility is evaluated again for each preview, read and manual confirmation.
create function pintart_private.relationship_notice_valid(n pintart_private.relationship_notices) returns boolean
language plpgsql stable set search_path='' as $$
declare c pintart_core.clients%rowtype; a pintart_core.appointments%rowtype; t date:=(now() at time zone 'America/Sao_Paulo')::date;
begin
 if n.withdrawn_at is not null or n.expires_at<=now() then return false;end if;
 select * into c from pintart_core.clients where id=n.client_id;
 if not found then return false;end if;
 if n.kind in ('confirmation','cancellation','reschedule','reminder_24h','reminder_2h') then
  select * into a from pintart_core.appointments where id=n.subject_id and client_id=c.id;
  return found and a.status=n.expected_status and a.appointment_date+a.start_time=n.slot
    and (n.kind not like 'reminder_%' or c.consent and pintart_private.relationship_rule('r1'));
 elsif n.kind like 'maintenance_%' then
  return c.consent and pintart_private.relationship_rule('r2') and n.due_on=pintart_private.maintenance_due_date(c.id) and pintart_private.email_no_future_booking(c.id);
 elsif n.kind='birthday' then
  return c.consent and pintart_private.relationship_rule('r3') and n.due_on=t and extract(month from c.birth_date)=extract(month from t) and extract(day from c.birth_date)=extract(day from t);
 elsif n.kind in ('post_application','retention') then
  return c.consent and pintart_private.relationship_rule(case when n.kind='retention' then 'r5' else 'r4' end)
    and exists(select 1 from pintart_core.appointments visit where visit.id=n.subject_id and visit.client_id=c.id and visit.status='Concluído')
    and (n.kind<>'retention' or pintart_private.email_no_future_booking(c.id));
 elsif n.kind='wait_offer' then
  return exists(select 1 from pintart_private.portal_waitlist w where w.id::text=n.subject_id and w.client_id=c.id and w.status='Ofertada' and w.expires_at>now() and w.desired_date+w.offer_time=n.slot and w.expires_at=n.expires_at);
 elsif n.kind='payment_due' then
  return coalesce((pintart_private.customer_balance_summary(c.id)->>'overdue')::numeric,0)>0;
 end if;
 return false;
end $$;
create function pintart_private.relationship_message(n pintart_private.relationship_notices) returns jsonb
language plpgsql stable set search_path='' as $$
declare title text; msg text; time_label text:=to_char(n.slot,'DD/MM/YYYY "às" HH24:MI'); tab text:='booking';
begin
 case n.kind
 when 'confirmation' then title:='Atendimento confirmado';msg:='Seu atendimento foi confirmado para '||time_label||'.';
 when 'cancellation' then title:='Atendimento cancelado';msg:='Seu atendimento de '||time_label||' foi cancelado. Você pode solicitar outro horário na agenda.';
 when 'reschedule' then title:='Horário atualizado';msg:='Seu horário mudou de '||to_char(n.previous_slot,'DD/MM/YYYY "às" HH24:MI')||' para '||time_label||'.'||case when n.expected_status='Pendente' then ' A confirmação ainda está pendente.' else '' end;
 when 'reminder_24h' then title:='Lembrete de atendimento';msg:='Seu atendimento está chegando: '||time_label||'.';
 when 'reminder_2h' then title:='Seu atendimento está próximo';msg:='Lembramos do seu horário de hoje, '||time_label||'.';
 when 'birthday' then title:='Feliz aniversário!';msg:='A Pintart deseja a você um dia especial, cheio de carinho e beleza.';tab:='overview';
 when 'post_application' then title:='Como estão suas unhas?';msg:='Queremos saber como está a sua aplicação. Se precisar de orientação ou reparo, fale com o estúdio.';tab:='overview';
 when 'retention' then title:='Reserve sua próxima visita';msg:='Ainda não encontramos um próximo atendimento reservado. Consulte os horários disponíveis para cuidar das suas unhas.';
 when 'wait_offer' then title:='Uma vaga está disponível';msg:='Uma vaga compatível surgiu em '||time_label||'. Confira a oferta na agenda antes do prazo indicado.';
 when 'payment_due' then title:='Confira seus pagamentos';msg:='Há informações de pagamento para revisar. Consulte sua visão geral e fale com o estúdio se já tiver regularizado.';tab:='overview';
 else title:='Manutenção das unhas';msg:='Previsão de manutenção: '||to_char(n.due_on,'DD/MM/YYYY')||'. Consulte a agenda para reservar sua próxima visita.';
 end case;
 return jsonb_build_object('title',title,'message',msg,'tab',tab);
end $$;

create function pintart_private.relationship_refresh() returns integer
language plpgsql set search_path='' as $$
declare t date:=(now() at time zone 'America/Sao_Paulo')::date; lt timestamp:=now() at time zone 'America/Sao_Paulo'; p jsonb; count_rows integer;
begin
 perform pg_advisory_xact_lock(hashtextextended('pintart_relationship_refresh',0));
 perform 1 from pintart_private.state_head where id=1 for share;
 p:=pintart_core.reconstruct_state();
 with candidates as (
  select w.kind||':'||a.id||':'||to_char(a.appointment_date+a.start_time,'YYYY-MM-DD HH24:MI') event_key,w.kind,a.client_id,a.id subject_id,a.appointment_date+a.start_time slot,'Confirmado'::text expected_status,null::date due_on,((a.appointment_date+a.start_time) at time zone 'America/Sao_Paulo') expires_at
  from pintart_core.appointments a join pintart_core.clients c on c.id=a.client_id
  cross join (values('reminder_24h',interval '24 hours',interval '22 hours'),('reminder_2h',interval '2 hours',interval '30 minutes')) w(kind,max_before,min_before)
  where a.status='Confirmado' and c.consent and pintart_private.relationship_rule('r1') and a.appointment_date between t and t+2
    and ((a.appointment_date+a.start_time) at time zone 'America/Sao_Paulo')>now()+w.min_before and ((a.appointment_date+a.start_time) at time zone 'America/Sao_Paulo')<=now()+w.max_before
  union all
  select w.kind||':'||c.id||':'||d.due::text,w.kind,c.id,c.id,null,null,d.due,(t+1)::timestamp at time zone 'America/Sao_Paulo'
  from pintart_core.clients c cross join lateral (select pintart_private.maintenance_due_date(c.id) due) d
  cross join (values('maintenance_7d',7),('maintenance_due',0),('maintenance_3d',-3)) w(kind,offset_days)
  where lt::time>=time '09:00' and d.due=t+w.offset_days and c.consent and pintart_private.relationship_rule('r2') and pintart_private.email_no_future_booking(c.id)
  union all
  select 'birthday:'||c.id||':'||t,'birthday',c.id,c.id,null,null,t,(t+1)::timestamp at time zone 'America/Sao_Paulo'
  from pintart_core.clients c where lt::time>=time '09:00' and c.consent and pintart_private.relationship_rule('r3') and extract(month from c.birth_date)=extract(month from t) and extract(day from c.birth_date)=extract(day from t)
  union all
  select 'care:'||a.id::text,a.kind,a.details->>'client_id',a.subject_id,null,null,a.due_on,((a.details->>'due_at')::timestamptz+interval '7 days')
  from pintart_private.automation_alerts a where a.kind in ('post_application','retention') and a.status='open' and pintart_private.care_eligibility(a,p)='ready' and (a.details->>'due_at')::timestamptz+interval '7 days'>now()
  union all
  select 'wait:'||w.id::text||':'||extract(epoch from w.expires_at)::text,'wait_offer',w.client_id,w.id::text,w.desired_date+w.offer_time,null,w.desired_date,w.expires_at
  from pintart_private.portal_waitlist w where w.status='Ofertada' and w.expires_at>now()
  union all
  select 'payment:'||c.id||':'||date_trunc('week',t::timestamp)::date,'payment_due',c.id,c.id,null,null,t,((date_trunc('week',t::timestamp)::date+7)::timestamp at time zone 'America/Sao_Paulo')
  from pintart_core.clients c where lt::time>=time '09:00' and coalesce((pintart_private.customer_balance_summary(c.id)->>'overdue')::numeric,0)>0
 )
 insert into pintart_private.relationship_notices(event_key,kind,client_id,subject_id,slot,expected_status,due_on,expires_at)
 select event_key,kind,client_id,subject_id,slot,expected_status,due_on,expires_at from candidates on conflict(event_key) do nothing;
 get diagnostics count_rows=row_count;
 return count_rows;
end $$;

-- Daily managerial summary: cash date vs completed service performance; no duplicate receivables.
create function pintart_private.relationship_report(d date, automatic_run boolean) returns jsonb
language plpgsql set search_path='' as $$
declare p jsonb; v integer; result jsonb; new_id uuid; t date:=(now() at time zone 'America/Sao_Paulo')::date;
begin
 if d is null or d>t or d<t-366 then raise exception 'Data de relatório inválida.' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended('pintart_relationship_daily:'||d,0));
 select version into strict v from pintart_private.state_head where id=1 for share;
 if automatic_run and exists(select 1 from pintart_private.relationship_daily_reports where report_date=d and automatic) then return null;end if;
 p:=pintart_core.reconstruct_state();
 with entries as (select x from jsonb_array_elements(p->'ledger') x where x->>'date'=d::text and x->>'status'='Pago'),
 visits as (select x from jsonb_array_elements(p->'appointments') x where x->>'status'='Concluído' and x->>'completedAt'=d::text),
 methods as (select x->>'type' direction,y->>'method' method,(y->>'amount')::numeric amount from entries cross join lateral jsonb_array_elements(case when x->>'method'='Misto' and jsonb_typeof(x->'payments')='array' then x->'payments' else jsonb_build_array(jsonb_build_object('method',coalesce(x->>'method','Não informado'),'amount',x->'amount')) end) y),
 method_totals as (select method,coalesce(sum(amount) filter(where direction='Entrada'),0) received,coalesce(sum(amount) filter(where direction='Saída'),0) paid from methods group by method)
 select jsonb_build_object(
 'completed',(select count(*) from visits),'gross',coalesce((select sum((x->>'price')::numeric) from visits),0),
 'discount',coalesce((select sum(coalesce((x->>'cashbackDiscount')::numeric,0)) from visits),0),
 'no_show',(select count(*) from pintart_core.appointments a where a.appointment_date=d and a.status='No show'),
 'cancellations',(select count(*) from pintart_core.appointments a where a.appointment_date=d and a.status='Cancelado'),
 'received',coalesce((select sum((x->>'amount')::numeric) from entries where x->>'type'='Entrada'),0),
 'paid',coalesce((select sum((x->>'amount')::numeric) from entries where x->>'type'='Saída'),0),
 'course_received',coalesce((select sum((x->>'amount')::numeric) from entries where x->>'type'='Entrada' and x ? 'courseSaleId'),0),
 'methods',coalesce((select jsonb_agg(to_jsonb(m) order by method) from method_totals m),'[]'::jsonb)
 ) into result;
 result:=result||jsonb_build_object('net_services',(result->>'gross')::numeric-(result->>'discount')::numeric,'balance',(result->>'received')::numeric-(result->>'paid')::numeric);
 insert into pintart_private.relationship_daily_reports(report_date,source_version,summary,generated_by,automatic) values(d,v,result,case when automatic_run then null else auth.uid() end,automatic_run) returning id into new_id;
 return jsonb_build_object('id',new_id,'date',d,'source_version',v,'summary',result);
end $$;
create function pintart_private.relationship_daily_tick() returns integer
language plpgsql set search_path='' as $$
declare cfg pintart_private.relationship_daily_config%rowtype; lt timestamp:=now() at time zone 'America/Sao_Paulo'; d date; n integer:=0;
begin
 select * into strict cfg from pintart_private.relationship_daily_config where id=1;
 if not cfg.enabled then return 0;end if;
 -- Catch up yesterday if a job missed the configured time. Never backfill before activation.
 for d in select x::date from generate_series(greatest(cfg.start_on,lt::date-1)::timestamp,lt::date::timestamp,interval '1 day') x where x::date<lt::date or lt::time>=cfg.report_at loop
  if pintart_private.relationship_report(d,true) is not null then n:=n+1;end if;
 end loop;
 return n;
end $$;

create function pintart_private.relationship_customer(token text, action text,args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare s pintart_private.phone_portal_session%rowtype; rid uuid; rows jsonb;
begin
 if coalesce(token,'')!~'^[a-f0-9]{64}$' then return jsonb_build_object('session_expired',true);end if;
 select * into s from pintart_private.phone_portal_session where token_hash=sha256(convert_to(token,'UTF8')) for update;
 if not found or s.expires_at<=now() or s.last_used<=now()-interval '30 minutes' or not pintart_private.phone_portal_link_ok(s.client_id,s.user_id,s.revision,s.identity_hash) then return jsonb_build_object('session_expired',true);end if;
 update pintart_private.phone_portal_session set last_used=now() where token_hash=s.token_hash;
 if action='read' then
  rid:=(args->>'id')::uuid;
  update pintart_private.relationship_notices n set read_at=coalesce(n.read_at,now()) where n.id=rid and n.client_id=s.client_id and pintart_private.relationship_notice_valid(n);
 elsif action='read_all' then
  update pintart_private.relationship_notices n set read_at=coalesce(n.read_at,now()) where n.client_id=s.client_id and n.read_at is null and pintart_private.relationship_notice_valid(n);
 elsif action is distinct from 'list' then raise exception 'Operação inválida.' using errcode='22023';end if;
 select coalesce(jsonb_agg(x order by (x->>'created_at')::timestamptz desc),'[]'::jsonb) into rows
 from (select jsonb_build_object('id',n.id,'kind',n.kind,'created_at',n.created_at,'expires_at',n.expires_at,'read_at',n.read_at)||pintart_private.relationship_message(n) x
 from pintart_private.relationship_notices n where n.client_id=s.client_id and pintart_private.relationship_notice_valid(n)
 order by n.created_at desc limit 100) q;
 return jsonb_build_object('rows',rows,'unread',(select count(*) from pintart_private.relationship_notices n where n.client_id=s.client_id and n.read_at is null and pintart_private.relationship_notice_valid(n)));
end $$;

create function pintart_private.relationship_admin(action text,args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid(); notice_row pintart_private.relationship_notices%rowtype; client_row pintart_core.clients%rowtype; rows jsonb; rid uuid; d date; cfg pintart_private.relationship_daily_config%rowtype;
begin
 if uid is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Acesso administrativo com segundo fator obrigatório.' using errcode='42501';end if;
 if action='refresh' then perform pintart_private.relationship_refresh();action:='list';end if;
 if action='list' then
  select coalesce(jsonb_agg(x order by (x->>'created_at')::timestamptz desc),'[]'::jsonb) into rows
   from (select jsonb_build_object('id',n.id,'kind',n.kind,'label',c.name,'created_at',n.created_at,'expires_at',n.expires_at,'read_at',n.read_at,'manual_sent_at',n.manual_sent_at,'manual_dismissed_at',n.manual_dismissed_at,
    'active',pintart_private.relationship_notice_valid(n),'whatsapp_allowed',n.kind not in ('birthday','post_application','retention') and c.consent and coalesce(c.phone,'')~'^\+55[0-9]{10,11}$')||pintart_private.relationship_message(n) x
    from pintart_private.relationship_notices n join pintart_core.clients c on c.id=n.client_id where n.created_at>=now()-interval '90 days'
    order by (n.manual_sent_at is null and n.manual_dismissed_at is null and pintart_private.relationship_notice_valid(n)) desc,n.created_at desc limit 250) z;
  return jsonb_build_object('rows',rows);
 elsif action in ('preview','sent','dismiss') then
  rid:=(args->>'id')::uuid;select * into notice_row from pintart_private.relationship_notices where id=rid for update;
  if not found or notice_row.manual_sent_at is not null or notice_row.manual_dismissed_at is not null then raise exception 'Contato já tratado ou indisponível.' using errcode='22023';end if;
  if action='dismiss' then update pintart_private.relationship_notices set manual_dismissed_at=now(),manual_dismissed_by=uid where id=rid;return jsonb_build_object('ok',true);end if;
  if notice_row.kind in ('birthday','post_application','retention') then raise exception 'Use a fila de pós-venda para esse contato.' using errcode='22023';end if;
  select * into client_row from pintart_core.clients where id=notice_row.client_id;
  if not found or not client_row.consent or coalesce(client_row.phone,'')!~'^\+55[0-9]{10,11}$' or not pintart_private.relationship_notice_valid(notice_row) then raise exception 'Contato não autorizado, expirado ou substituído.' using errcode='22023';end if;
  if notice_row.kind in ('maintenance_7d','maintenance_due','maintenance_3d','payment_due') and ((now() at time zone 'America/Sao_Paulo')::time<coalesce((select (value #>> '{}')::time from pintart_core.document_properties where section='settings' and property='careStart'),'09:00'::time) or (now() at time zone 'America/Sao_Paulo')::time>=coalesce((select (value #>> '{}')::time from pintart_core.document_properties where section='settings' and property='careEnd'),'18:00'::time)) then raise exception 'Contato fora da janela de relacionamento.' using errcode='22023';end if;
  if action='preview' then return jsonb_build_object('phone',client_row.phone,'label',client_row.name)||pintart_private.relationship_message(notice_row);end if;
  if args->'confirmed' is distinct from 'true'::jsonb then raise exception 'Confirme somente após o envio manual.' using errcode='22023';end if;
  update pintart_private.relationship_notices set manual_sent_at=now(),manual_sent_by=uid where id=rid;return jsonb_build_object('ok',true);
 elsif action='daily_config' then
  if jsonb_typeof(args->'enabled') is distinct from 'boolean' or coalesce(args->>'time','')!~'^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'Configuração inválida.' using errcode='22023';end if;
  update pintart_private.relationship_daily_config set enabled=(args->>'enabled')::boolean,report_at=(args->>'time')::time,updated_at=now(),updated_by=uid where id=1;
  action:='daily_list';
 elsif action='daily_generate' then
  d:=(args->>'date')::date;perform pintart_private.relationship_report(d,false);action:='daily_list';
 end if;
 if action='daily_list' then
  select * into strict cfg from pintart_private.relationship_daily_config where id=1;
  select coalesce(jsonb_agg(to_jsonb(r) order by r.report_date desc,r.generated_at desc),'[]'::jsonb) into rows from (select * from pintart_private.relationship_daily_reports order by report_date desc,generated_at desc limit 60) r;
  return jsonb_build_object('enabled',cfg.enabled,'time',to_char(cfg.report_at,'HH24:MI'),'rows',rows);
 end if;
 raise exception 'Operação inválida.' using errcode='22023';
end $$;

revoke all on function pintart_private.relationship_rule(text),pintart_private.relationship_appointment_event(),pintart_private.relationship_notice_valid(pintart_private.relationship_notices),pintart_private.relationship_message(pintart_private.relationship_notices),pintart_private.relationship_refresh(),pintart_private.relationship_report(date,boolean),pintart_private.relationship_daily_tick(),pintart_private.relationship_customer(text,text,jsonb),pintart_private.relationship_admin(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function pintart_private.relationship_customer(text,text,jsonb) to anon;
grant execute on function pintart_private.relationship_admin(text,jsonb) to authenticated;
create function public.pintart_relationship_customer(token text,action text,args jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' return pintart_private.relationship_customer(token,action,args);
create function public.pintart_relationship_admin(action text,args jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' return pintart_private.relationship_admin(action,args);
revoke all on function public.pintart_relationship_customer(text,text,jsonb),public.pintart_relationship_admin(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.pintart_relationship_customer(text,text,jsonb) to anon;
grant execute on function public.pintart_relationship_admin(text,jsonb) to authenticated;

select cron.schedule('pintart-relationship-inbox','*/10 * * * *','select pintart_private.relationship_refresh();');
select cron.schedule('pintart-relationship-daily-report','*/10 * * * *','select pintart_private.relationship_daily_tick();');

CREATE OR REPLACE FUNCTION pintart_private.operational_backup()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare h pintart_private.state_head%rowtype; p jsonb; records jsonb; result jsonb; backup_version integer:=5;
begin
 if (select auth.uid()) is null or not (select pintart_private.is_admin())
    or (select auth.jwt()->>'aal') is distinct from 'aal2'
 then raise exception 'Backup exige acesso administrativo com segundo fator.' using errcode='42501';end if;
 select * into strict h from pintart_private.state_head where id=1;
 if not pintart_core.snapshot_integrity() or (select source_version from pintart_core.sync_cursor where id=1) is distinct from h.version
 then raise exception 'Inconsistência relacional. Backup não gerado.' using errcode='23514';end if;
 p:=pintart_core.reconstruct_state();
 -- Explicit allowlist: no Auth users, tokens, MFA factors, password hashes,
 -- administrative allowlist, internal archive or authentication settings.
 records:=jsonb_build_object(
  'audit',coalesce((select jsonb_agg(to_jsonb(t) order by t.version) from pintart_private.audit t),'[]'::jsonb),
  'automation_alerts',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.automation_alerts t),'[]'::jsonb),
  'cashback_requests',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.cashback_requests t),'[]'::jsonb),
  'customer_access',coalesce((select jsonb_agg(to_jsonb(t) order by t.client_id) from pintart_private.customer_access t),'[]'::jsonb),
  'customer_access_events',coalesce((select jsonb_agg(to_jsonb(t)||jsonb_build_object('id',t.id::text) order by t.id) from pintart_private.customer_access_events t),'[]'::jsonb),
  'financial_month_events',coalesce((select jsonb_agg(to_jsonb(t)||jsonb_build_object('id',t.id::text) order by t.id) from pintart_private.financial_month_events t),'[]'::jsonb),
  'portal_changes',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.portal_changes t),'[]'::jsonb),
  'portal_requests',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.portal_requests t),'[]'::jsonb),
  'portal_waitlist',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.portal_waitlist t),'[]'::jsonb),
  'receipts',coalesce((select jsonb_agg(to_jsonb(t)||jsonb_build_object('receipt_no',t.receipt_no::text) order by t.receipt_no) from pintart_private.receipts t),'[]'::jsonb),
  'phone_identities',coalesce((select jsonb_agg(to_jsonb(t) order by t.client_id) from pintart_private.phone_identities t),'[]'::jsonb),
  'recurring_moves',coalesce((select jsonb_agg(to_jsonb(t) order by t.applied_version,t.id) from pintart_private.recurring_moves t),'[]'::jsonb),
  'customer_details',coalesce((select jsonb_agg(to_jsonb(t) order by t.client_id) from pintart_private.customer_details t),'[]'::jsonb),
  'customer_balance_events',coalesce((select jsonb_agg(to_jsonb(t) order by t.created_at,t.id) from pintart_private.customer_balance_events t),'[]'::jsonb),
  'customer_inspiration_uploads',coalesce((select jsonb_agg((to_jsonb(t)-'photo')||jsonb_build_object('photo_base64',replace(encode(t.photo,'base64'),E'\n','')) order by t.id) from pintart_private.customer_inspiration_uploads t),'[]'::jsonb),
  'customer_inspiration_favorites',coalesce((select jsonb_agg(to_jsonb(t)||jsonb_build_object('id',jsonb_build_array(t.client_id,t.kind,t.source_id)::text) order by t.client_id,t.kind,t.source_id) from pintart_private.customer_inspiration_favorites t),'[]'::jsonb),
  'portal_acknowledgments',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.portal_acknowledgments t),'[]'::jsonb),
  'portal_product_events',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.portal_product_events t),'[]'::jsonb),
  'academy_courses',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_courses t),'[]'::jsonb),
  'academy_modules',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_modules t),'[]'::jsonb),
  'academy_lessons',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_lessons t),'[]'::jsonb),
  'academy_enrollments',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_enrollments t),'[]'::jsonb),
  'academy_progress',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_progress t),'[]'::jsonb),
  'academy_comments',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_comments t),'[]'::jsonb),
  'academy_materials',coalesce((select jsonb_agg((to_jsonb(t)-'pdf')||jsonb_build_object('pdf_base64',replace(encode(t.pdf,'base64'),E'\n','')) order by t.id) from pintart_private.academy_materials t),'[]'::jsonb),
  'academy_certificates',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_certificates t),'[]'::jsonb),
  'academy_sales',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_sales t),'[]'::jsonb),
  'academy_installments',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_installments t),'[]'::jsonb),
  'academy_payments',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_payments t),'[]'::jsonb),
  'academy_payment_adjustments',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_payment_adjustments t),'[]'::jsonb),
  'finance_evidence',coalesce((select jsonb_agg(pintart_private.finance_evidence_record(t,p) order by t.id) from pintart_private.finance_evidence t),'[]'::jsonb),
  'finance_export_events',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.finance_export_events t),'[]'::jsonb),
  'relationship_notices',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.relationship_notices t),'[]'::jsonb),
  'relationship_daily_reports',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.relationship_daily_reports t),'[]'::jsonb),
  'relationship_daily_config',(select jsonb_agg(to_jsonb(t)||jsonb_build_object('id',t.id::text)) from pintart_private.relationship_daily_config t)
 );
 -- Preserve compatibility for the currently deployed v4 UI while no v5
 -- records exist. Once new records exist, never silently omit them.
 if jsonb_array_length(records->'relationship_notices')>0 or jsonb_array_length(records->'relationship_daily_reports')>0 or exists(select 1 from pintart_private.relationship_daily_config where updated_by is not null) then
 backup_version:=10;
 else
 records:=records-'relationship_notices'-'relationship_daily_reports'-'relationship_daily_config';
 if jsonb_array_length(records->'finance_evidence')>0 or jsonb_array_length(records->'finance_export_events')>0 then
 backup_version:=9;
 else
 records:=records-'finance_evidence'-'finance_export_events';
 if jsonb_array_length(records->'academy_payment_adjustments')>0 then
 backup_version:=8;
 else
 records:=records-'academy_payment_adjustments';
 if jsonb_array_length(records->'academy_sales')>0 then
 backup_version:=7;
 else
 records:=records-'academy_sales'-'academy_installments'-'academy_payments';
 if jsonb_array_length(records->'academy_courses')>0 then
 backup_version:=6;
 else
 records:=records-'academy_courses'-'academy_modules'-'academy_lessons'-'academy_enrollments'-'academy_progress'-'academy_comments'-'academy_materials'-'academy_certificates';
 if jsonb_array_length(records->'portal_acknowledgments')=0 and jsonb_array_length(records->'portal_product_events')=0 then
   records:=records-'portal_acknowledgments'-'portal_product_events';
   backup_version:=4;
 end if;
 end if;
 end if;
 end if;
 end if;
 end if;
 result:=jsonb_build_object('source','cloud','scope','operational','schemaVersion',backup_version,'version',h.version,
  'capturedAt',statement_timestamp(),'payload',p,'records',records,
  'counts',(select jsonb_object_agg(k,jsonb_array_length(v)) from jsonb_each(records) e(k,v)));
 -- Keep an explicit size ceiling well below client-side encrypted-file limit.
 if octet_length(result::text)>60000000 then
   raise exception 'Cópia operacional muito grande. Solicite exportação administrativa do banco.' using errcode='54000';end if;
 return result;
end $function$;
