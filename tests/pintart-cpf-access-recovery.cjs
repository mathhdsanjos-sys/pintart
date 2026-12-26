"use strict";
const assert=require("node:assert/strict"),fs=require("node:fs"),vm=require("node:vm"),path=require("node:path");
const root=path.resolve(__dirname,"..");
const browserSource=fs.readFileSync(path.join(root,"client/public/studio/portal-cloud.js"),"utf8");
const uiSource=fs.readFileSync(path.join(root,"client/public/studio/cliente.js"),"utf8");
const edgeSource=fs.readFileSync(path.join(root,"supabase/functions/pintart-first-access/index.ts"),"utf8").replace(":Record<string,string>","").replace("(v:unknown)","(v)").replaceAll(/\)!(?=[;,])/g,")");
function browser(result){
 const window={PINTART_CONFIG:{url:"https://qa.invalid",publishableKey:"qa"}};
 const context={window,sessionStorage:{setItem(){},removeItem(){}},fetch:async(url)=>({ok:true,json:async()=>url.includes("first-access")?result:{services:[]}})};
 vm.runInNewContext(browserSource,context);return window.PintartPortal;
}
async function expect(status,pattern,recovery=false,pending=false){
 const result=status.endsWith("_required")?{waiting:true,status}:{ok:false,status};
 await assert.rejects(browser(result).loginPhone("12345678909","2000-01-01",""),err=>{
 assert.match(err.message,pattern);assert.equal(!!err.firstAccessPending,pending);assert.equal(!!err.recovery,recovery);return true;});
}
async function edge(result){
 let handler,sends=0,mail=null;
 const ctx={Deno:{serve(fn){handler=fn},env:{get:()=>"qa"}},fetch:async(url,opts)=>{
 if(url.includes("/smtp/email")){sends++;mail=JSON.parse(opts.body);return {ok:true};}
 return {ok:true,json:async()=>result};
 },Response,AbortSignal,JSON,Set};
 vm.runInNewContext(edgeSource,ctx);
 const req={method:"POST",headers:new Headers({origin:"https://pintart-esmalteria.pintartesmalteriaa.workers.dev",apikey:"sb_publishable_a04Ifz7XA1DEihgkjIM1Ew_Rxm-6dC2","cf-connecting-ip":"192.0.2.1"}),json:async()=>({cpf:"12345678909",birth:"2000-01-01",pin:""})};
 const resultBody=await (await handler(req)).json();return {resultBody,sends,mail};
}
(async()=>{
 await expect("invalid_credentials",/data de nascimento está incorreta/);
 await expect("not_registered",/Criar meu perfil/);
 await expect("already_registered",/já possui cadastro/);
 await expect("rate_limited",/Limite de acessos/);
 await expect("first_access_required",/primeiro acesso/,false,true);
 await expect("recovery_required",/três tentativas/,true,true);
 await expect("recovery_invalid_data",/data de nascimento está incorreta/,true,true);
 await expect("recovery_invalid_code",/Código de segurança incorreto/,true,true);
 assert.equal((await browser({ok:true,token:"a".repeat(64)}).loginPhone("12345678909","2000-01-01","")).services.length,0);
 for(const status of ["invalid_credentials","not_registered","already_registered","rate_limited"]){const r=await edge({ok:false,status});assert.equal(r.resultBody.status,status);assert.equal(r.resultBody.waiting,undefined);assert.equal(r.sends,0);}
 const r=await edge({status:"recovery_required",recipient:"qa@example.invalid",pin:"123456"});assert.equal(r.sends,1);assert.equal(r.mail.to[0].email,"qa@example.invalid");assert.match(r.mail.subject,/Valide seu acesso/);assert.equal(r.resultBody.status,"recovery_required");assert.equal(r.resultBody.waiting,true);assert.equal(r.resultBody.pin,undefined);assert.equal(r.resultBody.recipient,undefined);
 const legacy=await edge({ok:false});assert.equal(legacy.resultBody.waiting,undefined);
 const wait=await edge({waiting:true,status:"recovery_required"});assert.equal(wait.sends,0);assert.equal(wait.resultBody.status,"recovery_required");
 assert.match(uiSource,/if\(err\.firstAccessPending\)/);assert.match(uiSource,/Código de segurança/);
 console.log("PASS: mensagens, abertura do código apenas quando necessária, envio simulado, privacidade do código e login");
})().catch(e=>{console.error(e);process.exitCode=1});
