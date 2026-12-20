-- Stage 9: authenticated waitlist and cashback approvals.
create table pintart_private.portal_waitlist (
 id uuid primary key default gen_random_uuid(),
 owner_uid uuid not null, client_id text not null,
 service_id text not null, desired_date date not null,
 period text not null check(period in ('morning','afternoon','any')),
 status text not null default 'Aguardando' check(status in ('Aguardando','Ofertada','Aceita','Expirada','Retirada')),
 created_at timestamptz not null default now(), offer_time time, offer_duration integer, offer_price numeric,
 expires_at timestamptz, request_id uuid unique references pintart_private.portal_requests(id),
 check(status<>'Ofertada' or (offer_time is not null and offer_duration is not null and offer_price is not null and expires_at is not null)),
 check((status='Aceita')=(request_id is not null))
);
alter table pintart_private.portal_waitlist enable row level security;
revoke all on table pintart_private.portal_waitlist from public,anon,authenticated;
create unique index portal_wait_active on pintart_private.portal_waitlist(client_id,service_id,desired_date) where status in ('Aguardando','Ofertada');
create index portal_wait_owner on pintart_private.portal_waitlist(owner_uid,created_at desc);
create index portal_wait_queue on pintart_private.portal_waitlist(created_at) where status in ('Aguardando','Ofertada');

create table pintart_private.cashback_requests (
 id uuid primary key default gen_random_uuid(), owner_uid uuid not null, client_id text not null,
 appointment_id text not null references pintart_core.appointments(id), amount numeric not null check(amount>0 and amount=round(amount,2)),
 status text not null default 'Solicitado' check(status in ('Solicitado','Aprovado','Recusado','Retirado')),
 created_at timestamptz not null default now(), decided_at timestamptz, decided_by uuid, applied_version integer,
 check((status='Aprovado')=(applied_version is not null))
);
alter table pintart_private.cashback_requests enable row level security;
revoke all on table pintart_private.cashback_requests from public,anon,authenticated;
create unique index cashback_request_active on pintart_private.cashback_requests(appointment_id) where status in ('Solicitado','Aprovado');
create index cashback_request_owner on pintart_private.cashback_requests(owner_uid,created_at desc);
create index cashback_request_pending on pintart_private.cashback_requests(created_at) where status='Solicitado';

create function pintart_private.cashback_discount(a jsonb) returns numeric
language sql immutable set search_path='' as $$
 select coalesce((a->>'cashbackDiscount')::numeric,0)
$$;
revoke all on function pintart_private.cashback_discount(jsonb) from public,anon,authenticated;
create function pintart_private.cashback_cap(p jsonb,a jsonb,cid text) returns numeric
language sql stable set search_path='' as $$
 select greatest(0,floor(100*least(
   coalesce((select cashback from pintart_core.clients where id=cid),0),
   (a->>'price')::numeric-greatest(pintart_private.net_pix_advance(p,a->>'id'),coalesce((a->>'portalSignalRequired')::numeric,0))
 ))/100)
$$;
revoke all on function pintart_private.cashback_cap(jsonb,jsonb,text) from public,anon,authenticated;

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
      or coalesce(r->>'method','') not in ('Pix','Cartão','Dinheiro','Transferência') then raise exception 'Lançamento financeiro inválido' using errcode='23514'; end if;
    if (r->>'amount')::numeric<0 then raise exception 'Valor financeiro negativo' using errcode='23514'; end if;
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
        or not pintart_private.valid_date(r->>'completedAt') or coalesce(r->>'paymentMethod','') not in ('Pix','Cartão','Dinheiro','Transferência') then raise exception 'Conclusão sem recebimento/custo válido' using errcode='23514'; end if;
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


