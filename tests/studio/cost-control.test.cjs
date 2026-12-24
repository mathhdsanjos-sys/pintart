"use strict";
const {test}=require("node:test"),assert=require("node:assert/strict");
const R=require("../../client/public/studio/rules.js");
const today="2026-12-24";let i=0;const id=()=>String(++i);
const base=()=>({settings:{loyalty:true,cashback:5,days:"Segunda, Terça, Quarta, Quinta, Sexta",start:"09:00",end:"18:00"},stock:[{id:"p",name:"Gel",pack:34,open:0,sealed:0,cost:79.9}],stockPackages:[],movements:[],ledger:[],kits:[],clients:[{id:"c",name:"Ana",cashback:0}],services:[{id:"s",name:"Manutenção",price:100,duration:60,recipe:"inexistente:2",repairConsumption:0,kit:"inexistente",active:true}],appointments:[{id:"a",client:"c",service:"s",date:today,time:"09:00",duration:60,price:100,status:"Confirmado",extras:2}]});
const lot=(s,input={})=>R.saveCostLot(s,{name:"Gel",brand:"Nails 21",category:"Produto profissional",unit:"g",qty:34,cost:79.9,acquiredOn:today,...input},{id,today});
const visit=(s,items,input={})=>R.saveCostVisit(s,{date:today,client:"Ana",procedure:"Manutenção",charge:100,notes:"",items,...input},{id,today});
test("gel de 34 g por R$ 79,90 rende 20 atendimentos: R$ 4,00 por atendimento e R$ 2,35/g",()=>{
 let s=lot(base());const l=R.costBook(s).lots[0];s=R.closeCostLot(s,l.id,{closedOn:today,totalVisits:20},{today});
 const stats=R.costLotStats(s,R.costBook(s).lots[0]);
 assert.equal(R.roundMoney(stats.average),4);assert.equal(R.roundMoney(stats.unit),2.35);assert.equal(stats.averageQty,1.7);
});
test("quantidades conhecidas por cliente, descartáveis, cortesia e brinde; sem mutação dos outros módulos",()=>{
 const old=base();let s=lot(old);s=lot(s,{name:"Palitos",category:"Descartável",unit:"un",qty:100,cost:10});s=lot(s,{name:"Café",category:"Café e cortesia",unit:"un",qty:50,cost:50});s=lot(s,{name:"Lembrancinha",category:"Lembrancinha / brinde",unit:"un",qty:1,cost:7});
 const [gel,palitos,cafe,brinde]=R.costBook(s).lots;
 s=visit(s,[{lotId:gel.id,qty:2},{lotId:palitos.id,qty:5},{lotId:cafe.id,qty:1},{lotId:brinde.id,qty:1}]);
 const d=R.costVisitDetails(s,R.costBook(s).visits[0]);assert.equal(d.total,13.2);assert.equal(d.balance,86.8);assert.equal(d.pending,0);
 for(const k of ["stock","stockPackages","appointments","ledger","movements","clients","services","settings"])assert.deepEqual(s[k],old[k],k);
});
test("uso não medido não inventa quantidade; média retroativa só aparece ao fechar rendimento",()=>{
 let s=lot(base());const l=R.costBook(s).lots[0];s=visit(s,[{lotId:l.id,qty:""}]);
 assert.equal(R.costVisitDetails(s,R.costBook(s).visits[0]).total,null);
 s=R.closeCostLot(s,l.id,{closedOn:today,totalVisits:20},{today});
 assert.equal(R.costVisitDetails(s,R.costBook(s).visits[0]).total,4);
});
test("mistura medido e sem medição distribui apenas o custo restante",()=>{
 let s=lot(base(),{qty:20,cost:100});const l=R.costBook(s).lots[0];
 s=visit(s,[{lotId:l.id,qty:5}]);s=visit(s,[{lotId:l.id,qty:""}]);s=visit(s,[{lotId:l.id,qty:""}]);
 s=R.closeCostLot(s,l.id,{closedOn:today,totalVisits:3},{today});
 assert.deepEqual(R.costBook(s).visits.map(v=>R.costVisitDetails(s,v).total),[25,37.5,37.5]);
});
test("validação é exclusiva do controle manual, nunca do atendimento ou recebimento",()=>{
 let s=lot(base());const l=R.costBook(s).lots[0];
 assert.throws(()=>visit(s,[{lotId:l.id,qty:40}]),/acima da quantidade/);
 assert.throws(()=>visit(s,[{lotId:l.id,qty:1},{lotId:l.id,qty:2}]),/uma única vez/);
 assert.doesNotThrow(()=>R.checkSlot(s,{date:today,time:"10:00",duration:60}));
 const done=R.completeAppointment(s,"a",{today,id,method:"Pix"});assert.equal(done.appointments[0].status,"Concluído");assert.equal(done.ledger[0].amount,100);assert.equal(done.clients[0].cashback,5);
 for(const k of ["stock","stockPackages","movements","costControl"])assert.deepEqual(done[k],s[k],k);
});
test("ajuste de rendimento e registro de uso não gera compra em duplicidade",()=>{
 let s=lot(base());const l=R.costBook(s).lots[0];s=visit(s,[{lotId:l.id,qty:""}]);
 const v=R.costBook(s).visits[0];s=R.saveCostVisit(s,{...v,items:[{lotId:l.id,qty:2}]},{id,today,visitId:v.id});
 assert.equal(R.costBook(s).visits.length,1);assert.equal(R.costVisitDetails(s,R.costBook(s).visits[0]).total,4.7);assert.equal(s.ledger.length,0);
});
test("cadastro livre deixa tudo além do nome opcional e não inventa valores",()=>{
 let s=R.saveCostLot(base(),{name:"Meu produto"},{id,today});const l=R.costBook(s).lots[0];
 assert.equal(l.batch,"");assert.equal(l.brand,"");assert.equal(l.color,"");assert.equal(l.category,"");assert.equal(l.cost,null);assert.equal(l.qty,null);
 s=visit(s,[{lotId:l.id,qty:""}]);s=R.closeCostLot(s,l.id,{closedOn:today,totalVisits:20},{today});
 assert.equal(R.costLotStats(s,R.costBook(s).lots[0]).average,null);assert.equal(R.costVisitDetails(s,R.costBook(s).visits[0]).total,null);
});
test("rastreabilidade agrupa embalagens do mesmo produto, cor e lote; ocorrências são manuais",()=>{
 let s=lot(base(),{batch:"L123",color:"Rosa",supplier:"Loja 1"});s=lot(s,{batch:"l123",color:"Rosa",supplier:"Loja 2"});s=lot(s,{batch:"L123",color:"Azul"});
 const [p1,p2,p3]=R.costBook(s).lots;
 s=visit(s,[{lotId:p1.id,qty:"",occurrence:"Descolamento relatado"}]);s=visit(s,[{lotId:p2.id,qty:"",occurrence:"Retorno para avaliação"}],{client:"Beatriz"});s=visit(s,[{lotId:p3.id,qty:"",occurrence:"Não agrupar"}],{client:"Carla"});
 const t=R.traceCostLot(s,p1.id);
 assert.equal(t.lots.length,2);assert.equal(t.uses.length,2);assert.deepEqual(t.uses.map(x=>x.visit.client),["Ana","Beatriz"]);assert.equal(t.uses[0].item.occurrence,"Descolamento relatado");
});
const C=require("../../client/public/studio/care.js");
const techValues=()=>Object.fromEntries(C.digits.flatMap(k=>[[k+"_status","Não avaliada"],[k+"_detachment",""]]).concat([["tech",""],["professional","Raquel"],["protocol_removal","80"],["protocol_dehydrator","Sim"],["protocol_gum","Não"],["protocol_changed","Sim"],["protocol_gelType","Estrutural"],["L1_detachment","Sim"]]));
test("ficha técnica opcional, preparação e descolamento selecionáveis, sem produtos predefinidos",()=>{
 const s=base(),v=techValues(),r=C.record(s.appointments[0],null,v,today,"exam1");
 assert.equal(r.protocol.removal,80);assert.equal(r.protocol.steps.dehydrator,"Sim");assert.equal(r.protocol.gum,"Não");assert.equal(r.protocol.changed,"Sim");assert.equal(r.protocol.gelType,"Estrutural");assert.equal(r.nailsMap.L1.detachment,"Sim");assert.deepEqual(r.protocol.items,[]);
 assert.equal(r.tech,"Outra / não se aplica");assert.equal(R.effectiveCostVisits({...s,exam:[r]}).length,0);
});
test("ficha conta uso somente após conclusão, agrega lotes por atendimento, atualiza sem duplicar e não altera o caixa",()=>{
 let s=lot(base());s=lot(s,{name:"Café",unit:"un",qty:10,cost:20});const [gel,cafe]=R.costBook(s).lots;
 const values={...techValues(),tech_lot_0:gel.id,tech_qty_0:"1",tech_stage_0:"Gel",tech_lot_1:gel.id,tech_qty_1:"0.5",tech_occ_1:"Descolamento avaliado",tech_lot_2:cafe.id,tech_qty_2:"1",tech_stage_2:"Cortesia / café / lanche"};
 const r=C.record(s.appointments[0],null,values,today,"ex");s={...s,exam:[r]};
 assert.equal(R.effectiveCostVisits(s).length,0);
 const done=R.completeAppointment(s,"a",{today,id,method:"Pix"});const visits=R.effectiveCostVisits(done);assert.equal(visits.length,1);assert.equal(visits[0].items.length,2);assert.equal(visits[0].items[0].qty,1.5);
 assert.equal(R.costLotStats(done,gel).uses,1);assert.equal(R.costVisitDetails(done,visits[0]).total,5.53);assert.equal(R.traceCostLot(done,gel.id).uses[0].item.occurrence,"Descolamento avaliado");
 assert.deepEqual(done.costControl,s.costControl);assert.deepEqual(done.stock,s.stock);assert.equal(done.ledger[0].amount,100);
 const updated=C.record(done.appointments[0],r,{...values,tech_qty_0:"2"},today,"newid");const changed={...done,exam:[updated]};
 assert.equal(R.effectiveCostVisits(changed).length,1);assert.equal(R.effectiveCostVisits(changed)[0].items[0].qty,2.5);
 assert.equal(C.repairHistory(changed,"c").L1.count,1);
});
test("uso sem medição a apurar e inconsistência não bloqueiam ficha nem finalização",()=>{
 let s=lot(base());const l=R.costBook(s).lots[0];
 const r=C.record(s.appointments[0],null,{...techValues(),tech_lot_0:l.id,tech_qty_0:"40"},today,"ex");
 s={...s,exam:[r]};const done=R.completeAppointment(s,"a",{today,id,method:"Pix"});
 const stats=R.costLotStats(done,l);assert.equal(stats.review,true);
 assert.equal(R.costVisitDetails(done,R.effectiveCostVisits(done)[0]).total,null);
 assert.equal(done.appointments[0].status,"Concluído");
 const pending={...done,exam:[C.record(done.appointments[0],r,{...techValues(),tech_lot_0:l.id,tech_qty_0:""},today,"ex")]};
 assert.equal(R.costVisitDetails(pending,R.effectiveCostVisits(pending)[0]).total,null);
 const closed=R.closeCostLot(pending,l.id,{closedOn:today,totalVisits:20},{today});
 assert.equal(R.costVisitDetails(closed,R.effectiveCostVisits(closed)[0]).total,4);
});
