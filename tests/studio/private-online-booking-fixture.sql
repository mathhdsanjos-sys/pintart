-- Run only on an isolated test database or in an explicitly authorized rollback transaction.
BEGIN;
DO $qa$
DECLARE p jsonb; v int; cid text:='qa-block-customer'; other_cid text:='qa-unblocked-customer'; other_ph text; other_tok text; request_args jsonb; initial_count int; sid text:='qa-final-14'; alt text:='qa-final-28'; chrome text:='qa-final-chrome'; repair text:='qa-final-repair'; photo text:='qa-final-photo'; aid text:='qa-final-booking'; d date:=(now() at time zone 'America/Sao_Paulo')::date+7; d2 date:=d+10; ph text; tok text; q jsonb; r jsonb; ap jsonb; g jsonb; acceptances jsonb; admin_id uuid; authsid uuid; special_id uuid;
BEGIN
 SELECT payload,version INTO STRICT p,v FROM public.pintart_state WHERE id=1;
 WHILE EXISTS(SELECT 1 FROM pintart_core.appointments a WHERE a.appointment_date IN (d,d2)) LOOP d:=d+1;d2:=d2+1;END LOOP;
 SELECT '+5547'||x::text INTO STRICT ph FROM generate_series(900009000,900009100) x WHERE NOT EXISTS(SELECT 1 FROM pintart_core.clients c WHERE c.phone='+5547'||x::text) LIMIT 1;
 SELECT '+5547'||x::text INTO STRICT other_ph FROM generate_series(900009101,900009200) x WHERE NOT EXISTS(SELECT 1 FROM pintart_core.clients c WHERE c.phone='+5547'||x::text) LIMIT 1;
 p:=p||jsonb_build_object('clients',p->'clients'||jsonb_build_array(jsonb_build_object('id',cid,'name','QA Synthetic Fixture','phone',ph,'birth','1990-01-02','email','qa-final@example.invalid','last',(d-12)::text,'cashback',0,'noshow',0,'consent',false,'cancelNoticeHours',24,'onlineBookingBlocked',true),jsonb_build_object('id',other_cid,'name','QA Unblocked Fixture','phone',other_ph,'birth','1990-01-03','email','qa-unblocked@example.invalid','last',(d-12)::text,'cashback',0,'noshow',0,'consent',false)),
 'services',p->'services'||jsonb_build_array(
 jsonb_build_object('id',sid,'name','QA Manutenção 14','cat','QA Alongamento','price',100,'duration',60,'maintenance',14,'max',14,'replace',alt,'active',true,'allowedAddons',jsonb_build_array(chrome,repair),'addonRates',jsonb_build_object(chrome,jsonb_build_object('name','Cromado QA','price',20,'duration',6,'addonMax',1,'active',true,'applicationKind','decoration'),repair,jsonb_build_object('name','Reparo QA','price',10,'duration',2,'addonMax',10,'active',true,'applicationKind','repair'))),
 jsonb_build_object('id',alt,'name','QA Manutenção 28','cat','QA Alongamento','price',130,'duration',75,'maintenance',28,'max',28,'active',true,'allowedAddons',jsonb_build_array(chrome,repair),'addonRates',jsonb_build_object(chrome,jsonb_build_object('name','Cromado QA','price',30,'duration',10,'addonMax',1,'active',true,'applicationKind','decoration'),repair,jsonb_build_object('name','Reparo QA','price',12,'duration',3,'addonMax',10,'active',true,'applicationKind','repair'))),
 jsonb_build_object('id',chrome,'name','Cromado QA','price',20,'duration',6,'active',true,'addonOnly',true,'secondary',true,'addonMax',1),
 jsonb_build_object('id',repair,'name','Reparo QA','price',10,'duration',2,'active',true,'addonOnly',true,'secondary',true,'addonMax',10)),
 'gallery',p->'gallery'||jsonb_build_array(jsonb_build_object('id',photo,'name','QA synthetic','image','https://example.invalid/photo.webp','active',true,'galleryRole','inspiration','inspirationLinks',jsonb_build_array(jsonb_build_object('serviceId',sid,'addons',jsonb_build_array(jsonb_build_object('id',chrome,'qty',1)))))),
 'settings',p->'settings'||jsonb_build_object('publicOpen',true,'portalWait',true,'portalPriority',false,'cancelNoticeHours',24,'openMonths',jsonb_build_array(to_char(d,'YYYY-MM'),to_char(d2,'YYYY-MM')),'portalCategoryConfig','[]'::jsonb,'weeklyHours',(SELECT jsonb_object_agg(i,jsonb_build_object('enabled',true,'start','07:00','end','22:00','periods',jsonb_build_array(jsonb_build_object('start','07:00','end','22:00')))) FROM generate_series(0,6) i),'agendaBlocks','[]'::jsonb,'agendaExceptions','[]'::jsonb));
 g:=pintart_private.booking_addon_lines(p,sid,d,jsonb_build_array(jsonb_build_object('id',chrome,'qty',1),jsonb_build_object('id',repair,'qty',2)));
 p:=jsonb_set(p,'{appointments}',p->'appointments'||jsonb_build_array(jsonb_build_object('id',aid,'client',cid,'service',sid,'date',d,'time','10:00','duration',70,'price',140,'status','Confirmado','extras',0,'notes','QA only','inspiration',photo,'addons',g)));
 -- A synthetic snapshot in this transaction only; never committed.
 PERFORM pintart_core.sync_state(p,v+1);PERFORM pintart_core.sync_document_metadata(p);UPDATE pintart_private.state_head SET version=v+1 WHERE id=1;
 IF NOT pintart_core.snapshot_integrity() THEN RAISE EXCEPTION 'Fixture integrity failed';END IF;
 tok:=pintart_private.pintart_phone_login(ph,'1990-01-02')->>'token';IF tok IS NULL THEN RAISE EXCEPTION 'Synthetic session unavailable';END IF;
 q:=public.pintart_phone_portal(tok,'requirements','{}');
 IF jsonb_array_length(q)>0 THEN SELECT jsonb_agg(jsonb_build_object('kind',x->>'kind','id',x->>'id','version',x->>'version')) INTO acceptances FROM jsonb_array_elements(q) x;PERFORM public.pintart_phone_portal(tok,'accept_requirements',jsonb_build_object('accepted',acceptances));END IF;

 other_tok:=pintart_private.pintart_phone_login(other_ph,'1990-01-03')->>'token';
 IF other_tok IS NULL THEN RAISE EXCEPTION 'Unblocked synthetic session unavailable';END IF;
 q:=public.pintart_phone_portal(other_tok,'requirements','{}');
 IF jsonb_array_length(q)>0 THEN SELECT jsonb_agg(jsonb_build_object('kind',x->>'kind','id',x->>'id','version',x->>'version')) INTO acceptances FROM jsonb_array_elements(q) x;PERFORM public.pintart_phone_portal(other_tok,'accept_requirements',jsonb_build_object('accepted',acceptances));END IF;
 request_args:=jsonb_build_object('service_id',sid,'date',d,'addons','[]'::jsonb,'reminder_ack',true);
 q:=public.pintart_phone_portal(other_tok,'slots',request_args);
 IF jsonb_array_length(q->'slots')=0 THEN RAISE EXCEPTION 'Unblocked customer has no slots: %',q;END IF;
 request_args:=request_args||jsonb_build_object('time',q->'slots'->>0,'price',q->'price','duration',q->'duration');
 q:=public.pintart_phone_portal(tok,'slots',request_args);
 IF q->'slots' is distinct from '[]'::jsonb OR q ? 'onlineBookingBlocked' THEN RAISE EXCEPTION 'Blocked customer has slots or private flag leaked: %',q;END IF;
 SELECT count(*) INTO initial_count FROM pintart_private.portal_requests WHERE client_id=cid;
 BEGIN
   PERFORM public.pintart_phone_portal(tok,'request',request_args);
   RAISE EXCEPTION 'Blocked customer was able to book';
 EXCEPTION WHEN invalid_parameter_value THEN IF SQLERRM NOT LIKE 'Horário indisponível%' THEN RAISE;END IF;
 END;
 IF (SELECT count(*) FROM pintart_private.portal_requests WHERE client_id=cid)<>initial_count THEN RAISE EXCEPTION 'Request persisted despite rejection';END IF;
 q:=public.pintart_phone_portal(tok,'change_slots',jsonb_build_object('appointment_id',aid,'date',d2));
 IF q->'slots' is distinct from '[]'::jsonb THEN RAISE EXCEPTION 'Blocked reschedule exposed slots';END IF;
 BEGIN
   PERFORM public.pintart_phone_portal(tok,'change_request',jsonb_build_object('appointment_id',aid,'kind','reschedule','date',d2,'time','10:00','confirmed_price',184,'confirmed_duration',91));
   RAISE EXCEPTION 'Blocked reschedule was possible';
 EXCEPTION WHEN invalid_parameter_value THEN IF SQLERRM NOT LIKE 'Novo horário indisponível%' THEN RAISE;END IF;
 END;
 IF NOT EXISTS(SELECT 1 FROM pintart_core.appointments a WHERE a.id=aid AND a.appointment_date=d AND a.status='Confirmado') THEN RAISE EXCEPTION 'Existing booking was altered';END IF;
 q:=public.pintart_phone_portal(tok,'mine','{}');
 IF position('onlineBookingBlocked' in q::text)>0 THEN RAISE EXCEPTION 'Private booking flag leaked';END IF;
 -- Queue may be used normally, but cannot generate an autonomous booking.
 r:=public.pintart_phone_portal(tok,'wait_join',request_args||jsonb_build_object('period','any'));
 IF r->>'status'<>'Aguardando' THEN RAISE EXCEPTION 'Blocked customer obtained an offer: %',r;END IF;
 BEGIN
   PERFORM public.pintart_phone_portal(tok,'wait_accept',jsonb_build_object('id',r->>'id'));
   RAISE EXCEPTION 'Blocked customer accepted an offer';
 EXCEPTION WHEN invalid_parameter_value THEN IF SQLERRM NOT LIKE 'Oferta indisponível%' THEN RAISE;END IF;
 END;
 -- Reenable using the same state projection; customer identity and appointment remain intact.
 SELECT payload,version INTO p,v FROM public.pintart_state WHERE id=1;
 p:=jsonb_set(p,'{clients}',(SELECT jsonb_agg(case when j->>'id'=cid then j-'onlineBookingBlocked' else j end ORDER BY ord) FROM jsonb_array_elements(p->'clients') WITH ORDINALITY x(j,ord)));
 PERFORM pintart_core.sync_state(p,v+1);PERFORM pintart_core.sync_document_metadata(p);UPDATE pintart_private.state_head SET version=v+1 WHERE id=1;
 q:=public.pintart_phone_portal(tok,'slots',request_args);
 IF jsonb_array_length(q->'slots')=0 THEN RAISE EXCEPTION 'Unblocking failed to restore availability: %',q;END IF;
 -- Presentation data is derived from the exact released schedule, not a separate calendar.
 SELECT payload,version INTO p,v FROM public.pintart_state WHERE id=1;
 p:=jsonb_set(p,'{settings}',p->'settings'||jsonb_build_object('agendaExceptions',jsonb_build_array(
 jsonb_build_object('date',d,'enabled',true,'start','09:00','end','15:00','periods',jsonb_build_array(jsonb_build_object('start','09:00','end','15:00'))),
 jsonb_build_object('date',d2,'enabled',false,'start','09:00','end','15:00','periods','[]'::jsonb),
 jsonb_build_object('date',d2+100,'enabled',true,'start','09:00','end','15:00','periods',jsonb_build_array(jsonb_build_object('start','09:00','end','15:00'))),
 jsonb_build_object('date',(now() at time zone 'America/Sao_Paulo')::date-1,'enabled',true,'start','09:00','end','15:00','periods',jsonb_build_array(jsonb_build_object('start','09:00','end','15:00')))),
 'portalShowPix',true,'pix','12345678901','pixBank','Banco Itaú Unibanco S.A.'));
 PERFORM pintart_core.sync_state(p,v+1);PERFORM pintart_core.sync_document_metadata(p);UPDATE pintart_private.state_head SET version=v+1 WHERE id=1;
 q:=public.pintart_phone_portal(tok,'catalog','{}');
 IF jsonb_array_length(q#>'{content,special_hours}')<>1 OR q#>>'{content,special_hours,0,date}'<>d::text THEN RAISE EXCEPTION 'Special hours visibility failed: %',q#>'{content,special_hours}';END IF;
 IF q#>>'{content,pix_bank}'<>'Banco Itaú Unibanco S.A.' OR q#>>'{content,pix}'<>'12345678901' THEN RAISE EXCEPTION 'Pix display fields mismatch';END IF;
  IF NOT pintart_core.snapshot_integrity() THEN RAISE EXCEPTION 'Final synthetic integrity failed';END IF;
END $qa$;

ROLLBACK;
