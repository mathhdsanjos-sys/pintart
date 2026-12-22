const {test}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs'),vm=require('node:vm'),path=require('node:path');
const source=fs.readFileSync(path.join(__dirname,'../../client/public/studio/cloud.js'),'utf8');
const factorId='aaaaaaaa-1111-4444-8888-aaaaaaaaaaaa',challengeId='bbbbbbbb-1111-4444-8888-bbbbbbbbbbbb';
const totp=(status='verified')=>({id:factorId,friendly_name:'Autenticador fictício',factor_type:'totp',status});
const sid='cccccccc-1111-4444-8888-cccccccccccc';
const uid='dddddddd-1111-4444-8888-dddddddddddd',otherUid='eeeeeeee-1111-4444-8888-eeeeeeeeeeee';
const passwordSid='ffffffff-1111-4444-8888-ffffffffffff';
const stamp=Math.floor(Date.now()/1000);
const token=(aal,ts=stamp,subject=uid,sessionId=sid)=>'eyJ0eXAiOiJKV1QifQ.'+Buffer.from(JSON.stringify({aal,sub:subject,session_id:sessionId,amr:aal==='aal2'?[{method:'password',timestamp:ts},{method:'totp',timestamp:ts}]:[{method:'password',timestamp:ts}]})).toString('base64url')+'.fake-signature';
const accountModule={exports:{}};new Function('module','exports',fs.readFileSync(path.join(__dirname,'../../client/public/studio/accounting.js'),'utf8'))(accountModule,accountModule.exports);const mockAccounting=accountModule.exports;
function sandbox({clock=Date,accountingMock=false,corruptEvidence=false,denied=false,conflict=false,factors=[],failUser=false,failVerification=false,storageMap=null,refreshToken=token('aal2'),passwordToken=token('aal1'),rejectPassword=false}={}){
 let version=0,payload={},requests=[],verified=false,evidence=null,evidenceBody=null;
 factors=factors.map(f=>({...f}));
 const ok=data=>({ok:true,json:async()=>data}),bad=(code,status=400)=>({ok:false,status,json:async()=>({error_code:code,message:'MOCK: '+code})});
 const ctx={window:{StudioAccounting:mockAccounting,PINTART_CONFIG:{url:'https://pintarttest.supabase.co',publishableKey:'sb_publishable_example'},...(storageMap?{localStorage:{getItem:k=>storageMap.get(k)||null,setItem:(k,v)=>storageMap.set(k,v),removeItem:k=>storageMap.delete(k)},navigator:{locks:{request:async(k,fn)=>fn()}}}:{})},fetch:async(url,opts)=>{
   requests.push({url,opts});
   if(url.includes('grant_type=refresh_token')){verified=JSON.parse(Buffer.from(refreshToken.split(".")[1],"base64url").toString()).aal==="aal2";return ok({access_token:refreshToken,refresh_token:'rotated-refresh',expires_in:3600})}
   if(url.includes('/auth/v1/token')){verified=false;if(rejectPassword)return bad('invalid_credentials');return ok({access_token:passwordToken,refresh_token:'fake-refresh',expires_in:3600})}
   if(url.includes('/auth/v1/user'))return failUser?bad('unexpected_failure',503):ok({id:'mock-user',factors});
   if(url.includes('/auth/v1/logout'))return ok({});
   if(url.endsWith('/auth/v1/factors')&&opts.method==='POST'){factors.push(totp('unverified'));return ok({id:factorId,type:'totp',totp:{secret:'JBSWY3DPEHPK3PXP',qr_code:'<svg xmlns="http://www.w3.org/2000/svg"></svg>'}})}
   if(url.endsWith('/challenge'))return ok({id:challengeId});
   if(url.endsWith('/verify')){
     const body=JSON.parse(opts.body);
     if(failVerification||body.code!=='123456')return bad('mfa_verification_failed');
     if(body.challenge_id!==challengeId)return bad('mfa_challenge_expired');
     factors.forEach(f=>{f.status='verified'});verified=true;
     return ok({access_token:token('aal2'),refresh_token:'fake-refresh-mfa',expires_in:3600});
   }
   if(url.includes('/auth/v1/factors/')&&opts.method==='DELETE'){factors=factors.filter(f=>!url.endsWith(f.id));return ok({id:factorId})}
   if(accountingMock&&url.endsWith('/rpc/pintart_finance_accounting')){
     if(!verified)return bad('42501',403);
     const {action,args}=JSON.parse(opts.body);
     if(action==='reserve'){if(!evidence)evidence={id:'aaaaaaaa-1111-4444-8888-aaaaaaaaaaaa',object_key:'evidence/aaaaaaaa-1111-4444-8888-aaaaaaaaaaaa.pdf',...args,status:'pending',object_present:false};return ok({...evidence})}
     if(action==='complete'){evidence.status='ready';return ok({...evidence})}
     if(action==='get')return ok({...evidence});
     return ok({rows:[]});
   }
   if(accountingMock&&url.includes('/storage/v1/object/pintart-finance-evidence/')){
     assert.equal(opts.headers['x-upsert'],'false');assert.equal(opts.headers.Authorization,'Bearer '+token('aal2'));
     evidenceBody=await opts.body.arrayBuffer();evidence.object_present=true;return ok({Key:evidence.object_key});
   }
   if(accountingMock&&url.includes('/storage/v1/object/authenticated/pintart-finance-evidence/')){
     return {ok:!!evidenceBody,headers:{get:()=>null},arrayBuffer:async()=>corruptEvidence?new TextEncoder().encode('%PDF-WRONG').buffer:evidenceBody};
   }
   if(url.endsWith('/rpc/pintart_operational_backup'))return verified?ok({source:'cloud',scope:'operational',schemaVersion:1,version,payload,records:{},counts:{}}):bad('42501',403);
   if(url.endsWith('/rpc/pintart_launch')){const req=JSON.parse(opts.body);if(conflict)return bad('40001',409);return ok({version,integrity:true,clients:[{id:'c',revision:req.action==='bind'?1:0,status:req.action==='bind'?'Acesso liberado':'Conta confirmada',account:'Conta confirmada',can_bind:req.action!=='bind',can_revoke:req.action==='bind'}]})}
   if(url.endsWith('/rpc/pintart_automation'))return ok({alerts:[]});
   if(url.endsWith('/rpc/pintart_care'))return verified?ok([]):bad('42501',403);
   if(!url.endsWith('/rpc/pintart_admin_state'))throw Error('unexpected request');
   if(denied||(!verified&&factors.some(f=>f.status==='verified')))return bad('42501',403);
   const req=JSON.parse(opts.body);
   if(req.action.startsWith('finance_'))return ok(req.action==='finance_report'?{events:[],version,payload}:{events:[{id:'1',action:'close'}]});
   if(req.action==='save'){
     const body=req.args;
     if(conflict||body.version!==version)return bad('40001',409);
     payload={...payload,...body.patch};for(const key of body.remove)delete payload[key];version++;
   }
   return ok({version,payload});
 },Date:clock,JSON,Error,Promise,Set,atob,Uint8Array,TextEncoder};
 vm.runInNewContext(source,ctx);return {cloud:ctx.window.StudioCloud,requests};
}
test('authorized login loads persisted records; saves use optimistic version check',async()=>{
 const {cloud,requests}=sandbox();
 assert.equal(JSON.stringify((await cloud.login('admin@example.invalid','secret')).payload), '{}');
 await cloud.save({clients:[{id:'a'}]});
 await cloud.save({clients:[{id:'a'},{id:'b'}]});
 const patches=requests.filter(x=>x.url.endsWith('/rpc/pintart_admin_state')&&JSON.parse(x.opts.body).action==='save');
 assert.equal(patches.length,2);assert.equal(JSON.parse(patches[0].opts.body).args.version,0);assert.equal(JSON.parse(patches[1].opts.body).args.version,1);
 assert.equal(patches[0].opts.headers.Authorization,'Bearer '+token('aal1'));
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
 assert.equal(JSON.parse(requests.at(-1).opts.body).action,'load');
 assert.equal(requests.at(-1).opts.headers.Authorization,'Bearer '+token('aal1'));
 assert.equal(requests.filter(x=>x.url.endsWith('/rpc/pintart_admin_state')&&JSON.parse(x.opts.body).action==='save').length,1);
 await cloud.logout();
 await assert.rejects(cloud.snapshot(),/Aguarde a sincronização/);
});
test('senha não carrega nem exporta dados de conta com segundo fator confirmado',async()=>{
 const {cloud,requests}=sandbox({factors:[totp()]});
 const result=await cloud.login('admin@example.invalid','secret');
 assert.equal(result.requiresMfa,true);assert.equal(result.factors[0].id,factorId);
 assert.equal(cloud.hasSession(),false);assert.equal(cloud.awaitingMfa(),true);
 assert.equal(requests.some(x=>x.url.includes('/rest/v1/')),false);
 await assert.rejects(cloud.load(),/segundo fator/);
 await assert.rejects(cloud.snapshot(),/Aguarde/);
 await assert.rejects(cloud.save({}),/bloqueada/);
 await assert.rejects(cloud.verifyLogin(factorId,'123'),/seis dígitos/);
 await assert.rejects(cloud.verifyLogin(factorId,'654321'),/Código incorreto/);
 assert.equal(cloud.awaitingMfa(),true);
 assert.equal(requests.some(x=>x.url.includes('/rest/v1/')),false);
 const payload=await cloud.verifyLogin(factorId,'123456');
 assert.equal(JSON.stringify(payload),'{}');assert.equal(cloud.hasSession(),true);
 assert.equal(requests.at(-1).opts.headers.Authorization,'Bearer '+token('aal2'));
 await cloud.save({clients:[]});
 assert.equal(requests.at(-1).opts.headers.Authorization,'Bearer '+token('aal2'));
});
test('ativação somente após código válido e usa sessão elevada na leitura',async()=>{
 const {cloud,requests}=sandbox();
 await cloud.login('admin@example.invalid','secret');
 const enrollment=await cloud.enrollTotp();
 assert.equal(enrollment.id,factorId);
 assert.equal((await cloud.listFactors())[0].status,'unverified');
 await assert.rejects(cloud.enrollTotp(),/ativação pendente/);
 await assert.rejects(cloud.confirmEnrollment(factorId,'654321'),/Código incorreto/);
 assert.equal((await cloud.listFactors())[0].status,'unverified');
 await cloud.confirmEnrollment(factorId,'123456');
 assert.equal(requests.at(-1).opts.headers.Authorization,'Bearer '+token('aal2'));
 assert.equal((await cloud.listFactors())[0].status,'verified');
 const removed=await cloud.removeFactor(factorId);
 assert.equal(removed.signedOut,true);assert.equal(cloud.hasSession(),false);
});
test('cadastro incompleto não bloqueia login e pode ser cancelado',async()=>{
 const {cloud}=sandbox({factors:[totp('unverified')]});
 assert.equal((await cloud.login('admin@example.invalid','secret')).requiresMfa,false);
 assert.equal((await cloud.removeFactor(factorId)).signedOut,false);
 assert.equal((await cloud.listFactors()).length,0);
});
test('não carrega dados quando consulta de fatores falha',async()=>{
 const {cloud,requests}=sandbox({failUser:true});
 await assert.rejects(cloud.login('admin@example.invalid','secret'),/unexpected_failure/);
 assert.equal(cloud.hasSession(),false);
 assert.equal(requests.some(x=>x.url.includes('/rest/v1/')),false);
});
test('cancelar desafio encerra a sessão e exige novo login',async()=>{
 const {cloud}=sandbox({factors:[totp()]});
 await cloud.login('admin@example.invalid','secret');
 await cloud.logout();
 assert.equal(cloud.awaitingMfa(),false);
 await assert.rejects(cloud.verifyLogin(factorId,'123456'),/Sessão de verificação encerrada/);
});
test('conta com fator não suportado falha de forma segura',async()=>{
 const {cloud,requests}=sandbox({factors:[{...totp(),factor_type:'phone'}]});
 await assert.rejects(cloud.login('admin@example.invalid','secret'),/segundo fator não compatível/);
 assert.equal(cloud.hasSession(),false);
 assert.equal(requests.some(x=>x.url.includes('/rest/v1/')),false);
});

