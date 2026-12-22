(function(root,factory){
 const api=factory();if(typeof module==="object"&&module.exports)module.exports=api;else root.StudioFinancePeriod=api;
})(globalThis,function(){
 "use strict";
 const modes=[["day","Dia"],["week","Semana (seg–dom)"],["month","Mês"],["quarter","Trimestre"],["semester","Semestre"],["year","Ano"],["7d","Últimos 7 dias"],["custom","Intervalo personalizado"],["all","Todos"]];
 function date(s){if(typeof s!=="string"||!/^\d{4}-\d{2}-\d{2}$/.test(s)||s.startsWith("0000"))throw Error("Data inválida.");const d=new Date(s+"T00:00:00Z");if(!Number.isFinite(+d)||d.toISOString().slice(0,10)!==s)throw Error("Data inválida.");return d}
 const iso=d=>{const s=d.toISOString().slice(0,10);date(s);return s};
 function add(s,n){const d=date(s);d.setUTCDate(d.getUTCDate()+n);return iso(d)}
 function month(s,n){const d=date(s);d.setUTCDate(1);d.setUTCMonth(d.getUTCMonth()+n);return iso(d)}
 function bounds(mode,anchor,from,to){
  if(mode==="all")return {from:"0001-01-01",to:"9999-12-31"};
  if(mode==="custom"){date(from);date(to);if(from>to)throw Error("Intervalo inválido.");return {from,to}}
  const d=date(anchor);
  if(mode==="day")return {from:anchor,to:anchor};
  if(mode==="7d")return {from:add(anchor,-6),to:anchor};
  if(mode==="week"){const from=add(anchor,-(d.getUTCDay()+6)%7);return {from,to:add(from,6)}}
  const span={month:1,quarter:3,semester:6,year:12}[mode];if(!span)throw Error("Período inválido.");
  const start=month(anchor,-(d.getUTCMonth()%span));return {from:start,to:start.startsWith("9999")&&d.getUTCMonth()-d.getUTCMonth()%span+span===12?"9999-12-31":add(month(start,span),-1)};
 }
 function shift(mode,anchor,direction){
  if(![-1,1].includes(direction))throw Error("Direção inválida.");
  if(mode==="day"||mode==="week"||mode==="7d")return add(anchor,direction*(mode==="day"?1:7));
  const span={month:1,quarter:3,semester:6,year:12}[mode];if(!span)return anchor;
  return month(bounds(mode,anchor).from,span*direction);
 }
 function summarize(state,range,rules){
  const {from,to}=range;date(from);date(to);if(from>to)throw Error("Intervalo inválido.");
  const daily=(date(to)-date(from))/86400000<32;
  const groups=new Map(),cash={received:0,paid:0,receivable:0,payable:0,balance:0},performance={count:0,gross:0,discount:0,net:0,cost:0,margin:0};
  function group(d){
   if(!rules.isDate(d)||d<from||d>to)return null;
   const key=daily?d:d.slice(0,7);
   if(!groups.has(key))groups.set(key,{ledger:[],appointments:[]});
   return groups.get(key);
  }
  for(const l of state.ledger||[])group(l.date)?.ledger.push(l);
  for(const a of state.appointments||[])if(a.status==="Concluído")group(a.completedAt)?.appointments.push(a);
  const rows=[...groups].sort(([a],[b])=>b.localeCompare(a)).map(([key,data])=>{
   const r=rules.monthlyFinance(data,key.slice(0,7));
   for(const k of Object.keys(cash))cash[k]+=r.cash[k];
   for(const k of Object.keys(performance))performance[k]+=r.performance[k];
   return {key,cash:r.cash,performance:r.performance};
  });
  return {cash,performance,rows,daily};
 }
 return {modes,bounds,shift,summarize};
});
