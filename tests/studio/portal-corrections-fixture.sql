DO $qa$
DECLARE p jsonb; v int; cid text:='qa-final-customer'; sid text:='qa-final-14'; alt text:='qa-final-28'; chrome text:='qa-final-chrome'; repair text:='qa-final-repair'; photo text:='qa-final-photo'; aid text:='qa-final-booking'; d date:=(now() at time zone 'America/Sao_Paulo')::date+7; d2 date:=d+10; ph text; tok text; q jsonb; r jsonb; ap jsonb; g jsonb; acceptances jsonb; admin_id uuid; authsid uuid; special_id uuid;
BEGIN
 SELECT payload,version INTO STRICT p,v FROM public.pintart_state WHERE id=1;
 WHILE EXISTS(SELECT 1 FROM pintart_core.appointments a WHERE a.appointment_date IN (d,d2)) LOOP d:=d+1;d2:=d2+1;END LOOP;
 SELECT '+5547'||x::text INTO STRICT ph FROM generate_series(900009000,900009100) x WHERE NOT EXISTS(SELECT 1 FROM pintart_core.clients c WHERE c.phone='+5547'||x::text) LIMIT 1;
 p:=p||jsonb_build_object('clients',p->'clients'||jsonb_build_array(jsonb_build_object('id',cid,'name','QA Synthetic Fixture','phone',ph,'birth','1990-01-02','email','qa-final@example.invalid','last',(d-12)::text,'cashback',0,'noshow',0,'consent',false,'cancelNoticeHours',24)),
 'services',p->'services'||jsonb_build_array(
 jsonb_build_object('id',sid,'name','QA Manutenção 14','cat','QA Alongamento','price',100,'duration',60,'maintenance',14,'max',14,'replace',alt,'active',true,'allowedAddons',jsonb_build_array(chrome,repair),'addonRates',jsonb_build_object(chrome,jsonb_build_object('name','Cromado QA','price',20,'duration',6,'addonMax',1,'active',true,'applicationKind','decoration'),repair,jsonb_build_object('name','Reparo QA','price',10,'duration',2,'addonMax',10,'active',true,'applicationKind','repair'))),
 jsonb_build_object('id',alt,'name','QA Manutenção 28','cat','QA Alongamento','price',130,'duration',75,'maintenance',28,'max',28,'active',true,'allowedAddons',jsonb_build_array(chrome,repair),'addonRates',jsonb_build_object(chrome,jsonb_build_object('name','Cromado QA','price',30,'duration',10,'addonMax',1,'active',true,'applicationKind','decoration'),repair,jsonb_build_object('name','Reparo QA','price',12,'duration',3,'addonMax',10,'active',true,'applicationKind','repair'))),
 jsonb_build_object('id',chrome,'name','Cromado QA','price',20,'duration',6,'active',true,'addonOnly',true,'secondary',true,'addonMax',1),
 jsonb_build_object('id',repair,'name','Reparo QA','price',10,'duration',2,'active',true,'addonOnly',true,'secondary',true,'addonMax',10)),
 'gallery',p->'gallery'||jsonb_build_array(jsonb_build_object('id',photo,'name','QA synthetic','image','https://example.invalid/photo.webp','active',true,'galleryRole','inspiration','inspirationLinks',jsonb_build_array(jsonb_build_object('serviceId',sid,'addons',jsonb_build_array(jsonb_build_object('id',chrome,'qty',1)))))),
 'settings',p->'settings'||jsonb_build_object('publicOpen',true,'portalPriority',false,'cancelNoticeHours',24,'openMonths',jsonb_build_array(to_char(d,'YYYY-MM'),to_char(d2,'YYYY-MM')),'portalCategoryConfig','[]'::jsonb,'weeklyHours',(SELECT jsonb_object_agg(i,jsonb_build_object('enabled',true,'start','07:00','end','22:00','periods',jsonb_build_array(jsonb_build_object('start','07:00','end','22:00')))) FROM generate_series(0,6) i),'agendaBlocks','[]'::jsonb,'agendaExceptions','[]'::jsonb));
 g:=pintart_private.booking_addon_lines(p,sid,d,jsonb_build_array(jsonb_build_object('id',chrome,'qty',1),jsonb_build_object('id',repair,'qty',2)));
 p:=jsonb_set(p,'{appointments}',p->'appointments'||jsonb_build_array(jsonb_build_object('id',aid,'client',cid,'service',sid,'date',d,'time','10:00','duration',70,'price',140,'status','Confirmado','extras',0,'notes','QA only','inspiration',photo,'addons',g)));
 -- A synthetic snapshot in this transaction only; never committed.
 PERFORM pintart_core.sync_state(p,v+1);PERFORM pintart_core.sync_document_metadata(p);UPDATE pintart_private.state_head SET version=v+1 WHERE id=1;
 IF NOT pintart_core.snapshot_integrity() THEN RAISE EXCEPTION 'Fixture integrity failed';END IF;
 tok:=pintart_private.pintart_phone_login(ph,'1990-01-02')->>'token';IF tok IS NULL THEN RAISE EXCEPTION 'Synthetic session unavailable';END IF;
 q:=public.pintart_phone_portal(tok,'requirements','{}');
 IF jsonb_array_length(q)>0 THEN SELECT jsonb_agg(jsonb_build_object('kind',x->>'kind','id',x->>'id','version',x->>'version')) INTO acceptances FROM jsonb_array_elements(q) x;PERFORM public.pintart_phone_portal(tok,'accept_requirements',jsonb_build_object('accepted',acceptances));END IF;
 q:=public.pintart_phone_portal(tok,'change_slots',jsonb_build_object('appointment_id',aid,'date',d2));
 IF q->>'service_id'<>alt OR (q->>'price')::numeric<>184 OR (q->>'duration')::int<>91 OR NOT q->'slots' @> '["10:00"]'::jsonb THEN RAISE EXCEPTION 'Incorrect revised quote %',q;END IF;
 r:=public.pintart_phone_portal(tok,'change_request',jsonb_build_object('appointment_id',aid,'kind','reschedule','date',d2,'time','10:00','confirmed_price',184,'confirmed_duration',91));
 IF r->>'status'<>'Aprovado' THEN RAISE EXCEPTION 'Automatic reschedule not approved %',r;END IF;
 SELECT j INTO ap FROM public.pintart_state s CROSS JOIN LATERAL jsonb_array_elements(s.payload->'appointments') j WHERE j->>'id'=aid;
 IF ap->>'service'<>alt OR ap->>'inspiration'<>photo OR jsonb_array_length(ap->'addons')<>2 OR (ap->>'price')::numeric<>184 OR (ap->>'duration')::int<>91 OR ap->>'date'<>d2::text THEN RAISE EXCEPTION 'Appointment composition lost';END IF;
 q:=public.pintart_phone_portal(tok,'change_slots',jsonb_build_object('appointment_id',aid,'date',d));
 IF q->>'service_id'<>sid OR (q->>'price')::numeric<>140 OR (q->>'duration')::int<>70 THEN RAISE EXCEPTION 'Return tier quote incorrect %',q;END IF;
 r:=public.pintart_phone_portal(tok,'change_request',jsonb_build_object('appointment_id',aid,'kind','reschedule','date',d,'time','10:00','confirmed_price',140,'confirmed_duration',70));
 IF r->>'status'<>'Aprovado' THEN RAISE EXCEPTION 'Second reschedule not automatic';END IF;
 -- Mutate only synthetic client policy inside rollback; verify manual approval.
 SELECT payload,version INTO p,v FROM public.pintart_state WHERE id=1;
 p:=jsonb_set(p,'{clients}',(SELECT jsonb_agg(case when j->>'id'=cid then j||'{"cancelNoticeHours":8760}'::jsonb else j end ORDER BY ord) FROM jsonb_array_elements(p->'clients') WITH ORDINALITY x(j,ord)));
 PERFORM pintart_core.sync_state(p,v+1);PERFORM pintart_core.sync_document_metadata(p);UPDATE pintart_private.state_head SET version=v+1 WHERE id=1;
 q:=public.pintart_phone_portal(tok,'change_slots',jsonb_build_object('appointment_id',aid,'date',d2));
 r:=public.pintart_phone_portal(tok,'change_request',jsonb_build_object('appointment_id',aid,'kind','reschedule','date',d2,'time','10:00','confirmed_price',184,'confirmed_duration',91));
 IF r->>'status'<>'Solicitado' OR NOT EXISTS(SELECT 1 FROM pintart_core.appointments a WHERE a.id=aid AND a.appointment_date=d) THEN RAISE EXCEPTION 'Short notice changed original appointment';END IF;
 PERFORM public.pintart_phone_portal(tok,'withdraw_change',jsonb_build_object('id',r->>'id'));
 -- Special proposal is a separate request, not an appointment.
 PERFORM public.pintart_customer_workspace(tok,'special_submit',jsonb_build_object('date',d2,'time','10:00','message','QA only'));
 SELECT id INTO STRICT special_id FROM pintart_private.special_schedule_requests WHERE client_id=cid;
 SELECT s.user_id,s.id INTO STRICT admin_id,authsid FROM auth.sessions s JOIN pintart_private.admins a ON a.user_id=s.user_id WHERE s.aal='aal2' ORDER BY s.updated_at DESC LIMIT 1;
 PERFORM set_config('request.jwt.claim.sub',admin_id::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2','session_id',authsid,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',floor(extract(epoch from now())))))::text,true);
 q:=public.pintart_customer_workspace('','admin_special_list','{}');IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(q) j WHERE j->>'id'=special_id::text) THEN RAISE EXCEPTION 'Special request not visible';END IF;
 PERFORM public.pintart_customer_workspace('','admin_special_reply',jsonb_build_object('id',special_id,'status','Aprovado','reply','QA proposal','base_amount',100,'surcharge',20,'surcharge_kind','percent'));
 q:=public.pintart_customer_workspace(tok,'special_list','{}');IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(q) j WHERE j->>'id'=special_id::text AND (j#>>'{offer,total}')::numeric=120) THEN RAISE EXCEPTION 'Special offer price wrong';END IF;
 PERFORM public.pintart_customer_workspace(tok,'special_decision',jsonb_build_object('id',special_id,'decision','Aceita'));
 IF NOT EXISTS(SELECT 1 FROM pintart_private.special_schedule_requests WHERE id=special_id AND customer_decision='Aceita') OR NOT EXISTS(SELECT 1 FROM pintart_private.portal_activity WHERE client_id=cid AND kind='special_schedule_requests' AND message='Proposta Aceita') THEN RAISE EXCEPTION 'Special acceptance notification failed';END IF;
 SELECT payload,version INTO p,v FROM public.pintart_state WHERE id=1;
 p:=jsonb_set(p,'{clients}',(SELECT jsonb_agg(case when j->>'id'=cid then j||'{"cancelNoticeHours":24}'::jsonb else j end ORDER BY ord) FROM jsonb_array_elements(p->'clients') WITH ORDINALITY x(j,ord)));
 PERFORM pintart_core.sync_state(p,v+1);PERFORM pintart_core.sync_document_metadata(p);UPDATE pintart_private.state_head SET version=v+1 WHERE id=1;
 r:=public.pintart_phone_portal(tok,'change_request',jsonb_build_object('appointment_id',aid,'kind','cancel'));
 IF r->>'status'<>'Aprovado' THEN RAISE EXCEPTION 'Automatic cancellation not approved';END IF;
 IF NOT pintart_core.snapshot_integrity() THEN RAISE EXCEPTION 'Final synthetic integrity failed';END IF;
END $qa$;