test('aprovação de pedido usa versão atual e recarrega o estado confirmado',async()=>{
 const original=source;let seen=[],version=3, payload={appointments:[]};
 const ctx={window:{StudioAccounting:mockAccounting,PINTART_CONFIG:{url:'https://pintarttest.supabase.co',publishableKey:'sb_publishable_example'}},
   fetch:async(url,opts)=>{
     const ok=data=>({ok:true,json:async()=>data});
     if(url.includes('/auth/v1/token'))return ok({access_token:token('aal2'),refresh_token:'fake',expires_in:3600});
     if(url.includes('/auth/v1/user'))return ok({id:'admin',factors:[totp()]});
     if(url.endsWith('/rpc/pintart_admin_state'))return ok({version,payload});
     if(url.includes('/rpc/')){
       const data=JSON.parse(opts.body);seen.push(data);
       if(data.action==='admin_list')return ok([]);
       assert.equal(data.args.version,3);version=4;payload={appointments:[{id:'confirmed'}]};return ok({status:'Aprovado'});
     }
     return ok({version,payload});
   },Date,JSON,Error,Promise,Set,atob,Uint8Array,TextEncoder};
 vm.runInNewContext(original,ctx);const cloud=ctx.window.StudioCloud;
 await cloud.login('admin@example.invalid','secret');
 assert.equal((await cloud.portalAdminList()).length,0);
 const result=await cloud.portalAdminDecision(factorId,'approve');
 assert.equal(result.payload.appointments[0].id,'confirmed');
 assert.equal(seen[1].args.version,3);
 assert.equal(cloud.hasPending(),false);
});

