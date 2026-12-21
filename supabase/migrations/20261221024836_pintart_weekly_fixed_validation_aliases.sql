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
 if exists(select 1 from jsonb_array_elements(coalesce(cfg->'agendaBlocks','[]'::jsonb)) bb join jsonb_array_elements(coalesce(cfg->'agendaBlocks','[]'::jsonb)) cc
  on bb->>'id'<cc->>'id' and bb->>'date'=cc->>'date' and bb->>'start'<cc->>'end' and bb->>'end'>cc->>'start') then raise exception 'Conflito entre bloqueios pessoais.' using errcode='23514';end if;
 if exists(select 1 from jsonb_array_elements(p->'appointments') aa where aa->>'status' in ('Pendente','Confirmado','Concluído')
  and pintart_private.slot_is_blocked(p,(aa->>'date')::date,(aa->>'time')::time,(aa->>'duration')::int)) then raise exception 'Compromisso pessoal conflita com atendimento reservado.' using errcode='23514';end if;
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
 if exists(select 1 from jsonb_array_elements(templates) ft group by ft->>'id' having count(*)>1) then raise exception 'Despesa fixa duplicada.' using errcode='23514';end if;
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
 if exists(select 1 from jsonb_array_elements(p->'ledger') le where le ? 'fixedExpenseId' group by le->>'fixedExpenseId',le->>'fixedMonth' having count(*)>1) then raise exception 'Esta despesa já foi lançada no mês.' using errcode='23514';end if;
 if exists(select 1 from jsonb_array_elements(prior->'ledger') old where old ? 'fixedExpenseId' and not exists(select 1 from jsonb_array_elements(p->'ledger') n where n->>'id'=old->>'id' and n->>'fixedExpenseId'=old->>'fixedExpenseId' and n->>'fixedMonth'=old->>'fixedMonth' and n->>'dueDate'=old->>'dueDate')) then raise exception 'Não exclua o histórico de despesas fixas.' using errcode='23514';end if;
end $$;
