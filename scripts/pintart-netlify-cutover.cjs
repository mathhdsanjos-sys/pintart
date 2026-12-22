// Stage only after verifying the permanent site's owner. No network or live writes.
const fs=require('node:fs'),path=require('node:path');
const old='pintart-esmalteria.netlify.app';
function stage(host,dir){
 if(host===old||!/^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.netlify\.app$/.test(host)||host.includes('--'))throw Error('Informe somente o domínio definitivo da Netlify.');
 fs.mkdirSync(dir,{recursive:false});
 function write(file,body){
  const dest=path.join(dir,file);
  fs.mkdirSync(path.dirname(dest),{recursive:true});
  fs.writeFileSync(dest,body,{flag:'wx'});
 }
 for(const file of ['client/public/studio/app.js','client/public/studio/academy.js','supabase/functions/pintart-email-dispatch/academy-renderer.mjs','supabase/functions/pintart-accounting-email/index.ts']){
  const src=fs.readFileSync(file,'utf8');
  if(src.split(old).length!==(file.endsWith('app.js')?4:2))throw Error('Revise '+file);
  const next=file.endsWith('index.ts')?src.replace(' "https://'+old+'"',' "https://'+old+'",\n "https://'+host+'"'):src.replaceAll(old,host);
  if(next===src)throw Error(file);
  write(file,next);
 }
 function sql(from,to){
  return `begin;
do $switch$
declare fn regprocedure; body text;
begin
 foreach fn in array array['pintart_private.academy_invite_text(text,text)'::regprocedure,'pintart_private.academy_certificate_text(jsonb)'::regprocedure] loop
  body:=pg_get_functiondef(fn);
  if strpos(body,'https://${from}/')=0 or strpos(body,'https://${to}/')>0 then raise exception 'Revise %',fn; end if;
  execute replace(body,'https://${from}/','https://${to}/');
 end loop;
end $switch$;
commit;
`;
 }
 write('switch.sql',sql(old,host));
 write('rollback.sql',sql(host,old));
}
if(require.main===module)stage(process.argv[2],process.argv[3]||'dist-cutover');
module.exports=stage;
