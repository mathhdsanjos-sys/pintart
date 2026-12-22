-- Run ONLY in empty isolated homologation; no notifications, no live data.
-- Uses the existing synthetic admin and isolated session; rolls back all changes.
begin;
do $test$
declare adminid uuid; sess uuid; p jsonb; v integer; z jsonb; d date:=(now() at time zone 'America/Sao_Paulo')::date+8; token text; w uuid; w2 uuid; archive jsonb; restored jsonb; grp text; fixture_photo uuid:=gen_random_uuid();
begin
 if exists(select 1 from pintart_core.clients) or exists(select 1 from cron.job where active) or exists(select 1 from pintart_private.email_transport_state where enabled or provider_configured) then raise exception 'isolated empty lab required';end if;
 select user_id into adminid from pintart_private.admins where user_id is not null limit 1;
 if adminid is null then raise exception 'Lab administrator absent';end if;
 select id into sess from auth.sessions where user_id=adminid limit 1;
 if sess is null then sess:=gen_random_uuid();insert into auth.sessions(id,user_id,created_at,updated_at,aal) values(sess,adminid,now(),now(),'aal2');end if;
 perform set_config('request.jwt.claim.sub',adminid::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',adminid,'role','authenticated','aal','aal2','session_id',sess,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',extract(epoch from now())::bigint)))::text,true);
 z:=public.pintart_admin_state('load','{}');p:=z->'payload';v:=(z->>'version')::int;
 p:=p||jsonb_build_object('clients','[{"id":"wait_fic_c","name":"Cliente fictícia","phone":"+5547990000001","birth":"1990-01-01","email":"wait-fixture@example.invalid","cashback":0,"noshow":0,"consent":false}]'::jsonb,
 'services','[{"id":"wait_fic_s","name":"Serviço fictício","price":100,"duration":60,"active":true}]'::jsonb,
 'appointments',jsonb_build_array(jsonb_build_object('id','wait_fic_a','client','wait_fic_c','service','wait_fic_s','date',d,'time','10:00','duration',60,'price',100,'status','Confirmado','extras',0)));
 p:=jsonb_set(p,'{settings}',((p->'settings')-'weeklyHours')||jsonb_build_object('publicOpen',true,'portalWait',true,'waitOpen',true,'portalPriority',false,'days','Domingo, Segunda, Terça, Quarta, Quinta, Sexta, Sábado','start','09:00','end','18:00','months',3,'waitMinutes',45));
 z:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb));
 if not pintart_private.wait_enabled(z->'payload') then raise exception 'fixture wait flag';end if;
 z:=public.pintart_phone_login('+5547990000001','1990-01-01');token:=z->>'token';if token is null then raise exception 'fixture login failed';end if;
 z:=public.pintart_phone_portal(token,'requirements','{}');
 if jsonb_array_length(z)>0 then
   perform public.pintart_phone_portal(token,'accept_requirements',jsonb_build_object('accepted',z));end if;
 z:=public.pintart_phone_portal(token,'wait_join',jsonb_build_object('service_id','wait_fic_s','date',d,'period','any','desired_times',jsonb_build_array('10:00','12:00','14:00')));
 w:=(z->>'id')::uuid;if z->>'status'<>'Aguardando' then raise exception 'not pending';end if;
 z:=public.pintart_portal('admin_waitlist','{}');if not exists(select 1 from jsonb_array_elements(z->'waitlist') x where x->>'id'=w::text) then raise exception 'not visible';end if;
 z:=public.pintart_portal('admin_waitlist',jsonb_build_object('operation','options','id',w));if z->'times' is distinct from '["12:00","14:00"]'::jsonb then raise exception 'availability mismatch %',z->'times';end if;
 begin perform public.pintart_portal('admin_waitlist',jsonb_build_object('operation','offer','id',w,'times',jsonb_build_array('10:00')));raise exception 'conflict permitted';exception when invalid_parameter_value then null;end;
 z:=public.pintart_portal('admin_waitlist',jsonb_build_object('operation','offer','id',w,'times',jsonb_build_array('12:00','14:00')));
 z:=public.pintart_phone_portal(token,'mine','{}');if not exists(select 1 from jsonb_array_elements(z->'waitlist') x where x->>'id'=w::text and x->'offer_times'='["12:00","14:00"]'::jsonb) then raise exception 'offers missing';end if;
 begin perform public.pintart_phone_portal(token,'wait_accept',jsonb_build_object('id',w,'time','15:00'));raise exception 'unoffered choice permitted';exception when invalid_parameter_value then null;end;
 z:=public.pintart_phone_portal(token,'wait_accept',jsonb_build_object('id',w,'time','14:00','confirmed_price','100.00'));
 if z->>'status'<>'Aceita' or not exists(select 1 from pintart_private.portal_requests r where r.id=(z->>'request_id')::uuid and r.client_id='wait_fic_c' and r.status='Solicitado' and r.start_time='14:00'::time) then raise exception 'chosen time not persisted';end if;
 w2:=(z->>'request_id')::uuid;
 z:=public.pintart_admin_state('load','{}');v:=(z->>'version')::int;
 z:=public.pintart_portal('admin_decide',jsonb_build_object('id',w2,'decision','approve','version',v));
 if not exists(select 1 from pintart_core.appointments where client_id='wait_fic_c' and appointment_date=d and start_time='14:00'::time and status='Confirmado') then raise exception 'master approval not persisted';end if;
 -- Verify the installment metadata survives the same authenticated relational writer.
 z:=public.pintart_admin_state('load','{}');p:=z->'payload';v:=(z->>'version')::int;
 p:=jsonb_set(p,'{ledger}',coalesce(p->'ledger','[]')||jsonb_build_array(jsonb_build_object('id','fixture_card_1','desc','Compra fictícia · 1/2','date',d,'installmentDue',d,'type','Saída','amount',50.01,'cat','Materiais','status','A pagar','method','Cartão','costCenter','Materiais e estoque','installmentGroupId','fixture_card','installmentIndex',1,'installmentCount',2,'installmentDescription','Compra fictícia','cardName','Cartão fictício','purchaseDate',(now() at time zone 'America/Sao_Paulo')::date),jsonb_build_object('id','fixture_card_2','desc','Compra fictícia · 2/2','date',(d+interval '1 month')::date,'installmentDue',(d+interval '1 month')::date,'type','Saída','amount',50.00,'cat','Materiais','status','A pagar','method','Cartão','costCenter','Materiais e estoque','installmentGroupId','fixture_card','installmentIndex',2,'installmentCount',2,'installmentDescription','Compra fictícia','cardName','Cartão fictício','purchaseDate',(now() at time zone 'America/Sao_Paulo')::date)));
 z:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('ledger',p->'ledger'),'remove','[]'::jsonb));
 if (select count(*) from jsonb_array_elements(z#>'{payload,ledger}') x where x->>'installmentGroupId'='fixture_card')<>2 then raise exception 'installments lost from cloud';end if;
 if not pintart_core.snapshot_integrity() then raise exception 'integrity';end if;
 -- Rehearse recovery of additional private data after the canonical state was rebuilt.
 -- Keep Auth, phone sessions, credentials, transport and numbering sequences out of the restore.
 insert into pintart_private.customer_details(client_id,emergency_name,emergency_phone)
 values('wait_fic_c','Contato fictício','+5500000000000') on conflict(client_id) do update set emergency_name=excluded.emergency_name,emergency_phone=excluded.emergency_phone;
 insert into pintart_private.customer_balance_events(client_id,amount,reason,actor)
 values('wait_fic_c',75,'Crédito fictício',adminid),('wait_fic_c',-20,'Débito fictício',adminid);
 insert into pintart_private.customer_inspiration_uploads(id,client_id,title,caption,photo,allow_publish,published)
 values(fixture_photo,'wait_fic_c','Foto fictícia','Referência privada',decode('/9j/2Q==','base64'),false,false);
 insert into pintart_private.customer_inspiration_favorites(client_id,kind,source_id)
 values('wait_fic_c','studio','fixture-inspiration');
 insert into pintart_private.receipts(id,receipt_no,client_id,service_id,client_name,service_name,issuer_name,issuer_professional,issuer_document,service_date,payment_date,amount,payment_method,note,issued_by)
 overriding system value values(gen_random_uuid(),9223372036854774999,'wait_fic_c','wait_fic_s','Cliente fictícia','Serviço fictício','Pintart Esmalteria','Profissional fictícia','',d,current_date,100,'Pix','Recibo fictício',adminid);
 archive:=public.pintart_operational_backup();
 if (archive->>'schemaVersion')::int<4 or (archive#>>'{counts,customer_balance_events}')::int<>2
  or (archive#>>'{counts,portal_requests}')::int<>1 or (archive#>>'{counts,portal_waitlist}')::int<>1
  or archive#>>'{records,receipts,0,receipt_no}'<>'9223372036854774999'
  or archive#>>'{records,customer_inspiration_uploads,0,photo_base64}'<>'/9j/2Q==' then raise exception 'Auxiliary backup missing records';end if;
 -- Only the seven synthetic groups are removed and reconstructed. No changes
 -- to settings, admin/phone identities, queues, or the canonical state.
 delete from pintart_private.portal_waitlist where client_id='wait_fic_c';
 delete from pintart_private.portal_requests where client_id='wait_fic_c';
 delete from pintart_private.customer_inspiration_favorites where client_id='wait_fic_c';
 delete from pintart_private.customer_inspiration_uploads where client_id='wait_fic_c';
 delete from pintart_private.customer_balance_events where client_id='wait_fic_c';
 delete from pintart_private.customer_details where client_id='wait_fic_c';
 delete from pintart_private.receipts where client_id='wait_fic_c';
 insert into pintart_private.customer_details select * from jsonb_populate_recordset(null::pintart_private.customer_details,archive#>'{records,customer_details}');
 insert into pintart_private.customer_balance_events select * from jsonb_populate_recordset(null::pintart_private.customer_balance_events,archive#>'{records,customer_balance_events}');
 insert into pintart_private.customer_inspiration_uploads
 select (jsonb_populate_record(null::pintart_private.customer_inspiration_uploads,(x-'photo_base64')||jsonb_build_object('photo',decode(x->>'photo_base64','base64')))).*
 from jsonb_array_elements(archive#>'{records,customer_inspiration_uploads}') x;
 insert into pintart_private.customer_inspiration_favorites select * from jsonb_populate_recordset(null::pintart_private.customer_inspiration_favorites,archive#>'{records,customer_inspiration_favorites}');
 insert into pintart_private.receipts overriding system value select * from jsonb_populate_recordset(null::pintart_private.receipts,archive#>'{records,receipts}');
 insert into pintart_private.portal_requests select * from jsonb_populate_recordset(null::pintart_private.portal_requests,archive#>'{records,portal_requests}');
 insert into pintart_private.portal_waitlist select * from jsonb_populate_recordset(null::pintart_private.portal_waitlist,archive#>'{records,portal_waitlist}');
 restored:=public.pintart_operational_backup();
 foreach grp in array array['customer_details','customer_balance_events','customer_inspiration_uploads','customer_inspiration_favorites','receipts','portal_requests','portal_waitlist'] loop
  if archive->'records'->grp is distinct from restored->'records'->grp then raise exception 'Auxiliary recovery mismatch: %',grp;end if;
 end loop;
 if restored->'payload' is distinct from archive->'payload' or not pintart_core.snapshot_integrity()
  or not exists(select 1 from pintart_private.portal_waitlist where id=w and request_id=w2 and status='Aceita' and offer_times=array['12:00','14:00']::text[])
  or (select sum(amount) from pintart_private.customer_balance_events where client_id='wait_fic_c')<>55
  or not exists(select 1 from pintart_private.customer_inspiration_uploads where id=fixture_photo and not published and not allow_publish)
 then raise exception 'Recovered business relationships are invalid';end if;

end $test$;
rollback;
select 'manual_waitlist_full_pass' as result;
