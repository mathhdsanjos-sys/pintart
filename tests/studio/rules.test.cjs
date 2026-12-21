"use strict";
const {test}=require("node:test");
const assert=require("node:assert/strict");
const fs=require("node:fs"),path=require("node:path");
const source=fs.readFileSync(path.join(__dirname,"../../client/public/studio/rules.js"),"utf8");
const ruleModule={exports:{}};new Function("module","exports",source)(ruleModule,ruleModule.exports);const R=ruleModule.exports;
const day="2026-12-20";
const fixture=()=>({settings:{start:"09:00",end:"18:00",loyalty:true,cashback:5},clients:[{id:"c1",name:"Cliente fictícia",noshow:0,cashback:0,last:"",custom:{}}],services:[{id:"s1",name:"Teste",price:50,duration:60,maintenance:21,max:0,active:true,recipe:"p1:3,p1:2",kit:"k1"}],appointments:[{id:"a1",client:"c1",service:"s1",date:day,time:"09:00",duration:60,price:50,status:"Confirmado",extras:0}],stock:[{id:"p1",name:"Insumo fictício",pack:10,cost:20,sealed:1,open:2}],kits:[{id:"k1",items:[{cost:10,qty:5,consume:1}]}],revisions:[],ledger:[],movements:[],shopping:{}});
let n=0; const id=()=>`fixture-${++n}`;
test("repetição de insumo é consolidada e consumo abre embalagem sem saldo negativo",()=>{
  const old=fixture();const out=R.completeAppointment(old,"a1",{today:day,id,method:"Cartão"});
  assert.equal(out.stock[0].open,7);assert.equal(out.stock[0].sealed,0);
  assert.equal(out.appointments[0].cost,12);assert.equal(out.appointments[0].paymentMethod,"Cartão");
  assert.equal(out.ledger[0].method,"Cartão");assert.equal(out.ledger[0].amount,50);
  assert.equal(out.ledger[0].appointmentId,"a1");assert.equal(out.clients[0].cashback,2.5);
  assert.equal(out.movements.filter(m=>m.type==="Baixa")[0].qty,5);
  assert.equal(old.stock[0].open,2);assert.equal(old.ledger.length,0);
});
test("saldo insuficiente em receita duplicada não gera receita nem baixa parcial",()=>{
  const old=fixture();old.services[0].recipe="p1:8,p1:8";const before=JSON.stringify(old);
  assert.throws(()=>R.completeAppointment(old,"a1",{today:day,id,method:"Pix"}),/Saldo insuficiente/);
  assert.equal(JSON.stringify(old),before);
});
test("não finaliza duas vezes nem permite mudar atendimento encerrado",()=>{
  const out=R.completeAppointment(fixture(),"a1",{today:day,id,method:"Dinheiro"});
  assert.throws(()=>R.completeAppointment(out,"a1",{today:day,id,method:"Pix"}),/encerrado/);
  assert.throws(()=>R.changeStatus(out,"a1","Cancelado"),/encerrado/);
  assert.equal(out.ledger.length,1);
});
test("faltas são contabilizadas apenas uma vez e não podem ser reconfirmadas",()=>{
  const x=R.changeStatus(fixture(),"a1","No show");
  assert.equal(x.clients[0].noshow,1);
  assert.equal(R.changeStatus(x,"a1","No show").clients[0].noshow,1);
  assert.throws(()=>R.changeStatus(x,"a1","Confirmado"),/encerrado/);
});
test("agenda aplica preço vigente na data, duração personalizada e reparos",()=>{
  const x=fixture();x.revisions=[{service:"s1",date:"2026-12-21",price:70},{service:"s1",date:"2026-12-19",price:60}];
  x.clients[0].custom.s1=75;
  assert.deepEqual(R.bookingQuote(x,"c1","s1",day,2),{duration:95,price:100});
  assert.equal(R.bookingQuote(x,"c1","s1","2026-12-21",0).price,70);
  assert.throws(()=>R.bookingQuote(x,"c1","s1",day,2.5),/inválido/);
});
test("agenda recusa conflito e aceita encaixe exato após horário anterior",()=>{
  const x=fixture();assert.throws(()=>R.checkSlot(x,{date:day,time:"09:30",duration:60}),/Conflito/);
  assert.doesNotThrow(()=>R.checkSlot(x,{date:day,time:"10:00",duration:60}));
  assert.throws(()=>R.checkSlot(x,{date:day,time:"17:30",duration:60}),/horário de atendimento/);
});
test("compra registra pagamento real, uma entrada de estoque e uma saída de caixa vinculadas",()=>{
  const old=fixture(),x=R.registerPurchase(old,{product:"p1",qty:2,total:48,date:day},{id,method:"Transferência"});
  assert.equal(x.stock[0].sealed,3);assert.equal(x.stock[0].cost,24);
  assert.equal(x.ledger[0].type,"Saída");assert.equal(x.ledger[0].amount,48);
  assert.equal(x.ledger[0].purchaseId,x.movements[0].purchaseId);
  assert.equal(x.movements[0].qty,20);
  assert.equal(old.stock[0].sealed,1);
});
test("reparos exigem configuração e agregam consumo ao insumo existente",()=>{
  const x=fixture();x.appointments[0].extras=2;
  assert.throws(()=>R.completeAppointment(x,"a1",{today:day,id,method:"Pix"}),/Configure o insumo/);
  x.services[0].repairStock="p1";x.services[0].repairConsumption=.3;
  const out=R.completeAppointment(x,"a1",{today:day,id,method:"Pix"});assert.equal(out.movements.find(m=>m.type==="Baixa").qty,5.6);
});
test("compra e pagamento inválidos são rejeitados",()=>{
  assert.throws(()=>R.registerPurchase(fixture(),{product:"p1",qty:0,total:48,date:day},{id,method:"Pix"}),/inválido/);
  assert.throws(()=>R.completeAppointment(fixture(),"a1",{today:day,id,method:""}),/forma de pagamento/);
});
test("exportação neutraliza fórmulas precedidas de espaço ou tabulação",()=>{
  for(const val of ["=1+1","  =1+1","\t=1+1","@SUM(1)","+123","-3"])assert.ok(R.safeCsvCell(val).startsWith('"\''));
  assert.equal(R.safeCsvCell("Nome"),'"Nome"');
});
const receive=(state,amount=25)=>R.recordPixAdvance(state,"a1",{amount,date:day,reference:"fixture-credit-001",confirmed:true},{today:day,id});
test("sinal Pix exige confirmação e desconta apenas o valor recebido do atendimento",()=>{
 const old=fixture();
 assert.throws(()=>R.recordPixAdvance(old,"a1",{amount:25,date:day,reference:"fixture-credit-001",confirmed:false},{today:day,id}),/Confirme/);
 assert.throws(()=>receive(old,51),/Valor recebido/);
 const paid=receive(old);assert.equal(old.ledger.length,0);
 assert.equal(R.pixAdvance(paid,"a1").received,25);
 assert.equal(paid.ledger[0].pixBankRef,"FIXTURE-CREDIT-001");
 assert.throws(()=>receive(paid),/histórico/);
 assert.throws(()=>R.changeStatus(paid,"a1","Cancelado"),/estorno/);
 assert.throws(()=>R.changeStatus(paid,"a1","No show"),/estorno/);
 const done=R.completeAppointment(paid,"a1",{today:day,id,method:"Cartão"});
 assert.equal(done.ledger.find(l=>l.appointmentId==="a1").amount,25);
 assert.equal(done.ledger.reduce((n,l)=>n+l.amount,0),50);
 assert.equal(done.appointments[0].price,50);
});
test("recebimento integral não duplica receita na conclusão",()=>{
 const done=R.completeAppointment(receive(fixture(),50),"a1",{today:day,id,method:"Dinheiro"});
 const final=done.ledger.find(l=>l.appointmentId==="a1");
 assert.equal(final.amount,0);assert.equal(final.method,"Pix");
});
test("estorno integral é saída real, única, vinculada e permite cancelar",()=>{
 const paid=receive(fixture());
 const refund=(x,reference="fixture-refund-001")=>R.refundPixAdvance(x,"a1",{date:day,confirmed:true,reference},{today:day,id});
 assert.throws(()=>refund(paid,"fixture-credit-001"),/referência bancária/);
 const refunded=refund(paid);
 assert.equal(refunded.ledger[1].pixRefundFor,paid.ledger[0].id);
 assert.equal(refunded.ledger[1].amount,25);assert.equal(refunded.ledger[1].type,"Saída");
 assert.equal(R.pixAdvance(refunded,"a1").received,0);
 assert.throws(()=>refund(refunded),/Não há sinal/);
 assert.equal(R.changeStatus(refunded,"a1","Cancelado").appointments[0].status,"Cancelado");
});

