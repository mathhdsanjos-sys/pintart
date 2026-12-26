-- Apply after pintart-inspiration-technical-sheet.sql; never directly in production before homologation.
begin;
create table if not exists pintart_private.inspiration_quotes(
 id uuid primary key default gen_random_uuid(), photo_id uuid not null, client_id text not null,
 title text not null, service_id text not null, service_name text not null, addons jsonb not null,
 base_price numeric(12,2) not null, extra_price numeric(12,2) not null check(extra_price>=0),
 duration_minutes integer not null check(duration_minutes between 5 and 1440), extra_minutes integer not null check(extra_minutes>=0),
 total_price numeric(12,2) not null check(total_price>=0), note text not null default '',
 valid_until date not null, status text not null default 'offered' check(status in ('offered','accepted','declined','revoked')),
 created_at timestamptz not null default now(), created_by uuid not null, decided_at timestamptz
);
alter table pintart_private.inspiration_quotes enable row level security;
revoke all on pintart_private.inspiration_quotes from public,anon,authenticated;
create index if not exists inspiration_quotes_photo_idx on pintart_private.inspiration_quotes(photo_id,created_at desc);
alter table pintart_private.portal_requests add column if not exists inspiration_quote_id uuid references pintart_private.inspiration_quotes(id);
create unique index if not exists inspiration_quote_one_request on pintart_private.portal_requests(inspiration_quote_id) where inspiration_quote_id is not null;
alter table pintart_private.customer_inspiration_uploads add column if not exists album text;

create or replace function pintart_private.inspiration_quote_public(q pintart_private.inspiration_quotes)
returns jsonb language sql stable set search_path='' as $$
 select (to_jsonb(q)-array['client_id','created_by','addons'])||jsonb_build_object(
  'addons',coalesce((select jsonb_agg(x-array['recipe','kit']) from jsonb_array_elements(q.addons) x),'[]'::jsonb),
  'expired',q.valid_until<(now() at time zone 'America/Sao_Paulo')::date,
  'request_status',(select r.status from pintart_private.portal_requests r where r.inspiration_quote_id=q.id),
  'appointment_id',(select r.appointment_id from pintart_private.portal_requests r where r.inspiration_quote_id=q.id))
$$;

-- Called only after the existing workspace's MFA or phone-session verification.
create or replace function pintart_private.inspiration_quote_action(action text,args jsonb,cid text,admin boolean)
returns jsonb language plpgsql set search_path='' as $$
declare q pintart_private.inspiration_quotes%rowtype; u pintart_private.customer_inspiration_uploads%rowtype;
 p jsonb; sv jsonb; cl jsonb; lines jsonb; sid text; d date:=(now() at time zone 'America/Sao_Paulo')::date;
 base numeric; extra numeric; mins integer; ext integer; total numeric; valid date; memo text; alb text;
