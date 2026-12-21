"use strict";
const test=require("node:test"),assert=require("node:assert/strict");
const fs=require("node:fs"),path=require("node:path");const m={exports:{}};new Function("module","exports",fs.readFileSync(path.join(__dirname,"../../client/public/studio/care.js"),"utf8"))(m,m.exports);const C=m.exports;
const a={id:"visit_1",client:"c1",service:"s1",date:"2026-12-01",time:"10:00",status:"Confirmado"};
const valid=()=>({tech:"Molde F1",mold:"Modelo A",professional:"Raquel",color:"Rosa",shape:"Almond",length:"Média",notes:"Observação privada",...Object.fromEntries(C.digits.flatMap(k=>[[k+"_status","Íntegra"],[k+"_size","2"],[k+"_intervention",""],[k+"_date",""],[k+"_note",""]]))});
test("ficha de dez unhas mantém numeração, status e o mapa legado",()=>{
 const old={id:"x",appointment:a.id,nails:"registro anterior"};
 const v=valid();Object.assign(v,{L1_status:"Reparada",L1_intervention:"Remendo",L1_date:"2026-12-01",L1_note:"Quebra"});
 const rec=C.record(a,old,v,"2026-12-21","new");
 assert.equal(rec.id,"x");assert.equal(rec.nails,"registro anterior");assert.equal(rec.client,a.client);assert.equal(rec.nailsMap.L1.intervention,"Remendo");assert.equal(Object.keys(rec.nailsMap).length,10);
 assert.equal(rec.nailsMap.R5.size,"2");
});
test("exige número e modelo no F1, reparo completo e data válida",()=>{
 let v=valid();v.R3_size="";assert.throws(()=>C.record(a,null,v,"2026-12-21","x"),/numeração/);
 v=valid();v.L1_status="Reparada";assert.throws(()=>C.record(a,null,v,"2026-12-21","x"),/intervenção/);
 v.L1_intervention="Reconstrução";v.L1_date="2026-02-30";assert.throws(()=>C.record(a,null,v,"2026-12-21","x"),/Data/);
 v.L1_date="2026-12-22";assert.throws(()=>C.record(a,null,v,"2026-12-21","x"),/Data/);
 v=valid();v.R3_status="Não avaliada";v.R3_size="";assert.equal(C.record(a,null,v,"2026-12-21","x").nailsMap.R3.status,"Não avaliada");
});
test("imagem pertence ao atendimento e dedo e pode ser desvinculada",()=>{
 const key="nail/visit_1/L1/00000000-0000-0000-0000-000000000001.jpg";
 assert.ok(C.photoKey(a.id,"L1",key));assert.equal(C.photoKey(a.id,"L2",key),false);assert.equal(C.photoKey("visit_2","L1",key),false);
 const old={id:"x",nailsMap:{L1:{photo:key}}};const v=valid();assert.equal(C.record(a,old,v,"2026-12-21","x").nailsMap.L1.photo,key);
 v.L1_remove="on";assert.equal(C.record(a,old,v,"2026-12-21","x").nailsMap.L1.photo,"");
});
test("histórico é isolado por cliente, ordenado por data/hora e filtrável",()=>{
 const b={...a,id:"visit_2",date:"2026-12-02",status:"Concluído"},foreign={...b,id:"foreign",client:"c2"};
 const v=valid();Object.assign(v,{L1_status:"Reparada",L1_intervention:"Remendo",L1_date:"2026-12-01"});
 const state={appointments:[{...a,status:"Concluído"},b,foreign],exam:[C.record(a,null,v,"2026-12-21","x"),C.record(b,null,v,"2026-12-21","y"),C.record(foreign,null,v,"2026-12-21","z")]};
 const history=C.history(state,"c1");assert.deepEqual(history.map(x=>x.appointment.id),["visit_2","visit_1"]);assert.equal(C.filterHistory(history,{status:"Concluído",professional:"Raquel",from:"2026-12-02"}).length,1);
 assert.equal(C.repairHistory(state,"c1").L1.count,2);assert.equal(C.repairHistory(state,"c1","visit_2").L1.count,1);
});