test('automação exige sessão validada e envia apenas operações permitidas com token elevado',async()=>{
 const {cloud,requests}=sandbox({factors:[totp()]});
 await assert.rejects(cloud.automationTask('refresh'),/Entre novamente|entre novamente/);
 await cloud.login('admin@example.invalid','secret');
 await assert.rejects(cloud.automationTask('refresh'),/entre novamente/);
 await cloud.verifyLogin(factorId,'123456');
 await assert.rejects(cloud.automationTask('invalid'),/Operação inválida/);
 await assert.rejects(cloud.automationTask('done','invalid'),/Alerta inválido/);
 await cloud.automationTask('done',factorId);
 const req=requests.at(-1);
 assert.match(req.url,/rpc\/pintart_automation$/);
 assert.equal(req.opts.headers.Authorization,'Bearer '+token('aal2'));
 assert.deepEqual(JSON.parse(req.opts.body),{action:'done',args:{id:factorId}});
});

test('envia somente seções modificadas, remove chaves explicitamente e ignora ordem das propriedades',async()=>{
 const {cloud,requests}=sandbox();await cloud.login('admin@example.invalid','secret');
 await cloud.save({clients:[{id:'a',name:'Teste'}],settings:{a:1,b:2},other:'old'});
 await cloud.save({clients:[{name:'Teste',id:'a'}],settings:{b:2,a:1},other:'old'});
 await cloud.save({clients:[{id:'a',name:'Teste'}],settings:{b:3,a:1}});
 const saves=requests.filter(x=>x.url.endsWith('/rpc/pintart_admin_state')).map(x=>JSON.parse(x.opts.body)).filter(x=>x.action==='save');
 assert.equal(saves.length,2);
 assert.deepEqual(saves[1].args,{version:1,patch:{settings:{b:3,a:1}},remove:['other']});
 assert.ok(requests.every(x=>!x.url.includes('/rest/v1/pintart_state')));
 await new Promise(resolve=>setImmediate(resolve));
 assert.equal((await cloud.snapshot()).payload.settings.b,3);
});
test('gravações em fila calculam alterações em relação à última versão confirmada',async()=>{
 const {cloud,requests}=sandbox();await cloud.login('admin@example.invalid','secret');
 const first=cloud.save({clients:[{id:'a'}],settings:{name:'Teste'}});
 const second=cloud.save({clients:[{id:'a'}],settings:{name:'Alterado'}});
 await Promise.all([first,second]);
 const saves=requests.filter(x=>x.url.endsWith('/rpc/pintart_admin_state')).map(x=>JSON.parse(x.opts.body)).filter(x=>x.action==='save');
 assert.equal(saves.length,2);assert.deepEqual(saves[1].args.patch,{settings:{name:'Alterado'}});assert.equal(saves[1].args.version,1);
});

