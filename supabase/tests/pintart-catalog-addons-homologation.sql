-- Isolated HOMOLOGATION ONLY. Every fixture and change is rolled back.
begin;
do $test$
declare
 p jsonb; base jsonb; outv jsonb; x jsonb; q jsonb; r jsonb; wid uuid; aid uuid:=gen_random_uuid();
 uid uuid:=gen_random_uuid(); uid2 uuid:=gen_random_uuid(); uid3 uuid:=gen_random_uuid(); token2 text:=encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex'); token3 text:=encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex'); token text:=encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex');
 d date:=(now() at time zone 'America/Sao_Paulo')::date+1; ver integer; failed boolean; tests integer:=0;
begin
 if exists(select 1 from pintart_core.clients) or exists(select 1 from pintart_core.appointments)
 or exists(select 1 from pintart_private.portal_requests) or exists(select 1 from pintart_private.portal_waitlist)
 then raise exception 'Not an empty homologation fixture database';end if;
 select payload,version into strict base,ver from public.pintart_state where id=1;
 p:=base||jsonb_build_object('settings',(base->'settings')||'{"days":"Segunda, terça, quarta, quinta, sexta, sábado e domingo","publicOpen":true,"portalWait":true,"months":3,"maxNoShow":3,"noShowAction":"Exigir sinal","signal":30}'::jsonb,
 'clients','[{"id":"qa-client","name":"QA Fictícia","email":"qa-client@example.invalid","phone":"+5547999990000","birth":"2000-01-01","cashback":0,"noshow":0,"consent":false}]'::jsonb,
 'services','[{"id":"qa-basic","name":"QA Básica","price":100,"duration":60,"active":true,"approvalMode":"automatic","description":"Gel branco com brilho","cat":"Alongamento","subcat":"Manutenção","allowedAddons":["qa-repair"],"addonReminder":"Unha quebrada?"},{"id":"qa-decor","name":"QA Decorada","price":150,"duration":90,"active":true,"approvalMode":"new","description":"Glitter e francesinha"},{"id":"qa-manual","name":"QA Manual","price":120,"duration":60,"active":true},{"id":"qa-repair","name":"QA Reposição","price":15,"duration":10,"active":true,"addonOnly":true,"addonMax":10}]'::jsonb,
 'gallery','[{"id":"qa-white","name":"QA Gel branco","image":"https://example.invalid/white.jpg","serviceId":"qa-basic","active":true},{"id":"qa-glitter","name":"QA Glitter","image":"https://example.invalid/glitter.jpg","serviceId":"qa-decor","active":true}]'::jsonb);
 p:=jsonb_set(p,'{clients}',p->'clients'||'[{"id":"qa-risk","name":"QA Faltas","email":"qa-risk@example.invalid","phone":"+5547999990001","birth":"2000-01-01","cashback":0,"noshow":3,"consent":false},{"id":"qa-recurring","name":"QA Recorrente","email":"qa-recurring@example.invalid","phone":"+5547999990002","birth":"2000-01-01","cashback":0,"noshow":0,"consent":false}]'::jsonb);
 p:=jsonb_set(p,'{appointments}',jsonb_build_array(jsonb_build_object('id','qa-done','client','qa-recurring','service','qa-basic','date',d-3,'time','10:00','duration',60,'price',100,'status','Concluído','extras',0,'cost',0,'completedAt',d-3,'paymentMethod','Dinheiro')));
 p:=jsonb_set(p,'{ledger}',jsonb_build_array(jsonb_build_object('id','qa-entry','date',d-3,'type','Entrada','status','Pago','amount',100,'method','Dinheiro','appointmentId','qa-done')));
 perform pintart_private.validate_payload(p,base);
 perform pintart_core.sync_state(p,ver+1);perform pintart_core.sync_document_metadata(p);
 update pintart_private.state_head set version=ver+1 where id=1;
 if not pintart_core.snapshot_integrity() or pintart_core.reconstruct_state() is distinct from p then raise exception 'Fixture integrity';end if;
 insert into pintart_private.phone_identities(client_id,owner_uid,enabled,revision) values('qa-client',uid,true,1);
 insert into pintart_private.phone_portal_session(token_hash,client_id,user_id,revision,identity_hash) values(sha256(convert_to(token,'UTF8')),'qa-client',uid,1,pintart_private.phone_login_digest('+5547999990000|2000-01-01'));
 insert into pintart_private.phone_identities(client_id,owner_uid,enabled,revision) values('qa-risk',uid2,true,1),('qa-recurring',uid3,true,1);
 insert into pintart_private.phone_portal_session(token_hash,client_id,user_id,revision,identity_hash) values
 (sha256(convert_to(token2,'UTF8')),'qa-risk',uid2,1,pintart_private.phone_login_digest('+5547999990001|2000-01-01')),
 (sha256(convert_to(token3,'UTF8')),'qa-recurring',uid3,1,pintart_private.phone_login_digest('+5547999990002|2000-01-01'));
 outv:=pintart_private.pintart_phone_portal(token,'catalog','{}');
 if outv->>'session_expired'='true' then raise exception 'Fixture session expired';end if;
 select y into x from jsonb_array_elements(outv->'services') y where y->>'id'='qa-basic';
 if x->>'subcategory'<>'Manutenção' or x->'addons'->0->>'id'<>'qa-repair' or x->>'description' is distinct from 'Gel branco com brilho' or x#>>'{photos,0,id}' is distinct from 'qa-white' or x->>'price' is distinct from '100' then raise exception 'Catalog service examples failed';end if;tests:=tests+1;
 select y into x from jsonb_array_elements(outv->'services') y where y->>'id'='qa-manual';
 if x->>'approval_mode' is distinct from 'always' then raise exception 'Legacy approval mode';end if;tests:=tests+1;
 -- Wrong service/image must be rejected, without creating any request.
 failed:=false;begin
 perform pintart_private.pintart_phone_portal(token,'request',jsonb_build_object('service_id','qa-basic','date',d,'time','09:00','price',100,'duration',60,'inspiration_id','qa-glitter','reminder_ack',true));
 exception when sqlstate '22023' then failed:=true;end;if not failed then raise exception 'Mismatched reference accepted';end if;tests:=tests+1;
 -- Book automatic with correct reference.
 outv:=pintart_private.pintart_phone_portal(token,'request',jsonb_build_object('service_id','qa-basic','date',d,'time','09:00','price',130,'duration',80,'inspiration_id','qa-white','addons',jsonb_build_array(jsonb_build_object('id','qa-repair','qty',2)),'reminder_ack',true));
 if outv->>'confirmed' is distinct from 'true' or not exists(select 1 from pintart_core.appointments where id=outv->>'appointment_id' and status='Confirmado') or not exists(select 1 from pintart_private.portal_requests where id=(outv->>'id')::uuid and inspiration_id='qa-white' and status='Aprovado' and price=130 and duration_minutes=80 and addons->0->>'qty'='2') then raise exception 'Automatic confirmation failed';end if;tests:=tests+1;
 -- Already occupied time cannot be double-booked.
 failed:=false;begin
 perform pintart_private.pintart_phone_portal(token,'request',jsonb_build_object('service_id','qa-basic','date',d,'time','10:00','price',100,'duration',60,'reminder_ack',true));
 exception when sqlstate '22023' then failed:=true;end;if not failed then raise exception 'Overlapping slot accepted';end if;tests:=tests+1;
 -- No completed attendance: new client approval remains manual.
 outv:=pintart_private.pintart_phone_portal(token,'request',jsonb_build_object('service_id','qa-decor','date',d,'time','11:00','price',150,'duration',90,'inspiration_id','qa-glitter'));
 if outv->>'confirmed' is distinct from 'false' or outv->>'status' is distinct from 'Solicitado' then raise exception 'New client approval skipped';end if;tests:=tests+1;
 outv:=pintart_private.pintart_phone_portal(token,'request',jsonb_build_object('service_id','qa-manual','date',d,'time','14:00','price',120,'duration',60));
 if outv->>'status' is distinct from 'Solicitado' then raise exception 'Legacy manual approval skipped';end if;tests:=tests+1;
 outv:=pintart_private.pintart_phone_portal(token,'wait_join',jsonb_build_object('service_id','qa-basic','date',d,'period','any','desired_dates',jsonb_build_array(d,d+2),'note','Também posso outro dia','inspiration_id','qa-white','addons',jsonb_build_array(jsonb_build_object('id','qa-repair','qty',2)),'reminder_ack',true));
 wid:=(outv->>'id')::uuid;
 if not exists(select 1 from pintart_private.portal_waitlist where id=wid and desired_dates=array[d,d+2] and note='Também posso outro dia' and addons->0->>'qty'='2') then raise exception 'Waitlist preferences lost';end if;tests:=tests+1;
 -- Synthetic administrator lives only during this rollback transaction.
 insert into auth.users(id,email,email_confirmed_at,aud,role) values(aid,'qa-admin@example.invalid',now(),'authenticated','authenticated');
 insert into pintart_private.admins(email,user_id) values('qa-admin@example.invalid',aid);
 perform set_config('request.jwt.claim.sub',aid::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',aid,'role','authenticated','aal','aal2')::text,true);
 -- Add another repair to a confirmed appointment, without changing the base service.
 p:=pintart_core.reconstruct_state();
 select z into x from jsonb_array_elements(p->'appointments') z where z->>'client'='qa-client' and z->>'date'=d::text and z->>'time'='09:00';
 q:=x||jsonb_build_object('addons',pintart_private.booking_addon_lines(p,'qa-basic',d,'[{"id":"qa-repair","qty":3}]'),'price',145,'duration',90);
 if not pintart_private.admin_addon_adjustment_ok(p,x,q) then raise exception 'Admin addon adjustment rejected';end if;
 if pintart_private.admin_addon_adjustment_ok(p,x,q||'{"price":99}'::jsonb) then raise exception 'Tampered price accepted';end if;
 r:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when z->>'id'=x->>'id' then q else z end) from jsonb_array_elements(p->'appointments') z));
 perform pintart_private.validate_payload(r,p);
 tests:=tests+1;
 outv:=pintart_private.portal_gateway('admin_waitlist',jsonb_build_object('operation','options','id',wid,'date',d+1));
 if not (outv->'times' ? '10:00') then raise exception 'Alternate date options unavailable';end if;
 outv:=pintart_private.portal_gateway('admin_waitlist',jsonb_build_object('operation','offer','id',wid,'date',d+1,'times',jsonb_build_array('10:00')));
 if not exists(select 1 from pintart_private.portal_waitlist where id=wid and offer_date=d+1 and desired_date=d and status='Ofertada') then raise exception 'Alternative offer not saved';end if;tests:=tests+1;
 failed:=false;begin perform pintart_private.pintart_phone_portal(token,'wait_accept',jsonb_build_object('id',wid,'offer_date',d,'time','10:00','confirmed_price','130.00'));exception when sqlstate '22023' then failed:=true;end;if not failed then raise exception 'Stale offer date accepted';end if;tests:=tests+1;
 failed:=false;begin perform pintart_private.pintart_phone_portal(token,'wait_accept',jsonb_build_object('id',wid,'offer_date',d+1,'time','10:00','confirmed_price','99.00'));exception when sqlstate '22023' then failed:=true;end;if not failed then raise exception 'Stale offer price accepted';end if;tests:=tests+1;
 outv:=pintart_private.pintart_phone_portal(token,'wait_accept',jsonb_build_object('id',wid,'offer_date',d+1,'time','10:00','confirmed_price','130.00'));
 if outv->>'status' is distinct from 'Aceita' or not exists(select 1 from pintart_core.appointments where client_id='qa-client' and appointment_date=d+1 and start_time='10:00'::time and status='Confirmado') then raise exception 'Alternate offer confirmation failed';end if;tests:=tests+1;
 -- A history of no-shows requiring a deposit must never auto-confirm.
 outv:=pintart_private.pintart_phone_portal(token2,'request',jsonb_build_object('service_id','qa-basic','date',d+3,'time','09:00','price',100,'duration',60,'reminder_ack',true));
 if outv->>'status' is distinct from 'Solicitado' or outv->>'confirmed' is distinct from 'false' then raise exception 'No-show deposit requirement bypassed';end if;tests:=tests+1;
 -- A completed attendance makes the client eligible for the conditional automatic policy.
 outv:=pintart_private.pintart_phone_portal(token3,'request',jsonb_build_object('service_id','qa-decor','date',d+3,'time','13:00','price',150,'duration',90,'inspiration_id','qa-glitter'));
 if outv->>'confirmed' is distinct from 'true' or not exists(select 1 from pintart_core.appointments where id=outv->>'appointment_id' and client_id='qa-recurring' and status='Confirmado') then raise exception 'Existing client booking requires manual approval';end if;tests:=tests+1;
 if (select count(*) from pintart_core.ledger_entries)<>1 or not exists(select 1 from pintart_core.ledger_entries where id='qa-entry' and amount=100) then raise exception 'Financial ledger modified by auto-confirm';end if;tests:=tests+1;
 if not pintart_core.snapshot_integrity() then raise exception 'Final integrity failed';end if;tests:=tests+1;
 raise notice 'PASS: % checks',tests;
end $test$;
rollback;
select 'PASS: integrated booking, waitlist, historical and approval regression' as result;
