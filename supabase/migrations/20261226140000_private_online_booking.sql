-- Private per-customer online booking restriction. No existing data is modified.
-- Missing flag is equivalent to false. Do not expose this flag in portal responses.
CREATE OR REPLACE FUNCTION pintart_private.online_booking_blocked(p jsonb,cid text)
 RETURNS boolean
 LANGUAGE sql STABLE
 SET search_path TO ''
AS $function$
 SELECT EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(p->'clients','[]'::jsonb)) c
   WHERE c->>'id'=cid AND c->'onlineBookingBlocked'='true'::jsonb)
$function$;
REVOKE ALL ON FUNCTION pintart_private.online_booking_blocked(jsonb,text) FROM PUBLIC,anon,authenticated;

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
    if (r->>'price')::numeric<0 or (r->>'duration')::numeric not between (case when r->'addonOnly'='true'::jsonb then 1 else 5 end) and 1440
      or mod((r->>'duration')::numeric,1)<>0 then raise exception 'Preço ou duração de serviço inválidos' using errcode='23514'; end if;
  end loop;
  for r in select value from jsonb_array_elements(p->'clients') loop
    if r ? 'onlineBookingBlocked' and jsonb_typeof(r->'onlineBookingBlocked') is distinct from 'boolean' then raise exception 'Preferência de agendamento inválida.' using errcode='23514'; end if;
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

  -- Only authenticated studio administrators with MFA may intentionally
  -- introduce overlapping reservations. Existing unchanged overlaps remain
  -- valid when a customer later books or cancels an unrelated slot.
  if not coalesce(pintart_private.is_admin() and auth.jwt()->>'aal'='aal2',false) and exists(
    select 1 from jsonb_array_elements(p->'appointments') a
    where a->>'status' in ('Pendente','Confirmado','Concluído')
      and not exists(select 1 from jsonb_array_elements(coalesce(prior->'appointments','[]'::jsonb)) old
        where old->>'id'=a->>'id' and old->>'status' in ('Pendente','Confirmado','Concluído')
          and (old->>'date',old->>'time',old->>'duration') is not distinct from (a->>'date',a->>'time',a->>'duration'))
      and exists(select 1 from jsonb_array_elements(p->'appointments') b
        where b->>'id'<>a->>'id' and b->>'date'=a->>'date' and b->>'status' in ('Pendente','Confirmado','Concluído')
          and tsrange((a->>'date')::date+(a->>'time')::time,(a->>'date')::date+(a->>'time')::time+(a->>'duration')::int*interval '1 minute','[)')
           && tsrange((b->>'date')::date+(b->>'time')::time,(b->>'date')::date+(b->>'time')::time+(b->>'duration')::int*interval '1 minute','[)'))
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
      ) and not pintart_private.admin_addon_adjustment_ok(p,old_rec,r) and not pintart_private.portal_reschedule_transition_ok(old_rec,r) and ((r - array['date','time','status'])<>(old_rec - array['date','time','status'])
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
  perform pintart_private.validate_fixed_finance(p,prior); perform pintart_private.validate_release_config(p,prior);
end;
$function$;

CREATE OR REPLACE FUNCTION pintart_private.portal_slot_bookable(p jsonb, cid text, d date, t time without time zone, dur integer)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select not pintart_private.online_booking_blocked(p,cid)
 and coalesce(pintart_private.portal_slot_available(p,d,t,dur),false)
 and not exists(select 1 from pintart_private.portal_requests r where r.status='Solicitado' and r.appointment_date=d
 and tsrange(d+r.start_time,d+r.start_time+r.duration_minutes*interval '1 minute','[)') && tsrange(d+t,d+t+dur*interval '1 minute','[)'))
 and not exists(select 1 from pintart_private.portal_waitlist w cross join lateral unnest(case when cardinality(w.offer_times)>0 then w.offer_times else array[to_char(w.offer_time,'HH24:MI')] end) ot
 where w.status='Ofertada' and w.expires_at>now() and coalesce(w.offer_date,w.desired_date)=d and w.client_id is distinct from cid
 and tsrange(d+ot::time,d+ot::time+w.offer_duration*interval '1 minute','[)') && tsrange(d+t,d+t+dur*interval '1 minute','[)'))
$function$;

CREATE OR REPLACE FUNCTION pintart_private.portal_dispatch(action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid := (select auth.uid()); cid text; p jsonb; v integer; d date; t time; sid text;
  quote jsonb; duration integer; price numeric; req pintart_private.portal_requests%rowtype; result jsonb;
  appt_id text; ref text; ref_title text; auto_result jsonb; required_amount numeric := 0; admin_action boolean := action in ('admin_list','admin_decide');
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
      'services',coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'name',s.name,'category',s.category,'price',coalesce((select pr.price from pintart_core.price_revisions pr where pr.service_id=s.id and pr.effective_date<=(now() at time zone 'America/Sao_Paulo')::date order by pr.effective_date desc limit 1),s.base_price),
        'duration',s.duration_minutes,'description',left(coalesce((select j->>'description' from jsonb_array_elements(p->'services') j where j->>'id'=s.id),''),1200),
        'approval_mode',pintart_private.portal_approval_mode(p,s.id),'category_order',pintart_private.portal_category_order(p,s.id),
        'photos',coalesce((select jsonb_agg(f.item order by f.ordinal) from
          (select jsonb_build_object('id',g.row_id,'title',left(g.attributes->>'name',150),'image',left(g.attributes->>'image',2000)) item,g.ordinal
           from pintart_core.flex_records g where g.collection='gallery' and g.attributes->>'serviceId'=s.id and coalesce(g.attributes->>'galleryRole','')<>'inspiration' and g.attributes->'active'='true'::jsonb
           and g.attributes->>'image'~'^https://[^[:space:]]+$' order by g.ordinal limit 12) f),'[]'::jsonb)) || pintart_private.catalog_addon_config(p,s.id,(now() at time zone 'America/Sao_Paulo')::date) order by pintart_private.portal_category_order(p,s.id),s.category,s.name)
        from pintart_core.services s where s.active and pintart_private.portal_category_visible(p,s.id)),'[]'::jsonb));
  elsif action='mine' then
    return jsonb_build_object('cashback',(select cashback from pintart_core.clients where id=cid),
      'appointments',coalesce((select jsonb_agg(x order by x->>'date' desc,x->>'time' desc) from
        (select jsonb_build_object('id',a.id,'service',s.name,'date',a.appointment_date,'time',to_char(a.start_time,'HH24:MI'),'price',a.price,'status',a.status) x
         from pintart_core.appointments a join pintart_core.services s on s.id=a.service_id where a.client_id=cid
         order by a.appointment_date desc,a.start_time desc limit 100) q),'[]'::jsonb),
      'requests',coalesce((select jsonb_agg(x order by x->>'created_at' desc) from
        (select jsonb_build_object('id',r.id,'service',r.service_name,'date',r.appointment_date,'time',to_char(r.start_time,'HH24:MI'),'price',r.price,'status',r.status,'addons',coalesce((select jsonb_agg(z-array['recipe','kit']) from jsonb_array_elements(r.addons) z),'[]'::jsonb),'created_at',r.created_at) x
         from pintart_private.portal_requests r where r.client_id=cid order by r.created_at desc limit 100) q),'[]'::jsonb));
  elsif action in ('slots','request') then
    if action='request' and pintart_private.online_booking_blocked(p,cid) then raise exception 'Horário indisponível. Atualize as vagas.' using errcode='22023';end if;
    sid:=args->>'service_id'; d:=(args->>'date')::date;
    quote:=pintart_private.portal_quote_addons(p,cid,sid,d,args->'addons');
    duration:=(quote->>'duration')::integer; price:=(quote->>'price')::numeric;
    if action='slots' then
      if pintart_private.online_booking_blocked(p,cid) then return (quote-'addons')||jsonb_build_object('slots','[]'::jsonb);end if;
      if not pintart_private.priority_allows_new(p,cid,d) then
        return (quote-'addons')||jsonb_build_object('slots','[]'::jsonb,'priority_limited',true,'release_date',d-pintart_private.priority_release_days(p));
      end if;
      select coalesce(jsonb_agg(to_char(x,'HH24:MI') order by x),'[]'::jsonb) into result
      from pintart_private.work_slot_starts(p,d,duration) x
      where pintart_private.portal_slot_bookable(p,cid,d,x::time,duration);
      return (quote-'addons')||jsonb_build_object('slots',result);
    end if;
    if coalesce(args->>'time','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'Horário inválido.' using errcode='22023'; end if;
    t:=(args->>'time')::time;
    -- Honor an already issued offer if the preference rules were edited later.
    if not pintart_private.priority_allows_new(p,cid,d) and not exists(
      select 1 from pintart_private.portal_waitlist w where w.client_id=cid
        and w.service_id=sid and coalesce(w.offer_date,w.desired_date)=d and w.offer_time=t and w.offer_duration=duration
        and w.offer_price=price and w.status='Ofertada' and w.expires_at>now()
        and pintart_private.wait_enabled(p)
    ) then raise exception 'Data em janela de preferência para clientes recorrentes. Consulte a lista de espera.' using errcode='22023'; end if;
    if not coalesce(pintart_private.portal_slot_bookable(p,cid,d,t,duration),false) then raise exception 'Horário indisponível. Atualize as vagas.' using errcode='22023'; end if;
    if args->>'price' is null or args->>'duration' is null or (args->>'price')::numeric<>price or (args->>'duration')::integer<>duration then
      raise exception 'Preço ou duração atualizado. Consulte os horários novamente.' using errcode='22023';
    end if;
    if (select count(*) from pintart_private.portal_requests r where r.client_id=cid and r.status='Solicitado' and r.appointment_date>= (now() at time zone 'America/Sao_Paulo')::date)>=3 then
      raise exception 'Você já tem três solicitações pendentes. Aguarde o retorno.' using errcode='22023';
    end if;
    if (select count(*) from pintart_private.portal_requests r where r.client_id=cid and r.created_at>now()-interval '24 hours')>=10 then
      raise exception 'Limite de solicitações atingido. Tente amanhã.' using errcode='22023';
    end if;
    ref:=nullif(args->>'inspiration_id','');
    if ref is not null then ref_title:=pintart_private.portal_inspiration(sid,ref,cid);
      if ref_title is null then raise exception 'A inspiração não corresponde a este serviço ou não está mais publicada. Atualize o catálogo.' using errcode='22023';end if;
    end if;
    insert into pintart_private.portal_requests(owner_uid,client_id,service_id,service_name,appointment_date,start_time,duration_minutes,price,inspiration_id,inspiration_title,addons,reminder_text)
    values(uid,cid,sid,quote->>'name',d,t,duration,price,ref,ref_title,quote->'addons',pintart_private.portal_reminder(p,sid,args->'reminder_ack')) returning * into req;
    auto_result:=pintart_private.portal_auto_confirm(req.id);
    return coalesce(auto_result,jsonb_build_object('id',req.id,'status',req.status,'confirmed',false));
  elsif action='cancel' then
    update pintart_private.portal_requests r set status='Cancelado',decided_at=now(),decided_by=uid
      where r.id=(args->>'id')::uuid and r.client_id=cid and r.status='Solicitado';
    if not found then raise exception 'Solicitação não encontrada ou já finalizada.' using errcode='22023'; end if;
    return jsonb_build_object('status','Cancelado');
  elsif action='admin_list' then
    return coalesce((select jsonb_agg(x order by x->>'date',x->>'time') from
      (select jsonb_build_object('id',r.id,'client',coalesce(c.name,'Cadastro indisponível'),'service',r.service_name,'date',r.appointment_date,'time',to_char(r.start_time,'HH24:MI'),
        'duration',r.duration_minutes,'price',r.price,'status',r.status,'inspiration_title',r.inspiration_title,'addons',r.addons,'reminder_text',r.reminder_text,'requires_review',coalesce(c.no_show_count>=coalesce((p#>>'{settings,maxNoShow}')::integer,3),true)) x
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
    quote:=pintart_private.portal_quote_addons(p,req.client_id,req.service_id,req.appointment_date,req.addons);
    duration:=(quote->>'duration')::integer; price:=(quote->>'price')::numeric;
    if duration<>req.duration_minutes or price<>req.price or quote->'addons' is distinct from req.addons then raise exception 'Preço ou duração mudou. Recuse e solicite um novo pedido.' using errcode='22023'; end if;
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
      'extras',0,'notes','Solicitação do portal'||case when req.inspiration_title is not null then ' · Inspiração: '||req.inspiration_title else '' end,'inspiration',coalesce(req.inspiration_id,''),'addons',req.addons,'reminderText',req.reminder_text)||case when required_amount>0 then jsonb_build_object('portalSignalRequired',required_amount) else '{}'::jsonb end));
    update public.pintart_state set payload=p,version=v+1 where id=1 and version=v;
    if not found then raise exception 'Painel desatualizado.' using errcode='40001'; end if;
    update pintart_private.portal_requests set status='Aprovado',appointment_id=appt_id,decided_at=now(),decided_by=uid where id=req.id;
    return jsonb_build_object('status','Aprovado','appointment_id',appt_id,'awaiting_signal',required_amount>0);
  end if;
  raise exception 'Operação inválida.' using errcode='22023';
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.portal_gateway(action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare cid text; result jsonb; p jsonb; d date; sid text; reqs jsonb; revised jsonb; t jsonb; alt text; deadline jsonb; sv pintart_core.services%rowtype; cl pintart_core.clients%rowtype;
begin
 if jsonb_typeof(args) is distinct from 'object' or octet_length(args::text)>12000 then raise exception 'Dados inválidos.' using errcode='22023';end if;
 if action='admin_events' then
 if auth.uid() is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Segundo fator administrativo obrigatório.' using errcode='42501';end if;
 return coalesce((select jsonb_agg(x order by x->>'created_at' desc) from (select jsonb_build_object('id',e.id,'client',coalesce(c.name,'Cliente'),'client_id',e.client_id,'title',e.title,'message',e.message,'created_at',e.created_at) x from pintart_private.portal_activity e left join pintart_core.clients c on c.id=e.client_id order by e.created_at desc limit 250) z),'[]'::jsonb);
 end if;
 if action='admin_product_metrics' then return pintart_private.portal_product_report(args);end if;
 if action='product_event' then return pintart_private.portal_record_product(pintart_private.portal_identity(),args);end if;
 if action='admin_acceptances' then
  if auth.uid() is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Segundo fator administrativo obrigatório.' using errcode='42501';end if;
  return coalesce((select jsonb_agg(q.item order by q.item->>'accepted_at' desc) from
    (select jsonb_build_object('name',c.name,'kind',a.kind,'content',a.content,'accepted_at',a.accepted_at) item from pintart_private.portal_acknowledgments a join pintart_core.clients c on c.id=a.client_id where (args->>'client_id' is null or c.id=args->>'client_id') order by a.accepted_at desc limit 250) q),'[]'::jsonb);
 end if;
 if action in ('requirements','accept_requirements','slots','request','wait_join','wait_accept','change_slots','change_request') then
  cid:=pintart_private.portal_identity();
  if cid is null then raise exception 'Acesso negado.' using errcode='42501';end if;
  if action in ('slots','request','wait_join','wait_accept','change_request') then perform 1 from pintart_private.state_head where id=1 for update;else perform 1 from pintart_private.state_head where id=1 for share;end if;
  if action in ('request','wait_accept','change_request') and (action<>'change_request' or args->>'kind'='reschedule') then
   select payload into strict p from public.pintart_state where id=1;
   if pintart_private.online_booking_blocked(p,cid) then
    if action='wait_accept' then raise exception 'Oferta indisponível ou expirada.' using errcode='22023';end if;
    if action='change_request' then raise exception 'Novo horário indisponível.' using errcode='22023';end if;
    raise exception 'Horário indisponível. Atualize as vagas.' using errcode='22023';
   end if;
  end if;
  reqs:=pintart_private.portal_requirements(cid);
  if action='requirements' then return reqs;end if;
  if action='accept_requirements' then
   perform pintart_private.portal_accept_items(cid,reqs,args->'accepted');return jsonb_build_object('ok',true);
  end if;
  if jsonb_array_length(reqs)>0 then raise exception 'Leia e confirme os termos e comunicados atualizados antes de agendar.' using errcode='22023';end if;
 end if;
 if action in ('slots','request','wait_join') and nullif(args->>'inspiration_id','') is not null then select payload into p from public.pintart_state where id=1;perform pintart_private.require_inspiration_addons(p,args);end if;
 if action in ('slots','request','wait_accept') then perform pintart_private.refresh_waitlist();end if;
 if action in ('slots','request') then
  d:=(args->>'date')::date;sid:=args->>'service_id';
  select payload into p from public.pintart_state where id=1;
  -- Return a deadline decision before a quote can fail on a shorter maintenance tier.
  if action='slots' then
   select * into sv from pintart_core.services where id=sid and active and pintart_private.portal_category_visible(p,sid);
   select * into cl from pintart_core.clients where id=cid;
   if sv.id is not null and cl.id is not null and pintart_private.service_item(p,sid)->'addonOnly' is distinct from 'true'::jsonb
      and sv.maximum_days>0 and cl.last_visit is not null and d>cl.last_visit+sv.maximum_days then
    deadline:=jsonb_build_object('elapsed_days',d-cl.last_visit,'maximum_days',sv.maximum_days,'last_valid_date',cl.last_visit+sv.maximum_days);
    alt:=pintart_private.maintenance_replacement_id(p,sid,d-cl.last_visit);
    if alt is not null and exists(select 1 from pintart_core.services a where a.id=alt and a.active and a.maximum_days>=d-cl.last_visit and pintart_private.portal_category_visible(p,a.id)) then
     begin
      t:=pintart_private.portal_quote(p,cid,alt,d);
      deadline:=deadline||jsonb_build_object('replacement',jsonb_build_object('id',alt,'name',t->>'name','price',t->'price','duration',t->'duration'));
     exception when sqlstate '22023' then
      -- The candidate must also satisfy the existing online booking rules.
      null;
     end;
    end if;
    return jsonb_build_object('maintenance_deadline',deadline,'replacement',deadline->'replacement','slots','[]'::jsonb);
   end if;
  end if;
  revised:=pintart_private.portal_price_item(sid,d);
  if action='request' and revised is not null and not exists(select 1 from pintart_private.portal_acknowledgments a where a.client_id=cid and a.kind='price' and a.subject_id=revised->>'id' and a.version=revised->>'version') then
   if args->>'price_ack' is distinct from revised->>'version' then raise exception 'Confirme a ciência do reajuste programado antes de solicitar o horário.' using errcode='22023';end if;
   insert into pintart_private.portal_acknowledgments(client_id,kind,subject_id,version,content) values(cid,'price',revised->>'id',revised->>'version',revised) on conflict(client_id,kind,subject_id,version) do nothing;
  end if;
 end if;
 result:=pintart_private.portal_loyalty_wait(action,args);
 if action='catalog' then select payload into p from public.pintart_state where id=1; return result||jsonb_build_object('content',pintart_private.portal_content(),'open_months',coalesce(p#>'{settings,openMonths}','["2026-12"]'::jsonb));end if;
 if action='slots' then
  if revised is not null and not exists(select 1 from pintart_private.portal_acknowledgments a where a.client_id=cid and a.kind='price' and a.subject_id=revised->>'id' and a.version=revised->>'version') then result:=result||jsonb_build_object('price_ack',revised);end if;
  if p#>'{settings,group}'='true'::jsonb and jsonb_array_length(coalesce(result->'slots','[]'::jsonb))>0 then
   select coalesce(jsonb_agg(x.time order by x.time),'[]'::jsonb) into t from jsonb_array_elements_text(result->'slots') x(time) where exists(
     select 1 from pintart_core.appointments a where a.appointment_date=d and a.status in ('Pendente','Confirmado')
      and (a.start_time+a.duration_minutes*interval '1 minute'=x.time::time or x.time::time+(result->>'duration')::int*interval '1 minute'=a.start_time));
   if jsonb_array_length(t)=0 then t:=jsonb_build_array(result->'slots'->0);end if;
   result:=result||jsonb_build_object('recommended',t);
  end if;
 end if;
 return result;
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
      'cancel_notice_hours',pintart_private.cancel_notice_hours(p,cid),'can_cancel_direct',x->>'status' in ('Pendente','Confirmado') and (x->>'date')::date+(x->>'time')::time>=(now() at time zone 'America/Sao_Paulo')+make_interval(hours=>pintart_private.cancel_notice_hours(p,cid)),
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
        'price',coalesce((c.revised_quote->>'price')::numeric,a0.price),'duration',coalesce((c.revised_quote->>'duration')::int,a0.duration_minutes),'status',c.status,'created_at',c.created_at,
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
      select j into ap from jsonb_array_elements(p->'appointments') j where j->>'id'=a.id;
      q:=pintart_private.reschedule_quote(p,r.client_id,ap,r.new_date);
      if (r.revised_quote is not null and r.revised_quote is distinct from q)
        or (r.revised_quote is null and ((q->>'price')::numeric<>a.price or (q->>'duration')::int<>a.duration_minutes))
        or not coalesce(pintart_private.portal_change_slot(p,a.id,r.new_date,r.new_time,(q->>'duration')::int),false)
      then raise exception 'Novo horário, valor ou duração mudou. Recuse e trate manualmente.' using errcode='22023'; end if;
      p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when j->>'id'=a.id then j||jsonb_build_object('service',q->>'service_id','date',r.new_date,'time',to_char(r.new_time,'HH24:MI'),'price',q->'price','duration',q->'duration','addons',q->'addons') else j end order by ord) from jsonb_array_elements(p->'appointments') with ordinality as items(j,ord)));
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
    if coalesce(args->>'kind','signal') not in ('full','signal') then raise exception 'Tipo de Pix inválido.' using errcode='22023';end if;
    amount:=case when args->>'kind'='full' then a.price-pintart_private.cashback_discount(ap) when required>0 then required else round((a.price-pintart_private.cashback_discount(ap))*(p#>>'{settings,signal}')::numeric/100,2) end;
    if amount<=0 or amount>a.price-pintart_private.cashback_discount(ap) then raise exception 'Valor do sinal indisponível. Consulte o estúdio.' using errcode='22023'; end if;
    return jsonb_build_object('amount',amount,'pixKey',p#>>'{settings,pix}','name',p#>>'{settings,pixName}','city',p#>>'{settings,pixCity}','required',required>0,'kind',coalesce(args->>'kind','signal'));
  end if;
  if exists(select 1 from pintart_private.portal_changes c where c.appointment_id=a.id and c.status='Solicitado')
    then raise exception 'Já existe uma solicitação de alteração pendente.' using errcode='22023'; end if;
  k:=case when action='change_slots' then 'reschedule' else args->>'kind' end;
  if coalesce(k,'') not in ('cancel','reschedule') then raise exception 'Operação inválida.' using errcode='22023'; end if;
  if k='reschedule' then
    if pintart_private.online_booking_blocked(p,cid) then
      if action='change_slots' then return jsonb_build_object('slots','[]'::jsonb);end if;
      raise exception 'Novo horário indisponível.' using errcode='22023';
    end if;
    d:=(args->>'date')::date;
    q:=pintart_private.reschedule_quote(p,cid,ap,d);
    if action='change_slots' then
      select coalesce(jsonb_agg(to_char(x,'HH24:MI') order by x),'[]'::jsonb) into out_rows
      from pintart_private.work_slot_starts(p,d,(q->>'duration')::int) x
      where pintart_private.portal_change_slot(p,a.id,d,x::time,(q->>'duration')::int)
       and (d<>a.appointment_date or x::time<>a.start_time);
      return q||jsonb_build_object('slots',out_rows);
    end if;
    if coalesce(args->>'time','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'Horário inválido.' using errcode='22023'; end if;
    if (args->>'confirmed_price')::numeric is distinct from (q->>'price')::numeric or (args->>'confirmed_duration')::int is distinct from (q->>'duration')::int then raise exception 'Confirme novamente o valor e tempo atualizados.' using errcode='22023'; end if;
    t:=(args->>'time')::time;
    if (d=a.appointment_date and t=a.start_time) or not coalesce(pintart_private.portal_change_slot(p,a.id,d,t,(q->>'duration')::int),false)
      then raise exception 'Novo horário indisponível.' using errcode='22023'; end if;
  end if;
  if a.appointment_date+a.start_time < (now() at time zone 'America/Sao_Paulo')+make_interval(hours=>pintart_private.cancel_notice_hours(p,cid)) and (select count(*) from pintart_private.portal_changes c where c.client_id=cid and c.status='Solicitado')>=3
    then raise exception 'Limite de solicitações atingido. Aguarde o estúdio.' using errcode='22023'; end if;
  insert into pintart_private.portal_changes(owner_uid,client_id,appointment_id,kind,old_date,old_time,new_date,new_time,revised_quote)
   values(uid,cid,a.id,k,a.appointment_date,a.start_time,d,t,case when k='reschedule' then q else null end) returning * into r;
  if k='cancel' then q:=pintart_private.portal_auto_cancel(a.id,r.id);if q is not null then return q;end if;end if;
  if k='reschedule' then q:=pintart_private.portal_auto_reschedule(a.id,r.id);if q is not null then return q;end if;end if;
  return jsonb_build_object('id',r.id,'status',r.status,'kind',r.kind);
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.manual_wait_candidates(p jsonb, w pintart_private.portal_waitlist, dur integer)
 RETURNS text[]
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select coalesce(array_agg(to_char(t,'HH24:MI') order by t),'{}'::text[])
 from pintart_private.work_slot_starts(p,w.desired_date,dur) x(t)
 where not pintart_private.online_booking_blocked(p,w.client_id)
 and (cardinality(w.desired_times)=0 or to_char(t,'HH24:MI')=any(w.desired_times))
 and (w.desired_time is null or t::time=w.desired_time)
 and (w.period='any' or w.period='morning' and t::time<'12:00'::time or w.period='afternoon' and t::time>='12:00'::time)
 and pintart_private.portal_slot_available(p,w.desired_date,t::time,dur)
 and not exists(select 1 from pintart_private.portal_requests r where r.status='Solicitado' and r.appointment_date=w.desired_date
 and tsrange(r.appointment_date+r.start_time,r.appointment_date+r.start_time+r.duration_minutes*interval '1 minute','[)') && tsrange(t,t+dur*interval '1 minute','[)'))
 and not exists(select 1 from pintart_private.portal_waitlist o cross join lateral unnest(case when cardinality(o.offer_times)>0 then o.offer_times else array[to_char(o.offer_time,'HH24:MI')] end) z(ot)
 where o.id is distinct from w.id and o.status='Ofertada' and o.expires_at>now() and coalesce(o.offer_date,o.desired_date)=w.desired_date
 and (o.client_id=w.client_id or tsrange(coalesce(o.offer_date,o.desired_date)+z.ot::time,coalesce(o.offer_date,o.desired_date)+z.ot::time+o.offer_duration*interval '1 minute','[)') && tsrange(t,t+dur*interval '1 minute','[)')))
$function$;

CREATE OR REPLACE FUNCTION pintart_private.refresh_waitlist()
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare p jsonb; w pintart_private.portal_waitlist%rowtype; candidate pintart_private.portal_waitlist%rowtype; n pintart_private.relationship_notices%rowtype; d date; q jsonb; choices text[]; chosen time; expiry timestamptz; count_offers integer:=0; today date:=(now() at time zone 'America/Sao_Paulo')::date;
begin
 perform 1 from pintart_private.state_head where id=1 for update;
 select payload into strict p from public.pintart_state where id=1;
 -- A declined/expired opportunity must not be repeatedly offered to the same person.
 update pintart_private.portal_waitlist set status='Expirada' where status='Ofertada' and (expires_at<=now() or pintart_private.online_booking_blocked(p,client_id) or not pintart_private.wait_enabled(p) or coalesce(offer_date,desired_date)+offer_time<=now() at time zone 'America/Sao_Paulo');
 update pintart_private.portal_waitlist set status='Expirada' where status='Aguardando'
 and not exists(select 1 from unnest(case when cardinality(desired_dates)>0 then desired_dates else array[desired_date] end) dd where dd>=today and (desired_time is null or dd+desired_time>now() at time zone 'America/Sao_Paulo'));
 if not pintart_private.wait_enabled(p) then return 0;end if;
 -- Revalidate the whole offer, including alternative dates, before giving priority.
 for w in select * from pintart_private.portal_waitlist where status='Ofertada' order by created_at,id loop
  if not exists(select 1 from unnest(case when cardinality(w.offer_times)>0 then w.offer_times else array[to_char(w.offer_time,'HH24:MI')] end) ot
   where pintart_private.portal_slot_bookable(p,w.client_id,coalesce(w.offer_date,w.desired_date),ot::time,w.offer_duration)) then
   update pintart_private.portal_waitlist set status='Expirada' where id=w.id;
  end if;
 end loop;
 -- A single compatible slot per waiter; order by original arrival, not newest edits.
 for w in select * from pintart_private.portal_waitlist where status='Aguardando' order by created_at,id for update loop
  if pintart_private.online_booking_blocked(p,w.client_id) or not pintart_private.portal_owner_ok(w.client_id,w.owner_uid) or not pintart_private.portal_category_visible(p,w.service_id)
   or exists(select 1 from pintart_private.portal_waitlist other where other.client_id=w.client_id and other.status='Ofertada' and other.expires_at>now())
   or w.reminder_text is distinct from coalesce(pintart_private.service_item(p,w.service_id)->>'addonReminder','') then continue;end if;
  for d in select distinct dd from unnest(case when cardinality(w.desired_dates)>0 then w.desired_dates else array[w.desired_date] end) dd where dd>=today order by dd loop
   begin
    q:=pintart_private.portal_quote_addons(p,w.client_id,w.service_id,d,w.addons);
   exception when invalid_parameter_value or invalid_text_representation or datetime_field_overflow then continue;end;
   candidate:=w;candidate.desired_date:=d;
   choices:=pintart_private.manual_wait_candidates(p,candidate,(q->>'duration')::int);
   if cardinality(choices)=0 then continue;end if;
   chosen:=choices[1]::time;
   expiry:=least(now()+make_interval(mins=>least(1440,greatest(5,coalesce((p#>>'{settings,waitMinutes}')::integer,45)))),(d+chosen) at time zone 'America/Sao_Paulo');
   if expiry<=now() then continue;end if;
   update pintart_private.portal_waitlist set status='Ofertada',offer_date=d,offer_time=chosen,offer_times=array[to_char(chosen,'HH24:MI')],offer_price=(q->>'price')::numeric,offer_duration=(q->>'duration')::int,expires_at=expiry,offered_by=null where id=w.id;
   insert into pintart_private.relationship_notices(event_key,kind,client_id,subject_id,slot,due_on,expires_at)
   values('wait:'||w.id::text||':'||extract(epoch from expiry)::text,'wait_offer',w.client_id,w.id::text,d+chosen,d,expiry)
   on conflict(event_key) do nothing returning * into n;
   if found then perform pintart_private.enqueue_vacancy_email(n);end if;
   count_offers:=count_offers+1;exit;
  end loop;
 end loop;
 return count_offers;
end
$function$;

CREATE OR REPLACE FUNCTION pintart_private.portal_loyalty_wait(action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=(select auth.uid()); cid text; p jsonb; v integer; base jsonb; rows jsonb; rows2 jsonb;
 w pintart_private.portal_waitlist%rowtype; cr pintart_private.cashback_requests%rowtype;
 a pintart_core.appointments%rowtype; ap jsonb; q jsonb; d date; sid text; period text; wanted time; amt numeric; cap numeric;
 wanted_times text[]; options text[]; candidates text[]; choice text; op text; days date[]; day_choice date; ref text; memo text; primary_date date; 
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
     select jsonb_build_object('id',w0.id,'service',coalesce(s.name,'Serviço indisponível'),'date',w0.desired_date,'desired_dates',to_jsonb(case when cardinality(w0.desired_dates)>0 then w0.desired_dates else array[w0.desired_date] end),'note',w0.note,'offer_date',coalesce(w0.offer_date,w0.desired_date),'period',w0.period,'desired_time',to_char(w0.desired_time,'HH24:MI'),
       'status',case when w0.status='Ofertada' and (w0.expires_at<=now() or pintart_private.online_booking_blocked(p,cid) or not pintart_private.wait_enabled(p)) then 'Expirada' else w0.status end,
       'addons',w0.addons,'desired_times',to_jsonb(w0.desired_times),'offer_times',case when pintart_private.online_booking_blocked(p,cid) and w0.status='Ofertada' then '[]'::jsonb else to_jsonb(w0.offer_times) end,'manual',w0.offered_by is not null,'request_id',w0.request_id,'offer_time',case when pintart_private.online_booking_blocked(p,cid) and w0.status='Ofertada' then null else to_char(w0.offer_time,'HH24:MI') end,'offer_price',w0.offer_price,'expires_at',w0.expires_at,'created_at',w0.created_at) x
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
       perform pintart_private.refresh_waitlist();
       return jsonb_build_object('status','Retirada');
     end if;
     if not pintart_private.wait_enabled(p) then raise exception 'Lista de espera fechada.' using errcode='22023';end if;
     if not pintart_private.portal_owner_ok(w.client_id,w.owner_uid) then raise exception 'Cadastro da cliente indisponível.' using errcode='22023';end if;
     d:=coalesce(nullif(args->>'date','')::date,w.offer_date,w.desired_date);
     q:=pintart_private.portal_quote_addons(p,w.client_id,w.service_id,d,w.addons);
     -- Explicit alternative offers can differ from the customer's preference.
     w.desired_date:=d; w.desired_time:=null; w.desired_times:='{}';w.period:='any';
     candidates:=pintart_private.manual_wait_candidates(p,w,(q->>'duration')::integer);
     if op='options' then return jsonb_build_object('times',to_jsonb(candidates),'duration',q->'duration','price',q->'price');end if;
     options:=pintart_private.wait_time_array(args->'times');
     if cardinality(options)<1 or not options <@ candidates then raise exception 'Selecione apenas horários disponíveis. Atualize as opções.' using errcode='22023';end if;
     -- Master-approved proposals apply only to these named times, price and duration.
     update pintart_private.portal_waitlist set status='Ofertada',offer_date=d,offer_times=options,offer_time=options[1]::time,
       offer_duration=(q->>'duration')::int,offer_price=(q->>'price')::numeric,offered_by=uid,
       expires_at=least(now()+make_interval(mins=>least(1440,greatest(5,coalesce((p#>>'{settings,waitMinutes}')::integer,45)))),
         (w.desired_date+options[1]::time) at time zone 'America/Sao_Paulo') where id=w.id;
     return jsonb_build_object('status','Ofertada');
   end if;
   select coalesce(jsonb_agg(x order by x->>'created_at'),'[]'::jsonb) into rows from (
     select jsonb_build_object('id',w0.id,'client',coalesce(c.name,'Cadastro indisponível'),'service',coalesce(s.name,'Serviço indisponível'),
       'date',w0.desired_date,'desired_dates',to_jsonb(case when cardinality(w0.desired_dates)>0 then w0.desired_dates else array[w0.desired_date] end),'note',w0.note,'offer_date',coalesce(w0.offer_date,w0.desired_date),'period',w0.period,'desired_time',to_char(w0.desired_time,'HH24:MI'),'status',w0.status,
       'segment',case when pintart_private.client_recurring(w0.client_id,today+1) then 'recurring' else 'new' end,'offer_time',to_char(w0.offer_time,'HH24:MI'),
       'addons',w0.addons,'desired_times',to_jsonb(w0.desired_times),'offer_times',to_jsonb(w0.offer_times),'manual',w0.offered_by is not null,'request_id',w0.request_id,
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
   primary_date:=d;
   memo:=trim(coalesce(args->>'note',''));if length(memo)>500 then raise exception 'Observação de até 500 caracteres.' using errcode='22023';end if;
   ref:=nullif(args->>'inspiration_id','');
   if ref is not null and pintart_private.portal_inspiration(sid,ref,cid) is null then raise exception 'Inspiração indisponível para este serviço.' using errcode='22023';end if;
   if args ? 'desired_dates' then
     if jsonb_typeof(args->'desired_dates') is distinct from 'array' or jsonb_array_length(args->'desired_dates')>6 then raise exception 'Selecione até seis datas.' using errcode='22023';end if;
     if exists(select 1 from jsonb_array_elements_text(args->'desired_dates') x where x is null or x !~ '^\d{4}-\d{2}-\d{2}$') then raise exception 'Data inválida.' using errcode='22023';end if;
     select array_agg(distinct dd order by dd) into days from (select primary_date dd union all select x::date from jsonb_array_elements_text(args->'desired_dates') x) z;
   else days:=array[primary_date];end if;
   if cardinality(days)>6 then raise exception 'Selecione até seis datas.' using errcode='22023';end if;
   foreach day_choice in array days loop
     d:=day_choice;
     q:=pintart_private.portal_quote_addons(p,cid,sid,d,args->'addons');
   wanted_times:=pintart_private.wait_time_array(coalesce(args->'desired_times','[]'::jsonb));
   if cardinality(wanted_times)>0 and period<>'any' then raise exception 'Selecione horários específicos ou um período.' using errcode='22023';end if;
   if cardinality(wanted_times)>0 and nullif(args->>'desired_time','') is not null then raise exception 'Escolha um formato de horário.' using errcode='22023';end if;
   foreach choice in array wanted_times loop
     if d+choice::time<=now() at time zone 'America/Sao_Paulo' or not pintart_private.slot_fits_work_period(p,d,choice::time,(q->>'duration')::int,true)
     then raise exception 'Escolha horários futuros dentro do expediente, em intervalos de 30 minutos.' using errcode='22023';end if;
   end loop;
   if nullif(args->>'desired_time','') is not null then
    if period<>'any' or (args->>'desired_time')!~'^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'Horário desejado inválido.' using errcode='22023';end if;
    wanted:=(args->>'desired_time')::time;
    if d+wanted<=now() at time zone 'America/Sao_Paulo' or not pintart_private.slot_fits_work_period(p,d,wanted,(q->>'duration')::int,true) then raise exception 'Escolha um horário futuro de atendimento, em intervalos de 30 minutos.' using errcode='22023';end if;
   end if;
   end loop;
   d:=primary_date;
   q:=pintart_private.portal_quote_addons(p,cid,sid,d,args->'addons');
   w.client_id:=cid;w.desired_date:=d;w.desired_times:=wanted_times;w.desired_time:=wanted;w.period:=period;
   if pintart_private.priority_allows_new(p,cid,d) and cardinality(pintart_private.manual_wait_candidates(p,w,(q->>'duration')::int))>0 then
    raise exception 'Ainda há horário disponível nesta data. Agende diretamente na agenda.' using errcode='22023';
   end if;
   if (select count(*) from pintart_private.portal_waitlist where status in ('Aguardando','Ofertada'))>=200
     or (select count(*) from pintart_private.portal_waitlist where client_id=cid and status in ('Aguardando','Ofertada'))>=3
     or (select count(*) from pintart_private.portal_waitlist where client_id=cid and created_at>now()-interval '24 hours')>=10
     then raise exception 'Limite de inscrições atingido. Aguarde as ofertas.' using errcode='22023'; end if;
   perform pintart_private.refresh_waitlist();
   select * into w from pintart_private.portal_waitlist where client_id=cid and service_id=sid and desired_date=d and status in ('Aguardando','Ofertada') for update;
   if found then
     if w.status='Ofertada' then raise exception 'Já existe uma oferta para esta data. Responda ou retire a inscrição.' using errcode='22023';end if;
     update pintart_private.portal_waitlist set period=args->>'period',desired_time=wanted,desired_times=wanted_times,desired_dates=days,note=memo,inspiration_id=ref,addons=coalesce((select jsonb_agg(jsonb_build_object('id',j->>'id','qty',j->'qty') order by j->>'id') from jsonb_array_elements(coalesce(args->'addons','[]'::jsonb)) j),'[]'::jsonb),reminder_text=pintart_private.portal_reminder(p,sid,args->'reminder_ack') where id=w.id;
   else
     insert into pintart_private.portal_waitlist(owner_uid,client_id,service_id,desired_date,period,desired_time,desired_times,desired_dates,note,inspiration_id,addons,reminder_text) values(uid,cid,sid,d,period,wanted,wanted_times,days,memo,ref,coalesce((select jsonb_agg(jsonb_build_object('id',j->>'id','qty',j->'qty') order by j->>'id') from jsonb_array_elements(coalesce(args->'addons','[]'::jsonb)) j),'[]'::jsonb),pintart_private.portal_reminder(p,sid,args->'reminder_ack')) returning * into w;
   end if;
   perform pintart_private.refresh_waitlist();
   select * into w from pintart_private.portal_waitlist where id=w.id;
   return jsonb_build_object('id',w.id,'status',w.status);
 elsif action='wait_accept' then
   if pintart_private.online_booking_blocked(p,cid) then raise exception 'Oferta indisponível ou expirada.' using errcode='22023';end if;
   if not pintart_private.wait_enabled(p) then raise exception 'Lista de espera fechada.' using errcode='22023'; end if;
   select * into w from pintart_private.portal_waitlist where id=(args->>'id')::uuid and client_id=cid for update;
   if w.id is null or w.status<>'Ofertada' or w.expires_at<=now() then raise exception 'Oferta indisponível ou expirada.' using errcode='22023'; end if;
   d:=coalesce(w.offer_date,w.desired_date);
   if (args ? 'offer_date' and (args->>'offer_date')::date is distinct from d) or (not(args ? 'offer_date') and d<>w.desired_date)
   then raise exception 'A data da oferta mudou. Atualize a lista antes de confirmar.' using errcode='22023';end if;
   q:=pintart_private.portal_quote_addons(p,cid,w.service_id,d,w.addons);
   w.desired_date:=d;
   choice:=coalesce(nullif(args->>'time',''),to_char(w.offer_time,'HH24:MI'));
   if choice is null or choice !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or not choice=any(case when cardinality(w.offer_times)>0 then w.offer_times else array[to_char(w.offer_time,'HH24:MI')] end) then raise exception 'Escolha um horário oferecido.' using errcode='22023';end if;
   if w.offered_by is not null then
     if not exists(select 1 from pintart_private.admins where user_id=w.offered_by) then raise exception 'Oferta precisa de nova avaliação.' using errcode='22023';end if;
     w.desired_time:=null;w.desired_times:='{}';w.period:='any';
     if not choice=any(pintart_private.manual_wait_candidates(p,w,(q->>'duration')::int)) then raise exception 'Este horário não está mais disponível. Solicite nova oferta.' using errcode='22023';end if;
   end if;
   w.offer_time:=choice::time;
   if (q->>'price')::numeric<>w.offer_price or (q->>'duration')::integer<>w.offer_duration
     or not coalesce(pintart_private.portal_slot_available(p,w.desired_date,w.offer_time,w.offer_duration),false)
     or exists(select 1 from pintart_private.portal_requests r where r.status='Solicitado' and r.appointment_date=w.desired_date
       and tsrange(r.appointment_date+r.start_time,r.appointment_date+r.start_time+r.duration_minutes*interval '1 minute','[)')
        && tsrange(w.desired_date+w.offer_time,w.desired_date+w.offer_time+w.offer_duration*interval '1 minute','[)'))
     then raise exception 'Vaga ou preço mudou. Atualize a lista de espera.' using errcode='22023'; end if;
   if coalesce(args->>'confirmed_price','') !~ '^[0-9]+([.][0-9]{1,2})?$' then raise exception 'Confirme o valor exibido na oferta.' using errcode='22023';end if;
   if (args->>'confirmed_price')::numeric is distinct from w.offer_price then raise exception 'O valor da oferta mudou. Atualize a lista antes de confirmar.' using errcode='22023';end if;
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
   base:=pintart_private.portal_dispatch('request',jsonb_build_object('service_id',w.service_id,'date',w.desired_date,'time',to_char(w.offer_time,'HH24:MI'),'price',w.offer_price,'duration',w.offer_duration,'addons',w.addons,'reminder_ack',w.reminder_text=coalesce(pintart_private.service_item(p,w.service_id)->>'addonReminder',''),'inspiration_id',case when pintart_private.portal_inspiration(w.service_id,w.inspiration_id,cid) is not null then w.inspiration_id else null end));
   update pintart_private.portal_waitlist set status='Aceita',request_id=(base->>'id')::uuid where id=w.id;
   return jsonb_build_object('status','Aceita','request_id',base->>'id','confirmed',coalesce((base->>'confirmed')::boolean,false),'awaiting_signal',coalesce((base->>'awaiting_signal')::boolean,false));
 end if;
 raise exception 'Operação inválida.' using errcode='22023';
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.slot_alert_eligible(cid text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select exists(select 1 from pintart_core.clients c join pintart_core.record_shape r on r.collection='clients' and r.row_id=c.id
 where c.id=cid and r.extras->'slotAlerts'='true'::jsonb and r.extras->'onlineBookingBlocked' is distinct from 'true'::jsonb and not (r.extras ? 'archivedAt'))
$function$;

CREATE OR REPLACE FUNCTION pintart_private.enqueue_vacancy_email(n pintart_private.relationship_notices)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
 begin
  if n.kind not in ('wait_offer','slot_available') or not pintart_private.email_eligible(n.client_id,false)
    or exists(select 1 from pintart_core.record_shape r where r.collection='clients' and r.row_id=n.client_id and r.extras->'onlineBookingBlocked'='true'::jsonb) then return;end if;
  insert into pintart_private.email_outbox(event_key,kind,client_id,recipient_hash,slot,expires_at)
  select 'vacancy:'||n.event_key,n.kind,c.id,encode(sha256(convert_to(c.email,'UTF8')),'hex'),n.slot,n.expires_at from pintart_core.clients c where c.id=n.client_id
  on conflict(event_key) do nothing;
 end
$function$;

CREATE OR REPLACE FUNCTION pintart_private.relationship_notice_valid(n pintart_private.relationship_notices)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare c pintart_core.clients%rowtype; a pintart_core.appointments%rowtype; t date:=(now() at time zone 'America/Sao_Paulo')::date;
begin
 if n.withdrawn_at is not null or n.expires_at<=now() then return false;end if;
 select * into c from pintart_core.clients where id=n.client_id;
 if not found then return false;end if;
 if n.kind in ('wait_offer','slot_available') and exists(select 1 from pintart_core.record_shape r where r.collection='clients' and r.row_id=c.id and r.extras->'onlineBookingBlocked'='true'::jsonb) then return false;end if;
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
  return exists(select 1 from pintart_private.portal_waitlist w where w.id::text=n.subject_id and w.client_id=c.id and w.status='Ofertada' and w.expires_at>now() and coalesce(w.offer_date,w.desired_date)+w.offer_time=n.slot and w.expires_at=n.expires_at);
 elsif n.kind='slot_available' then
  return pintart_private.slot_alert_eligible(c.id) and pintart_private.slot_has_availability(pintart_core.reconstruct_state(),n.slot::date,n.slot::time);
 elsif n.kind='payment_due' then
  return coalesce((pintart_private.customer_balance_summary(c.id)->>'overdue')::numeric,0)>0;
 end if;
 return false;
end $function$;
