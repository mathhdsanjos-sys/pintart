-- A fully redeemed service is not a Pix payment.
alter table pintart_core.appointments drop constraint appointments_payment_method_check;
alter table pintart_core.appointments add constraint appointments_payment_method_check check(payment_method in ('Pix','Cartão','Dinheiro','Transferência','Cashback'));
alter table pintart_core.ledger_entries drop constraint ledger_entries_payment_method_check;
alter table pintart_core.ledger_entries add constraint ledger_entries_payment_method_check check(payment_method in ('Pix','Cartão','Dinheiro','Transferência','Cashback'));
create or replace function pintart_private.validate_payload(p jsonb, prior jsonb) returns void
language plpgsql set search_path='' as $$
declare
  k text; r jsonb; l jsonb; old_rec jsonb;
  total integer; distinct_total integer;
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
      or not exists(select 1 from jsonb_array_elements(p->'services') s where s->>'id'=r->>'service') then raise exception 'Reajuste inválido' using errcode='23514'; end if;
    if (r->>'price')::numeric<0 then raise exception 'Preço de reajuste inválido' using errcode='23514'; end if;
  end loop;
  if exists(select 1 from jsonb_array_elements(p->'revisions') x group by x->>'service',x->>'date' having count(*)>1) then raise exception 'Data de reajuste duplicada' using errcode='23514'; end if;

  for r in select value from jsonb_array_elements(p->'ledger') loop
    if not pintart_private.valid_date(r->>'date') or jsonb_typeof(r->'amount') is distinct from 'number'
      or coalesce(r->>'type','') not in ('Entrada','Saída') or coalesce(r->>'status','') not in ('Pago','Pendente','A pagar')
      or coalesce(r->>'method','') not in ('Pix','Cartão','Dinheiro','Transferência','Cashback') then raise exception 'Lançamento financeiro inválido' using errcode='23514'; end if;
    if (r->>'amount')::numeric<0 then raise exception 'Valor financeiro negativo' using errcode='23514'; end if;
    if r->>'method'='Cashback' and (not (r ? 'appointmentId') or (r->>'amount')::numeric<>0) then
      raise exception 'Cashback integral não é pagamento em dinheiro' using errcode='23514'; end if;
    if r ? 'appointmentId' and r ? 'purchaseId' then raise exception 'Lançamento possui duas origens' using errcode='23514'; end if;
    if r ? 'appointmentId' and not exists(select 1 from jsonb_array_elements(p->'appointments') a where a->>'id'=r->>'appointmentId' and a->>'status'='Concluído') then raise exception 'Receita sem atendimento concluído' using errcode='23514'; end if;
    if r ? 'purchaseId' and (r->>'type'<>'Saída' or r->>'status'<>'Pago' or (select count(*) from jsonb_array_elements(p->'movements') m where m->>'type'='Compra' and m->>'purchaseId'=r->>'purchaseId')<>1) then raise exception 'Despesa sem compra correspondente' using errcode='23514'; end if;
  end loop;
  if exists(select 1 from jsonb_array_elements(p->'ledger') x where x ? 'appointmentId' group by x->>'appointmentId' having count(*)>1)
     or exists(select 1 from jsonb_array_elements(p->'ledger') x where x ? 'purchaseId' group by x->>'purchaseId' having count(*)>1) then raise exception 'Lançamento de origem duplicado' using errcode='23514'; end if;

  for r in select value from jsonb_array_elements(p->'movements') loop
    if not pintart_private.valid_date(r->>'date') or jsonb_typeof(r->'qty') is distinct from 'number'
      or coalesce(r->>'type','') not in ('Compra','Abertura','Baixa','Ajuste')
      or not exists(select 1 from jsonb_array_elements(p->'stock') x where x->>'id'=r->>'product') then raise exception 'Movimentação de estoque inválida' using errcode='23514'; end if;
    if r->>'type'<>'Ajuste' and (r->>'qty')::numeric<=0 then raise exception 'Quantidade de movimentação inválida' using errcode='23514'; end if;
    if r ? 'purchaseId' and (r->>'type'<>'Compra' or (select count(*) from jsonb_array_elements(p->'ledger') m_ledger where m_ledger->>'purchaseId'=r->>'purchaseId')<>1) then raise exception 'Compra sem despesa correspondente' using errcode='23514'; end if;
    if r ? 'appointmentId' and not exists(select 1 from jsonb_array_elements(p->'appointments') a where a->>'id'=r->>'appointmentId' and a->>'status'='Concluído') then raise exception 'Baixa sem atendimento correspondente' using errcode='23514'; end if;
  end loop;
  for r in select value from jsonb_array_elements(p->'appointments') loop
    if not pintart_private.valid_date(r->>'date') or coalesce(r->>'time','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
      or jsonb_typeof(r->'duration') is distinct from 'number' or jsonb_typeof(r->'price') is distinct from 'number'
      or jsonb_typeof(r->'extras') is distinct from 'number'
      or coalesce(r->>'status','') not in ('Pendente','Confirmado','Concluído','Cancelado','No show')
      or not exists(select 1 from jsonb_array_elements(p->'clients') c where c->>'id'=r->>'client')
      or not exists(select 1 from jsonb_array_elements(p->'services') s where s->>'id'=r->>'service') then raise exception 'Agendamento inválido' using errcode='23514'; end if;
    if (r->>'duration')::numeric not between 5 and 1440 or mod((r->>'duration')::numeric,1)<>0
      or (r->>'price')::numeric<0 or (r->>'extras')::numeric not between 0 and 10 or mod((r->>'extras')::numeric,1)<>0
      or extract(hour from (r->>'time')::time)*60+extract(minute from (r->>'time')::time)+(r->>'duration')::numeric>1440 then raise exception 'Duração, preço ou reparos inválidos' using errcode='23514'; end if;
    if r->>'status'='Concluído' then
      if jsonb_typeof(r->'cost') is distinct from 'number' or (r->>'cost')::numeric<0
        or not pintart_private.valid_date(r->>'completedAt') or coalesce(r->>'paymentMethod','') not in ('Pix','Cartão','Dinheiro','Transferência','Cashback') then raise exception 'Conclusão sem recebimento/custo válido' using errcode='23514'; end if;
      if r->>'paymentMethod'='Cashback' and (pintart_private.cashback_discount(r)<=0
        or pintart_private.cashback_discount(r)<>(r->>'price')::numeric
        or pintart_private.net_pix_advance(p,r->>'id')<>0) then
        raise exception 'Quitação integral em cashback inválida' using errcode='23514'; end if;
      if pintart_private.cashback_discount(r)>0 and pintart_private.cashback_discount(r)=(r->>'price')::numeric
        and r->>'paymentMethod'<>'Cashback' then raise exception 'Identifique a quitação integral como Cashback' using errcode='23514'; end if;
      select value into l from jsonb_array_elements(p->'ledger') where value->>'appointmentId'=r->>'id';
      if l is null or l->>'type'<>'Entrada' or l->>'status'<>'Pago' or (l->>'amount')::numeric<>(r->>'price')::numeric-pintart_private.cashback_discount(r)-pintart_private.net_pix_advance(p,r->>'id')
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
    select value into r from jsonb_array_elements(p->'appointments') where value->>'id'=old_rec->>'id';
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
      ) and ((r - array['date','time'])<>(old_rec - array['date','time'])
        or old_rec->>'status' not in ('Pendente','Confirmado')
        or not exists(select 1 from pintart_private.portal_changes ch
          where ch.appointment_id=old_rec->>'id' and ch.kind='reschedule' and ch.status='Aprovado'
            and ch.applied_version=(select version+1 from public.pintart_state where id=1)
            and ch.decided_by=(select auth.uid())
            and ch.old_date=(old_rec->>'date')::date and ch.old_time=(old_rec->>'time')::time
            and ch.new_date=(r->>'date')::date and ch.new_time=(r->>'time')::time))
      then raise exception 'Não é permitido substituir os dados originais do agendamento' using errcode='23514'; end if;
    end if;
  end loop;
  for old_rec in select value from jsonb_array_elements(coalesce(prior->'ledger','[]'::jsonb)) where value ? 'appointmentId' or value ? 'purchaseId' loop
    if not exists(select 1 from jsonb_array_elements(p->'ledger') x where x=old_rec) then raise exception 'Lançamento vinculado é imutável' using errcode='23514'; end if;
  end loop;
  for old_rec in select value from jsonb_array_elements(coalesce(prior->'movements','[]'::jsonb)) loop
    if not exists(select 1 from jsonb_array_elements(p->'movements') x where x=old_rec) then raise exception 'Movimentação de estoque registrada é imutável' using errcode='23514'; end if;
  end loop;