test("sinal obrigatório do portal bloqueia confirmação e conclusão até o crédito conferido",()=>{
 const old=fixture();old.appointments[0].status="Pendente";old.appointments[0].portalSignalRequired=25;
 assert.throws(()=>R.changeStatus(old,"a1","Confirmado"),/sinal exigido/);
 assert.throws(()=>R.completeAppointment(old,"a1",{today:day,id,method:"Pix"}),/sinal exigido/);
 const partial=receive(old,10);assert.throws(()=>R.changeStatus(partial,"a1","Confirmado"),/sinal exigido/);
 const paid=receive(old,25),confirmed=R.changeStatus(paid,"a1","Confirmado");
 assert.equal(confirmed.appointments[0].status,"Confirmado");
 assert.equal(R.completeAppointment(confirmed,"a1",{today:day,id,method:"Pix"}).ledger.find(l=>l.appointmentId==="a1").amount,25);
});

test("cashback reduz valor em caixa e gera crédito somente no valor monetário líquido",()=>{
 const old=fixture();old.appointments[0].cashbackDiscount=10;old.clients[0].cashback=15;
 const paid=receive(old,15),done=R.completeAppointment(paid,"a1",{today:day,id,method:"Cartão"});
 assert.equal(done.ledger.find(l=>l.appointmentId==="a1").amount,25);
 assert.equal(done.ledger.reduce((n,l)=>n+l.amount,0),40);
 assert.equal(done.clients[0].cashback,17);
 assert.equal(done.appointments[0].price,50);
 assert.throws(()=>receive(old,41),/Valor recebido/);
});
test("cancelamento e falta devolvem cashback uma única vez; exigem estorno prévio de Pix",()=>{
 const old=fixture();old.appointments[0].cashbackDiscount=10;old.clients[0].cashback=15;
 assert.throws(()=>R.changeStatus(receive(old,1),"a1","Cancelado"),/estorno/);
 const canceled=R.changeStatus(old,"a1","Cancelado");assert.equal(canceled.clients[0].cashback,25);
 assert.equal(R.changeStatus(canceled,"a1","Cancelado").clients[0].cashback,25);
 assert.equal(R.changeStatus(old,"a1","No show").clients[0].cashback,25);
});
test("quitação integral em cashback não registra recebimento nem gera novo crédito",()=>{
 const old=fixture();old.appointments[0].cashbackDiscount=50;old.clients[0].cashback=0;
 const done=R.completeAppointment(old,"a1",{today:day,id,method:"Cashback"});
 assert.equal(done.ledger[0].amount,0);assert.equal(done.ledger[0].method,"Cashback");assert.equal(done.clients[0].cashback,0);
 assert.throws(()=>R.completeAppointment(fixture(),"a1",{today:day,id,method:"Cashback"}),/não é uma forma/);
});

