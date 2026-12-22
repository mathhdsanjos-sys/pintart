"use strict";
const {test}=require('node:test'),assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const root=path.join(__dirname,'../..'),fn=path.join(root,'supabase/functions/pintart-accounting-email'),web=path.join(root,'client/public/studio');
const A=require(path.join(web,'accounting.js')),R=require(path.join(web,'rules.js')),X=require(path.join(web,'finance-xlsx.js'));
const load=()=>import(path.join(fn,'send-package.mjs'));
const id='11111111-2222-4333-8444-555555555555',eid='22222222-3333-4444-8555-666666666666',mid='33333333-4444-4555-8666-777777777777';
const input={month:'2026-12',version:15,expected_email:'contabilidade@example.com',confirmed:true};
const pdf=new TextEncoder().encode('%PDF-1.4\nComprovante fictício\n%%EOF\n');
const state={ledger:[{id:'fixture-entry',date:'2026-12-01',type:'Entrada',amount:150,desc:'Teste fictício',cat:'Serviços',method:'Pix',status:'Pago'}],appointments:[],services:[],fiscalTasks:[],fiscalMonths:[],fiscalInvoices:[]};
async function fixture(overrides={}){
 const attachment={id,object_key:'evidence/'+id+'.pdf',ledger_id:'fixture-entry',ledger_date:'2026-12-01',ledger_snapshot:{id:'fixture-entry',desc:'Teste fictício',amount:150},category:'Comprovante',status:'ready',object_present:true,current_status:'original',current_date:'2026-12-01',...await A.describeFile(new File([pdf],'ficticio.pdf',{type:'application/pdf'}))};
 return {format:'package',export_id:eid,snapshot_hash:'a'.repeat(64),version:15,prepared_at:'2026-12-21T12:00:00Z',month_state:'aberto',from:'2026-12-01',to:'2026-12-31',attachments:[attachment],payload:state,events:[],...overrides};
}
function adapter(snapshot,opts={}){
 const events=[],sent=[];
 return {events,sent,account:async(action,args)=>{
  events.push(['account',action,args]);
  if(action==='authorize')return opts.auth||{ok:true,recipient:input.expected_email};
  if(action==='reserve')return opts.reserve||{send:true,id:mid,recipient:input.expected_email,status:'sending'};
  throw Error('unexpected action');
 },finance:async(action,args)=>{
  events.push(['finance',action,args]);
  if(action==='prepare')return snapshot;
  if(action==='finish')return {id:eid,action:args.outcome,metadata:{artifact_sha256:args.sha256,artifact_bytes:args.size}};
  throw Error('unexpected operation');
 },read:async(row)=>{events.push(['read',row.id]);return opts.bytes||pdf;},
 send:async(body)=>{sent.push(body);if(opts.networkError)throw Error('timeout');return {status:opts.status||201};},
 finish:async(id,outcome,status)=>{events.push(['finish',id,outcome,status]);if(opts.finishError)throw Error('unavailable');return {ok:true};}};
}
test('accounting mail attaches the exact complete official archive, one configured recipient, audited hash and size',async()=>{
 const {sendPackage}=await load(),s=await fixture(),api=adapter(s),result=await sendPackage(input,api);
 assert.equal(result.status,'accepted');assert.equal(api.sent.length,1);
 const msg=api.sent[0],bytes=Buffer.from(msg.attachment[0].content,'base64'),expected=await A.buildPackage(s,R,X,async()=>pdf);
 assert.deepEqual(bytes,Buffer.from(expected));assert.deepEqual(msg.to,[{email:input.expected_email}]);assert.equal(msg.attachment[0].name,'pintart-contabilidade-2026-12.zip');
 assert.equal(msg.cc,undefined);assert.equal(msg.bcc,undefined);assert.equal(msg.attachment[0].url,undefined);
 const reserve=api.events.find(x=>x[0]==='account'&&x[1]==='reserve');
 assert.equal(reserve[2].sha256,await A.sha256(bytes));assert.equal(reserve[2].size,bytes.length);
 assert.deepEqual(api.events.at(-1),['finish',mid,'accepted',201]);
 assert.deepEqual(api.events.map(x=>x.slice(0,2)),[['account','authorize'],['finance','prepare'],['read',id],['finance','finish'],['account','reserve'],['finish',mid]]);
});
test('unconfirmed, unapproved or browser-supplied content cannot send',async()=>{
 const {sendPackage}=await load();
 for(const args of [{...input,confirmed:false},{...input,expected_email:'bad@example.invalid'},{...input,attachment:'malicious'},{...input,month:'2026-13'}]){
  const api=adapter(await fixture());
  await assert.rejects(sendPackage(args,api));assert.equal(api.sent.length,0);assert.equal(api.events.length,0);
 }
 const api=adapter(await fixture(),{auth:{ok:true,recipient:'other@example.com'}});
 await assert.rejects(sendPackage(input,api),/contador autorizado/);assert.equal(api.sent.length,0);assert.equal(api.events.length,1);
});
test('pending, missing, changed and oversized evidence abort the full attachment without reserving a send',async()=>{
 const {sendPackage}=await load(),s=await fixture();
 for(const [snapshot,opts] of [
 [{...s,attachments:[{...s.attachments[0],status:'pending'}]},{}],
 [{...s,attachments:[{...s.attachments[0],object_present:false}]},{}],
 [s,{bytes:new TextEncoder().encode('%PDF-1.4\nWrong\n')}],
 [{...s,attachments:[{...s.attachments[0],file_size:2000000},{...s.attachments[0],id:eid,object_key:'evidence/'+eid+'.pdf',file_size:2000000}]},{}]
 ]){
  const api=adapter(snapshot,opts);
  await assert.rejects(sendPackage(input,api));assert.equal(api.sent.length,0);
  assert.ok(!api.events.some(x=>x[0]==='account'&&x[1]==='reserve'));
  assert.equal(api.events.at(-1)[2].outcome,'failed');
 }
});
test('identical accepted/unknown/sending archive is not resent',async()=>{
 const {sendPackage}=await load();
 for(const status of ['accepted','unknown','sending']){
  const api=adapter(await fixture(),{reserve:{send:false,id:mid,status}});
  const result=await sendPackage(input,api);assert.equal(result.status,status);assert.equal(result.duplicate,true);assert.equal(api.sent.length,0);
 }
});
test('network ambiguity and provider rejection are recorded without automatic retries',async()=>{
 const {sendPackage}=await load();
 for(const [opts,status,code] of [[{networkError:true},'unknown',null],[{status:400},'failed',400],[{status:500},'unknown',500]]){
  const api=adapter(await fixture(),opts),result=await sendPackage(input,api);
  assert.equal(result.status,status);assert.deepEqual(api.events.at(-1),['finish',mid,status,code]);assert.equal(api.sent.length,1);
 }
 const api=adapter(await fixture(),{finishError:true});
 await assert.rejects(sendPackage(input,api),/não repita/);assert.equal(api.sent.length,1);
});
test('server builders match the audited browser modules byte-for-byte',()=>{
 for(const [name,g] of [['accounting','StudioAccounting'],['rules','StudioRules'],['finance-xlsx','StudioFinanceXlsx']]){
  assert.equal(fs.readFileSync(path.join(fn,name+'.mjs'),'utf8'),fs.readFileSync(path.join(web,name+'.js'),'utf8')+'\nexport default globalThis.'+g+';\n');
 }
});
