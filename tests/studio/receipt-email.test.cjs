"use strict";
const {test}=require('node:test'), assert=require('node:assert/strict'), fs=require('node:fs'), path=require('node:path');
const root=path.join(__dirname,'../..'), worker=path.join(root,'supabase/functions/pintart-email-dispatch');
const web=path.join(root,'client/public/studio');
const webReceipt=require(path.join(web,'receipt.js'));
const sample={receipt_no:'42',client_name:'Cliente Fictícia',service_name:'Manutenção em gel',issuer_name:'Pintart Esmalteria',issuer_professional:'Profissional Fictícia',issuer_document:'',service_date:'2026-12-18',payment_date:'2026-12-18',amount:125.50,payment_method:'Pix',note:'Teste de documento.',issued_at:'2026-12-18T15:00:00Z'};
const p={sender:{email:'studio@example.invalid'},to:[{email:'cliente@example.invalid'}],subject:'Recibo',textContent:'Segue o PDF.',tags:['pintart-recibo']};
const load=()=>import(path.join(worker,'receipt-attachment.mjs'));
test('server receipt attachment is identical to the client-generated branded PDF',async()=>{
 const {prepareEmailPayload}=await load();
 const result=prepareEmailPayload({payload:p,receipt_pdf:sample});
 assert.equal(result.attachment.length,1);
 assert.equal(result.attachment[0].name,'recibo-PT-000042.pdf');
 assert.deepEqual(Buffer.from(result.attachment[0].content,'base64'),Buffer.from(webReceipt.buildPdf(sample,new Uint8Array(fs.readFileSync(path.join(web,'logo-pintart-pdf.jpg'))))));
 assert.equal(result.to,p.to);assert.equal(result.textContent,p.textContent);
 assert.equal(p.attachment,undefined);
});
test('existing reminder/report/test payloads pass unchanged',async()=>{
 const {prepareEmailPayload}=await load();
 for(const tag of ['pintart-test','pintart-lembrete']){
  const payload={...p,tags:[tag]};
  assert.equal(prepareEmailPayload({payload}),payload);
 }
});
test('receipt sends fail closed without an exact server snapshot',async()=>{
 const {prepareEmailPayload}=await load();
 for(const r of [null,{}, {...sample,voided_at:'2026-12-21'}, {...sample,receipt_no:'../../fake'}, {...sample,amount:-1}, {...sample,issued_at:'bad'}]){
  assert.throws(()=>prepareEmailPayload({payload:p,receipt_pdf:r}),/Invalid receipt/);
 }
 assert.throws(()=>prepareEmailPayload({payload:p}),/Invalid receipt/);
 assert.throws(()=>prepareEmailPayload({payload:{...p,to:[...p.to,...p.to]},receipt_pdf:sample}),/Invalid receipt/);
 assert.throws(()=>prepareEmailPayload({payload:{...p,attachment:[{url:'https://example.invalid/doc'}]},receipt_pdf:sample}),/Invalid receipt/);
 assert.throws(()=>prepareEmailPayload({payload:{...p,tags:['pintart-test']},receipt_pdf:sample}),/Unexpected/);
});
test('server renderer and logo cannot drift from the official browser assets',async()=>{
 assert.equal(fs.readFileSync(path.join(worker,'receipt-renderer.mjs'),'utf8'),fs.readFileSync(path.join(web,'receipt.js'),'utf8')+'\nexport default globalThis.StudioReceipts;\n');
 const {default:logo}=await import(path.join(worker,'receipt-logo.mjs'));
 assert.deepEqual(Buffer.from(logo,'base64'),fs.readFileSync(path.join(web,'logo-pintart-pdf.jpg')));
});

