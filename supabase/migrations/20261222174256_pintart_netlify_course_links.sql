begin;
do $switch$
declare fn regprocedure; body text;
begin
 foreach fn in array array['pintart_private.academy_invite_text(text,text)'::regprocedure,'pintart_private.academy_certificate_text(jsonb)'::regprocedure] loop
  body:=pg_get_functiondef(fn);
  if strpos(body,'https://pintart-seven.vercel.app/')=0 or strpos(body,'https://pintart-esmalteria.netlify.app/')>0 then raise exception 'Revise %',fn; end if;
  execute replace(body,'https://pintart-seven.vercel.app/','https://pintart-esmalteria.netlify.app/');
 end loop;
end $switch$;
commit;
