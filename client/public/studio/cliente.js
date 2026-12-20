"use strict";
(() => {
 const root=document.getElementById("customer-app");
 const api=window.PintartPortal;
 const e=v=>String(v??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
 const money=v=>Number(v).toLocaleString("pt-BR",{style:"currency",currency:"BRL"});
 const date=v=>String(v).split("-").reverse().join("/");
 let catalog=null, quote=null, busy=false, factors=[];
 const fragment=new URLSearchParams(location.hash.slice(1));
 const inviteType=fragment.get("type");
 const inviteTokens=["invite","recovery"].includes(inviteType)&&fragment.has("access_token")&&fragment.has("refresh_token")?
   {access_token:fragment.get("access_token"),refresh_token:fragment.get("refresh_token"),expires_at:Number(fragment.get("expires_at")),expires_in:Number(fragment.get("expires_in"))}:null;
 if(location.hash)history.replaceState(null,"",location.pathname+location.search);
 const msg=s=>{if(catalog&&!api.hasSession()){loginPage(s);return}const m=document.getElementById("customer-message");if(m)m.textContent=s};
 function lock(form,fn){
   if(busy)return;
   busy=true;form.querySelectorAll("button, input, select").forEach(x=>x.disabled=true);
   Promise.resolve().then(fn).catch(err=>msg(err.message)).finally(()=>{
     busy=false;form.querySelectorAll("button, input, select").forEach(x=>x.disabled=false);
   });
 }
 function loginPage(message=""){
   catalog=null;quote=null;factors=[];
   root.innerHTML='<div class="auth-wrap"><section class="auth-card"><div class="wordmark">PINTART</div><h1>Área da cliente</h1><p class="muted">Acesso reservado às clientes convidadas pelo estúdio.</p><form id="customer-login"><div class="field"><label for="email">E-mail cadastrado</label><input type="email" id="email" name="email" autocomplete="username" required></div><div class="field"><label for="password">Senha</label><input type="password" id="password" name="password" autocomplete="current-password" required></div><div id="customer-message" role="status" class="auth-message">'+e(message)+'</div><button class="btn primary" type="submit">Entrar</button><button class="btn" type="button" id="recover">Esqueci minha senha</button></form><p class="small muted">Ainda não tem acesso? Solicite seu convite ao estúdio.</p></section></div>';
   const form=root.querySelector("form");
   root.querySelector("#recover").onclick=()=>{const email=form.elements.email;if(!email.reportValidity())return;const value=email.value;lock(form,async()=>{try{await api.recover(value)}catch{}msg("Se a conta puder receber mensagens, será enviado um link. Caso não receba, contate o estúdio.")})};
   form.onsubmit=ev=>{ev.preventDefault();const f=new FormData(form);lock(form,async()=>{
     const res=await api.login(f.get("email"),f.get("password"));
     if(res.requiresMfa){factors=res.factors;mfaPage()}else{catalog=res.catalog;await showPage()}
   })};
 }
 function mfaPage(){
   root.innerHTML='<div class="auth-wrap"><section class="auth-card"><div class="wordmark">PINTART</div><h1>Confirme seu acesso</h1><form><div class="field"><label for="factor">Autenticador</label><select id="factor" name="factor">'+factors.map(f=>'<option value="'+e(f.id)+'">'+e(f.name)+'</option>').join("")+'</select></div><div class="field"><label for="code">Código de seis dígitos</label><input id="code" name="code" inputmode="numeric" autocomplete="one-time-code" pattern="[0-9]{6}" maxlength="6" required></div><div id="customer-message" role="status"></div><button class="btn primary" type="submit">Verificar</button><button class="btn" type="button" id="back">Voltar</button></form></section></div>';
   const form=root.querySelector("form");
   form.onsubmit=ev=>{ev.preventDefault();const f=new FormData(form);lock(form,async()=>{catalog=await api.verify(f.get("factor"),f.get("code"));await showPage()})};
   root.querySelector("#back").onclick=async()=>{await api.logout();loginPage()};
 }
 function record(r,request=false){
   return '<article class="customer-record"><div><strong>'+e(r.service)+'</strong><p class="muted">'+e(date(r.date))+' · '+e(r.time)+' · '+e(money(r.price))+'</p><span class="status '+(r.status==="Confirmado"||r.status==="Aprovado"?"green":r.status==="Solicitado"?"amber":"")+'">'+e(r.status)+'</span></div>'+(request&&r.status==="Solicitado"?'<button class="btn smallbtn" data-cancel="'+e(r.id)+'">Cancelar solicitação</button>':'')+'</article>';
 }
 async function history(){
   const data=await api.rpc("mine");
   const panel=document.getElementById("customer-history");if(!panel)return;
   panel.innerHTML='<h2>Meus atendimentos</h2><p class="muted">Saldo de cashback: <strong>'+e(money(data.cashback))+'</strong></p><div class="customer-list">'+(data.appointments.length?data.appointments.map(r=>record(r)).join(""):'<p class="muted">Nenhum atendimento registrado.</p>')+'</div><h2 style="margin-top:24px">Minhas solicitações</h2><div class="customer-list">'+(data.requests.length?data.requests.map(r=>record(r,true)).join(""):'<p class="muted">Nenhuma solicitação registrada.</p>')+'</div>';
   panel.querySelectorAll("[data-cancel]").forEach(b=>b.onclick=async()=>{if(busy||!confirm("Cancelar somente esta solicitação pendente?"))return;busy=true;b.disabled=true;try{await api.rpc("cancel",{id:b.dataset.cancel});await history();msg("Solicitação cancelada.")}catch(err){msg(err.message)}finally{busy=false;b.disabled=false}});
 }
 async function showPage(){
   quote=null;
   root.innerHTML='<div class="portal"><header class="portalheader"><span class="wordmark">PINTART</span><button class="btn" id="customer-logout">Sair</button></header><section class="customer-hero"><h1>Olá, '+e(catalog.name)+'!</h1><p>Escolha seu cuidado e acompanhe suas visitas ao estúdio.</p></section><div id="customer-message" role="status"></div><div class="customer-grid"><section class="card panel"><h2>Solicitar um horário</h2>'+(catalog.open&&catalog.services.length?'<form id="customer-booking"><div class="field"><label for="service">Procedimento</label><select id="service" name="service" required><option value="">Selecione</option>'+catalog.services.map(s=>'<option value="'+e(s.id)+'">'+e(s.name)+' · a partir de '+e(money(s.price))+'</option>').join("")+'</select></div><div class="field"><label for="date">Data desejada</label><input type="date" name="date" id="date" min="'+e(catalog.today)+'" required></div><button class="btn" type="submit">Consultar horários</button></form><div id="customer-slots"></div><p class="small muted" style="margin-top:14px">O horário só estará reservado após a confirmação da profissional. Nenhum pagamento é solicitado nesta etapa.</p>':'<div class="callout">'+(catalog.open?'O catálogo ainda não possui serviços ativos.':'A agenda online está fechada no momento.')+'</div>')+'</section><section class="card panel" id="customer-history"><p class="muted">Carregando seus registros…</p></section></div></div>';
   const logout=root.querySelector("#customer-logout");
   logout.onclick=async()=>{if(busy)return;busy=true;try{await api.logout();loginPage()}finally{busy=false}};
   const f=root.querySelector("#customer-booking");
   if(f){
     f.onchange=()=>{quote=null;root.querySelector("#customer-slots").innerHTML=""};
     f.onsubmit=ev=>{ev.preventDefault();const v=new FormData(f);lock(f,async()=>{
       quote=null;root.querySelector("#customer-slots").innerHTML="";
       const args={service_id:v.get("service"),date:v.get("date")};
       const q=await api.rpc("slots",args);quote={...args,price:q.price,duration:q.duration};
       const slots=root.querySelector("#customer-slots");
       slots.innerHTML='<p style="margin-top:14px"><strong>'+e(money(q.price))+'</strong> · '+e(q.duration)+' min</p>'+(q.slots.length?'<form id="customer-request"><fieldset><legend>Horários disponíveis</legend><div class="slot-options">'+q.slots.map(t=>'<label><input type="radio" name="time" value="'+e(t)+'" required>'+e(t)+'</label>').join("")+'</div></fieldset><button class="btn primary" type="submit">Solicitar este horário</button></form>':'<p class="muted">Nenhum horário disponível para esta data.</p>');
       const request=root.querySelector("#customer-request");
       if(request)request.onsubmit=ev=>{ev.preventDefault();if(!quote)return;const args={...quote,time:new FormData(request).get("time")};lock(request,async()=>{
         await api.rpc("request",args);quote=null;slots.innerHTML="";msg("Solicitação enviada. Aguarde a confirmação do estúdio.");await history();
       })};
       msg("");
     })};
   }
   try{await history()}catch(err){msg(err.message)}
 }
 async function invitePage(tokens){
   root.innerHTML='<div class="auth-wrap"><section class="auth-card"><p>Validando o link de acesso…</p></section></div>';
   try{
     const user=await api.beginInvitation(tokens);
     root.innerHTML='<div class="auth-wrap"><section class="auth-card"><div class="wordmark">PINTART</div><h1>Defina sua senha</h1><p class="muted">Confirme que este é o seu e-mail: <strong>'+e(user.email)+'</strong>. Se não for, volte e solicite um novo link.</p><form><div class="field"><label for="new-password">Nova senha (mín. 12 caracteres)</label><input id="new-password" name="password" type="password" autocomplete="new-password" minlength="12" maxlength="128" required></div><div class="field"><label for="repeat-password">Repita a senha</label><input id="repeat-password" name="repeat" type="password" autocomplete="new-password" minlength="12" maxlength="128" required></div><div id="customer-message" role="status"></div><button class="btn primary" type="submit">Salvar senha</button><button class="btn" type="button" id="invite-cancel">Cancelar</button></form></section></div>';
     const form=root.querySelector("form");
     form.onsubmit=ev=>{ev.preventDefault();const f=new FormData(form);lock(form,async()=>{if(f.get("password")!==f.get("repeat"))throw Error("As senhas não coincidem.");await api.finishInvitation(f.get("password"));loginPage("Senha definida. Entre com seu e-mail e nova senha.")})};
     root.querySelector("#invite-cancel").onclick=async()=>{await api.logout();loginPage()};
   }catch(err){loginPage(err.message)}
 }
 if(inviteTokens)invitePage(inviteTokens);else loginPage(fragment.has("error")?"Link inválido ou expirado. Solicite outro ao estúdio.":"");
})();
