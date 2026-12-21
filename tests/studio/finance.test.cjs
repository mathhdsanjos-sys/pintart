"use strict";
const {test}=require("node:test");
const assert=require("node:assert/strict");
const fs=require("node:fs"),path=require("node:path");
const source=fs.readFileSync(path.join(__dirname,"../../client/public/studio/rules.js"),"utf8");
const ruleModule={exports:{}};new Function("module","exports",source)(ruleModule,ruleModule.exports);const R=ruleModule.exports;
const make=()=>({
 clients:[{id:"c",name:"Cliente confidencial"},{id:"b",name:"Outra cliente"}],
 services:[{id:"s",name:"Unhas"},{id:"x",name:"=HYPERLINK(\"https://example.invalid\")"}],
 appointments:[
  {id:"a",status:"Concluído",client:"c",service:"s",date:"2026-11-30",completedAt:"2026-12-01",price:100,cashbackDiscount:20,cost:12.3},
  {id:"b",status:"Concluído",client:"b",service:"x",date:"2026-12-02",completedAt:"2026-12-02",price:50,cashbackDiscount:50,cost:10},
  {id:"c",status:"Confirmado",client:"c",service:"s",date:"2026-12-04",price:99,cost:0},
  {id:"d",status:"Concluído",client:"c",service:"s",date:"2026-12-01",completedAt:"2027-01-01",price:75,cost:5}
 ],
 ledger:[
  {id:"advance",date:"2026-11-30",type:"Entrada",amount:20,status:"Pago",method:"Pix",pixAdvanceFor:"a",cat:"Sinal"},
  {id:"remainder",date:"2026-12-01",type:"Entrada",amount:60,status:"Pago",method:"Pix",appointmentId:"a",cat:"Serviços"},
  {id:"full",date:"2026-12-02",type:"Entrada",amount:0,status:"Pago",method:"Cashback",appointmentId:"b",cat:"Serviços"},
  {id:"refund",date:"2026-12-03",type:"Saída",amount:15,status:"Pago",method:"Pix",pixRefundFor:"other",cat:"Estorno"},
  {id:"pending-pay",date:"2026-12-04",type:"Saída",amount:30.12,status:"A pagar",cat:"Material"},
  {id:"pending-receive",date:"2026-12-05",type:"Entrada",amount:25.99,status:"Pendente",cat:"Outros"},
  {id:"supplier",date:"2026-12-06",type:"Saída",amount:4.21,status:"Pago",cat:"=PERIGO"},
  {id:"now-advance",date:"2026-12-07",type:"Entrada",amount:10,status:"Pago",cat:"Sinal",pixAdvanceFor:"c"}
 ]
});
test("relatório usa data de lançamento para caixa e de conclusão para resultado; não duplica Pix",()=>{
 const state=make(),r=R.monthlyFinance(state,"2026-12");
 assert.deepEqual(r.cash,{received:7000,paid:1921,receivable:2599,payable:3012,advances:1000,refunds:1500,balance:5079});
 assert.deepEqual(r.performance,{count:2,gross:15000,discount:7000,net:8000,cost:2230,margin:5770});
 assert.equal(r.clients.find(x=>x.id==="c").net,8000);
 assert.equal(r.clients.find(x=>x.id==="b").margin,-1000);
 assert.equal(R.monthlyFinance(state,"2026-11").cash.received,2000);
 assert.equal(R.monthlyFinance(state,"2027-01").performance.net,7500);
 assert.equal(R.monthlyFinance(state,"2026-10").performance.count,0);
});
test("exportação mensal usa números brutos em centavos, neutraliza fórmulas e não inclui clientes",()=>{
 const csv=R.monthlyFinanceCSV(R.monthlyFinance(make(),"2026-12"));
 assert.ok(csv.startsWith("\uFEFF"));
 assert.match(csv,/Saldo do caixa";"";"50,79"/);
 assert.match(csv,/"'=PERIGO"/);
 assert.match(csv,/"'=HYPERLINK/);
 assert.match(csv,/"-10,00"/);
 assert.doesNotMatch(csv,/Cliente confidencial|Outra cliente|appointmentId/);
});
test("relatório permite mês vazio e rejeita entradas inválidas",()=>{
 assert.deepEqual(R.monthlyFinance({},"2026-12").performance,{count:0,gross:0,discount:0,net:0,cost:0,margin:0});
 assert.throws(()=>R.monthlyFinance(make(),"2026-13"),/mês válido/);
 assert.throws(()=>R.monthlyFinance(make(),"0000-01"),/mês válido/);
 const state=make();state.appointments[0].cashbackDiscount=101;
 assert.throws(()=>R.monthlyFinance(state,"2026-12"),/Desconto superior/);
});

test("venda de curso entra uma só vez no caixa, saldo pendente e taxa separados",()=>{
 const state={clients:[],services:[],appointments:[],ledger:[
  {id:"p",date:"2026-12-21",type:"Entrada",status:"Pago",amount:40,method:"Misto",payments:[{method:"Pix",amount:25},{method:"Cartão",amount:15}],cat:"Cursos",costCenter:"Cursos",courseSaleId:"sale",courseEntryKind:"paid"},
  {id:"d",date:"2026-12-22",type:"Entrada",status:"Pendente",amount:50,method:"Pix",cat:"Cursos",costCenter:"Cursos",courseSaleId:"sale",courseEntryKind:"due"},
  {id:"f",date:"2026-12-21",type:"Saída",status:"Pago",amount:2,method:"Cartão",cat:"Taxa financeira",costCenter:"Taxas financeiras",courseSaleId:"sale",courseEntryKind:"fee"}
 ]};
 const r=R.monthlyFinance(state,"2026-12");
 assert.equal(r.cash.received,4000);assert.equal(r.cash.receivable,5000);assert.equal(r.cash.paid,200);assert.equal(r.cash.balance,3800);
 assert.equal(r.adjustments.fees,200);assert.equal(r.performance.count,0);assert.equal(r.paymentMethods.find(x=>x.name==="Pix").received,2500);
 assert.equal(r.centers.find(x=>x.name==="Cursos").received,4000);
 assert.equal(R.adjustableReceipt(state.ledger[0]),false);
});

test("reembolso e estorno de curso preservam o recebido original e recuperam taxa sem duplicar caixa",()=>{
 const item=(kind,type,amount,method="Pix")=>({date:"2026-12-21",courseSaleId:"s",courseEntryKind:kind,type,amount,method,status:"Pago"});
 const ledger=[item("paid","Entrada",100),item("fee","Saída",4),item("refund","Saída",30),item("reverse","Saída",10),item("fee_return","Entrada",1),{...item("due","Entrada",40),status:"Pendente"}];
 const r=R.monthlyFinance({ledger},"2026-12");
 assert.equal(r.cash.received,10100);assert.equal(r.cash.paid,4400);assert.equal(r.cash.balance,5700);assert.equal(r.cash.receivable,4000);assert.equal(r.adjustments.fees,300);assert.equal(r.adjustments.refunds,4000);
});
