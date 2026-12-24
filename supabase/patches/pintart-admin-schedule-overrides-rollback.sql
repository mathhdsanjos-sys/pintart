-- Roll back only before any genuine overlapping reservations exist.
-- Never delete appointments to re-establish the former exclusion constraint.
begin;
do $$ begin
 if exists(select 1 from pintart_core.appointments a join pintart_core.appointments b on a.id<b.id and a.slot && b.slot where a.status in ('Pendente','Confirmado','Concluído') and b.status in ('Pendente','Confirmado','Concluído')) then
  raise exception 'Há encaixes sobrepostos; restauração exige revisão manual sem excluir dados.';
 end if;
end $$;
drop index pintart_core.appointments_active_slot_idx;
alter table pintart_core.appointments add constraint no_overlapping_appointments exclude using gist(slot with &&)
 where (status in ('Pendente','Confirmado','Concluído')) deferrable initially deferred;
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
    if (r ? 'approvalMode' and coalesce(r->>'approvalMode','') not in ('always','new','automatic')) or length(coalesce(r->>'description',''))>1200 then raise exception 'Configuração pública de serviço inválida' using errcode='23514';end if;
    if (r ? 'addonOnly' and jsonb_typeof(r->'addonOnly') is distinct from 'boolean')
      or (r ? 'subcat' and (jsonb_typeof(r->'subcat') is distinct from 'string' or length(r->>'subcat')>100))
      or (r ? 'addonReminder' and (jsonb_typeof(r->'addonReminder') is distinct from 'string' or length(r->>'addonReminder')>500))
      or (r ? 'addonMax' and (jsonb_typeof(r->'addonMax') is distinct from 'number' or (r->>'addonMax')::numeric not between 1 and 20 or mod((r->>'addonMax')::numeric,1)<>0))
      or (r ? 'allowedAddons' and (jsonb_typeof(r->'allowedAddons') is distinct from 'array' or jsonb_array_length(r->'allowedAddons')>30))
      then raise exception 'Configuração de adicionais inválida.' using errcode='23514';end if;
    if r->'addonOnly'='true'::jsonb and jsonb_array_length(coalesce(r->'allowedAddons','[]'::jsonb))>0 then raise exception 'Um adicional não pode possuir outros adicionais.' using errcode='23514';end if;
    if exists(select 1 from jsonb_array_elements_text(coalesce(r->'allowedAddons','[]'::jsonb)) aid where aid=r->>'id' or (services_by_id->aid->'addonOnly') is distinct from 'true'::jsonb)
     or (select count(*) from jsonb_array_elements_text(coalesce(r->'allowedAddons','[]'::jsonb)))<>(select count(distinct aid) from jsonb_array_elements_text(coalesce(r->'allowedAddons','[]'::jsonb)) aid) then raise exception 'Vínculo de adicional inválido ou duplicado.' using errcode='23514';end if;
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
    if r ? 'addons' and (prior is null or not exists(select 1 from jsonb_array_elements(prior->'appointments') old where old->>'id'=r->>'id')) then
      if jsonb_typeof(r->'addons') is distinct from 'array' or r->'addons' is distinct from pintart_private.booking_addon_lines(p,r->>'service',(r->>'date')::date,r->'addons') then
        raise exception 'Adicionais do novo atendimento inválidos.' using errcode='23514';end if;
    end if;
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
      ) and not pintart_private.admin_addon_adjustment_ok(p,old_rec,r) and ((r - array['date','time','status'])<>(old_rec - array['date','time','status'])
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
CREATE OR REPLACE FUNCTION pintart_private.validate_schedule_extensions(p jsonb, prior jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare cfg jsonb:=p->'settings'; wh jsonb:=cfg->'weeklyHours'; b jsonb; h jsonb; a jsonb; ix integer; old_a jsonb; start_at time; end_at time;
begin
 if cfg ? 'agendaExceptions' then
  if jsonb_typeof(cfg->'agendaExceptions') is distinct from 'array' or jsonb_array_length(cfg->'agendaExceptions')>1000 then raise exception 'Exceções de agenda inválidas.' using errcode='23514';end if;
  for h in select value from jsonb_array_elements(cfg->'agendaExceptions') loop
   if jsonb_typeof(h) is distinct from 'object' or not coalesce(pintart_private.valid_date(h->>'date'),false)
    or jsonb_typeof(h->'enabled') is distinct from 'boolean' or coalesce(h->>'start','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
    or coalesce(h->>'end','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or h->>'start'>=h->>'end' or not pintart_private.valid_work_periods(h) then raise exception 'Horário excepcional inválido.' using errcode='23514';end if;
  end loop;
  if exists(select 1 from jsonb_array_elements(cfg->'agendaExceptions') x group by x->>'date' having count(*)>1) then raise exception 'Data excepcional duplicada.' using errcode='23514';end if;
 end if;
 if cfg ? 'portalTermTopics' then
  if jsonb_typeof(cfg->'portalTermTopics') is distinct from 'array' or jsonb_array_length(cfg->'portalTermTopics')>20 then raise exception 'Limite de 20 tópicos do termo.' using errcode='23514';end if;
  if exists(select 1 from jsonb_array_elements(cfg->'portalTermTopics') x where jsonb_typeof(x)<>'string' or length(trim(x#>>'{}')) not between 3 and 1000) then raise exception 'Tópico do termo inválido.' using errcode='23514';end if;
 end if;
 if cfg ? 'weeklyHours' then
  if jsonb_typeof(wh) is distinct from 'object' or (select count(*) from jsonb_object_keys(wh))<>7 then raise exception 'Configure os sete dias da semana.' using errcode='23514';end if;
  for ix in 0..6 loop
   h:=wh->(ix::text);
   if jsonb_typeof(h) is distinct from 'object' or jsonb_typeof(h->'enabled') is distinct from 'boolean'
    or coalesce(h->>'start','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or coalesce(h->>'end','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
    or h->>'start'>=h->>'end' or not pintart_private.valid_work_periods(h) then raise exception 'Horário semanal inválido.' using errcode='23514';end if;
  end loop;
  -- Only enforce new/moved reservations; changing opening hours preserves
  -- already reserved visits and their audit/history.
  for a in select value from jsonb_array_elements(p->'appointments') where value->>'status' in ('Pendente','Confirmado') loop
   select value into old_a from jsonb_array_elements(prior->'appointments') where value->>'id'=a->>'id';
   if old_a is not null and old_a->>'status' in ('Pendente','Confirmado') and (a->>'date',a->>'time',a->>'duration') is not distinct from (old_a->>'date',old_a->>'time',old_a->>'duration') then continue;end if;
   if not pintart_private.slot_fits_work_period(p,(a->>'date')::date,(a->>'time')::time,(a->>'duration')::int,false) then
    raise exception 'Agendamento fora do horário personalizado do dia.' using errcode='23514';end if;
  end loop;
 end if;
 -- A date-specific override is enforced even for a legacy weekly schedule.
 if cfg ? 'agendaExceptions' and not (cfg ? 'weeklyHours') then
  for a in select ap.value from jsonb_array_elements(p->'appointments') ap(value) where ap.value->>'status' in ('Pendente','Confirmado') and exists(select 1 from jsonb_array_elements(cfg->'agendaExceptions') x where x->>'date'=ap.value->>'date') loop
   select value into old_a from jsonb_array_elements(prior->'appointments') where value->>'id'=a->>'id';
   if old_a is not null and old_a->>'status' in ('Pendente','Confirmado') and (a->>'date',a->>'time',a->>'duration') is not distinct from (old_a->>'date',old_a->>'time',old_a->>'duration') then continue;end if;
   if not pintart_private.slot_fits_work_period(p,(a->>'date')::date,(a->>'time')::time,(a->>'duration')::int,false) then raise exception 'Agendamento fora do horário excepcional.' using errcode='23514';end if;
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
end $function$;
CREATE OR REPLACE FUNCTION pintart_private.admin_addon_adjustment_ok(p jsonb, old_a jsonb, new_a jsonb)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare old_lines jsonb:=coalesce(old_a->'addons','[]'::jsonb); new_lines jsonb:=coalesce(new_a->'addons','[]'::jsonb); canonical jsonb; old_price numeric; old_duration integer; new_price numeric; new_duration integer; received numeric:=0;
begin
 if auth.uid() is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then return false;end if;
 if old_a->>'status' not in ('Pendente','Confirmado') or new_a->>'status' is distinct from old_a->>'status'
  or (old_a-array['addons','price','duration']) is distinct from (new_a-array['addons','price','duration'])
  or old_lines=new_lines then return false;end if;
 canonical:=pintart_private.booking_addon_lines(p,new_a->>'service',(new_a->>'date')::date,new_lines);
 if canonical is distinct from new_lines then return false;end if;
 select coalesce(sum((x->>'qty')::int*(x->>'unitPrice')::numeric),0),coalesce(sum((x->>'qty')::int*(x->>'unitDuration')::int),0) into old_price,old_duration from jsonb_array_elements(old_lines) x;
 select coalesce(sum((x->>'qty')::int*(x->>'unitPrice')::numeric),0),coalesce(sum((x->>'qty')::int*(x->>'unitDuration')::int),0) into new_price,new_duration from jsonb_array_elements(new_lines) x;
 if (new_a->>'price')::numeric is distinct from round((old_a->>'price')::numeric-old_price+new_price,2)
 or (new_a->>'duration')::int is distinct from (old_a->>'duration')::int-old_duration+new_duration then return false;end if;
 received:=coalesce((pintart_private.net_pix_lookup(p)->>(old_a->>'id'))::numeric,0);
 if (new_a->>'price')::numeric < greatest(received+pintart_private.cashback_discount(new_a),coalesce((new_a->>'portalSignalRequired')::numeric,0)) then return false;end if;
 if (new_a->>'duration')::int>(old_a->>'duration')::int and not pintart_private.slot_fits_work_period(p,(new_a->>'date')::date,(new_a->>'time')::time,(new_a->>'duration')::int,false) then return false;end if;
 return true;
end $function$;
CREATE OR REPLACE FUNCTION pintart_private.recurring_approve(plan_id text, expected_version integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor_id uuid:=auth.uid(); p jsonb; v integer; plan jsonb; seq jsonb; meta jsonb; r jsonb; a jsonb; aid text; new_d date; new_t time;
 ids text[]:='{}'; sid text; atnow timestamp:=now() at time zone 'America/Sao_Paulo'; start_t time; end_t time;
begin
 if actor_id is null or not (select pintart_private.is_admin()) or (select auth.jwt()->>'aal') is distinct from 'aal2' then raise exception 'Segundo fator administrativo obrigatório.' using errcode='42501';end if;
 perform 1 from pintart_private.state_head where id=1 for update;
 select version,payload into strict v,p from public.pintart_state where id=1;
 if v is distinct from expected_version then raise exception 'Painel desatualizado. Recarregue antes de confirmar.' using errcode='40001';end if;
 select value into plan from jsonb_array_elements(coalesce(p->'recurrencePlans','[]'::jsonb)) where value->>'id'=plan_id;
 if not found then raise exception 'Proposta não encontrada.' using errcode='22023';end if;
 sid:=plan->>'sequenceId';
 select value into seq from jsonb_array_elements(coalesce(p->'recurrences','[]'::jsonb)) where value->>'id'=sid;
 if not found or coalesce(seq->>'endedAt','')<>'' then raise exception 'Sequência encerrada ou inexistente.' using errcode='22023';end if;
 start_t:=(p#>>'{settings,start}')::time; end_t:=(p#>>'{settings,end}')::time;
 for r in select value from jsonb_array_elements(plan->'moves') loop
  aid:=r->>'appointmentId';if aid is null or aid=any(ids) then raise exception 'Atendimento duplicado na proposta.' using errcode='22023';end if;
  ids:=array_append(ids,aid);
  select value into a from jsonb_array_elements(p->'appointments') where value->>'id'=aid;
  if not found or a->>'recurrenceId' is distinct from sid or a->>'status' not in ('Pendente','Confirmado') or (a->>'date')::date+(a->>'time')::time<=atnow
    or a->>'date' is distinct from r->>'oldDate' or a->>'time' is distinct from r->>'oldTime'
    or exists(select 1 from pintart_private.portal_changes ch where ch.appointment_id=aid and ch.status='Solicitado')
  then raise exception 'Atendimento original alterado, iniciado ou com pedido da cliente pendente.' using errcode='22023';end if;
  if not pintart_private.valid_date(r->>'newDate') or coalesce(r->>'newTime','')!~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'Nova data inválida.' using errcode='22023';end if;
  new_d:=(r->>'newDate')::date;new_t:=(r->>'newTime')::time;
  if new_d+new_t<=atnow or (case when p#>'{settings,weeklyHours}' is not null or exists(select 1 from jsonb_array_elements(coalesce(p#>'{settings,agendaExceptions}','[]'::jsonb)) x where x->>'date'=new_d::text) then not pintart_private.slot_fits_work_period(p,new_d,new_t,(a->>'duration')::int,false) else new_t<start_t or new_d+new_t+(a->>'duration')::int*interval '1 minute'>new_d+end_t end) then raise exception 'Novo horário fora da disponibilidade.' using errcode='22023';end if;
  insert into pintart_private.recurring_moves(sequence_id,plan_id,appointment_id,old_date,old_time,new_date,new_time,actor,applied_version)
  values(sid,plan_id,aid,(a->>'date')::date,(a->>'time')::time,new_d,new_t,actor_id,v+1);
  p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when j->>'id'=aid then j||jsonb_build_object('date',r->>'newDate','time',r->>'newTime','status','Confirmado') else j end order by ord) from jsonb_array_elements(p->'appointments') with ordinality items(j,ord)));
 end loop;
 for aid in select value from jsonb_array_elements_text(plan->'cancel') loop
  if aid=any(ids) then raise exception 'Atendimento repetido na proposta.' using errcode='22023';end if;ids:=array_append(ids,aid);
  select value into a from jsonb_array_elements(p->'appointments') where value->>'id'=aid;
  if not found or a->>'recurrenceId' is distinct from sid or a->>'status' not in ('Pendente','Confirmado') or (a->>'date')::date+(a->>'time')::time<=atnow
   or pintart_private.net_pix_advance(p,aid)>0 or pintart_private.cashback_discount(a)>0
   or exists(select 1 from pintart_private.portal_changes ch where ch.appointment_id=aid and ch.status='Solicitado')
  then raise exception 'Cancelamento exige revisão do atendimento, sinal, cashback ou pedidos pendentes.' using errcode='22023';end if;
  p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when j->>'id'=aid then j||jsonb_build_object('status','Cancelado') else j end order by ord) from jsonb_array_elements(p->'appointments') with ordinality items(j,ord)));
 end loop;
 for a in select value from jsonb_array_elements(plan->'add') loop
   aid:=a->>'id';
   if aid is null or aid=any(ids) or exists(select 1 from jsonb_array_elements(p->'appointments') j where j->>'id'=aid) or a->>'recurrenceId' is distinct from sid
   or a->>'client' is distinct from seq->>'client' or a->>'service' is distinct from seq->>'service' or a->>'status' is distinct from 'Confirmado'
   or not pintart_private.valid_date(a->>'date') or coalesce(a->>'time','')!~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or (a->>'date')::date+(a->>'time')::time<=atnow
   or (case when p#>'{settings,weeklyHours}' is not null or exists(select 1 from jsonb_array_elements(coalesce(p#>'{settings,agendaExceptions}','[]'::jsonb)) x where x->>'date'=a->>'date') then not pintart_private.slot_fits_work_period(p,(a->>'date')::date,(a->>'time')::time,(a->>'duration')::int,false) else (a->>'time')::time<start_t or (a->>'date')::date+(a->>'time')::time+(a->>'duration')::int*interval '1 minute'>(a->>'date')::date+end_t end)
   then raise exception 'Novo atendimento inválido.' using errcode='22023';end if;
   ids:=array_append(ids,aid);p:=jsonb_set(p,'{appointments}',(p->'appointments')||jsonb_build_array(a));
 end loop;
 meta:=plan->'meta';
 if meta is not null and meta<>'null'::jsonb then
  if meta->>'id' is distinct from sid or meta->>'client' is distinct from seq->>'client' or meta->>'service' is distinct from seq->>'service' then raise exception 'Dados da sequência inválidos.' using errcode='22023';end if;
  p:=jsonb_set(p,'{recurrences}',(select jsonb_agg(case when j->>'id'=sid then meta else j end order by ord) from jsonb_array_elements(p->'recurrences') with ordinality items(j,ord)));
 end if;
 p:=jsonb_set(p,'{recurrencePlans}',coalesce((select jsonb_agg(j order by ord) from jsonb_array_elements(p->'recurrencePlans') with ordinality items(j,ord) where j->>'id'<>plan_id),'[]'::jsonb));
 update public.pintart_state set version=v+1,payload=p where id=1 and version=v;
 if not found then raise exception 'Painel desatualizado.' using errcode='40001';end if;
 return jsonb_build_object('version',v+1,'payload',p);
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
    (least(d+(r->>'end')::time,a.appointment_date+a.start_time+a.duration_minutes*interval '1 minute')
     -greatest(d+(r->>'start')::time,a.appointment_date+a.start_time)))/60)),0)
   into recurrent from pintart_core.appointments a
   cross join lateral jsonb_array_elements(coalesce(pintart_private.working_hours(p->'settings',d)->'periods','[]'::jsonb)) r
   where a.appointment_date=d and a.status in ('Pendente','Confirmado','Concluído')
    and pintart_private.client_recurring(a.client_id,least(d,today+1));
  return recurrent*100>=capacity*target;
end $function$;

commit;
