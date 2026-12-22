"use strict";
(function(root,factory){
 const helpers=typeof module==="object"&&module.exports?factory(require("./rules.js")):factory(root.StudioRules);
 if(typeof module==="object"&&module.exports)module.exports=helpers;else root.StudioFinancePlanning=Object.freeze(helpers);
})(typeof window!=="undefined"?window:globalThis,function(rules){
 const {isDate,number,fixedDue,fixedOccurrences,validMonth,netPrice,pixAdvance,centers}=rules;
 const monthNumber=m=>Number(m.slice(0,4))*12+Number(m.slice(5,7))-1;
 const monthAt=n=>String(Math.floor(n/12)).padStart(4,"0")+"-"+String(n%12+1).padStart(2,"0");
  // Card installments are independent cash obligations, not another expense on purchase day.
  function installmentRows(input,ctx){
    const desc=String(input.desc||"").trim(),card=String(input.card||"").trim(),cat=String(input.cat||"").trim();
    if(!desc||desc.length>350||!card||card.length>60||!cat||cat.length>150)throw Error("Informe descrição, categoria e apelido do cartão.");
    if(!isDate(input.purchaseDate)||input.purchaseDate>ctx.today||!isDate(input.firstDue)||input.firstDue<input.purchaseDate)throw Error("Confira a data da compra e o primeiro vencimento.");
    const count=number(input.count,"Parcelas",1,48,true),raw=number(input.amount,"Valor total",.01,100000000),cents=Math.round(raw*100);
    if(Math.abs(raw-cents/100)>1e-8||cents<count)throw Error("Valor inválido para o número de parcelas.");
    const group=ctx.id(),month=monthNumber(input.firstDue.slice(0,7)),dueDay=Number(input.firstDue.slice(8)),base=Math.floor(cents/count),extra=cents%count;
    return Array.from({length:count},(_,i)=>{
      const dueDate=fixedDue(monthAt(month+i),dueDay);
      return {id:ctx.id(),type:"Saída",amount:(base+(i<extra?1:0))/100,desc:desc+" · "+(i+1)+"/"+count,cat,costCenter:centers.includes(input.costCenter)?input.costCenter:"Outros",method:"Cartão",status:"A pagar",date:dueDate,installmentDue:dueDate,installmentGroupId:group,installmentIndex:i+1,installmentCount:count,installmentDescription:desc,cardName:card,purchaseDate:input.purchaseDate};
    });
  }
  function settleInstallment(row,date,today,receiptRef=""){
    if(!row?.installmentGroupId||row.type!=="Saída"||row.status!=="A pagar")throw Error("Parcela indisponível para pagamento.");
    if(!isDate(date)||date>today||date<row.purchaseDate)throw Error("Informe a data efetiva do pagamento, entre a compra e hoje.");
    if(String(receiptRef).length>200)throw Error("Referência muito longa.");
    return {...row,date,status:"Pago",receiptRef:String(receiptRef).trim()};
  }
  function cashProjection(state,start,count,today){
    if(!validMonth(start)||!isDate(today)||![3,6,12,24].includes(count))throw Error("Período inválido.");
    const idx=monthNumber(start),ledger=state.ledger||[],cents=v=>Math.round(Number(v||0)*100);
    const paidBefore=ledger.filter(x=>x.status==="Pago"&&x.date<start+"-01"&&x.date<=today).reduce((n,x)=>n+(x.type==="Entrada"?1:-1)*cents(x.amount),0);
    let balance=paidBefore;
    const rows=Array.from({length:count},(_,i)=>{
      const month=monthAt(idx+i),r={month,received:0,paid:0,receivable:0,payable:0,fixed:0,installments:0,sporadic:0,appointments:0,details:[]};
      for(const l of ledger.filter(x=>x.date?.slice(0,7)===month)){
        const paid=l.status==="Pago"&&l.date<=today,amount=cents(l.amount);
        if(l.type==="Entrada"){r[paid?"received":"receivable"]+=amount}
        else if(l.type==="Saída"){
          r[paid?"paid":"payable"]+=amount;
          if(!paid){r[l.fixedExpenseId?"fixed":l.installmentGroupId?"installments":"sporadic"]+=amount;r.details.push({date:l.date,desc:l.desc,amount:amount/100,kind:l.fixedExpenseId?"Fixa":l.installmentGroupId?"Cartão · "+l.cardName:"Eventual",status:l.status,id:l.id});}
        }
      }
      for(const f of fixedOccurrences(state,month).filter(x=>!x.entry)){
        const a=cents(f.amount);r.payable+=a;r.fixed+=a;r.details.push({date:f.due,desc:f.name,amount:a/100,kind:"Fixa prevista",status:"Prevista"});
      }
      for(const a of (state.appointments||[]).filter(x=>x.date>=today&&x.date.slice(0,7)===month&&x.status==="Confirmado")){
        const accounted=ledger.filter(x=>x.appointmentId===a.id&&x.type==="Entrada").reduce((n,x)=>n+cents(x.amount),0);
        r.appointments+=Math.max(0,cents(netPrice(a))-cents(pixAdvance(state,a.id).received)-accounted);
      }
      r.result=r.received-r.paid+r.receivable+r.appointments-r.payable;balance+=r.result;r.balance=balance;
      r.details.sort((a,b)=>a.date.localeCompare(b.date));
      for(const k of ["received","paid","receivable","payable","fixed","installments","sporadic","appointments","result","balance"])r[k]/=100;
      return r;
    });
    return {opening:paidBefore/100,rows,overdue:ledger.filter(x=>x.date<today&&x.status!=="Pago").map(x=>({...x})),priorPending:ledger.filter(x=>x.date<start+"-01"&&x.status!=="Pago").reduce((n,x)=>n+(x.type==="Entrada"?1:-1)*cents(x.amount),0)/100};
  }
 return {installmentRows,settleInstallment,cashProjection};
});
