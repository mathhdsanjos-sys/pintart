// Fixed synthetic validation only: no real snapshots, recipient input or object reads.
import A from './accounting.mjs';
import R from './rules.mjs';
import X from './finance-xlsx.mjs';
import Receipt from './receipt-renderer.mjs';
import logoBase64 from './receipt-logo.mjs';
const official='pintartesmalteriaa@gmail.com';
const fakeDate='2000-01-01',stamp=fakeDate+'T12:00:00Z';
export async function prepareAttachmentTest(item){
 const p=item?.payload;
 if(item?.attachment_test!==true||!p||p.to?.length!==1||p.to[0]?.email!==official||
    !p.tags?.includes('pintart-attachment-test')||p.attachment!==undefined||p.cc||p.bcc)throw Error('Invalid test request');
 const receipt={receipt_no:'0',client_name:'TESTE FICTÍCIO — SEM VALIDADE',service_name:'Simulação de procedimento — sem atendimento real',issuer_name:'Pintart — exemplo fictício',payment_date:fakeDate,issued_at:stamp,payment_method:'Pix',amount:1,voided_at:stamp,void_reason:'Documento criado exclusivamente para validação de anexos.',note:'NÃO representa pagamento, cobrança, nota fiscal ou atendimento.'};
 const pdf=Receipt.buildPdf(receipt,Uint8Array.from(atob(logoBase64),c=>c.charCodeAt(0)));
 const archive={format:'package',export_id:'11111111-1111-4111-8111-111111111111',snapshot_hash:'0'.repeat(64),version:0,prepared_at:stamp,month_state:'TESTE FICTÍCIO — SEM VALIDADE',from:fakeDate,to:'2000-01-31',attachments:[],events:[],payload:{ledger:[{id:'TESTE-FICTICIO',date:fakeDate,type:'Entrada',desc:'TESTE FICTÍCIO — SEM VALIDADE',cat:'Teste',method:'Pix',status:'Pago',amount:1}],appointments:[],services:[],clients:[]}};
 const zip=await A.buildPackage(archive,R,X,()=>{throw Error('Test cannot read storage')});
 if(pdf.length>512*1024||zip.length>3*1024*1024)throw Error('Test too large');
 return {...p,attachment:[{name:'TESTE-FICTICIO-recibo-sem-validade.pdf',content:A.base64(pdf)},{name:'TESTE-FICTICIO-contabilidade-sem-validade.zip',content:A.base64(zip)}]};
}