end;
$$;


do $test$
declare p jsonb; v integer; basev integer; uid uuid; c uuid:=gen_random_uuid(); d date:=(now() at time zone 'America/Sao_Paulo')::date; req jsonb; draft jsonb;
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
 update public.pintart_state set payload=p,version=basev+1 where id=1;
 set constraints all immediate;execute 'set local role authenticated';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',c,'role','authenticated','aal','aal1')::text,true);
 req:=public.pintart_portal('cashback_request',jsonb_build_object('appointment_id','full_credit_fixture_a','amount',50));
 perform set_config('request.jwt.claims',jsonb_build_object('sub',uid,'role','authenticated','aal','aal2')::text,true);
 perform public.pintart_portal('admin_decide',jsonb_build_object('id',req->>'id','decision','approve','version',basev+1));
 select payload,version into p,v from public.pintart_state where id=1;
 p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when x->>'id'='full_credit_fixture_a' then x||jsonb_build_object('status','Concluído','completedAt',d,'cost',0,'paymentMethod','Cashback') else x end) from jsonb_array_elements(p->'appointments') x));
 p:=jsonb_set(p,'{ledger}',(p->'ledger')||jsonb_build_array(jsonb_build_object('id','full_credit_fixture_l','date',d,'type','Entrada','method','Cashback','status','Pago','amount',0,'appointmentId','full_credit_fixture_a')));
 update public.pintart_state set payload=p,version=v+1 where id=1;
 execute 'reset role';
 if not exists(select 1 from pintart_core.ledger_entries where id='full_credit_fixture_l' and amount=0 and payment_method='Cashback')
 then raise exception 'Fixture: fully redeemed service missing';end if;
 if (select cashback from pintart_core.clients where id='full_credit_fixture_c')<>0 then raise exception 'Fixture: cashback credited on cashback';end if;
 raise exception 'rollback_full_credit_fixture' using errcode='P0002';
 exception when no_data_found then if sqlerrm<>'rollback_full_credit_fixture' then raise;end if;end;
 if (select version from public.pintart_state where id=1)<>basev then raise exception 'Fixture not rolled back';end if;
end $test$;
