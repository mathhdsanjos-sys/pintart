import Receipt from './receipt-renderer.mjs';
import Report from './attendance-report.mjs';
import logoBase64 from './receipt-logo.mjs';
const logo=Uint8Array.from(atob(logoBase64),c=>c.charCodeAt(0));

/** Only server-created payloads are accepted. Never fetch documents from URLs. */
export function prepareEmailPayload(item){
 const p=item?.payload, r=item?.receipt_pdf;
 if(!p||typeof p!=='object'||Array.isArray(p))throw Error('Invalid mail payload');
 const isReceipt=Array.isArray(p.tags)&&p.tags.includes('pintart-recibo');
 const isDaily=Array.isArray(p.tags)&&p.tags.includes('pintart-resumo-diario-pdf');
 if(Array.isArray(p.tags)&&p.tags.includes('pintart-resumo-diario')&&!isDaily)throw Error('Daily summary requires PDF');
 if(isDaily){
   const snapshot=item.daily_pdf;
   if(isReceipt||r!==undefined||p.attachment!==undefined||p.to?.length!==1||p.to[0]?.email!=='pintartesmalteriaa@gmail.com'||
      p.cc!==undefined||p.bcc!==undefined||snapshot?.format!=='attendance_pdf'||snapshot.from!==snapshot.to||
      !Array.isArray(snapshot.payload?.appointments)||!snapshot.payload.appointments.length||!Array.isArray(snapshot.payload?.receipts)||!Number.isSafeInteger(snapshot.version)||snapshot.version<0)throw Error('Invalid daily PDF snapshot');
   const bytes=Report.build(snapshot);
   if(bytes.length<100||bytes.length>3*1024*1024)throw Error('Invalid daily PDF size');
   let binary='';for(let i=0;i<bytes.length;i+=8192)binary+=String.fromCharCode(...bytes.subarray(i,i+8192));
   return {...p,attachment:[{name:'pintart-resumo-diario-'+snapshot.from+'.pdf',content:btoa(binary)}]};
 }
 if(item.daily_pdf!==undefined)throw Error('Unexpected daily PDF');
 if(!isReceipt){
   if(r!==undefined||p.attachment!==undefined)throw Error('Unexpected attachment');
   return p;
 }
 if(!r||r.voided_at||!/^\d{1,19}$/.test(r.receipt_no)||!Number.isFinite(Number(r.amount))||Number(r.amount)<=0||
   !r.client_name||!r.service_name||!r.issuer_name||!Number.isFinite(Date.parse(r.issued_at))||
   !/^\d{4}-\d{2}-\d{2}$/.test(r.payment_date)||!Receipt.methods.includes(r.payment_method)||
   !Array.isArray(p.to)||p.to.length!==1||p.attachment!==undefined)throw Error('Invalid receipt snapshot');
 const bytes=Receipt.buildPdf(r,logo);
 if(bytes.length<100||bytes.length>512*1024)throw Error('Invalid receipt PDF size');
 let binary='';
 for(let offset=0;offset<bytes.length;offset+=8192)binary+=String.fromCharCode(...bytes.subarray(offset,offset+8192));
 return {...p,attachment:[{name:'recibo-'+Receipt.number(r)+'.pdf',content:btoa(binary)}]};
}
