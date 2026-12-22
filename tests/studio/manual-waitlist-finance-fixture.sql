-- Run ONLY in empty isolated homologation; no notifications, no live data.
-- Uses the existing synthetic admin and isolated session; rolls back all changes.
begin;
do $test$
declare adminid uuid; sess uuid; p jsonb; v integer; z jsonb; d date:=(now() at time zone 'America/Sao_Paulo')::date+8; token text; w uuid; w2 uuid;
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
end $test$;
rollback;
select 'manual_waitlist_full_pass' as result;
