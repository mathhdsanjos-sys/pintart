/* Recurrence planning is deterministic, private and does not write until approved. */
(function(root){
 const dayMs=86400000, iso=d=>d.toISOString().slice(0,10), parse=v=>new Date(v+"T12:00:00Z"), valid=v=>/^\d{4}-\d{2}-\d{2}$/.test(v||"")&&!Number.isNaN(parse(v).valueOf())&&iso(parse(v))===v;
 const weekday=d=>parse(d).getUTCDay();
 const addDays=(d,n)=>iso(new Date(parse(d).getTime()+n*dayMs));
 function addMonths(d,n){const start=parse(d),x=new Date(start);x.setUTCDate(1);x.setUTCMonth(x.getUTCMonth()+n);const last=new Date(Date.UTC(x.getUTCFullYear(),x.getUTCMonth()+1,0,12)).getUTCDate();x.setUTCDate(Math.min(start.getUTCDate(),last));return iso(x)}
 const active=a=>["Pendente","Confirmado"].includes(a.status);
 const slotActive=a=>active(a)||a.status==="Concluído";
 const minutes=v=>{if(!/^([01]\d|2[0-3]):[0-5]\d$/.test(v||""))throw Error("Horário inválido.");return Number(v.slice(0,2))*60+Number(v.slice(3))};
 const dateTime=a=>a.date+"T"+a.time;
 const sorted=a=>a.slice().sort((x,y)=>dateTime(x).localeCompare(dateTime(y)));
 const future=(state,sid,today,nowTime="00:00")=>sorted(state.appointments.filter(a=>a.recurrenceId===sid&&active(a)&&dateTime(a)>today+"T"+nowTime));
 function dates(config,today){
   const {start,end}=config,w=Number(config.weekday),freq=Number(config.frequency);
   if(!valid(start)||!valid(end)||start<today||end<start||end>addMonths(start,60)||!Number.isInteger(w)||w<0||w>6||!Number.isInteger(freq)||freq<1||freq>12)throw Error("Confira o período (até 5 anos), o dia e a frequência.");
   minutes(config.time);
   let d=addDays(start,(w-weekday(start)+7)%7),result=[];
   while(d<=end){result.push(d);if(result.length>270)throw Error("O período gera horários demais. Reduza a duração.");d=addDays(d,freq*7)}
   if(!result.length)throw Error("Nenhuma data corresponde ao período escolhido.");
   return result;
 }
 function generate(config,today,existing,id){
   return dates(config,today).map((date,i)=>({id:existing[i]?.id||id(),existingId:existing[i]?.id||"",date,time:config.time}));
 }
 function review(state,config,rows,targetIds,today,nowTime,rules){
   const blocked=new Set(targetIds),outside=state.appointments.filter(a=>!blocked.has(a.id)&&slotActive(a));
   const appointments=new Map(state.appointments.map(a=>[a.id,a]));
   const cfg=state.settings,service=state.services.find(x=>x.id===config.service),c=state.clients.find(x=>x.id===config.client);
   const reviewed=rows.map(row=>{
     const issues=[],warnings=[];let duration=0,price=0;
     if(!c||!service||!service.active)issues.push("Cliente ou procedimento indisponível.");
     if(!valid(row.date)||row.date<today||row.date===today&&row.time<=nowTime)issues.push("Escolha data e horário futuros.");
     try{
       const old=row.existingId?appointments.get(row.existingId):null;
       if(row.existingId&&(!old||!active(old)||old.client!==config.client||old.service!==config.service||!blocked.has(old.id)))throw Error("Atendimento original alterado.");
       ({duration,price}=old?{duration:old.duration,price:old.price}:rules.bookingQuote(state,config.client,config.service,row.date,0));
       const t=minutes(row.time);if(t+duration>1440)issues.push("O atendimento deve terminar no mesmo dia.");if(!rules.fitsWorkPeriod(cfg,row.date,t,duration,false))warnings.push("Encaixe: fora do expediente ou durante um intervalo.");
       if(rules.blocked(state,row.date,t,t+duration))issues.push("Conflito com compromisso pessoal.");
       if(valid(row.date)&&outside.some(a=>a.date===row.date&&minutes(a.time)<t+duration&&minutes(a.time)+a.duration>t))warnings.push("Encaixe: sobreposição com outro atendimento na agenda.");
     }catch(err){issues.push(err.message)}
     return {...row,duration,price,issues,warnings};
   });
   for(let i=0;i<reviewed.length;i++)for(let j=i+1;j<reviewed.length;j++){
     const a=reviewed[i],b=reviewed[j];if(a.date!==b.date||!a.duration||!b.duration)continue;
     try{if(minutes(a.time)<minutes(b.time)+b.duration&&minutes(a.time)+a.duration>minutes(b.time)){
       if(!a.warnings.includes("Encaixe: sobreposição dentro da sequência."))a.warnings.push("Encaixe: sobreposição dentro da sequência.");
       if(!b.warnings.includes("Encaixe: sobreposição dentro da sequência."))b.warnings.push("Encaixe: sobreposição dentro da sequência.");
     }}catch{}
   }
   const names=["domingo","segunda","terca","quarta","quinta","sexta","sabado"];
   const open=String(cfg.days||"").normalize("NFD").replace(/[\u0300-\u036f]/g,"").toLowerCase().replace(/-feira/g,"").replace(/\s+e\s+/g,",").split(",").map(x=>x.trim());
   const list=sorted(reviewed);
   let prior=c?.last||"";
   for(const row of list){if(valid(row.date)){
     if(!cfg.weeklyHours&&!open.includes(names[weekday(row.date)]))row.warnings.push("Dia fora da abertura online (reserva manual).");
     if(service?.max&&prior&&valid(prior)&&row.date>addDays(prior,service.max))row.warnings.push("Revise o prazo máximo de manutenção deste procedimento.");
     prior=row.date;
   }}
   return {rows:reviewed,valid:reviewed.length>0&&reviewed.every(r=>!r.issues.length)};
 }
 function makeAppointment(row,config,status){return {id:row.id,client:config.client,service:config.service,date:row.date,time:row.time,duration:row.duration,price:row.price,status,extras:0,notes:"",inspiration:"",recurrenceId:config.id}}
 function plan(config,review,targetIds,state,id,updateMeta,createdAt){
   if(!review.valid)throw Error("Resolva todos os conflitos antes de salvar.");
   const selected=new Set(review.rows.map(r=>r.existingId).filter(Boolean));
   const remove=targetIds.filter(x=>!selected.has(x));
   const appointments=new Map(state.appointments.map(a=>[a.id,a]));
   const moves=review.rows.filter(r=>r.existingId).filter(r=>{const a=appointments.get(r.existingId);return a.date!==r.date||a.time!==r.time}).map(r=>{const a=appointments.get(r.existingId);return {appointmentId:a.id,oldDate:a.date,oldTime:a.time,newDate:r.date,newTime:r.time}});
   const add=review.rows.filter(r=>!r.existingId).map(r=>makeAppointment(r,config,"Confirmado"));
   return {id,sequenceId:config.id,createdAt,moves,add,cancel:remove,meta:updateMeta?config:null};
 }
 const api=Object.freeze({valid,dateTime,sorted,future,dates,generate,review,makeAppointment,plan,addDays,addMonths,active});
 if(typeof module==="object"&&module.exports)module.exports=api;else root.StudioRecurring=api;
})(globalThis);
