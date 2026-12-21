"use strict";
const {test}=require("node:test");
const assert=require("node:assert/strict");
const fs=require("node:fs"),vm=require("node:vm"),path=require("node:path");
const {webcrypto}=require("node:crypto");
const ctx={window:{},crypto:webcrypto,TextEncoder,TextDecoder,Uint8Array,btoa,atob,Date,JSON,Error,Number,Array};
vm.runInNewContext(fs.readFileSync(path.join(__dirname,"../../client/public/studio/backup.js"),"utf8"),ctx);
const backup=ctx.window.StudioBackup;
const snapshot={source:"cloud",version:13,payload:{clients:[{name:"Cliente fictícia"}],appointments:[],services:[],stock:[],ledger:[],settings:{studio:"Teste"}}};
const pass="senha-exclusiva-apenas-para-teste";
test("backup criptografado faz round trip e mantém os dados fora do texto do arquivo",async()=>{
 const envelope=await backup.encrypt(snapshot,pass);
 assert.ok(!envelope.includes("Cliente fictícia"));
 assert.ok(!envelope.includes(pass));
 const parsed=JSON.parse(envelope);
 assert.equal(parsed.cipher,"AES-256-GCM");
 assert.equal(parsed.iterations,600000);
 const record=await backup.decrypt(envelope,pass);
 assert.deepEqual(JSON.parse(JSON.stringify(record.payload)),snapshot.payload);
 assert.equal(record.version,13);
 const second=JSON.parse(await backup.encrypt(snapshot,pass));
 assert.notEqual(parsed.salt,second.salt);
 assert.notEqual(parsed.iv,second.iv);
 assert.notEqual(parsed.ciphertext,second.ciphertext);
});
test("senha errada ou adulteração não permitem ler backup",async()=>{
 const envelope=await backup.encrypt(snapshot,pass);
 await assert.rejects(backup.decrypt(envelope,"senha-incorreta-nao-real"),/Senha incorreta ou arquivo corrompido/);
 const edited=JSON.parse(envelope),bytes=Buffer.from(edited.ciphertext,"base64");
 bytes[0]^=1;edited.ciphertext=bytes.toString("base64");
 await assert.rejects(backup.decrypt(JSON.stringify(edited),pass),/Senha incorreta ou arquivo corrompido/);
 edited.iterations=1;
 await assert.rejects(backup.decrypt(JSON.stringify(edited),pass),/Formato de backup não reconhecido/);
});
test("senhas curtas e conteúdo sem coleções são rejeitados",async()=>{
 await assert.rejects(backup.encrypt(snapshot,"curta"),/pelo menos 16/);
 await assert.rejects(backup.encrypt({...snapshot,payload:{}},pass),/não corresponde/);
});
test("cópias de alterações não sincronizadas não se apresentam como backup do servidor",async()=>{
 const local={...snapshot,source:"unsynced",version:null};
 const record=await backup.decrypt(await backup.encrypt(local,pass),pass);
 assert.equal(record.source,"unsynced");
 assert.equal(record.version,null);
 await assert.rejects(backup.encrypt({...local,version:13},pass),/não corresponde/);
});