test('fechamento usa AAL2, versão atual e evento esperado; relatório lê snapshot protegido',async()=>{
 const {cloud,requests}=sandbox({factors:[totp()]});await cloud.login('admin@example.invalid','secret');
 await assert.rejects(cloud.financeMonth('list','2026-11'),/entre novamente/);
 await cloud.verifyLogin(factorId,'123456');
 await cloud.save({ledger:[]});await new Promise(resolve=>setImmediate(resolve));
 await assert.rejects(cloud.financeMonth('close','2026-13'),/inválida/);
 const events=await cloud.financeMonth('close','2026-11',{expectedEventId:'4',reason:'Conferido'});
 assert.equal(events[0].action,'close');const request=requests.at(-1);
 assert.deepEqual(JSON.parse(request.opts.body),{action:'finance_close',args:{month:'2026-11',version:1,expected_event_id:'4',reason:'Conferido'}});
 assert.equal(request.opts.headers.Authorization,'Bearer '+token('aal2'));
 assert.equal((await cloud.financeMonth('report','2026-11')).version,1);
 assert.equal(cloud.hasPending(),false);
});

test('lembrar navegador guarda somente refresh token após MFA e restaura sessão AAL2',async()=>{
 const storageMap=new Map(),first=sandbox({factors:[totp()],storageMap});
 await first.cloud.login('admin@example.invalid','secret');
 assert.equal(storageMap.size,0);
 await first.cloud.verifyLogin(factorId,'123456',true);
 const saved=JSON.parse([...storageMap.values()][0]);
 assert.equal(saved.until,stamp+30*86400);assert.equal(saved.id,sid);assert.equal(saved.refresh,'fake-refresh-mfa');
 assert.deepEqual(Object.keys(saved).sort(),['id','refresh','until']);
 const second=sandbox({factors:[totp()],storageMap});
 assert.equal(JSON.stringify(await second.cloud.resume()),'{}');
 assert.equal(second.cloud.hasSession(),true);assert.equal(second.cloud.rememberedUntil(),saved.until);
 assert.equal(JSON.parse([...storageMap.values()][0]).refresh,'rotated-refresh');
 await second.cloud.logout();assert.equal(storageMap.size,0);
 assert.equal(first.cloud.isExpired(),true);
});
test('desmarcar lembrar, falha de MFA e expiração não persistem credenciais',async()=>{
 const storageMap=new Map(),s=sandbox({factors:[totp()],storageMap});
 await s.cloud.login('admin@example.invalid','secret');
 await assert.rejects(s.cloud.verifyLogin(factorId,'111111',true));
 assert.equal(storageMap.size,0);
 await s.cloud.verifyLogin(factorId,'123456',false);assert.equal(storageMap.size,0);
 const key='pintart.admin.session.v1:https://pintarttest.supabase.co';
 storageMap.set(key,JSON.stringify({id:sid,refresh:'expired',until:stamp-1}));
 const a=sandbox({factors:[totp()],storageMap});
 assert.equal(await a.cloud.resume(),null);assert.equal(storageMap.size,0);assert.equal(a.requests.length,0);
});
test('token renovado AAL1 ou TOTP vencido não carrega dados mesmo com registro local válido',async()=>{
 const key='pintart.admin.session.v1:https://pintarttest.supabase.co';
 for(const refreshToken of [token('aal1'),token('aal2',stamp-31*86400)]){
  const storageMap=new Map([[key,JSON.stringify({id:sid,refresh:'stored',until:stamp+86400})]]),a=sandbox({factors:[totp()],storageMap,refreshToken});
  await assert.rejects(a.cloud.resume(),/Sessão lembrada/);assert.equal(storageMap.size,0);
  assert.equal(a.cloud.hasSession(),false);assert.equal(a.requests.some(r=>r.url.includes('/rest/v1/')),false);
 }
});

