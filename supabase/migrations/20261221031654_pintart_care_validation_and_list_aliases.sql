create or replace function pintart_private.care_dispatch(action text,args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare uid uuid:=(select auth.uid()); p jsonb; row_id uuid; task pintart_private.automation_alerts%rowtype;
 customer pintart_core.clients%rowtype; r jsonb; result jsonb; elig text; msg text; cid text:=coalesce(args->>'client','');
begin
 if uid is null or not (select pintart_private.is_admin()) or (select auth.jwt()->>'aal') is distinct from 'aal2' then raise exception 'Acesso administrativo com segundo fator obrigatório.' using errcode='42501';end if;
 perform 1 from pintart_private.state_head where id=1 for share;
 p:=pintart_core.reconstruct_state();
 if action='refresh' then perform pintart_private.refresh_care();return jsonb_build_object('ok',true);end if;
 if action='list' then
  select coalesce(jsonb_agg(x order by (x->>'created_at')::timestamptz desc),'[]'::jsonb) into result from (
   select jsonb_build_object('id',a.id,'kind',a.kind,'status',pintart_private.care_eligibility(a,p),'record_status',a.status,'created_at',a.created_at,
    'due_on',a.due_on,'due_at',a.details->>'due_at','resolved_at',a.resolved_at,'client_id',c.id,'label',c.name,'service',a.details->>'service','appointment',case when a.kind='birthday' then null else a.subject_id end,
    'reason',a.details->>'reason','outcomes',coalesce(a.details->'outcomes','[]'::jsonb),'manual_sent',a.details->'manual_sent') x
   from pintart_private.automation_alerts a join pintart_core.clients c on c.id=case when a.kind='birthday' then a.subject_id else a.details->>'client_id' end
   where a.kind in ('post_application','retention','birthday') and (cid='' or c.id=cid)
   order by (a.status='open') desc,a.created_at desc limit 300
  ) q;
  return result;
 end if;
 if action not in ('preview','sent','dismiss','outcome') then raise exception 'Operação inválida.' using errcode='22023';end if;
 row_id:=(args->>'id')::uuid;
 select * into task from pintart_private.automation_alerts q where q.id=row_id and q.kind in ('post_application','retention','birthday') for update;
 if not found then raise exception 'Acompanhamento indisponível.' using errcode='22023';end if;
 elig:=pintart_private.care_eligibility(task,p);
 if action in ('preview','sent') and elig<>'ready' then raise exception 'Mensagem ainda não está disponível ou cliente já agendou/retirou consentimento.' using errcode='22023';end if;
 if action='preview' then
  select * into strict customer from pintart_core.clients where id=case when task.kind='birthday' then task.subject_id else task.details->>'client_id' end;
  select value into r from jsonb_array_elements(p->'rules') where value->>'id'=case task.kind when 'post_application' then 'r4' when 'retention' then 'r5' else 'r3' end;
  msg:=coalesce(nullif(trim(r->>'text'),''),'Olá, {{nome_cliente}}!');
  msg:=replace(replace(msg,'{{nome_cliente}}',split_part(customer.name,' ',1)),'{{procedimento}}',coalesce(task.details->>'service','atendimento'));
  return jsonb_build_object('phone',customer.phone,'message',msg,'label',customer.name);
 elsif action='sent' then
  if args->'confirmed' is distinct from 'true'::jsonb then raise exception 'Confirme o envio manual.' using errcode='22023';end if;
  update pintart_private.automation_alerts set status='done',resolved_at=now(),resolved_by=uid,details=details||jsonb_build_object('manual_sent',true) where id=row_id;
 elsif action='dismiss' then
  if task.status<>'open' then raise exception 'Registro já encerrado.' using errcode='22023';end if;
  update pintart_private.automation_alerts set status='dismissed',resolved_at=now(),resolved_by=uid,details=details||jsonb_build_object('reason','manual') where id=row_id;
 else
  if task.kind='birthday' or task.status<>'done' or task.details->'manual_sent' is distinct from 'true'::jsonb or coalesce(args->>'outcome','') not in ('satisfied','needs_return','no_response') or length(trim(coalesce(args->>'note','')))>500 or jsonb_array_length(coalesce(task.details->'outcomes','[]'::jsonb))>=20 then raise exception 'Retorno inválido.' using errcode='22023';end if;
  update pintart_private.automation_alerts set details=jsonb_set(details,'{outcomes}',coalesce(details->'outcomes','[]'::jsonb)||jsonb_build_array(jsonb_build_object('outcome',args->>'outcome','note',trim(coalesce(args->>'note','')),'at',now(),'by',uid))) where id=row_id;
 end if;
 return jsonb_build_object('ok',true);
end $$;

create or replace function pintart_private.validate_care_payload(p jsonb, prior jsonb) returns void
language plpgsql set search_path='' as $$
declare r jsonb; before_r jsonb; a jsonb; n jsonb; k text; z text; cfg jsonb:=p->'settings'; s jsonb; rule jsonb;
begin
 for r in select value from jsonb_array_elements(p->'exam') where value->'formatVersion'='2'::jsonb loop
  select value into before_r from jsonb_array_elements(prior->'exam') where value->>'id'=r->>'id';
  if r is not distinct from before_r then continue;end if;
  select value into a from jsonb_array_elements(p->'appointments') where value->>'id'=r->>'appointment';
  if a is null or a->>'client' is distinct from r->>'client' or a->>'status' not in ('Pendente','Confirmado','Concluído') or
    (before_r is not null and before_r->>'appointment' is distinct from r->>'appointment') then
    raise exception 'Ficha sem vínculo válido com cliente e atendimento.' using errcode='23514';end if;
  if (select count(*) from jsonb_array_elements(p->'exam') where value->>'appointment'=r->>'appointment')<>1 then raise exception 'Já existe ficha para este atendimento.' using errcode='23514';end if;
  if coalesce(r->>'tech','') not in ('Mão livre','Molde F1','Outra / não se aplica') or length(trim(coalesce(r->>'professional',''))) not between 1 and 120
    or length(coalesce(r->>'color',''))>300 or length(coalesce(r->>'shape',''))>80 or length(coalesce(r->>'length',''))>80
    or length(coalesce(r->>'mold',''))>120 or length(coalesce(r->>'notes',''))>3000
    or jsonb_typeof(r->'nailsMap') is distinct from 'object' then raise exception 'Ficha técnica inválida.' using errcode='23514';end if;
  if (select count(*) from jsonb_object_keys(r->'nailsMap'))<>10 then raise exception 'Registre as dez unhas.' using errcode='23514';end if;
  foreach k in array array['L1','L2','L3','L4','L5','R1','R2','R3','R4','R5'] loop
   n:=r->'nailsMap'->k;
   if jsonb_typeof(n) is distinct from 'object' or coalesce(n->>'status','') not in ('Não avaliada','Íntegra','Com extensor','Reparada','Quebrada','Em recuperação')
     or coalesce(n->>'intervention','') not in ('','Extensor','Troca de tip/molde','Remendo','Reconstrução','Outra')
     or length(coalesce(n->>'size',''))>30 or length(coalesce(n->>'note',''))>350 then raise exception 'Mapa de unhas inválido.' using errcode='23514';end if;
   if r->>'tech'='Molde F1' and n->>'status'<>'Não avaliada' and (coalesce(trim(r->>'mold'),'')='' or coalesce(trim(n->>'size'),'')='') then raise exception 'Informe modelo e numeração dos moldes.' using errcode='23514';end if;
   if n->>'status' in ('Com extensor','Reparada') and (coalesce(n->>'intervention','')='' or coalesce(n->>'date','')='') then raise exception 'Informe intervenção e data de reparo.' using errcode='23514';end if;
   if coalesce(n->>'date','')<>'' and (not pintart_private.valid_date(n->>'date') or (n->>'date')::date>(now() at time zone 'America/Sao_Paulo')::date) then raise exception 'Data de reparo inválida.' using errcode='23514';end if;
   z:=coalesce(n->>'photo','');
   if z<>'' and (r->'photoAuthorized' is distinct from 'true'::jsonb or z !~ '^nail/[a-zA-Z0-9_-]{1,128}/[LR][1-5]/[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}\.(jpg|png|webp)$' or split_part(z,'/',2)<>r->>'appointment' or split_part(z,'/',3)<>k or not exists(select 1 from storage.objects o where o.bucket_id='pintart-private-nail-photos' and o.name=z)) then raise exception 'Foto privada inválida ou não encontrada.' using errcode='23514';end if;
  end loop;
 end loop;
 -- A v2 record cannot be silently downgraded or removed by an old client.
 if exists(select 1 from jsonb_array_elements(prior->'exam') old where old->'formatVersion'='2'::jsonb and not exists(select 1 from jsonb_array_elements(p->'exam') new where new->>'id'=old->>'id' and new->'formatVersion'='2'::jsonb)) then raise exception 'Não é permitido remover a ficha técnica estruturada.' using errcode='23514';end if;
 for s in select value from jsonb_array_elements(p->'services') where value ? 'application' loop
  if jsonb_typeof(s->'application') is distinct from 'boolean' then raise exception 'Tipo de aplicação inválido.' using errcode='23514';end if;
 end loop;
 for rule in select value from jsonb_array_elements(p->'rules') where value->>'id' in ('r3','r4','r5') loop
  if length(coalesce(rule->>'text',''))>2000 then raise exception 'Mensagem de acompanhamento muito longa.' using errcode='23514';end if;
  if rule ? 'delayHours' and (jsonb_typeof(rule->'delayHours') is distinct from 'number' or (rule->>'delayHours')::numeric not between 1 and 720 or mod((rule->>'delayHours')::numeric,1)<>0) then raise exception 'Prazo de pós-venda inválido.' using errcode='23514';end if;
 end loop;
 if cfg ? 'careStart' or cfg ? 'careEnd' then
  if coalesce(cfg->>'careStart','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or coalesce(cfg->>'careEnd','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or cfg->>'careStart'>=cfg->>'careEnd' then raise exception 'Janela de contato inválida.' using errcode='23514';end if;
 end if;
end $$;

create or replace function pintart_private.care_eligibility(a pintart_private.automation_alerts,p jsonb) returns text
language plpgsql stable set search_path='' as $$
declare c pintart_core.clients%rowtype; r jsonb; local_time timestamp:=now() at time zone 'America/Sao_Paulo'; visit pintart_core.appointments%rowtype;
begin
 if a.status<>'open' then return a.status;end if;
 select * into c from pintart_core.clients where id=case when a.kind='birthday' then a.subject_id else a.details->>'client_id' end;
 if c.id is null or not c.consent or coalesce(c.phone,'') !~ '^\+55[0-9]{10,11}$' then return 'no_consent';end if;
 select value into r from jsonb_array_elements(p->'rules') where value->>'id'=case a.kind when 'post_application' then 'r4' when 'retention' then 'r5' else 'r3' end;
 if a.kind='birthday' and a.due_on<>local_time::date then return 'expired';end if;
 if a.kind in ('post_application','retention') then
   select * into visit from pintart_core.appointments where id=a.subject_id;
   if visit.id is null or visit.status<>'Concluído' or visit.client_id<>c.id then return 'invalid_visit';end if;
   if (a.details->>'due_at')::timestamptz>now() then return 'scheduled';end if;
   if a.kind='retention' and exists(select 1 from pintart_core.appointments v where v.client_id=c.id and v.status in ('Pendente','Confirmado') and v.appointment_date+v.start_time>local_time) then return 'already_booked';end if;
 end if;
 if r->'on' is distinct from 'true'::jsonb then return 'paused';end if;
 if a.kind='post_application' and not exists(select 1 from jsonb_array_elements(p->'services') s where s->>'id'=visit.service_id and s->'application'='true'::jsonb) then return 'paused';end if;
 if local_time::time<coalesce((p#>>'{settings,careStart}')::time,'09:00'::time)
   or local_time::time>=coalesce((p#>>'{settings,careEnd}')::time,'18:00'::time) then return 'outside_window';end if;
 return 'ready';
end $$;