const ops=["audit","automation_alerts","cashback_requests","customer_access","customer_access_events","financial_month_events","portal_changes","portal_requests","portal_waitlist"];
function complete(){
 const records=Object.fromEntries(ops.map(k=>[k,[]]));
 records.customer_access=[{client_id:"c",user_id:"synthetic-user",enabled:true}];
 records.customer_access_events=[{id:"9007199254740993",client_id:"c",action:"bind"}];
 records.audit=[{version:13}];
 records.portal_requests=[{id:"r",client_id:"c",service_id:"s",appointment_id:null}];
 return {...snapshot,scope:"operational",schemaVersion:1,capturedAt:"2026-12-20T12:00:00Z",payload:{...snapshot.payload,clients:[{id:"c",name:"Cliente fictícia"}],services:[{id:"s"}]},records,counts:Object.fromEntries(ops.map(k=>[k,records[k].length]))};
}
test("backup operacional v2 cobre as nove coleções e mantém v1 legível",async()=>{
 const data=complete(),envelope=await backup.encrypt(data,pass);
 assert.equal(JSON.parse(envelope).version,2);assert.ok(!envelope.includes("synthetic-user"));
 const record=await backup.decrypt(envelope,pass);const result=backup.inspect(record);
 assert.equal(result.scope,"operational");assert.equal(result.groups.length,9);assert.equal(result.warnings.length,0);
 assert.equal(record.records.customer_access_events[0].id,"9007199254740993");
 const old=await backup.decrypt(await backup.encrypt(snapshot,pass),pass);
 assert.equal(backup.inspect(old).scope,"management");
});
test("backup operacional rejeita contagens ausentes, dados duplicados e escopo adulterado",async()=>{
 const data=complete();data.counts.portal_requests=0;
 await assert.rejects(backup.encrypt(data,pass),/Inventário/);
 data.counts.portal_requests=2;data.records.portal_requests.push(data.records.portal_requests[0]);
 await assert.rejects(backup.encrypt(data,pass),/duplicado/);
 const sealed=JSON.parse(await backup.encrypt(complete(),pass));sealed.version=1;
 await assert.rejects(backup.decrypt(JSON.stringify(sealed),pass),/corrompido/);
});
test("comparação detecta alteração de vínculo mesmo com versão e quantidade iguais",async()=>{
 const record=await backup.decrypt(await backup.encrypt(complete(),pass),pass),current=complete();
 assert.equal(backup.compare(record,current).identical,true);
 current.records.customer_access[0].enabled=false;
 const comparison=backup.compare(record,current);
 assert.equal(comparison.identical,false);assert.equal(comparison.archivedVersion,comparison.currentVersion);
 assert.equal(comparison.groups.find(x=>x.name==="Vínculos de acesso").changed,true);
 current.records.portal_requests[0].client_id="ausente";
 assert.match(backup.inspect({...current,createdAt:current.capturedAt}).warnings[0],/referência histórica ausente/);
});

test("inventário schema 2 inclui recibos e comparação com schema 1 identifica grupo ausente",async()=>{
 const old=complete(),v2={...old,schemaVersion:2,records:{...old.records,receipts:[{id:"receipt-test",receipt_no:"12"}]},counts:{...old.counts,receipts:1}};
 const restored=await backup.decrypt(await backup.encrypt(v2,pass),pass);
 assert.equal(backup.inspect(restored).groups.length,10);
 const compared=backup.compare({...old,createdAt:old.capturedAt},v2);
 const r=compared.groups.find(x=>x.name==="Recibos");
 assert.ok(r.changed);assert.equal(r.archived,null);assert.equal(r.current,1);
});
test("backup operacional v3 inclui vínculos telefônicos e histórico de recorrência",async()=>{
 const data=complete();data.schemaVersion=3;
 Object.assign(data.records,{receipts:[],phone_identities:[{client_id:"c",enabled:true}],recurring_moves:[{id:"move",appointment_id:"a"}]});
 Object.assign(data.counts,{receipts:0,phone_identities:1,recurring_moves:1});
 const record=await backup.decrypt(await backup.encrypt(data,pass),pass);
 assert.equal(backup.inspect(record).groups.length,12);
 assert.equal(backup.compare(record,data).identical,true);
 data.records.phone_identities[0].enabled=false;
 assert.equal(backup.compare(record,data).groups.find(x=>x.name==="Acessos por telefone").changed,true);
});

