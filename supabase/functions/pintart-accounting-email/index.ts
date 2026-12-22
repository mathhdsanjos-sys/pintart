import {sendPackage,PackageError} from "./send-package.mjs";
const endpoint=Deno.env.get("SUPABASE_URL");
const serviceKey=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
const providerKey=Deno.env.get("PINTART_BREVO_API_KEY");
const allowedOrigins=new Set([
 "https://pintart-git-pintart-supabase-b84d61-mathhdsanjos-1403s-projects.vercel.app",
 "https://pintart-seven.vercel.app"
]);
async function readBody(req: Request){
 const reader=req.body?.getReader();if(!reader)throw new PackageError("Solicitação inválida.");
 const chunks:Uint8Array[]=[];let count=0;
 while(true){const item=await reader.read();if(item.done)break;count+=item.value.byteLength;if(count>2048){await reader.cancel();throw new PackageError("Solicitação inválida.",413);}chunks.push(item.value);}
 const raw=new Uint8Array(count);let pos=0;for(const chunk of chunks){raw.set(chunk,pos);pos+=chunk.byteLength;}
 try{return JSON.parse(new TextDecoder().decode(raw));}catch{throw new PackageError("Solicitação inválida.");}
}
Deno.serve(async(req:Request)=>{
 const origin=req.headers.get("origin");
 const headers:Record<string,string>={"Content-Type":"application/json","Cache-Control":"no-store","Vary":"Origin"};
 if(origin&&allowedOrigins.has(origin)){
   headers["Access-Control-Allow-Origin"]=origin;
   headers["Access-Control-Allow-Headers"]="authorization, apikey, content-type, x-client-info";
   headers["Access-Control-Allow-Methods"]="POST, OPTIONS";
 }
 const json=(status:number,body:Record<string,unknown>)=>new Response(JSON.stringify(body),{status,headers});
 if(origin&&!allowedOrigins.has(origin))return json(403,{message:"Origem não autorizada."});
 if(req.method==="OPTIONS")return new Response(null,{status:204,headers});
 if(req.method!=="POST")return json(405,{message:"Método inválido."});
 const authorization=req.headers.get("Authorization");
 // Gateway verifies JWT; PostgREST separately verifies the actual user's
 // bearer token and database RPC checks administrative role + recent MFA.
 const clientKey=req.headers.get("apikey");
 if(!authorization?.startsWith("Bearer ")||!clientKey||!/^sb_publishable_[A-Za-z0-9_-]+$/.test(clientKey))
   return json(401,{message:"Entre novamente no painel."});
 if(!endpoint||!serviceKey||!providerKey||providerKey.trim().length<20)return json(503,{message:"Transporte indisponível."});
 async function rpc(name:string,action:string,args:Record<string,unknown>,service=false){
   const res=await fetch(endpoint+"/rest/v1/rpc/"+name,{method:"POST",headers:{"Content-Type":"application/json",apikey:service?serviceKey!:clientKey!,Authorization:service?"Bearer "+serviceKey:authorization!},body:JSON.stringify({action,args}),signal:AbortSignal.timeout(15000)});
   if(!res.ok){
     // Only expose controlled app error messages, never raw database/provider data.
     let code="";try{code=(await res.json()).code;}catch{}
     if(res.status===401||res.status===403||code==="42501")throw new PackageError("Acesso administrativo com segundo fator obrigatório.",403);
     if(code==="40001")throw new PackageError("Painel desatualizado. Recarregue antes de enviar.",409);
     if(name==="pintart_accounting_email"&&action==="reserve")throw new PackageError("Solicitação não autorizada ou limite de envio atingido. Consulte o histórico e a configuração.",409);
     if(name==="pintart_accounting_email"&&action==="authorize")throw new PackageError("Confira o endereço autorizado e o transporte de e-mails.",403);
     throw new PackageError("Não foi possível concluir a operação.",422);
   }
   return await res.json();
 }
 try{
   const input=await readBody(req);
   // Read-only live endpoint also validates the real admin JWT. A successful
   // status refresh verifies the published function without sending any mail.
   if(input?.action==="status"&&Object.keys(input).sort().join(",")==="action,month"&&typeof input.month==="string"&&/^\d{4}-(0[1-9]|1[0-2])$/.test(input.month)){
     const result=await rpc("pintart_accounting_email","status",{month:input.month});
     return json(200,result);
   }
   const result=await sendPackage(input,{
     account:(action:string,args:Record<string,unknown>)=>rpc("pintart_accounting_email",action,args),
     finance:(action:string,args:Record<string,unknown>)=>rpc("pintart_finance_accounting",action,args),
     // The archive builder verifies metadata, file size, magic bytes and SHA-256.
     read:async(row:{object_key:string,file_size:number})=>{
       if(!/^evidence\/[a-f0-9-]{36}\.(pdf|jpg|png)$/.test(row.object_key))throw Error("Invalid object");
       const res=await fetch(endpoint+"/storage/v1/object/authenticated/pintart-finance-evidence/"+row.object_key,{headers:{apikey:clientKey!,Authorization:authorization!},signal:AbortSignal.timeout(15000),cache:"no-store"});
       if(!res.ok)throw Error("Missing object");
       const len=res.headers.get("content-length");if(len&&Number(len)!==row.file_size){await res.body?.cancel();throw Error("Invalid object size");}
       const reader=res.body?.getReader();if(!reader)throw Error("Missing content");
       const bytes=new Uint8Array(row.file_size);let offset=0;
       while(true){const part=await reader.read();if(part.done)break;if(offset+part.value.length>bytes.length){await reader.cancel();throw Error("Invalid object size");}bytes.set(part.value,offset);offset+=part.value.length;}
       if(offset!==bytes.length)throw Error("Incomplete object");
       return bytes;
     },
     send:async(payload:Record<string,unknown>)=>{
       const res=await fetch("https://api.brevo.com/v3/smtp/email",{method:"POST",headers:{"Content-Type":"application/json",Accept:"application/json","api-key":providerKey!},body:JSON.stringify(payload),signal:AbortSignal.timeout(12000)});
       const status=res.status;await res.body?.cancel();return {status};
     },
     finish:(id:string,outcome:string,status_code:number|null)=>rpc("pintart_email_transport","finish",{id,outcome,status_code},true)
   });
   return json(200,result);
 }catch(err){
   return err instanceof PackageError?json(err.status,{message:err.message}):json(500,{message:"Resultado indisponível. Consulte o histórico antes de repetir."});
 }
});