begin
 if admin then
  if auth.uid() is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Acesso administrativo obrigatório.' using errcode='42501'; end if;
  if action='admin_quote_history' then
   return coalesce((select jsonb_agg(pintart_private.inspiration_quote_public(x.item) order by x.created_at desc) from (select q0 as item,q0.created_at from pintart_private.inspiration_quotes q0 where q0.photo_id::text=args->>'photo_id' order by q0.created_at desc limit 50) x),'[]'::jsonb);
  elsif action='admin_quote_create' then
   perform 1 from pintart_private.state_head where id=1 for update;
   select * into u from pintart_private.customer_inspiration_uploads where id::text=args->>'photo_id' for update;
   if not found then raise exception 'Referência indisponível.' using errcode='22023';end if;
   select payload into strict p from public.pintart_state where id=1;
   sid:=args->>'service_id'; sv:=pintart_private.service_item(p,sid);
   select x into cl from jsonb_array_elements(p->'clients') x where x->>'id'=u.client_id;
   if sv is null or cl is null or sv->'active' is distinct from 'true'::jsonb or sv->'addonOnly'='true'::jsonb or sv ? 'archivedAt' then raise exception 'Serviço indisponível.' using errcode='22023';end if;
   if coalesce(args->>'extra_price','')!~'^[0-9]{1,6}(\.[0-9]{1,2})?$' or coalesce(args->>'extra_minutes','')!~'^[0-9]{1,4}$' then raise exception 'Acréscimo inválido.' using errcode='22023';end if;
   extra:=(args->>'extra_price')::numeric; ext:=(args->>'extra_minutes')::int;
   valid:=(args->>'valid_until')::date; memo:=trim(coalesce(args->>'note',''));
   if valid is null or valid<d or valid>d+90 or length(memo)>1000 or ext>1440 then raise exception 'Validade, duração ou observação inválida.' using errcode='22023';end if;
   lines:=pintart_private.booking_addon_lines(p,sid,d,args->'addons');
   select coalesce((select r.price from pintart_core.price_revisions r where r.service_id=sid and r.effective_date<=d order by r.effective_date desc limit 1),(sv->>'price')::numeric) into base;
   mins:=coalesce((cl->'custom'->>sid)::integer,(sv->>'duration')::int+pintart_private.note_extra_minutes(cl->>'notes',sv->>'name'));
   select round(base+extra+coalesce(sum((x->>'qty')::int*(x->>'unitPrice')::numeric),0),2),
     mins+ext+coalesce(sum((x->>'qty')::int*(x->>'unitDuration')::int),0) into total,mins from jsonb_array_elements(lines) x;
   if mins not between 5 and 1440 or total<0 or total>999999.99 then raise exception 'Total inválido.' using errcode='22023';end if;
   insert into pintart_private.inspiration_quotes(photo_id,client_id,title,service_id,service_name,addons,base_price,extra_price,duration_minutes,extra_minutes,total_price,note,valid_until,created_by)
    values(u.id,u.client_id,u.title,sid,sv->>'name',lines,base,extra,mins,ext,total,memo,valid,auth.uid()) returning * into q;
   return pintart_private.inspiration_quote_public(q);
  elsif action='admin_quote_revoke' then
   perform 1 from pintart_private.state_head where id=1 for update;
   update pintart_private.inspiration_quotes set status='revoked',decided_at=now() where id::text=args->>'id' and status in ('offered','accepted')
    and not exists(select 1 from pintart_private.portal_requests r where r.inspiration_quote_id=inspiration_quotes.id) returning * into q;
   if not found then raise exception 'Orçamento indisponível ou já agendado.' using errcode='22023';end if;
   return pintart_private.inspiration_quote_public(q);
  elsif action='admin_quote_album' then
   alb:=trim(coalesce(args->>'album',''));
   if length(alb) not between 1 and 60 then raise exception 'Informe o álbum.' using errcode='22023';end if;
   update pintart_private.customer_inspiration_uploads set album=alb,published=true where id::text=args->>'photo_id' and allow_publish;
   if not found then raise exception 'Foto indisponível ou sem autorização de publicação.' using errcode='22023';end if;
   return jsonb_build_object('ok',true);
  end if;
 else
  if cid is null then raise exception 'Entre na sua conta.' using errcode='42501';end if;
  if action='quote_get' then
   select * into q from pintart_private.inspiration_quotes where id::text=args->>'id' and client_id=cid;
   if not found then raise exception 'Orçamento indisponível para esta conta.' using errcode='22023';end if;
   return pintart_private.inspiration_quote_public(q);
  elsif action='quote_decide' then
   perform 1 from pintart_private.state_head where id=1 for update;
   if coalesce(args->>'decision','') not in ('accepted','declined') then raise exception 'Decisão inválida.' using errcode='22023';end if;
   update pintart_private.inspiration_quotes set status=args->>'decision',decided_at=now() where id::text=args->>'id' and client_id=cid
    and status in ('offered','accepted') and valid_until>=d
    and not exists(select 1 from pintart_private.portal_requests r where r.inspiration_quote_id=inspiration_quotes.id) returning * into q;
   if not found then raise exception 'Orçamento expirado, indisponível ou já utilizado.' using errcode='22023';end if;
   return pintart_private.inspiration_quote_public(q);
  end if;
 end if;
 raise exception 'Operação inválida.' using errcode='22023';
end $$;

