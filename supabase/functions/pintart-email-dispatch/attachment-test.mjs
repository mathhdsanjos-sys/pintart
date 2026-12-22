// One explicitly authorized synthetic PDF-only validation to the studio mailbox.
// No real snapshots, external destination, user-provided files or Storage reads.
import Receipt from './receipt-renderer.mjs';
import Report from './attendance-report.mjs';
import logoBase64 from './receipt-logo.mjs';
const official='pintartesmalteriaa@gmail.com';
const fakeDate='2000-01-01',stamp=fakeDate+'T12:00:00Z';
const marker='TESTE FICTÍCIO — SEM VALIDADE';
const b64=bytes=>{
 let binary='';
 for(let i=0;i<bytes.length;i+=8192)binary+=String.fromCharCode(...bytes.subarray(i,i+8192));
 return btoa(binary);
};
const payment=(id,method,amount,extra={})=>({id,date:fakeDate,type:'Entrada',status:'Pago',method,amount,...extra});
export function syntheticAttendance(){
 const a=payment('fake-a','Pix',50.25),b=payment('fake-b','Misto',100.10,{payments:[{method:'Dinheiro',amount:40},{method:'Cartão',amount:60.10}]});
 return {format:'attendance_pdf',from:fakeDate,to:fakeDate,payload:{appointments:[
  {id:'fake-b',completedAt:fakeDate,date:fakeDate,time:'14:00',client_name:marker+' · Exemplo B',service_name:'Manutenção (fictícia)',price:100.10,payments:[b]},
  {id:'fake-a',completedAt:fakeDate,date:fakeDate,time:'09:00',client_name:marker+' · Exemplo A',service_name:'Esmaltação (fictícia)',price:50.25,payments:[a]}
 ],ledger:[a,b]}};
}
export async function prepareAttachmentTest(item){
 const p=item?.payload;
 if(item?.attachment_test!==true||![2,3].includes(item?.attachment_test_round)||!p||p.to?.length!==1||p.to[0]?.email!==official||
    !p.tags?.includes('pintart-attachment-test')||p.attachment!==undefined||p.cc||p.bcc)throw Error('Invalid test request');
 if(item.attachment_test_round===3){
  const sample=syntheticAttendance();
  sample.payload.receipts=[{receipt_no:'0',payment_date:fakeDate,client_name:marker+' · Exemplo A',service_name:'Esmaltação (fictícia)',amount:50.25,payment_method:'Pix',voided:true}];
  const report=Report.build(sample);
  if(report.length<100||report.length>512*1024)throw Error('Invalid combined test size');
  return {...p,subject:'Pintart | TESTE FICTÍCIO PDF único',textContent:'Teste autorizado: um único PDF com resumo de atendimentos e registro de recibo, totalmente fictício e sem validade fiscal ou financeira. Nenhum ZIP ou outro anexo.',attachment:[{name:'TESTE-FICTICIO-resumo-e-recibos.pdf',content:b64(report)}]};
 }
 const receipt={receipt_no:'0',client_name:marker,service_name:'Simulação de procedimento — sem atendimento real',issuer_name:'Pintart — exemplo fictício',payment_date:fakeDate,issued_at:stamp,payment_method:'Pix',amount:1,voided_at:stamp,void_reason:'Documento criado exclusivamente para validação de anexos.',note:'NÃO representa pagamento, cobrança, nota fiscal ou atendimento.'};
 const pdf=Receipt.buildPdf(receipt,Uint8Array.from(atob(logoBase64),c=>c.charCodeAt(0)));
 const report=Report.build(syntheticAttendance());
 if([pdf,report].some(b=>b.length<100||b.length>512*1024))throw Error('Invalid test size');
 return {...p,subject:'Pintart | TESTE FICTÍCIO de recibo e resumo PDF',
    textContent:'Teste autorizado de dois PDFs exclusivamente fictícios, sem dados de clientes, sem validade fiscal ou financeira. Abra o recibo e o resumo de atendimentos. Nenhum ZIP foi incluído.',
    attachment:[{name:'TESTE-FICTICIO-recibo-sem-validade.pdf',content:b64(pdf)},{name:'TESTE-FICTICIO-resumo-atendimentos.pdf',content:b64(report)}]};
}