test('liberação requer AAL2, versão e revisão da conta, e trata concorrência',async()=>{
 const a=sandbox();await a.cloud.login('admin@example.invalid','secret');await assert.rejects(a.cloud.launch(),/Segundo fator/);
 assert.ok(!a.requests.some(r=>r.url.endsWith('/rpc/pintart_launch')));
 const b=sandbox({factors:[totp()]});await b.cloud.login('admin@example.invalid','secret');await b.cloud.verifyLogin(factorId,'123456');
 const before=await b.cloud.launch();assert.equal(before.clients[0].can_bind,true);
 const after=await b.cloud.launch('bind',{id:'c',revision:0,reason:'Conferido'});assert.equal(after.clients[0].can_revoke,true);
 const req=JSON.parse(b.requests.at(-1).opts.body);assert.deepEqual(req.args,{version:0,client_id:'c',revision:0,reason:'Conferido'});
 const c=sandbox({conflict:true,factors:[totp()]});await c.cloud.login('admin@example.invalid','secret');await c.cloud.verifyLogin(factorId,'123456');await assert.rejects(c.cloud.launch(),/desatualizado/);
});

test('backup operacional exige AAL2 e chama somente exportação de leitura',async()=>{
 const a=sandbox();await a.cloud.login('admin@example.invalid','secret');await assert.rejects(a.cloud.fullSnapshot(),/Segundo fator/);
 assert.ok(!a.requests.some(x=>x.url.endsWith('/rpc/pintart_operational_backup')));
 const b=sandbox({factors:[totp()]});await b.cloud.login('admin@example.invalid','secret');await b.cloud.verifyLogin(factorId,'123456');
 const result=await b.cloud.fullSnapshot();assert.equal(result.scope,'operational');assert.equal(result.version,0);
 const req=b.requests.at(-1);assert.match(req.url,/pintart_operational_backup$/);assert.equal(req.opts.body,'{}');assert.equal(req.opts.headers.Authorization,'Bearer '+token('aal2'));
});

