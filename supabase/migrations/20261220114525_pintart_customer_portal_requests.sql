-- Stage 6: invitation-only customer portal on the private relational projection.
-- Requests are not reservations. Only an authenticated administrator can approve
-- and atomically create an appointment via the existing canonical write path.
create table pintart_private.portal_requests (
  id uuid primary key default gen_random_uuid(),
  owner_uid uuid not null,
  client_id text not null,
  service_id text not null,
  service_name text not null,
  appointment_date date not null,
  start_time time not null,
  duration_minutes integer not null check (duration_minutes between 5 and 1440),
  price numeric not null check (price >= 0),
  status text not null default 'Solicitado' check(status in ('Solicitado','Aprovado','Recusado','Cancelado')),
  appointment_id text unique,
  created_at timestamptz not null default now(),
  decided_at timestamptz,
  decided_by uuid,
  check ((status='Aprovado') = (appointment_id is not null))
);
alter table pintart_private.portal_requests enable row level security;
revoke all on table pintart_private.portal_requests from public, anon, authenticated;
create index portal_requests_owner_idx on pintart_private.portal_requests(owner_uid, created_at desc);
create index portal_requests_pending_idx on pintart_private.portal_requests(appointment_date, start_time) where status='Solicitado';
create unique index portal_requests_unique_pending_idx on pintart_private.portal_requests(owner_uid, appointment_date, start_time) where status='Solicitado';

-- Existing confirmed email is the invitation linkage. Never trust user_metadata,
-- an email supplied in RPC args, or a client ID supplied by the visitor.
create function pintart_private.portal_identity() returns text
language sql stable security definer set search_path='' as $$
  select c.id from auth.users u join pintart_core.clients c on c.email=lower(trim(u.email))
  where u.id=(select auth.uid()) and u.email_confirmed_at is not null
    and (u.banned_until is null or u.banned_until < now())
    and not exists(select 1 from pintart_private.admins a where a.user_id=u.id)
    and ((select auth.jwt()->>'aal')='aal2' or not exists(
      select 1 from auth.mfa_factors f where f.user_id=u.id and f.status='verified'))
$$;
revoke all on function pintart_private.portal_identity() from public, anon, authenticated;

-- Quote is recalculated using relational services/revisions and the remaining
-- settings/custom-duration attributes of the current canonical document.
create function pintart_private.portal_quote(p jsonb, cid text, sid text, d date) returns jsonb
language plpgsql stable set search_path='' as $$
declare s pintart_core.services%rowtype; c pintart_core.clients%rowtype;
  today date := (now() at time zone 'America/Sao_Paulo')::date;
  cfg jsonb := p->'settings'; custom_duration text; dur integer; price numeric;
  days_text text; wd text; months integer;
begin
  if coalesce(cfg->>'publicOpen','false') <> 'true' then raise exception 'A agenda online está fechada.' using errcode='22023'; end if;
  if d is null or d<today then raise exception 'Escolha uma data atual ou futura.' using errcode='22023'; end if;
  months := coalesce((cfg->>'months')::integer,3);
  if months not between 1 and 24 or d> (today + make_interval(months=>months))::date then
    raise exception 'Data fora da janela de agendamento.' using errcode='22023';
  end if;
  days_text := translate(lower(coalesce(cfg->>'days','segunda, quarta e quinta')), 'áàãâéêíóôõúç','aaaaeeiooouc');
  wd := (array['domingo','segunda','terca','quarta','quinta','sexta','sabado'])[extract(dow from d)::integer+1];
  -- Deliberately fail closed for unstructured/ambiguous schedules (e.g. ranges).
  days_text := regexp_replace(days_text,'-feira','','g');
  days_text := regexp_replace(days_text,'\s+e\s+',',','g');
  if days_text !~ '^\s*(domingo|segunda|terca|quarta|quinta|sexta|sabado)(\s*,\s*(domingo|segunda|terca|quarta|quinta|sexta|sabado))*\s*$'
    or not exists(select 1 from unnest(string_to_array(days_text,',')) x where trim(x)=wd)
    then raise exception 'Este dia não está liberado para agendamento online.' using errcode='22023'; end if;
  select * into s from pintart_core.services where id=sid and active;
  select * into c from pintart_core.clients where id=cid;
  if s.id is null or c.id is null then raise exception 'Serviço ou cadastro indisponível.' using errcode='22023'; end if;
  if s.maximum_days>0 and c.last_visit is not null and d>c.last_visit+s.maximum_days then
    raise exception 'Prazo de manutenção excedido. Consulte o estúdio.' using errcode='22023';
  end if;
  if c.no_show_count>=coalesce((cfg->>'maxNoShow')::integer,3) and cfg->>'noShowAction'='Bloquear' then
    raise exception 'Agendamento online indisponível. Consulte o estúdio.' using errcode='22023';
  end if;
  select j->'custom'->>sid into custom_duration from jsonb_array_elements(p->'clients') x(j) where j->>'id'=cid;
  dur:=coalesce(custom_duration::integer,s.duration_minutes);
  if dur not between 5 and 1440 then raise exception 'Duração inválida.' using errcode='22023'; end if;
  select r.price into price from pintart_core.price_revisions r where r.service_id=sid and r.effective_date<=d order by r.effective_date desc limit 1;
  return jsonb_build_object('duration',dur,'price',coalesce(price,s.base_price),'name',s.name);
