import A from './accounting.mjs';
import R from './rules.mjs';
import X from './finance-xlsx.mjs';

export const MAX_PACKAGE_BYTES=3*1024*1024;
const uuid=/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i;
const email=/^[^\s@,;?&#%]+@[^\s@,;?&#%]+\.[^\s@,;?&#%]+$/;
export class PackageError extends Error {
 constructor(message,status=400){super(message);this.status=status;}
}
export function validateInput(v){
 if(!v||typeof v!=='object'||Array.isArray(v)||Object.keys(v).sort().join(',')!=='confirmed,expected_email,month,version'||
   v.confirmed!==true||typeof v.month!=='string'||!/^\d{4}-(0[1-9]|1[0-2])$/.test(v.month)||v.month.startsWith('0000')||
   !Number.isSafeInteger(v.version)||v.version<0||typeof v.expected_email!=='string'||v.expected_email.length>254||
   !email.test(v.expected_email)||v.expected_email.toLowerCase().endsWith('.invalid'))throw new PackageError('Confira a competência e o destinatário autorizado.');
 return {...v,expected_email:v.expected_email.toLowerCase()};
}
export async function sendPackage(input,api){
 const args=validateInput(input);
 // Authorization via the actual signed-in user's RPC, before reading financial data.
 const auth=await api.account('authorize',args);
 if(auth?.ok!==true||auth.recipient!==args.expected_email)throw new PackageError('Confirme novamente o contador autorizado.',403);
 let snapshot,generated,bytes,hash,finished=false;
 try{
   snapshot=await api.finance('prepare',{format:'package',month:args.month,version:args.version});
   if(snapshot?.format!=='package'||snapshot.from!==args.month+'-01'||snapshot.version!==args.version||
     !uuid.test(snapshot.export_id||'')||!Array.isArray(snapshot.attachments)||!snapshot.payload)
     throw new PackageError('A exportação retornou dados inválidos.');
   if(snapshot.attachments.some(x=>x.status==='pending'))throw new PackageError('Conclua ou descarte as reservas de comprovantes pendentes antes de enviar.');
   let sum=0;
   for(const a of snapshot.attachments){
     if(!A.validMeta(a))throw new PackageError('Comprovante inválido. Revise os documentos do mês.');
     if(A.included(a)){
       if(!a.object_present)throw new PackageError('Comprovante ausente. Nenhum pacote foi enviado.');
       sum+=a.file_size;
     }
   }
   if(sum>MAX_PACKAGE_BYTES)throw new PackageError('Pacote acima de 3 MB. Use a opção Gerar pacote ZIP e compartilhe por canal privado.',413);
   bytes=await A.buildPackage(snapshot,R,X,row=>api.read(row));
   if(!(bytes instanceof Uint8Array)||bytes.length<22||bytes.length>MAX_PACKAGE_BYTES)
     throw new PackageError('Pacote acima de 3 MB. Use a opção Gerar pacote ZIP e compartilhe por canal privado.',413);
   hash=await A.sha256(bytes);
   generated=await api.finance('finish',{export_id:snapshot.export_id,outcome:'generated',sha256:hash,size:bytes.length});
   if(generated?.action!=='generated'||!uuid.test(generated.id||'')||generated.metadata?.artifact_sha256!==hash||generated.metadata?.artifact_bytes!==bytes.length)
     throw new PackageError('Não foi possível conferir a auditoria do pacote.');
   finished=true;
 }catch(err){
   if(snapshot?.export_id&&uuid.test(snapshot.export_id)&&!finished)try{await api.finance('finish',{export_id:snapshot.export_id,outcome:'failed'})}catch{/* audit remains prepared */}
   if(err instanceof PackageError)throw err;
   throw new PackageError('Não foi possível gerar o pacote completo e verificar os comprovantes. Nenhum e-mail foi enviado.',422);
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
     to:[{email:reservation.recipient}],subject:'Pintart | Documentos contábeis '+args.month,
     textContent:'Olá! Segue o pacote contábil da Pintart Esmalteria referente à competência '+args.month+'. O ZIP contém documentos privados e não possui senha. Utilize apenas para a contabilidade autorizada. Não substitui a escrituração oficial. SHA-256 do ZIP: '+hash,
     attachment:[{name:'pintart-contabilidade-'+args.month+'.zip',content:A.base64(bytes)}],
     tags:['pintart-contabilidade'],headers:{idempotencyKey:reservation.id}};
   const result=await api.send(payload);
   code=result.status;outcome=code>=200&&code<300?'accepted':code>=400&&code<500?'failed':'unknown';
 }catch{/* Provider may have accepted the email; never retry an ambiguous result. */}
 try{
   const result=await api.finish(reservation.id,outcome,code);
   if(result?.ok!==true)throw Error('audit failed');
 }catch{throw new PackageError('Não foi possível confirmar o resultado. Consulte o histórico; não repita o envio às cegas.',409);}
 return {id:reservation.id,status:outcome,duplicate:false};
}
