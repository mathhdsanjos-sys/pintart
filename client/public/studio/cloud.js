"use strict";
(() => {
 const config=window.PINTART_CONFIG||{};
 const configured=/^https:\/\/[a-z0-9]+\.supabase\.co$/.test(config.url||"") && /^sb_publishable_[A-Za-z0-9_-]+$/.test(config.publishableKey||"");
 const registrationOpen=config.registrationOpen===true;
 let session=null, version=null, revisionJSON=null, chain=Promise.resolve(), blocked=false, pending=0;
 const listeners=new Set();
 const emit=(status,detail="")=>listeners.forEach(fn=>fn(status,detail));
 const readJSON=async r=>{let result;try{result=await r.json()}catch{result=null}if(!r.ok){const code=result?.error_code||result?.code;if(code==="over_email_send_rate_limit"||/email rate limit exceeded/i.test(result?.msg||result?.message||""))throw Error("Limite de e-mails atingido. Utilize o link mais recente; aguarde antes de solicitar outro.");if(code==="email_not_confirmed")throw Error("Confirme seu e-mail antes de entrar.");if(code==="invalid_credentials")throw Error("E-mail ou senha inválidos.");if(code==="signup_disabled")throw Error("Novos cadastros estão bloqueados. Use sua conta autorizada.");throw Error(result?.msg||result?.message||result?.error_description||"Falha de conexão ("+r.status+").");}return result};
 const http=async(path,options={},auth=false)=>{
   if(!configured)throw Error("Projeto Supabase ainda não configurado.");
   if(auth&&!session)throw Error("Sessão encerrada. Entre novamente.");
   const headers={"apikey":config.publishableKey,"Content-Type":"application/json",...(options.headers||{})};
   if(auth)headers.Authorization="Bearer "+session.access_token;
   return readJSON(await fetch(config.url+path,{...options,headers,cache:"no-store",credentials:"omit"}));
 };
 const validateSession=async()=>{
   if(!session)throw Error("Sessão encerrada.");
   if(Date.now()/1000>session.expires_at-60){
      const next=await http("/auth/v1/token?grant_type=refresh_token",{method:"POST",body:JSON.stringify({refresh_token:session.refresh_token})});
      session={...next,expires_at:next.expires_at||Math.floor(Date.now()/1000)+next.expires_in};
   }
 };
 const statePath="/rest/v1/pintart_state?id=eq.1&select=version,payload";
 async function load(){
   await validateSession();
   const rows=await http(statePath,{},true);
   if(!Array.isArray(rows)||rows.length!==1)throw Error("Esta conta não está autorizada para administrar a Pintart.");
   const row=rows[0];version=row.version;revisionJSON=JSON.stringify(row.payload);blocked=false;pending=0;emit("online");return row.payload;
 }
 function save(payload){
   if(blocked||!session) return Promise.reject(Error("Sincronização bloqueada. Recarregue os dados."));
   const snapshot=JSON.parse(JSON.stringify(payload));
   const serialized=JSON.stringify(snapshot);
   if(serialized===revisionJSON&&pending===0)return Promise.resolve();
   pending++;emit("saving");
   const job=chain.then(async()=>{
     if(blocked)throw Error("Sincronização bloqueada.");
     if(serialized===revisionJSON)return;
     await validateSession();
     const expected=version;
     const result=await http(statePath+"&version=eq."+expected,{method:"PATCH",headers:{Prefer:"return=representation"},body:JSON.stringify({version:expected+1,payload:snapshot})},true);
     if(!Array.isArray(result)||result.length!==1)throw Error("Outra sessão alterou os dados; nenhuma informação foi sobrescrita. Recarregue o painel.");
     version=result[0].version;revisionJSON=JSON.stringify(result[0].payload);
   });
   chain=job.catch(err=>{blocked=true;emit("error",err.message)}).finally(()=>{pending=Math.max(0,pending-1);if(!blocked&&!pending)emit("online")});
   return job;
 }
 async function snapshot(){
   if(!session||blocked||pending)throw Error("Aguarde a sincronização ou recarregue o painel antes de gerar o backup.");
   await validateSession();
   const rows=await http(statePath,{},true);
   if(!Array.isArray(rows)||rows.length!==1)throw Error("Conta não autorizada ou banco indisponível.");
   return {source:"cloud",version:rows[0].version,payload:rows[0].payload};
 }
 async function register(email,password){
   if(!registrationOpen)throw Error("Cadastros administrativos fechados. Utilize a conta existente.");
   // Confirmation email is sent by Supabase; the user chooses the password.
   await http("/auth/v1/signup",{method:"POST",body:JSON.stringify({email,password})});
 }
 async function login(email,password){
   const data=await http("/auth/v1/token?grant_type=password",{method:"POST",body:JSON.stringify({email,password})});
   if(!data.access_token)throw Error("Não foi possível iniciar a sessão.");
   session={...data,expires_at:data.expires_at||Math.floor(Date.now()/1000)+data.expires_in};
   try{return await load()}catch(err){session=null;throw err}
 }
 async function logout(){
   if(pending>0)await chain;
   if(session)try{await http("/auth/v1/logout",{method:"POST"},true)}catch{}
   session=null;version=null;revisionJSON=null;blocked=false;pending=0;emit("offline");
 }
 window.StudioCloud=Object.freeze({configured,registrationOpen,login,register,logout,load,save,snapshot,subscribe(fn){listeners.add(fn);return()=>listeners.delete(fn)},hasSession:()=>!!session,hasPending:()=>pending>0,isBlocked:()=>blocked});
})();

