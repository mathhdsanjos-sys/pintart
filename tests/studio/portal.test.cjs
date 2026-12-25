"use strict";
const {test}=require("node:test");
const assert=require("node:assert/strict"),fs=require("node:fs"),vm=require("node:vm"),path=require("node:path");
const src=fs.readFileSync(path.join(__dirname,"../../client/public/studio/portal-cloud.js"),"utf8");
const factor="aaaaaaaa-1111-4444-8888-aaaaaaaaaaaa";
function sandbox({denied=false,mfa=false,studentCode="PTA-"+"A".repeat(20),studentExpired=false,firstAccessWaiting=false}={}){
 const calls=[];let user={id:"mock",email:"cliente@example.invalid",factors:mfa?[{id:factor,status:"verified",factor_type:"totp"}]:[]};
 const ctx={window:{PINTART_CONFIG:{url:"https://pintarttest.supabase.co",publishableKey:"sb_publishable_example"}},location:{origin:"https://pintart.example",pathname:"/studio/cliente.html"},Date,JSON,Error,Promise,encodeURIComponent,
 fetch:async(url,opts)=>{
  const data=opts.body===undefined?undefined:JSON.parse(opts.body);calls.push({url,opts,data});
  const ok=data=>({ok:true,json:async()=>data});
  if(url.includes("/token?"))return ok({access_token:"mock-token",refresh_token:"mock-refresh",expires_in:3600});
  if(url.endsWith("/user"))return ok(user);
  if(url.endsWith("/challenge"))return ok({id:"mock-challenge"});
  if(url.endsWith("/verify"))return ok({access_token:"mock-mfa",refresh_token:"mock-refresh2",expires_in:3600});
  if(url.includes("/logout")||url.includes("/recover?"))return ok({});
  if(url.endsWith("/rpc/pintart_customer_activation"))return ok(!denied);
  if(url.endsWith("/rpc/pintart_receipt_shared"))return ok({receipt:{receipt_no:"1",client_name:"Fixture"}});
  if(url.endsWith("/functions/v1/pintart-first-access"))return ok(denied?{ok:false}:firstAccessWaiting&&!data.pin?{waiting:true}:{ok:true,token:"a".repeat(64)});
  if(url.endsWith("/rpc/pintart_academy"))return ok(studentExpired?{session_expired:true}:{ok:data.action==="student_access"&&data.args.code===studentCode});
  if(url.endsWith("/rpc/pintart_phone_portal"))return ok(data.action==="catalog"?{name:"Cliente",services:[],open:false}:data.action==="logout"?{ok:true}:data.action==="expired"?{session_expired:true}:{status:"Solicitado"});
  if(url.includes("/rpc/"))return denied?{ok:false,status:403,json:async()=>({code:"42501"})}:ok(data.action==="catalog"?{name:"Cliente",services:[],open:false}:{status:"Solicitado"});
  throw Error("Unexpected request");
 }};
 vm.runInNewContext(src,ctx);
 return {api:ctx.window.PintartPortal,calls};
}
test("portal autentica e consulta somente RPC segregada; sem sessão não consulta",async()=>{
 const {api,calls}=sandbox();await assert.rejects(api.rpc("mine"),/login/);
 const result=await api.login("cliente@example.invalid","secret");
 assert.equal(result.catalog.name,"Cliente");
 await api.rpc("request",{service_id:"svc",date:"2099-01-01",time:"09:00",price:50,duration:60});
 assert.equal(calls.at(-1).data.args.client_id,undefined);
 assert.equal(calls.at(-1).opts.headers.Authorization,"Bearer mock-token");
 assert.ok(calls.every(c=>!c.url.includes("pintart_state")));
 await api.logout();await assert.rejects(api.rpc("mine"),/login/);
});
test("conta não vinculada não entra na área privada",async()=>{
 const {api}=sandbox({denied:true});await assert.rejects(api.login("other@example.invalid","secret"),/autorizada/);assert.equal(api.hasSession(),false);
});
test("usuário com MFA não acessa dados até validar segundo fator",async()=>{
 const {api,calls}=sandbox({mfa:true});
 const result=await api.login("cliente@example.invalid","secret");
 assert.equal(result.requiresMfa,true);
 assert.equal(calls.some(c=>c.url.includes("/rpc/")),false);
 await assert.rejects(api.rpc("mine"),/login/);
 await api.verify(factor,"123456");
 assert.equal(calls.at(-1).opts.headers.Authorization,"Bearer mock-mfa");
});
test("convite confirma vínculo e só autoriza definir senha, encerrando sessão",async()=>{
 const {api,calls}=sandbox();
 const result=await api.beginInvitation({access_token:"invite-token",refresh_token:"invite-refresh",expires_in:3600});
 assert.equal(result.email,"cliente@example.invalid");
 assert.ok(calls.some(c=>c.url.endsWith("/rpc/pintart_customer_activation")));
 assert.ok(!calls.some(c=>c.url.endsWith("/rpc/pintart_portal")));
 await assert.rejects(api.rpc("mine"),/login/);
 await assert.rejects(api.finishInvitation("short"),/12 a 128/);
 await api.finishInvitation("senha-de-teste-longa");
 assert.equal(calls.find(c=>c.opts.method==="PUT").url.endsWith("/auth/v1/user"),true);
 assert.equal(api.hasSession(),false);
});
test("recuperação usa somente destino da própria área da cliente",async()=>{
 const {api,calls}=sandbox();
 await api.recover("cliente@example.invalid");
 assert.match(calls.at(-1).url,/redirect_to=https%3A%2F%2Fpintart.example%2Fstudio%2Fcliente.html$/);
 assert.equal(calls.at(-1).opts.headers.Authorization,undefined);
});

