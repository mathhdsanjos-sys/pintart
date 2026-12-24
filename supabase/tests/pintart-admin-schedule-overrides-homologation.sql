-- Isolated HOMOLOGATION ONLY. Every fixture and change is rolled back.
begin;
do $test$
declare
 p jsonb; base jsonb; outv jsonb; x jsonb; q jsonb; r jsonb; wid uuid; wid2 uuid; direct_id text; aid uuid:=gen_random_uuid();
 uid uuid:=gen_random_uuid(); uid2 uuid:=gen_random_uuid(); uid3 uuid:=gen_random_uuid(); token2 text:=encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex'); token3 text:=encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex'); token text:=encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex');
 d date:=(now() at time zone 'America/Sao_Paulo')::date+1; ver integer; failed boolean; tests integer:=0;
begin
 if exists(select 1 from pintart_core.clients) or exists(select 1 from pintart_core.appointments)
 or exists(select 1 from pintart_private.portal_requests) or exists(select 1 from pintart_private.portal_waitlist)
 then raise exception 'Not an empty homologation fixture database';end if;
 select payload,version into strict base,ver from public.pintart_state where id=1;
 p:=base||jsonb_build_object('settings',(base->'settings')||'{"days":"Segunda, terça, quarta, quinta, sexta, sábado e domingo","publicOpen":true,"portalWait":true,"months":3,"portalPriority":false,"portalCategoryConfig":[{"name":"Oculta","order":2,"visible":false},{"name":"Alongamento","order":1,"visible":true}],"maxNoShow":3,"noShowAction":"Exigir sinal","signal":30,"portalPix":true,"pix":"qa@example.invalid","pixName":"PINTART QA","pixCity":"BLUMENAU"}'::jsonb,
 'clients','[{"id":"qa-client","name":"QA Fictícia","email":"qa-client@example.com","phone":"+5547999990000","birth":"2000-01-01","cashback":0,"noshow":0,"consent":false,"slotAlerts":true,"emailNotifications":true}]'::jsonb,
 'services','[{"id":"qa-basic","name":"QA Básica","price":100,"duration":60,"active":true,"approvalMode":"always","description":"Gel branco com brilho","cat":"Alongamento","subcat":"Manutenção","allowedAddons":["qa-repair"],"addonReminder":"Unha quebrada?"},{"id":"qa-decor","name":"QA Decorada","price":150,"duration":90,"active":true,"approvalMode":"new","description":"Glitter e francesinha","cat":"Oculta"},{"id":"qa-manual","name":"QA Manual","price":120,"duration":60,"active":true},{"id":"qa-repair","name":"QA Reposição","price":15,"duration":10,"active":true,"addonOnly":true,"addonMax":10}]'::jsonb,
 'gallery','[{"id":"qa-white","name":"QA Gel branco","image":"https://example.invalid/white.jpg","serviceId":"qa-basic","active":true},{"id":"qa-glitter","name":"QA Glitter","image":"https://example.invalid/glitter.jpg","serviceId":"qa-decor","active":true}]'::jsonb);
 p:=jsonb_set(p,'{clients}',p->'clients'||'[{"id":"qa-risk","name":"QA Faltas","email":"qa-risk@example.invalid","phone":"+5547999990001","birth":"2000-01-01","cashback":0,"noshow":0,"consent":false},{"id":"qa-recurring","name":"QA Recorrente","email":"qa-recurring@example.invalid","phone":"+5547999990002","birth":"2000-01-01","cashback":0,"noshow":0,"consent":false}]'::jsonb);
 p:=jsonb_set(p,'{appointments}',jsonb_build_array(jsonb_build_object('id','qa-done','client','qa-recurring','service','qa-basic','date',d-3,'time','10:00','duration',60,'price',100,'status','Concluído','extras',0,'cost',0,'completedAt',d-3,'paymentMethod','Dinheiro')));
 p:=jsonb_set(p,'{ledger}',jsonb_build_array(jsonb_build_object('id','qa-entry','date',d-3,'type','Entrada','status','Pago','amount',100,'method','Dinheiro','appointmentId','qa-done')));
 p:=jsonb_set(p,'{revisions}',jsonb_build_array(jsonb_build_object('id','qa-rev','service','qa-basic','date',d,'price',120)));
 -- Set seven independent days; live settings are not touched.
 p:=jsonb_set(p,'{settings,weeklyHours}',(select jsonb_object_agg(i::text,'{"enabled":true,"start":"07:00","end":"21:00","periods":[{"start":"07:00","end":"12:00"},{"start":"13:30","end":"21:00"}]}'::jsonb) from generate_series(0,6) i));
 p:=jsonb_set(p,'{settings,start}','"07:00"');p:=jsonb_set(p,'{settings,end}','"21:00"');
 p:=jsonb_set(p,'{settings,agendaExceptions}',jsonb_build_array(jsonb_build_object('date',d+1,'enabled',true,'start','08:00','end','18:00','periods',jsonb_build_array(jsonb_build_object('start','08:00','end','11:45'),jsonb_build_object('start','13:15','end','18:00')))));
 if pintart_private.day_capacity(p,d)<>750 then raise exception 'Working capacity excludes lunch';end if;
 if pintart_private.day_capacity(jsonb_set(p,'{settings,agendaBlocks}',jsonb_build_array(jsonb_build_object('date',d,'start','11:30','end','14:00'))),d)<>690 then raise exception 'Block overlaps two periods incorrectly';end if;
 if not pintart_private.slot_fits_work_period(p,d,'11:00',60,true) or pintart_private.slot_fits_work_period(p,d,'11:00',80,true)
 or pintart_private.slot_fits_work_period(p,d,'12:30',60,true) or not pintart_private.slot_fits_work_period(p,d,'13:30',80,true) then raise exception 'Period boundary wrong';end if;
 if not exists(select 1 from pintart_private.work_slot_starts(p,d+1,60) s where s::time='13:15'::time) or exists(select 1 from pintart_private.work_slot_starts(p,d+1,60) s where s::time='13:30'::time) then raise exception 'Exceptional period independent grid wrong';end if;
 if pintart_private.valid_work_periods('{"start":"07:00","end":"21:00","periods":[{"start":"07:00","end":"13:30"},{"start":"12:00","end":"21:00"}]}') then raise exception 'Overlap accepted';end if;
 x:=jsonb_set(p,'{appointments}',p->'appointments'||jsonb_build_array(jsonb_build_object('id','qa-gap','status','Confirmado','client','qa-client','service','qa-basic','date',d,'time','12:15','duration',60)));
 failed:=false;begin perform pintart_private.validate_schedule_extensions(x,p);exception when check_violation then failed:=true;end;if not failed then raise exception 'Manual new booking in gap allowed';end if;
 perform pintart_private.validate_schedule_extensions(x,x); -- Existing booking is preserved.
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
 if outv->>'session_expired'='true' then raise exception 'Session expired';end if;
 select y into x from jsonb_array_elements(outv->'services') y where y->>'id'='qa-basic';
 if x->>'approval_mode'<>'automatic' or x->>'category_order'<>'1' then raise exception 'Direct/catalog default failed: %',x;end if;
 if exists(select 1 from jsonb_array_elements(outv->'services') y where y->>'id'='qa-decor') then raise exception 'Hidden category leaked';end if;
 failed:=false;begin perform pintart_private.pintart_phone_portal(token,'slots',jsonb_build_object('service_id','qa-decor','date',d));exception when invalid_parameter_value then failed:=true;end;if not failed then raise exception 'Hidden service bookable';end if;
 outv:=pintart_private.pintart_phone_portal(token,'slots',jsonb_build_object('service_id','qa-basic','date',d,'addons',jsonb_build_array(jsonb_build_object('id','qa-repair','qty',2)),'reminder_ack',true));
 if (outv->>'price')::numeric<>150 or (outv->>'duration')::int<>80 or not (outv->'slots' ? '09:00') then raise exception 'Quote/availability failed: %',outv;end if;
 if outv->'slots' ? '11:00' or outv->'slots' ? '12:30' or not (outv->'slots' ? '10:30') or not (outv->'slots' ? '13:30') then raise exception 'Customer slots span pause: %',outv;end if;
 failed:=false;begin perform pintart_private.pintart_phone_portal(token,'request',jsonb_build_object('service_id','qa-basic','date',d,'time','11:00','price',150,'duration',80,'addons',jsonb_build_array(jsonb_build_object('id','qa-repair','qty',2)),'reminder_ack',true,'price_ack',outv#>>'{price_ack,version}'));exception when invalid_parameter_value then failed:=true;end;if not failed then raise exception 'Customer request spans pause';end if;
 -- New time changes also must fit inside one continuous period.
 if pintart_private.portal_change_slot(p,'qa-done',d,'12:30',60) or not pintart_private.portal_change_slot(p,'qa-done',d,'13:30',60) then raise exception 'Reschedule gap logic wrong';end if;
 outv:=pintart_private.pintart_phone_portal(token,'slots',jsonb_build_object('service_id','qa-basic','date',d,'addons',jsonb_build_array(jsonb_build_object('id','qa-repair','qty',2)),'reminder_ack',true));
 outv:=pintart_private.pintart_phone_portal(token,'request',jsonb_build_object('service_id','qa-basic','date',d,'time','09:00','price',150,'duration',80,'addons',jsonb_build_array(jsonb_build_object('id','qa-repair','qty',2)),'reminder_ack',true,'price_ack',outv#>>'{price_ack,version}'));
 if outv->>'confirmed' is distinct from 'true' then raise exception 'Booking not direct: %',outv;end if;
 direct_id:=outv->>'appointment_id';
 outv:=pintart_private.pintart_phone_portal(token,'pix_details',jsonb_build_object('appointment_id',direct_id,'kind','full'));
 if (outv->>'amount')::numeric<>150 or outv->>'kind'<>'full' then raise exception 'Full Pix quote failed: %',outv;end if;
 outv:=pintart_private.pintart_phone_portal(token,'pix_details',jsonb_build_object('appointment_id',direct_id,'kind','signal'));
 if (outv->>'amount')::numeric<>45 then raise exception 'Signal Pix quote failed: %',outv;end if;
 failed:=false;begin perform pintart_private.pintart_phone_portal(token2,'wait_join',jsonb_build_object('service_id','qa-basic','date',d,'period','any','desired_times',jsonb_build_array('12:30'),'reminder_ack',true));exception when invalid_parameter_value then failed:=true;end;if not failed then raise exception 'Waitlist accepts lunch';end if;
 -- A matching available slot must not be added to the waiting list.
 failed:=false;begin perform pintart_private.pintart_phone_portal(token2,'wait_join',jsonb_build_object('service_id','qa-basic','date',d,'period','any','desired_times',jsonb_build_array('14:00'),'reminder_ack',true));exception when invalid_parameter_value then failed:=true;end;if not failed then raise exception 'Waitlist accepted while slot open';end if;
 outv:=pintart_private.pintart_phone_portal(token2,'wait_join',jsonb_build_object('service_id','qa-basic','date',d,'period','any','desired_times',jsonb_build_array('09:00'),'reminder_ack',true));wid:=(outv->>'id')::uuid;
 update pintart_private.portal_waitlist set created_at=now()-interval '1 minute' where id=wid;
 outv:=pintart_private.pintart_phone_portal(token3,'wait_join',jsonb_build_object('service_id','qa-basic','date',d,'period','any','desired_times',jsonb_build_array('09:00'),'reminder_ack',true));wid2:=(outv->>'id')::uuid;
 if (select count(*) from pintart_private.portal_waitlist where status='Aguardando')<>2 then raise exception 'Two waiters not queued';end if;
 -- Cancel the existing booking inside the synthetic, rollback-only snapshot.
 select payload,version into p,ver from public.pintart_state where id=1;
 x:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when a->>'id'=direct_id then a||'{"status":"Cancelado"}'::jsonb else a end) from jsonb_array_elements(p->'appointments') a));
 perform pintart_private.validate_payload(x,p);
 perform pintart_core.sync_state(x,ver+1);perform pintart_core.sync_document_metadata(x);update pintart_private.state_head set version=ver+1 where id=1;
 if pintart_private.refresh_waitlist()<>1 then raise exception 'FIFO first offer not produced';end if;
 if not exists(select 1 from pintart_private.portal_waitlist where id=wid and status='Ofertada' and offer_time='09:00'::time) or not exists(select 1 from pintart_private.portal_waitlist where id=wid2 and status='Aguardando') then raise exception 'FIFO priority wrong';end if;
 if not exists(select 1 from pintart_private.relationship_notices where kind='wait_offer' and subject_id=wid::text) then raise exception 'Wait offer notification missing';end if;
 outv:=pintart_private.pintart_phone_portal(token,'slots',jsonb_build_object('service_id','qa-basic','date',d,'reminder_ack',true));
 if outv->'slots' ? '09:00' then raise exception 'Reserved priority slot shown to other customer';end if;
 update pintart_private.portal_waitlist set expires_at=now()-interval '1 second' where id=wid;
 perform pintart_private.refresh_waitlist();
 if not exists(select 1 from pintart_private.portal_waitlist where id=wid and status='Expirada') or not exists(select 1 from pintart_private.portal_waitlist where id=wid2 and status='Ofertada') then raise exception 'Offer did not advance';end if;
 outv:=pintart_private.pintart_phone_portal(token3,'wait_accept',jsonb_build_object('id',wid2,'offer_date',d,'time','09:00','confirmed_price','120.00'));
 if outv->>'confirmed' is distinct from 'true' then raise exception 'Wait acceptance did not confirm: %',outv;end if;
 -- A manual vacancy alert is restricted to customers who explicitly opted in.
 insert into auth.users(id,email,email_confirmed_at,aud,role) values(aid,'qa-admin@example.invalid',now(),'authenticated','authenticated');
 insert into pintart_private.admins(email,user_id) values('qa-admin@example.invalid',aid);
 perform set_config('request.jwt.claim.sub',aid::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',aid,'role','authenticated','aal','aal2')::text,true);
 failed:=false;begin perform pintart_private.relationship_admin('slot_alert',jsonb_build_object('date',d,'time','12:30','audience','all','client_ids','[]'::jsonb));exception when invalid_parameter_value then failed:=true;end;if not failed then raise exception 'Alert sent for lunch';end if;
 outv:=pintart_private.relationship_admin('slot_alert',jsonb_build_object('date',d,'time','14:00','audience','all','client_ids','[]'::jsonb));
 if outv->>'count'<>'1' then raise exception 'Consent filter failed: %',outv;end if;
 if not exists(select 1 from pintart_private.relationship_notices where kind='slot_available' and client_id='qa-client') then raise exception 'Vacancy notice missing';end if;
 if not exists(select 1 from pintart_private.email_outbox o where kind='slot_available' and client_id='qa-client' and pintart_private.email_payload(o) is not null) then raise exception 'Vacancy email missing';end if;
 outv:=pintart_private.relationship_admin('slot_alert',jsonb_build_object('date',d,'time','14:00','audience','all','client_ids','[]'::jsonb));
 if outv->>'count'<>'0' then raise exception 'Duplicate vacancy alert';end if;
 -- Exercise the authenticated administrative write path with four actual
 -- synthetic reservations, including overlapping and out-of-hours slots.
 select payload,version into p,ver from public.pintart_state where id=1;
 x:=p->'appointments'||jsonb_build_array(
   jsonb_build_object('id','qa-admin-a','status','Confirmado','client','qa-recurring','service','qa-basic','date',d+2,'time','10:00','duration',60,'price',120,'extras',0),
   jsonb_build_object('id','qa-admin-b','status','Pendente','client','qa-recurring','service','qa-basic','date',d+2,'time','10:30','duration',60,'price',120,'extras',0),
   jsonb_build_object('id','qa-admin-lunch','status','Confirmado','client','qa-risk','service','qa-basic','date',d+2,'time','12:30','duration',60,'price',120,'extras',0),
   jsonb_build_object('id','qa-admin-late','status','Confirmado','client','qa-risk','service','qa-basic','date',d+2,'time','22:00','duration',60,'price',120,'extras',0));
 -- The same privileged account without AAL2 must not override overlap.
 perform set_config('request.jwt.claims',jsonb_build_object('sub',aid,'role','authenticated','aal','aal1')::text,true);
 failed:=false;begin perform pintart_private.admin_state_dispatch('save',jsonb_build_object('version',ver,'patch',jsonb_build_object('appointments',x),'remove','[]'::jsonb));exception when check_violation or insufficient_privilege then failed:=true;end;if not failed then raise exception 'AAL1 override accepted';end if;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',aid,'role','authenticated','aal','aal2')::text,true);
 outv:=pintart_private.admin_state_dispatch('save',jsonb_build_object('version',ver,'patch',jsonb_build_object('appointments',x),'remove','[]'::jsonb));
 if (outv->>'version')::int<>ver+1 or (select count(*) from pintart_core.appointments where id like 'qa-admin-%')<>4 then raise exception 'Admin override did not persist';end if;
 if not exists(select 1 from pintart_core.appointments a join pintart_core.appointments b on a.slot && b.slot where a.id='qa-admin-a' and b.id='qa-admin-b') then raise exception 'Overlap was not persisted';end if;
 -- Booking a different available slot after an overlap must not fail global validation.
 perform set_config('request.jwt.claim.sub','',true);perform set_config('request.jwt.claims','{}',true);
 outv:=pintart_private.pintart_phone_portal(token,'slots',jsonb_build_object('service_id','qa-basic','date',d+2,'reminder_ack',true));
 if outv->'slots' ? '10:00' or outv->'slots' ? '10:30' or outv->'slots' ? '11:00' or outv->'slots' ? '12:30' or outv->'slots' ? '22:00' or not(outv->'slots' ? '15:00') then raise exception 'Override exposed to portal or valid slot missing: %',outv;end if;
 select payload,version into p,ver from public.pintart_state where id=1;
 if pintart_private.portal_change_slot(p,'qa-admin-lunch',d+2,'10:30',60) then raise exception 'Customer reschedule overlaps admin';end if;
 failed:=false;begin perform pintart_private.pintart_phone_portal(token,'request',jsonb_build_object('service_id','qa-basic','date',d+2,'time','10:30','price',120,'duration',60,'reminder_ack',true,'price_ack',outv#>>'{price_ack,version}'));exception when invalid_parameter_value then failed:=true;end;if not failed then raise exception 'Portal forced conflicting request';end if;
 failed:=false;begin perform pintart_private.pintart_phone_portal(token,'request',jsonb_build_object('service_id','qa-basic','date',d+2,'time','12:30','price',120,'duration',60,'reminder_ack',true,'price_ack',outv#>>'{price_ack,version}'));exception when invalid_parameter_value then failed:=true;end;if not failed then raise exception 'Portal forced lunch request';end if;
 outv:=pintart_private.pintart_phone_portal(token,'request',jsonb_build_object('service_id','qa-basic','date',d+2,'time','15:00','price',120,'duration',60,'reminder_ack',true,'price_ack',outv#>>'{price_ack,version}'));
 if outv->>'confirmed' is distinct from 'true' then raise exception 'Customer independent booking failed after admin overlap: %',outv;end if;
 -- Direct non-admin validator must also reject arbitrary overlapping additions.
 select payload,version into p,ver from public.pintart_state where id=1;
 x:=jsonb_set(p,'{appointments}',p->'appointments'||jsonb_build_array(jsonb_build_object('id','qa-forged','status','Confirmado','client','qa-client','service','qa-basic','date',d+2,'time','10:15','duration',60,'price',120,'extras',0)));
 failed:=false;begin perform pintart_private.validate_payload(x,p);exception when check_violation then failed:=true;end;if not failed then raise exception 'Non-admin overlapping appointment accepted';end if;
 -- New-recurring priority is based on union, not double-counting overlapping minutes.
 x:=jsonb_set(jsonb_set(jsonb_set(p,'{settings,portalPriority}','true'),'{settings,priority}','15'),'{settings,priorityReleaseDays}','0');
 if pintart_private.priority_allows_new(x,'qa-client',d+2) then raise exception 'Recurring overlap inflated capacity';end if;
 if not pintart_core.snapshot_integrity() then raise exception 'Integrity failed';end if;
end $test$;
rollback;
select 'PASS: split hours, portal rejection, FIFO, PIX, authorized admin overlap/lunch/late, AAL1 rejection, separate portal booking, forged request rejection, union priority, integrity' result;
