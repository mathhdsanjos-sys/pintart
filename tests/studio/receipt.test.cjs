"use strict";
const {test}=require("node:test"),assert=require("node:assert/strict"),fs=require("node:fs"),path=require("node:path");
const dir=path.join(__dirname,"../../client/public/studio"),ctx={TextEncoder,Uint8Array,Intl,Date};require("node:vm").runInNewContext(fs.readFileSync(path.join(dir,"receipt.js"),"utf8"),ctx);const R=ctx.StudioReceipts;
const sample={receipt_no:"12",client_name:"Joana Fictícia",service_name:"Manutenção em gel",amount:125.5,payment_date:"2026-12-20",service_date:"2026-12-19",payment_method:"Pix",issuer_name:"Pintart Esmalteria",issuer_professional:"Raquel",issuer_document:"",note:"Serviço realizado conforme combinado.",issued_at:"2026-12-20T12:00:00Z"};
test("receipt renders its issuance snapshot and official JPEG in valid PDF structure",()=>{
 const pdf=R.buildPdf(sample,new Uint8Array(fs.readFileSync(path.join(dir,"logo-pintart-pdf.jpg")))),str=Buffer.from(pdf).toString("latin1");
 assert.match(str,/^%PDF-1\.4/);assert.match(str,/\/Width 720 \/Height 540/);assert.match(str,/\/DCTDecode/);assert.match(str,/%%EOF/);
 const xref=Number(str.match(/startxref\n(\d+)/)[1]);assert.equal(str.slice(xref,xref+4),"xref");
 const offsets=str.slice(xref).match(/\d{10} 00000 n/g);offsets.forEach((v,i)=>assert.equal(str.slice(Number(v.slice(0,10)),Number(v.slice(0,10))+7),(i+1)+" 0 obj"));
 assert.equal(R.number(sample),"PT-000012");assert.match(R.summary(sample),/R\$ 125,50/);assert.match(R.summary(sample),/Manutenção/);
});
test("receipt message destinations are precise, consent-gated, escape text, and refuse canceled receipts",()=>{
 const c={email:"cliente@example.invalid",phone:"+5547999999999",consent:true};
 assert.match(R.draft(sample,c,"email"),/^mailto:cliente%40example.invalid\?/);
 assert.match(R.draft(sample,c,"whatsapp"),/^https:\/\/wa.me\/5547999999999\?text=/);
 assert.throws(()=>R.draft(sample,{...c,consent:false},"whatsapp"),/autorização/);
 assert.throws(()=>R.draft(sample,{...c,email:"a@example.invalid?bcc=x"},"email"),/Canal/);
 assert.throws(()=>R.draft({...sample,voided_at:"2026-12-20"},c,"email"),/cancelado/);
});
test("notes up to the form limit fit PDF with typical names and void marker",()=>{
 assert.doesNotThrow(()=>R.buildPdf({...sample,note:"Informação ".repeat(54),voided_at:"2026-12-20",void_reason:"Dados divergentes."},new Uint8Array(fs.readFileSync(path.join(dir,"logo-pintart-pdf.jpg")))));
});
