begin;
CREATE OR REPLACE FUNCTION pintart_private.portal_quote(p jsonb, cid text, sid text, d date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare s pintart_core.services%rowtype; c pintart_core.clients%rowtype;
  today date := (now() at time zone 'America/Sao_Paulo')::date;
  cfg jsonb := p->'settings'; custom_duration text; dur integer; price numeric;
  days_text text; wd text; months integer;
begin
  if coalesce(cfg->>'publicOpen','false') <> 'true' then raise exception 'A agenda online está fechada.' using errcode='22023'; end if;
  if d is null or d<today then raise exception 'Escolha uma data atual ou futura.' using errcode='22023'; end if;
  if not (coalesce(cfg->'openMonths','["2026-12"]'::jsonb) ? to_char(d,'YYYY-MM')) then
    raise exception 'Este mês ainda não foi liberado pela profissional. Você pode enviar uma solicitação especial.' using errcode='22023';
  end if;
  if pintart_private.working_hours(cfg,d) is null then raise exception 'Este dia não está liberado para agendamento online.' using errcode='22023';end if;
  select * into s from pintart_core.services where id=sid and active and pintart_private.portal_category_visible(p,sid);
  select * into c from pintart_core.clients where id=cid;
  if s.id is null or c.id is null or pintart_private.service_item(p,sid)->'addonOnly'='true'::jsonb then raise exception 'Serviço ou cadastro indisponível.' using errcode='22023'; end if;
  if s.maximum_days>0 and c.last_visit is not null and d>c.last_visit+s.maximum_days then
    raise exception 'Prazo de manutenção excedido. Consulte o estúdio.' using errcode='22023';
  end if;
  select j->'custom'->>sid into custom_duration from jsonb_array_elements(p->'clients') x(j) where j->>'id'=cid;
  dur:=coalesce(custom_duration::integer,s.duration_minutes+pintart_private.note_extra_minutes(
    (select j->>'notes' from jsonb_array_elements(p->'clients') x(j) where j->>'id'=cid),s.name));
  if dur not between 5 and 1440 then raise exception 'Duração inválida.' using errcode='22023'; end if;
  select r.price into price from pintart_core.price_revisions r where r.service_id=sid and r.effective_date<=d order by r.effective_date desc limit 1;
  return jsonb_build_object('duration',dur,'price',coalesce(price,s.base_price),'name',s.name);
end $function$;
create or replace function pintart_private.validate_payment_flags(p jsonb,prior jsonb)
returns void language plpgsql set search_path to '' as $$
declare c jsonb; o jsonb; flag text; pct text;
begin
 for c in select j from jsonb_array_elements(p->'clients') j loop
  o:=null;select j into o from jsonb_array_elements(prior->'clients') j where j->>'id'=c->>'id';
  flag:=c->>'paymentFlag';pct:=c->>'paymentAdvancePercent';
  if c ? 'paymentFlag' or c ? 'paymentAdvancePercent' then
   if coalesce(flag,'') not in ('green','yellow','red') or jsonb_typeof(c->'paymentAdvancePercent') is distinct from 'number' or coalesce(pct,'') !~ '^[0-9]{1,3}$' then raise exception 'Classificação de pagamento inválida.' using errcode='23514';end if;
   if (flag='green' and pct::int<>0) or (flag<>'green' and pct::int not between 1 and 100) then raise exception 'Percentual de pagamento inválido.' using errcode='23514';end if;
  end if;
  if o is not null and (c->>'noshow')::int>coalesce((o->>'noshow')::int,0)
     and (c ? 'paymentFlag' or o ? 'paymentFlag') and (flag is distinct from 'red' or pct is distinct from '100') then
   raise exception 'Uma nova falta exige Red flag e pagamento de 100%%. Atualize o painel.' using errcode='23514';
  end if;
 end loop;
end $$;
revoke all on function pintart_private.validate_payment_flags(jsonb,jsonb) from public,anon,authenticated,service_role;
do $$ declare src text; a text:='  services_by_id:=pintart_private.record_lookup(p->''services'',''id'');'; b text;
begin
src:=pg_get_functiondef('pintart_private.validate_payload(jsonb,jsonb)'::regprocedure);
b:='  perform pintart_private.validate_payment_flags(p,prior);'||chr(10)||a;
if strpos(src,b)=0 then if strpos(src,a)=0 then raise exception 'validate_payload changed';end if;execute replace(src,a,b);end if;
end $$;
commit;
