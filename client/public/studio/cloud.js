"use strict";
(() => {
 const config=window.PINTART_CONFIG||{};
 const configured=/^https:\/\/[a-z0-9]+\.supabase\.co$/.test(config.url||"") && /^sb_publishable_[A-Za-z0-9_-]+$/.test(config.publishableKey||"");
 const registrationOpen=config.registrationOpen===true;
 let rememberedId=null, refreshInFlight=null;
 const rememberKey="pintart.admin.session.v1:"+config.url;
 const maxMfaAge=30*24*60*60;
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
 // Persist only the rotating refresh credential after successful AAL2 and RPC authorization.
 // No password, TOTP secret, code, or business payload is persisted by this module.
 const claims=()=>{try{const part=session.access_token.split(".")[1].replace(/-/g,"+").replace(/_/g,"/");return JSON.parse(atob(part))}catch{return {}}};
 const aal=()=>claims().aal==="aal2"?"aal2":"aal1";
 const deadline=()=>{
   const c=claims();if(c.aal!=="aal2"||!Array.isArray(c.amr))return 0;
   const now=Math.floor(Date.now()/1000);
   const verified=c.amr.filter(a=>["totp","mfa/totp"].includes(a.method)&&Number.isInteger(a.timestamp)&&a.timestamp>0&&a.timestamp<=now+60).map(a=>a.timestamp);
   return verified.length?Math.max(...verified)+maxMfaAge:0;
 };
 const storage=()=>{try{return window.localStorage}catch{return null}};
 const canRemember=()=>!!storage()&&typeof window.navigator?.locks?.request==="function";
 function readRemembered(){
   try{const x=JSON.parse(storage()?.getItem(rememberKey)||"null");return x&&typeof x.refresh==="string"&&x.refresh.length>0&&x.refresh.length<4096&&uuid(x.id)&&Number.isInteger(x.until)&&(x.locked===undefined||typeof x.locked==="boolean")?x:null}catch{return null}
 }
 function forget(id=null){try{const x=readRemembered();if(!id||x?.id===id)storage()?.removeItem(rememberKey)}catch{}}
 function writeRemembered(locked){
   const c=claims(),previous=readRemembered(),same=previous?.id===c.session_id;
   const until=same?Math.min(previous.until,deadline()):deadline();
   if(!canRemember()||!uuid(c.session_id)||until<=Date.now()/1000||aal()!=="aal2")return false;
   try{const record={id:c.session_id,refresh:session.refresh_token,until};
     if(locked===true||(locked===undefined&&same&&previous.locked===true))record.locked=true;
     storage().setItem(rememberKey,JSON.stringify(record));rememberedId=c.session_id;return true}catch{return false}
 }
 const withLock=fn=>canRemember()?window.navigator.locks.request(rememberKey,fn):fn();
 const rememberedUntil=()=>{const x=readRemembered();return rememberedId&&x?.id===rememberedId?Math.min(x.until,deadline()):0};
 const isExpired=()=>!!session&&((aal()==="aal2"&&deadline()<=Date.now()/1000)||(rememberedId!==null&&(readRemembered()?.id!==rememberedId||rememberedUntil()<=Date.now()/1000||readRemembered()?.locked===true)));
 const transientError=err=>err instanceof TypeError||err?.status===429||err?.status>=500;
 function clearSession(){rememberedId=null;session=null;version=null;revisionJSON=null;blocked=false;pending=0;loginFactors=null;emit("offline")}
 async function refreshSession(){
   if(refreshInFlight)return refreshInFlight;
   refreshInFlight=withLock(async()=>{
     if(!session)throw Error("Sessão encerrada.");
     let token=session.refresh_token;
     if(rememberedId){const stored=readRemembered();if(!stored||stored.id!==rememberedId||stored.locked||stored.until<=Date.now()/1000)throw Error("Sessão de 30 dias encerrada. Entre novamente.");token=stored.refresh}
     const oldId=rememberedId;
     const next=await http("/auth/v1/token?grant_type=refresh_token",{method:"POST",body:JSON.stringify({refresh_token:token})});
     setSession(next);
     if(oldId){
       if(claims().session_id!==oldId||aal()!=="aal2"||deadline()<=Date.now()/1000||readRemembered()?.id!==oldId||!writeRemembered())throw Error("Sessão lembrada inválida. Entre novamente.");
     }
   }).finally(()=>{refreshInFlight=null});
   return refreshInFlight;
 }
 const validateSession=async()=>{
   if(!session)throw Error("Sessão encerrada.");
   if(isExpired())throw Error("Sessão de 30 dias encerrada. Entre novamente com o autenticador.");
   if(Date.now()/1000>session.expires_at-60)await refreshSession();
   if(isExpired())throw Error("Sessão de 30 dias encerrada. Entre novamente com o autenticador.");
 };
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
 async function launch(action="status",options={}){
   if(!authorized()||blocked||pending||portalBusy)throw Error("Aguarde a sincronização ou entre novamente.");
   if(aal()!=="aal2")throw Error("Segundo fator obrigatório para gerenciar acessos.");
   if(!["status","bind","revoke"].includes(action))throw Error("Operação inválida.");
   portalBusy=true;
   try{
     await validateSession();
     const args=action==="status"?{}:{version,client_id:options.id,revision:options.revision,reason:options.reason};
     const result=await http("/rest/v1/rpc/pintart_launch",{method:"POST",body:JSON.stringify({action,args})},true);
     if(result?.version!==version)throw Error("Painel desatualizado. Recarregue os dados antes de continuar.");
     if(typeof result.integrity!=="boolean"||!Array.isArray(result.clients)||result.clients.some(x=>typeof x.id!=="string"||typeof x.status!=="string"||typeof x.account!=="string"||!Number.isInteger(x.revision)||x.revision<0||typeof x.can_bind!=="boolean"||typeof x.can_revoke!=="boolean")||new Set(result.clients.map(x=>x.id)).size!==result.clients.length)throw Error("Resposta de acessos inválida.");
     return result;
   }catch(err){
     if(err.code==="40001")throw Error("Painel ou vínculo desatualizado. Atualize a lista ou recarregue os dados.");
     if(err.code==="42501")throw Error("Acesso administrativo com segundo fator obrigatório.");
     throw err;
   }finally{portalBusy=false}
 }
 async function financeAccounting(action,args={}){
   if(!authorized()||blocked||pending||portalBusy||aal()!=="aal2")throw Error("Aguarde a sincronização e confirme o segundo fator.");
   if(!["list","audit","prepare","finish","get","void","abandon","complete"].includes(action))throw Error("Operação contábil inválida.");
   portalBusy=true;
   try{await validateSession();return await accountingRpc(action,args)}
   catch(err){if(err.code==="40001")throw Error("Outro acesso alterou os dados. Recarregue o painel.");throw err}
   finally{portalBusy=false}
 }
 async function accountingEmail(action,args={}){
   if(!authorized()||blocked||pending||portalBusy||aal()!=="aal2")throw Error("Aguarde a sincronização e confirme o segundo fator.");
   if(!["status","configure","send"].includes(action)||!/^\d{4}-(0[1-9]|1[0-2])$/.test(args.month||""))throw Error("Competência inválida.");
   if(action==="send"&&(args.confirmed!==true||typeof args.expected_email!=="string"))throw Error("Confirme o contador autorizado.");
   portalBusy=true;
   try{
     await validateSession();
     const endpoint=action!=="configure"?"/functions/v1/pintart-accounting-email":"/rest/v1/rpc/pintart_accounting_email";
     const body=action==="send"?{month:args.month,expected_email:args.expected_email,confirmed:true,format:"attendance_pdf",version}:action==="status"?{action,month:args.month}:{action,args};
     const result=await http(endpoint,{method:"POST",body:JSON.stringify(body)},true);
     if(action==="send"){
       if(!uuid(result?.id)||!["sending","accepted","failed","unknown"].includes(result.status))throw Error("Resultado indisponível. Confira o histórico antes de repetir.");
     }else if(!Array.isArray(result?.rows)||typeof result?.transport_ready!=="boolean"||(result.recipient!==null&&typeof result.recipient!=="string"))throw Error("Histórico contábil indisponível.");
     return result;
   }finally{portalBusy=false}
 }
 function accountingRpc(action,args){
   return http("/rest/v1/rpc/pintart_finance_accounting",{method:"POST",body:JSON.stringify({action,args:{...args,version}})},true);
 }
 async function evidenceBytes(row){
   const A=window.StudioAccounting;if(!A.validMeta(row))throw Error("Referência de comprovante inválida.");
   await validateSession();
   const r=await fetch(config.url+"/storage/v1/object/authenticated/pintart-finance-evidence/"+row.object_key,{headers:{apikey:config.publishableKey,Authorization:"Bearer "+session.access_token},cache:"no-store",credentials:"omit"});
   if(!r.ok)throw Error("Não foi possível consultar o comprovante privado.");
   const len=r.headers?.get("content-length");if(len&&Number(len)>A.MAX_FILE)throw Error("Comprovante maior que o limite.");
   const b=new Uint8Array(await r.arrayBuffer());return A.verifyBytes(row,b);
 }
 async function readFinanceEvidence(row){
   if(!authorized()||blocked||pending||portalBusy||aal()!=="aal2")throw Error("Aguarde a sincronização e confirme o segundo fator.");
   if(!["ready","void","pending"].includes(row?.status))throw Error("Comprovante indisponível.");
   portalBusy=true;
   try{return await evidenceBytes(row)}finally{portalBusy=false}
 }
 async function uploadFinanceEvidence(ledgerId,file,category,note){
   if(!authorized()||blocked||pending||portalBusy||aal()!=="aal2")throw Error("Aguarde a sincronização e confirme o segundo fator.");
   portalBusy=true;
   try{
     const A=window.StudioAccounting,desc=await A.describeFile(file);
     await validateSession();
     const row=await accountingRpc("reserve",{...desc,ledger_id:ledgerId,category,note});
     if(!A.validMeta(row)||row.sha256!==desc.sha256||!["pending","ready"].includes(row.status)||row.ledger_id!==ledgerId)throw Error("Reserva inválida.");
     if(!row.object_present&&row.status==="pending"){
       await validateSession();
       await http("/storage/v1/object/pintart-finance-evidence/"+row.object_key,{method:"POST",headers:{"Content-Type":file.type,"cache-control":"0","x-upsert":"false"},body:file},true);
     }
     // Read the actual persisted bytes before completing. Never mark a missing
     // or divergent object as complete. A failed upload leaves a retryable reservation.
     await evidenceBytes(row);
     if(row.status==="ready")return row;
     const done=await accountingRpc("complete",{id:row.id,sha256:row.sha256});
     if(!A.validMeta(done)||done.status!=="ready"||done.id!==row.id||done.sha256!==row.sha256)throw Error("Confirmação do comprovante inválida.");
     return done;
   }catch(err){if(err.code==="40001")throw Error("Outro acesso alterou os dados. Recarregue o painel.");throw err}
   finally{portalBusy=false}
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
 async function careTask(action,args={}){
   if(!authorized()||blocked||pending||portalBusy||aal()!=="aal2")throw Error("Aguarde a sincronização e confirme o segundo fator.");
   if(!["list","refresh","preview","sent","dismiss","outcome"].includes(action))throw Error("Operação de acompanhamento inválida.");
   portalBusy=true;
   try{await validateSession();return await http("/rest/v1/rpc/pintart_care",{method:"POST",body:JSON.stringify({action,args})},true);}
   finally{portalBusy=false}
 }
 const nailPath=p=>/^nail\/[a-zA-Z0-9_-]{1,128}\/[LR][1-5]\/[a-f0-9-]{36}\.(jpg|png|webp)$/.test(p||"");
 async function uploadNailPhoto(aid,digit,file){
   if(!authorized()||blocked||pending||portalBusy||aal()!=="aal2")throw Error("Aguarde a sincronização e confirme o segundo fator.");
   const extensions={"image/jpeg":"jpg","image/png":"png","image/webp":"webp"};
   if(!file||!extensions[file.type]||file.size<1||file.size>1048576)throw Error("Selecione uma foto JPG, PNG ou WebP de até 1 MB.");
   const key="nail/"+aid+"/"+digit+"/"+window.crypto.randomUUID()+"."+extensions[file.type];
   if(!nailPath(key))throw Error("Vínculo da foto inválido.");
   portalBusy=true;
   try{await validateSession();await http("/storage/v1/object/pintart-private-nail-photos/"+key,{method:"POST",headers:{"Content-Type":file.type,"cache-control":"0","x-upsert":"false"},body:file},true);return key;}
   finally{portalBusy=false}
 }
 async function readNailPhoto(key){
   if(!authorized()||blocked||pending||portalBusy||aal()!=="aal2"||!nailPath(key))throw Error("Foto indisponível. Confirme o segundo fator.");
   portalBusy=true;
   try{
     await validateSession();
     const r=await fetch(config.url+"/storage/v1/object/authenticated/pintart-private-nail-photos/"+key,{headers:{apikey:config.publishableKey,Authorization:"Bearer "+session.access_token},cache:"no-store",credentials:"omit"});
     if(!r.ok)throw Error("Não foi possível consultar a foto privada.");const b=await r.blob();
     if(!["image/jpeg","image/png","image/webp"].includes(b.type)||b.size>1048576)throw Error("Arquivo inválido.");
     return await new Promise((ok,fail)=>{const reader=new FileReader();reader.onload=()=>ok(reader.result);reader.onerror=()=>fail(Error("Não foi possível ler a foto."));reader.readAsDataURL(b)});
   }finally{portalBusy=false}
 }
 async function uploadPublicPhoto(file){
   if(!authorized()||blocked||pending||portalBusy||aal()!=="aal2")throw Error("Aguarde a sincronização ou entre novamente com o segundo fator.");
   const extensions={"image/jpeg":"jpg","image/png":"png","image/webp":"webp"};
   if(!file||!extensions[file.type]||file.size<1||file.size>3145728)throw Error("Selecione uma foto JPG, PNG ou WebP de até 3 MB.");
   const name=window.crypto.randomUUID()+"."+extensions[file.type];
   portalBusy=true;
   try{
     await validateSession();
     await http("/storage/v1/object/pintart-public-media/"+name,{method:"POST",headers:{"Content-Type":file.type,"cache-control":"3600","x-upsert":"false"},body:file},true);
     return config.url+"/storage/v1/object/public/pintart-public-media/"+name;
   }finally{portalBusy=false}
 }
 async function relationship(action,args={}){
   if(!authorized()||blocked||pending||portalBusy||aal()!=="aal2")throw Error("Aguarde a sincronização e confirme o segundo fator.");
   if(!["list","refresh","preview","sent","dismiss","daily_list","daily_config","daily_generate","slot_alert"].includes(action))throw Error("Operação inválida.");
   if(["preview","sent","dismiss"].includes(action)&&!uuid(args.id))throw Error("Contato inválido.");
   await validateSession();
   return http("/rest/v1/rpc/pintart_relationship_admin",{method:"POST",body:JSON.stringify({action,args})},true);
 }
 async function emailTransport(action,args={}){
   if(!authorized()||blocked||pending||portalBusy||aal()!=="aal2")throw Error("Aguarde a sincronização e confirme o segundo fator.");
   if(!["config","test","daily"].includes(action))throw Error("Operação inválida.");
   await validateSession();
   return http("/rest/v1/rpc/"+(action==="config"?"pintart_email_transport_config":action==="daily"?"pintart_daily_summary_email_config":"pintart_email_test_request"),{method:"POST",body:JSON.stringify(args)},true);
 }
 async function emailStatus(){
   if(!authorized()||blocked||pending||portalBusy)throw Error("Aguarde a sincronização ou entre novamente.");
   if(aal()!=="aal2")throw Error("Segundo fator obrigatório.");
   await validateSession();
   return http("/rest/v1/rpc/pintart_email_status",{method:"POST",body:"{}"},true);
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
 async function portalWaitAction(operation,id,times=[],date=null){
   if(!authorized()||blocked||pending||portalBusy||aal()!=='aal2')throw Error('Aguarde a sincronização e confirme o segundo fator.');
   if(!['options','offer','decline'].includes(operation)||!uuid(id))throw Error('Operação inválida.');
   await validateSession();
   return http('/rest/v1/rpc/pintart_portal',{method:'POST',body:JSON.stringify({action:'admin_waitlist',args:{operation,id,times,date}})},true);
 }
 async function portalReports(action,args={}){
   if(!authorized()||blocked||pending||portalBusy||aal()!=='aal2')throw Error('Aguarde a sincronização e confirme o segundo fator.');
   if(!['admin_acceptances','admin_product_metrics'].includes(action))throw Error('Relatório inválido.');
   await validateSession();return http('/rest/v1/rpc/pintart_portal',{method:'POST',body:JSON.stringify({action,args})},true);
 }
 async function portalEvents(){return http("/rest/v1/rpc/pintart_portal",{method:"POST",body:JSON.stringify({action:"admin_events",args:{}})},true);}
 async function portalAdminList(){
   if(!authorized()||blocked||portalBusy)throw Error("Entre novamente ou aguarde a sincronização.");
   await validateSession();
   return http("/rest/v1/rpc/pintart_portal",{method:"POST",body:JSON.stringify({action:"admin_list",args:{}})},true);
 }
 async function portalAdminDecision(id,decision,payment=null){
   if(!authorized()||blocked||pending||portalBusy)throw Error("Aguarde a sincronização antes de decidir.");
   if(!uuid(id)||!["approve","reject"].includes(decision))throw Error("Solicitação inválida.");
   portalBusy=true;
   try{
     await validateSession();
     const result=await http("/rest/v1/rpc/pintart_portal",{method:"POST",body:JSON.stringify({action:"admin_decide",args:{id,decision,version,...(payment?{payment_confirmed:payment.payment_confirmed===true,credit_date:payment.credit_date,bank_reference:payment.bank_reference}:{})}})},true);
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
 async function recurringApprove(planId){
   if(!authorized()||blocked||pending||portalBusy||aal()!=="aal2")throw Error("Aguarde a sincronização e confirme o segundo fator.");
   portalBusy=true;
   try{
     await validateSession();const result=await http("/rest/v1/rpc/pintart_recurring_approve",{method:"POST",body:JSON.stringify({plan_id:planId,expected_version:version})},true);
     if(result?.version!==version+1||!result.payload)throw Error("Resposta inválida. Recarregue o painel.");
     version=result.version;revisionJSON=JSON.stringify(result.payload);return result.payload;
   }catch(err){if(err.code==="40001")throw Error("Outro acesso alterou os dados. Recarregue o painel antes de aprovar.");throw err}finally{portalBusy=false}
 }
 async function phoneAdmin(action,cid){
   if(!authorized()||blocked||pending||portalBusy||aal()!=="aal2")throw Error("Aguarde a sincronização e confirme o segundo fator.");
   if(!["status","enable","disable"].includes(action))throw Error("Ação inválida.");
   portalBusy=true;
   try{await validateSession();return await http("/rest/v1/rpc/pintart_phone_admin",{method:"POST",body:JSON.stringify({action,cid})},true)}finally{portalBusy=false}
 }
 async function courseSales(action,args={}){
   if(!authorized()||blocked||pending||portalBusy||aal()!=="aal2")throw Error("Aguarde a sincronização e confirme o segundo fator.");
   if(!["list","detail","create","payment","cancel","receipt","refund","reverse","correct"].includes(action))throw Error("Ação inválida.");
   portalBusy=true;
   try{
     await validateSession();
     const writes=["create","payment","cancel","refund","reverse","correct"].includes(action);
     const result=await http("/rest/v1/rpc/pintart_course_sales",{method:"POST",body:JSON.stringify({action,args:writes?{...args,version}:args})},true);
     if(writes){
       if(![version,version+1].includes(result?.version)||!result.payload||!result.sale)throw Error("Resposta de venda inválida. Recarregue o painel.");
       version=result.version;revisionJSON=JSON.stringify(result.payload);
     }
     return result;
   }catch(err){if(err.code==="40001")throw Error("Outro acesso alterou os dados. Recarregue o painel antes de confirmar.");throw err}finally{portalBusy=false}
 }
 async function academy(action,args={}){
   if(!authorized()||blocked||pending||portalBusy||aal()!=="aal2"||!/^admin_[a-z_]+$/.test(action))throw Error("Aguarde a sincronização e confirme o segundo fator.");
   portalBusy=true;
   try{await validateSession();return await http("/rest/v1/rpc/pintart_academy",{method:"POST",body:JSON.stringify({token:"",action,args})},true)}finally{portalBusy=false}
 }
 async function customerWorkspace(action,args={}){
   if(!authorized()||blocked||pending||portalBusy||aal()!=="aal2")throw Error("Aguarde a sincronização e confirme o segundo fator.");
   if(!["admin_balances","admin_balance","admin_balance_add","admin_pending","admin_profile","admin_details_save","admin_approve_profile","admin_reject_profile","admin_inspirations","admin_image","admin_publish","admin_special_list","admin_special_reply"].includes(action))throw Error("Ação inválida.");
   portalBusy=true;
   try{
     await validateSession();
     const result=await http("/rest/v1/rpc/pintart_customer_workspace",{method:"POST",body:JSON.stringify({token:"",action,args})},true);
     if(action==="admin_approve_profile"){if(!Number.isInteger(result?.version)||!result.payload)throw Error("Resposta inválida. Recarregue o painel.");version=result.version;revisionJSON=JSON.stringify(result.payload);}
     return result;
   }finally{portalBusy=false}
 }
 async function receipts(action,args={}){
   if(!authorized()||blocked||pending||portalBusy)throw Error("Aguarde a sincronização ou recarregue o painel.");
   if(aal()!=="aal2")throw Error("Segundo fator obrigatório para recibos.");
   if(!["list","get","issue","void"].includes(action))throw Error("Ação inválida.");
   portalBusy=true;
   try{await validateSession();return await http("/rest/v1/rpc/pintart_receipts",{method:"POST",body:JSON.stringify({action,args})},true)}finally{portalBusy=false}
 }
 async function receiptEmail(action,rid,expected_email=null,confirmed=false){
   if(!authorized()||blocked||pending||portalBusy||aal()!=="aal2"||!uuid(rid))throw Error("Aguarde a sincronização e confirme o segundo fator.");
   if(!["history","queue"].includes(action)||(action==="queue"&&(confirmed!==true||typeof expected_email!=="string")))throw Error("Confirme o envio e o destinatário.");
   portalBusy=true;
   try{
     await validateSession();
     const result=await http("/rest/v1/rpc/pintart_receipt_email",{method:"POST",body:JSON.stringify({action,rid,expected_email,confirmed})},true);
     if(!Array.isArray(result?.rows))throw Error("Histórico de envio indisponível.");
     return result;
   }finally{portalBusy=false}
 }
 async function receiptShare(rid){
   if(!authorized()||blocked||pending||portalBusy||aal()!=="aal2"||!uuid(rid))throw Error("Aguarde a sincronização e confirme o segundo fator.");
   portalBusy=true;
   try{
     await validateSession();
     const result=await http("/rest/v1/rpc/pintart_receipt_share_create",{method:"POST",body:JSON.stringify({rid})},true);
     if(!/^[a-f0-9]{64}$/.test(result?.key||"")||!Number.isFinite(Date.parse(result.expires_at)))throw Error("Link indisponível.");
     return result;
   }finally{portalBusy=false}
 }
 async function fullSnapshot(){
   if(!authorized()||blocked||pending||portalBusy)throw Error("Aguarde a sincronização ou recarregue o painel antes de gerar o backup.");
   if(aal()!=="aal2")throw Error("Segundo fator obrigatório para exportação operacional.");
   portalBusy=true;
   try{
     await validateSession();
     const result=await http("/rest/v1/rpc/pintart_operational_backup",{method:"POST",body:"{}"},true);
     if(result?.source!=="cloud"||result.scope!=="operational"||![1,2,3,4,5,6,7,8,9,10].includes(result.schemaVersion)||!Number.isSafeInteger(result.version)||!result.payload||!result.records||!result.counts)throw Error("Resposta de backup inválida.");
     if(result.schemaVersion>=9){
       const rows=result.records.finance_evidence,A=window.StudioAccounting;
       if(!Array.isArray(rows))throw Error("Inventário de comprovantes inválido.");
       for(const row of rows){
         if(!A.validMeta(row))throw Error("Metadados de comprovante inválidos.");
         if(A.included(row)||(row.status==="pending"&&row.object_present)){
           if(!row.object_present)throw Error("Comprovante ausente. Backup não gerado.");
           row.content_base64=A.base64(await evidenceBytes(row));
         }
       }
     }
     return result;
   }finally{portalBusy=false}
 }
 async function register(email,password){
   if(!registrationOpen)throw Error("Cadastros administrativos fechados. Utilize a conta existente.");
   // Confirmation email is sent by Supabase; the user chooses the password.
   await http("/auth/v1/signup",{method:"POST",body:JSON.stringify({email,password})});
 }
 async function login(email,password){
   if(session)await logout();
   const remembered=readRemembered();
   const data=await http("/auth/v1/token?grant_type=password",{method:"POST",body:JSON.stringify({email,password})});
   setSession(data);
   try{
     // A password-only token is never used for administrative operations.
     // Reuse the original AAL2 session only after the same account proves its password.
     const passwordSession=session,sub=claims().sub,passId=claims().session_id;
     if(remembered&&remembered.until>Date.now()/1000&&canRemember()&&uuid(sub)){
       session=null;
       try{
         const payload=await resume(sub);
         if(payload!==null){
           if(passId!==remembered.id)try{await http("/auth/v1/logout?scope=local",{method:"POST",headers:{Authorization:"Bearer "+passwordSession.access_token}})}catch{}
           return {requiresMfa:false,payload};
         }
       }catch(err){
         if(err?.rememberedAccountMismatch||err?.rememberedTransient){
           try{await http("/auth/v1/logout?scope=local",{method:"POST",headers:{Authorization:"Bearer "+passwordSession.access_token}})}catch{}
           throw err;
         }
       }
       session=passwordSession;
     }
     const verified=(await readFactors()).filter(f=>f.status==="verified");
     if(verified.length&&(aal()!=="aal2"||deadline()<=Date.now()/1000)){
       loginFactors=verified.filter(f=>f.type==="totp");
       if(!loginFactors.length)throw Error("Esta conta exige um segundo fator não compatível com o painel. Consulte o administrador.");
       return {requiresMfa:true,factors:loginFactors};
     }
     return {requiresMfa:false,payload:await load()};
   }catch(err){
     if(err?.rememberedAccountMismatch||err?.rememberedTransient){clearSession();throw err}
     await logout();throw err
   }
 }
 async function verifyLogin(factorId,code,remember=false){
   if(!session||!loginFactors?.some(f=>f.id===factorId))throw Error("Sessão de verificação encerrada. Entre novamente.");
   await verifyFactor(factorId,code);
   loginFactors=null;
   try{
     const payload=await load();
     if(remember&&!writeRemembered())emit("online","Não foi possível lembrar este navegador; a sessão fica apenas aberta.");
     return payload;
   }catch(err){await logout();throw err}
 }
 async function resume(expectedSub=null){
   if(!configured||!canRemember()||session)return null;
   const initial=readRemembered();
   if(!initial)return null;
   if(initial.until<=Date.now()/1000){forget(initial.id);return null}
   if(initial.locked&&!expectedSub)return null;
   try{
     await withLock(async()=>{
       const stored=readRemembered();
       if(!stored||stored.id!==initial.id||stored.until<=Date.now()/1000||stored.locked&&!expectedSub)throw Error("Sessão encerrada.");
       const next=await http("/auth/v1/token?grant_type=refresh_token",{method:"POST",body:JSON.stringify({refresh_token:stored.refresh})});
       setSession(next);
       if(aal()!=="aal2"||claims().session_id!==stored.id||deadline()<=Date.now()/1000||readRemembered()?.id!==stored.id||!writeRemembered(stored.locked===true))throw Error("É necessário confirmar o autenticador novamente.");
       if(expectedSub&&claims().sub!==expectedSub){const err=Error("Este navegador está lembrado para outra conta. Use a conta original ou escolha esquecer este navegador.");err.rememberedAccountMismatch=true;throw err}
       // Unlocked only after the correct password was confirmed. Refresh rotation was persisted first.
       if(stored.locked&&!writeRemembered(false))throw Error("Não foi possível desbloquear este navegador.");
     });
     const verified=(await readFactors()).some(f=>f.status==="verified"&&f.type==="totp");
     if(!verified)throw Error("Autenticador alterado.");
     return await load();
   }catch(err){
     const transient=transientError(err);
     // A temporary failure (or a different account) must not erase a valid refresh credential.
     if(!transient&&!err?.rememberedAccountMismatch)forget(initial.id);
     if(initial.locked&&readRemembered()?.id===initial.id){
       try{const current=readRemembered();storage().setItem(rememberKey,JSON.stringify({...current,locked:true}))}catch{}
     }
     clearSession();
     if(err?.rememberedAccountMismatch)throw err;
     if(transient){const e=Error("Conexão temporariamente indisponível. Tente retomar a sessão lembrada, sem gerar novo código.");e.rememberedTransient=true;throw e}
     throw Error("Sessão lembrada não pôde ser restaurada. Entre novamente com o autenticador.");
   }
 }
 async function lockPanel(){
   if(!authorized()||pending||blocked||portalBusy||!rememberedId)throw Error("Este navegador não está lembrado ou há sincronização pendente.");
   if(refreshInFlight)await refreshInFlight;
   await withLock(async()=>{
     const stored=readRemembered();
     if(!stored||stored.id!==rememberedId||stored.until<=Date.now()/1000||stored.locked)throw Error("Sessão lembrada indisponível.");
     // Keep the latest rotated refresh credential, not this tab's possibly older token.
     storage().setItem(rememberKey,JSON.stringify({...stored,locked:true}));
   });
   clearSession();
 }
 async function logout(){
   if(pending>0)await chain;
   if(refreshInFlight)try{await refreshInFlight}catch{}
   const sid=rememberedId||(!session?readRemembered()?.id:null);
   await withLock(async()=>{
     // Revoke the Auth session where possible, delete the browser credential regardless of network.
     if(sid){
       const stored=readRemembered();
       if(stored?.id===sid){
         if(!session||Date.now()/1000>=session.expires_at-5)try{setSession(await http("/auth/v1/token?grant_type=refresh_token",{method:"POST",body:JSON.stringify({refresh_token:stored.refresh})}))}catch{}
         forget(sid);
       }
     }
     if(session)try{await http("/auth/v1/logout?scope=local",{method:"POST"},true)}catch{}
   });
   rememberedId=null;session=null;version=null;revisionJSON=null;blocked=false;pending=0;loginFactors=null;emit("offline");
 }
 async function publicBio(action="read",data=null){
   if(!authorized())throw Error("Entre no painel administrativo.");
   await validateSession();
   const path="/rest/v1/pintart_public_bio?id=eq.1";
   if(action==="read"){const rows=await http(path,{},true);if(!Array.isArray(rows)||rows.length!==1)throw Error("Bio indisponível.");return rows[0];}
   if(action!=="save"||!Number.isInteger(data?.revision))throw Error("Recarregue a bio antes de salvar.");
   const {revision,published,title,subtitle,about,photo,whatsapp,instagram,address,theme}=data;
   const rows=await http(path+"&revision=eq."+revision,{method:"PATCH",headers:{Prefer:"return=representation"},body:JSON.stringify({revision:revision+1,published,title,subtitle,about,photo,whatsapp,instagram,address,theme})},true);
   if(!Array.isArray(rows)||rows.length!==1)throw Error("A bio foi alterada em outra sessão ou sua conta não possui autorização. Reabra a edição.");
   return rows[0];
 }
 window.StudioCloud=Object.freeze({publicBio,emailTransport,relationship,financeAccounting,accountingEmail,uploadFinanceEvidence,readFinanceEvidence,courseSales,academy,careTask,uploadNailPhoto,readNailPhoto,configured,registrationOpen,login,verifyLogin,register,logout,load,save,resume:()=>resume(),canRemember,hasRemembered:()=>!!readRemembered(),isExpired,rememberedUntil,lockPanel,dropLocalSession:clearSession,isRememberedLocked:()=>readRemembered()?.locked===true,snapshot,fullSnapshot,recurringApprove,phoneAdmin,customerWorkspace,receipts,receiptEmail,receiptShare,launch,financeMonth,automationTask,emailStatus,uploadPublicPhoto,portalWaitlist,portalWaitAction,portalReports,portalEvents,portalAdminList,portalAdminDecision,listFactors,enrollTotp,confirmEnrollment,removeFactor,subscribe(fn){listeners.add(fn);return()=>listeners.delete(fn)},hasSession:authorized,awaitingMfa:()=>!!session&&!!loginFactors,hasPending:()=>pending>0||portalBusy,isBlocked:()=>blocked});
})();


