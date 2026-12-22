"use strict";
const {test}=require("node:test"),assert=require("node:assert/strict");
const fs=require("node:fs"),os=require("node:os"),path=require("node:path"),vm=require("node:vm");
const {webcrypto,createHash}=require("node:crypto"),{DatabaseSync}=require("node:sqlite");
const {createRecoveryDatabase,readRecoveryRecord}=require("../../scripts/pintart-backup-sqlite.cjs");
const ctx={window:{},crypto:webcrypto,TextEncoder,TextDecoder,Uint8Array,btoa,atob,Date,JSON,Error,Number,Array};
vm.runInNewContext(fs.readFileSync(path.join(__dirname,"../../client/public/studio/backup.js"),"utf8"),ctx);
const backup=ctx.window.StudioBackup;
const keys=["audit","automation_alerts","cashback_requests","customer_access","customer_access_events","financial_month_events","portal_changes","portal_requests","portal_waitlist","receipts","phone_identities","recurring_moves","customer_details","customer_balance_events","customer_inspiration_uploads","customer_inspiration_favorites","portal_acknowledgments","portal_product_events","academy_courses","academy_modules","academy_lessons","academy_enrollments","academy_progress","academy_comments","academy_materials","academy_certificates","academy_sales","academy_installments","academy_payments","academy_payment_adjustments","finance_evidence","finance_export_events","relationship_notices","relationship_daily_reports","relationship_daily_config","email_outbox","email_test_outbox"];
const plain=x=>JSON.parse(JSON.stringify(x));
const password="uma-senha-ficticia-de-ensaio";
function fixture(){
 const records=Object.fromEntries(keys.map(k=>[k,[{id:k+"-fixture",client_id:"c",fixture:true}]]));
 records.audit=[{version:42,fixture:true}];
 records.portal_requests=[{id:"r",client_id:"c",service_id:"s",appointment_id:"a"}];
 records.portal_waitlist=[{id:"w",client_id:"c",service_id:"s",request_id:"r"}];
 records.portal_changes=[{id:"change",client_id:"c",appointment_id:"a"}];
 records.cashback_requests=[{id:"cash",client_id:"c",appointment_id:"a"}];
 records.customer_access_events=[{id:"9007199254740993",client_id:"c"}];
 records.academy_materials=[{id:"material",pdf_base64:"JVBERi0xLjQ="}];
 records.customer_inspiration_uploads=[{id:"foto",client_id:"c",photo_base64:"/9j/2Q=="}];
 const content=Buffer.from("%PDF-1.4\nCOMPROVANTE FICTICIO");
 records.finance_evidence=[{id:"file",status:"ready",object_present:true,file_size:content.length,sha256:createHash("sha256").update(content).digest("hex"),content_base64:content.toString("base64")}];
 records.relationship_daily_config=[{id:"1",enabled:true,report_at:"18:30",email_enabled:true,email_recipient:"example@example.invalid"}];
 records.relationship_notices=[{id:"message",client_id:"c",read_at:"2026-12-21T12:00:00Z"},{id:"second",client_id:"c",read_at:null}];
 records.email_test_outbox=[]; // Also recover empty groups, not just populated ones.
 return {scope:"operational",source:"cloud",schemaVersion:10,version:42,capturedAt:"2026-12-21T12:00:00Z",payload:{clients:[{id:"c",name:"Cliente fictícia"}],services:[{id:"s"}],appointments:[{id:"a"}],stock:[],ledger:[{id:"l",value:12.34}],settings:{studio:"Pintart ensaio",weekHours:[1,2,3]},rules:[{id:"r1",on:true}]},records,counts:Object.fromEntries(Object.entries(records).map(([name,rows])=>[name,rows.length]))};
}
function temporary(t){
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),"pintart-test-"));
 t.after(()=>fs.rmSync(dir,{recursive:true,force:true}));
 return path.join(dir,"restore.sqlite");
}
test("reconstitui um arquivo operacional v10 criptografado em SQLite, com todas as 37 coleções, anexos e ordenação",async t=>{
 const file=temporary(t),data=fixture(),sealed=await backup.encrypt(data,password);
 const record=plain(await backup.decrypt(sealed,password));
 const result=createRecoveryDatabase(record,file);
 assert.equal(result.groups,37);assert.equal(result.records,Object.values(data.records).flat().length);
 assert.deepEqual(readRecoveryRecord(file),record);
 if(process.platform!=="win32")assert.equal(fs.statSync(file).mode&0o777,0o600);
 const db=new DatabaseSync(file,{readOnly:true});
 try{
  const row=db.prepare("SELECT value_json FROM recovery_rows WHERE group_name=? AND seq=0").get("finance_evidence");
  const restored=JSON.parse(row.value_json);
  assert.equal(createHash("sha256").update(Buffer.from(restored.content_base64,"base64")).digest("hex"),data.records.finance_evidence[0].sha256);
  assert.equal(db.prepare("SELECT expected_count FROM recovery_groups WHERE name=?").get("email_test_outbox").expected_count,0);
 }finally{db.close()}
});
test("não substitui um arquivo preexistente",t=>{
 const file=temporary(t);fs.writeFileSync(file,"original");
 assert.throws(()=>createRecoveryDatabase(fixture(),file),/EEXIST/);
 assert.equal(fs.readFileSync(file,"utf8"),"original");
});
test("detecta perda de registro e adulteração de conteúdo da cópia local",t=>{
 const file=temporary(t);createRecoveryDatabase(fixture(),file);
 const db=new DatabaseSync(file);
 try{db.prepare("UPDATE recovery_rows SET value_json=? WHERE group_name=? AND seq=0").run('{"id":"alterado"}',"relationship_notices")}finally{db.close()}
 assert.throws(()=>readRecoveryRecord(file),/difere do manifesto/);
});
test("inventário incompleto não deixa cópia parcial no destino",t=>{
 const file=temporary(t),data=fixture();data.counts.finance_evidence=2;
 assert.throws(()=>createRecoveryDatabase(data,file),/incompleto/);assert.equal(fs.existsSync(file),false);
});
test("mantém compatibilidade com backup gerencial antigo e dados locais não sincronizados",async t=>{
 const file=temporary(t),record=plain(await backup.decrypt(await backup.encrypt({source:"unsynced",version:null,payload:{clients:[{name:"fictícia"}],services:[],appointments:[],stock:[],ledger:[],settings:{studio:"ensaios"}}},password),password));
 assert.deepEqual(createRecoveryDatabase(record,file),{groups:0,records:0});
 assert.deepEqual(readRecoveryRecord(file),record);
});
test("comando de conferência local não exibe conteúdo pessoal",t=>{
 const file=temporary(t);createRecoveryDatabase(fixture(),file);
 const cli=path.join(__dirname,"../../scripts/pintart-backup-recover.cjs");
 const checked=require("node:child_process").spawnSync(process.execPath,[cli,"--verify-sqlite",file],{encoding:"utf8"});
 assert.equal(checked.status,0);assert.match(checked.stdout,/Coleções: 37/);
 assert.doesNotMatch(checked.stdout,/Cliente fictícia|example@example.invalid|COMPROVANTE/);
});

