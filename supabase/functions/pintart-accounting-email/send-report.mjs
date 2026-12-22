import A from './accounting.mjs';
import Report from './attendance-report.mjs';

export const MAX_REPORT_BYTES=3*1024*1024;
const uuid=/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i;
const email=/^[^\s@,;?&#%]+@[^\s@,;?&#%]+\.[^\s@,;?&#%]+$/;
export class PackageError extends Error {
 constructor(message,status=400){super(message);this.status=status;}
}
export function validateInput(v){
 if(!v||typeof v!=='object'||Array.isArray(v)||Object.keys(v).sort().join(',')!=='confirmed,expected_email,format,month,version'||
   v.format!=='attendance_pdf'||v.confirmed!==true||typeof v.month!=='string'||!/^\d{4}-(0[1-9]|1[0-2])$/.test(v.month)||v.month.startsWith('0000')||
   !Number.isSafeInteger(v.version)||v.version<0||typeof v.expected_email!=='string'||v.expected_email.length>254||
   !email.test(v.expected_email)||v.expected_email.toLowerCase().endsWith('.invalid'))throw new PackageError('Confira a competência e o destinatário autorizado.');
 return {...v,expected_email:v.expected_email.toLowerCase()};
}
export async function sendReport(input,api){
 const args=validateInput(input);
 // Authorization via the actual signed-in user's RPC, before reading financial data.
 const auth=await api.account('authorize',args);
 if(auth?.ok!==true||auth.recipient!==args.expected_email)throw new PackageError('Confirme novamente o contador autorizado.',403);
 let snapshot,generated,bytes,hash,finished=false;
 try{
   snapshot=await api.finance('prepare',{format:'attendance_pdf',month:args.month,version:args.version});
   if(snapshot?.format!=='attendance_pdf'||snapshot.from!==args.month+'-01'||snapshot.version!==args.version||
     !uuid.test(snapshot.export_id||'')||!Array.isArray(snapshot.attachments)||!snapshot.payload)
     throw new PackageError('A exportação retornou dados inválidos.');
   // Never read evidence objects or build an archive. The RPC returns only
   // client/service names, completed dates, payment details and cash totals.
   if(snapshot.attachments.length)throw new PackageError('Resumo inválido.');
   bytes=Report.build(snapshot);
   if(!(bytes instanceof Uint8Array)||bytes.length<100||bytes.length>MAX_REPORT_BYTES)
     throw new PackageError('Resumo acima de 3 MB. Baixe o PDF pelo painel.',413);
   hash=await A.sha256(bytes);
   generated=await api.finance('finish',{export_id:snapshot.export_id,outcome:'generated',sha256:hash,size:bytes.length});
   if(generated?.action!=='generated'||!uuid.test(generated.id||'')||generated.metadata?.artifact_sha256!==hash||generated.metadata?.artifact_bytes!==bytes.length)
     throw new PackageError('Não foi possível conferir a auditoria do resumo.');
   finished=true;
 }catch(err){
   if(snapshot?.export_id&&uuid.test(snapshot.export_id)&&!finished)try{await api.finance('finish',{export_id:snapshot.export_id,outcome:'failed'})}catch{/* audit remains prepared */}
   if(err instanceof PackageError)throw err;
   throw new PackageError('Não foi possível gerar o resumo. Nenhum e-mail foi enviado.',422);
 }
 // Reservation atomically consumes the same 240-attempt quota as other Pintart
 // mail. Identical snapshots accepted or ambiguous are never sent again.
 const reservation=await api.account('reserve',{...args,event_id:generated.id,sha256:hash,size:bytes.length});
 if(!uuid.test(reservation?.id||'')||!['sending','accepted','unknown'].includes(reservation?.status))
   throw new PackageError('Não foi possível conferir a solicitação. Consulte o histórico antes de repetir.',409);
 if(reservation.send!==true)return {id:reservation.id,status:reservation.status,duplicate:true};
 if(reservation.recipient!==args.expected_email||reservation.status!=='sending')
   throw new PackageError('O destinatário mudou. Consulte o histórico.',409);
 let outcome='unknown',code=null;
 try{
   // No browser-supplied content, address, attachment URL or arbitrary file.
   const payload={sender:{name:'Pintart Esmalteria',email:'pintartesmalteriaa@gmail.com'},replyTo:{email:'pintartesmalteriaa@gmail.com'},
     to:[{email:reservation.recipient}],subject:'Pintart | Resumo de atendimentos '+args.month,
     textContent:'Olá! Segue o resumo detalhado de atendimentos da Pintart Esmalteria referente à competência '+args.month+'. O documento contém nomes, procedimentos, valores, formas de pagamento e a relação de recibos do período, sem dupla contagem. Utilize somente para a finalidade contábil autorizada. Não substitui a escrituração oficial. SHA-256 do PDF: '+hash,
     attachment:[{name:'pintart-resumo-atendimentos-'+args.month+'.pdf',content:A.base64(bytes)}],
     tags:['pintart-resumo-atendimentos'],headers:{idempotencyKey:reservation.id}};
   const result=await api.send(payload);
   code=result.status;outcome=code>=200&&code<300?'accepted':code>=400&&code<500?'failed':'unknown';
 }catch{/* Provider may have accepted the email; never retry an ambiguous result. */}
 try{
   const result=await api.finish(reservation.id,outcome,code);
   if(result?.ok!==true)throw Error('audit failed');
 }catch{throw new PackageError('Não foi possível confirmar o resultado. Consulte o histórico; não repita o envio às cegas.',409);}
 return {id:reservation.id,status:outcome,duplicate:false};
}
