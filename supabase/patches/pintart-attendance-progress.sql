-- Preparação: executar em homologação antes da publicação. Não altera registros existentes.
begin;
create or replace function pintart_private.attendance_public(raw jsonb, scheduled time)
returns jsonb language plpgsql immutable set search_path to '' as $$
declare out jsonb:='{}'::jsonb; k text; v text; n integer; maximum integer;
begin
 if jsonb_typeof(raw) is distinct from 'object' then return out; end if;
 foreach k in array array['arrival','start','end'] loop
  v:=raw->>k;
  if jsonb_typeof(raw->k)='string' and v ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then
   out:=out||jsonb_build_object(k,v);
  end if;
 end loop;
 foreach k in array array['unreportedBroken','unreportedCorner','extraMinutes'] loop
  maximum:=case when k='extraMinutes' then 720 else 10 end;
  v:=raw->>k;
  if jsonb_typeof(raw->k)='number' and v ~ '^[0-9]{1,3}$' then
   n:=v::integer;
   if n between 1 and maximum then out:=out||jsonb_build_object(k,n);end if;
  end if;
 end loop;
 foreach k in array array['missingInfo','procedureChanged'] loop
  if raw->k='true'::jsonb then out:=out||jsonb_build_object(k,true);end if;
 end loop;
 if out ? 'arrival' and scheduled is not null then
  n:=greatest(0,floor(extract(epoch from ((out->>'arrival')::time-scheduled))/60)::int);
  out:=out||jsonb_build_object('lateMinutes',n);
 end if;
 return out;
end $$;
create or replace function pintart_private.validate_attendance_payload(p jsonb)
returns void language plpgsql set search_path to '' as $$
declare a jsonb; r jsonb; projected jsonb;
begin
 for a in select j from jsonb_array_elements(p->'appointments') j where j ? 'attendance' loop
  r:=a->'attendance';
  projected:=pintart_private.attendance_public(r,null);
  if jsonb_typeof(r) is distinct from 'object' or r is distinct from projected
    or (r ? 'start' and (not (r ? 'arrival') or r->>'start'<r->>'arrival'))
    or (r ? 'end' and (not (r ? 'start') or r->>'end'<r->>'start')) then
   raise exception 'Registro de andamento inválido.' using errcode='23514';
  end if;
 end loop;
end $$;
revoke all on function pintart_private.attendance_public(jsonb,time),pintart_private.validate_attendance_payload(jsonb) from public,anon,authenticated,service_role;
-- Alter only the exact existing validated function sections; abort if another migration changed the anchors.
do $migration$
declare src text; old_anchor text; new_anchor text;
begin
 src:=pg_get_functiondef('pintart_private.validate_payload(jsonb,jsonb)'::regprocedure);
 old_anchor:=$anchor$  services_by_id:=pintart_private.record_lookup(p->'services','id');$anchor$;
 new_anchor:=$anchor$  perform pintart_private.validate_attendance_payload(p);
  services_by_id:=pintart_private.record_lookup(p->'services','id');$anchor$;
 if strpos(src,new_anchor)=0 then
  if strpos(src,old_anchor)=0 then raise exception 'validate_payload mudou: revisar migracao de andamento';end if;
  execute replace(src,old_anchor,new_anchor);
 end if;
 src:=pg_get_functiondef('pintart_private.portal_dispatch(text,jsonb)'::regprocedure);
 old_anchor:=$anchor$'appointments',coalesce((select jsonb_agg(x order by x->>'date' desc,x->>'time' desc) from
        (select jsonb_build_object('id',a.id,'service',s.name,'date',a.appointment_date,'time',to_char(a.start_time,'HH24:MI'),'price',a.price,'status',a.status) x$anchor$;
 new_anchor:=$anchor$'attendance_no_shows',(select count(*) from pintart_core.appointments a where a.client_id=cid and a.status='No show'),
      'appointments',coalesce((select jsonb_agg(x order by x->>'date' desc,x->>'time' desc) from
        (select jsonb_build_object('id',a.id,'service',s.name,'date',a.appointment_date,'time',to_char(a.start_time,'HH24:MI'),'price',a.price,'status',a.status,'attendance',pintart_private.attendance_public((select j->'attendance' from jsonb_array_elements(p->'appointments') j where j->>'id'=a.id limit 1),a.start_time)) x$anchor$;
 if strpos(src,new_anchor)=0 then
  if strpos(src,old_anchor)=0 then raise exception 'portal_dispatch mudou: revisar migracao de andamento';end if;
  execute replace(src,old_anchor,new_anchor);
 end if;
end $migration$;
commit;