-- Use immutable approved monetary amounts and duration, but keep the existing live
-- agenda, client restrictions, compatibility, maintenance and overlap validation.
create or replace function pintart_private.inspiration_booking_quote(p jsonb,cid text,sid text,d date,qid uuid,rid uuid default null)
returns jsonb language plpgsql stable set search_path='' as $$
declare q pintart_private.inspiration_quotes%rowtype; live jsonb; checked jsonb; chosen jsonb; min_duration integer;
begin
 select * into q from pintart_private.inspiration_quotes where id=qid and client_id=cid and service_id=sid and status='accepted';
 if not found or (rid is null and q.valid_until<(now() at time zone 'America/Sao_Paulo')::date)
   or exists(select 1 from pintart_private.portal_requests r where r.inspiration_quote_id=qid and r.id is distinct from rid) then
  raise exception 'Orçamento expirado, indisponível ou já utilizado.' using errcode='22023';
 end if;
 live:=pintart_private.portal_quote(p,cid,sid,d);
 select coalesce(jsonb_agg(jsonb_build_object('id',x->>'id','qty',x->'qty')),'[]'::jsonb) into chosen from jsonb_array_elements(q.addons) x;
 checked:=pintart_private.booking_addon_lines(p,sid,d,chosen);
 select (live->>'duration')::int+coalesce(sum((x->>'qty')::int*(x->>'unitDuration')::int),0) into min_duration from jsonb_array_elements(checked) x;
 if checked is distinct from q.addons or min_duration>q.duration_minutes then raise exception 'A duração necessária mudou. Solicite um orçamento atualizado.' using errcode='22023';end if;
 return live||jsonb_build_object('price',q.total_price,'duration',q.duration_minutes,'addons',q.addons,'quote_title',q.title,'photo_id',q.photo_id);
end $$;
revoke all on function pintart_private.inspiration_quote_public(pintart_private.inspiration_quotes),
 pintart_private.inspiration_quote_action(text,jsonb,text,boolean),
 pintart_private.inspiration_booking_quote(jsonb,text,text,date,uuid,uuid) from public,anon,authenticated;

create or replace function pintart_private.inspiration_quote_required(ref text)
returns boolean language sql stable set search_path='' as $$
 select coalesce(left(ref,7)='upload:' and (
   exists(select 1 from pintart_private.inspiration_quotes q where q.photo_id::text=substring(ref from 8)) or
   exists(select 1 from pintart_private.customer_inspiration_uploads u where u.id::text=substring(ref from 8) and u.album is not null)
 ),false)
$$;
revoke all on function pintart_private.inspiration_quote_required(text) from public,anon,authenticated;

do $patch$
declare definition text:=pg_get_functiondef('pintart_private.customer_workspace(text,text,jsonb)'::regprocedure);
begin
 if position($after$ if (admin and action in ('admin_quote_history','admin_quote_create','admin_quote_revoke','admin_quote_album')) or (not admin and action in ('quote_get','quote_decide')) then
  return pintart_private.inspiration_quote_action(action,args,cid,admin);
 end if;
 if action='special_list' and not admin then$after$ in definition)>0 then return;end if;
 if md5(definition)<>'9f0d3b52376883b01cac0e521070336d' or position($before$ if action='special_list' and not admin then$before$ in definition)=0 then raise exception 'Função customer_workspace mudou; revise a migração.';end if;
 execute replace(definition,$before$ if action='special_list' and not admin then$before$,$after$ if (admin and action in ('admin_quote_history','admin_quote_create','admin_quote_revoke','admin_quote_album')) or (not admin and action in ('quote_get','quote_decide')) then
  return pintart_private.inspiration_quote_action(action,args,cid,admin);
 end if;
 if action='special_list' and not admin then$after$);
end $patch$;

do $patch$
declare definition text:=pg_get_functiondef('pintart_private.customer_workspace(text,text,jsonb)'::regprocedure);
begin
 if position($after$'id',u0.id,'client_id',u0.client_id,'client',cl.name,'album',u0.album$after$ in definition)>0 then return;end if;
 if md5(definition)<>'c3214320048a603683078926aea5776a' or position($before$'id',u0.id,'client',cl.name$before$ in definition)=0 then raise exception 'Função customer_workspace mudou; revise a migração.';end if;
 execute replace(definition,$before$'id',u0.id,'client',cl.name$before$,$after$'id',u0.id,'client_id',u0.client_id,'client',cl.name,'album',u0.album$after$);