test("alteração e consulta de Pix usam somente identificador do atendimento na RPC autenticada",async()=>{
 const {api,calls}=sandbox();await api.login("cliente@example.invalid","secret");
 await api.rpc("pix_details",{appointment_id:"appt-1"});assert.deepEqual(calls.at(-1).data.args,{appointment_id:"appt-1"});
 await api.rpc("change_request",{appointment_id:"appt-1",kind:"reschedule",date:"2099-01-02",time:"10:00"});
 assert.equal(calls.at(-1).opts.headers.Authorization,"Bearer mock-token");
 assert.equal(calls.at(-1).data.args.client_id,undefined);
 await api.logout();await assert.rejects(api.rpc("pix_details",{appointment_id:"appt-1"}),/login/);
});

test("lista de espera e cashback passam apenas argumentos do pedido e sessão autenticada",async()=>{
 const {api,calls}=sandbox();await api.login("cliente@example.invalid","secret");
 await api.rpc("wait_join",{service_id:"svc",date:"2099-01-02",period:"morning"});
 assert.deepEqual(calls.at(-1).data.args,{service_id:"svc",date:"2099-01-02",period:"morning"});
 await api.rpc("cashback_request",{appointment_id:"appt",amount:"10.00"});
 assert.deepEqual(calls.at(-1).data.args,{appointment_id:"appt",amount:"10.00"});
 assert.equal(calls.at(-1).opts.headers.Authorization,"Bearer mock-token");
 await api.logout();await assert.rejects(api.rpc("wait_accept",{id:"w"}),/login/);
});

test("convite sem identidade elegível não permite definir senha",async()=>{
 const {api}=sandbox({denied:true});
 await assert.rejects(api.beginInvitation({access_token:"invite-token",refresh_token:"invite-refresh",expires_in:3600}),/não autorizada/);
 await assert.rejects(api.finishInvitation("senha-de-teste-longa"),/Link inválido/);
});

test("CPF e nascimento criam somente sessão restrita ao portal",async()=>{
 const {api,calls}=sandbox();const result=await api.loginPhone("123.456.789-00","1997-02-03");
 assert.equal(result.name,"Cliente");
 assert.deepEqual(calls[0].data,{cpf:"12345678900",birth:"1997-02-03",pin:""});
 assert.equal(calls[1].data.token,"a".repeat(64));
 assert.equal(calls[1].opts.headers.Authorization,undefined);
 assert.ok(calls.every(c=>!c.url.includes("/auth/")));
 await api.rpc("mine");
 assert.equal(calls.at(-1).data.action,"mine");
 await api.logout();assert.equal(api.hasSession(),false);
 assert.equal(calls.at(-1).data.action,"logout");
 await assert.rejects(api.rpc("mine"),/login/);
});
test("falha de CPF/nascimento não lê dados",async()=>{
 const {api,calls}=sandbox({denied:true});
 await assert.rejects(api.loginPhone("12345678900","1997-02-04"),/Confira os dados e o código/);
 assert.equal(api.hasSession(),false);
 assert.equal(calls.length,1);
});
test("token expirado encerra sessão de CPF",async()=>{
 const {api}=sandbox();await api.loginPhone("12345678900","1997-02-03");
 await assert.rejects(api.rpc("expired"),/Sessão encerrada/);assert.equal(api.hasSession(),false);
});

