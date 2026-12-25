"use strict";
const {test}=require("node:test"),assert=require("node:assert/strict"),fs=require("node:fs"),path=require("node:path");
const load=name=>fs.readFileSync(path.join(__dirname,"../../client/public/studio",name),"utf8");
const F=new Function(load("fiscal.js")+"\nreturn StudioFiscal;")();
const Rules=new Function(load("rules.js")+"\nreturn StudioRules;")();
test("MEI 2026: limite proporcional, sem assumir regra em outros anos",()=>{
 assert.equal(F.limitFor(F.profile("2026",{regime:"MEI",startMonth:1,limit:999})),81000);
 assert.equal(F.limitFor(F.profile("2026",{regime:"MEI",startMonth:12})),6750);
 assert.equal(F.limitFor(F.profile("2027",{regime:"MEI",startMonth:1})),null);
 assert.equal(F.limitFor(F.profile("2027",{regime:"MEI",startMonth:1,limit:100000})),100000);
 assert.throws(()=>F.profile("2026",{regime:"MEI",startMonth:""}));
});
test("receita fiscal desconhecida é diferente de zero; caixa não vira receita fiscal",()=>{
 const s={fiscalYears:[F.profile("2026",{regime:"MEI",startMonth:11})],ledger:[{type:"Entrada",amount:100,status:"Pago",date:"2026-11-01"}]};
 let r=F.overview(s,"2026","2026-12-20",Rules.monthlyFinance);
 assert.equal(r.gross,null);assert.equal(r.expected,2);assert.equal(r.months[10].cash,100);assert.equal(r.complete,false);
 s.fiscalMonths=[{id:"2026-11",gross:0},{id:"2026-12",gross:1200}];
 r=F.overview(s,"2026","2026-12-20",Rules.monthlyFinance);assert.equal(r.gross,1200);assert.equal(r.known,2);assert.equal(r.complete,true);
 assert.equal(F.overview(s,"2027","2026-12-20",Rules.monthlyFinance).expected,0);
});
test("sugestões somente para 2026; datas anuais e virada de ano",()=>{
 const t=F.suggestions({id:"2026",regime:"MEI",startMonth:12});
 assert.deepEqual(t.map(x=>[x.title,x.due]),[["DAS","2027-01-20"],["DASN-SIMEI","2027-05-31"]]);
 assert.equal(F.suggestions({id:"2026",regime:"Simples Nacional",startMonth:1}).length,25);
 assert.equal(F.suggestions({id:"2027",regime:"MEI",startMonth:1}).length,0);
});
test("simulação usa valor manual, dedução e base mensal; zero não divide",()=>{
 const r=F.simulate({base:10000,rbt:200000,fs:56000,fixed:80,rateA:10,deductA:4000,rateB:12,deductB:0,other:5});
 assert.ok(Math.abs(r.factor-28)<1e-9);assert.equal(r.a.rate,8);assert.equal(r.a.tax,800);assert.equal(r.b.tax,1200);assert.equal(r.fixed,80);assert.equal(r.other,500);
 assert.equal(F.simulate({rbt:0,fs:0,rateA:10,deductA:0}).a.rate,null);
 assert.equal(F.simulate({rbt:100,rateA:10,deductA:11}).a.invalid,true);
 assert.equal(F.simulate({}).fixed,null);assert.throws(()=>F.simulate({base:-1}));assert.throws(()=>F.amount("0.001"));
});

test("chave nacional: evita vínculos duplicados inclusive em referências antigas",()=>{
 const key="1".repeat(50),invoice={key,number:"1",competence:"2026-12-01",gross:50};
 const old=[{id:"a",status:"A conferir",reference:"NFS"+key,note:""}];
 assert.equal(F.referenceKey(old[0].reference),key);
 assert.throws(()=>F.invoiceImportRecord(old,"b",invoice,"2026-12-25"),/outro atendimento/);
 assert.throws(()=>F.invoiceImportRecord([{id:"a",status:"Emitida externamente",reference:"7"}],"a",invoice,"2026-12-25"),/já existe/i);
 const row=F.invoiceImportRecord(old,"a",invoice,"2026-12-25");
 assert.deepEqual(Object.keys(row),["id","status","reference","note","recordedAt"]);
 assert.equal(row.reference,key);assert.equal(row.status,"Emitida externamente");
 assert.match(row.note,/50,00/);
 assert.throws(()=>F.invoiceImportRecord([{id:"a",status:"A conferir",note:"x".repeat(500)}],"a",invoice,"2026-12-25"),/observação/i);
});
test("XML perigoso, vazio ou grande é rejeitado antes de qualquer parsing",()=>{
 const parser=class{constructor(){throw Error("parser não deveria ser executado")}};
 for(const xml of ["","<!DOCTYPE NFSe []><NFSe/>","<!ENTITY x SYSTEM 'file:///a'>","x".repeat(F.maxXmlBytes+1)])assert.throws(()=>F.parseInvoiceXml(xml,parser),/XML vazio, excessivo ou com declaração não permitida/);
});
