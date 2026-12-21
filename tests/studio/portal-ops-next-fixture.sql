-- Synthetic only; all writes (including acceptances and metrics) are rolled back.
do $test$
declare p jsonb; q jsonb; r jsonb; v int; original_version int;
 admin_id uuid; authsid uuid; claims text; d date:=(now() at time zone 'America/Sao_Paulo')::date+20;
 c1 text:='opsnext-fixture-client'; sid text:='opsnext-fixture-service'; alt text:='opsnext-fixture-alt'; maint text:='opsnext-fixture-maint';
 ph text; ph2 text; tok text; terms jsonb; accepts jsonb; request_args jsonb; rejected boolean;
begin
 select version,payload into strict v,p from public.pintart_state where id=1;original_version:=v;
 select s.user_id,s.id into strict admin_id,authsid from auth.sessions s join pintart_private.admins a on a.user_id=s.user_id where s.aal='aal2' order by s.updated_at desc limit 1;
 claims:=jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2','session_id',authsid,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',floor(extract(epoch from now())))))::text;
 while exists(select 1 from pintart_core.appointments a where a.appointment_date=d) loop d:=d+1;end loop;
 select '+5547'||x::text into strict ph from generate_series(900006000,900006100) x where not exists(select 1 from pintart_core.clients c where c.phone='+5547'||x::text) limit 1;
 select '+5548'||x::text into strict ph2 from generate_series(900006000,900006100) x where not exists(select 1 from pintart_core.clients c where c.phone='+5548'||x::text) limit 1;
 begin
  perform set_config('request.jwt.claims',claims,true);
  p:=p||jsonb_build_object(
   'clients',(p->'clients')||jsonb_build_array(jsonb_build_object('id',c1,'name','Ops Next Fixture','phone',ph,'birth','1990-01-02','email','opsnext-fixture@pintart.invalid','last',(current_date-60)::text,'cashback',0,'noshow',0,'consent',false)),
   'services',(p->'services')||jsonb_build_array(
    jsonb_build_object('id',sid,'name','Procedimento fixture','price',100,'duration',60,'maintenance',21,'active',true),
    jsonb_build_object('id',alt,'name','Nova aplicação fixture','price',150,'duration',60,'maintenance',21,'active',true),
    jsonb_build_object('id',maint,'name','Manutenção fixture','price',100,'duration',60,'maintenance',21,'max',21,'replace',alt,'active',true)),
   'appointments',(p->'appointments')||jsonb_build_array(jsonb_build_object('id','opsnext-anchor','client',c1,'service',alt,'date',d,'time','09:00','duration',60,'price',150,'status','Confirmado','extras',0)),
   'revisions',(p->'revisions')||jsonb_build_array(jsonb_build_object('id','opsnext-revision','service',sid,'date',d-1,'price',120)),
   'notices',(p->'notices')||jsonb_build_array(jsonb_build_object('id','opsnext-notice','name','Comunicado de teste','text','Aviso sintético','mandatory',true,'active',true,'start',current_date-1,'end',current_date+2)),
   'products',(p->'products')||jsonb_build_array(jsonb_build_object('id','opsnext-product','name','Produto sintético','cat','Teste','desc','Teste','active',true,'image','','url','https://example.invalid/product')),
   'settings',(p->'settings')||jsonb_build_object('publicOpen',true,'portalWait',true,'portalPriority',false,'shop',true,'group',true,'months',3,'days','segunda','start','09:00','end','18:00',
    'weeklyHours',(select jsonb_object_agg(i,jsonb_build_object('enabled',false,'start','09:00','end','18:00')) from generate_series(0,6) i),
    'agendaExceptions',jsonb_build_array(jsonb_build_object('date',d,'enabled',true,'start','09:00','end','13:00')),
    'portalTermTopics',jsonb_build_array('Tópico sintético um','Tópico sintético dois'),'agendaBlocks','[]'::jsonb));
  q:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb));v:=(q->>'version')::int;
  execute 'set local role anon';perform set_config('request.jwt.claims','{"role":"anon"}',true);
  terms:=public.pintart_public_terms();
  if jsonb_array_length(terms)<>2 then raise exception 'Term checklist unavailable';end if;
  q:=public.pintart_phone_signup(jsonb_build_object('name','Signup Ops Fixture','phone',ph2,'birth','1991-01-02','accept',true));
  if q->>'ok'<>'false' then raise exception 'Signup bypassed terms';end if;
  select jsonb_agg(jsonb_build_object('kind',x->>'kind','id',x->>'id','version',x->>'version')) into accepts from jsonb_array_elements(terms) x;
  q:=public.pintart_phone_signup(jsonb_build_object('name','Signup Ops Fixture','phone',ph2,'birth','1991-01-02','accept',true,'terms',accepts));
  if q->>'ok'<>'true' then raise exception 'Valid signup not accepted';end if;
  tok:=public.pintart_phone_login(ph,'1990-01-02')->>'token';if tok is null then raise exception 'Phone login failed';end if;
  q:=public.pintart_phone_portal(tok,'catalog','{}');
  if jsonb_array_length(q#>'{content,requirements}')<3 then raise exception 'Terms or mandatory notice missing';end if;
  if exists(select 1 from jsonb_array_elements(q#>'{content,notices}') x where x->>'name'='Comunicado de teste') then raise exception 'Mandatory notice repeated as editorial';end if;
  rejected:=false;begin perform public.pintart_phone_portal(tok,'slots',jsonb_build_object('service_id',sid,'date',d));exception when sqlstate '22023' then rejected:=true;end;if not rejected then raise exception 'Booking bypassed acknowledgment';end if;
  terms:=public.pintart_phone_portal(tok,'requirements','{}');
  select jsonb_agg(jsonb_build_object('kind',x->>'kind','id',x->>'id','version',x->>'version')) into accepts from jsonb_array_elements(terms) x;
  rejected:=false;begin perform public.pintart_phone_portal(tok,'accept_requirements',jsonb_build_object('accepted','[]'::jsonb));exception when sqlstate '22023' then rejected:=true;end;if not rejected then raise exception 'Incomplete terms accepted';end if;
  q:=public.pintart_phone_portal(tok,'accept_requirements',jsonb_build_object('accepted',accepts));
  if q->>'ok'<>'true' or jsonb_array_length(public.pintart_phone_portal(tok,'requirements','{}'))<>0 then raise exception 'Versioned acceptance failed';end if;
  q:=public.pintart_phone_portal(tok,'slots',jsonb_build_object('service_id',maint,'date',d));
  if q#>>'{replacement,id}'<>alt then raise exception 'Replacement suggestion missing';end if;
  q:=public.pintart_phone_portal(tok,'slots',jsonb_build_object('service_id',sid,'date',d));
  if q->>'price'<>'120.00' and (q->>'price')::numeric<>120 then raise exception 'Revised price missing';end if;
  if not(q->'recommended' @> '["10:00"]'::jsonb) or (q->'slots' @> '["09:00"]'::jsonb or q->'slots' @> '["13:00"]'::jsonb) or q#>>'{price_ack,id}'<>'opsnext-revision' then raise exception 'Exception or recommendation failed';end if;
  request_args:=jsonb_build_object('service_id',sid,'date',d,'time','10:00','duration',60,'price',120);
  rejected:=false;begin perform public.pintart_phone_portal(tok,'request',request_args);exception when sqlstate '22023' then rejected:=true;end;if not rejected then raise exception 'Price acknowledgment bypassed';end if;
  r:=public.pintart_phone_portal(tok,'request',request_args||jsonb_build_object('price_ack',q#>>'{price_ack,version}'));
  if r->>'status'<>'Solicitado' then raise exception 'Request failed';end if;
  perform public.pintart_phone_portal(tok,'product_event','{"product_id":"opsnext-product","event":"view","origin":"instagram"}');
  perform public.pintart_phone_portal(tok,'product_event','{"product_id":"opsnext-product","event":"view","origin":"instagram"}');
  perform public.pintart_phone_portal(tok,'product_event','{"product_id":"opsnext-product","event":"click","origin":"instagram"}');
  if (public.pintart_phone_portal(tok,'product_event','{"product_id":"nonexistent","event":"view"}')->>'ok')<>'false' then raise exception 'Unpublished product accepted';end if;
  rejected:=false;begin perform public.pintart_phone_portal(tok,'admin_product_metrics','{}');exception when sqlstate '22023' then rejected:=true;end;if not rejected then raise exception 'Admin report reachable by customer';end if;
  execute 'reset role';perform set_config('request.jwt.claims',claims,true);
  q:=public.pintart_portal('admin_product_metrics',jsonb_build_object('from',current_date-1,'to',current_date+1));
  if not exists(select 1 from jsonb_array_elements(q->'products') x where x->>'id'='opsnext-product' and x->>'views'='1' and x->>'clicks'='1') then raise exception 'Metrics deduplication failed';end if;
  q:=public.pintart_portal('admin_acceptances',jsonb_build_object('client_id',c1));
  if not exists(select 1 from jsonb_array_elements(q) x where x->>'kind'='price') then raise exception 'Price audit missing';end if;
  if not pintart_core.snapshot_integrity() then raise exception 'Relational integrity failed';end if;
  q:=public.pintart_operational_backup();
  if (q->>'schemaVersion')::int not between 5 and 10 or not exists(select 1 from jsonb_array_elements(q#>'{records,portal_product_events}') x where x->>'product_id'='opsnext-product') then raise exception 'Operational backup missing new records';end if;
  raise exception 'rollback ops fixture' using errcode='P0004';
 exception when sqlstate 'P0004' then if sqlerrm<>'rollback ops fixture' then raise;end if;end;
 if (select version from pintart_private.state_head where id=1)<>original_version or exists(select 1 from pintart_core.clients where id=c1) then raise exception 'Fixture rollback failed';end if;
end $test$;
select 'portal_ops_next_pass' as result;
