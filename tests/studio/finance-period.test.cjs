"use strict";
const {test}=require("node:test"),assert=require("node:assert/strict");
const P=require("../../client/public/studio/finance-period.js"),R=require("../../client/public/studio/rules.js");
const anchor="2024-02-29";
for(const [mode,from,to] of [
 ["day","2024-02-29","2024-02-29"],["week","2024-02-26","2024-03-03"],
 ["month","2024-02-01","2024-02-29"],["quarter","2024-01-01","2024-03-31"],
 ["semester","2024-01-01","2024-06-30"],["year","2024-01-01","2024-12-31"],["7d","2024-02-23","2024-02-29"]
])test("período "+mode,()=>assert.deepEqual(P.bounds(mode,anchor),{from,to}));
test("limites do calendário e navegação sem pular fevereiro",()=>{
 assert.deepEqual(P.bounds("week","2026-01-01"),{from:"2025-12-29",to:"2026-01-04"});
 assert.equal(P.shift("month","2024-01-31",1),"2024-02-01");
 assert.equal(P.shift("quarter","2024-01-31",-1),"2023-10-01");
 assert.equal(P.shift("semester","2024-07-31",-1),"2024-01-01");
 assert.deepEqual(P.bounds("custom",anchor,"2024-02-28","2024-03-01"),{from:"2024-02-28",to:"2024-03-01"});
 assert.throws(()=>P.bounds("day","2024-02-30"));
 assert.throws(()=>P.bounds("custom",anchor,"2024-03-01","2024-02-28"));
});
const ledger=[
 {date:"2024-02-28",type:"Entrada",status:"Pago",amount:100.25,method:"Misto",payments:[{method:"Pix",amount:60.25},{method:"Dinheiro",amount:40}]},
 {date:"2024-02-28",type:"Saída",status:"Pago",amount:25.05},
 {date:"2024-02-29",type:"Saída",status:"Pago",amount:80.10},
 {date:"2024-02-29",type:"Entrada",status:"Pendente",amount:300},
 {date:"2024-03-01",type:"Entrada",status:"Pago",amount:10,pixAdvanceFor:"x"},
 {date:"2024-03-01",type:"Saída",status:"Pendente",amount:20},
 {date:"2024-03-02",type:"Entrada",status:"Pago",amount:999}
],appointments=[{status:"Concluído",completedAt:"2024-03-01",price:80,cashbackDiscount:5,cost:20}];
test("caixa diário, negativo, positivos, pendências e competência separada",()=>{
 const data={ledger,appointments},r=P.summarize(data,P.bounds("custom",anchor,"2024-02-28","2024-03-01"),R);
 assert.deepEqual(r.cash,{received:11025,paid:10515,receivable:30000,payable:2000,balance:510});
 assert.equal(r.performance.net,7500);
 assert.deepEqual(r.rows.map(x=>x.cash.balance),[1000,-8010,7520]);
 assert.equal(r.rows.reduce((a,b)=>a+b.cash.balance,0),r.cash.balance);
 assert.equal(P.summarize(data,P.bounds("day",anchor),R).cash.balance,-8010);
 assert.equal(P.summarize(data,P.bounds("day","2024-03-03"),R).cash.balance,0);
 assert.equal(P.summarize(data,P.bounds("year",anchor),R).rows.length,2);
});
