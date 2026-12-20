const {test}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs'),vm=require('node:vm'),path=require('node:path');
const source=fs.readFileSync(path.join(__dirname,'../../client/public/studio/cloud.js'),'utf8');
function sandbox({denied=false,conflict=false}={}){
 let version=0,payload={},requests=[];
 const ctx={window:{PINTART_CONFIG:{url:'https://pintarttest.supabase.co',publishableKey:'sb_publishable_example'}},fetch:async(url,opts)=>{
   requests.push({url,opts});
   if(url.includes('/auth/v1/token'))return {ok:true,json:async()=>({access_token:'token',refresh_token:'refresh',expires_in:3600})};
   if(opts.method==='PATCH'){
     const body=JSON.parse(opts.body);
     if(conflict||!url.endsWith('version=eq.'+version))return {ok:true,json:async()=>[]};
     version=body.version;payload=body.payload;
   }
   return {ok:true,json:async()=>denied?[]:[{version,payload}]};
 },Date,JSON,Error,Promise,Set};
 vm.runInNewContext(source,ctx);return {cloud:ctx.window.StudioCloud,requests};
}
test('authorized login loads persisted records; saves use optimistic version check',async()=>{
 const {cloud,requests}=sandbox();
 assert.equal(JSON.stringify(await cloud.login('admin@example.invalid','secret')), '{}');
 await cloud.save({clients:[{id:'a'}]});
 await cloud.save({clients:[{id:'a'},{id:'b'}]});
 const patches=requests.filter(x=>x.opts.method==='PATCH');
 assert.equal(patches.length,2);assert.match(patches[0].url,/version=eq\.0$/);assert.match(patches[1].url,/version=eq\.1$/);
 assert.equal(patches[0].opts.headers.Authorization,'Bearer token');
});
test('non-authorized user cannot save',async()=>{
 const {cloud}=sandbox({denied:true});
 await assert.rejects(cloud.login('other@example.invalid','secret'),/não está autorizada/);
 await assert.rejects(cloud.save({}),/bloqueada/);
});
test('detects concurrent updates without overwriting',async()=>{
 const {cloud}=sandbox({conflict:true});await cloud.login('admin@example.invalid','secret');
 await assert.rejects(cloud.save({clients:[]}),/Outra sessão/);
 await new Promise(resolve=>setImmediate(resolve));assert.equal(cloud.isBlocked(),true);
 await assert.rejects(cloud.save({clients:[1]}),/bloqueada/);
});

test('backup lê a versão persistida sem escrever no banco',async()=>{
 const {cloud,requests}=sandbox();
 await cloud.login('admin@example.invalid','secret');
 const write=cloud.save({clients:[{id:'a'}]});
 await assert.rejects(cloud.snapshot(),/Aguarde a sincronização/);
 await write;
 await new Promise(resolve=>setImmediate(resolve));
 const snapshot=await cloud.snapshot();
 assert.equal(snapshot.version,1);
 assert.equal(snapshot.source,'cloud');
 assert.equal(JSON.stringify(snapshot.payload),'{"clients":[{"id":"a"}]}');
 assert.equal(requests.at(-1).opts.method,undefined);
 assert.equal(requests.at(-1).opts.headers.Authorization,'Bearer token');
 assert.equal(requests.filter(x=>x.opts.method==='PATCH').length,1);
 await cloud.logout();
 await assert.rejects(cloud.snapshot(),/Aguarde a sincronização/);
});
