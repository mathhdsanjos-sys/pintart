const test=require('node:test'),assert=require('node:assert/strict'),fs=require('node:fs'),os=require('node:os'),path=require('node:path');
const stage=require('../../scripts/pintart-netlify-cutover.cjs');
test('troca de domínio isolada, reversível e sem curingas',t=>{
 const root=fs.mkdtempSync(path.join(os.tmpdir(),'pintart-'));
 t.after(()=>fs.rmSync(root,{recursive:true,force:true}));
 const dir=path.join(root,'stage'),read=f=>fs.readFileSync(path.join(dir,f),'utf8');
 for(const host of ['*.netlify.app','a.netlify.app.evil','preview--site.netlify.app','a.netlify.app/x','a.netlify.app\n'])assert.throws(()=>stage(host,dir));
 stage('pintart-fixture.netlify.app',dir);
 assert.throws(()=>stage('another.netlify.app',dir));
 for(const f of ['client/public/studio/app.js','client/public/studio/academy.js','supabase/functions/pintart-email-dispatch/academy-renderer.mjs']){
  assert.ok(read(f).includes('pintart-fixture.netlify.app'));
  assert.ok(!read(f).includes('pintart-esmalteria.netlify.app'));
 }
 const cors=read('supabase/functions/pintart-accounting-email/index.ts');
 assert.ok(cors.includes('"https://pintart-fixture.netlify.app"')&&cors.includes('"https://pintart-esmalteria.netlify.app"'));
 assert.equal(read('switch.sql').replaceAll('pintart-esmalteria.netlify.app','TEMP').replaceAll('pintart-fixture.netlify.app','pintart-esmalteria.netlify.app').replaceAll('TEMP','pintart-fixture.netlify.app'),read('rollback.sql'));
});