end $patch$;

do $patch$
declare definition text:=pg_get_functiondef('pintart_private.customer_workspace(text,text,jsonb)'::regprocedure);
begin
 if position($after$'kind','shared','title',title,'caption',caption,'category',album,'reference_only',pintart_private.inspiration_quote_required('upload:'||id::text)$after$ in definition)>0 then return;end if;
 if md5(definition)<>'ad9fd8874a0032e32737fc1ca1ffdd64' or position($before$'kind','shared','title',title,'caption',caption$before$ in definition)=0 then raise exception 'Função customer_workspace mudou; revise a migração.';end if;
 execute replace(definition,$before$'kind','shared','title',title,'caption',caption$before$,$after$'kind','shared','title',title,'caption',caption,'category',album,'reference_only',pintart_private.inspiration_quote_required('upload:'||id::text)$after$);
end $patch$;

do $patch$
declare definition text:=pg_get_functiondef('pintart_private.customer_workspace(text,text,jsonb)'::regprocedure);
begin
 if position($after$'kind','upload','title',title,'caption',caption,'reference_only',pintart_private.inspiration_quote_required('upload:'||id::text)$after$ in definition)>0 then return;end if;
 if md5(definition)<>'fa1c373d8a989b6a9d5eb6624df7f598' or position($before$'kind','upload','title',title,'caption',caption$before$ in definition)=0 then raise exception 'Função customer_workspace mudou; revise a migração.';end if;
 execute replace(definition,$before$'kind','upload','title',title,'caption',caption$before$,$after$'kind','upload','title',title,'caption',caption,'reference_only',pintart_private.inspiration_quote_required('upload:'||id::text)$after$);
end $patch$;

do $patch$
declare definition text:=pg_get_functiondef('pintart_private.portal_dispatch(text,jsonb)'::regprocedure);
begin
 if position($after$    if nullif(args->>'quote_id','') is not null then
      quote:=pintart_private.inspiration_booking_quote(p,cid,sid,d,(args->>'quote_id')::uuid);
    else
      if pintart_private.inspiration_quote_required(args->>'inspiration_id') then raise exception 'Esta referência exige um orçamento personalizado.' using errcode='22023';end if;
      perform pintart_private.validate_inspiration_sheet(p,cid,sid,d,args->>'inspiration_id',args->'addons');
      quote:=pintart_private.portal_quote_addons(p,cid,sid,d,args->'addons');
    end if;$after$ in definition)>0 then return;end if;
 if md5(definition)<>'4a5bbde5f824cdff35a4f383bfd7ba40' or position($before$    perform pintart_private.validate_inspiration_sheet(p,cid,sid,d,args->>'inspiration_id',args->'addons');
    quote:=pintart_private.portal_quote_addons(p,cid,sid,d,args->'addons');$before$ in definition)=0 then raise exception 'Função portal_dispatch mudou; revise a migração.';end if;
 execute replace(definition,$before$    perform pintart_private.validate_inspiration_sheet(p,cid,sid,d,args->>'inspiration_id',args->'addons');
    quote:=pintart_private.portal_quote_addons(p,cid,sid,d,args->'addons');$before$,$after$    if nullif(args->>'quote_id','') is not null then
      quote:=pintart_private.inspiration_booking_quote(p,cid,sid,d,(args->>'quote_id')::uuid);
    else
      if pintart_private.inspiration_quote_required(args->>'inspiration_id') then raise exception 'Esta referência exige um orçamento personalizado.' using errcode='22023';end if;
      perform pintart_private.validate_inspiration_sheet(p,cid,sid,d,args->>'inspiration_id',args->'addons');
      quote:=pintart_private.portal_quote_addons(p,cid,sid,d,args->'addons');
    end if;$after$);
end $patch$;

