begin;
do $qa$
declare p jsonb; base jsonb; q jsonb; outv jsonb; req uuid; redreq uuid; expire_req uuid; aid text; ver int; d date:=(now() at time zone 'America/Sao_Paulo')::date+3; uid uuid:=gen_random_uuid(); uid2 uuid:=gen_random_uuid(); adm uuid:=gen_random_uuid(); token text:=encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex'); token2 text:=encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex'); rejected boolean;
begin
 if exists(select 1 from pintart_core.clients) or exists(select 1 from pintart_core.appointments) or exists(select 1 from pintart_private.portal_requests) then raise exception 'Homologação não está vazia';end if;
 select payload,version into strict base,ver from public.pintart_state where id=1;
 ver:=greatest(ver,coalesce((select max(version) from pintart_private.audit),0));
 p:=base||jsonb_build_object('settings',(base->'settings')||jsonb_build_object('days','Segunda, terça, quarta, quinta, sexta, sábado e domingo','publicOpen',true,'portalWait',true,'months',3,'openMonths',jsonb_build_array(to_char(d,'YYYY-MM')),'portalPriority',false,'portalCategoryConfig',jsonb_build_array(jsonb_build_object('name','Alongamento','order',1,'visible',true)),'maxNoShow',3,'noShowAction','Exigir sinal','signal',100,'portalPix',true,'pix','qa@example.invalid','pixName','PINTART QA','pixCity','BLUMENAU'),
 'clients','[{"id":"qa-green","name":"QA Verde","email":"qa-green@example.invalid","phone":"+5547999990000","birth":"2000-01-01","cashback":0,"noshow":0,"consent":false,"paymentFlag":"green","paymentAdvancePercent":0},{"id":"qa-red","name":"QA Vermelha","email":"qa-red@example.invalid","phone":"+5547999990001","birth":"2000-01-01","cashback":0,"noshow":1,"consent":false,"paymentFlag":"red","paymentAdvancePercent":100}]'::jsonb,
 'services','[{"id":"qa-ext","name":"Alongamento de Unhas","price":200,"duration":60,"active":true,"approvalMode":"always","cat":"Alongamento","max":0},{"id":"qa-maint","name":"Manutenção QA","price":100,"duration":60,"active":true,"approvalMode":"always","cat":"Alongamento","max":0}]'::jsonb);
 -- Every day is open for synthetic future dates.
 p:=jsonb_set(p,'{settings,weeklyHours}',(select jsonb_object_agg(i::text,jsonb_build_object('enabled',true,'start','08:00','end','20:00','periods',jsonb_build_array(jsonb_build_object('start','08:00','end','20:00')))) from generate_series(0,6) i));
 perform pintart_private.validate_payload(p,base);
 perform pintart_core.sync_state(p,ver+1);perform pintart_core.sync_document_metadata(p);update pintart_private.state_head set version=ver+1 where id=1;
 if not pintart_core.snapshot_integrity() then raise exception 'Fixture integrity';end if;
 insert into pintart_private.phone_identities(client_id,owner_uid,enabled,revision) values('qa-green',uid,true,1),('qa-red',uid2,true,1);
 insert into pintart_private.phone_portal_session(token_hash,client_id,user_id,revision,identity_hash) values(sha256(convert_to(token,'UTF8')),'qa-green',uid,1,pintart_private.phone_login_digest('+5547999990000|2000-01-01')),(sha256(convert_to(token2,'UTF8')),'qa-red',uid2,1,pintart_private.phone_login_digest('+5547999990001|2000-01-01'));
 if (pintart_private.booking_payment_policy(p,'qa-green','qa-ext')->>'percent')::int<>50 or (pintart_private.booking_payment_policy(p,'qa-red','qa-maint')->>'percent')::int<>100 or (pintart_private.booking_payment_policy(p,'qa-green','qa-maint')->>'percent')::int<>0 then raise exception 'policy';end if;
 q:=pintart_private.pintart_phone_portal(token,'slots',jsonb_build_object('service_id','qa-ext','date',d));
 if q->>'payment_amount'<>'100.00' and (q->>'payment_amount')::numeric<>100 then raise exception 'quote %',q;end if;
 if not q->'slots' ? '10:00' then raise exception 'no fixture slot %',q;end if;
 outv:=pintart_private.pintart_phone_portal(token,'request',jsonb_build_object('service_id','qa-ext','date',d,'time','10:00','price',200,'duration',60));
 req:=(outv->>'id')::uuid;
 if outv->>'payment_required' is distinct from 'true' or outv->>'confirmed' is distinct from 'false' or (outv->>'payment_amount')::numeric<>100 then raise exception 'hold %',outv;end if;
 q:=pintart_private.pintart_phone_portal(token2,'slots',jsonb_build_object('service_id','qa-maint','date',d));
 if q->'slots' ? '10:00' then raise exception 'double booking slot leak';end if;
 rejected:=false;begin perform pintart_private.pintart_phone_portal(token2,'deposit_claim',jsonb_build_object('id',req));exception when invalid_parameter_value then rejected:=true;end;
 if not rejected then raise exception 'ownership bypass';end if;
 q:=pintart_private.pintart_phone_portal(token,'deposit_details',jsonb_build_object('id',req));
 if (q->>'amount')::numeric<>100 then raise exception 'Pix quote';end if;
 q:=pintart_private.pintart_phone_portal(token,'deposit_claim',jsonb_build_object('id',req));
 if q->>'payment_claimed' is distinct from 'true' or (q->>'payment_expires_at')::timestamptz<>now()+interval '48 hours' then raise exception '48h %',q;end if;
 if not exists(select 1 from pintart_private.portal_activity where client_id='qa-green' and title='Pix informado') then raise exception 'notification';end if;
 outv:=pintart_private.pintart_phone_portal(token2,'request',jsonb_build_object('service_id','qa-maint','date',d,'time','12:00','price',100,'duration',60));
 redreq:=(outv->>'id')::uuid;
 q:=pintart_private.pintart_phone_portal(token2,'deposit_claim',jsonb_build_object('id',redreq));
 if q->>'payment_expires_at' is not null or (q->>'payment_amount')::numeric<>100 then raise exception 'red expiry %',q;end if;
 outv:=pintart_private.pintart_phone_portal(token,'request',jsonb_build_object('service_id','qa-ext','date',d,'time','14:00','price',200,'duration',60));
 expire_req:=(outv->>'id')::uuid;
 update pintart_private.portal_requests set payment_expires_at=now()-interval '1 second' where id=expire_req;
 q:=pintart_private.pintart_phone_portal(token2,'slots',jsonb_build_object('service_id','qa-maint','date',d));
 if not q->'slots' ? '14:00' or (select status from pintart_private.portal_requests where id=expire_req)<>'Cancelado' then raise exception 'expiry/release';end if;
 insert into auth.users(id,email,email_confirmed_at,aud,role) values(adm,'qa-admin@example.invalid',now(),'authenticated','authenticated');
 insert into pintart_private.admins(email,user_id) values('qa-admin@example.invalid',adm);
 perform set_config('request.jwt.claim.sub',adm::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',adm,'role','authenticated','aal','aal2')::text,true);
 select version into ver from public.pintart_state where id=1;
 rejected:=false;begin perform pintart_private.portal_gateway('admin_decide',jsonb_build_object('id',req,'decision','approve','version',ver));exception when invalid_parameter_value then rejected:=true;end;
 if not rejected then raise exception 'approved without bank confirmation';end if;
 outv:=pintart_private.portal_gateway('admin_decide',jsonb_build_object('id',req,'decision','approve','version',ver,'payment_confirmed',true,'credit_date',(now() at time zone 'America/Sao_Paulo')::date,'bank_reference','QA-REF-012345'));
 aid:=outv->>'appointment_id';
 select payload into p from public.pintart_state where id=1;
 if not exists(select 1 from pintart_core.appointments where id=aid and status='Confirmado') or pintart_private.net_pix_advance(p,aid)<>100 then raise exception 'Confirmed state/ledger invalid %',outv;end if;
 if not pintart_core.snapshot_integrity() then raise exception 'integrity';end if;
end $qa$;
rollback;
select 'PASS: policy, quote, hold, double-booking, ownership, declaration, 48h, flag indefinite, release, bank verification, ledger and integrity' result;