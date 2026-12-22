const {test}=require('node:test'),assert=require('node:assert/strict');
const fs=require('node:fs'),path=require('node:path');
const load=()=>import(path.join(__dirname,'../../supabase/functions/pintart-email-dispatch/attachment-test.mjs'));
const payload={to:[{email:'pintartesmalteriaa@gmail.com'}],tags:['pintart-attachment-test']};
const item={attachment_test:true,attachment_test_round:2,payload};
test('synthetic validation generates receipt and detailed report PDFs only',async()=>{
 const {prepareAttachmentTest,syntheticAttendance}=await load(),msg=await prepareAttachmentTest(item);
 assert.equal(msg.attachment.length,2);
 assert.match(msg.subject,/TESTE FICTÍCIO/);
 for(const f of msg.attachment){assert.match(f.name,/^TESTE-FICTICIO-.*\.pdf$/);const b=Buffer.from(f.content,'base64');assert.equal(b.subarray(0,5).toString(),'%PDF-');assert.ok(b.length>100);}
 const r=require('../../client/public/studio/attendance-report.js').summarize(syntheticAttendance());
 assert.deepEqual(r.rows.map(x=>x.time),['09:00','14:00']);
 assert.equal(r.totals.received,15035);assert.match(r.rows[1].payments[0],/Dinheiro.*Cartão/);
 assert.equal(fs.readFileSync(path.join(__dirname,'../../supabase/functions/pintart-email-dispatch/attendance-report.mjs'),'utf8'),fs.readFileSync(path.join(__dirname,'../../supabase/functions/pintart-accounting-email/attendance-report.mjs'),'utf8'));
});
test('no arbitrary attachment, old round, additional recipient or other mailbox',async()=>{
 const {prepareAttachmentTest}=await load();
 for(const bad of [{...item,payload:{...payload,to:[{email:'other@example.com'}]}},{...item,attachment_test:false},{...item,attachment_test_round:1},{...item,payload:{...payload,cc:['other@example.com']}},{...item,payload:{...payload,attachment:[]}}, {...item,payload:{...payload,to:[...payload.to,...payload.to]}}])await assert.rejects(prepareAttachmentTest(bad));
});
test('combined synthetic mail contains exactly one PDF with both sections',async()=>{
 const {prepareAttachmentTest}=await load(),msg=await prepareAttachmentTest({...item,attachment_test_round:3});
 assert.equal(msg.attachment.length,1);assert.equal(msg.attachment[0].name,'TESTE-FICTICIO-resumo-e-recibos.pdf');
 const pdf=Buffer.from(msg.attachment[0].content,'base64').toString();
 assert.ok(pdf.includes(Buffer.from('Recibos registrados no período','latin1').toString('hex')));
 assert.ok(pdf.includes(Buffer.from('Resumo detalhado de atendimentos').toString('hex')));
});