test("backup operacional v4 inclui perfil, saldo, fotos e favoritos privados",async()=>{
 const data=complete();data.schemaVersion=4;
 Object.assign(data.records,{receipts:[],phone_identities:[],recurring_moves:[],customer_details:[{client_id:"c",cpf:"masked fixture"}],customer_balance_events:[{id:"b",client_id:"c",amount:12}],customer_inspiration_uploads:[{id:"u",client_id:"c",photo_base64:"/9j/2Q=="}],customer_inspiration_favorites:[{id:'["c","studio","g"]',client_id:"c",source_id:"g"}]});
 Object.assign(data.counts,{receipts:0,phone_identities:0,recurring_moves:0,customer_details:1,customer_balance_events:1,customer_inspiration_uploads:1,customer_inspiration_favorites:1});
 assert.equal(backup.inspect({...data,createdAt:data.capturedAt}).groups.length,16);
});

test("backup v5 preserva aceites versionados e métricas de produtos",async()=>{
 const data=complete();data.schemaVersion=5;
 Object.assign(data.records,{receipts:[],phone_identities:[],recurring_moves:[],customer_details:[],customer_balance_events:[],customer_inspiration_uploads:[],customer_inspiration_favorites:[],portal_acknowledgments:[{id:"a1",kind:"term",client_id:"c"}],portal_product_events:[{id:"e1",event:"view",client_id:"c"}]});
 for(const [k,v] of Object.entries(data.records))data.counts[k]=v.length;
 const decoded=await backup.decrypt(await backup.encrypt(data,pass),pass);
 assert.equal(backup.inspect(decoded).groups.length,18);
 assert.equal(backup.compare(decoded,data).identical,true);
});

test("backup operacional v6 inclui toda a área de membros, inclusive materiais",async()=>{
 const x=complete();x.schemaVersion=6;
 for(const name of ["receipts","phone_identities","recurring_moves","customer_details","customer_balance_events","customer_inspiration_uploads","customer_inspiration_favorites","portal_acknowledgments","portal_product_events","academy_courses","academy_modules","academy_lessons","academy_enrollments","academy_progress","academy_comments","academy_materials","academy_certificates"]){x.records[name]=[];x.counts[name]=0}
 x.records.academy_materials=[{id:"material",pdf_base64:"JVBERi0xLjQ="}];x.counts.academy_materials=1;
 const archive=await backup.encrypt(x,pass);const decoded=await backup.decrypt(archive,pass);
 assert.equal(decoded.records.academy_materials[0].pdf_base64,"JVBERi0xLjQ=");
 assert.ok(backup.inspect(decoded).groups.some(g=>g.name==="Apostilas privadas"&&g.count===1));
});

test("backup v7 inclui vendas, parcelas e recebimentos sem perder grupos anteriores",async()=>{
 const x=complete();x.schemaVersion=7;
 for(const name of ["receipts","phone_identities","recurring_moves","customer_details","customer_balance_events","customer_inspiration_uploads","customer_inspiration_favorites","portal_acknowledgments","portal_product_events","academy_courses","academy_modules","academy_lessons","academy_enrollments","academy_progress","academy_comments","academy_materials","academy_certificates","academy_sales","academy_installments","academy_payments"]){x.records[name]=[];x.counts[name]=0}
 x.records.academy_sales=[{id:"s"}];x.counts.academy_sales=1;
 const decoded=await backup.decrypt(await backup.encrypt(x,pass),pass);
 assert.equal(backup.inspect(decoded).groups.length,29);
 assert.ok(backup.compare(decoded,x).identical);
});

test("backup v8 mantém os ajustes e verifica integridade",async()=>{
 const x=complete();x.schemaVersion=8;
 for(const name of ["receipts","phone_identities","recurring_moves","customer_details","customer_balance_events","customer_inspiration_uploads","customer_inspiration_favorites","portal_acknowledgments","portal_product_events","academy_courses","academy_modules","academy_lessons","academy_enrollments","academy_progress","academy_comments","academy_materials","academy_certificates","academy_sales","academy_installments","academy_payments","academy_payment_adjustments"]){x.records[name]=[];x.counts[name]=0}
 x.records.academy_payment_adjustments=[{id:"a",payment_id:"p",kind:"refund",amount:30}];x.counts.academy_payment_adjustments=1;
 const decoded=await backup.decrypt(await backup.encrypt(x,pass),pass);
 assert.equal(backup.inspect(decoded).groups.length,30);assert.ok(backup.compare(decoded,x).identical);
});

