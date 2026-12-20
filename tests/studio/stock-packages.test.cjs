"use strict";
const {test}=require("node:test"),assert=require("node:assert/strict"),fs=require("node:fs"),path=require("node:path");
const source=fs.readFileSync(path.join(__dirname,"../../client/public/studio/rules.js"),"utf8");
const ruleModule={exports:{}};new Function("module","exports",source)(ruleModule,ruleModule.exports);const R=ruleModule.exports;
const today="2026-12-20";let seq=0;const id=()=>`pkg-fixture-${++seq}`;
const state=()=>({settings:{loyalty:false,start:"09:00",end:"18:00"},stock:[{id:"p",name:"Gel",pack:10,measure:"g",cost:20,sealed:0,open:0,min:1,usage:2}],stockPackages:[],clients:[{id:"c",name:"Cliente fictícia",cashback:0,noshow:0}],services:[{id:"s",name:"Serviço",price:50,duration:60,recipe:"p:15",active:true}],appointments:[{id:"a",client:"c",service:"s",date:today,time:"09:00",duration:60,price:50,status:"Confirmado",extras:0}],movements:[],ledger:[],kits:[],shopping:{}});
const activate=s=>R.activateTracking(s,"p",{id,today});
const buy=(s,{lot,expiry,total,qty=1,date=today})=>R.registerPurchase(s,{product:"p",qty,total,date,lot,expiry},{method:"Pix",id,today});
test("ativação preserva saldo físico, custo e histórico sem inventar lote ou validade",()=>{
 const s=state();s.stock[0].sealed=2;s.stock[0].open=3;
 const a=activate(s);
 assert.equal(a.stock[0].trackPackages,true);assert.equal(a.stock[0].sealed,2);assert.equal(a.stock[0].open,3);
 assert.equal(a.stockPackages.length,3);assert.equal(a.stockPackages.filter(x=>x.status==="open")[0].remaining,3);
 assert.ok(a.stockPackages.every(x=>x.lot===""&&x.expiry===null&&x.purchaseId===null));
 assert.equal(a.ledger.length,0);assert.equal(a.movements.length,0);assert.equal(R.stockValue(a,a.stock[0]),46);
 assert.equal(s.stock[0].trackPackages,undefined);
});
test("compra registra cada embalagem e consumo usa validade prioritária e custo real por lote",()=>{
 let s=activate(state());
 s=buy(s,{lot:"mais distante",expiry:"2027-01-01",total:20});
 s=buy(s,{lot:"primeiro",expiry:"2026-12-25",total:30});
 assert.equal(s.stock[0].sealed,2);assert.equal(s.stockPackages.length,2);assert.equal(s.ledger.length,2);
 assert.equal(s.stockPackages[0].purchaseId,s.movements[0].purchaseId);
 const done=R.completeAppointment(s,"a",{today,id,method:"Pix"});
 const first=done.stockPackages.find(x=>x.lot==="primeiro"),second=done.stockPackages.find(x=>x.lot==="mais distante");
 assert.equal(first.status,"empty");assert.equal(first.remaining,0);assert.equal(second.status,"open");assert.equal(second.remaining,5);
 assert.equal(done.stock[0].sealed,0);assert.equal(done.stock[0].open,5);assert.equal(done.appointments[0].cost,40);
 assert.equal(done.movements.filter(x=>x.type==="Baixa").map(x=>x.packageId).join(","),first.id+","+second.id);
 assert.equal(s.stockPackages.every(x=>x.status==="sealed"),true);
});
test("vencidos não contam para autonomia, não são abertos e descarte fica auditado sem saída de caixa",()=>{
 let s=activate(state());
 s=buy(s,{lot:"vencido",expiry:"2026-12-19",total:20,date:"2026-12-10"});
 assert.equal(R.usableStock(s,s.stock[0],today),0);
 assert.throws(()=>R.openTrackedPackage(s,"p",{id,today}),/validade/);
 assert.throws(()=>R.completeAppointment(s,"a",{today,id,method:"Pix"}),/Saldo válido insuficiente/);
 assert.throws(()=>R.discardPackage(s,s.stockPackages[0].id,"",{today,id}),/motivo/);
 const d=R.discardPackage(s,s.stockPackages[0].id,"Validade",{today,id});
 assert.equal(d.stockPackages[0].status,"discarded");assert.equal(d.stock[0].sealed,0);assert.equal(d.ledger.length,s.ledger.length);
 assert.equal(d.movements.at(-1).qty,-10);assert.equal(d.movements.at(-1).packageId,s.stockPackages[0].id);
 assert.throws(()=>R.discardPackage(d,d.stockPackages[0].id,"Outra",{today,id}),/sem saldo/);
});
test("embalagem aberta tem prioridade; se vencer, exige descarte antes de nova abertura",()=>{
 let s=activate(state());
 s=buy(s,{lot:"vence hoje",expiry:today,total:15});
 s=R.openTrackedPackage(s,"p",{id,today});
 s=buy(s,{lot:"nova",expiry:"2027-01-01",total:25,qty:2});
 assert.throws(()=>R.completeAppointment(s,"a",{today:"2026-12-21",id,method:"Pix"}),/aberta vencida/);
 assert.throws(()=>R.openTrackedPackage(s,"p",{today:"2026-12-21",id}),/Já existe/);
 s=R.discardPackage(s,s.stockPackages[0].id,"Venceu",{today:"2026-12-21",id});
 const done=R.completeAppointment(s,"a",{today:"2026-12-21",id,method:"Pix"});
 assert.equal(done.appointments[0].cost,18.75);assert.equal(done.stock[0].open,5);
});
test("bloqueia data de validade anterior à compra, compra futura e lote demasiado longo",()=>{
 const s=activate(state());
 assert.throws(()=>buy(s,{lot:"A",expiry:"2026-12-19",total:20}),/Validade/);
 assert.throws(()=>buy(s,{lot:"A",expiry:"2027-01-01",total:20,date:"2026-12-21"}),/futura/);
 assert.throws(()=>buy(s,{lot:"A".repeat(101),total:20}),/lote/);
});