test("observação privada acrescenta duração somente ao procedimento exato; alteração não retroage",()=>{
 const x=fixture();x.clients[0].notes='Demoro cerca de 30 minutos a mais no procedimento "Teste"';
 assert.equal(R.bookingQuote(x,"c1","s1",day,0).duration,90);
 assert.equal(R.noteExtraMinutes(x.clients[0].notes,"Outro procedimento"),0);
 assert.equal(x.appointments[0].duration,60);
 x.clients[0].custom.s1=75;assert.equal(R.bookingQuote(x,"c1","s1",day,0).duration,75);
});
test("notas ambíguas, negadas e durações fora do limite não ajustam reserva",()=>{
 assert.equal(R.noteExtraMinutes("não demoro 30 minutos a mais no procedimento Teste","Teste"),0);
 assert.equal(R.noteExtraMinutes("30 minutos a mais no procedimento Teste; 45 minutos a mais no procedimento Teste","Teste"),0);
 assert.equal(R.noteExtraMinutes("300 minutos a mais no procedimento Teste","Teste"),0);
 assert.equal(R.noteExtraMinutes("30 minutos a mais no procedimento Teste Plus","Teste"),0);
});
test("atenção por pagamento não cria dívida e só lista recebimentos vinculados vencidos",()=>{
 const x=fixture();assert.equal(R.paymentAttention("Nunca paga na data certa"),true);
 assert.equal(R.paymentAttention("Não atrasa pagamentos"),false);
 assert.equal(R.overdueClientEntries(x,"c1",day).length,0);
 x.ledger=[{id:"pending",type:"Entrada",status:"Pendente",clientId:"c1",date:"2026-12-19",amount:15},{id:"paid",type:"Entrada",status:"Pago",clientId:"c1",date:"2026-12-19",amount:30},{id:"other",type:"Entrada",status:"Pendente",clientId:"c2",date:"2026-12-19",amount:25},{id:"later",type:"Entrada",status:"Pendente",clientId:"c1",date:"2026-12-21",amount:20}];
 assert.deepEqual(R.overdueClientEntries(x,"c1",day).map(e=>e.id),["pending"]);
});