test('instabilidade temporária não apaga o navegador lembrado e pode retomar sem novo TOTP',async()=>{
 const storageMap=new Map(),first=sandbox({factors:[totp()],storageMap});
 await first.cloud.login('admin@example.invalid','secret');await first.cloud.verifyLogin(factorId,'123456',true);
 const unstable=sandbox({factors:[totp()],storageMap,failUser:true});
 await assert.rejects(unstable.cloud.resume(),/Conexão temporariamente indisponível/);
 assert.equal(unstable.cloud.hasSession(),false);assert.equal(storageMap.size,1);
 const retry=sandbox({factors:[totp()],storageMap});
 assert.equal(JSON.stringify(await retry.cloud.resume()),'{}');
 assert.equal(retry.cloud.hasSession(),true);
});

test('bloquear preserva sessão AAL2 e exige senha ao voltar sem novo TOTP',async()=>{
 const storageMap=new Map(),first=sandbox({factors:[totp()],storageMap});
 await first.cloud.login('admin@example.invalid','secret');await first.cloud.verifyLogin(factorId,'123456',true);
 const previously=JSON.parse([...storageMap.values()][0]);
 await first.cloud.lockPanel();assert.equal(first.cloud.hasSession(),false);assert.equal(first.cloud.isRememberedLocked(),true);
 assert.equal(JSON.parse([...storageMap.values()][0]).refresh,previously.refresh);
 assert.equal(first.requests.some(r=>r.url.includes('/logout')),false);
 const restored=sandbox({factors:[totp()],storageMap,passwordToken:token('aal1',stamp,uid,passwordSid)});
 assert.equal(await restored.cloud.resume(),null);assert.equal(restored.requests.length,0);
 const result=await restored.cloud.login('admin@example.invalid','secret');
 assert.equal(result.requiresMfa,false);assert.equal(restored.cloud.hasSession(),true);assert.equal(restored.cloud.isRememberedLocked(),false);
 assert.equal(restored.cloud.rememberedUntil(),previously.until);
 assert.equal(restored.requests.some(r=>r.url.endsWith('/challenge')),false);
 const logout=restored.requests.find(r=>r.url.includes('/logout'));
 assert.equal(logout.opts.headers.Authorization,'Bearer '+token('aal1',stamp,uid,passwordSid));
 await restored.cloud.lockPanel();await restored.cloud.logout();assert.equal(storageMap.size,0);
});
test('senha incorreta ou conta diferente não desbloqueiam nem apagam navegador lembrado',async()=>{
 const storageMap=new Map(),first=sandbox({factors:[totp()],storageMap});
 await first.cloud.login('admin@example.invalid','secret');await first.cloud.verifyLogin(factorId,'123456',true);await first.cloud.lockPanel();
 const wrong=sandbox({storageMap,factors:[totp()],rejectPassword:true});
 await assert.rejects(wrong.cloud.login('admin@example.invalid','wrong'),/inválidos/);assert.equal(storageMap.size,1);assert.equal(wrong.cloud.isRememberedLocked(),true);
 const other=sandbox({storageMap,factors:[totp()],passwordToken:token('aal1',stamp,otherUid,passwordSid)});
 await assert.rejects(other.cloud.login('other@example.invalid','secret'),/outra conta/);assert.equal(other.cloud.hasSession(),false);assert.equal(other.cloud.isRememberedLocked(),true);
 assert.equal(other.requests.some(r=>r.url.includes('/rest/v1/')),false);
});
test('navegador novo ou MFA lembrado vencido exige novo TOTP',async()=>{
 const storageMap=new Map(),fresh=sandbox({factors:[totp()],storageMap});
 assert.equal((await fresh.cloud.login('admin@example.invalid','secret')).requiresMfa,true);
 const key='pintart.admin.session.v1:https://pintarttest.supabase.co';
 storageMap.set(key,JSON.stringify({id:sid,refresh:'expired',until:stamp-1,locked:true}));
 const expired=sandbox({factors:[totp()],storageMap});
 assert.equal(await expired.cloud.resume(),null);
 assert.equal((await expired.cloud.login('admin@example.invalid','secret')).requiresMfa,true);
});
test('renovação não estende a data máxima de 30 dias da sessão original',async()=>{
 const key='pintart.admin.session.v1:https://pintarttest.supabase.co',until=stamp+3600;
 const storageMap=new Map([[key,JSON.stringify({id:sid,refresh:'stored',until})]]);
 const a=sandbox({storageMap,factors:[totp()]});await a.cloud.resume();
 assert.equal(a.cloud.rememberedUntil(),until);
 assert.equal(JSON.parse(storageMap.get(key)).until,until);
});

