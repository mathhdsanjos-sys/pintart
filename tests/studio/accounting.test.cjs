"use strict";
const {test}=require("node:test"),assert=require("node:assert/strict");
const fs=require("node:fs"),path=require("node:path");
const load=name=>{const mod={exports:{}};new Function("module","exports",fs.readFileSync(path.join(__dirname,"../../client/public/studio",name),"utf8"))(mod,mod.exports);return mod.exports};
const A=load("accounting.js"),R=load("rules.js"),X=load("finance-xlsx.js");
const enc=new TextEncoder(),id="11111111-2222-4333-8444-555555555555";
const pdf=enc.encode("%PDF-1.4\nfixture bytes\n%%EOF\n");
async function fixture(overrides={}){
 const meta=await A.describeFile(new File([pdf],"comprovante.pdf",{type:"application/pdf"}));
 return {id,object_key:"evidence/"+id+".pdf",ledger_id:"l1",ledger_date:"2026-12-01",ledger_snapshot:{id:"l1",desc:"=FICTICIO",amount:150},category:"Comprovante",status:"ready",object_present:true,current_status:"alterado",current_date:"2026-12-02",...meta,...overrides};
}
function storedZip(bytes){
 const items=new Map(),b=Buffer.from(bytes);let i=0;
 while(i+30<b.length&&b.readUInt32LE(i)===0x04034b50){
  const size=b.readUInt32LE(i+18),n=b.readUInt16LE(i+26),extra=b.readUInt16LE(i+28),name=b.subarray(i+30,i+30+n).toString("utf8"),start=i+30+n+extra;
  items.set(name,b.subarray(start,start+size));i=start+size;
 }
 return items;
}
const state={ledger:[{id:"l1",date:"2026-12-01",type:"Entrada",amount:150,desc:"=SUM(A1)",cat:"Serviços",method:"Misto",payments:[{method:"Pix",amount:100},{method:"Dinheiro",amount:50}],status:"Pago"}],appointments:[],services:[],fiscalTasks:[{competence:"2026-12",title:"DAS informado",amount:80,status:"A pagar"}],fiscalMonths:[{id:"2026-12",gross:150,source:"Manual"}],fiscalInvoices:[]};
const data=(rows)=>({export_id:"22222222-3333-4444-8555-666666666666",snapshot_hash:"a".repeat(64),version:15,prepared_at:"2026-12-21T12:00:00Z",month_state:"aberto",from:"2026-12-01",to:"2026-12-31",attachments:rows,payload:state,events:[]});
test("comprovantes validam tamanho, assinatura e nome, nunca criam caminho do nome original",async()=>{
 const f=new File([pdf],"../teste.pdf",{type:"application/pdf"});const m=await A.describeFile(f);
 assert.equal(m.file_name,".._teste.pdf");assert.equal(m.sha256,await A.sha256(pdf));
 await assert.rejects(A.describeFile(new File(["<script>"],"fake.pdf",{type:"application/pdf"})),/formato/);
 await assert.rejects(A.describeFile(new File([new Uint8Array(2097153)],"large.pdf",{type:"application/pdf"})),/2 MB/);
 const row=await fixture();assert.equal(A.archivePath(row),"comprovantes/"+id+".pdf");
 assert.throws(()=>A.archivePath({...row,object_key:"../segredo"}),/inválida/);
});
test("pacote contábil preserva bytes do comprovante e relaciona inventário, fiscal, relatório e manifesto",async()=>{
 const row=await fixture(),pending=await fixture({id:"33333333-4444-4555-8666-777777777777",object_key:"evidence/33333333-4444-4555-8666-777777777777.pdf",status:"pending",object_present:false});
 const bytes=await A.buildPackage(data([row,pending]),R,X,async x=>{assert.equal(x.id,id);return pdf});
 const files=storedZip(bytes);
 for(const name of ["resumo.pdf","relatorio.xlsx","relatorio.csv","lancamentos.csv","comprovantes.csv","controle-fiscal.csv","manifesto.json","LEIA-ME.txt",A.archivePath(row)])assert.ok(files.has(name),name);
 assert.deepEqual(files.get(A.archivePath(row)),Buffer.from(pdf));assert.equal(files.has(A.archivePath(pending)),false);
 const manifest=JSON.parse(files.get("manifesto.json").toString());assert.equal(manifest.attachments[0].current_status,"alterado");assert.equal(manifest.attachments[1].archive_path,null);
 for(const f of manifest.file_hashes)assert.equal(f.sha256,await A.sha256(files.get(f.path)));
 assert.match(files.get("lancamentos.csv").toString(),/"'=SUM\(A1\)"/);assert.match(files.get("lancamentos.csv").toString(),/"100,00"/);assert.match(files.get("controle-fiscal.csv").toString(),/DAS informado/);
 assert.equal(files.get("resumo.pdf").subarray(0,8).toString(),"%PDF-1.4");
 assert.ok(storedZip(files.get("relatorio.xlsx")).has("xl/workbook.xml"));
});
test("arquivo ausente, alterado ou duplicado interrompe todo o pacote",async()=>{
 const row=await fixture();
 await assert.rejects(A.buildPackage(data([{...row,object_present:false}]),R,X,async()=>pdf),/ausente|Storage/);
 await assert.rejects(A.buildPackage(data([row]),R,X,async()=>enc.encode("%PDF-1.4\nFAKE")),/integridade/);
 await assert.rejects(A.buildPackage(data([row,row]),R,X,async()=>pdf),/inventário/i);
});
test("documento invalidado permanece no histórico e no ZIP",async()=>{
 const row=await fixture({status:"void",close_reason:"Comprovante incorreto"}),z=storedZip(await A.buildPackage(data([row]),R,X,async()=>pdf));
 assert.ok(z.has(A.archivePath(row)));assert.match(z.get("comprovantes.csv").toString(),/Invalidado.*Comprovante incorreto/s);
});
