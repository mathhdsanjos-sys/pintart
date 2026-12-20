-- Stage 8: authenticated customer Pix, auditable appointment changes.
create table pintart_private.portal_changes (
 id uuid primary key default gen_random_uuid(),
 owner_uid uuid not null, client_id text not null,
 appointment_id text not null references pintart_core.appointments(id),
 kind text not null check(kind in ('cancel','reschedule')),
 old_date date not null, old_time time not null,
 new_date date, new_time time,
 status text not null default 'Solicitado' check(status in ('Solicitado','Aprovado','Recusado','Cancelado')),
 created_at timestamptz not null default now(), decided_at timestamptz, decided_by uuid,
 applied_version integer,
 check((kind='reschedule')=(new_date is not null and new_time is not null)),
 check((status='Aprovado')=(applied_version is not null))
);
alter table pintart_private.portal_changes enable row level security;
revoke all on table pintart_private.portal_changes from public,anon,authenticated;
create unique index portal_changes_pending_idx on pintart_private.portal_changes(appointment_id) where status='Solicitado';
create index portal_changes_owner_idx on pintart_private.portal_changes(owner_uid,created_at desc);
create index portal_changes_audit_idx on pintart_private.portal_changes(appointment_id,applied_version) where status='Aprovado';

create function pintart_private.portal_pix_config(p jsonb) returns boolean
language sql immutable set search_path='' as $$
 select coalesce(p#>'{settings,portalPix}'='true'::jsonb,false)
   and length(trim(coalesce(p#>>'{settings,pix}',''))) between 1 and 77
   and length(trim(coalesce(p#>>'{settings,pixName}',''))) between 1 and 100
   and length(trim(coalesce(p#>>'{settings,pixCity}',''))) between 1 and 80
   and case when coalesce(p#>>'{settings,signal}','') ~ '^[0-9]+(\.[0-9]+)?$'
       then (p#>>'{settings,signal}')::numeric between 0.0001 and 100 else false end
$$;
revoke all on function pintart_private.portal_pix_config(jsonb) from public,anon,authenticated;

create or replace function pintart_private.portal_dispatch(action text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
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
end $$;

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
      if l is null or l->>'type'<>'Entrada' or l->>'status'<>'Pago' or (l->>'amount')::numeric<>(r->>'price')::numeric-pintart_private.net_pix_advance(p,r->>'id')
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
      if (r - array['date','time'])<>(old_rec - array['date','time'])
        or old_rec->>'status' not in ('Pendente','Confirmado')
        or not exists(select 1 from pintart_private.portal_changes ch
          where ch.appointment_id=old_rec->>'id' and ch.kind='reschedule' and ch.status='Aprovado'
            and ch.applied_version=(select version+1 from public.pintart_state where id=1)
            and ch.decided_by=(select auth.uid())
            and ch.old_date=(old_rec->>'date')::date and ch.old_time=(old_rec->>'time')::time
            and ch.new_date=(r->>'date')::date and ch.new_time=(r->>'time')::time)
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

create or replace function pintart_private.validate_pix_write() returns trigger
language plpgsql security definer set search_path='' as $$
declare a jsonb; old_a jsonb; required numeric;
begin
  if (select auth.uid()) is null or not (select pintart_private.is_admin()) then raise exception 'Acesso negado' using errcode='42501'; end if;
  perform pintart_private.validate_pix_advances(new.payload,old.payload);
  for a in select value from jsonb_array_elements(new.payload->'appointments') where value ? 'portalSignalRequired' loop
    if jsonb_typeof(a->'portalSignalRequired') is distinct from 'number' then raise exception 'Sinal exigido inválido' using errcode='23514'; end if;
    required:=(a->>'portalSignalRequired')::numeric;
    if required<=0 or required>(a->>'price')::numeric or required<>round(required,2) then raise exception 'Sinal exigido inválido' using errcode='23514'; end if;
    select value into old_a from jsonb_array_elements(old.payload->'appointments') where value->>'id'=a->>'id';
    if (a->>'status'='Confirmado' and (old_a->>'status') is distinct from 'Confirmado'
        or a->>'status'='Concluído')
       and pintart_private.net_pix_advance(new.payload,a->>'id')<required then
      raise exception 'Confirme o recebimento do sinal exigido antes de confirmar ou concluir.' using errcode='23514';
    end if;
  end loop;
  return new;
end $$;

-- A different slot of the same appointment may overlap its own original slot.
create function pintart_private.portal_change_slot(p jsonb, aid text,d date,t time,dur integer) returns boolean
language sql stable set search_path='' as $$
  select t is not null and d+t > now() at time zone 'America/Sao_Paulo'
    and t>=coalesce(p#>>'{settings,start}','09:00')::time
    and d+t+dur*interval '1 minute'<=d+coalesce(p#>>'{settings,end}','18:00')::time
    and mod(extract(epoch from (t-coalesce(p#>>'{settings,start}','09:00')::time))::numeric,1800)=0
    and not exists(select 1 from pintart_core.appointments a where a.id<>aid
      and a.status in ('Pendente','Confirmado','Concluído') and a.slot && tsrange(d+t,d+t+dur*interval '1 minute','[)'))
$$;
revoke all on function pintart_private.portal_change_slot(jsonb,text,date,time,integer) from public,anon,authenticated;

create function pintart_private.portal_workflow(action text,args jsonb) returns jsonb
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
    amount:=case when required>0 then required else round(a.price*(p#>>'{settings,signal}')::numeric/100,2) end;
    if amount<=0 or amount>a.price then raise exception 'Valor do sinal indisponível. Consulte o estúdio.' using errcode='22023'; end if;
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
revoke all on function pintart_private.portal_workflow(text,jsonb) from public,anon,authenticated;
grant execute on function pintart_private.portal_workflow(text,jsonb) to authenticated;
create or replace function public.pintart_portal(action text,args jsonb default '{}'::jsonb) returns jsonb
language sql security invoker set search_path='' as $$
 select pintart_private.portal_workflow(action,args)
$$;
revoke all on function public.pintart_portal(text,jsonb) from public,anon,authenticated;
grant execute on function public.pintart_portal(text,jsonb) to authenticated;

-- End-to-end transaction, using Data API role and synthetic JWT claims.
-- All fixture users, appointments, requests and financial entries are rolled back.
do $test$
declare p jsonb; draft jsonb; v integer; admin_id uuid; c1 uuid:=gen_random_uuid(); c2 uuid:=gen_random_uuid();
 d date:=(now() at time zone 'America/Sao_Paulo')::date+1; req jsonb; result jsonb; aid text; ch jsonb;
 original jsonb; refund jsonb; basev integer;
begin
  select payload,version into strict p,basev from public.pintart_state where id=1;
  select user_id into strict admin_id from pintart_private.admins limit 1;
  begin
    insert into auth.users(id,email,email_confirmed_at,role,aud) values
      (c1,'pintart-stage8-a@example.invalid',now(),'authenticated','authenticated'),
      (c2,'pintart-stage8-b@example.invalid',now(),'authenticated','authenticated');
    p:=p||jsonb_build_object('clients',(p->'clients')||jsonb_build_array(
      jsonb_build_object('id','stage8_fixture_clienta','name','Fixture A','email','pintart-stage8-a@example.invalid','cashback',0,'noshow',3,'consent',false),
      jsonb_build_object('id','stage8_fixture_clientb','name','Fixture B','email','pintart-stage8-b@example.invalid','cashback',0,'noshow',0,'consent',false)),
      'services',(p->'services')||'[{"id":"stage8_fixture_service","name":"Fixture","price":100,"duration":60,"active":true}]'::jsonb,
      'settings',(p->'settings')||'{"publicOpen":true,"days":"domingo, segunda, terça, quarta, quinta, sexta e sábado","months":3,"start":"09:00","end":"18:00","portalPix":true,"signal":25,"maxNoShow":3,"noShowAction":"Exigir sinal","pix":"fixture@example.invalid","pixName":"Fixture","pixCity":"Cidade"}'::jsonb);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
    update public.pintart_state set payload=p,version=basev+1 where id=1;
    set constraints all immediate;
    execute 'set local role authenticated';
    perform set_config('request.jwt.claims',jsonb_build_object('sub',c1,'role','authenticated','aal','aal1')::text,true);
    req:=public.pintart_portal('request',jsonb_build_object('service_id','stage8_fixture_service','date',d,'time','09:00','price',100,'duration',60));
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
    result:=public.pintart_portal('admin_decide',jsonb_build_object('id',req->>'id','decision','approve','version',basev+1));
    if result->>'awaiting_signal'<>'true' then raise exception 'Fixture: missing required deposit'; end if;
    aid:=result->>'appointment_id';
    select payload,version into p,v from public.pintart_state where id=1;
    if not exists(select 1 from jsonb_array_elements(p->'appointments') x where x->>'id'=aid and x->>'status'='Pendente' and (x->>'portalSignalRequired')::numeric=25)
      then raise exception 'Fixture: signal reservation not pending'; end if;
    draft:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when x->>'id'=aid then x||'{"status":"Confirmado"}'::jsonb else x end) from jsonb_array_elements(p->'appointments') x));
    begin
      update public.pintart_state set payload=draft,version=v+1 where id=1;
      raise exception 'Fixture: confirmed without signal';
    exception when check_violation then null; end;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',c2,'role','authenticated','aal','aal1')::text,true);
    begin
      perform public.pintart_portal('pix_details',jsonb_build_object('appointment_id',aid));
      raise exception 'Fixture: another client fetched payment details';
    exception when invalid_parameter_value then null; end;
    begin
      perform public.pintart_portal('change_request',jsonb_build_object('appointment_id',aid,'kind','cancel'));
      raise exception 'Fixture: another client requested cancel';
    exception when invalid_parameter_value then null; end;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',c1,'role','authenticated','aal','aal1')::text,true);
    result:=public.pintart_portal('pix_details',jsonb_build_object('appointment_id',aid));
    if (result->>'amount')::numeric<>25 or result->>'pixKey'<>'fixture@example.invalid' then raise exception 'Fixture: wrong amount'; end if;
    if (public.pintart_portal('mine','{}')->'appointments'->0->>'signal_received')::numeric<>0 then raise exception 'Fixture: Pix quote recorded cash'; end if;
    -- Bank verified advance, followed by admin confirmation.
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
    original:=jsonb_build_object('id','stage8_fixture_advance','date',(now() at time zone 'America/Sao_Paulo')::date,'type','Entrada','status','Pago','method','Pix','amount',25,'pixAdvanceFor',aid,'pixBankRef','STAGE8FIXTURECREDIT');
    p:=jsonb_set(p,'{ledger}',(p->'ledger')||jsonb_build_array(original));
    update public.pintart_state set payload=p,version=v+1 where id=1; v:=v+1;
    p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when x->>'id'=aid then x||'{"status":"Confirmado"}'::jsonb else x end) from jsonb_array_elements(p->'appointments') x));
    update public.pintart_state set payload=p,version=v+1 where id=1; v:=v+1;
    -- Arbitrary direct date edit remains forbidden.
    draft:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when x->>'id'=aid then x||'{"time":"09:30"}'::jsonb else x end) from jsonb_array_elements(p->'appointments') x));
    begin
      update public.pintart_state set payload=draft,version=v+1 where id=1;
      raise exception 'Fixture: unaudited date edit accepted';
    exception when check_violation then null; end;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',c1,'role','authenticated','aal','aal1')::text,true);
    result:=public.pintart_portal('change_slots',jsonb_build_object('appointment_id',aid,'date',d));
    if not (result->'slots' ? '09:30') or (result->'slots' ? '09:00') then raise exception 'Fixture: incorrect change slots'; end if;
    ch:=public.pintart_portal('change_request',jsonb_build_object('appointment_id',aid,'kind','reschedule','date',d,'time','09:30'));
    perform set_config('request.jwt.claims',jsonb_build_object('sub',c2,'role','authenticated','aal','aal1')::text,true);
    if jsonb_array_length(public.pintart_portal('mine','{}')->'changes')<>0 then raise exception 'Fixture: another client sees changes'; end if;
    begin
      perform public.pintart_portal('withdraw_change',jsonb_build_object('id',ch->>'id'));
      raise exception 'Fixture: other client withdrew request';
    exception when invalid_parameter_value then null; end;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal1')::text,true);
    begin
      perform public.pintart_portal('admin_decide',jsonb_build_object('id',ch->>'id','decision','approve','version',v));
      raise exception 'Fixture: AAL1 approved change';
    exception when insufficient_privilege then null; end;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
    result:=public.pintart_portal('admin_decide',jsonb_build_object('id',ch->>'id','decision','approve','version',v));
    if result->>'kind'<>'reschedule' then raise exception 'Fixture: change not approved'; end if;
    select payload,version into p,v from public.pintart_state where id=1;
    execute 'reset role';
    if not exists(select 1 from pintart_core.appointments where id=aid and start_time='09:30'::time and status='Confirmado')
       or not exists(select 1 from pintart_core.pix_movements where appointment_id=aid and amount=25 and movement_type='advance')
    then raise exception 'Fixture: change did not preserve advance'; end if;
    execute 'set local role authenticated';
    perform set_config('request.jwt.claims',jsonb_build_object('sub',c1,'role','authenticated','aal','aal1')::text,true);
    ch:=public.pintart_portal('change_request',jsonb_build_object('appointment_id',aid,'kind','cancel'));
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
    begin
      perform public.pintart_portal('admin_decide',jsonb_build_object('id',ch->>'id','decision','approve','version',v));
      raise exception 'Fixture: cancellation without refund';
    exception when invalid_parameter_value then null; end;
    refund:=jsonb_build_object('id','stage8_fixture_refund','date',(now() at time zone 'America/Sao_Paulo')::date,'type','Saída','status','Pago','method','Pix','amount',25,'pixRefundFor','stage8_fixture_advance','pixBankRef','STAGE8FIXTUREREFUND');
    p:=jsonb_set(p,'{ledger}',(p->'ledger')||jsonb_build_array(refund));
    update public.pintart_state set payload=p,version=v+1 where id=1;v:=v+1;
    result:=public.pintart_portal('admin_decide',jsonb_build_object('id',ch->>'id','decision','approve','version',v));
    execute 'reset role';
    if not exists(select 1 from pintart_core.appointments where id=aid and status='Cancelado') then raise exception 'Fixture: cancellation missing'; end if;
    if (select count(*) from pintart_private.portal_changes where appointment_id=aid and status='Aprovado')<>2 then raise exception 'Fixture: missing change audit'; end if;
    raise exception 'rollback_stage8_fixture' using errcode='P0002';
  exception when no_data_found then
    if sqlerrm<>'rollback_stage8_fixture' then raise; end if;
  end;
  if (select version from public.pintart_state where id=1)<>basev then raise exception 'Fixture was not rolled back'; end if;
end $test$;
