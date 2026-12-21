-- Daily working hours are explicit only after the owner saves the weekly form.
-- Legacy settings remain the fallback, with no mutation of existing reservations.
create or replace function pintart_private.working_hours(cfg jsonb,d date) returns jsonb
language plpgsql immutable set search_path='' as $$
declare h jsonb; days_text text; wd text;
begin
 if d is null then return null;end if;
 if cfg ? 'weeklyHours' then
  h:=cfg->'weeklyHours'->(extract(dow from d)::integer::text);
  if h->'enabled'='true'::jsonb then return jsonb_build_object('start',h->>'start','end',h->>'end');end if;
  return null;
 end if;
 days_text:=translate(lower(coalesce(cfg->>'days','segunda, quarta e quinta')), 'áàãâéêíóôõúç','aaaaeeiooouc');
 days_text:=regexp_replace(regexp_replace(days_text,'-feira','','g'),'\s+e\s+',',','g');
 wd:=(array['domingo','segunda','terca','quarta','quinta','sexta','sabado'])[extract(dow from d)::integer+1];
 if days_text !~ '^\s*(domingo|segunda|terca|quarta|quinta|sexta|sabado)(\s*,\s*(domingo|segunda|terca|quarta|quinta|sexta|sabado))*\s*$'
   or not exists(select 1 from unnest(string_to_array(days_text,',')) x where trim(x)=wd) then return null;end if;
 return jsonb_build_object('start',coalesce(cfg->>'start','09:00'),'end',coalesce(cfg->>'end','18:00'));
