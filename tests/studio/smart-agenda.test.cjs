"use strict";
const {test}=require("node:test");
const assert=require("node:assert/strict");
const ruleModule={exports:{}};new Function("module","exports",require("node:fs").readFileSync(require("node:path").join(__dirname,"../../client/public/studio/rules.js"),"utf8"))(ruleModule,ruleModule.exports);const rules=ruleModule.exports;
const week=["2026-12-21","2026-12-22","2026-12-23","2026-12-24","2026-12-25","2026-12-26","2026-12-27"];
const base={settings:{days:"Segunda-feira, quarta e quinta",start:"09:00",end:"11:00"},clients:[{id:"a"},{id:"b"},{id:"c"}],appointments:[
 {client:"a",date:"2026-12-10",completedAt:"2026-12-10",time:"09:00",duration:60,status:"Concluído"},
 {client:"c",date:"2026-12-11",completedAt:"2026-12-11",time:"09:00",duration:60,status:"Concluído"},
 {client:"a",date:week[0],time:"09:00",duration:60,status:"Confirmado"},
 {client:"b",date:week[0],time:"10:00",duration:60,status:"Pendente"},
 {client:"a",date:week[2],time:"08:30",duration:60,status:"Confirmado"},
 {client:"b",date:week[3],time:"09:00",duration:60,status:"Cancelado"},
 {client:"b",date:week[3],time:"10:00",duration:60,status:"No show"},
 {client:"b",date:week[4],time:"09:00",duration:60,status:"Confirmado"}
]};
test("capacidade usa apenas dias e intervalos de trabalho; exclui cancelados e faltas",()=>{
 const m=rules.agendaMetrics(base,week,"2026-12-20");
 assert.equal(m.capacity,360);assert.equal(m.occupied,150);assert.equal(m.recurrent,90);
 assert.equal(m.occupation,42);assert.equal(m.recurringOccupation,25);assert.equal(m.scheduled,4);
});
test("retenção exige conclusão real e ausência de reserva futura ativa",()=>{
 const m=rules.agendaMetrics(base,week,"2026-12-20");
 assert.deepEqual([...rules.recurringClients(base,"2026-12-20")],["a","c"]);
 assert.deepEqual(m.followUp,[{id:"c"}]);
});
test("dias ambíguos não geram capacidade fictícia",()=>{
 const m=rules.agendaMetrics({...base,settings:{...base.settings,days:"Segunda a sexta"}},week,"2026-12-20");
 assert.equal(m.valid,false);assert.equal(m.capacity,0);
});