test('fila de acompanhamento exige AAL2 e nunca usa chave de serviço',async()=>{
 const a=sandbox();await a.cloud.login('admin@example.invalid','secret');await assert.rejects(a.cloud.careTask('list'),/segundo fator/);assert.ok(!a.requests.some(x=>x.url.endsWith('/rpc/pintart_care')));
 const b=sandbox({factors:[totp()]});await b.cloud.login('admin@example.invalid','secret');await b.cloud.verifyLogin(factorId,'123456');await b.cloud.careTask('list',{client:'fixture'});const req=b.requests.at(-1);assert.match(req.url,/pintart_care$/);assert.equal(req.opts.headers.Authorization,'Bearer '+token('aal2'));assert.deepEqual(JSON.parse(req.opts.body),{action:'list',args:{client:'fixture'}});
});

test('finance evidence requires AAL2 and verifies persisted bytes before completion',async()=>{
 const a=sandbox({accountingMock:true});await a.cloud.login('admin@example.invalid','secret');
 const f=new File(['%PDF-1.4\nfixture'],'comprovante.pdf',{type:'application/pdf'});
 await assert.rejects(a.cloud.uploadFinanceEvidence('ledger',f,'Comprovante',''),/segundo fator/);
 const b=sandbox({accountingMock:true,factors:[totp()]});await b.cloud.login('admin@example.invalid','secret');await b.cloud.verifyLogin(factorId,'123456');
 const row=await b.cloud.uploadFinanceEvidence('ledger',f,'Comprovante','Teste');assert.equal(row.status,'ready');assert.equal(row.ledger_id,'ledger');
 assert.match(b.requests.at(-2).url,/object\/authenticated\/pintart-finance-evidence/);assert.equal(JSON.parse(b.requests.at(-1).opts.body).action,'complete');
 assert.equal(JSON.parse(b.requests.at(-1).opts.body).args.sha256,row.sha256);
 const got=await b.cloud.readFinanceEvidence(row);assert.equal(new TextDecoder().decode(got),'%PDF-1.4\nfixture');
});
test('corrupt storage bytes never become an accepted financial attachment',async()=>{
 const b=sandbox({accountingMock:true,corruptEvidence:true,factors:[totp()]});await b.cloud.login('admin@example.invalid','secret');await b.cloud.verifyLogin(factorId,'123456');
 const f=new File(['%PDF-1.4\nfixture'],'comprovante.pdf',{type:'application/pdf'});
 await assert.rejects(b.cloud.uploadFinanceEvidence('ledger',f,'Comprovante',''),/integridade/);
 assert.equal(b.requests.some(r=>r.url.endsWith('/pintart_finance_accounting')&&JSON.parse(r.opts.body).action==='complete'),false);
});


test('mesmo navegador retoma até um segundo antes dos 30 dias e pede MFA no limite exato',async()=>{
 let seconds=stamp;
 const clock=class extends Date{static now(){return seconds*1000}};
 const storageMap=new Map(),browser=()=>sandbox({clock,factors:[totp()],storageMap});
 const first=browser();
 await first.cloud.login('admin@example.invalid','secret');
 await first.cloud.verifyLogin(factorId,'123456',true);
 for(const delta of [86400,15*86400,29*86400,30*86400-1]){
   seconds=stamp+delta;
   const next=browser();
   await next.cloud.resume();
   assert.equal(next.cloud.hasSession(),true);
   assert.equal(next.cloud.rememberedUntil(),stamp+30*86400);
   assert.equal(next.requests.some(r=>r.url.endsWith('/challenge')),false);
 }
 seconds=stamp+30*86400;
 const expired=browser();
 assert.equal(await expired.cloud.resume(),null);
 assert.equal(storageMap.size,0);
 assert.equal((await expired.cloud.login('admin@example.invalid','secret')).requiresMfa,true);
});