end $$;
create or replace function pintart_private.day_start(p jsonb,d date) returns time
language sql immutable set search_path='' as $$select (pintart_private.working_hours(p->'settings',d)->>'start')::time$$;
create or replace function pintart_private.day_end(p jsonb,d date) returns time
language sql immutable set search_path='' as $$select (pintart_private.working_hours(p->'settings',d)->>'end')::time$$;
create or replace function pintart_private.slot_is_blocked(p jsonb,d date,t time,dur integer) returns boolean
language sql immutable set search_path='' as $$
 select exists(select 1 from jsonb_array_elements(coalesce(p#>'{settings,agendaBlocks}','[]'::jsonb)) b
 where b->>'date'=d::text and d+(b->>'start')::time<d+t+dur*interval '1 minute' and d+(b->>'end')::time>d+t)
$$;
create or replace function pintart_private.day_capacity(p jsonb,d date) returns numeric
language sql immutable set search_path='' as $$
 select greatest(0,coalesce(extract(epoch from pintart_private.day_end(p,d)-pintart_private.day_start(p,d))/60,0)-
 coalesce((select sum(greatest(0,extract(epoch from least(pintart_private.day_end(p,d),(b->>'end')::time)-greatest(pintart_private.day_start(p,d),(b->>'start')::time))/60))
 from jsonb_array_elements(coalesce(p#>'{settings,agendaBlocks}','[]'::jsonb)) b where b->>'date'=d::text),0))
$$;

create or replace function pintart_private.validate_schedule_extensions(p jsonb,prior jsonb) returns void
language plpgsql set search_path='' as $$
declare cfg jsonb:=p->'settings'; wh jsonb:=cfg->'weeklyHours'; b jsonb; h jsonb; a jsonb; ix integer; old_a jsonb; start_at time; end_at time;
begin
 if cfg ? 'weeklyHours' then
  if jsonb_typeof(wh) is distinct from 'object' or (select count(*) from jsonb_object_keys(wh))<>7 then raise exception 'Configure os sete dias da semana.' using errcode='23514';end if;
  for ix in 0..6 loop
   h:=wh->(ix::text);
   if jsonb_typeof(h) is distinct from 'object' or jsonb_typeof(h->'enabled') is distinct from 'boolean'
    or coalesce(h->>'start','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or coalesce(h->>'end','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
    or h->>'start'>=h->>'end' then raise exception 'Horário semanal inválido.' using errcode='23514';end if;
  end loop;
  -- Only enforce new/moved reservations; changing opening hours preserves
  -- already reserved visits and their audit/history.
  for a in select value from jsonb_array_elements(p->'appointments') where value->>'status' in ('Pendente','Confirmado') loop
   select value into old_a from jsonb_array_elements(prior->'appointments') where value->>'id'=a->>'id';
   if old_a is not null and old_a->>'status' in ('Pendente','Confirmado') and (a->>'date',a->>'time',a->>'duration') is not distinct from (old_a->>'date',old_a->>'time',old_a->>'duration') then continue;end if;
   start_at:=pintart_private.day_start(p,(a->>'date')::date);end_at:=pintart_private.day_end(p,(a->>'date')::date);
   if start_at is null or (a->>'time')::time<start_at or (a->>'date')::date+(a->>'time')::time+(a->>'duration')::int*interval '1 minute'>(a->>'date')::date+end_at then
    raise exception 'Agendamento fora do horário personalizado do dia.' using errcode='23514';end if;
  end loop;
 end if;
 if cfg ? 'agendaBlocks' and (jsonb_typeof(cfg->'agendaBlocks') is distinct from 'array' or jsonb_array_length(cfg->'agendaBlocks')>3000) then raise exception 'Bloqueios pessoais inválidos.' using errcode='23514';end if;
 for b in select value from jsonb_array_elements(coalesce(cfg->'agendaBlocks','[]'::jsonb)) loop
  if jsonb_typeof(b) is distinct from 'object' or coalesce(b->>'id','') !~ '^[a-zA-Z0-9_-]{1,128}$' or not coalesce(pintart_private.valid_date(b->>'date'),false)
   or length(trim(coalesce(b->>'title',''))) not between 1 and 150 or length(coalesce(b->>'notes',''))>500
   or coalesce(b->>'start','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or coalesce(b->>'end','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or b->>'start'>=b->>'end' then raise exception 'Compromisso pessoal inválido.' using errcode='23514';end if;
 end loop;
 if exists(select 1 from jsonb_array_elements(coalesce(cfg->'agendaBlocks','[]'::jsonb)) x group by x->>'id' having count(*)>1) then raise exception 'Bloqueio duplicado.' using errcode='23514';end if;
 if exists(select 1 from jsonb_array_elements(coalesce(cfg->'agendaBlocks','[]'::jsonb)) b join jsonb_array_elements(coalesce(cfg->'agendaBlocks','[]'::jsonb)) c
  on b->>'id'<c->>'id' and b->>'date'=c->>'date' and b->>'start'<c->>'end' and b->>'end'>c->>'start') then raise exception 'Conflito entre bloqueios pessoais.' using errcode='23514';end if;
 if exists(select 1 from jsonb_array_elements(p->'appointments') a where a->>'status' in ('Pendente','Confirmado','Concluído')
  and pintart_private.slot_is_blocked(p,(a->>'date')::date,(a->>'time')::time,(a->>'duration')::int)) then raise exception 'Compromisso pessoal conflita com atendimento reservado.' using errcode='23514';end if;
end $$;

-- Amounts have exact cent precision: a mixed ledger entry is still one record.
create or replace function pintart_private.validate_payment_breakdown(r jsonb) returns void
language plpgsql immutable set search_path='' as $$
declare row jsonb; n numeric;
begin
 if r->>'method'<>'Misto' then
  if r ? 'payments' then raise exception 'Detalhe de pagamento exige forma Misto.' using errcode='23514';end if;
  return;
 end if;
 if jsonb_typeof(r->'payments') is distinct from 'array' or jsonb_array_length(r->'payments') not between 2 and 4
  or jsonb_typeof(r->'amount') is distinct from 'number' then raise exception 'Pagamento misto exige de duas a quatro formas.' using errcode='23514';end if;
 n:=(r->>'amount')::numeric;
 if n<=0 or n<>round(n,2) then raise exception 'Valor total inválido.' using errcode='23514';end if;
 for row in select value from jsonb_array_elements(r->'payments') loop
  if jsonb_typeof(row) is distinct from 'object' or coalesce(row->>'method','') not in ('Pix','Cartão','Dinheiro','Transferência') or jsonb_typeof(row->'amount') is distinct from 'number'
  then raise exception 'Parcela de pagamento inválida.' using errcode='23514';end if;
  if (row->>'amount')::numeric<=0 or (row->>'amount')::numeric<>round((row->>'amount')::numeric,2) then raise exception 'Valores positivos em centavos são obrigatórios.' using errcode='23514';end if;
 end loop;
 if (select count(distinct x->>'method') from jsonb_array_elements(r->'payments') x)<>jsonb_array_length(r->'payments')
  or (select sum((x->>'amount')::numeric) from jsonb_array_elements(r->'payments') x)<>n then raise exception 'Soma das formas deve ser igual ao valor total, sem repetir formas.' using errcode='23514';end if;
end $$;
create or replace function pintart_private.validate_fixed_finance(p jsonb,prior jsonb) returns void
language plpgsql set search_path='' as $$
declare templates jsonb:=coalesce(p#>'{settings,fixedExpenses}','[]'::jsonb); f jsonb; r jsonb; prev jsonb; m date; due date; today date:=(now() at time zone 'America/Sao_Paulo')::date;
begin
 if jsonb_typeof(templates) is distinct from 'array' or jsonb_array_length(templates)>500 then raise exception 'Despesas fixas inválidas.' using errcode='23514';end if;
 for f in select value from jsonb_array_elements(templates) loop
  if jsonb_typeof(f) is distinct from 'object' or coalesce(f->>'id','') !~ '^[a-zA-Z0-9_-]{1,128}$'
   or length(trim(coalesce(f->>'name',''))) not between 1 and 150 or length(trim(coalesce(f->>'cat',''))) not between 1 and 150
   or coalesce(f->>'startMonth','') !~ '^[0-9]{4}-(0[1-9]|1[0-2])$' or not coalesce(pintart_private.valid_date((f->>'startMonth')||'-01'),false)
   or jsonb_typeof(f->'dueDay') is distinct from 'number' or jsonb_typeof(f->'reminderDays') is distinct from 'number'
   or jsonb_typeof(f->'active') is distinct from 'boolean' or jsonb_typeof(f->'amount') is distinct from 'number'
   or coalesce(f->>'method','') not in ('Pix','Cartão','Dinheiro','Transferência','Misto')
  then raise exception 'Cadastro de despesa fixa inválido.' using errcode='23514';end if;
  if (f->>'dueDay')::numeric not between 1 and 31 or mod((f->>'dueDay')::numeric,1)<>0
   or (f->>'reminderDays')::numeric not between 0 and 31 or mod((f->>'reminderDays')::numeric,1)<>0
   or (f->>'amount')::numeric<=0 or (f->>'amount')::numeric<>round((f->>'amount')::numeric,2) then raise exception 'Vencimento, lembrete ou valor inválido.' using errcode='23514';end if;
  perform pintart_private.validate_payment_breakdown(f);
 end loop;
 if exists(select 1 from jsonb_array_elements(templates) f group by f->>'id' having count(*)>1) then raise exception 'Despesa fixa duplicada.' using errcode='23514';end if;
 for r in select value from jsonb_array_elements(p->'ledger') loop
  if r->>'method'='Misto' and r ?| array['appointmentId','purchaseId','pixAdvanceFor','pixRefundFor','financeAdjustment','relatedEntryId'] then raise exception 'Pagamento misto permitido em lançamentos manuais, não em operações vinculadas.' using errcode='23514';end if;
  perform pintart_private.validate_payment_breakdown(r);
  if r ? 'expenseClientId' then
   if r->>'type'<>'Saída' or coalesce(r->>'expenseClientId','')='' or not exists(select 1 from jsonb_array_elements(p->'clients') c where c->>'id'=r->>'expenseClientId') then raise exception 'Cliente vinculada à despesa inválida.' using errcode='23514';end if;
  end if;
  if r ?| array['fixedExpenseId','fixedMonth','dueDate'] then
   if coalesce(r->>'fixedExpenseId','') !~ '^[a-zA-Z0-9_-]{1,128}$' or coalesce(r->>'fixedMonth','') !~ '^[0-9]{4}-(0[1-9]|1[0-2])$'
    or not coalesce(pintart_private.valid_date(r->>'dueDate'),false) or left(r->>'dueDate',7)<>r->>'fixedMonth'
    or r->>'type'<>'Saída' or r->>'costCenter' is distinct from 'Despesas fixas' or r->>'status' not in ('A pagar','Pago')
    or r ?| array['appointmentId','purchaseId','pixAdvanceFor','pixRefundFor','financeAdjustment','relatedEntryId','clientId','expenseClientId']
    or (r->>'amount')::numeric<=0 or (r->>'amount')::numeric<>round((r->>'amount')::numeric,2)
    or (r->>'status'='A pagar' and r->>'date'<>r->>'dueDate') or (r->>'status'='Pago' and (r->>'date')::date>today)
   then raise exception 'Lançamento de despesa fixa inválido.' using errcode='23514';end if;
   select value into prev from jsonb_array_elements(prior->'ledger') where value->>'id'=r->>'id';
   if prev is not null then
    if (prev->>'fixedExpenseId',prev->>'fixedMonth',prev->>'dueDate') is distinct from (r->>'fixedExpenseId',r->>'fixedMonth',r->>'dueDate') then raise exception 'Competência e vencimento do lançamento são preservados.' using errcode='23514';end if;
   else
    select value into f from jsonb_array_elements(templates) where value->>'id'=r->>'fixedExpenseId';
    if f is null or f->'active' is distinct from 'true'::jsonb or f->>'startMonth'>r->>'fixedMonth' then raise exception 'Despesa fixa indisponível para esta competência.' using errcode='23514';end if;
    m:=((r->>'fixedMonth')||'-01')::date;
    due:=least(m+((f->>'dueDay')::integer-1),(m+interval '1 month - 1 day')::date);
    if due::text<>r->>'dueDate' then raise exception 'Vencimento incompatível com o cadastro.' using errcode='23514';end if;
   end if;
  end if;
 end loop;
 if exists(select 1 from jsonb_array_elements(p->'ledger') r where r ? 'fixedExpenseId' group by r->>'fixedExpenseId',r->>'fixedMonth' having count(*)>1) then raise exception 'Esta despesa já foi lançada no mês.' using errcode='23514';end if;
 if exists(select 1 from jsonb_array_elements(prior->'ledger') old where old ? 'fixedExpenseId' and not exists(select 1 from jsonb_array_elements(p->'ledger') n where n->>'id'=old->>'id' and n->>'fixedExpenseId'=old->>'fixedExpenseId' and n->>'fixedMonth'=old->>'fixedMonth' and n->>'dueDate'=old->>'dueDate')) then raise exception 'Não exclua o histórico de despesas fixas.' using errcode='23514';end if;
end $$;
revoke all on function pintart_private.working_hours(jsonb,date),pintart_private.day_start(jsonb,date),pintart_private.day_end(jsonb,date),pintart_private.slot_is_blocked(jsonb,date,time,integer),pintart_private.day_capacity(jsonb,date),pintart_private.validate_schedule_extensions(jsonb,jsonb),pintart_private.validate_payment_breakdown(jsonb),pintart_private.validate_fixed_finance(jsonb,jsonb) from public,anon,authenticated,service_role;

-- The existing relational payment column remains canonical; split details are
-- preserved by the existing private sidecar metadata and versioned snapshot.
alter table pintart_core.ledger_entries drop constraint ledger_entries_payment_method_check;
alter table pintart_core.ledger_entries add constraint ledger_entries_payment_method_check check (payment_method in ('Pix','Cartão','Dinheiro','Transferência','Cashback','Misto'));

CREATE OR REPLACE FUNCTION pintart_private.portal_slot_available(p jsonb, d date, t time without time zone, dur integer)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select t is not null
    and d+t > now() at time zone 'America/Sao_Paulo'
    and t >= pintart_private.day_start(p,d)
    and d+t+dur*interval '1 minute' <= d+pintart_private.day_end(p,d)
    and mod(extract(epoch from (t-pintart_private.day_start(p,d)))::numeric,1800)=0
    and not pintart_private.slot_is_blocked(p,d,t,dur)
    and not exists(select 1 from pintart_core.appointments a
      where a.status in ('Pendente','Confirmado','Concluído')
      and a.slot && tsrange(d+t,d+t+dur*interval '1 minute','[)'));
$function$;

CREATE OR REPLACE FUNCTION pintart_private.portal_change_slot(p jsonb, aid text, d date, t time without time zone, dur integer)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select t is not null and d+t > now() at time zone 'America/Sao_Paulo'
    and t>=pintart_private.day_start(p,d)
    and d+t+dur*interval '1 minute'<=d+pintart_private.day_end(p,d)
    and mod(extract(epoch from (t-pintart_private.day_start(p,d)))::numeric,1800)=0
    and not pintart_private.slot_is_blocked(p,d,t,dur)
    and not exists(select 1 from pintart_core.appointments a where a.id<>aid
      and a.status in ('Pendente','Confirmado','Concluído') and a.slot && tsrange(d+t,d+t+dur*interval '1 minute','[)'))
$function$;

CREATE OR REPLACE FUNCTION pintart_private.portal_dispatch(action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
      'recurring',pintart_private.client_recurring(cid,(now() at time zone 'America/Sao_Paulo')::date+1),
      'priority_enabled',coalesce(p#>'{settings,portalPriority}'='true'::jsonb,false),
      'release_days',pintart_private.priority_release_days(p),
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
         from pintart_private.portal_requests r where r.client_id=cid order by r.created_at desc limit 100) q),'[]'::jsonb));
  elsif action in ('slots','request') then
    sid:=args->>'service_id'; d:=(args->>'date')::date;
    quote:=pintart_private.portal_quote(p,cid,sid,d);
    duration:=(quote->>'duration')::integer; price:=(quote->>'price')::numeric;
    if action='slots' then
      if not pintart_private.priority_allows_new(p,cid,d) then
        return quote||jsonb_build_object('slots','[]'::jsonb,'priority_limited',true,'release_date',d-pintart_private.priority_release_days(p));
      end if;
      select coalesce(jsonb_agg(to_char(x,'HH24:MI') order by x),'[]'::jsonb) into result
      from generate_series(d+pintart_private.day_start(p,d),
        d+pintart_private.day_end(p,d)-duration*interval '1 minute',interval '30 minutes') x
      where pintart_private.portal_slot_available(p,d,x::time,duration);
      return quote||jsonb_build_object('slots',result);
    end if;
    if coalesce(args->>'time','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'Horário inválido.' using errcode='22023'; end if;
    t:=(args->>'time')::time;
    -- Honor an already issued offer if the preference rules were edited later.
    if not pintart_private.priority_allows_new(p,cid,d) and not exists(
      select 1 from pintart_private.portal_waitlist w where w.client_id=cid
        and w.service_id=sid and w.desired_date=d and w.offer_time=t and w.offer_duration=duration
        and w.offer_price=price and w.status='Ofertada' and w.expires_at>now()
        and pintart_private.wait_enabled(p)
    ) then raise exception 'Data em janela de preferência para clientes recorrentes. Consulte a lista de espera.' using errcode='22023'; end if;
    if not coalesce(pintart_private.portal_slot_available(p,d,t,duration),false) then raise exception 'Horário indisponível. Atualize as vagas.' using errcode='22023'; end if;
    if args->>'price' is null or args->>'duration' is null or (args->>'price')::numeric<>price or (args->>'duration')::integer<>duration then
      raise exception 'Preço ou duração atualizado. Consulte os horários novamente.' using errcode='22023';
    end if;
    if (select count(*) from pintart_private.portal_requests r where r.client_id=cid and r.status='Solicitado' and r.appointment_date>= (now() at time zone 'America/Sao_Paulo')::date)>=3 then
      raise exception 'Você já tem três solicitações pendentes. Aguarde o retorno.' using errcode='22023';
    end if;
    if (select count(*) from pintart_private.portal_requests r where r.client_id=cid and r.created_at>now()-interval '24 hours')>=10 then
      raise exception 'Limite de solicitações atingido. Tente amanhã.' using errcode='22023';
    end if;
    insert into pintart_private.portal_requests(owner_uid,client_id,service_id,service_name,appointment_date,start_time,duration_minutes,price)
    values(uid,cid,sid,quote->>'name',d,t,duration,price) returning * into req;
    return jsonb_build_object('id',req.id,'status',req.status);
  elsif action='cancel' then
    update pintart_private.portal_requests r set status='Cancelado',decided_at=now(),decided_by=uid
      where r.id=(args->>'id')::uuid and r.client_id=cid and r.status='Solicitado';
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
    if not pintart_private.portal_owner_ok(req.client_id,req.owner_uid)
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
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.portal_workflow(action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
      where c.client_id=cid and a0.client_id=cid order by c.created_at desc limit 100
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
      where id=(args->>'id')::uuid and client_id=cid and status='Solicitado';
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
    if not pintart_private.portal_owner_ok(r.client_id,r.owner_uid) then raise exception 'Conta da cliente não está mais autorizada.' using errcode='22023'; end if;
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
      from generate_series(d+pintart_private.day_start(p,d),d+pintart_private.day_end(p,d)-a.duration_minutes*interval '1 minute',interval '30 minutes') x
      where pintart_private.portal_change_slot(p,a.id,d,x::time,a.duration_minutes)
       and (d<>a.appointment_date or x::time<>a.start_time);
      return jsonb_build_object('slots',out_rows,'price',a.price,'duration',a.duration_minutes);
    end if;
    if coalesce(args->>'time','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'Horário inválido.' using errcode='22023'; end if;
    t:=(args->>'time')::time;
    if (d=a.appointment_date and t=a.start_time) or not coalesce(pintart_private.portal_change_slot(p,a.id,d,t,a.duration_minutes),false)
      then raise exception 'Novo horário indisponível.' using errcode='22023'; end if;
  end if;
  if (select count(*) from pintart_private.portal_changes c where c.client_id=cid and c.status='Solicitado')>=3
    or (select count(*) from pintart_private.portal_changes c where c.client_id=cid and c.created_at>now()-interval '24 hours')>=10
    then raise exception 'Limite de solicitações atingido. Aguarde o estúdio.' using errcode='22023'; end if;
  insert into pintart_private.portal_changes(owner_uid,client_id,appointment_id,kind,old_date,old_time,new_date,new_time)
   values(uid,cid,a.id,k,a.appointment_date,a.start_time,d,t) returning * into r;
  return jsonb_build_object('id',r.id,'status',r.status,'kind',r.kind);
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.portal_loyalty_wait(action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=(select auth.uid()); cid text; p jsonb; v integer; base jsonb; rows jsonb; rows2 jsonb;
 w pintart_private.portal_waitlist%rowtype; cr pintart_private.cashback_requests%rowtype;
 a pintart_core.appointments%rowtype; ap jsonb; q jsonb; d date; sid text; period text; wanted time; amt numeric; cap numeric;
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
     select jsonb_build_object('id',w0.id,'service',coalesce(s.name,'Serviço indisponível'),'date',w0.desired_date,'period',w0.period,'desired_time',to_char(w0.desired_time,'HH24:MI'),
       'status',case when w0.status='Ofertada' and (w0.expires_at<=now() or not pintart_private.wait_enabled(p)) then 'Expirada' else w0.status end,
       'offer_time',to_char(w0.offer_time,'HH24:MI'),'offer_price',w0.offer_price,'expires_at',w0.expires_at,'created_at',w0.created_at) x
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
   if action='admin_wait_refresh' then perform pintart_private.refresh_waitlist(); end if;
   select coalesce(jsonb_agg(x order by x->>'created_at'),'[]'::jsonb) into rows from (
     select jsonb_build_object('id',w0.id,'client',coalesce(c.name,'Cadastro indisponível'),'service',coalesce(s.name,'Serviço indisponível'),
       'date',w0.desired_date,'period',w0.period,'desired_time',to_char(w0.desired_time,'HH24:MI'),'status',w0.status,
       'segment',case when pintart_private.client_recurring(w0.client_id,today+1) then 'recurring' else 'new' end,'offer_time',to_char(w0.offer_time,'HH24:MI'),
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
   insert into pintart_private.portal_waitlist(owner_uid,client_id,service_id,desired_date,period,desired_time) values(uid,cid,sid,d,period,wanted) returning * into w;
   perform pintart_private.refresh_waitlist();
   select * into w from pintart_private.portal_waitlist where id=w.id;
   return jsonb_build_object('id',w.id,'status',w.status);
 elsif action='wait_accept' then
   if not pintart_private.wait_enabled(p) then raise exception 'Lista de espera fechada.' using errcode='22023'; end if;
   select * into w from pintart_private.portal_waitlist where id=(args->>'id')::uuid and client_id=cid for update;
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
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.refresh_waitlist()
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare p jsonb; w pintart_private.portal_waitlist%rowtype; q jsonb; dur integer; t time; n integer:=0;
 today date:=(now() at time zone 'America/Sao_Paulo')::date;
 mins integer;
begin
 perform 1 from pintart_private.state_head where id=1 for update;
    select payload into strict p from public.pintart_state where id=1;
 update pintart_private.portal_waitlist set status='Expirada'
   where status in ('Aguardando','Ofertada') and (desired_date<today or (desired_time is not null and desired_date+desired_time<=now() at time zone 'America/Sao_Paulo') or status='Ofertada' and expires_at<=now());
 if not pintart_private.wait_enabled(p) then
   update pintart_private.portal_waitlist set status='Expirada' where status='Ofertada'; return 0;
 end if;
 mins:=least(1440,greatest(5,coalesce((p#>>'{settings,waitMinutes}')::integer,45)));
 for w in select * from pintart_private.portal_waitlist where status in ('Aguardando','Ofertada') order by
     case when p#>'{settings,portalPriority}'='true'::jsonb then
       case when pintart_private.client_recurring(client_id,today+1) then 0 else 1 end
       else 0 end, created_at,id limit 200 for update loop
   if not pintart_private.portal_owner_ok(w.client_id,w.owner_uid) then
     update pintart_private.portal_waitlist set status='Expirada' where id=w.id; continue; end if;
   begin q:=pintart_private.portal_quote(p,w.client_id,w.service_id,w.desired_date);
   exception when invalid_parameter_value then
     update pintart_private.portal_waitlist set status='Expirada' where id=w.id; continue;
   end;
   dur:=(q->>'duration')::integer;
   if w.status='Ofertada' then
     if w.offer_duration<>dur or w.offer_price<>(q->>'price')::numeric or (w.desired_time is not null and w.offer_time<>w.desired_time)
       or not coalesce(pintart_private.portal_slot_available(p,w.desired_date,w.offer_time,dur),false)
       or exists(select 1 from pintart_private.portal_requests r where r.status='Solicitado' and r.appointment_date=w.desired_date
         and tsrange(r.appointment_date+r.start_time,r.appointment_date+r.start_time+r.duration_minutes*interval '1 minute','[)')
          && tsrange(w.desired_date+w.offer_time,w.desired_date+w.offer_time+dur*interval '1 minute','[)'))
       then update pintart_private.portal_waitlist set status='Expirada' where id=w.id; end if;
     continue;
   end if;
   if not pintart_private.priority_allows_new(p,w.client_id,w.desired_date) then continue; end if;
   select x::time into t from generate_series(w.desired_date+pintart_private.day_start(p,w.desired_date),
     w.desired_date+pintart_private.day_end(p,w.desired_date)-dur*interval '1 minute',interval '30 minutes') x
   where (w.desired_time is null or x::time=w.desired_time) and (w.period='any' or w.period='morning' and x::time<'12:00'::time or w.period='afternoon' and x::time>='12:00'::time)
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
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.priority_allows_new(p jsonb, cid text, d date)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare today date:=(now() at time zone 'America/Sao_Paulo')::date;
  start_at time; end_at time; capacity numeric; recurrent numeric; target integer;
begin
  if p#>'{settings,portalPriority}' is distinct from 'true'::jsonb
    or pintart_private.client_recurring(cid,today+1)
    or d<=today+pintart_private.priority_release_days(p) then return true; end if;
  -- A malformed setting cannot grant a larger preference or crash queue processing.
  target:=case when coalesce(p#>>'{settings,priority}','') ~ '^([0-9]|[1-9][0-9]|100)$'
    then (p#>>'{settings,priority}')::integer else 80 end;
  if target=0 then return true; end if;
  start_at:=pintart_private.day_start(p,d);
  end_at:=pintart_private.day_end(p,d);
  capacity:=pintart_private.day_capacity(p,d);
  if capacity<=0 then return false; end if;
  -- Count only time actually inside the day's working hours, for clients
  -- with a previous completed visit. Unapproved requests are not capacity.
  select coalesce(sum(greatest(0,extract(epoch from
    (least(d+end_at,a.appointment_date+a.start_time+a.duration_minutes*interval '1 minute')
     -greatest(d+start_at,a.appointment_date+a.start_time)))/60)),0)
   into recurrent from pintart_core.appointments a
   where a.appointment_date=d and a.status in ('Pendente','Confirmado','Concluído')
    and pintart_private.client_recurring(a.client_id,least(d,today+1));
  return recurrent*100>=capacity*target;
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.portal_quote(p jsonb, cid text, sid text, d date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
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
  if pintart_private.working_hours(cfg,d) is null then raise exception 'Este dia não está liberado para agendamento online.' using errcode='22023';end if;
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
  dur:=coalesce(custom_duration::integer,s.duration_minutes+pintart_private.note_extra_minutes(
    (select j->>'notes' from jsonb_array_elements(p->'clients') x(j) where j->>'id'=cid),s.name));
  if dur not between 5 and 1440 then raise exception 'Duração inválida.' using errcode='22023'; end if;
  select r.price into price from pintart_core.price_revisions r where r.service_id=sid and r.effective_date<=d order by r.effective_date desc limit 1;
  return jsonb_build_object('duration',dur,'price',coalesce(price,s.base_price),'name',s.name);
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.portal_content()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare cfg jsonb; content jsonb; today text:=(now() at time zone 'America/Sao_Paulo')::date::text;
begin
 if pintart_private.portal_identity() is null then raise exception 'Acesso negado.' using errcode='42501';end if;
 select coalesce(jsonb_object_agg(property,value),'{}'::jsonb) into cfg from pintart_core.document_properties where section='settings';
 content:=jsonb_build_object(
 'studio',left(coalesce(cfg->>'studio','Pintart'),150),
 'professional',left(coalesce(cfg->>'professional',''),150),
 'email',left(coalesce(cfg->>'email',''),254),
 'phone',left(coalesce(cfg->>'phone',''),30),
 'title',left(coalesce(cfg->>'portalTitle','Seu tempo, seu cuidado.'),150),
 'subtitle',left(coalesce(cfg->>'portalSubtitle','Escolha seu cuidado e acompanhe suas visitas ao estúdio.'),600),
 'about',left(coalesce(cfg->>'portalAbout',''),4000),
 'address',left(coalesce(cfg->>'portalAddress',''),600),
 'additional',left(coalesce(cfg->>'portalAdditional',''),4000),
 'days',left(coalesce(cfg->>'days',''),180),
 'start',left(coalesce(cfg->>'start',''),5),
 'end',left(coalesce(cfg->>'end',''),5),
 'weekly_hours',case when jsonb_typeof(cfg->'weeklyHours')='object' then (select jsonb_object_agg(k,jsonb_build_object('enabled',v->'enabled','start',v->>'start','end',v->>'end')) from jsonb_each(cfg->'weeklyHours') q(k,v) where k in ('0','1','2','3','4','5','6')) else null end,
 'pix',case when cfg->'portalShowPix' is distinct from 'false'::jsonb then left(coalesce(cfg->>'pix',''),254) else '' end,
 'pix_name',case when cfg->'portalShowPix' is distinct from 'false'::jsonb and coalesce(cfg->>'pix','')<>'' then left(coalesce(cfg->>'pixName',''),100) else '' end,
 'rules',left(coalesce(cfg->>'portalRules',''),12000),
 'logo',case when cfg->>'portalLogo' ~ '^https://[^[:space:]]+$' then left(cfg->>'portalLogo',2000) else '' end,
 'cover',case when cfg->>'portalCover' ~ '^https://[^[:space:]]+$' then left(cfg->>'portalCover',2000) else '' end,
 'notices',coalesce((select jsonb_agg(jsonb_build_object('name',left(attributes->>'name',150),'text',left(attributes->>'text',4000)) order by ordinal) from
 (select attributes,ordinal from pintart_core.flex_records where collection='notices' and attributes->'active'='true'::jsonb
 and attributes->>'start'<=today and attributes->>'end'>=today order by ordinal limit 30) n),'[]'::jsonb),
 'media',coalesce((select jsonb_agg(jsonb_build_object('type',collection,'title',left(attributes->>'name',150),'description',left(attributes->>'desc',2000),'category',left(attributes->>'cat',60),
 'image',case when attributes->>'image' ~ '^https://[^[:space:]]+$' then left(attributes->>'image',2000) else '' end,
 'url',case when collection<>'gallery' and attributes->>'url' ~ '^https://[^[:space:]]+$' then left(attributes->>'url',2000) else '' end)
 order by collection,ordinal) from (select collection,attributes,ordinal from pintart_core.flex_records where collection in ('gallery','products','courses')
 and attributes->'active'='true'::jsonb order by collection,ordinal limit 100) m),'[]'::jsonb));
 return content;
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.validate_payload(p jsonb, prior jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  k text; r jsonb; l jsonb; old_rec jsonb;
  total integer; distinct_total integer;
  services_by_id jsonb; clients_by_id jsonb; stock_by_id jsonb; appointments_by_id jsonb;
  ledger_by_id jsonb; movements_by_id jsonb; ledger_by_appointment jsonb; net_pix jsonb;
  required_arrays text[]:=array['clients','services','appointments','stock','kits','suppliers','ledger','wait','movements','rules','notices','gallery','products','courses','exam','revisions'];
begin
  if jsonb_typeof(p) is distinct from 'object' then
    raise exception 'Estado inválido: objeto obrigatório' using errcode='23514';
  end if;
  foreach k in array required_arrays loop
    if jsonb_typeof(p->k) is distinct from 'array' then raise exception 'Coleção inválida: %',k using errcode='23514'; end if;
    if exists(select 1 from jsonb_array_elements(p->k) x where jsonb_typeof(x) is distinct from 'object' or jsonb_typeof(x->'id') is distinct from 'string' or coalesce(length(x->>'id'),0) not between 1 and 128 or (x->>'id') !~ '^[a-zA-Z0-9_-]+$') then
      raise exception 'Registro sem identificador válido em %',k using errcode='23514';
    end if;
    select count(*),count(distinct x->>'id') into total,distinct_total from jsonb_array_elements(p->k) x;
    if total<>distinct_total then raise exception 'Identificador duplicado em %',k using errcode='23514'; end if;
  end loop;
  services_by_id:=pintart_private.record_lookup(p->'services','id');
  clients_by_id:=pintart_private.record_lookup(p->'clients','id');
  stock_by_id:=pintart_private.record_lookup(p->'stock','id');
  appointments_by_id:=pintart_private.record_lookup(p->'appointments','id');
  ledger_by_id:=pintart_private.record_lookup(p->'ledger','id');
  movements_by_id:=pintart_private.record_lookup(p->'movements','id');
  ledger_by_appointment:=pintart_private.record_lookup(p->'ledger','appointmentId');
  if jsonb_typeof(p->'shopping') is distinct from 'object' or jsonb_typeof(p->'settings') is distinct from 'object' then
    raise exception 'Configurações inválidas' using errcode='23514';
  end if;
  if coalesce(p#>>'{settings,start}','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
    or coalesce(p#>>'{settings,end}','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
    or (p#>>'{settings,start}') >= (p#>>'{settings,end}') then
    raise exception 'Horário do estúdio inválido' using errcode='23514';
  end if;

  for r in select value from jsonb_array_elements(p->'services') loop
    if coalesce(trim(r->>'name'),'')='' or jsonb_typeof(r->'price') is distinct from 'number'
      or jsonb_typeof(r->'duration') is distinct from 'number' or jsonb_typeof(r->'active') is distinct from 'boolean' then
      raise exception 'Serviço inválido' using errcode='23514';
    end if;
    if (r->>'price')::numeric<0 or (r->>'duration')::numeric not between 5 and 1440
      or mod((r->>'duration')::numeric,1)<>0 then raise exception 'Preço ou duração de serviço inválidos' using errcode='23514'; end if;
  end loop;
  for r in select value from jsonb_array_elements(p->'clients') loop
    if coalesce(trim(r->>'name'),'')='' or coalesce(trim(r->>'email'),'')='' or (r->>'email')<>lower(trim(r->>'email'))
      or jsonb_typeof(r->'cashback') is distinct from 'number' or jsonb_typeof(r->'noshow') is distinct from 'number' then raise exception 'Cliente inválida' using errcode='23514'; end if;
    if (r->>'cashback')::numeric<0 or (r->>'noshow')::numeric<0 or mod((r->>'noshow')::numeric,1)<>0 then raise exception 'Fidelidade ou faltas inválidas' using errcode='23514'; end if;
  end loop;
  if exists(select 1 from jsonb_array_elements(p->'clients') c group by c->>'email' having count(*)>1)
     or exists(select 1 from jsonb_array_elements(p->'clients') c where coalesce(c->>'phone','')<>'' group by c->>'phone' having count(*)>1) then raise exception 'Cliente duplicada' using errcode='23514'; end if;

  for r in select value from jsonb_array_elements(p->'stock') loop
    if coalesce(trim(r->>'name'),'')='' or jsonb_typeof(r->'pack') is distinct from 'number'
      or jsonb_typeof(r->'cost') is distinct from 'number' or jsonb_typeof(r->'sealed') is distinct from 'number'
      or jsonb_typeof(r->'open') is distinct from 'number' or jsonb_typeof(r->'usage') is distinct from 'number'
      or jsonb_typeof(r->'min') is distinct from 'number' then raise exception 'Insumo inválido' using errcode='23514'; end if;
    if (r->>'pack')::numeric<=0 or (r->>'cost')::numeric<0 or (r->>'sealed')::numeric not between 0 and 1000000
      or mod((r->>'sealed')::numeric,1)<>0 or (r->>'open')::numeric not between 0 and (r->>'pack')::numeric
      or (r->>'usage')::numeric<=0 or (r->>'min')::numeric<0 then raise exception 'Saldo ou unidade de estoque inválidos' using errcode='23514'; end if;
  end loop;
  for r in select value from jsonb_array_elements(p->'revisions') loop
    if not pintart_private.valid_date(r->>'date') or jsonb_typeof(r->'price') is distinct from 'number'
      or not coalesce(services_by_id ? (r->>'service'),false) then raise exception 'Reajuste inválido' using errcode='23514'; end if;
    if (r->>'price')::numeric<0 then raise exception 'Preço de reajuste inválido' using errcode='23514'; end if;
  end loop;
  if exists(select 1 from jsonb_array_elements(p->'revisions') x group by x->>'service',x->>'date' having count(*)>1) then raise exception 'Data de reajuste duplicada' using errcode='23514'; end if;

  for r in select value from jsonb_array_elements(p->'ledger') loop
    if not pintart_private.valid_date(r->>'date') or jsonb_typeof(r->'amount') is distinct from 'number'
      or coalesce(r->>'type','') not in ('Entrada','Saída') or coalesce(r->>'status','') not in ('Pago','Pendente','A pagar')
      or coalesce(r->>'method','') not in ('Pix','Cartão','Dinheiro','Transferência','Cashback','Misto') then raise exception 'Lançamento financeiro inválido' using errcode='23514'; end if;
    if (r->>'amount')::numeric<0 then raise exception 'Valor financeiro negativo' using errcode='23514'; end if;
    if r->>'method'='Cashback' and (not (r ? 'appointmentId') or (r->>'amount')::numeric<>0) then
      raise exception 'Cashback integral não é pagamento em dinheiro' using errcode='23514'; end if;
    if r ? 'appointmentId' and r ? 'purchaseId' then raise exception 'Lançamento possui duas origens' using errcode='23514'; end if;
    if r ? 'appointmentId' and (appointments_by_id->(r->>'appointmentId')->>'status') is distinct from 'Concluído' then raise exception 'Receita sem atendimento concluído' using errcode='23514'; end if;
    if r ? 'purchaseId' and (r->>'type'<>'Saída' or r->>'status'<>'Pago' or (select count(*) from jsonb_array_elements(p->'movements') m where m->>'type'='Compra' and m->>'purchaseId'=r->>'purchaseId')<>1) then raise exception 'Despesa sem compra correspondente' using errcode='23514'; end if;
  end loop;
  if exists(select 1 from jsonb_array_elements(p->'ledger') x where x ? 'appointmentId' group by x->>'appointmentId' having count(*)>1)
     or exists(select 1 from jsonb_array_elements(p->'ledger') x where x ? 'purchaseId' group by x->>'purchaseId' having count(*)>1) then raise exception 'Lançamento de origem duplicado' using errcode='23514'; end if;

  net_pix:=pintart_private.net_pix_lookup(p);
  for r in select value from jsonb_array_elements(p->'movements') loop
    if not pintart_private.valid_date(r->>'date') or jsonb_typeof(r->'qty') is distinct from 'number'
      or coalesce(r->>'type','') not in ('Compra','Abertura','Baixa','Ajuste')
      or not coalesce(stock_by_id ? (r->>'product'),false) then raise exception 'Movimentação de estoque inválida' using errcode='23514'; end if;
    if r->>'type'<>'Ajuste' and (r->>'qty')::numeric<=0 then raise exception 'Quantidade de movimentação inválida' using errcode='23514'; end if;
    if r ? 'purchaseId' and (r->>'type'<>'Compra' or (select count(*) from jsonb_array_elements(p->'ledger') m_ledger where m_ledger->>'purchaseId'=r->>'purchaseId')<>1) then raise exception 'Compra sem despesa correspondente' using errcode='23514'; end if;
    if r ? 'appointmentId' and (appointments_by_id->(r->>'appointmentId')->>'status') is distinct from 'Concluído' then raise exception 'Baixa sem atendimento correspondente' using errcode='23514'; end if;
  end loop;
  for r in select value from jsonb_array_elements(p->'appointments') loop
    if not pintart_private.valid_date(r->>'date') or coalesce(r->>'time','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
      or jsonb_typeof(r->'duration') is distinct from 'number' or jsonb_typeof(r->'price') is distinct from 'number'
      or jsonb_typeof(r->'extras') is distinct from 'number'
      or coalesce(r->>'status','') not in ('Pendente','Confirmado','Concluído','Cancelado','No show')
      or not coalesce(clients_by_id ? (r->>'client'),false)
      or not coalesce(services_by_id ? (r->>'service'),false) then raise exception 'Agendamento inválido' using errcode='23514'; end if;
    if (r->>'duration')::numeric not between 5 and 1440 or mod((r->>'duration')::numeric,1)<>0
      or (r->>'price')::numeric<0 or (r->>'extras')::numeric not between 0 and 10 or mod((r->>'extras')::numeric,1)<>0
      or extract(hour from (r->>'time')::time)*60+extract(minute from (r->>'time')::time)+(r->>'duration')::numeric>1440 then raise exception 'Duração, preço ou reparos inválidos' using errcode='23514'; end if;
    if r->>'status'='Concluído' then
      if jsonb_typeof(r->'cost') is distinct from 'number' or (r->>'cost')::numeric<0
        or not pintart_private.valid_date(r->>'completedAt') or coalesce(r->>'paymentMethod','') not in ('Pix','Cartão','Dinheiro','Transferência','Cashback') then raise exception 'Conclusão sem recebimento/custo válido' using errcode='23514'; end if;
      if r->>'paymentMethod'='Cashback' and (pintart_private.cashback_discount(r)<=0
        or pintart_private.cashback_discount(r)<>(r->>'price')::numeric
        or coalesce((net_pix->>(r->>'id'))::numeric,0)<>0) then
        raise exception 'Quitação integral em cashback inválida' using errcode='23514'; end if;
      if pintart_private.cashback_discount(r)>0 and pintart_private.cashback_discount(r)=(r->>'price')::numeric
        and r->>'paymentMethod'<>'Cashback' then raise exception 'Identifique a quitação integral como Cashback' using errcode='23514'; end if;
      l:=ledger_by_appointment->(r->>'id');
      if l is null or l->>'type'<>'Entrada' or l->>'status'<>'Pago' or (l->>'amount')::numeric<>(r->>'price')::numeric-pintart_private.cashback_discount(r)-coalesce((net_pix->>(r->>'id'))::numeric,0)
        or l->>'method'<>r->>'paymentMethod' or l->>'date'<>r->>'completedAt' then raise exception 'Recebimento não corresponde ao atendimento' using errcode='23514'; end if;
    end if;
  end loop;

  -- Horários ativos ocupam intervalos sem interseção. O máximo acumulado
  -- também detecta sobreposição com qualquer intervalo anterior.
  if exists(
    with intervals as (
      select a->>'date' as d, (extract(hour from (a->>'time')::time)*60+extract(minute from (a->>'time')::time))::integer as starts,
        (a->>'duration')::integer as duration,a->>'id' as id
      from jsonb_array_elements(p->'appointments') a where a->>'status' in ('Pendente','Confirmado','Concluído')
    ), checked as (
      select starts,max(starts+duration) over(partition by d order by starts,id rows between unbounded preceding and 1 preceding) as previous_end from intervals
    ) select 1 from checked where starts<previous_end
  ) then raise exception 'Conflito de agenda: horários sobrepostos' using errcode='23514'; end if;

  -- Histórico de atendimento e movimentos financeiros de origem não pode
  -- simplesmente desaparecer ou ser reaberto por manipulação direta do JSON.
  for old_rec in select value from jsonb_array_elements(coalesce(prior->'appointments','[]'::jsonb)) loop
    r:=appointments_by_id->(old_rec->>'id');
    if r is null then raise exception 'Atendimento não pode ser excluído: cancele-o' using errcode='23514'; end if;
    if old_rec->>'status' in ('Concluído','Cancelado','No show') and r<>old_rec then raise exception 'Atendimento encerrado é imutável' using errcode='23514'; end if;
    if (r - array['status','cost','completedAt','paymentMethod'])<>(old_rec - array['status','cost','completedAt','paymentMethod']) then
      if not (
        not (old_rec ? 'cashbackDiscount') and (r - 'cashbackDiscount')=old_rec
        and old_rec->>'status' in ('Pendente','Confirmado')
        and exists(select 1 from pintart_private.cashback_requests cr
          where cr.appointment_id=old_rec->>'id' and cr.client_id=old_rec->>'client'
            and cr.status='Aprovado' and cr.applied_version=(select version+1 from public.pintart_state where id=1)
            and cr.decided_by=(select auth.uid()) and cr.amount=pintart_private.cashback_discount(r))
      ) and ((r - array['date','time','status'])<>(old_rec - array['date','time','status'])
        or (r->>'status' is distinct from old_rec->>'status' and not (old_rec->>'status'='Pendente' and r->>'status'='Confirmado'))
        or old_rec->>'status' not in ('Pendente','Confirmado')
        or (not exists(select 1 from pintart_private.portal_changes ch
          where ch.appointment_id=old_rec->>'id' and ch.kind='reschedule' and ch.status='Aprovado'
            and ch.applied_version=(select version+1 from public.pintart_state where id=1)
            and ch.decided_by=(select auth.uid())
            and ch.old_date=(old_rec->>'date')::date and ch.old_time=(old_rec->>'time')::time
            and ch.new_date=(r->>'date')::date and ch.new_time=(r->>'time')::time)
          and not exists(select 1 from pintart_private.recurring_moves m
           where m.appointment_id=old_rec->>'id' and m.sequence_id=old_rec->>'recurrenceId'
            and m.applied_version=(select version+1 from public.pintart_state where id=1)
            and m.actor=(select auth.uid())
            and m.old_date=(old_rec->>'date')::date and m.old_time=(old_rec->>'time')::time
            and m.new_date=(r->>'date')::date and m.new_time=(r->>'time')::time)))
      then raise exception 'Não é permitido substituir os dados originais do agendamento' using errcode='23514'; end if;
    end if;
  end loop;
  for old_rec in select value from jsonb_array_elements(coalesce(prior->'ledger','[]'::jsonb)) where value ? 'appointmentId' or value ? 'purchaseId' loop
    if (ledger_by_id->(old_rec->>'id')) is distinct from old_rec then raise exception 'Lançamento vinculado é imutável' using errcode='23514'; end if;
  end loop;
  for old_rec in select value from jsonb_array_elements(coalesce(prior->'movements','[]'::jsonb)) loop
    if (movements_by_id->(old_rec->>'id')) is distinct from old_rec then raise exception 'Movimentação de estoque registrada é imutável' using errcode='23514'; end if;
  end loop;
  perform pintart_private.validate_schedule_extensions(p,prior);
  perform pintart_private.validate_fixed_finance(p,prior);
end;
$function$;

CREATE OR REPLACE FUNCTION pintart_private.validate_finance_transition(p jsonb, prior jsonb)
 RETURNS void
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare r jsonb; source_row jsonb; old_row jsonb; prior_ledger jsonb; next_ledger jsonb; today date:=(now() at time zone 'America/Sao_Paulo')::date;
begin
 prior_ledger:=pintart_private.record_lookup(prior->'ledger','id');
 next_ledger:=pintart_private.record_lookup(p->'ledger','id');
 -- Do not allow any alteration (including removal or moving dates) to a
 -- ledger entry or a completed service affecting a closed month.
 if exists(
   with closed as (
    select month from (select distinct on(month) month,action from pintart_private.financial_month_events order by month,id desc) q where action='close'
   ), changes as (
    select old.j o,new.j n,'ledger' k
      from jsonb_array_elements(prior->'ledger') old(j) full join jsonb_array_elements(p->'ledger') new(j) on old.j->>'id'=new.j->>'id'
      where old.j is distinct from new.j
    union all
    select old.j,new.j,'appointment'
      from jsonb_array_elements(prior->'appointments') old(j) full join jsonb_array_elements(p->'appointments') new(j) on old.j->>'id'=new.j->>'id'
      where old.j is distinct from new.j and (old.j->>'status'='Concluído' or new.j->>'status'='Concluído')
   ), dates as (
    select case when k='ledger' then o->>'date' when o->>'status'='Concluído' then o->>'completedAt' end as d from changes
    union all select case when k='ledger' then n->>'date' when n->>'status'='Concluído' then n->>'completedAt' end from changes
   )
   select 1 from dates d join closed c on left(d.d,7)=to_char(c.month,'YYYY-MM')
 ) then raise exception 'Mês financeiro fechado. Reabra com justificativa antes de alterar lançamentos.' using errcode='23514';end if;

 for r in select value from jsonb_array_elements(p->'ledger') loop
  if r ? 'costCenter' and (jsonb_typeof(r->'costCenter') is distinct from 'string' or coalesce(r->>'costCenter','') not in ('Serviços','Materiais e estoque','Despesas fixas','Relacionamento com clientes','Marketing','Taxas financeiras','Reembolsos','Tributos','Outros','Não classificado')) then
   raise exception 'Centro de custo inválido.' using errcode='23514';end if;
  if r ? 'receiptRef' and (jsonb_typeof(r->'receiptRef') is distinct from 'string' or length(r->>'receiptRef')>200) then
   raise exception 'Referência de comprovante inválida.' using errcode='23514';end if;
  if r ? 'financeAdjustment' or r ? 'relatedEntryId' then
   source_row:=next_ledger->(r->>'relatedEntryId');
   old_row:=prior_ledger->(r->>'id');
   if coalesce(r->>'financeAdjustment','') not in ('fee','refund') or jsonb_typeof(r->'relatedEntryId') is distinct from 'string'
     or source_row is null or source_row->>'type' is distinct from 'Entrada' or source_row->>'status' is distinct from 'Pago'
     or source_row ? 'pixAdvanceFor' or source_row ? 'financeAdjustment' or r->>'id'=r->>'relatedEntryId'
     or r->>'type' is distinct from 'Saída' or r->>'status' is distinct from 'Pago'
     or r ?| array['appointmentId','purchaseId','pixAdvanceFor','pixRefundFor']
     or (r->>'amount')::numeric<=0 or (r->>'amount')::numeric<>round((r->>'amount')::numeric,2)
     or (r->>'date')::date<(source_row->>'date')::date or (r->>'date')::date>today
     or length(trim(coalesce(r->>'desc',''))) not between 1 and 500
     or r->>'costCenter' is distinct from (case when r->>'financeAdjustment'='fee' then 'Taxas financeiras' else 'Reembolsos' end)
     or r->>'cat' is distinct from (case when r->>'financeAdjustment'='fee' then 'Taxa financeira' else 'Reembolso' end)
    then raise exception 'Taxa ou reembolso inválido; use recebimento pago existente e valor compatível.' using errcode='23514';end if;
   if old_row is not null and not (old_row ? 'financeAdjustment') then
    raise exception 'O ajuste deve ser um novo lançamento.' using errcode='23514';end if;
   if old_row is null and source_row is distinct from prior_ledger->(r->>'relatedEntryId') then
    raise exception 'Registre e sincronize o recebimento antes do ajuste.' using errcode='23514';end if;
  end if;
 end loop;
 -- Linked adjustments and their originating receipts are audit records: no
 -- alteration/deletion through subsequent state updates, including imports.
 if exists(select 1 from jsonb_array_elements(prior->'ledger') x
   where x ? 'financeAdjustment' and (x is distinct from next_ledger->(x->>'id')
     or prior_ledger->(x->>'relatedEntryId') is distinct from next_ledger->(x->>'relatedEntryId')))
 then raise exception 'Taxas, reembolsos e recebimentos vinculados são imutáveis.' using errcode='23514';end if;
 if exists(
  select 1 from jsonb_array_elements(p->'ledger') x where x ? 'financeAdjustment'
  group by x->>'relatedEntryId',x->>'financeAdjustment'
  having sum((x->>'amount')::numeric)>(next_ledger->(x->>'relatedEntryId')->>'amount')::numeric
 ) then raise exception 'Total de taxas ou reembolsos excede o recebimento original.' using errcode='23514';end if;
end $function$;