test('daily summary uses one combined PDF and only the authorized official inbox',async()=>{
 const {prepareEmailPayload}=await load();
 const Report=require(path.join(web,'attendance-report.js'));
 const payload={...p,to:[{email:'pintartesmalteriaa@gmail.com'}],tags:['pintart-resumo-diario','pintart-resumo-diario-pdf']};
 const snapshot={format:'attendance_pdf',from:'2026-12-21',to:'2026-12-21',version:1,payload:{appointments:[{id:'a',completedAt:'2026-12-21',date:'2026-12-21',time:'10:00',client_name:'Cliente Fictícia',service_name:'Manutenção',price:90,payments:[]}],ledger:[],receipts:[{receipt_no:'12',payment_date:'2026-12-21',client_name:'Cliente Fictícia',service_name:'Manutenção',amount:90,payment_method:'Pix',voided:false}]}};
 const result=prepareEmailPayload({payload,daily_pdf:snapshot});
 assert.equal(result.attachment.length,1);
 assert.equal(result.attachment[0].name,'pintart-resumo-diario-2026-12-21.pdf');
 assert.deepEqual(Buffer.from(result.attachment[0].content,'base64'),Buffer.from(Report.build(snapshot)));
 for(const input of [
   {...payload,to:[{email:'cliente@example.invalid'}]},
   {...payload,bcc:[{email:'outro@example.invalid'}]},
   {...payload,to:[...payload.to,...payload.to]},
   {...payload,attachment:[{url:'https://example.invalid/doc'}]},
 ])assert.throws(()=>prepareEmailPayload({payload:input,daily_pdf:snapshot}),/Invalid daily PDF/);
 assert.throws(()=>prepareEmailPayload({payload,daily_pdf:{...snapshot,to:'2026-12-22'}}),/Invalid daily PDF/);
 assert.throws(()=>prepareEmailPayload({payload}),/Invalid daily PDF/);
 assert.throws(()=>prepareEmailPayload({payload:{...payload,tags:['pintart-resumo-diario']},daily_pdf:snapshot}),/Daily summary requires PDF/);
 assert.throws(()=>prepareEmailPayload({payload,daily_pdf:{...snapshot,payload:{...snapshot.payload,appointments:[]}}}),/Invalid daily PDF/);
});

test('certificate email contains the same completed-course PDF as the portal and no other attachments',async()=>{
 const {prepareEmailPayload}=await load();
 const Academy=require(path.join(web,'academy.js'));
 const cert={student:'Aluna Fictícia',course:'Curso de teste',instructor:'Instrutora Fictícia',hours:2,certificate_text:'Concluiu todas as aulas obrigatórias.',issued_on:'2026-12-22',code:'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'};
 const payload={...p,tags:['pintart-notificacao','academy_certificate'],textContent:'Código: '+cert.code};
 const mail=prepareEmailPayload({payload,certificate_pdf:cert});
 assert.equal(mail.attachment.length,1);
 assert.equal(mail.attachment[0].name,'pintart-certificado-'+cert.code+'.pdf');
 assert.deepEqual(Buffer.from(mail.attachment[0].content,'base64'),Buffer.from(Academy.certificate(cert)));
 assert.equal(mail.to,payload.to);
 for(const invalid of [null,{}, {...cert,code:'PTA-AABBCCDDEEFF11223344'}, {...cert,hours:0}, {...cert,student:''}, {...cert,issued_on:'bad'}])assert.throws(()=>prepareEmailPayload({payload,certificate_pdf:invalid}),/Invalid certificate/);
 for(const invalid of [{...payload,to:[...payload.to,...payload.to]},{...payload,bcc:[]},{...payload,attachment:[{url:'https://example.invalid/file'}]}])assert.throws(()=>prepareEmailPayload({payload:invalid,certificate_pdf:cert}),/Invalid certificate/);
 assert.throws(()=>prepareEmailPayload({payload}),/Invalid certificate/);
 assert.throws(()=>prepareEmailPayload({payload:p,certificate_pdf:cert}),/Unexpected certificate/);
 assert.equal(fs.readFileSync(path.join(worker,'academy-renderer.mjs'),'utf8'),fs.readFileSync(path.join(web,'academy.js'),'utf8')+'\nexport default globalThis.StudioAcademy;\n');
});
