const {test}=require('node:test'),assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const Report=require('../../client/public/studio/attendance-report.js');
const A=require('../../client/public/studio/accounting.js');
const fn=path.join(__dirname,'../../supabase/functions/pintart-accounting-email');
const from='2026-12-01',to='2026-12-31';
const entry=(date,method,amount,extra={})=>({id:date+method,date,method,amount,type:'Entrada',status:'Pago',...extra});
const example={format:'attendance_pdf',version:2,from,to,export_id:'11111111-1111-4111-8111-111111111111',attachments:[],payload:{appointments:[
 {id:'a2',completedAt:'2026-12-05',date:'2026-12-05',time:'16:00',client_name:'Cliente B — fictícia',service_name:'Manutenção',price:120,cashbackDiscount:20,payments:[entry('2026-11-29','Pix',30,{kind:'advance'}),entry('2026-12-05','Misto',70,{payments:[{method:'Cartão',amount:40},{method:'Dinheiro',amount:30}]}),entry('2026-12-08','Pix',5,{type:'Saída',kind:'refund'})]},
 {id:'a1',completedAt:'2026-12-05',date:'2026-12-05',time:'09:00',client_name:'Cliente A — fictícia',service_name:'Esmaltação',price:50,payments:[entry('2026-12-05','Pix',50,{status:'Pendente'})]},
 {id:'a0',completedAt:'2026-11-30',date:'2026-11-30',time:'10:00',client_name:'Excluir',price:10,payments:[]}
 ],ledger:[entry('2026-12-05','Misto',70),entry('2026-12-05','Pix',50,{status:'Pendente'}),entry('2026-12-08','Pix',5,{type:'Saída'}),entry('2026-12-02','Dinheiro',15,{type:'Saída'}),entry('2026-11-29','Pix',30)]}};
test('order by completion date and time; mixed payments, prior advance, refund, pending and separate cash totals',()=>{
 const r=Report.summarize(example);
 assert.deepEqual(r.rows.map(x=>x.id),['a1','a2']);
 assert.equal(r.rows[1].net,10000);assert.equal(r.rows[1].received,10000);assert.equal(r.rows[1].refunded,500);
 assert.match(r.rows[1].payments[0],/Sinal.*Pix/);assert.match(r.rows[1].payments[1],/Cartão.*Dinheiro/);
 assert.equal(r.totals.completed,2);assert.equal(r.totals.net,15000);assert.equal(r.totals.received,7000);assert.equal(r.totals.paid,2000);assert.equal(r.totals.receivable,5000);assert.equal(r.totals.balance,5000);
 assert.equal(r.totals.linkedPaid,10000);assert.equal(r.totals.linkedRefund,500);
});
test('PDF is valid ASCII syntax with multipage content, and does not interpolate text as PDF commands',()=>{
 const data=structuredClone(example);data.payload.appointments=Array.from({length:50},(_,i)=>({...data.payload.appointments[0],id:String(i),client_name:'Cliente Fictícia ) endobj '+i,service_name:'W'.repeat(200)}));
 const bytes=Report.build(data),s=Buffer.from(bytes).toString();
 assert.ok(s.startsWith('%PDF-1.4'));assert.match(s,/\/Count \d+/);assert.ok(Number(s.match(/\/Count (\d+)/)[1])>1);
 assert.doesNotMatch(s,/Cliente Fictícia/);assert.ok(s.endsWith('%%EOF\n'));
 const start=Number(s.match(/startxref\n(\d+)/)[1]);assert.equal(s.slice(start,start+4),'xref');
});
test('empty period and invalid amount',()=>{
 const empty={...example,payload:{appointments:[],ledger:[]}};assert.equal(Report.summarize(empty).totals.balance,0);assert.ok(Report.build(empty).length>100);
 assert.throws(()=>Report.summarize({...example,payload:{appointments:[{...example.payload.appointments[0],price:-1}],ledger:[]}}));
});
test('production mail sends only one verified PDF, no storage or ZIP; rejects old frontend and arbitrary content',async()=>{
 const {sendReport}=await import(path.join(fn,'send-report.mjs'));
 const input={format:'attendance_pdf',confirmed:true,month:'2026-12',version:2,expected_email:'contador@example.com'},sent=[],eid='22222222-2222-4222-8222-222222222222',mid='33333333-3333-4333-8333-333333333333';
 const api={account:async(action,args)=>action==='authorize'?{ok:true,recipient:input.expected_email}:{id:mid,status:'sending',send:true,recipient:input.expected_email},finance:async(action,args)=>action==='prepare'?(assert.equal(args.format,'attendance_pdf'),example):{id:eid,action:'generated',metadata:{artifact_sha256:args.sha256,artifact_bytes:args.size}},read:()=>{throw Error('Storage forbidden')},send:async p=>{sent.push(p);return {status:201}},finish:async()=>({ok:true})};
 const result=await sendReport(input,api);assert.equal(result.status,'accepted');assert.equal(sent.length,1);
 assert.equal(sent[0].attachment.length,1);assert.match(sent[0].attachment[0].name,/\.pdf$/);assert.deepEqual(Buffer.from(sent[0].attachment[0].content,'base64'),Buffer.from(Report.build(example)));
 const old={...input};delete old.format;await assert.rejects(sendReport(old,api));await assert.rejects(sendReport({...input,attachment:'not allowed'},api));
 assert.equal(sent.length,1);
 assert.equal(fs.readFileSync(path.join(fn,'attendance-report.mjs'),'utf8'),fs.readFileSync(path.join(__dirname,'../../client/public/studio/attendance-report.js'),'utf8')+'\nexport default globalThis.StudioAttendanceReport;\n');
});
test('single report lists receipts separately, no duplication of income or access to private notes',()=>{
 const data=structuredClone(example);
 data.payload.receipts=[
  {receipt_no:'9223372036854775000',payment_date:'2026-12-05',client_name:'Cliente B',service_name:'Manutenção',amount:100,payment_method:'Pix',voided:true,note:'SECRET NOTE',issuer_document:'SECRET DOC'},
  {receipt_no:'1',payment_date:'2026-12-05',client_name:'Cliente A',service_name:'Esmaltação',amount:50,payment_method:'Dinheiro',voided:false},
  {receipt_no:'2',payment_date:'2026-11-01',amount:1000}
 ];
 const r=Report.summarize(data);
 assert.deepEqual(r.receipts.map(x=>x.number),['PT-000001','PT-9223372036854775000']);
 assert.equal(r.totals.net,15000);assert.equal(r.totals.received,7000);assert.equal(r.receipts[1].voided,true);
 const pdf=Buffer.from(Report.build(data)).toString();
 assert.ok(pdf.includes(Buffer.from('Recibos registrados no período','latin1').toString('hex')));
 assert.ok(!pdf.includes(Buffer.from('SECRET NOTE').toString('hex')));
 assert.ok(!pdf.includes(Buffer.from('SECRET DOC').toString('hex')));
});