do $patch$
declare definition text:=pg_get_functiondef('pintart_private.portal_dispatch(text,jsonb)'::regprocedure);
begin
 if position($after$    if nullif(args->>'quote_id','') is not null then
      ref_title:=quote->>'quote_title';
      ref:=case when pintart_private.portal_inspiration(sid,'upload:'||(quote->>'photo_id'),cid) is not null then 'upload:'||(quote->>'photo_id') else null end;
    else
      ref:=nullif(args->>'inspiration_id','');
      if ref is not null then ref_title:=pintart_private.portal_inspiration(sid,ref,cid);
        if ref_title is null then raise exception 'A inspiração não corresponde a este serviço ou não está mais publicada. Atualize o catálogo.' using errcode='22023';end if;
      end if;
    end if;$after$ in definition)>0 then return;end if;
 if md5(definition)<>'20830be69d17058585ceab8e980ad0a2' or position($before$    ref:=nullif(args->>'inspiration_id','');
    if ref is not null then ref_title:=pintart_private.portal_inspiration(sid,ref,cid);
      if ref_title is null then raise exception 'A inspiração não corresponde a este serviço ou não está mais publicada. Atualize o catálogo.' using errcode='22023';end if;
    end if;$before$ in definition)=0 then raise exception 'Função portal_dispatch mudou; revise a migração.';end if;
 execute replace(definition,$before$    ref:=nullif(args->>'inspiration_id','');
    if ref is not null then ref_title:=pintart_private.portal_inspiration(sid,ref,cid);
      if ref_title is null then raise exception 'A inspiração não corresponde a este serviço ou não está mais publicada. Atualize o catálogo.' using errcode='22023';end if;
    end if;$before$,$after$    if nullif(args->>'quote_id','') is not null then
      ref_title:=quote->>'quote_title';
      ref:=case when pintart_private.portal_inspiration(sid,'upload:'||(quote->>'photo_id'),cid) is not null then 'upload:'||(quote->>'photo_id') else null end;
    else
      ref:=nullif(args->>'inspiration_id','');
      if ref is not null then ref_title:=pintart_private.portal_inspiration(sid,ref,cid);
        if ref_title is null then raise exception 'A inspiração não corresponde a este serviço ou não está mais publicada. Atualize o catálogo.' using errcode='22023';end if;
      end if;
    end if;$after$);
end $patch$;

do $patch$
declare definition text:=pg_get_functiondef('pintart_private.portal_dispatch(text,jsonb)'::regprocedure);
begin
 if position($after$inspiration_id,inspiration_title,addons,reminder_text,inspiration_quote_id)
    values(uid,cid,sid,quote->>'name',d,t,duration,price,ref,ref_title,quote->'addons',pintart_private.portal_reminder(p,sid,args->'reminder_ack'),nullif(args->>'quote_id','')::uuid)$after$ in definition)>0 then return;end if;
 if md5(definition)<>'d314e678146f3ce48e84c011f641e9e1' or position($before$inspiration_id,inspiration_title,addons,reminder_text)
    values(uid,cid,sid,quote->>'name',d,t,duration,price,ref,ref_title,quote->'addons',pintart_private.portal_reminder(p,sid,args->'reminder_ack'))$before$ in definition)=0 then raise exception 'Função portal_dispatch mudou; revise a migração.';end if;
 execute replace(definition,$before$inspiration_id,inspiration_title,addons,reminder_text)
    values(uid,cid,sid,quote->>'name',d,t,duration,price,ref,ref_title,quote->'addons',pintart_private.portal_reminder(p,sid,args->'reminder_ack'))$before$,$after$inspiration_id,inspiration_title,addons,reminder_text,inspiration_quote_id)
    values(uid,cid,sid,quote->>'name',d,t,duration,price,ref,ref_title,quote->'addons',pintart_private.portal_reminder(p,sid,args->'reminder_ack'),nullif(args->>'quote_id','')::uuid)$after$);
end $patch$;

