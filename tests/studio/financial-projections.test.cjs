"use strict";
const {test}=require("node:test"), assert=require("node:assert/strict");
const R=require("../../client/public/studio/finance-planning.js");
const ctx={today:"2026-12-22",id:(()=>{let i=0;return ()=>"test_"+(++i)})()};
const buy={desc:"Compra de insumos",card:"Cartão do estúdio",cat:"Materiais",costCenter:"Materiais e estoque",purchaseDate:"2026-12-22",firstDue:"2027-01-31",amount:"100.00",count:"3"};
test("parcelas exatas, vencimentos de fim de mês e ausência de débito duplicado",()=>{
 const rows=R.installmentRows(buy,ctx);
 assert.deepEqual(rows.map(r=>r.amount),[33.34,33.33,33.33]);
 assert.deepEqual(rows.map(r=>r.installmentDue),["2027-01-31","2027-02-28","2027-03-31"]);
 assert.ok(rows.every(r=>r.type==="Saída"&&r.status==="A pagar"&&r.installmentGroupId===rows[0].installmentGroupId));
 assert.equal(new Set(rows.map(r=>r.id)).size,3);
 assert.equal(rows.reduce((n,r)=>n+Math.round(r.amount*100),0),10000);
});
test("quitação preserva vencimento, valor, cartão e competência; rejeita pagamento futuro ou repetido",()=>{
 const row=R.installmentRows(buy,ctx)[0];
 const paid=R.settleInstallment(row,"2027-01-29","2027-01-30","recibo");
 assert.equal(paid.date,"2027-01-29");assert.equal(paid.installmentDue,"2027-01-31");assert.equal(paid.status,"Pago");assert.equal(paid.amount,row.amount);
 assert.throws(()=>R.settleInstallment(row,"2027-01-31","2027-01-30"));
 assert.throws(()=>R.settleInstallment(paid,"2027-01-29","2027-01-30"));
 assert.throws(()=>R.installmentRows({...buy,count:0},ctx));assert.throws(()=>R.installmentRows({...buy,amount:"0.01"},ctx));
});
test("projeção combina caixa, parcelas, contas fixas sem duplicar e valor restante da agenda",()=>{
 const ledger=R.installmentRows(buy,ctx);
 ledger.push({id:"antes",date:"2026-12-01",type:"Entrada",amount:500,status:"Pago"},
 {id:"fixa",fixedExpenseId:"rent",fixedMonth:"2027-01",dueDate:"2027-01-05",date:"2027-01-05",type:"Saída",status:"A pagar",amount:200,desc:"Aluguel"},
 {id:"extra",date:"2027-01-10",type:"Saída",status:"A pagar",amount:30,desc:"Compra eventual"},
 {id:"signal",date:"2026-12-22",type:"Entrada",status:"Pago",amount:20,pixAdvanceFor:"appt"});
 const state={ledger,appointments:[{id:"appt",date:"2027-01-12",status:"Confirmado",price:100},{id:"not-confirmed",date:"2027-01-13",status:"Pendente",price:100}],settings:{fixedExpenses:[{id:"rent",active:true,startMonth:"2027-01",dueDay:5,amount:200,name:"Aluguel",method:"Pix"}]}};
 const p=R.cashProjection(state,"2027-01",3,ctx.today),jan=p.rows[0],feb=p.rows[1];
 assert.equal(p.opening,520);assert.equal(jan.fixed,200);assert.equal(jan.installments,33.34);assert.equal(jan.sporadic,30);assert.equal(jan.appointments,80);assert.equal(jan.payable,263.34);assert.equal(jan.balance,336.66);assert.equal(feb.fixed,200);assert.equal(feb.installments,33.33);
});
