-- Short-lived receipt links; no public object storage or plaintext share keys.
create table pintart_private.receipt_share_keys(
 receipt_id uuid primary key references pintart_private.receipts(id) on delete cascade,
 key_hash bytea not null unique,
 created_at timestamptz not null default now(),
 expires_at timestamptz not null,
 created_by uuid not null
);
alter table pintart_private.receipt_share_keys enable row level security;
revoke all on pintart_private.receipt_share_keys from public,anon,authenticated;
create function pintart_private.create_receipt_share(rid uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare r pintart_private.receipts%rowtype; c pintart_core.clients%rowtype; k text; until_at timestamptz:=now()+interval '7 days';
begin
 if auth.uid() is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Segundo fator administrativo obrigatório.' using errcode='42501';end if;
 select * into r from pintart_private.receipts where id=rid and voided_at is null;
 if not found then raise exception 'Recibo indisponível ou cancelado.' using errcode='22023';end if;
 select * into c from pintart_core.clients where id=r.client_id;
 if not found or c.consent is distinct from true or c.phone is null or c.phone!~ '^\+55[0-9]{10,11}$' or c.birth_date is null or not pintart_private.phone_identity_enabled(c.id)
 then raise exception 'Confira telefone, nascimento, autorização de contato e acesso da cliente.' using errcode='22023';end if;
 k:=encode(extensions.gen_random_bytes(32),'hex');
 delete from pintart_private.receipt_share_keys where expires_at<=now();
 insert into pintart_private.receipt_share_keys(receipt_id,key_hash,expires_at,created_by)
 values(rid,sha256(convert_to(k,'UTF8')),until_at,auth.uid())
 on conflict(receipt_id) do update set key_hash=excluded.key_hash,created_at=now(),expires_at=excluded.expires_at,created_by=excluded.created_by;
 return jsonb_build_object('key',k,'expires_at',until_at);
end $$;
revoke all on function pintart_private.create_receipt_share(uuid) from public,anon,authenticated;
grant execute on function pintart_private.create_receipt_share(uuid) to authenticated;
create function public.pintart_receipt_share_create(rid uuid) returns jsonb language sql security invoker set search_path='' as $$ select pintart_private.create_receipt_share(rid) $$;
revoke all on function public.pintart_receipt_share_create(uuid) from public,anon,authenticated;
grant execute on function public.pintart_receipt_share_create(uuid) to authenticated;

create function pintart_private.read_shared_receipt(key text,phone_session text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare s pintart_private.phone_portal_session%rowtype; r pintart_private.receipts%rowtype;
begin
 if coalesce(phone_session,'')!~ '^[a-f0-9]{64}$' then return jsonb_build_object('session_expired',true);end if;
 select * into s from pintart_private.phone_portal_session where token_hash=sha256(convert_to(phone_session,'UTF8')) for update;
 if not found or s.expires_at<=now() or s.last_used<=now()-interval '30 minutes' or not pintart_private.phone_portal_link_ok(s.client_id,s.user_id,s.revision,s.identity_hash)
 then return jsonb_build_object('session_expired',true);end if;
 if coalesce(key,'')!~ '^[a-f0-9]{64}$' then return jsonb_build_object('unavailable',true);end if;
 select rr.* into r from pintart_private.receipt_share_keys k join pintart_private.receipts rr on rr.id=k.receipt_id
 join pintart_core.clients c on c.id=rr.client_id
 where k.key_hash=sha256(convert_to(key,'UTF8')) and k.expires_at>now() and rr.client_id=s.client_id
 and rr.voided_at is null and c.consent=true;
 if not found then return jsonb_build_object('unavailable',true);end if;
 update pintart_private.phone_portal_session set last_used=now() where token_hash=s.token_hash;
 return jsonb_build_object('receipt',jsonb_build_object('receipt_no',r.receipt_no::text,'client_name',r.client_name,'service_name',r.service_name,
 'issuer_name',r.issuer_name,'issuer_professional',r.issuer_professional,'issuer_document',r.issuer_document,'service_date',r.service_date,
 'payment_date',r.payment_date,'amount',r.amount,'payment_method',r.payment_method,'note',r.note,'issued_at',r.issued_at));
end $$;
revoke all on function pintart_private.read_shared_receipt(text,text) from public,anon,authenticated;
grant execute on function pintart_private.read_shared_receipt(text,text) to anon,authenticated;
create function public.pintart_receipt_shared(key text,phone_session text) returns jsonb language sql security invoker set search_path='' as $$select pintart_private.read_shared_receipt(key,phone_session)$$;
revoke all on function public.pintart_receipt_shared(text,text) from public,anon,authenticated;
grant execute on function public.pintart_receipt_shared(text,text) to anon,authenticated;

create or replace function pintart_private.portal_content() returns jsonb
language plpgsql stable security definer set search_path='' as $$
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
end $$;
revoke all on function pintart_private.portal_content() from public,anon,authenticated;
grant execute on function pintart_private.portal_content() to authenticated;
