"use strict";
(function(root,factory){
 const x=factory();if(typeof module==="object"&&module.exports)module.exports=x;else root.StudioAccounting=Object.freeze(x);
})(typeof window!=="undefined"?window:globalThis,function(){
 const MAX_FILE=2097152,ext=Object.freeze({"application/pdf":"pdf","image/jpeg":"jpg","image/png":"png"});
 const enc=new TextEncoder(),uuid=/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/;
 const hex=/^[a-f0-9]{64}$/;
 const text=v=>String(v??"");
 const safeName=n=>text(n).replace(/[\u0000-\u001f\u007f/\\]/g,"_").trim().slice(0,150);
 function matchesFormat(bytes,mime){
  if(!(bytes instanceof Uint8Array)||bytes.length<5)return false;
  if(mime==="application/pdf")return [37,80,68,70,45].every((v,i)=>bytes[i]===v);
  if(mime==="image/jpeg")return bytes[0]===255&&bytes[1]===216&&bytes[2]===255;
  if(mime==="image/png")return [137,80,78,71,13,10,26,10].every((v,i)=>bytes[i]===v);
  return false;
 }
 const sha256=async bytes=>{
  if(!globalThis.crypto?.subtle)throw Error("Use um navegador com HTTPS para verificar a integridade dos arquivos.");
  return Array.from(new Uint8Array(await globalThis.crypto.subtle.digest("SHA-256",bytes)),n=>n.toString(16).padStart(2,"0")).join("");
 };
 async function describeFile(file){
  if(!file||!ext[file.type]||!Number.isInteger(file.size)||file.size<1||file.size>MAX_FILE)throw Error("Selecione PDF, JPG ou PNG de até 2 MB.");
  const bytes=new Uint8Array(await file.arrayBuffer());
  if(bytes.length!==file.size||!matchesFormat(bytes,file.type))throw Error("O conteúdo não corresponde ao formato selecionado.");
  const name=safeName(file.name);
  if(!name)throw Error("Nome de arquivo inválido.");
  return {file_name:name,mime:file.type,file_size:bytes.length,sha256:await sha256(bytes)};
 }
 function validMeta(row){
  return !!row&&uuid.test(row.id||"")&&!!ext[row.mime]&&row.object_key==="evidence/"+row.id+"."+ext[row.mime]&&Number.isInteger(row.file_size)&&row.file_size>=1&&row.file_size<=MAX_FILE&&hex.test(row.sha256||"");
 }
 async function verifyBytes(row,bytes){
  if(!validMeta(row)||!(bytes instanceof Uint8Array)||bytes.length!==row.file_size||!matchesFormat(bytes,row.mime)||await sha256(bytes)!==row.sha256)
   throw Error("Comprovante ausente ou divergente da integridade registrada. A exportação foi interrompida.");
  return bytes;
 }
 const included=row=>row.status==="ready"||row.status==="void";
 const archivePath=row=>{if(!validMeta(row))throw Error("Referência de comprovante inválida.");return "comprovantes/"+row.id+"."+ext[row.mime]};
 function base64(bytes){let b="";for(let i=0;i<bytes.length;i+=16384)b+=String.fromCharCode(...bytes.subarray(i,i+16384));return btoa(b)}
 function fromBase64(value){if(typeof value!=="string"||value.length%4||!/^[A-Za-z0-9+/]*={0,2}$/.test(value))throw Error("Conteúdo de comprovante inválido.");return Uint8Array.from(atob(value),x=>x.charCodeAt(0))}
 const statusLabel=s=>({ready:"Disponível",void:"Invalidado",pending:"Envio pendente",abandoned:"Reserva descartada"})[s]||"Desconhecido";
 const formatLabel=s=>({xlsx:"Excel",monthly_csv:"Relatório CSV",ledger_csv:"Lançamentos CSV",print:"Impressão / PDF",package:"Pacote contábil ZIP",attendance_pdf:"Resumo de atendimentos PDF"})[s]||s;
 const eventLabel=s=>({prepared:"Preparado no servidor",generated:"Arquivo gerado",print_requested:"Impressão solicitada",failed:"Falha na geração"})[s]||s;
 const csv=(rows,safe)=>"\uFEFF"+rows.map(row=>row.map(safe).join(";")).join("\r\n");
 const dec=n=>Number.isFinite(Number(n))&&n!==null&&n!==undefined&&n!==""?Number(n).toFixed(2).replace(".",","):"";
 const methodValue=(x,m)=>x.method==="Misto"?Number(x.payments?.find(y=>y.method===m)?.amount||0):x.method===m?x.amount:0;
 function ledgerCSV(rows,rules){
  return csv([["ID","Data","Tipo","Descrição","Categoria","Centro de custo","Valor (R$)","Status","Forma de pagamento","Pix (R$)","Cartão (R$)","Dinheiro (R$)","Transferência (R$)","Vencimento","Competência registrada","Cliente (ID)","Atendimento (ID)","Venda de curso (ID)","Lançamento relacionado","Referência do comprovante"],...rows.map(x=>[x.id,x.date,x.type,x.desc,x.cat,rules.costCenter(x),dec(x.amount),x.status,x.method,...["Pix","Cartão","Dinheiro","Transferência"].map(m=>dec(methodValue(x,m))),x.dueDate||"",x.fixedMonth||"",x.clientId||x.expenseClientId||"",x.appointmentId||"",x.courseSaleId||"",x.relatedEntryId||x.coursePaymentId||"",x.receiptRef||""])],rules.safeCsvCell)
 }
 function attachmentCSV(rows,rules){
  return csv([["ID","Lançamento","Data original","Descrição original","Tipo de documento","Nome original","Situação","Vínculo atual","Data atual","Tamanho (bytes)","SHA-256 informado e verificado no ZIP","Caminho no ZIP","Nota","Justificativa de invalidação / descarte"],...rows.map(x=>[x.id,x.ledger_id,x.ledger_date,x.ledger_snapshot?.desc,x.category,x.file_name,statusLabel(x.status),x.current_status,x.current_date||"",x.file_size,x.sha256,included(x)?archivePath(x):"",x.note||"",x.close_reason||""])],rules.safeCsvCell)
 }
 function fiscalCSV(p,rules){
  return csv([["Controle gerencial (não substitui nota fiscal)","Competência","Descrição","Receita/valor informado (R$)","Situação","Referência","Data"],...(p.fiscalMonths||[]).map(x=>["Receita fiscal informada",x.id,x.source,dec(x.gross),"Informado manualmente",x.source,x.recordedAt]),...(p.fiscalTasks||[]).map(x=>["Obrigação",x.competence,x.title,dec(x.amount),x.status,x.receiptRef||"",x.due]),...(p.fiscalInvoices||[]).map(x=>["Controle de nota",p.appointments?.find(a=>a.id===x.id)?.completedAt?.slice(0,7),x.id,"",x.status,x.reference||"",x.recordedAt])],rules.safeCsvCell);
 }
 const ptMoney=n=>Number(n/100).toLocaleString("pt-BR",{style:"currency",currency:"BRL"});
 // A one-page management summary (not a tax document). PDF text is hex-encoded
 // WinAnsi, so data cannot inject PDF commands.
 function summaryPdf(data,r){
  const safe=s=>Array.from(text(s).replace(/[\x00-\x1f\x7f]/g," ").slice(0,100),c=>((c.charCodeAt(0)>=32&&c.charCodeAt(0)<=255)?c.charCodeAt(0):63).toString(16).padStart(2,"0")).join("");
  let content="",y=780;
  const line=(s,size=11,bold=false)=>{content+="BT /"+(bold?"F2":"F1")+" "+size+" Tf 0.078 0.157 0.239 rg 48 "+y+" Td <"+safe(s)+"> Tj ET\n";y-=size+10};
  line("PINTART ESMALTERIA",19,true);line("Demonstrativo financeiro gerencial",16,true);
  line("Competência: "+r.month+" | Situação: "+data.month_state);line("Versão: "+data.version+" | Gerado: "+text(data.prepared_at).slice(0,10));
  y-=8;line("Caixa",14,true);
  for(const [l,v] of [["Recebimentos pagos",r.cash.received],["Pagamentos efetuados",r.cash.paid],["Saldo do mês",r.cash.balance],["A receber",r.cash.receivable],["A pagar",r.cash.payable],["Taxas líquidas vinculadas",r.adjustments.fees],["Reembolsos vinculados",r.adjustments.refunds]])line(l+": "+ptMoney(v));
  y-=8;line("Procedimentos concluídos",14,true);
  line("Atendimentos: "+r.performance.count);line("Receita líquida: "+ptMoney(r.performance.net));line("Materiais: "+ptMoney(r.performance.cost));line("Margem estimada: "+ptMoney(r.performance.margin));
  y-=8;line("Documentos aceitos ou invalidados no pacote: "+(data.attachments||[]).filter(included).length);
  line("Identificador da exportação: "+data.export_id,9);line("SHA-256 do snapshot do servidor:",9);line(data.snapshot_hash,8);
  line("Não substitui escrituração contábil nem documento fiscal.",9);
  const objects=["<< /Type /Catalog /Pages 2 0 R >>","<< /Type /Pages /Kids [3 0 R] /Count 1 >>","<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R /F2 5 0 R >> >> /Contents 6 0 R >>","<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>","<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>","<< /Length "+enc.encode(content).length+" >>\nstream\n"+content+"endstream"];
  let out="%PDF-1.4\n";const offsets=[0];
  objects.forEach((o,i)=>{offsets.push(enc.encode(out).length);out+=(i+1)+" 0 obj\n"+o+"\nendobj\n"});
  const start=enc.encode(out).length;out+="xref\n0 "+offsets.length+"\n0000000000 65535 f \n"+offsets.slice(1).map(n=>String(n).padStart(10,"0")+" 00000 n \n").join("")+"trailer\n<< /Size "+offsets.length+" /Root 1 0 R >>\nstartxref\n"+start+"\n%%EOF\n";
  return enc.encode(out);
 }
 async function buildPackage(data,rules,xlsx,read){
  if(!data?.payload||!Array.isArray(data.attachments)||!uuid.test(data.export_id||"")||!hex.test(data.snapshot_hash||"")||!/^\d{4}-\d{2}-01$/.test(data.from))throw Error("Snapshot contábil inválido.");
  const r=rules.monthlyFinance(data.payload,data.from.slice(0,7)),docs=data.attachments,files=[];
  const ids=new Set();
  for(const a of docs){
   if(!validMeta(a)||ids.has(a.id)||!["ready","void","pending","abandoned"].includes(a.status))throw Error("Inventário de comprovantes inválido.");
   ids.add(a.id);
   if(!included(a))continue;
   if(!a.object_present)throw Error("Comprovante registrado não está no Storage. Nenhum pacote parcial foi gerado.");
   const bytes=await read(a);await verifyBytes(a,bytes);
   files.push([archivePath(a),bytes]);
  }
  const meta={id:data.export_id,version:data.version,prepared_at:data.prepared_at,snapshot_hash:data.snapshot_hash,month_state:data.month_state};
  files.unshift(["relatorio.xlsx",xlsx.report(data.payload,r,rules.costCenter,data.events,meta)],["resumo.pdf",summaryPdf(data,r)],["relatorio.csv",rules.monthlyFinanceCSV(r)],["lancamentos.csv",ledgerCSV(data.payload.ledger,rules)],["comprovantes.csv",attachmentCSV(docs,rules)],["controle-fiscal.csv",fiscalCSV(data.payload,rules)]);
  const manifest={format:"pintart-accounting-package-v1",...meta,from:data.from,to:data.to,
   attachments:docs.map(a=>({id:a.id,ledger_id:a.ledger_id,ledger_date:a.ledger_date,ledger_snapshot:a.ledger_snapshot,category:a.category,file_name:a.file_name,mime:a.mime,file_size:a.file_size,sha256:a.sha256,status:a.status,current_status:a.current_status,current_date:a.current_date,created_at:a.created_at,created_by:a.created_by,completed_at:a.completed_at,closed_at:a.closed_at,close_reason:a.close_reason,note:a.note,archive_path:included(a)?archivePath(a):null})),
   file_hashes:await Promise.all(files.map(async ([path,body])=>({path,sha256:await sha256(typeof body==="string"?enc.encode(body):body)})))};
  files.push(["manifesto.json",JSON.stringify(manifest,null,2)],["LEIA-ME.txt","PINTART ESMALTERIA - pacote financeiro gerencial\r\nInclui registros por data do lançamento e comprovantes vinculados ao mês original ou atual. Documentos invalidados são históricos, não válidos. Reservas pendentes ou descartadas aparecem no inventário sem o arquivo. O manifesto informa integridade SHA-256; o hash do ZIP consta no histórico de exportações do painel. Não é escrituração oficial, não emite NFS-e, não comprova pagamento de tributos. Arquivo sem senha: guarde e envie somente por canal privado ao contador autorizado.\r\n"]);
  return xlsx.zip(files);
 }
 return {MAX_FILE,ext,safeName,matchesFormat,describeFile,validMeta,verifyBytes,sha256,base64,fromBase64,included,archivePath,statusLabel,formatLabel,eventLabel,ledgerCSV,attachmentCSV,fiscalCSV,summaryPdf,buildPackage};
});


export default globalThis.StudioAccounting;