end $$;
revoke all on function pintart_private.portal_quote(jsonb,text,text,date) from public, anon, authenticated;

create function pintart_private.portal_slot_available(p jsonb,d date,t time,dur integer) returns boolean
language sql stable set search_path='' as $$
  select t is not null
    and d+t > now() at time zone 'America/Sao_Paulo'
    and t >= coalesce(p#>>'{settings,start}','09:00')::time
    and d+t+dur*interval '1 minute' <= d+coalesce(p#>>'{settings,end}','18:00')::time
    and mod(extract(epoch from (t-coalesce(p#>>'{settings,start}','09:00')::time))::numeric,1800)=0
    and not exists(select 1 from pintart_core.appointments a
      where a.status in ('Pendente','Confirmado','Concluído')
      and a.slot && tsrange(d+t,d+t+dur*interval '1 minute','[)'));
$$;
revoke all on function pintart_private.portal_slot_available(jsonb,date,time,integer) from public, anon, authenticated;

create function pintart_private.portal_dispatch(action text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare uid uuid := (select auth.uid()); cid text; p jsonb; v integer; d date; t time; sid text;
  quote jsonb; duration integer; price numeric; req pintart_private.portal_requests%rowtype; result jsonb;
  appt_id text; admin_action boolean := action in ('admin_list','admin_decide');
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
    select payload,version into strict p,v from public.pintart_state where id=1 for update;
  else
    select payload,version into strict p,v from public.pintart_state where id=1 for share;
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
    -- Manual review for customers requiring signal; never silently mark it paid.
    if p#>>'{settings,noShowAction}'='Exigir sinal' and exists(select 1 from pintart_core.clients c where c.id=req.client_id and c.no_show_count>=coalesce((p#>>'{settings,maxNoShow}')::integer,3)) then
      raise exception 'Cliente exige sinal. Trate a reserva manualmente antes de confirmar.' using errcode='22023';
    end if;
    appt_id:=gen_random_uuid()::text;
    p:=jsonb_set(p,'{appointments}',(p->'appointments')||jsonb_build_array(jsonb_build_object(
      'id',appt_id,'client',req.client_id,'service',req.service_id,'date',req.appointment_date,
      'time',to_char(req.start_time,'HH24:MI'),'duration',duration,'price',price,'status','Confirmado',
      'extras',0,'notes','Solicitação do portal','inspiration','')));
    update public.pintart_state set payload=p,version=v+1 where id=1 and version=v;
    if not found then raise exception 'Painel desatualizado.' using errcode='40001'; end if;
    update pintart_private.portal_requests set status='Aprovado',appointment_id=appt_id,decided_at=now(),decided_by=uid where id=req.id;
    return jsonb_build_object('status','Aprovado','appointment_id',appt_id);
  end if;
  raise exception 'Operação inválida.' using errcode='22023';
end $$;
revoke all on function pintart_private.portal_dispatch(text,jsonb) from public, anon, authenticated;
grant execute on function pintart_private.portal_dispatch(text,jsonb) to authenticated;
-- Only the non-privileged wrapper is exposed to PostgREST; the implementation
-- lives in the non-exposed private schema and explicitly checks signed identity.
create function public.pintart_portal(action text, args jsonb default '{}'::jsonb) returns jsonb
language sql security invoker set search_path='' as $$
  select pintart_private.portal_dispatch(action,args)
$$;
revoke all on function public.pintart_portal(text,jsonb) from public, anon, authenticated;
grant execute on function public.pintart_portal(text,jsonb) to authenticated;

-- Smoke test in a subtransaction: never retain fake accounts or operational data.
do $test$
declare p jsonb; v integer; admin_id uuid; c1 uuid:=gen_random_uuid(); c2 uuid:=gen_random_uuid();
  future_day date:=(now() at time zone 'America/Sao_Paulo')::date+1; r1 jsonb; r2 jsonb; q jsonb; res jsonb;
begin
  select payload,version into strict p,v from public.pintart_state where id=1;
  select user_id into strict admin_id from pintart_private.admins limit 1;
  begin
    insert into auth.users(id,email,email_confirmed_at,role,aud) values
      (c1,'pintart-portal-fixture1@example.invalid',now(),'authenticated','authenticated'),
      (c2,'pintart-portal-fixture2@example.invalid',now(),'authenticated','authenticated');
    p:=p||jsonb_build_object('clients',(p->'clients')||jsonb_build_array(
      jsonb_build_object('id','portal_fixture1','name','Fixture 1','email','pintart-portal-fixture1@example.invalid','cashback',0,'noshow',0,'consent',false),
      jsonb_build_object('id','portal_fixture2','name','Fixture 2','email','pintart-portal-fixture2@example.invalid','cashback',0,'noshow',0,'consent',false)),
      'services',(p->'services')||'[{"id":"portal_fixture_service","name":"Fixture","price":50,"duration":60,"active":true}]'::jsonb,
      'settings',(p->'settings')||'{"publicOpen":true,"days":"domingo, segunda, terça, quarta, quinta, sexta e sábado","months":3,"start":"09:00","end":"18:00"}'::jsonb);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
    update public.pintart_state set payload=p,version=v+1 where id=1;
    set constraints all immediate;
    -- Test as the Data API role, not postgres.
    execute 'set local role authenticated';
    perform set_config('request.jwt.claims',jsonb_build_object('sub',c1,'role','authenticated','aal','aal1')::text,true);
    if (select count(*) from public.pintart_state)<>0 then raise exception 'Fixture: leaked admin state'; end if;
    q:=public.pintart_portal('slots',jsonb_build_object('service_id','portal_fixture_service','date',future_day));
    if not ((q->'slots') ? '09:00') or (q->>'price')::numeric<>50 then raise exception 'Fixture: slot quote missing'; end if;
    r1:=public.pintart_portal('request',jsonb_build_object('service_id','portal_fixture_service','date',future_day,'time','09:00','price',50,'duration',60));
    begin
      perform public.pintart_portal('admin_list','{}');
      raise exception 'Fixture: customer accessed admin list';
    exception when insufficient_privilege then null; end;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',c2,'role','authenticated','aal','aal1')::text,true);
    if jsonb_array_length(public.pintart_portal('mine','{}')->'requests')<>0 then raise exception 'Fixture: other customer request visible'; end if;
    begin
      perform public.pintart_portal('cancel',jsonb_build_object('id',r1->>'id'));
      raise exception 'Fixture: other customer cancelled';
    exception when invalid_parameter_value then null; end;
    r2:=public.pintart_portal('request',jsonb_build_object('service_id','portal_fixture_service','date',future_day,'time','09:00','price',50,'duration',60));
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal1')::text,true);
    begin
      perform public.pintart_portal('admin_list','{}');
      raise exception 'Fixture: admin AAL1 accessed portal requests';
    exception when insufficient_privilege then null; end;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
    res:=public.pintart_portal('admin_decide',jsonb_build_object('id',r1->>'id','decision','approve','version',v+1));
    if res->>'status'<>'Aprovado' then raise exception 'Fixture: approval failed'; end if;
    begin
      perform public.pintart_portal('admin_decide',jsonb_build_object('id',r2->>'id','decision','approve','version',v+2));
      raise exception 'Fixture: overlapping booking accepted';
    exception when invalid_parameter_value then null; end;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',c1,'role','authenticated','aal','aal1')::text,true);
    if jsonb_array_length(public.pintart_portal('mine','{}')->'appointments')<>1 then raise exception 'Fixture: approved booking missing'; end if;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',c2,'role','authenticated','aal','aal1')::text,true);
    if jsonb_array_length(public.pintart_portal('mine','{}')->'appointments')<>0 then raise exception 'Fixture: other appointment visible'; end if;
    q:=public.pintart_portal('slots',jsonb_build_object('service_id','portal_fixture_service','date',future_day));
    if ((q->'slots') ? '09:00') or ((q->'slots') ? '09:30') then raise exception 'Fixture: occupied time offered'; end if;
    execute 'reset role';
    if not exists(select 1 from pintart_core.appointments a where a.id=res->>'appointment_id' and a.client_id='portal_fixture1') then raise exception 'Fixture: projection not updated'; end if;
    raise exception using errcode='P7777',message='rollback portal fixture only';
  exception when sqlstate 'P7777' then null; end;
  if (select version from public.pintart_state where id=1)<>v or exists(select 1 from auth.users where id in (c1,c2)) or exists(select 1 from pintart_private.portal_requests where owner_uid in (c1,c2)) then
    raise exception 'Fixture rollback failed';
  end if;
end $test$;
