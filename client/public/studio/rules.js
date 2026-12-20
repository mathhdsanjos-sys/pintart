"use strict";
(function(root,factory){
  const rules=factory();
  if(typeof module==="object"&&module.exports) module.exports=rules;
  else root.StudioRules=Object.freeze(rules);
})(typeof window!=="undefined"?window:globalThis,function(){
  const activeStatuses=new Set(["Pendente","Confirmado","Concluído"]);
  const terminalStatuses=new Set(["Concluído","Cancelado","No show"]);
  const methods=["Pix","Cartão","Dinheiro","Transferência"];
  const clone=value=>JSON.parse(JSON.stringify(value));
  const roundMoney=value=>Math.round((Number(value)+Number.EPSILON)*100)/100;
  const quantity=value=>Math.round(Number(value)*1e6)/1e6;
  function number(value,label,min=0,max=Number.MAX_SAFE_INTEGER,integer=false){
    if(value===null||value===undefined||String(value).trim()==="")throw Error(label+" é obrigatório.");
    const n=Number(value);
    if(!Number.isFinite(n)||n<min||n>max||(integer&&!Number.isInteger(n)))throw Error(label+" inválido.");
    return n;
  }
  function isDate(value){
    if(typeof value!=="string"||!/^\d{4}-\d{2}-\d{2}$/.test(value))return false;
    const d=new Date(value+"T00:00:00Z");return !Number.isNaN(d.valueOf())&&d.toISOString().slice(0,10)===value;
  }
  function minutes(value){
    if(typeof value!=="string"||!/^([01]\d|2[0-3]):[0-5]\d$/.test(value))throw Error("Horário inválido.");
    const [h,m]=value.split(":").map(Number);return h*60+m;
  }
  function effectivePrice(state,service,date){
    const applicable=(state.revisions||[]).filter(r=>r.service===service.id&&isDate(r.date)&&r.date<=date).sort((a,b)=>b.date.localeCompare(a.date));
    return roundMoney(number(applicable[0]?.price??service.price,"Preço"));
  }
  function parseRecipe(text,stock){
    const quantities=new Map();
    if(!String(text||"").trim())return [];
    for(const item of String(text).split(",")){
      const parts=item.trim().split(":");
      if(parts.length!==2)throw Error("Use ID:quantidade na ficha técnica.");
      const pid=parts[0].trim(),p=stock.find(s=>s.id===pid);
      if(!p)throw Error("Insumo inexistente na ficha técnica: "+pid);
      const q=number(parts[1].trim(),"Quantidade de "+p.name,0.000001);
      quantities.set(pid,quantity((quantities.get(pid)||0)+q));
    }
    return [...quantities].map(([pid,q])=>({pid,q}));
  }
  function bookingQuote(state,clientId,serviceId,date,extras){
    if(!isDate(date))throw Error("Data inválida.");
    const client=state.clients.find(c=>c.id===clientId),service=state.services.find(s=>s.id===serviceId&&s.active);
    if(!client||!service)throw Error("Selecione uma cliente e um serviço ativo.");
    extras=number(extras,"Reparos",0,10,true);
    const duration=number(client.custom?.[service.id]??service.duration,"Duração",5,1440,true)+10*extras;
    if(duration>1440)throw Error("Duração excede um dia.");
    return {duration, price:roundMoney(effectivePrice(state,service,date)+20*extras)};
  }
  function checkSlot(state,appointment,ignoreId){
    const start=minutes(appointment.time),duration=number(appointment.duration,"Duração",5,1440,true);
    if(!isDate(appointment.date))throw Error("Data inválida.");
    if(start<minutes(state.settings.start)||start+duration>minutes(state.settings.end))throw Error("O procedimento não cabe no horário de atendimento.");
    if(state.appointments.some(a=>a.id!==ignoreId&&a.date===appointment.date&&activeStatuses.has(a.status)&&minutes(a.time)<start+duration&&minutes(a.time)+Number(a.duration)>start))throw Error("Conflito de horário. Escolha outra vaga.");
  }
  function changeStatus(state,aid,target){
    const draft=clone(state),a=draft.appointments.find(x=>x.id===aid);
    if(!a)throw Error("Atendimento não encontrado.");
    if(a.status===target)return state;
    if(terminalStatuses.has(a.status))throw Error("Atendimento encerrado. Não é permitido alterar seu status.");
    if(!["Confirmado","Cancelado","No show"].includes(target))throw Error("Status inválido.");
    if(target==="Confirmado")checkSlot(draft,a,aid);
    if(target==="No show"){
      const c=draft.clients.find(x=>x.id===a.client);
      if(!c)throw Error("Cliente não encontrada.");
      c.noshow=number(c.noshow??0,"Faltas",0,1000000,true)+1;
    }
    a.status=target;
    return draft;
  }
  function completeAppointment(state,aid,{today,id,method}){
    if(!isDate(today))throw Error("Data de recebimento inválida.");
    if(!methods.includes(method))throw Error("Informe a forma de pagamento utilizada.");
    const old=state.appointments.find(a=>a.id===aid);
    if(!old)throw Error("Atendimento não encontrado.");
    if(terminalStatuses.has(old.status))throw Error("Atendimento já encerrado.");
    const draft=clone(state),a=draft.appointments.find(x=>x.id===aid);
    const s=draft.services.find(x=>x.id===a.service),c=draft.clients.find(x=>x.id===a.client);
    if(!s||!c)throw Error("Serviço ou cliente não encontrado.");
    if(draft.ledger.some(x=>x.appointmentId===aid))throw Error("Já existe lançamento vinculado a este atendimento.");
    const price=roundMoney(number(a.price,"Valor do atendimento"));
    const recipe=parseRecipe(s.recipe,draft.stock);
    const extras=number(a.extras??0,"Reparos",0,10,true);
    if(extras){
      if(!s.repairStock||!draft.stock.some(p=>p.id===s.repairStock))throw Error("Configure o insumo utilizado nos reparos do serviço antes de concluir.");
      const additional=quantity(number(s.repairConsumption,"Consumo por reparo",0.000001)*extras);
      const existing=recipe.find(r=>r.pid===s.repairStock);
      if(existing)existing.q=quantity(existing.q+additional);
      else recipe.push({pid:s.repairStock,q:additional});
    }
    let cost=0;
    if(s.kit){
      const k=draft.kits.find(x=>x.id===s.kit);
      if(!k)throw Error("Kit descartável não encontrado.");
      for(const i of k.items||[])cost+=number(i.cost,"Preço do kit")/number(i.qty,"Quantidade do kit",0.000001)*number(i.consume,"Consumo do kit");
    }
    for(const {pid,q} of recipe){
      const p=draft.stock.find(x=>x.id===pid);
      const pack=number(p.pack,"Embalagem",0.000001),sealed=number(p.sealed,"Embalagens lacradas",0,1000000,true),open=number(p.open,"Saldo aberto",0,pack);
      if(quantity(open+sealed*pack)<q)throw Error("Saldo insuficiente de "+p.name+". Registre uma compra antes de concluir.");
      cost+=q*number(p.cost,"Custo da embalagem")/pack;
    }
    for(const {pid,q} of recipe){
      const p=draft.stock.find(x=>x.id===pid);
      if(q<=p.open)p.open=quantity(p.open-q);
      else {
        const need=quantity(q-p.open);
        const opened=Math.ceil((need-1e-9)/p.pack);
        if(opened>p.sealed)throw Error("Saldo insuficiente de "+p.name+".");
        p.sealed-=opened;
        p.open=quantity(Math.max(0,opened*p.pack-need));
        draft.movements.push({id:id(),date:today,product:p.id,type:"Abertura",qty:quantity(opened*p.pack),note:"Abertura de "+opened+" embalagem(ns) por atendimento",appointmentId:aid});
      }
      draft.movements.push({id:id(),date:today,product:p.id,type:"Baixa",qty:q,note:"Atendimento "+c.name,appointmentId:aid});
    }
    a.cost=roundMoney(cost);a.status="Concluído";a.completedAt=today;a.paymentMethod=method;
    if(!s.secondary&&s.maintenance>0&&(!c.last||a.date>c.last))c.last=a.date;
    if(draft.settings.loyalty)c.cashback=roundMoney(number(c.cashback??0,"Cashback")+price*number(draft.settings.cashback,"Percentual",0,100)/100);
    draft.ledger.push({id:id(),date:today,type:"Entrada",desc:s.name+" · "+c.name,cat:"Serviços",amount:price,status:"Pago",method,appointmentId:aid});
    return draft;
  }
  function registerPurchase(state,input,{id,method}){
    if(!methods.includes(method))throw Error("Forma de pagamento inválida.");
    if(!isDate(input.date))throw Error("Data da compra inválida.");
    const qty=number(input.qty,"Quantidade de embalagens",1,1000000,true);
    const total=roundMoney(number(input.total,"Valor total"));
    const draft=clone(state),p=draft.stock.find(x=>x.id===input.product);
    if(!p)throw Error("Selecione um insumo.");
    const pack=number(p.pack,"Conteúdo por embalagem",0.000001);
    p.sealed=number(p.sealed,"Embalagens lacradas",0,1000000,true)+qty;
    p.cost=total/qty;draft.shopping[p.id]="Comprado";
    const purchaseId=id();
    draft.ledger.push({id:id(),date:input.date,type:"Saída",desc:"Compra: "+p.name,cat:"Estoque",amount:total,status:"Pago",method,purchaseId});
    draft.movements.push({id:id(),date:input.date,product:p.id,type:"Compra",qty:quantity(qty*pack),note:"Lote "+(input.lot||"não informado")+" · validade "+(input.expiry||"não informada"),purchaseId});
    return draft;
  }
  function safeCsvCell(value){
    let val=typeof value==="object"?JSON.stringify(value):String(value??"");
    if(/^[\s\uFEFF]*[=+@-]/.test(val)||/^[\t\r\n]/.test(val))val="'"+val;
    return '"'+val.replaceAll('"','""')+'"';
  }
  return {methods,number,isDate,minutes,roundMoney,effectivePrice,parseRecipe,bookingQuote,checkSlot,changeStatus,completeAppointment,registerPurchase,safeCsvCell};
});