function dailyFixture(){
 const data=fixture();data.schemaVersion=11;
 const report=data.records.relationship_daily_reports[0];
 Object.assign(report,{report_date:"2026-12-21",source_version:42});
 data.records.relationship_daily_pdf=[{report_id:report.id,created_at:"2026-12-21T20:00:00Z",snapshot:{format:"attendance_pdf",from:report.report_date,to:report.report_date,version:42,payload:{appointments:[{id:"a",client_name:"Cliente fictícia",service_name:"Manutenção",price:12.34,payments:[{method:"Pix",amount:12.34}]}],ledger:[{amount:12.34}],receipts:[{receipt_no:"9007199254740993",amount:12.34}]}}}];
 data.counts.relationship_daily_pdf=1;
 return data;
}
test("v11 preserva a projeção histórica do PDF na recuperação SQLite e suporta o v10",async t=>{
 const file=temporary(t),data=dailyFixture(),sealed=await backup.encrypt(data,password);
 const record=plain(await backup.decrypt(sealed,password));
 assert.equal(backup.inspect(record).groups.length,38);
 assert.deepEqual(readRecoveryRecordAfterWrite(record,file),record);
 assert.equal(backup.compare(record,data).identical,true);
 const old=fixture(),oldRecord=plain(await backup.decrypt(await backup.encrypt(old,password),password));
 assert.ok(backup.inspect(oldRecord).warnings.some(w=>w.includes("projeção histórica")));
 assert.equal(backup.compare(oldRecord,data).identical,false);
});
function readRecoveryRecordAfterWrite(record,file){
 const result=createRecoveryDatabase(record,file);assert.equal(result.groups,38);
 return readRecoveryRecord(file);
}
test("v11 rejeita resumo órfão, data, versão, duplicação ou conteúdo incompatível",async()=>{
 for(const mutate of [
  x=>{x.records.relationship_daily_pdf[0].report_id="inexistente"},
  x=>{x.records.relationship_daily_pdf[0].snapshot.from="2026-12-20"},
  x=>{x.records.relationship_daily_pdf[0].snapshot.version=41},
  x=>{x.records.relationship_daily_pdf[0].snapshot.payload.receipts=null},
  x=>{x.records.relationship_daily_pdf.push(x.records.relationship_daily_pdf[0]);x.counts.relationship_daily_pdf=2}
 ]){
  const x=dailyFixture();mutate(x);
  await assert.rejects(backup.encrypt(x,password),/resumo diário|duplicado/);
 }
});
