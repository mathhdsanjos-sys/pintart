-- Internal review queue; no automatic transmission of messages or payments.
create table pintart_private.automation_alerts (
  id uuid primary key default gen_random_uuid(),
  kind text not null check(kind in ('stock','appointment','maintenance','birthday','cashback')),
  subject_id text not null,
  due_on date not null,
  details jsonb not null default '{}'::jsonb check(jsonb_typeof(details)='object'),
  status text not null default 'open' check(status in ('open','done','dismissed','obsolete')),
  created_at timestamptz not null default now(),
  last_seen timestamptz not null default now(),
  resolved_at timestamptz,
  resolved_by uuid,
  unique(kind,subject_id,due_on)
);
alter table pintart_private.automation_alerts enable row level security;
revoke all on table pintart_private.automation_alerts from public,anon,authenticated;
create index automation_alert_open_idx on pintart_private.automation_alerts(due_on,kind) where status='open';

create function pintart_private.refresh_automation() returns integer
language plpgsql security invoker set search_path='' as $$
declare p jsonb; today date:=(now() at time zone 'America/Sao_Paulo')::date;
  run_at timestamptz; affected integer;
begin
  -- Serialize refreshes and keep reads consistent with the canonical state/projection.
  perform pg_advisory_xact_lock(hashtextextended('pintart_automation_refresh',0));
  select payload into strict p from public.pintart_state where id=1 for share;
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
revoke all on function pintart_private.refresh_automation() from public,anon,authenticated;

create function pintart_private.automation_dispatch(action text,args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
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
      where a.id=row_id and a.status='open';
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
end $$;
revoke all on function pintart_private.automation_dispatch(text,jsonb) from public,anon,authenticated;
grant execute on function pintart_private.automation_dispatch(text,jsonb) to authenticated;
create function public.pintart_automation(action text,args jsonb default '{}'::jsonb) returns jsonb
language sql security invoker set search_path='' as $$
  select pintart_private.automation_dispatch(action,args)
$$;
revoke all on function public.pintart_automation(text,jsonb) from public,anon,authenticated;
grant execute on function public.pintart_automation(text,jsonb) to authenticated;

-- At 09:00 local (UTC-03), with a manual refresh for changes during the day.
-- The job does not depend on web traffic or any third-party delivery API.
create extension if not exists pg_cron with schema pg_catalog;
select cron.schedule('pintart-daily-review','0 12 * * *','select pintart_private.refresh_automation();');
select pintart_private.refresh_automation();

-- Transactional fixtures: prove idempotency, isolation and queue resolution.
do $test$
declare p jsonb; v integer; aid uuid; future_day date:=(now() at time zone 'America/Sao_Paulo')::date+1; today date:=future_day-1;
  result jsonb; first_id uuid;
begin
  select payload,version into strict p,v from public.pintart_state where id=1;
  select user_id into strict aid from pintart_private.admins limit 1;
  begin
    p:=p||jsonb_build_object(
      'clients',(p->'clients')||jsonb_build_array(jsonb_build_object('id','auto_fixture_client','name','Fixture','email','auto-fixture@example.invalid','cashback',10,'noshow',0,'consent',true,'last',(today-21),'birth',today)),
      'stock',(p->'stock')||'[{"id":"auto_fixture_stock","name":"Fixture","pack":10,"cost":20,"sealed":0,"open":2,"usage":1,"min":1}]'::jsonb,
      'services',(p->'services')||'[{"id":"auto_fixture_service","name":"Fixture","price":50,"duration":60,"active":true,"maintenance":21}]'::jsonb,
      'appointments',(p->'appointments')||jsonb_build_array(jsonb_build_object('id','auto_fixture_appt','client','auto_fixture_client','service','auto_fixture_service','date',future_day,'time','09:00','duration',60,'price',50,'status','Confirmado','extras',0)),
      'settings',(p->'settings')||'{"weekly":9,"stockVisits":10,"stockWeeks":2,"loyalty":true}'::jsonb,
      'rules','[{"id":"r1","on":true},{"id":"r2","on":true},{"id":"r3","on":true}]'::jsonb
    );
    perform set_config('request.jwt.claims',jsonb_build_object('sub',aid,'role','authenticated','aal','aal2')::text,true);
    update public.pintart_state set payload=p,version=v+1 where id=1;
    set constraints all immediate;
    if pintart_private.refresh_automation()<4 then raise exception 'Fixture: missing generated alerts'; end if;
    perform pintart_private.refresh_automation();
    if (select count(*) from pintart_private.automation_alerts where subject_id in ('auto_fixture_stock','auto_fixture_client','auto_fixture_appt'))<>4 then raise exception 'Fixture: duplicate or missing tasks'; end if;
    select id into strict first_id from pintart_private.automation_alerts where subject_id='auto_fixture_stock';
    execute 'set local role authenticated';
    perform set_config('request.jwt.claims',jsonb_build_object('sub',gen_random_uuid(),'role','authenticated','aal','aal2')::text,true);
    begin
      perform public.pintart_automation('list','{}');
      raise exception 'Fixture: non-admin accessed queue';
    exception when insufficient_privilege then null; end;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',aid,'role','authenticated','aal','aal1')::text,true);
    begin
      perform public.pintart_automation('list','{}');
      raise exception 'Fixture: AAL1 accessed queue';
    exception when insufficient_privilege then null; end;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',aid,'role','authenticated','aal','aal2')::text,true);
    result:=public.pintart_automation('done',jsonb_build_object('id',first_id));
    execute 'reset role';
    perform pintart_private.refresh_automation();
    if (select status from pintart_private.automation_alerts where id=first_id)<>'done' then raise exception 'Fixture: resolved task reopened'; end if;
    raise exception using errcode='P7777',message='rollback automation fixtures';
  exception when sqlstate 'P7777' then null; end;
  if (select version from public.pintart_state where id=1)<>v or exists(select 1 from pintart_private.automation_alerts where subject_id like 'auto_fixture_%') then
    raise exception 'Fixture rollback failed';
  end if;
end $test$;
