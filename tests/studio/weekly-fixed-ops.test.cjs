"use strict";
const {test}=require("node:test"),assert=require("node:assert/strict");
const fs=require("node:fs"),path=require("node:path");
const load=(name)=>{const m={exports:{}};new Function("module","exports",fs.readFileSync(path.join(__dirname,"../../client/public/studio",name),"utf8"))(m,m.exports);return m.exports};
const R=load("rules.js"),Rec=load("recurring.js");
const d="2026-12-21",tue="2026-12-22",wed="2026-12-23";
const rows=Array.from({length:7},(_,i)=>({enabled:i===1||i===2,start:i===2?"14:00":"09:30",end:i===2?"18:00":"12:30"}));
function state(){
 return {settings:{...R.normalizeWeeklyHours(rows,{start:"09:00",end:"18:00"}),agendaBlocks:[{id:"b",title:"Pessoal",date:d,start:"10:30",end:"11:30"}]},appointments:[],clients:[{id:"c",name:"Cliente"}],services:[{id:"s",name:"Unhas",duration:60,price:70,active:true}],revisions:[],ledger:[]};
}
test("horários específicos, bloqueios, limites exatos e dias fechados",()=>{
 const s=state();
 assert.deepEqual(R.workHours(s.settings,d),{start:"09:30",end:"12:30",periods:[{start:"09:30",end:"12:30"}]});
 assert.deepEqual(R.workHours(s.settings,tue),{start:"14:00",end:"18:00",periods:[{start:"14:00",end:"18:00"}]});
 assert.equal(R.workHours(s.settings,wed),null);
 R.checkSlot(s,{date:d,time:"09:30",duration:60});R.checkSlot(s,{date:d,time:"11:30",duration:60});
 assert.throws(()=>R.checkSlot(s,{date:d,time:"10:00",duration:60}),/bloqueado/);
 assert.throws(()=>R.checkSlot(s,{date:tue,time:"10:00",duration:60}),/horário de atendimento/);
 assert.throws(()=>R.checkSlot(s,{date:wed,time:"10:00",duration:60}),/horário de atendimento/);
 assert.equal(R.dayCapacity(s,d),120);assert.equal(R.dayCapacity(s,wed),0);
 assert.equal(R.agendaMetrics(s,[d,tue,wed],d).capacity,360);
});
test("bloquear não cancela atendimento existente e recorrência respeita bloqueios",()=>{
 const s=state();s.appointments.push({id:"a",date:d,time:"09:30",duration:60,status:"Confirmado",client:"c",service:"s"});
 assert.throws(()=>R.validateBlock(s,{id:"n",title:"Pessoal",date:d,start:"10:00",end:"10:30"}),/atendimento reservado/);
 assert.throws(()=>R.validateBlock(s,{id:"n",title:"Pessoal",date:d,start:"11:00",end:"11:45"}),/bloqueio/);
 const valid=R.validateBlock(s,{id:"n",title:" Pessoal ",date:tue,start:"00:00",end:"23:59"});
 assert.equal(valid.title,"Pessoal");
 const r=Rec.review(s,{client:"c",service:"s"},[{id:"n",date:d,time:"10:30"},{id:"m",date:wed,time:"09:30"}],[],"2026-12-20","00:00",R);
 assert.equal(r.valid,false);assert.match(r.rows[0].issues.join(" "),/compromisso pessoal/i);assert.match(r.rows[1].warnings.join(" "),/fora do expediente/i);
});
test("pagamento híbrido é um lançamento e o relatório distribui sem dupla contagem",()=>{
 const payment=R.paymentDetails("Misto","100.00",{Pix:"65",Dinheiro:"35"});
 assert.deepEqual(payment,{method:"Misto",amount:100,payments:[{method:"Pix",amount:65},{method:"Dinheiro",amount:35}]});
 assert.throws(()=>R.paymentDetails("Misto",100,{Pix:65,Dinheiro:30}),/soma/);
 assert.throws(()=>R.paymentDetails("Misto",100,{Pix:100}),/duas formas/);
 assert.throws(()=>R.paymentDetails("Misto",100,{Pix:110,Dinheiro:-10}),/inválido/);
 const s=state();s.ledger.push({id:"l",date:d,type:"Saída",cat:"Presentes de aniversário",status:"Pago",...payment});
 const r=R.monthlyFinance(s,"2026-12");assert.equal(r.cash.paid,10000);
 assert.equal(r.paymentMethods.find(x=>x.name==="Pix").paid,6500);assert.equal(r.paymentMethods.find(x=>x.name==="Dinheiro").paid,3500);
 assert.equal(r.centers.find(x=>x.name==="Relacionamento com clientes").paid,10000);
 assert.match(R.monthlyFinanceCSV(r),/Saídas por forma/);
});
test("vencimento 31 é ajustado ao último dia do mês, com lembrete e baixa sem duplicidade",()=>{
 assert.equal(R.fixedDue("2027-02",31),"2027-02-28");assert.equal(R.fixedDue("2028-02",31),"2028-02-29");
 const s=state();s.settings.fixedExpenses=[{id:"f",name:"Aluguel",cat:"Aluguel",active:true,startMonth:"2027-01",dueDay:31,reminderDays:7,...R.paymentDetails("Pix",100)}];
 assert.equal(R.fixedOccurrences(s,"2026-12").length,0);
 assert.equal(R.fixedOccurrences(s,"2027-02")[0].due,"2027-02-28");
 assert.equal(R.fixedReminders(s,"2027-01-23").length,0);assert.equal(R.fixedReminders(s,"2027-01-24")[0].days,7);
 s.ledger.push({id:"l",fixedExpenseId:"f",fixedMonth:"2027-01",dueDate:"2027-01-31",desc:"Aluguel",status:"Pago",type:"Saída",date:"2027-02-01",method:"Pix",amount:100});
 assert.equal(R.fixedOccurrences(s,"2027-01").length,1);assert.equal(R.fixedReminders(s,"2027-02-01").length,0);
 assert.equal(R.monthlyFinance(s,"2027-01").cash.paid,0);assert.equal(R.monthlyFinance(s,"2027-02").cash.paid,10000);
 s.settings.fixedExpenses[0].amount=200;assert.equal(R.fixedOccurrences(s,"2027-01")[0].amount,100);assert.equal(R.fixedOccurrences(s,"2027-02")[0].amount,200);
 s.settings.fixedExpenses[0].active=false;assert.equal(R.fixedOccurrences(s,"2027-02").length,0);assert.equal(R.fixedOccurrences(s,"2027-01").length,1);
});
test("horário excepcional abre um dia fechado, fecha um dia habitual e respeita bloqueios",()=>{
 const s=state();s.settings.agendaExceptions=[{date:wed,enabled:true,start:"12:00",end:"15:00"},{date:tue,enabled:false,start:"09:00",end:"18:00"},{date:d,enabled:true,start:"10:00",end:"13:00"}];
 assert.deepEqual(R.workHours(s.settings,wed),{start:"12:00",end:"15:00",periods:[{start:"12:00",end:"15:00"}]});assert.equal(R.dayCapacity(s,wed),180);
 R.checkSlot(s,{date:wed,time:"12:00",duration:60});
 assert.throws(()=>R.checkSlot(s,{date:wed,time:"14:30",duration:60}),/horário de atendimento/);
 assert.equal(R.workHours(s.settings,tue),null);assert.equal(R.dayCapacity(s,tue),0);
 assert.throws(()=>R.checkSlot(s,{date:d,time:"10:00",duration:60}),/bloqueado/);
 assert.equal(R.dayCapacity(s,d),120);
 s.settings.agendaExceptions=[];assert.equal(R.workHours(s.settings,wed),null);
});
