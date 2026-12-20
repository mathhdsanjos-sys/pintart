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
   root.innerHTML='<div class="auth-wrap"><section class="auth-card"><div class="wordmark brand-signature">Pintart</div><h1>Área da cliente</h1><p class="muted">Acesso reservado às clientes convidadas pelo estúdio.</p><form id="customer-login"><div class="field"><label for="email">E-mail cadastrado</label><input type="email" id="email" name="email" autocomplete="username" required></div><div class="field"><label for="password">Senha</label><input type="password" id="password" name="password" autocomplete="current-password" required></div><div id="customer-message" role="status" class="auth-message">'+e(message)+'</div><button class="btn primary" type="submit">Entrar</button><button class="btn" type="button" id="recover">Esqueci minha senha</button></form><p class="small muted">Ainda não tem acesso? Solicite o convite e a liberação do cadastro ao estúdio. Confirmar o e-mail não libera automaticamente o acesso.</p></section></div>';
   const form=root.querySelector("form");
   root.querySelector("#recover").onclick=()=>{const email=form.elements.email;if(!email.reportValidity())return;const value=email.value;lock(form,async()=>{try{await api.recover(value)}catch{}msg("Se a conta puder receber mensagens, será enviado um link. Caso não receba, contate o estúdio.")})};
   form.onsubmit=ev=>{ev.preventDefault();const f=new FormData(form);lock(form,async()=>{
     const res=await api.login(f.get("email"),f.get("password"));
     if(res.requiresMfa){factors=res.factors;mfaPage()}else{catalog=res.catalog;await showPage()}
   })};
 }
 function mfaPage(){
   root.innerHTML='<div class="auth-wrap"><section class="auth-card"><div class="wordmark brand-signature">Pintart</div><h1>Confirme seu acesso</h1><form><div class="field"><label for="factor">Autenticador</label><select id="factor" name="factor">'+factors.map(f=>'<option value="'+e(f.id)+'">'+e(f.name)+'</option>').join("")+'</select></div><div class="field"><label for="code">Código de seis dígitos</label><input id="code" name="code" inputmode="numeric" autocomplete="one-time-code" pattern="[0-9]{6}" maxlength="6" required></div><div id="customer-message" role="status"></div><button class="btn primary" type="submit">Verificar</button><button class="btn" type="button" id="back">Voltar</button></form></section></div>';
   const form=root.querySelector("form");
   form.onsubmit=ev=>{ev.preventDefault();const f=new FormData(form);lock(form,async()=>{catalog=await api.verify(f.get("factor"),f.get("code"));await showPage()})};
   root.querySelector("#back").onclick=async()=>{await api.logout();loginPage()};
 }
 const kindLabel=kind=>kind==="cancel"?"Cancelamento":kind==="reschedule"?"Reagendamento":"Reserva";
 function record(r,request=false){
   const active=["Pendente","Confirmado"].includes(r.status);
   const paid=Number(r.signal_received||0),required=Number(r.signal_required||0),discount=Number(r.cashback_discount||0);
   const payment=!request&&active&&(required>0||paid>0)?
     '<p class="small muted">'+(required>0?'Sinal exigido: '+e(money(required))+' · ':'')+'Recebimento conferido: '+e(money(paid))+(required>paid?' · Aguardando conferência do estúdio':'')+'</p>':'';
   const redemption=!request&&discount>0?'<p class="small muted">Desconto de cashback: '+e(money(discount))+(active?' · Saldo a pagar: '+e(money(Math.max(0,Number(r.price)-discount-paid))):'')+'</p>':'';
   const controls=request&&r.status==="Solicitado"?'<button class="btn smallbtn" data-cancel="'+e(r.id)+'">Cancelar solicitação</button>':!request?
      '<div class="actions">'+(Number(r.cashback_max||0)>0?'<button class="btn smallbtn" data-cashback="'+e(r.id)+'">Usar cashback</button>':'')+(r.can_pix?'<button class="btn smallbtn" data-pay="'+e(r.id)+'">Pix do sinal</button>':'')+(r.can_change?'<button class="btn smallbtn" data-reschedule="'+e(r.id)+'">Reagendar</button><button class="btn smallbtn" data-ask-cancel="'+e(r.id)+'">Solicitar cancelamento</button>':'')+'</div>':'';
   return '<article class="customer-record customer-record-expanded"><div><strong>'+e(r.service)+'</strong><p class="muted">'+e(date(r.date))+' · '+e(r.time)+' · '+e(money(r.price))+'</p><span class="status '+(r.status==="Confirmado"||r.status==="Aprovado"?"green":r.status==="Solicitado"||r.status==="Pendente"?"amber":"")+'">'+e(r.status)+'</span>'+payment+redemption+'</div>'+controls+(!request?'<div data-detail="'+e(r.id)+'" class="customer-detail"></div>':'')+'</article>';
 }
 const waitPeriod=p=>({morning:"Manhã",afternoon:"Tarde",any:"Qualquer horário"}[p]||p);
 function waitRecord(r){
   const active=["Aguardando","Ofertada"].includes(r.status);
   const offered=r.status==="Ofertada";
   return '<article class="customer-record"><div><strong>'+e(r.service)+'</strong><p class="muted">'+e(date(r.date))+' · '+e(waitPeriod(r.period))+'</p><span class="status">'+e(r.status)+'</span>'+(offered?'<p><strong>Vaga às '+e(r.offer_time)+' · '+e(money(r.offer_price))+'</strong></p><p class="small muted">Responda até '+e(new Date(r.expires_at).toLocaleString("pt-BR",{timeZone:"America/Sao_Paulo"}))+' (Brasília). O estúdio ainda precisa aprovar.</p>':'')+'</div><div class="actions">'+(offered?'<button class="btn primary smallbtn" data-wait-accept="'+e(r.id)+'">Aceitar oferta</button>':'')+(active?'<button class="btn smallbtn" data-wait-withdraw="'+e(r.id)+'">Retirar inscrição</button>':'')+'</div></article>';
 }
 function cashbackRecord(r){
   return '<article class="customer-record"><div><strong>'+e(r.service)+'</strong><p class="muted">'+e(date(r.date))+' · '+e(money(r.amount))+'</p><span class="status">'+e(r.status)+'</span></div>'+(r.status==="Solicitado"?'<button class="btn smallbtn" data-cashback-withdraw="'+e(r.id)+'">Retirar pedido</button>':'')+'</article>';
 }
 function changeRecord(r){
   return '<article class="customer-record"><div><strong>'+e(kindLabel(r.kind))+' · '+e(r.service)+'</strong><p class="muted">'+e(date(r.old_date))+' às '+e(r.old_time)+(r.kind==="reschedule"?' → '+e(date(r.date))+' às '+e(r.time):'')+'</p><span class="status">'+e(r.status)+'</span></div>'+(r.status==="Solicitado"?'<button class="btn smallbtn" data-withdraw="'+e(r.id)+'">Retirar pedido</button>':'')+'</article>';
 }
 function details(panel,id){
   const target=Array.from(panel.querySelectorAll("[data-detail]")).find(x=>x.dataset.detail===id);
   panel.querySelectorAll("[data-detail]").forEach(x=>x.innerHTML="");
   return target;
 }
 async function history(){
   const data=await api.rpc("mine");
   const panel=document.getElementById("customer-history");if(!panel)return;
   panel.innerHTML='<div class="actions" style="justify-content:space-between;align-items:center"><h2>Meus atendimentos</h2><button class="btn smallbtn" type="button" data-refresh-history>Atualizar</button></div><p class="muted">Saldo de cashback: <strong>'+e(money(data.cashback))+'</strong></p><div class="customer-list">'+(data.appointments.length?data.appointments.map(r=>record(r)).join(""):'<p class="muted">Nenhum atendimento registrado.</p>')+'</div><h2 style="margin-top:24px">Minhas solicitações</h2><div class="customer-list">'+(data.requests.length?data.requests.map(r=>record(r,true)).join(""):'<p class="muted">Nenhuma solicitação registrada.</p>')+'</div><h2 style="margin-top:24px">Alterações solicitadas</h2><div class="customer-list">'+((data.changes||[]).length?data.changes.map(changeRecord).join(""):'<p class="muted">Nenhuma alteração registrada.</p>')+'</div><h2 style="margin-top:24px">Minha lista de espera</h2><div class="customer-list">'+((data.waitlist||[]).length?data.waitlist.map(waitRecord).join(""):'<p class="muted">Nenhuma inscrição.</p>')+'</div><h2 style="margin-top:24px">Meus resgates de cashback</h2><div class="customer-list">'+((data.cashback_requests||[]).length?data.cashback_requests.map(cashbackRecord).join(""):'<p class="muted">Nenhum resgate solicitado.</p>')+'</div>';
   const action=(button,fn)=>async()=>{if(busy)return;busy=true;button.disabled=true;try{await fn()}catch(err){msg(err.message)}finally{busy=false;button.disabled=false}};
   const refresh=panel.querySelector("[data-refresh-history]");refresh.onclick=action(refresh,async()=>{await history();msg("Registros atualizados.")});
   panel.querySelectorAll("[data-cancel]").forEach(b=>b.onclick=action(b,async()=>{if(!confirm("Cancelar somente esta solicitação pendente?"))return;await api.rpc("cancel",{id:b.dataset.cancel});await history();msg("Solicitação cancelada.")}));
   panel.querySelectorAll("[data-withdraw]").forEach(b=>b.onclick=action(b,async()=>{if(!confirm("Retirar o pedido de alteração?"))return;await api.rpc("withdraw_change",{id:b.dataset.withdraw});await history();msg("Pedido retirado. O atendimento original não foi alterado.")}));
   panel.querySelectorAll("[data-ask-cancel]").forEach(b=>b.onclick=action(b,async()=>{if(!confirm("Solicitar o cancelamento? O horário permanece reservado até a aprovação do estúdio. Caso haja sinal pago, o estúdio verificará a devolução."))return;await api.rpc("change_request",{appointment_id:b.dataset.askCancel,kind:"cancel"});await history();msg("Pedido enviado. Aguarde a confirmação do estúdio.")}));
   panel.querySelectorAll("[data-wait-accept]").forEach(b=>b.onclick=action(b,async()=>{if(!confirm("Aceitar esta oferta e enviar um pedido para aprovação?"))return;await api.rpc("wait_accept",{id:b.dataset.waitAccept});await history();msg("Oferta aceita. Aguarde a aprovação da reserva.")}));
   panel.querySelectorAll("[data-wait-withdraw]").forEach(b=>b.onclick=action(b,async()=>{if(!confirm("Retirar esta inscrição?"))return;await api.rpc("wait_withdraw",{id:b.dataset.waitWithdraw});await history();msg("Inscrição retirada.")}));
   panel.querySelectorAll("[data-cashback-withdraw]").forEach(b=>b.onclick=action(b,async()=>{if(!confirm("Retirar o resgate solicitado?"))return;await api.rpc("cashback_withdraw",{id:b.dataset.cashbackWithdraw});await history();msg("Resgate retirado.")}));
   panel.querySelectorAll("[data-cashback]").forEach(b=>b.onclick=()=>{
     if(busy)return;
     const r=data.appointments.find(x=>x.id===b.dataset.cashback),target=details(panel,b.dataset.cashback);
     if(!r||!target)return;
     target.innerHTML='<form><div class="field"><label>Valor do desconto (R$)<input name="amount" type="number" min=".01" max="'+e(r.cashback_max)+'" step=".01" value="'+e(r.cashback_max)+'" required></label></div><p class="small muted">O saldo será abatido após aprovação. Cashback é desconto de serviço, não saque em dinheiro. Se cancelar o atendimento, o desconto volta ao saldo.</p><button class="btn primary smallbtn" type="submit">Solicitar resgate</button></form>';
     const f=target.querySelector("form");f.onsubmit=ev=>{ev.preventDefault();const amount=new FormData(f).get("amount");lock(f,async()=>{await api.rpc("cashback_request",{appointment_id:r.id,amount});await history();msg("Resgate solicitado. Aguarde aprovação antes de pagar.")})};
   });
   panel.querySelectorAll("[data-pay]").forEach(b=>b.onclick=action(b,async()=>{
     const target=details(panel,b.dataset.pay);if(!target)return;
     const result=await api.rpc("pix_details",{appointment_id:b.dataset.pay});
     const code=StudioPix.build({...result,txid:StudioPix.txid(b.dataset.pay,"signal")});
     const qr=qrcode(0,"M");qr.addData(code);qr.make();
     target.innerHTML='<div class="callout info"><strong>Sinal: '+e(money(result.amount))+'</strong><p>Confira o recebedor '+e(result.name)+' e o valor no aplicativo bancário. O código não confirma o pagamento. Depois de pagar, aguarde a conferência da profissional. Não reutilize códigos antigos.</p><img class="pix-qr" alt="QR Code Pix para o sinal" src="'+e(qr.createDataURL(5,20))+'"><label>Pix copia e cola<textarea rows="4" readonly>'+e(code)+'</textarea></label><button type="button" class="btn smallbtn" data-copy>Copiar código</button><p class="small muted">Se já pagou, não pague novamente. Consulte o estúdio.</p></div>';
     target.querySelector("[data-copy]").onclick=async()=>{const field=target.querySelector("textarea");try{await navigator.clipboard.writeText(field.value);msg("Código copiado.")}catch{field.focus();field.select();msg("Selecione e copie o código.")}};
   }));
   panel.querySelectorAll("[data-reschedule]").forEach(b=>b.onclick=()=>{
     if(busy)return;
     const target=details(panel,b.dataset.reschedule);if(!target)return;
     const aid=b.dataset.reschedule;
     target.innerHTML='<form><div class="field"><label>Nova data<input type="date" name="date" min="'+e(catalog.today)+'" required></label></div><button class="btn smallbtn" type="submit">Consultar novos horários</button></form><div data-slots></div><p class="small muted">O horário original permanece ativo até a aprovação. O valor e a duração devem permanecer iguais.</p>';
     const f=target.querySelector("form"),slots=target.querySelector("[data-slots]");
     f.onchange=()=>{slots.innerHTML=""};
     f.onsubmit=ev=>{ev.preventDefault();const d=new FormData(f).get("date");lock(f,async()=>{
       slots.innerHTML="";const q=await api.rpc("change_slots",{appointment_id:aid,date:d});
       slots.innerHTML=q.slots.length?'<form><fieldset><legend>Novos horários</legend><div class="slot-options">'+q.slots.map(t=>'<label><input type="radio" name="time" value="'+e(t)+'" required>'+e(t)+'</label>').join("")+'</div></fieldset><button class="btn primary smallbtn" type="submit">Solicitar reagendamento</button></form>':'<p class="muted">Nenhuma vaga compatível.</p>';
       const change=slots.querySelector("form");if(change)change.onsubmit=event=>{event.preventDefault();const time=new FormData(change).get("time");lock(change,async()=>{
         await api.rpc("change_request",{appointment_id:aid,kind:"reschedule",date:d,time});await history();msg("Reagendamento solicitado. Aguarde a aprovação do estúdio.");
       })};
     })};
   });
 }
 async function showPage(){
   quote=null;
   root.innerHTML='<div class="portal"><header class="portalheader"><span class="wordmark brand-signature">Pintart</span><button class="btn" id="customer-logout">Sair</button></header><section class="customer-hero"><h1>Olá, '+e(catalog.name)+'!</h1><p>Escolha seu cuidado e acompanhe suas visitas ao estúdio.</p></section><div id="customer-message" role="status"></div><div class="customer-grid"><section class="card panel"><h2>Solicitar um horário</h2>'+(catalog.priority_enabled?'<p class="muted small">'+(catalog.recurring?'Você tem acesso preferencial aos novos horários.':'As vagas são abertas quando a meta de recorrentes é atingida ou até '+e(catalog.release_days)+' dias antes da data.'+(catalog.wait_open?' Você pode entrar na lista de espera.':''))+'</p>':'')+''+(catalog.open&&catalog.services.length?'<form id="customer-booking"><div class="field"><label for="service">Procedimento</label><select id="service" name="service" required><option value="">Selecione</option>'+catalog.services.map(s=>'<option value="'+e(s.id)+'">'+e(s.name)+' · a partir de '+e(money(s.price))+'</option>').join("")+'</select></div><div class="field"><label for="date">Data desejada</label><input type="date" name="date" id="date" min="'+e(catalog.today)+'" required></div><button class="btn" type="submit">Consultar horários</button>'+(catalog.wait_open?'<div class="field" style="margin-top:18px"><label for="wait-period">Período da lista de espera</label><select id="wait-period" name="period"><option value="any">Qualquer horário</option><option value="morning">Manhã</option><option value="afternoon">Tarde</option></select></div><button class="btn smallbtn" type="button" id="wait-join">Entrar na lista de espera</button><p class="small muted">As ofertas aparecem nos seus registros. Acompanhe pelo botão Atualizar.</p>':'')+'</form><div id="customer-slots"></div><p class="small muted" style="margin-top:14px">O pedido não reserva horário. Após a aprovação, acompanhe o atendimento; se houver sinal exigido, a confirmação depende da conferência do crédito.</p>':'<div class="callout">'+(catalog.open?'O catálogo ainda não possui serviços ativos.':'A agenda online está fechada no momento.')+'</div>')+'</section><section class="card panel" id="customer-history"><p class="muted">Carregando seus registros…</p></section></div></div>';
   const logout=root.querySelector("#customer-logout");
   logout.onclick=async()=>{if(busy)return;busy=true;try{await api.logout();loginPage()}finally{busy=false}};
   const f=root.querySelector("#customer-booking");
   if(f){
     const join=root.querySelector("#wait-join");
     if(join)join.onclick=()=>{if(!f.reportValidity())return;const data=new FormData(f);lock(f,async()=>{const res=await api.rpc("wait_join",{service_id:data.get("service"),date:data.get("date"),period:data.get("period")});await history();msg(res.status==="Ofertada"?"Há uma oferta disponível na sua lista de espera.":"Inscrição registrada. Acompanhe as ofertas nos seus registros.")})};
     f.onchange=()=>{quote=null;root.querySelector("#customer-slots").innerHTML=""};
     f.onsubmit=ev=>{ev.preventDefault();const v=new FormData(f);lock(f,async()=>{
       quote=null;root.querySelector("#customer-slots").innerHTML="";
       const args={service_id:v.get("service"),date:v.get("date")};
       const q=await api.rpc("slots",args);quote={...args,price:q.price,duration:q.duration};
       const slots=root.querySelector("#customer-slots");
       slots.innerHTML='<p style="margin-top:14px"><strong>'+e(money(q.price))+'</strong> · '+e(q.duration)+' min</p>'+(q.slots.length?'<form id="customer-request"><fieldset><legend>Horários disponíveis</legend><div class="slot-options">'+q.slots.map(t=>'<label><input type="radio" name="time" value="'+e(t)+'" required>'+e(t)+'</label>').join("")+'</div></fieldset><button class="btn primary" type="submit">Solicitar este horário</button></form>':q.priority_limited?'<div class="callout">Esta data está na janela de preferência. A liberação geral está prevista para '+e(String(q.release_date).split('-').reverse().join('/'))+' ou antes, se a meta for atingida.'+(catalog.wait_open?' Você já pode entrar na lista de espera.':' Consulte outra data.')+'</div>':'<p class="muted">Nenhum horário disponível para esta data.</p>');
       const request=root.querySelector("#customer-request");
       if(request)request.onsubmit=ev=>{ev.preventDefault();if(!quote)return;const args={...quote,time:new FormData(request).get("time")};lock(request,async()=>{
         await api.rpc("request",args);quote=null;slots.innerHTML="";msg("Solicitação enviada. Aguarde a análise do estúdio.");await history();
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
     root.innerHTML='<div class="auth-wrap"><section class="auth-card"><div class="wordmark brand-signature">Pintart</div><h1>Defina sua senha</h1><p class="muted">Confirme que este é o seu e-mail: <strong>'+e(user.email)+'</strong>. Se não for, volte e solicite um novo link.</p><form><div class="field"><label for="new-password">Nova senha (mín. 12 caracteres)</label><input id="new-password" name="password" type="password" autocomplete="new-password" minlength="12" maxlength="128" required></div><div class="field"><label for="repeat-password">Repita a senha</label><input id="repeat-password" name="repeat" type="password" autocomplete="new-password" minlength="12" maxlength="128" required></div><div id="customer-message" role="status"></div><button class="btn primary" type="submit">Salvar senha</button><button class="btn" type="button" id="invite-cancel">Cancelar</button></form></section></div>';
     const form=root.querySelector("form");
     form.onsubmit=ev=>{ev.preventDefault();const f=new FormData(form);lock(form,async()=>{if(f.get("password")!==f.get("repeat"))throw Error("As senhas não coincidem.");await api.finishInvitation(f.get("password"));loginPage("Senha definida. Entre com seu e-mail e nova senha.")})};
     root.querySelector("#invite-cancel").onclick=async()=>{await api.logout();loginPage()};
   }catch(err){loginPage(err.message)}
 }
 if(inviteTokens)invitePage(inviteTokens);else loginPage(fragment.has("error")?"Link inválido ou expirado. Solicite outro ao estúdio.":"");
})();