do $patch$
declare definition text:=pg_get_functiondef('pintart_private.portal_dispatch(text,jsonb)'::regprocedure);
begin
 if position($after$    quote:=case when req.inspiration_quote_id is not null then pintart_private.inspiration_booking_quote(p,req.client_id,req.service_id,req.appointment_date,req.inspiration_quote_id,req.id)
      else pintart_private.portal_quote_addons(p,req.client_id,req.service_id,req.appointment_date,req.addons) end;$after$ in definition)>0 then return;end if;
 if md5(definition)<>'0fc3d77036ddb96ca2ed3b3051d917cc' or position($before$    quote:=pintart_private.portal_quote_addons(p,req.client_id,req.service_id,req.appointment_date,req.addons);$before$ in definition)=0 then raise exception 'Função portal_dispatch mudou; revise a migração.';end if;
 execute replace(definition,$before$    quote:=pintart_private.portal_quote_addons(p,req.client_id,req.service_id,req.appointment_date,req.addons);$before$,$after$    quote:=case when req.inspiration_quote_id is not null then pintart_private.inspiration_booking_quote(p,req.client_id,req.service_id,req.appointment_date,req.inspiration_quote_id,req.id)
      else pintart_private.portal_quote_addons(p,req.client_id,req.service_id,req.appointment_date,req.addons) end;$after$);
end $patch$;

do $patch$
declare definition text:=pg_get_functiondef('pintart_private.portal_auto_confirm(uuid)'::regprocedure);
begin
 if position($after$ q:=case when r.inspiration_quote_id is not null then pintart_private.inspiration_booking_quote(prior,cid,r.service_id,r.appointment_date,r.inspiration_quote_id,r.id)
   else pintart_private.portal_quote_addons(prior,cid,r.service_id,r.appointment_date,r.addons) end;$after$ in definition)>0 then return;end if;
 if md5(definition)<>'4856b6377b4d28cee6e9a9f6096b8ab6' or position($before$ q:=pintart_private.portal_quote_addons(prior,cid,r.service_id,r.appointment_date,r.addons);$before$ in definition)=0 then raise exception 'Função portal_auto_confirm mudou; revise a migração.';end if;
 execute replace(definition,$before$ q:=pintart_private.portal_quote_addons(prior,cid,r.service_id,r.appointment_date,r.addons);$before$,$after$ q:=case when r.inspiration_quote_id is not null then pintart_private.inspiration_booking_quote(prior,cid,r.service_id,r.appointment_date,r.inspiration_quote_id,r.id)
   else pintart_private.portal_quote_addons(prior,cid,r.service_id,r.appointment_date,r.addons) end;$after$);
end $patch$;

do $patch$
declare definition text:=pg_get_functiondef('pintart_private.portal_gateway(text,jsonb)'::regprocedure);
begin
 if position($after$  revised:=case when nullif(args->>'quote_id','') is null then pintart_private.portal_price_item(sid,d) else null end;$after$ in definition)>0 then return;end if;
 if md5(definition)<>'58bebebce7e88885e201be7a19a6dfda' or position($before$  revised:=pintart_private.portal_price_item(sid,d);$before$ in definition)=0 then raise exception 'Função portal_gateway mudou; revise a migração.';end if;
 execute replace(definition,$before$  revised:=pintart_private.portal_price_item(sid,d);$before$,$after$  revised:=case when nullif(args->>'quote_id','') is null then pintart_private.portal_price_item(sid,d) else null end;$after$);
end $patch$;

do $patch$
declare definition text:=pg_get_functiondef('pintart_private.portal_gateway(text,jsonb)'::regprocedure);
begin
 if position($after$ if action='wait_join' then
  if pintart_private.inspiration_quote_required(args->>'inspiration_id') then raise exception 'Consulte o estúdio para reservar um horário com orçamento personalizado.' using errcode='22023';end if;
  select payload into p from public.pintart_state where id=1;$after$ in definition)>0 then return;end if;
 if md5(definition)<>'a888521909be6dc31d7ef726b953d405' or position($before$ if action='wait_join' then
  select payload into p from public.pintart_state where id=1;$before$ in definition)=0 then raise exception 'Função portal_gateway mudou; revise a migração.';end if;
 execute replace(definition,$before$ if action='wait_join' then
  select payload into p from public.pintart_state where id=1;$before$,$after$ if action='wait_join' then
  if pintart_private.inspiration_quote_required(args->>'inspiration_id') then raise exception 'Consulte o estúdio para reservar um horário com orçamento personalizado.' using errcode='22023';end if;
  select payload into p from public.pintart_state where id=1;$after$);
end $patch$;

commit;
