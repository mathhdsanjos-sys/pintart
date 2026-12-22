"use strict";
(function(root,factory){
 const api=factory();if(typeof module==="object"&&module.exports)module.exports=api;else root.StudioAttendanceReport=Object.freeze(api);
})(typeof window!=="undefined"?window:globalThis,function(){
 const money=c=>(c/100).toLocaleString("pt-BR",{style:"currency",currency:"BRL"});
 const date=s=>/^\d{4}-\d{2}-\d{2}$/.test(s||"")?s.slice(8,10)+"/"+s.slice(5,7)+"/"+s.slice(0,4):"Não informada";
 const clean=v=>String(v??"").replace(/[\x00-\x1f\x7f]/g," ").replace(/\s+/g," ").trim();
 function cents(v){if(v===null||v===undefined||v===""||!Number.isFinite(Number(v))||Number(v)<0||!Number.isSafeInteger(Math.round(Number(v)*100)))throw Error("Valor inválido no relatório.");return Math.round(Number(v)*100)}
 function details(l){
  if(l.method==="Misto"&&Array.isArray(l.payments)&&l.payments.length>0){
   const parts=l.payments.map(p=>({method:clean(p.method)||"Não informada",amount:cents(p.amount)}));
   if(parts.reduce((n,p)=>n+p.amount,0)===cents(l.amount))return parts.map(p=>p.method+" "+money(p.amount)).join(" + ");
   return "Misto (divisão divergente) "+money(cents(l.amount));
  }
  return (clean(l.method)||"Não informada")+" "+money(cents(l.amount));
 }
 function summarize(data){
  if(data?.format!=="attendance_pdf"||!Array.isArray(data.payload?.appointments)||!Array.isArray(data.payload?.ledger)||!/^\d{4}-\d{2}-\d{2}$/.test(data.from)||!/^\d{4}-\d{2}-\d{2}$/.test(data.to)||data.from>data.to)throw Error("Relatório inválido.");
  const rows=[], totals={completed:0,net:0,linkedPaid:0,linkedRefund:0,linkedPending:0,received:0,paid:0,receivable:0,payable:0};
  for(const l of data.payload.ledger){
   if(l.date<data.from||l.date>data.to||!["Entrada","Saída"].includes(l.type))continue;
   totals[l.status==="Pago"?(l.type==="Entrada"?"received":"paid"):(l.type==="Entrada"?"receivable":"payable")]+=cents(l.amount);
  }
  for(const a of data.payload.appointments){
   if(a.completedAt<data.from||a.completedAt>data.to)continue;
   const gross=cents(a.price),discount=cents(a.cashbackDiscount??0);
   if(discount>gross)throw Error("Desconto superior ao valor do atendimento.");
   let received=0,pending=0,refunded=0;const payments=[];
   for(const l of [...(a.payments||[])].sort((x,y)=>String(x.date).localeCompare(String(y.date))||String(x.id).localeCompare(String(y.id)))){
    const amount=cents(l.amount),paid=l.status==="Pago";
    if(l.type==="Entrada"){if(paid)received+=amount;else pending+=amount;}
    else if(l.type==="Saída"&&paid)refunded+=amount;else continue;
    const label=l.type==="Saída"?"Estorno":!paid?"Pendente":l.kind==="advance"?"Sinal":"Recebido";
    payments.push(date(l.date)+" · "+label+": "+details(l));
   }
   if(!payments.length)payments.push("Sem lançamento vinculado"+(a.paymentMethod?" · forma informada: "+clean(a.paymentMethod):""));
   const row={id:String(a.id),day:a.completedAt,scheduledDay:a.date,time:/^([01]\d|2[0-3]):[0-5]\d$/.test(a.time||"")?a.time:"—",client:clean(a.client_name)||"Cliente não identificada",service:clean(a.service_name)||"Serviço não identificado",gross,discount,net:gross-discount,received,refunded,pending,payments};
   rows.push(row);totals.completed++;totals.net+=row.net;totals.linkedPaid+=received;totals.linkedRefund+=refunded;totals.linkedPending+=pending;
  }
  rows.sort((a,b)=>a.day.localeCompare(b.day)||a.time.localeCompare(b.time)||a.id.localeCompare(b.id));
  totals.balance=totals.received-totals.paid;
  const receiptsAvailable=Array.isArray(data.payload.receipts);
  const receipts=(receiptsAvailable?data.payload.receipts:[]).filter(x=>x.payment_date>=data.from&&x.payment_date<=data.to).map(x=>{
   if(!/^\d{1,19}$/.test(String(x.receipt_no))||!/^\d{4}-\d{2}-\d{2}$/.test(x.payment_date)||typeof x.voided!=="boolean")throw Error("Recibo inválido no resumo.");
   return {number:"PT-"+String(x.receipt_no).padStart(6,"0"),day:x.payment_date,client:clean(x.client_name)||"Cliente não identificado",service:clean(x.service_name)||"Serviço não identificado",amount:cents(x.amount),method:clean(x.payment_method)||"Não informada",voided:x.voided};
  }).sort((a,b)=>a.day.localeCompare(b.day)||a.number.localeCompare(b.number,"pt-BR",{numeric:true}));
  return {from:data.from,to:data.to,rows,totals,receipts,receiptsAvailable};
 }
 const special={"€":128,"‘":145,"’":146,"“":147,"”":148,"–":150,"—":151,"…":133};
 const hex=s=>Array.from(clean(s),c=>(special[c]??(c.charCodeAt(0)>=32&&c.charCodeAt(0)<=255?c.charCodeAt(0):63)).toString(16).padStart(2,"0")).join("");
 // Conservative Helvetica width approximation: units are 5pt at 10pt font,
 // including uppercase and unusually wide characters. Prevents overflow.
 function wrap(s,max){
  const result=[];let line="",width=0;
  for(const c of clean(s)){
   const weight=/[WM@%]/.test(c)?2:/[A-ZÀ-Þ]/.test(c)?1.6:/[ilI.,:;!' ]/.test(c)?.8:1.25;
   if(width+weight>max&&line){
    const split=line.lastIndexOf(" ");
    if(split>0&&split>line.length/2){const tail=line.slice(split+1);result.push(line.slice(0,split));line=tail;width=tail.length*2;}
    else {result.push(line.trim());line="";width=0}
   }
   line+=c;width+=weight;
  }
  if(line.trim())result.push(line.trim());return result.length?result:["—"]
 }
 function build(data){
  const r=summarize(data),pages=[];let body="",y=0;
  const write=(s,x,yy,size=10,bold=false)=>{body+="BT /"+(bold?"F2":"F1")+" "+size+" Tf 0.08 0.16 0.24 rg "+x+" "+yy+" Td <"+hex(s)+"> Tj ET\n"};
  const line=yy=>body+="0.78 0.70 0.61 RG 0.5 w 36 "+yy+" m 559 "+yy+" l S\n";
  function page(){
   if(body)pages.push(body);body="";
   write("PINTART ESMALTERIA",36,797,19,true);write("Resumo detalhado de atendimentos",36,775,14,true);
   write("Período: "+date(r.from)+" a "+date(r.to)+" | Documento gerencial privado",36,754,10);line(740);
   y=720;
  }
  const ensure=h=>{if(y-h<67)page()};
  function paragraph(s,size=10,bold=false){for(const part of wrap(s,88)){ensure(14);write(part,36,y,size,bold);y-=14}}
  page();
  paragraph("Atendimentos concluídos: "+r.totals.completed+"   |   Valor líquido dos serviços: "+money(r.totals.net),11,true);
  paragraph("Caixa no período: Recebido "+money(r.totals.received)+"  /  Pago "+money(r.totals.paid),10);
  paragraph("Resultado: "+money(r.totals.balance)+"  |  A receber: "+money(r.totals.receivable)+"  |  A pagar: "+money(r.totals.payable),10);
  paragraph("Pagamentos vinculados aos atendimentos (inclusive de outras datas): "+money(r.totals.linkedPaid)+"; estornos: "+money(r.totals.linkedRefund)+".",9);
  paragraph("Os serviços e o caixa são visões distintas; não some os dois valores.",9);
  y-=10;
  if(!r.rows.length)paragraph("Nenhum atendimento concluído neste período.");
  for(const a of r.rows){
   const title=date(a.day)+"  "+a.time+"  |  "+a.client;
   const titleLines=wrap(title,85),serviceLines=wrap("Procedimento: "+a.service,88);
   ensure(Math.min(115,18+14*(titleLines.length+serviceLines.length+2)));
   line(y+12);
   for(const t of titleLines){ensure(14);write(t,36,y,10,true);y-=14}
   for(const t of serviceLines)paragraph(t);
   if(a.scheduledDay&&a.scheduledDay!==a.day)paragraph("Data original da agenda: "+date(a.scheduledDay),9);
   paragraph("Valor: "+money(a.net)+(a.discount?" (bruto "+money(a.gross)+"; cashback "+money(a.discount)+")":""),10,true);
   for(const p of a.payments)paragraph(p,9);
   if(a.pending)paragraph("Pendente vinculado: "+money(a.pending),9);
   if(a.received-a.refunded!==a.net)paragraph("Recebimento líquido vinculado: "+money(a.received-a.refunded)+" · conferir diferença com valor do serviço.",9);
   y-=12;
  }
  if(r.receiptsAvailable){
   ensure(70);line(y+12);paragraph("Recibos registrados no período",12,true);
   paragraph("Por data de pagamento. Registro informativo: valores de recibos não são somados novamente ao caixa ou aos serviços.",9);
   paragraph("Ativos: "+r.receipts.filter(x=>!x.voided).length+" · Cancelados: "+r.receipts.filter(x=>x.voided).length,10);
   if(!r.receipts.length)paragraph("Nenhum recibo registrado neste período.");
   for(const x of r.receipts){
    ensure(60);paragraph(date(x.day)+" | "+x.number+" | "+(x.voided?"CANCELADO — SEM VALIDADE":"Ativo"),10,true);
    paragraph(x.client+" · "+x.service,10);
    paragraph("Valor: "+money(x.amount)+" · "+x.method,10);y-=6;
   }
  }
  ensure(28);line(y+12);paragraph("Documento gerencial. Não substitui NFS-e, recibo individual ou escrituração fiscal.",9);
  pages.push(body);
  const objects=["<< /Type /Catalog /Pages 2 0 R >>","<< /Type /Pages /Kids ["+pages.map((_,i)=>(5+2*i)+" 0 R").join(" ")+"] /Count "+pages.length+" >>","<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>","<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>"];
  pages.forEach((p,i)=>{
   const footer="BT /F1 9 Tf 0.35 0.35 0.35 rg 36 37 Td <"+hex("Pintart | Confidencial · Página "+(i+1)+" de "+pages.length)+"> Tj ET\n";p+=footer;
   objects.push("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> /Contents "+(6+2*i)+" 0 R >>","<< /Length "+p.length+" >>\nstream\n"+p+"endstream");
  });
  let out="%PDF-1.4\n";const offsets=[0];objects.forEach((o,i)=>{offsets.push(out.length);out+=(i+1)+" 0 obj\n"+o+"\nendobj\n"});const start=out.length;
  out+="xref\n0 "+offsets.length+"\n0000000000 65535 f \n"+offsets.slice(1).map(n=>String(n).padStart(10,"0")+" 00000 n \n").join("")+"trailer\n<< /Size "+offsets.length+" /Root 1 0 R >>\nstartxref\n"+start+"\n%%EOF\n";
  return new TextEncoder().encode(out);
 }
 return {summarize,build,money,date,details};
});

export default globalThis.StudioAttendanceReport;
