CREATE OR REPLACE FUNCTION pintart_private.phone_signup(args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare ph text; dob date; nm text; em text; phash bytea; cid text; p jsonb; prior jsonb; h pintart_private.state_head%rowtype;
 generic jsonb:=jsonb_build_object('ok',false,'message','Não foi possível criar o cadastro. Se já possui cadastro, use Entrar; caso contrário, confira os dados ou fale com o estúdio.');
begin
 if jsonb_typeof(args) is distinct from 'object' or octet_length(args::text)>3000 then return generic;end if;
 ph:=pintart_private.phone_login_normalize(args->>'phone');
 phash:=pintart_private.phone_login_digest(coalesce(ph,'invalid-signup'));
 -- Bound storage and abuse from unauthenticated signup. Separate from login attempts.
 perform pg_advisory_xact_lock(hashtextextended('pintart_phone_signup',0));
 delete from pintart_private.phone_signup_attempt where created_at<now()-interval '24 hours';
 if (select count(*) from pintart_private.phone_signup_attempt where created_at>now()-interval '1 hour')>=30
 or (select count(*) from pintart_private.phone_signup_attempt where phone_hash=phash and created_at>now()-interval '1 hour')>=3
 or (select count(*) from pintart_private.phone_signup_attempt where phone_hash=phash)>=8 then return generic;end if;
 insert into pintart_private.phone_signup_attempt(phone_hash) values(phash);
 nm:=trim(regexp_replace(coalesce(args->>'name',''),'[[:space:]]+',' ','g'));
 em:=lower(trim(coalesce(args->>'email','')));
 if ph is null or char_length(nm) not between 3 and 120 or nm!~ '[[:alpha:]]' or coalesce(args->>'birth','')!~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
 or (em<>'' and (char_length(em)>254 or em !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' or em like '%.invalid'))
 or args->'accept' is distinct from 'true'::jsonb then return generic;end if;
 begin dob:=(args->>'birth')::date;exception when datetime_field_overflow or invalid_datetime_format then return generic;end;
 if dob<date '1900-01-01' or dob>(now() at time zone 'America/Sao_Paulo')::date then return generic;end if;
 select * into strict h from pintart_private.state_head where id=1 for update;
 if exists(select 1 from pintart_core.clients c where pintart_private.phone_login_normalize(c.phone)=ph or (em<>'' and c.email=em)) then return generic;end if;
 prior:=pintart_core.reconstruct_state();
 if not pintart_core.snapshot_integrity() or (select source_version from pintart_core.sync_cursor where id=1) is distinct from h.version then raise exception 'Dados indisponíveis. Consulte o estúdio.' using errcode='23514';end if;
 cid:=gen_random_uuid()::text;
 if em='' then em:='portal-'||cid||'@pintart.invalid';end if;
 p:=jsonb_set(prior,'{clients}',(prior->'clients')||jsonb_build_array(jsonb_build_object(
 'id',cid,'name',nm,'phone',ph,'birth',dob::text,'email',em,'last','','cashback',0,'noshow',0,'notes','','consent',false,
 'emailNotifications',false,'maintenanceEmailConsent',false,'signupSource','portal','registeredAt',now())));
 perform pintart_private.validate_payload(p,prior);
 perform pintart_private.validate_finance_transition(p,prior);
 perform pintart_private.validate_fiscal(p);
 perform pintart_private.validate_directory(p,prior);
 perform pintart_private.validate_stock_packages(p,prior);
 -- Only the new client is appended; all preexisting appointments, cashbacks and ledgers are identical.
 -- Signal and cashback transition validators are administrative-only and are not applicable to this insert.
 insert into pintart_private.state_backup(id,version,payload,original_updated_at,original_updated_by,captured_at)
 values(1,h.version,prior,h.updated_at,h.updated_by,now()) on conflict(id) do update set version=excluded.version,payload=excluded.payload,original_updated_at=excluded.original_updated_at,original_updated_by=excluded.original_updated_by,captured_at=excluded.captured_at;
 perform pintart_core.sync_state(p,h.version+1);
 perform pintart_core.sync_pix_document(p);
 perform pintart_core.sync_document_metadata(p);
 if not pintart_core.snapshot_integrity() or pintart_core.reconstruct_state() is distinct from p then raise exception 'Falha de integridade.' using errcode='23514';end if;
 update pintart_private.state_head set version=h.version+1,updated_at=now(),updated_by=null where id=1;
 insert into pintart_private.audit(version,actor) values(h.version+1,null);
 insert into pintart_private.phone_identities(client_id) values(cid);
 return jsonb_build_object('ok',true);
exception when unique_violation then return generic;
end $function$
;
CREATE OR REPLACE FUNCTION pintart_private.phone_login_normalize(v text)
 RETURNS text
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare digits text;
begin
 if length(coalesce(v,''))>30 or coalesce(v,'')!~ '^[+0-9 ()-]+$' then return null; end if;
 v:=trim(v);
 if position('+' in substring(v from 2))>0 or (left(v,1)='+' and left(v,3)<>'+55') then return null;end if;
 digits:=regexp_replace(v,'[^0-9]','','g');
 if left(v,1)<>'+' and length(digits) between 10 and 11 then digits:='55'||digits; end if;
 if digits!~ '^55[1-9][0-9][0-9]{8,9}$' then return null; end if;
 return '+'||digits;
end $function$
;

