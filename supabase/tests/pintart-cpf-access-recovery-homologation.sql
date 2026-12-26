begin;
do $qa$
declare p jsonb; base jsonb; q jsonb; outv jsonb; req uuid; redreq uuid; expire_req uuid; aid text; ver int; d date:=(now() at time zone 'America/Sao_Paulo')::date+3; uid uuid:=gen_random_uuid(); uid2 uuid:=gen_random_uuid(); adm uuid:=gen_random_uuid(); token text:=encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex'); token2 text:=encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex'); rejected boolean; a jsonb; pin_code text; doc1 text:='12345678909'; doc2 text:='98765432100'; missing text:='11144477735'; before_count integer;
begin
 if exists(select 1 from pintart_core.clients) or exists(select 1 from pintart_core.appointments) or exists(select 1 from pintart_private.portal_requests) then raise exception 'Homologação não está vazia';end if;
 select payload,version into strict base,ver from public.pintart_state where id=1;
 ver:=greatest(ver,coalesce((select max(version) from pintart_private.audit),0));
 p:=base||jsonb_build_object('settings',(base->'settings')||jsonb_build_object('days','Segunda, terça, quarta, quinta, sexta, sábado e domingo','publicOpen',true,'portalWait',true,'months',3,'openMonths',jsonb_build_array(to_char(d,'YYYY-MM')),'portalPriority',false,'portalCategoryConfig',jsonb_build_array(jsonb_build_object('name','Alongamento','order',1,'visible',true)),'maxNoShow',3,'noShowAction','Exigir sinal','signal',100,'portalPix',true,'pix','qa@example.com','pixName','PINTART QA','pixCity','BLUMENAU'),
 'clients','[{"id":"qa-green","name":"QA Verde","email":"qa-green@example.com","phone":"+5547999990000","birth":"2000-01-01","cashback":0,"noshow":0,"consent":false,"paymentFlag":"green","paymentAdvancePercent":0},{"id":"qa-red","name":"QA Vermelha","email":"qa-red@example.com","phone":"+5547999990001","birth":"2000-01-01","cashback":0,"noshow":1,"consent":false,"paymentFlag":"red","paymentAdvancePercent":100}]'::jsonb,
 'services','[{"id":"qa-ext","name":"Alongamento de Unhas","price":200,"duration":60,"active":true,"approvalMode":"always","cat":"Alongamento","max":0},{"id":"qa-maint","name":"Manutenção QA","price":100,"duration":60,"active":true,"approvalMode":"always","cat":"Alongamento","max":0}]'::jsonb);
 -- Every day is open for synthetic future dates.
 p:=jsonb_set(p,'{settings,weeklyHours}',(select jsonb_object_agg(i::text,jsonb_build_object('enabled',true,'start','08:00','end','20:00','periods',jsonb_build_array(jsonb_build_object('start','08:00','end','20:00')))) from generate_series(0,6) i));
 perform pintart_private.validate_payload(p,base);
 perform pintart_core.sync_state(p,ver+1);perform pintart_core.sync_document_metadata(p);update pintart_private.state_head set version=ver+1 where id=1;
 if not pintart_core.snapshot_integrity() then raise exception 'Fixture integrity';end if;
 insert into pintart_private.phone_identities(client_id,owner_uid,enabled,revision) values('qa-green',uid,true,1),('qa-red',uid2,true,1);
 insert into pintart_private.phone_portal_session(token_hash,client_id,user_id,revision,identity_hash) values(sha256(convert_to(token,'UTF8')),'qa-green',uid,1,pintart_private.phone_login_digest('+5547999990000|2000-01-01')),(sha256(convert_to(token2,'UTF8')),'qa-red',uid2,1,pintart_private.phone_login_digest('+5547999990001|2000-01-01'));
 
 if not pintart_private.valid_profile_cpf(doc1) or not pintart_private.valid_profile_cpf(doc2) or not pintart_private.valid_profile_cpf(missing) then raise exception 'QA invalid synthetic CPF';end if;
 insert into pintart_private.customer_details(client_id,cpf) values('qa-green',doc1),('qa-red',doc2);
 insert into pintart_private.first_access(client_id) values('qa-green');
 a:=jsonb_build_object('cpf',missing,'birth','2000-01-01','origin_ip','192.0.2.1','pin','');
 q:=public.pintart_first_access(a);if q->>'status' is distinct from 'not_registered' or q?'pin' then raise exception 'missing CPF %',q- 'pin';end if;
 a:=jsonb_build_object('cpf',doc1,'birth','2000-01-02','origin_ip','192.0.2.1','pin','');
 q:=public.pintart_first_access(a);if q->>'status' is distinct from 'invalid_credentials' or q?'pin' then raise exception 'wrong birth 1';end if;
 q:=public.pintart_first_access(a);if q->>'status' is distinct from 'invalid_credentials' or q?'pin' then raise exception 'wrong birth 2';end if;
 q:=public.pintart_first_access(a);if q->>'status' is distinct from 'recovery_required' or not q?'pin' or q->>'recipient' is distinct from 'qa-green@example.com' then raise exception 'third error recovery';end if;
 pin_code:=q->>'pin';
 q:=public.pintart_first_access(a||jsonb_build_object('pin',pin_code));
 if q->>'status' is distinct from 'recovery_invalid_data' or q?'token' then raise exception 'wrong birth with right pin';end if;
 q:=public.pintart_first_access(a||jsonb_build_object('birth','2000-01-01','pin',case when pin_code='000000' then '999999' else '000000' end));
 if q->>'status' is distinct from 'recovery_invalid_code' or q?'token' then raise exception 'wrong pin';end if;
 a:=a||jsonb_build_object('birth','2000-01-01','pin',pin_code);
 q:=public.pintart_first_access(a);if q->>'ok' is distinct from 'true' or not q?'token' then raise exception 'recovery success %',q-'token';end if;
 a:=a||jsonb_build_object('pin','');
 for i in 1..29 loop
 q:=public.pintart_first_access(a);if q->>'ok' is distinct from 'true' or not q?'token' then raise exception 'success login % %',i,q-'token';end if;
 end loop;
 q:=public.pintart_first_access(a);if q->>'status' is distinct from 'rate_limited' or q?'token' then raise exception '31st not blocked';end if;
 a:=jsonb_build_object('cpf',doc2,'birth','2000-01-01','origin_ip','192.0.2.2','pin','');
 q:=public.pintart_first_access(a);
 if q->>'status' is distinct from 'first_access_required' or not q?'pin' then raise exception 'first access';end if;
 q:=public.pintart_first_access(a||jsonb_build_object('pin',q->>'pin'));
 if q->>'ok' is distinct from 'true' or not exists(select 1 from pintart_private.first_access where client_id='qa-red') then raise exception 'first access confirm';end if;
 q:=public.pintart_first_access(a||jsonb_build_object('name','Duplicate test','email','duplicate@example.com','phone','+5547999990060','accept',true));
 if q->>'status' is distinct from 'already_registered' or q?'pin' then raise exception 'duplicate CPF blocked %',q-'pin';end if;
 if not pintart_core.snapshot_integrity() then raise exception 'integrity';end if;
end $qa$;
rollback;
select 'PASS: unknown CPF, wrong birth twice, third error requires email, correct code alone rejected, invalid code, recovered login, 30 successful logins, 31st blocked, first access, duplicate signup, integrity' result;