-- Enforce exact cashback accounting in the same transaction as the canonical write.
-- Existing balances are retained; a new client may carry an imported opening balance.
create function pintart_private.validate_cashback_write() returns trigger
language plpgsql security definer set search_path='' as $$
declare a jsonb; old_a jsonb; c jsonb; old_c jsonb; disc numeric; net numeric; earned numeric; delta numeric; pct numeric:=0;
begin
 if (select auth.uid()) is null or not (select pintart_private.is_admin()) then raise exception 'Acesso negado' using errcode='42501'; end if;
 if new.payload#>'{settings,loyalty}'='true'::jsonb then
   pct:=coalesce((new.payload#>>'{settings,cashback}')::numeric,0);
   if pct not between 0 and 100 then raise exception 'Percentual de cashback inválido' using errcode='23514'; end if;
 end if;
 for a in select value from jsonb_array_elements(new.payload->'appointments') loop
   disc:=pintart_private.cashback_discount(a);
   if a ? 'cashbackDiscount' and (jsonb_typeof(a->'cashbackDiscount') is distinct from 'number' or disc<=0 or disc<>round(disc,2)) then
     raise exception 'Desconto de cashback inválido' using errcode='23514'; end if;
   net:=(a->>'price')::numeric-disc;
   if net<0 or net<greatest(pintart_private.net_pix_advance(new.payload,a->>'id'),coalesce((a->>'portalSignalRequired')::numeric,0)) then
     raise exception 'Desconto, sinal e saldo incompatíveis' using errcode='23514'; end if;
   select value into old_a from jsonb_array_elements(old.payload->'appointments') where value->>'id'=a->>'id';
   if disc>0 and old_a is null then raise exception 'Desconto exige atendimento existente' using errcode='23514'; end if;
 end loop;
 for c in select value from jsonb_array_elements(new.payload->'clients') loop
   select value into old_c from jsonb_array_elements(old.payload->'clients') where value->>'id'=c->>'id';
   if old_c is null then continue; end if;
   delta:=0;
   for a in select value from jsonb_array_elements(new.payload->'appointments') where value->>'client'=c->>'id' loop
     select value into old_a from jsonb_array_elements(old.payload->'appointments') where value->>'id'=a->>'id';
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
 return new;
end $$;
revoke all on function pintart_private.validate_cashback_write() from public,anon,authenticated;
create trigger pintart_cashback_validate_before_update before update on public.pintart_state
 for each row execute function pintart_private.validate_cashback_write();

create function pintart_private.wait_enabled(p jsonb) returns boolean
language sql immutable set search_path='' as $$
 select coalesce(p#>'{settings,portalWait}'='true'::jsonb,false) and coalesce(p#>'{settings,publicOpen}'='true'::jsonb,false)
$$;
revoke all on function pintart_private.wait_enabled(jsonb) from public,anon,authenticated;

-- FIFO by arrival, bounded work. Offers are not appointments; acceptance submits a
-- normal booking request, and an admin must approve it. No outgoing messages.
create function pintart_private.refresh_waitlist() returns integer
language plpgsql security invoker set search_path='' as $$
declare p jsonb; w pintart_private.portal_waitlist%rowtype; q jsonb; dur integer; t time; n integer:=0;
 today date:=(now() at time zone 'America/Sao_Paulo')::date;
 mins integer;
begin
 select payload into strict p from public.pintart_state where id=1 for update;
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
revoke all on function pintart_private.refresh_waitlist() from public,anon,authenticated;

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
    select payload,version into strict p,v from public.pintart_state where id=1 for update;
  else
    select payload,version into strict p,v from public.pintart_state where id=1 for share;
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

create function pintart_private.portal_loyalty_wait(action text,args jsonb) returns jsonb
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
   select payload,version into strict p,v from public.pintart_state where id=1 for update;
 else
   select payload,version into strict p,v from public.pintart_state where id=1 for share;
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
revoke all on function pintart_private.portal_loyalty_wait(text,jsonb) from public,anon,authenticated;
grant execute on function pintart_private.portal_loyalty_wait(text,jsonb) to authenticated;
create or replace function public.pintart_portal(action text,args jsonb default '{}'::jsonb) returns jsonb
language sql security invoker set search_path='' as $$
 select pintart_private.portal_loyalty_wait(action,args)
$$;
revoke all on function public.pintart_portal(text,jsonb) from public,anon,authenticated;
grant execute on function public.pintart_portal(text,jsonb) to authenticated;
select cron.schedule('pintart-waitlist-review','*/10 * * * *','select pintart_private.refresh_waitlist();');
select pintart_private.refresh_waitlist();

-- Isolated tests of FIFO, expiry, identity, approval, refund of discount and net accounting.
do $test$
declare p jsonb; draft jsonb; v integer; basev integer; admin_id uuid; c1 uuid:=gen_random_uuid(); c2 uuid:=gen_random_uuid();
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
   update public.pintart_state set payload=p,version=basev+1 where id=1;v:=basev+1;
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
   update public.pintart_state set payload=p,version=v+1 where id=1;v:=v+1;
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
   aid:=res->>'appointment_id';select payload,version into p,v from public.pintart_state where id=1;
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
   select payload,version into p,v from public.pintart_state where id=1;
   if (select (x->>'cashback')::numeric from jsonb_array_elements(p->'clients') x where x->>'id'='stage9_fixture_b')<>20
      then raise exception 'Fixture: balance not deducted'; end if;
   draft:=jsonb_set(p,'{clients}',(select jsonb_agg(case when x->>'id'='stage9_fixture_b' then x||'{"cashback":50}'::jsonb else x end) from jsonb_array_elements(p->'clients') x));
   begin
     update public.pintart_state set payload=draft,version=v+1 where id=1;
     raise exception 'Fixture: unaudited balance alteration';
   exception when check_violation then null; end;
   perform set_config('request.jwt.claims',jsonb_build_object('sub',c2,'role','authenticated','aal','aal1')::text,true);
   req:=public.pintart_portal('change_request',jsonb_build_object('appointment_id',aid,'kind','cancel'));
   perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
   perform public.pintart_portal('admin_decide',jsonb_build_object('id',req->>'id','decision','approve','version',v));
   select payload,version into p,v from public.pintart_state where id=1;
   if (select (x->>'cashback')::numeric from jsonb_array_elements(p->'clients') x where x->>'id'='stage9_fixture_b')<>50
      then raise exception 'Fixture: discount not restored'; end if;
   perform set_config('request.jwt.claims',jsonb_build_object('sub',c2,'role','authenticated','aal','aal1')::text,true);
   req:=public.pintart_portal('cashback_request',jsonb_build_object('appointment_id',aid2,'amount',10));
   perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
   perform public.pintart_portal('admin_decide',jsonb_build_object('id',req->>'id','decision','approve','version',v));
   select payload,version into p,v from public.pintart_state where id=1;
   p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when x->>'id'=aid2 then x||jsonb_build_object('status','Concluído','cost',0,'completedAt',today,'paymentMethod','Pix') else x end) from jsonb_array_elements(p->'appointments') x));
   p:=jsonb_set(p,'{clients}',(select jsonb_agg(case when x->>'id'='stage9_fixture_b' then x||'{"cashback":44.5}'::jsonb else x end) from jsonb_array_elements(p->'clients') x));
   draft:=jsonb_set(p,'{ledger}',(p->'ledger')||jsonb_build_array(jsonb_build_object('id','stage9_fixture_ledger','date',today,'type','Entrada','status','Pago','method','Pix','amount',100,'appointmentId',aid2)));
   begin
     update public.pintart_state set payload=draft,version=v+1 where id=1;
     raise exception 'Fixture: gross instead of net received';
   exception when check_violation then null; end;
   p:=jsonb_set(p,'{ledger}',(p->'ledger')||jsonb_build_array(jsonb_build_object('id','stage9_fixture_ledger','date',today,'type','Entrada','status','Pago','method','Pix','amount',90,'appointmentId',aid2)));
   update public.pintart_state set payload=p,version=v+1 where id=1;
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
