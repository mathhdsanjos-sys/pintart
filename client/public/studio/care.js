"use strict";
(function(root,factory){const api=factory();if(typeof module==="object"&&module.exports)module.exports=api;else root.StudioCare=api;})(typeof globalThis!=="undefined"?globalThis:this,function(){
 const digits=Object.freeze(["L1","L2","L3","L4","L5","R1","R2","R3","R4","R5"]);
 const names=["Polegar","Indicador","Médio","Anelar","Mínimo"];
 const states=["Não avaliada","Íntegra","Com extensor","Reparada","Quebrada","Em recuperação"];
 const techniques=["Mão livre","Molde F1","Outra / não se aplica"];
 const interventions=["","Extensor","Troca de tip/molde","Remendo","Reconstrução","Outra"];
 const issues=["Com extensor","Reparada","Quebrada","Em recuperação"];
 const label=k=>(k.startsWith("L")?"Esquerda":"Direita")+" · "+names[Number(k[1])-1];
 const text=(v,max,name)=>{const s=String(v??"").trim();if(s.length>max)throw Error(name+" deve ter no máximo "+max+" caracteres.");return s;};
 const validDate=v=>/^\d{4}-\d{2}-\d{2}$/.test(v)&&Number.isFinite(Date.parse(v+"T12:00:00Z"))&&new Date(v+"T12:00:00Z").toISOString().slice(0,10)===v;
 const photoKey=(aid,k,path)=>typeof path==="string"&&path.startsWith("nail/"+aid+"/"+k+"/")&&/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}\.(jpg|png|webp)$/.test(path.split("/").at(-1))&&path.split("/").length===4;
 const steps=Object.freeze([["dehydrator","Desidratador"],["preparer","Preparador"],["adhesive","Adesivador"],["base","Capa base"]]);
 const choices=["","Sim","Não","Não se aplica"];
 const gelKinds=["","Estrutural","Não estrutural","Não informado"];
 const selected=(value,options)=>options.includes(value)?value:"";
 function protocol(values,old){
  const result={removal:"",steps:{},gum:selected(values.protocol_gum,choices),changed:selected(values.protocol_changed,choices),gelType:selected(values.protocol_gelType,gelKinds),items:[]};
  const removal=String(values.protocol_removal??"");
  if(removal!==""&&/^\d{1,3}$/.test(removal)&&Number(removal)<=100)result.removal=Number(removal);
  for(const [key] of steps)result.steps[key]=selected(values["protocol_"+key],choices);
  for(const k of Object.keys(values).filter(k=>/^tech_lot_\d+$/.test(k)).slice(0,100)){
   const i=k.slice(9),lotId=String(values[k]||"").slice(0,128);
   const occurrence=text(values["tech_occ_"+i],500,"Ocorrência");
   const raw=String(values["tech_qty_"+i]??"").trim(),qty=raw&&Number.isFinite(Number(raw))&&Number(raw)>0?Number(raw):null;
   const stage=text(values["tech_stage_"+i],100,"Etapa");
   if(lotId||occurrence||raw||stage)result.items.push({lotId,qty,occurrence,stage});
  }
  return result;
 }
 function record(a,old,values,date,newId){
  if(!a||!["Pendente","Confirmado","Concluído"].includes(a.status))throw Error("Selecione um atendimento válido.");
  if(!values.tech)values={...values,tech:"Outra / não se aplica"};
  if(!techniques.includes(values.tech))throw Error("Selecione a técnica aplicada.");
  const n={...old,id:old?.id||newId,appointment:a.id,client:a.client,formatVersion:2,tech:values.tech,professional:text(values.professional,120,"Profissional"),color:text(values.color,300,"Cor e produtos"),shape:text(values.shape,80,"Formato"),length:text(values.length,80,"Comprimento"),mold:text(values.mold,120,"Modelo"),notes:text(values.notes,3000,"Anamnese"),nailsMap:{}};
  if(!n.professional)throw Error("Informe a profissional responsável.");
  for(const k of digits){
   const prev=old?.nailsMap?.[k]||{},status=values[k+"_status"],intervention=values[k+"_intervention"]||"",size=text(values[k+"_size"],30,"Numeração de "+label(k)),note=text(values[k+"_note"],350,"Observação de "+label(k)),repairDate=values[k+"_date"]||"";
   if(!states.includes(status)||!interventions.includes(intervention))throw Error("Selecione os dados de "+label(k)+".");
   if(values.tech==="Molde F1"&&status!=="Não avaliada"&&(!n.mold||!size))throw Error("Informe modelo e numeração de "+label(k)+".");
   if(["Com extensor","Reparada"].includes(status)&&(!intervention||!repairDate))throw Error("Informe intervenção e data de "+label(k)+".");
   if(repairDate&&(!validDate(repairDate)||repairDate>date))throw Error("Data de reparo inválida em "+label(k)+".");
   n.nailsMap[k]={status,size,intervention,note,detachment:selected(values[k+"_detachment"],choices),date:repairDate,photo:values[k+"_remove"]?"":prev.photo||""};
   if(n.nailsMap[k].photo&&!photoKey(a.id,k,n.nailsMap[k].photo))throw Error("Foto inválida em "+label(k)+".");
  }
  if(Object.keys(values).some(k=>k.startsWith("protocol_")||k.startsWith("tech_lot_")))n.protocol=protocol(values,old);
  return n;
 }
 function history(state,clientId,exclude=""){
  const appointments=state.appointments.filter(a=>a.client===clientId&&a.id!==exclude).sort((a,b)=>(b.date+" "+b.time).localeCompare(a.date+" "+a.time));
  return appointments.map(a=>({appointment:a,record:state.exam.find(x=>x.appointment===a.id)}));
 }
 function repairHistory(state,clientId,exclude=""){
  const result={};
  for(const x of history(state,clientId,exclude).filter(x=>x.appointment.status==="Concluído"))for(const k of digits){
   const n=x.record?.nailsMap?.[k];if(!n||(!issues.includes(n.status)&&!n.intervention&&n.detachment!=="Sim"))continue;
   if(!result[k])result[k]={count:0,last:x.appointment.date,status:n.detachment==="Sim"?n.status+" · descolamento":n.status,note:n.note||""};result[k].count++;
  }
  return result;
 }
 function filterHistory(rows,criteria={}){
  return rows.filter(({appointment:a,record:r})=>(!criteria.from||a.date>=criteria.from)&&(!criteria.to||a.date<=criteria.to)&&(!criteria.service||a.service===criteria.service)&&(!criteria.status||a.status===criteria.status)&&(!criteria.professional||r?.professional===criteria.professional));
 }
 return Object.freeze({digits,names,states,techniques,interventions,steps,choices,gelKinds,protocol,label,record,history,repairHistory,filterHistory,photoKey,validDate});
});
