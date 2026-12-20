"use strict";
(() => {
 const config=window.PINTART_CONFIG||{};
 const configured=/^https:\/\/[a-z0-9]+\.supabase\.co$/.test(config.url||"") && /^sb_publishable_[A-Za-z0-9_-]+$/.test(config.publishableKey||"");
 const registrationOpen=config.registrationOpen===true;
 let session=null, version=null, revisionJSON=null, chain=Promise.resolve(), blocked=false, pending=0, loginFactors=null, portalBusy=false;
 const listeners=new Set();
 const emit=(status,detail="")=>listeners.forEach(fn=>fn(status,detail));
 const readJSON=async r=>{let result;try{result=await r.json()}catch{result=null}if(!r.ok){const code=result?.error_code||result?.code;if(code==="over_email_send_rate_limit"||/email rate limit exceeded/i.test(result?.msg||result?.message||""))throw Error("Limite de e-mails atingido. Utilize o link mais recente; aguarde antes de solicitar outro.");if(code==="email_not_confirmed")throw Error("Confirme seu e-mail antes de entrar.");if(code==="invalid_credentials")throw Error("E-mail ou senha inválidos.");if(code==="signup_disabled")throw Error("Novos cadastros estão bloqueados. Use sua conta autorizada.");const err=Error(result?.msg||result?.message||result?.error_description||"Falha de conexão ("+r.status+").");err.code=code;err.status=r.status;throw err;}return result};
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
      setSession(next);
   }
 };
 // AAL decoded here is only for UI; PostgreSQL validates the signed claim.
 const aal=()=>{try{const value=session.access_token.split(".")[1].replace(/-/g,"+").replace(/_/g,"/");return JSON.parse(atob(value)).aal==="aal2"?"aal2":"aal1"}catch{return "aal1"}};
 const setSession=data=>{
   if(typeof data?.access_token!=="string"||typeof data?.refresh_token!=="string")throw Error("Não foi possível iniciar a sessão.");
   const expires_at=data.expires_at||Math.floor(Date.now()/1000)+data.expires_in;
   if(!Number.isFinite(expires_at))throw Error("Sessão inválida. Entre novamente.");
   session={access_token:data.access_token,refresh_token:data.refresh_token,expires_at};
 };
 const uuid=value=>typeof value==="string" && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value);
 const authorized=()=>!!session&&version!==null&&!loginFactors;
 const readFactors=async()=>{
   await validateSession();
   const user=await http("/auth/v1/user",{},true);
   if(!user||typeof user.id!=="string"||(user.factors!=null&&!Array.isArray(user.factors)))throw Error("Não foi possível verificar a segurança da conta. Entre novamente.");
   const factors=(user.factors||[]).map(f=>{
     if(!uuid(f.id)||!["verified","unverified"].includes(f.status)||typeof f.factor_type!=="string")throw Error("Fator de autenticação inválido.");
     return {id:f.id,status:f.status,type:f.factor_type,name:typeof f.friendly_name==="string"?f.friendly_name:"Autenticador"};
   });
   return factors;
 };
 const mfaError=err=>{
   // Do not include provider response payloads or factor secrets in UI/logs.
   if(err?.status===429)return Error("Muitas tentativas. Aguarde alguns instantes e tente novamente.");
   if(err?.code==="mfa_verification_failed"||err?.code==="mfa_challenge_expired")return Error("Código incorreto ou expirado. Confira o horário do celular e tente um código novo.");
   return Error("Não foi possível concluir a autenticação em dois fatores. Confira o código e tente novamente.");
 };
 async function verifyFactor(factorId,code){
   if(!uuid(factorId)||typeof code!=="string"||!/^\d{6}$/.test(code))throw Error("Informe o código de seis dígitos.");
   await validateSession();
   try{
     const path="/auth/v1/factors/"+factorId;
     const challenge=await http(path+"/challenge",{method:"POST",body:"{}"},true);
     if(!uuid(challenge?.id))throw Error("Desafio inválido.");
     const verified=await http(path+"/verify",{method:"POST",body:JSON.stringify({challenge_id:challenge.id,code})},true);
     setSession(verified);
     if(aal()!=="aal2")throw Error("Verificação não confirmou a sessão.");
   }catch(err){throw mfaError(err)}
 }
 async function listFactors(){
   if(!authorized())throw Error("Entre novamente para gerenciar seus autenticadores.");
   return readFactors();
 }
 async function enrollTotp(){
   if(!authorized()||blocked||pending)throw Error("Aguarde a sincronização antes de configurar a segurança.");
   const factors=await readFactors();
   if(factors.some(f=>f.status==="verified")&&aal()!=="aal2")throw Error("Entre novamente com o autenticador já configurado.");
   if(factors.some(f=>f.type==="totp"&&f.status==="unverified"))throw Error("Há uma ativação pendente. Remova-a antes de cadastrar outro aplicativo.");
   try{
     const data=await http("/auth/v1/factors",{method:"POST",body:JSON.stringify({factor_type:"totp",friendly_name:"Pintart "+new Date().toISOString().slice(0,19),issuer:"Pintart"})},true);
     if(!uuid(data?.id)||typeof data?.totp?.secret!=="string"||!/^([A-Z2-7]{16,}=*)$/i.test(data.totp.secret))throw Error("Retorno de ativação inválido.");
     return {id:data.id,secret:data.totp.secret,qr:typeof data.totp.qr_code==="string"?data.totp.qr_code:""};
   }catch(err){throw mfaError(err)}
 }
 async function confirmEnrollment(factorId,code){
   if(!authorized()||blocked||pending)throw Error("Aguarde a sincronização.");
   const factors=await readFactors();
   if(!factors.some(f=>f.id===factorId&&f.type==="totp"&&f.status==="unverified"))throw Error("Ativação pendente não encontrada. Consulte a lista de autenticadores.");
   await verifyFactor(factorId,code);
   // New token with AAL2 must also pass the database access policies.
   try{return await load()}catch(err){await logout();throw Error("Ativação pode ter sido concluída. Entre novamente para confirmar o acesso.")}
 }
 async function removeFactor(factorId){
   if(!authorized()||blocked||pending)throw Error("Aguarde a sincronização.");
   const factors=await readFactors(),factor=factors.find(f=>f.id===factorId&&f.type==="totp");
   if(!factor)throw Error("Autenticador não encontrado.");
   if(factor.status==="verified"&&aal()!=="aal2")throw Error("Entre novamente com o autenticador antes de removê-lo.");
   try{await http("/auth/v1/factors/"+factorId,{method:"DELETE"},true)}catch(err){throw mfaError(err)}
   if(factor.status==="verified"){
     await logout();
     return {signedOut:true};
   }
   return {signedOut:false};
 }
 const statePath="/rest/v1/rpc/pintart_admin_state";
 // JSONB may reorder object keys. Compare semantic values, not wire ordering.
 const ordered=value=>{
   if(Array.isArray(value))return value.map(ordered);
   if(value!==null&&typeof value==="object"){
     const obj=Object.create(null);
     for(const key of Object.keys(value).sort())obj[key]=ordered(value[key]);
     return obj;
   }
   return value;
 };
 const same=(a,b)=>JSON.stringify(ordered(a))===JSON.stringify(ordered(b));
 async function stateRpc(action,args={}){
   try{
     const row=await http(statePath,{method:"POST",body:JSON.stringify({action,args})},true);
     if(!row||!Number.isInteger(row.version)||row.version<0||!row.payload||typeof row.payload!=="object"||Array.isArray(row.payload))throw Error("Resposta do banco inválida.");
     return row;
   }catch(err){
     if(err.code==="42501")throw Error("Esta conta não está autorizada para administrar a Pintart.");
     if(err.code==="40001")throw Error("Outra sessão alterou os dados; nenhuma informação foi sobrescrita. Recarregue o painel.");
     throw err;
   }
 }
 async function load(){
   if(loginFactors)throw Error("Valide o segundo fator antes de abrir o painel.");
   await validateSession();
   const row=await stateRpc("load");version=row.version;revisionJSON=JSON.stringify(row.payload);blocked=false;pending=0;emit("online");return row.payload;
 }
 function save(payload){
   if(blocked||portalBusy||!authorized()) return Promise.reject(Error("Sincronização bloqueada. Recarregue os dados."));
   const snapshot=JSON.parse(JSON.stringify(payload));
   if(pending===0&&same(snapshot,JSON.parse(revisionJSON)))return Promise.resolve();
   pending++;emit("saving");
   const job=chain.then(async()=>{
     if(blocked)throw Error("Sincronização bloqueada.");
     const baseline=JSON.parse(revisionJSON);
     const patch=Object.create(null),remove=Object.keys(baseline).filter(k=>!Object.prototype.hasOwnProperty.call(snapshot,k));
     for(const key of Object.keys(snapshot))
       if(!Object.prototype.hasOwnProperty.call(baseline,key)||!same(snapshot[key],baseline[key]))patch[key]=snapshot[key];
     if(!Object.keys(patch).length&&!remove.length)return;
     await validateSession();
     const expected=version;
     const result=await stateRpc("save",{version:expected,patch,remove});
     if(result.version!==expected+1||!same(result.payload,snapshot))throw Error("O banco retornou uma versão diferente da esperada. Recarregue o painel antes de continuar.");
     version=result.version;revisionJSON=JSON.stringify(result.payload);
   });
   chain=job.catch(err=>{blocked=true;emit("error",err.message)}).finally(()=>{pending=Math.max(0,pending-1);if(!blocked&&!pending)emit("online")});
   return job;
 }
 async function financeMonth(action,month,options={}){
   if(!authorized()||blocked||pending||portalBusy)throw Error("Aguarde a sincronização ou entre novamente.");
   if(!["list","report","close","reopen"].includes(action)||!/^\d{4}-(0[1-9]|1[0-2])$/.test(month))throw Error("Operação financeira inválida.");
   if(aal()!=="aal2")throw Error("Segundo fator obrigatório para fechamento financeiro.");
   portalBusy=true;
   try{
     await validateSession();
     const result=await http(statePath,{method:"POST",body:JSON.stringify({action:"finance_"+action,args:{month,version,expected_event_id:options.expectedEventId??null,reason:options.reason??""}})},true);
     if(!Array.isArray(result?.events))throw Error("Resposta do fechamento inválida.");
     if(action==="report"){if(!result.payload||!Number.isInteger(result.version))throw Error("Relatório inválido.");return result}
     return result.events;
   }finally{portalBusy=false}
 }
 async function automationTask(action,id){
   if(!authorized()||blocked||pending||portalBusy)throw Error("Aguarde a sincronização ou entre novamente.");
   if(!["list","refresh","done","dismiss"].includes(action))throw Error("Operação inválida.");
   if(["done","dismiss"].includes(action)&&!uuid(id))throw Error("Alerta inválido.");
   await validateSession();
   return http("/rest/v1/rpc/pintart_automation",{method:"POST",body:JSON.stringify({action,args:id?{id}:{}})},true);
 }
 async function portalWaitlist(refresh=false){
   if(!authorized()||blocked||pending||portalBusy)throw Error("Aguarde a sincronização ou entre novamente.");
   await validateSession();
   return http("/rest/v1/rpc/pintart_portal",{method:"POST",body:JSON.stringify({action:refresh?"admin_wait_refresh":"admin_waitlist",args:{}})},true);
 }
 async function portalAdminList(){
   if(!authorized()||blocked||portalBusy)throw Error("Entre novamente ou aguarde a sincronização.");
   await validateSession();
   return http("/rest/v1/rpc/pintart_portal",{method:"POST",body:JSON.stringify({action:"admin_list",args:{}})},true);
 }
 async function portalAdminDecision(id,decision){
   if(!authorized()||blocked||pending||portalBusy)throw Error("Aguarde a sincronização antes de decidir.");
   if(!uuid(id)||!["approve","reject"].includes(decision))throw Error("Solicitação inválida.");
   portalBusy=true;
   try{
     await validateSession();
     const result=await http("/rest/v1/rpc/pintart_portal",{method:"POST",body:JSON.stringify({action:"admin_decide",args:{id,decision,version}})},true);
     if(decision==="approve"){
       try{return {result,payload:await load()}}catch(err){blocked=true;emit("error","A confirmação pode ter sido gravada. Recarregue os dados antes de continuar.");throw err}
     }
     return {result};
   }finally{portalBusy=false}
 }
 async function snapshot(){
   if(!authorized()||blocked||pending)throw Error("Aguarde a sincronização ou recarregue o painel antes de gerar o backup.");
   await validateSession();
   const row=await stateRpc("load");
   return {source:"cloud",version:row.version,payload:row.payload};
 }
 async function register(email,password){
   if(!registrationOpen)throw Error("Cadastros administrativos fechados. Utilize a conta existente.");
   // Confirmation email is sent by Supabase; the user chooses the password.
   await http("/auth/v1/signup",{method:"POST",body:JSON.stringify({email,password})});
 }
 async function login(email,password){
   if(session)await logout();
   const data=await http("/auth/v1/token?grant_type=password",{method:"POST",body:JSON.stringify({email,password})});
   setSession(data);
   try{
     const verified=(await readFactors()).filter(f=>f.status==="verified");
     if(verified.length&&aal()!=="aal2"){
       loginFactors=verified.filter(f=>f.type==="totp");
       if(!loginFactors.length)throw Error("Esta conta exige um segundo fator não compatível com o painel. Consulte o administrador.");
       return {requiresMfa:true,factors:loginFactors};
     }
     return {requiresMfa:false,payload:await load()};
   }catch(err){await logout();throw err}
 }
 async function verifyLogin(factorId,code){
   if(!session||!loginFactors?.some(f=>f.id===factorId))throw Error("Sessão de verificação encerrada. Entre novamente.");
   await verifyFactor(factorId,code);
   loginFactors=null;
   try{return await load()}catch(err){await logout();throw err}
 }
 async function logout(){
   if(pending>0)await chain;
   if(session)try{await http("/auth/v1/logout?scope=local",{method:"POST"},true)}catch{}
   session=null;version=null;revisionJSON=null;blocked=false;pending=0;loginFactors=null;emit("offline");
 }
 window.StudioCloud=Object.freeze({configured,registrationOpen,login,verifyLogin,register,logout,load,save,snapshot,financeMonth,automationTask,portalWaitlist,portalAdminList,portalAdminDecision,listFactors,enrollTotp,confirmEnrollment,removeFactor,subscribe(fn){listeners.add(fn);return()=>listeners.delete(fn)},hasSession:authorized,awaitingMfa:()=>!!session&&!!loginFactors,hasPending:()=>pending>0||portalBusy,isBlocked:()=>blocked});
})();