test("link de recibo exige sessão de CPF e envia somente chave de compartilhamento e credencial",async()=>{
 const {api,calls}=sandbox(),key="b".repeat(64);
 await assert.rejects(api.sharedReceipt(key),/CPF/);
 await api.loginPhone("12345678900","1990-01-01");
 await assert.rejects(api.sharedReceipt("bad"),/inválido/);
 const receipt=await api.sharedReceipt(key);assert.equal(receipt.client_name,"Fixture");
 assert.equal(calls.at(-1).data.key,key);assert.equal(calls.at(-1).data.phone_session,"a".repeat(64));assert.equal(calls.at(-1).data.client_id,undefined);
});
test("abrir link de recibo renderiza login e remove a chave da barra de endereços",()=>{
 const clientSource=fs.readFileSync(path.join(__dirname,"../../client/public/studio/cliente.js"),"utf8");
 let cleared=null;
 const form={elements:{phone:{addEventListener(){}},birth:{}},onsubmit:null};
 const button={onclick:null},root={innerHTML:"",querySelector:q=>q==="form"?form:button};
 const ctx={document:{getElementById:()=>root},window:{PintartPortal:{},history:{replaceState:(a,b,c)=>{cleared=c}}},location:{hash:"#recibo="+"0".repeat(64),pathname:"/studio/cliente.html",search:""},URLSearchParams,Date,JSON,Error,Promise};
 vm.runInNewContext(clientSource,ctx);
 assert.match(root.innerHTML,/Entre para acessar seu recibo de pagamento/);
 assert.equal(cleared,"/studio/cliente.html");
});


test("login usa seletores explícitos de dia, mês e ano, preservando a ordem em qualquer idioma",async()=>{
 const clientSource=fs.readFileSync(path.join(__dirname,"../../client/public/studio/cliente.js"),"utf8");
 const form={elements:{cpf:{}},onsubmit:null,querySelectorAll:()=>[],querySelector:()=>null};
 const button={onclick:null},status={textContent:""},root={innerHTML:"",querySelector:q=>q==="form"?form:button};
 let values={cpf:"12345678900",pin:"",birth_day:"4",birth_month:"11",birth_year:"1997"},attempts=[];
 const ctx={document:{getElementById:id=>id==="customer-message"?status:root},window:{PintartPortal:{loginPhone:async(...args)=>{attempts.push(args);throw Error("fim do teste")}},history:{replaceState(){}}},location:{hash:"",pathname:"/studio/cliente.html",search:""},URLSearchParams,Date,JSON,Error,Promise,performance:{getEntriesByType:()=>[]},FormData:function(){this.get=k=>values[k]}};
 vm.runInNewContext(clientSource,ctx);
 assert.match(root.innerHTML,/name="birth_day"/);
 assert.match(root.innerHTML,/name="birth_month"/);
 assert.match(root.innerHTML,/name="birth_year"/);
 assert.match(root.innerHTML,/<option value="11">Novembro<\/option>/);
 const submit=async()=>{form.onsubmit({preventDefault(){}});await new Promise(resolve=>setImmediate(resolve))};
 await submit();assert.deepEqual(attempts,[["12345678900","1997-11-04",""]]);
 values.birth_day="31";values.birth_month="2";await submit();
 assert.equal(attempts.length,1);assert.match(status.textContent,/data de nascimento válida/);
 values.birth_day="29";values.birth_year="2000";await submit();
 assert.deepEqual(attempts.at(-1),["12345678900","2000-02-29",""]);
 values.birth_year="2001";await submit();assert.equal(attempts.length,2);
 values.birth_year="2099";await submit();assert.equal(attempts.length,2);
});

test("entrada da aluna confirma código no servidor com sessão do próprio cadastro",async()=>{
 const {api,calls}=sandbox();const result=await api.loginStudent("12345678900","1990-01-01"," pta-"+"a".repeat(20)+" ");
 assert.equal(result.name,"Cliente");assert.equal(api.hasSession(),true);
 const access=calls.find(c=>c.url.endsWith("/rpc/pintart_academy"));
 assert.deepEqual(access.data,{token:"a".repeat(64),action:"student_access",args:{code:"PTA-"+"A".repeat(20)}});
 await api.logout();assert.equal(api.hasSession(),false);
});
test("código incompatível, identidade errada ou sessão expirada não deixam sessão da aluna aberta",async()=>{
 for(const options of [{},{denied:true},{studentExpired:true}]){
  const {api,calls}=sandbox(options);
  await assert.rejects(api.loginStudent("12345678900","1990-01-01","PTA-"+"B".repeat(20)),/Confira o código, o CPF e a data de nascimento/);
  assert.equal(api.hasSession(),false);
  if(!options.denied&&!options.studentExpired)assert.equal(calls.at(-1).data.action,"logout");
  await assert.rejects(api.academy("list"),/Entre com seu CPF/);
 }
});

test("primeiro acesso da aluna revela solicitação de código sem autenticar antes da confirmação",async()=>{
 const {api,calls}=sandbox({firstAccessWaiting:true});
 await assert.rejects(api.loginStudent("12345678900","1990-01-01","PTA-"+"A".repeat(20)),/Se os dados estiverem corretos/);
 assert.equal(api.hasSession(),false);assert.ok(!calls.some(x=>x.url.endsWith("/rpc/pintart_academy")));
 await api.loginStudent("12345678900","1990-01-01","PTA-"+"A".repeat(20),"123456");
 assert.equal(api.hasSession(),true);assert.equal(calls.find(c=>c.data?.pin==="123456").data.cpf,"12345678900");
});
