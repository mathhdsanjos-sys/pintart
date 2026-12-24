"use strict";
const StudioDirectory=(()=>{
 const categories=["Materiais","Manutenção predial","Equipamentos","Descartáveis","Outros"];
 const active=s=>!!s&&s.active!==false;
 const whatsapp=s=>{const n=String(s?.phone||"").replace(/\D/g,"");return /^55\d{10,11}$/.test(n)?"https://wa.me/"+n:""};
 function supplier(v,existing={}) {
  const str=(k,max,needed=false)=>{const x=String(v[k]||"").trim();if(x.length>max||needed&&!x)throw Error("Confira os campos do fornecedor.");return x};
  const name=str("name",150,true),cat=str("cat",60,true),email=str("email",254),website=str("website",500);
  if(!categories.includes(cat))throw Error("Categoria inválida.");
  if(email&&!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email))throw Error("E-mail inválido.");
  if(website){try{const u=new URL(website);if(u.protocol!=="https:"||!u.hostname||u.username||u.password)throw Error()}catch{throw Error("Informe um endereço HTTPS válido.")}}
  return {...existing,name,cat,contact:str("contact",120),phone:str("phone",20),email,city:str("city",120),website,terms:str("terms",500),notes:str("notes",1000),active:v.active==="Ativo"};
 }
 function quote(state,v,id,today){
  const s=state.suppliers.find(s=>s.id===v.supplier&&active(s)),p=state.stock.find(p=>p.id===v.product);
  if(!s||!p)throw Error("Selecione fornecedor ativo e insumo.");
  if(!StudioRules.isDate(v.date)||v.date>today||v.validUntil&&(!StudioRules.isDate(v.validUntil)||v.validUntil<v.date))throw Error("Datas da cotação inválidas.");
  if((state.supplierQuotes||[]).some(q=>q.id!==id&&q.supplier===s.id&&q.product===p.id&&q.date===v.date))throw Error("Já existe cotação deste fornecedor e insumo nesta data; edite o registro.");
  const qty=StudioRules.number(v.qty,"Embalagens",1,100000,true),price=StudioRules.roundMoney(StudioRules.number(v.price,"Preço por embalagem",0,1e7)),freight=StudioRules.roundMoney(StudioRules.number(v.freight,"Frete total",0,1e7));
  if(price*qty+freight>1e9)throw Error("Valor total acima do permitido.");
  const note=String(v.note||"").trim();if(note.length>500)throw Error("Observação muito longa.");
  return {id,supplier:s.id,product:p.id,date:v.date,validUntil:v.validUntil||"",qty,price,freight,packSize:p.pack,measure:p.measure||"",note};
 }
 const landed=q=>StudioRules.roundMoney(q.qty*q.price+q.freight);
 const perPack=q=>landed(q)/q.qty;
 function comparison(state,product,today){
  const p=state.stock.find(x=>x.id===product);if(!p)return [];
  const latest=new Map();
  for(const q of (state.supplierQuotes||[]).filter(q=>!q.archivedAt&&q.product===product&&q.date<=today&&(!q.validUntil||q.validUntil>=today)&&q.packSize===p.pack&&q.measure===(p.measure||"")&&state.suppliers.some(s=>s.id===q.supplier&&active(s))).sort((a,b)=>b.date.localeCompare(a.date)||b.id.localeCompare(a.id))){
   if(!latest.has(q.supplier))latest.set(q.supplier,q);
  }
  return [...latest.values()].sort((a,b)=>perPack(a)-perPack(b)||a.supplier.localeCompare(b.supplier));
 }
 function purchases(state){
  const paid=new Map(state.ledger.filter(l=>l.purchaseId&&l.type==="Saída"&&l.status==="Pago").map(l=>[l.purchaseId,l]));
  return state.movements.filter(m=>m.type==="Compra"&&m.purchaseId&&paid.has(m.purchaseId)).map(m=>({movement:m,ledger:paid.get(m.purchaseId),supplier:state.suppliers.find(s=>s.id===m.supplierId),product:state.stock.find(p=>p.id===m.product)})).sort((a,b)=>b.ledger.date.localeCompare(a.ledger.date));
 }
 return {categories,active,whatsapp,supplier,quote,landed,perPack,comparison,purchases};
})();
