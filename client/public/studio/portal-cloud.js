"use strict";
(() => {
 const cfg=window.PINTART_CONFIG||{};
 let session=null, factors=[], refresh=null, invitation=false, phoneToken=null;
 const ready=()=>!!session&&!factors.length;
 async function http(path,body,auth=false,method){
   const headers={apikey:cfg.publishableKey,"Content-Type":"application/json"};
   if(auth){if(!session)throw Error("Entre novamente.");headers.Authorization="Bearer "+session.access_token;}
   const r=await fetch(cfg.url+path,{method:method||(body===undefined?"GET":"POST"),headers,
     ...(body===undefined?{}:{body:JSON.stringify(body)}),cache:"no-store",credentials:"omit"});
   let data=null;try{data=await r.json()}catch{}
   if(!r.ok){
     const code=data?.code||data?.error_code;
     if(code==="42501"){session=null;factors=[];throw Error("Esta conta não está autorizada para acessar esta área.");}
     if(code==="22023")throw Error(data.message||"Solicitação inválida.");
     if(code==="23505")throw Error("Já existe uma solicitação neste horário.");
     if(r.status===429)throw Error("Muitas tentativas. Aguarde e tente novamente.");
     if(path.includes("/auth/"))throw Error("Não foi possível autenticar. Confira suas credenciais e o código, se necessário.");
     if(r.status===401){session=null;factors=[];throw Error("Sessão encerrada. Entre novamente.");}
     throw Error("Não foi possível concluir a operação. Atualize e tente novamente.");
   }
   return data;
 }
 function setSession(data){
   if(typeof data?.access_token!=="string"||typeof data?.refresh_token!=="string")throw Error("Sessão inválida.");
   const expiry=data.expires_at||Math.floor(Date.now()/1000)+data.expires_in;
   if(!Number.isFinite(expiry))throw Error("Sessão inválida.");
   session={access_token:data.access_token,refresh_token:data.refresh_token,expiry};
 }
 async function ensure(){
   if(!session)throw Error("Entre novamente.");
   if(Date.now()/1000>=session.expiry-60){
     if(!refresh)refresh=http("/auth/v1/token?grant_type=refresh_token",{refresh_token:session.refresh_token})
       .then(setSession).catch(err=>{session=null;factors=[];throw err}).finally(()=>{refresh=null});
     await refresh;
   }
 }
 async function logout(){
   remember(null);const old=phoneToken;phoneToken=null;
   try{if(old)await http("/rest/v1/rpc/pintart_phone_portal",{token:old,action:"logout",args:{}})}catch{}
   try{if(session)await http("/auth/v1/logout?scope=local",{},true)}catch{}
   session=null;factors=[];refresh=null;invitation=false;
 }
 async function rpc(action,args={}){
   if(phoneToken){
     try{
       const result=await http("/rest/v1/rpc/pintart_phone_portal",{token:phoneToken,action,args});
       if(result?.session_expired){phoneToken=null;remember(null);throw Error("Sessão encerrada. Entre novamente.");}
       return result;
     }catch(err){if(err.message.includes("não está autorizada")){phoneToken=null;remember(null)}remember(null);throw err;}
   }
   if(!ready()||invitation)throw Error("Conclua o login antes de continuar.");
   await ensure();
   return http("/rest/v1/rpc/pintart_portal",{action,args},true);
 }
 async function academy(action,args={}){
   if(action!=="verify"&&!phoneToken)throw Error("Entre com seu CPF e data de nascimento.");
   if(!["verify","student_access","list","detail","lesson","complete","comment","download"].includes(action))throw Error("Ação inválida.");
   const result=await http("/rest/v1/rpc/pintart_academy",{token:action==="verify"?"":phoneToken,action,args});
   if(result?.session_expired){phoneToken=null;remember(null);throw Error("Sessão encerrada. Entre novamente.");}
   return result;
 }
 async function workspace(action,args={}){
   if(!phoneToken)throw Error("Entre com seu CPF e data de nascimento.");
   const result=await http("/rest/v1/rpc/pintart_customer_workspace",{token:phoneToken,action,args});
   if(result?.session_expired){phoneToken=null;remember(null);throw Error("Sessão encerrada. Entre novamente.");}
   return result;
 }
 async function relationship(action,args={}){
   if(!phoneToken)throw Error("Entre com seu CPF e data de nascimento.");
   if(!["list","read","read_all"].includes(action))throw Error("Operação inválida.");
   const result=await http("/rest/v1/rpc/pintart_relationship_customer",{token:phoneToken,action,args});
   if(result?.session_expired){phoneToken=null;remember(null);throw Error("Sessão encerrada. Entre novamente.");}
   return result;
 }
 async function sharedReceipt(key){
   if(!phoneToken)throw Error("Entre com seu CPF e data de nascimento.");
   if(!/^[a-f0-9]{64}$/.test(key||""))throw Error("Link inválido.");
   const result=await http("/rest/v1/rpc/pintart_receipt_shared",{key,phone_session:phoneToken});
   if(result?.session_expired){phoneToken=null;remember(null);throw Error("Sessão encerrada. Entre novamente.")}
   if(result?.unavailable||!result?.receipt)throw Error("Recibo indisponível, expirado ou cancelado. Solicite outro link ao estúdio.");
   return result.receipt;
 }
 const tabKey="pintart.customer.tab";
 function remember(t){try{if(t)sessionStorage.setItem(tabKey,t);else sessionStorage.removeItem(tabKey)}catch{}}
 async function resume(){
   let t;try{t=sessionStorage.getItem(tabKey)}catch{}
   if(!/^[a-f0-9]{64}$/.test(t||""))return null;
   phoneToken=t;
   try{return await rpc("catalog")}catch{phoneToken=null;remember(null);return null}
 }
 async function loginPhone(cpf,birth,pin,extra={}){
   await logout();
   const result=await http("/functions/v1/pintart-first-access",{...extra,cpf:String(cpf).replace(/[^0-9]/g,""),birth,pin:pin||""});
   if(result?.waiting){
     const recovery=result.status==="recovery_required";
     const err=Error(recovery?"Após três tentativas com dados incorretos, enviamos um código ao e-mail cadastrado. Informe o código e corrija a data de nascimento.":"Confira seu e-mail e informe o código do primeiro acesso. Ele vale por 10 minutos.");
     err.firstAccessPending=true;err.recovery=recovery;throw err;
   }
   if(result?.error)throw Error("Não foi possível confirmar agora. Aguarde um minuto e tente novamente.");
   if(!result?.ok||! /^[a-f0-9]{64}$/.test(result.token)){
     const messages={
       invalid_data:"Confira o CPF e a data de nascimento informados.",
       invalid_credentials:"Este CPF já está cadastrado, mas a data de nascimento está incorreta. Confira e tente novamente.",
       not_registered:"CPF não encontrado no cadastro do estúdio. Clique em Criar meu perfil para se cadastrar.",
       already_registered:"Este CPF já possui cadastro. Volte à tela de entrada e informe o CPF e a data de nascimento corretos.",
       rate_limited:"Limite de acessos ou tentativas atingido. Aguarde a liberação automática ou fale com o estúdio.",
       contact_studio:"Não foi possível enviar o código ao e-mail cadastrado. Fale com o estúdio para conferir o cadastro.",
       invalid_code:"Código incorreto ou expirado. Para solicitar outro código, aguarde um minuto e envie com o campo em branco.",
       recovery_invalid_code:"Código de segurança incorreto ou expirado. Para solicitar outro, aguarde um minuto e envie com o campo em branco.",
       recovery_invalid_data:"O CPF já está cadastrado, mas a data de nascimento está incorreta. Corrija a data e confirme o código."
     };
     const err=Error(messages[result?.status]||"Confira os dados informados e tente novamente.");err.accessStatus=result?.status;
     err.recovery=["recovery_invalid_code","recovery_invalid_data"].includes(result?.status);
     err.firstAccessPending=err.recovery||result?.status==="invalid_code";throw err;
   }
   phoneToken=result.token;
   try{const data=await rpc("catalog");remember(phoneToken);return data}catch(err){await logout();throw err}
 }
 async function loginStudent(cpf,birth,code,pin){
   const generic="Não foi possível entrar na Área da aluna. Confira o código, o CPF e a data de nascimento cadastrados ou fale com o estúdio.";
   try{
     const result=await loginPhone(cpf,birth,pin);
     const access=await academy("student_access",{code:String(code||"").trim().toUpperCase()});
     if(access?.ok!==true)throw Error(generic);
     return result;
   }catch(err){await logout();if(err.firstAccessPending)throw err;throw Error(generic)}
 }
 async function publicTerms(){return http("/rest/v1/rpc/pintart_public_terms",{})}
 async function registerPhone({cpf,birth,pin,...extra}){
   extra.phone=window.PintartPhone.normalize(extra.phone,true);
   return loginPhone(cpf,birth,pin,extra);
 }
 async function login(email,password){
   await logout();
   try{
     setSession(await http("/auth/v1/token?grant_type=password",{email,password}));
     const user=await http("/auth/v1/user",undefined,true);
     if(!user?.id||(user.factors!=null&&!Array.isArray(user.factors)))throw Error("Conta inválida.");
     const verified=(user.factors||[]).filter(f=>f.status==="verified");
     factors=verified.filter(f=>f.factor_type==="totp"&&/^[0-9a-f-]{36}$/i.test(f.id));
     if(verified.length&&!factors.length)throw Error("Esta conta exige um segundo fator não suportado. Consulte o estúdio.");
     if(factors.length)return {requiresMfa:true,factors:factors.map(f=>({id:f.id,name:f.friendly_name||"Autenticador"}))};
     return {requiresMfa:false,catalog:await rpc("catalog")};
   }catch(err){await logout();throw err}
 }
 async function verify(id,code){
   if(!factors.some(f=>f.id===id)||!/^\d{6}$/.test(code))throw Error("Informe o código de seis dígitos.");
   await ensure();
   const path="/auth/v1/factors/"+id;
   const challenge=await http(path+"/challenge",{},true);
   setSession(await http(path+"/verify",{challenge_id:challenge.id,code},true));
   factors=[];
   try{return await rpc("catalog")}catch(err){await logout();throw err}
 }
 async function beginInvitation(tokens){
   await logout();
   try{
     setSession(tokens);
     const user=await http("/auth/v1/user",undefined,true);
     if(!user?.email||user.factors?.some(f=>f.status==="verified"))throw Error("Para esta conta, solicite recuperação segura pelo estúdio.");
     if(await http("/rest/v1/rpc/pintart_customer_activation",{},true)!==true)throw Error("Ativação não autorizada. Consulte o estúdio.");
     invitation=true;
     return {email:user.email};
   }catch(err){await logout();throw err}
 }
 async function finishInvitation(password){
   if(!invitation||!session)throw Error("Link inválido ou encerrado. Solicite outro convite.");
   if(typeof password!=="string"||password.length<12||password.length>128)throw Error("Escolha uma senha de 12 a 128 caracteres.");
   await ensure();
   await http("/auth/v1/user",{password},true,"PUT");
   await logout();
 }
 async function recover(email){
   // The configured exact URL must be allowlisted by the project owner.
   const redirect=location.origin+location.pathname;
   await http("/auth/v1/recover?redirect_to="+encodeURIComponent(redirect),{email});
 }
 window.PintartPortal=Object.freeze({resume,relationship,academy,loginPhone,loginStudent,registerPhone,publicTerms,workspace,sharedReceipt,login,verify,logout,rpc,beginInvitation,finishInvitation,recover,hasSession:()=>!!phoneToken||ready()&&!invitation});
})();