test("backup v9 inclui bytes dos comprovantes e rejeita adulteração",async()=>{
 const x=complete();x.schemaVersion=9;
 for(const name of ["receipts","phone_identities","recurring_moves","customer_details","customer_balance_events","customer_inspiration_uploads","customer_inspiration_favorites","portal_acknowledgments","portal_product_events","academy_courses","academy_modules","academy_lessons","academy_enrollments","academy_progress","academy_comments","academy_materials","academy_certificates","academy_sales","academy_installments","academy_payments","academy_payment_adjustments","finance_evidence","finance_export_events"]){x.records[name]=[];x.counts[name]=0}
 const bytes=Buffer.from("%PDF-1.4\nfixture"),hash=require("node:crypto").createHash("sha256").update(bytes).digest("hex");
 x.records.finance_evidence=[{id:"doc",status:"ready",object_present:true,file_size:bytes.length,sha256:hash,content_base64:bytes.toString("base64")}];x.counts.finance_evidence=1;
 x.records.finance_export_events=[{id:"event",action:"prepared"}];x.counts.finance_export_events=1;
 const decoded=await backup.decrypt(await backup.encrypt(x,pass),pass);
 assert.equal(backup.inspect(decoded).groups.length,32);assert.ok(backup.compare(decoded,x).identical);
 const broken=JSON.parse(JSON.stringify(x));broken.records.finance_evidence[0].sha256="0".repeat(64);
 await assert.rejects(backup.encrypt(broken,pass),/integridade divergente/);
 delete broken.records.finance_evidence[0].content_base64;await assert.rejects(backup.encrypt(broken,pass),/inválido/);
});

test("backup v10 preserva histórico de mensagens e relatórios com comprovantes verificados",async()=>{
 const x=complete();x.schemaVersion=10;
 for(const name of ["receipts","phone_identities","recurring_moves","customer_details","customer_balance_events","customer_inspiration_uploads","customer_inspiration_favorites","portal_acknowledgments","portal_product_events","academy_courses","academy_modules","academy_lessons","academy_enrollments","academy_progress","academy_comments","academy_materials","academy_certificates","academy_sales","academy_installments","academy_payments","academy_payment_adjustments","finance_evidence","finance_export_events","relationship_notices","relationship_daily_reports","relationship_daily_config","email_outbox","email_test_outbox"]){x.records[name]=[];x.counts[name]=0}
 const bytes=Buffer.from("%PDF-1.4\nfixture"),hash=require("node:crypto").createHash("sha256").update(bytes).digest("hex");
 x.records.finance_evidence=[{id:"doc",status:"ready",object_present:true,file_size:bytes.length,sha256:hash,content_base64:bytes.toString("base64")}];x.counts.finance_evidence=1;
 x.records.finance_export_events=[{id:"event",action:"prepared"}];x.counts.finance_export_events=1;
 x.records.relationship_notices=[{id:"notice",read_at:"2026-12-21T10:00:00Z"}];x.counts.relationship_notices=1;
 x.records.relationship_daily_config=[{id:"1",enabled:true}];x.counts.relationship_daily_config=1;
 const decoded=await backup.decrypt(await backup.encrypt(x,pass),pass);
 assert.equal(backup.inspect(decoded).groups.length,37);assert.ok(backup.compare(decoded,x).identical);
 const broken=JSON.parse(JSON.stringify(x));broken.records.finance_evidence[0].sha256="0".repeat(64);
 await assert.rejects(backup.encrypt(broken,pass),/integridade divergente/);
 delete broken.records.finance_evidence[0].content_base64;await assert.rejects(backup.encrypt(broken,pass),/inválido/);
});
