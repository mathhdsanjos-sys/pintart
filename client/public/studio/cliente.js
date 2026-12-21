"use strict";
(() => {
 const root=document.getElementById("customer-app");
 const api=window.PintartPortal;
 const e=v=>String(v??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
 const money=v=>Number(v).toLocaleString("pt-BR",{style:"currency",currency:"BRL"});
 const date=v=>String(v).split("-").reverse().join("/");
 let catalog=null, quote=null, busy=false, factors=[];
 const fragment=new URLSearchParams(location.hash.slice(1));
 let receiptKey=/^[a-f0-9]{64}$/.test(fragment.get("recibo")||"")?fragment.get("recibo"):null;
 const inviteType=fragment.get("type");
 const inviteTokens=["invite","recovery"].includes(inviteType)&&fragment.has("access_token")&&fragment.has("refresh_token")?
   {access_token:fragment.get("access_token"),refresh_token:fragment.get("refresh_token"),expires_at:Number(fragment.get("expires_at")),expires_in:Number(fragment.get("expires_in"))}:null;
 if(location.hash)window.history.replaceState(null,"",location.pathname+location.search);
 const msg=s=>{if(catalog&&!api.hasSession()){loginPage(s);return}const m=document.getElementById("customer-message");if(m)m.textContent=s};
 function lock(form,fn){
   if(busy)return;
   busy=true;form.querySelectorAll("button, input, select").forEach(x=>x.disabled=true);
   Promise.resolve().then(fn).catch(err=>msg(err.message)).finally(()=>{
     busy=false;form.querySelectorAll("button, input, select").forEach(x=>x.disabled=false);
   });
 }
 function phoneField(){return '<div class="field"><label for="phone">WhatsApp com código do país e DDD</label><input type="tel" id="phone" name="phone" autocomplete="tel" inputmode="tel" value="+55" placeholder="+55 (47) 99999-9999" maxlength="30" required><small class="muted">Brasil: +55 · informe o DDD da sua região e o número.</small></div>'}
 function phoneInput(form){form.elements.phone?.addEventListener("blur",()=>{try{form.elements.phone.value=window.PintartPhone.normalize(form.elements.phone.value,true)}catch{}})}
 function loginPage(message=""){
   catalog=null;quote=null;factors=[];
   root.innerHTML='<div class="auth-wrap"><section class="auth-card"><img class="official-login-logo" src="./logo-pintart.webp" alt="Pintart Esmalteria"><h1>Área da cliente</h1><p class="muted">'+(receiptKey?'<strong>Entre para acessar seu recibo de pagamento.</strong>':'Entre com o telefone e a data de nascimento cadastrados no estúdio.')+'</p><form id="customer-login">'+phoneField()+'<div class="field"><label for="birth">Data de nascimento</label><input type="date" id="birth" name="birth" autocomplete="bday" min="1900-01-01" required></div><div id="customer-message" role="status" class="auth-message">'+e(message)+'</div><button class="btn primary" type="submit">Entrar</button></form><div class="auth-register"><p class="small muted">Ainda não tem cadastro? Crie seu perfil sem precisar agendar.</p><button class="btn" id="create-profile" type="button">Criar meu perfil</button></div></section></div>';
   const form=root.querySelector("form");phoneInput(form);root.querySelector("#create-profile").onclick=()=>registrationPage();
   form.elements.birth.max=new Date().toLocaleDateString("sv-SE",{timeZone:"America/Sao_Paulo"});
   form.onsubmit=ev=>{ev.preventDefault();const f=new FormData(form);lock(form,async()=>{
     catalog=await api.loginPhone(f.get("phone"),f.get("birth"));await showPage()
   })};
 }

 function registrationPage(){
  catalog=null;quote=null;factors=[];
  root.innerHTML='<div class="auth-wrap"><section class="auth-card"><img class="official-login-logo" src="./logo-pintart.webp" alt="Pintart Esmalteria"><h1>Crie seu perfil</h1><p class="muted">Cadastre-se mesmo sem agendar um atendimento. Você entrará com o telefone e a data de nascimento.</p><form id="customer-registration"><div class="field"><label for="signup-name">Nome completo</label><input id="signup-name" name="name" type="text" autocomplete="name" maxlength="120" minlength="3" required></div>'+phoneField()+'<div class="field"><label for="signup-birth">Data de nascimento</label><input type="date" id="signup-birth" name="birth" autocomplete="bday" min="1900-01-01" required></div><div class="field"><label for="signup-email">E-mail (opcional)</label><input id="signup-email" name="email" type="email" autocomplete="email" maxlength="254"></div><label class="customer-consent"><input type="checkbox" name="accept" required><span>Confirmo que os dados são meus e autorizo seu uso pelo estúdio para manter meu cadastro e os atendimentos.</span></label><div id="customer-message" role="status" class="auth-message"></div><button type="submit" class="btn primary">Criar perfil</button><button id="back-login" type="button" class="btn">Já tenho cadastro</button></form></section></div>';
  const form=root.querySelector("form");phoneInput(form);
  form.elements.birth.max=new Date().toLocaleDateString("sv-SE",{timeZone:"America/Sao_Paulo"});
  root.querySelector("#back-login").onclick=()=>loginPage();
  form.onsubmit=ev=>{ev.preventDefault();const v=new FormData(form);lock(form,async()=>{catalog=await api.registerPhone({name:v.get("name"),phone:v.get("phone"),birth:v.get("birth"),email:v.get("email"),accept:v.get("accept")==="on"});await showPage()})};
 }
 function mfaPage(){
   root.innerHTML='<div class="auth-wrap"><section class="auth-card"><img class="official-login-logo" src="./logo-pintart.webp" alt="Pintart Esmalteria"><h1>Confirme seu acesso</h1><form><div class="field"><label for="factor">Autenticador</label><select id="factor" name="factor">'+factors.map(f=>'<option value="'+e(f.id)+'">'+e(f.name)+'</option>').join("")+'</select></div><div class="field"><label for="code">Código de seis dígitos</label><input id="code" name="code" inputmode="numeric" autocomplete="one-time-code" pattern="[0-9]{6}" maxlength="6" required></div><div id="customer-message" role="status"></div><button class="btn primary" type="submit">Verificar</button><button class="btn" type="button" id="back">Voltar</button></form></section></div>';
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
 async function refreshCustomerHistory(){
   const data=await api.rpc("mine");
   const panel=document.getElementById("customer-history");if(!panel)return;
   panel.innerHTML='<div class="actions" style="justify-content:space-between;align-items:center"><h2>Meus atendimentos</h2><button class="btn smallbtn" type="button" data-refresh-history>Atualizar</button></div><p class="muted">Saldo de cashback: <strong>'+e(money(data.cashback))+'</strong></p><div class="customer-list">'+(data.appointments.length?data.appointments.map(r=>record(r)).join(""):'<p class="muted">Nenhum atendimento registrado.</p>')+'</div><h2 style="margin-top:24px">Minhas solicitações</h2><div class="customer-list">'+(data.requests.length?data.requests.map(r=>record(r,true)).join(""):'<p class="muted">Nenhuma solicitação registrada.</p>')+'</div><h2 style="margin-top:24px">Alterações solicitadas</h2><div class="customer-list">'+((data.changes||[]).length?data.changes.map(changeRecord).join(""):'<p class="muted">Nenhuma alteração registrada.</p>')+'</div><h2 style="margin-top:24px">Minha lista de espera</h2><div class="customer-list">'+((data.waitlist||[]).length?data.waitlist.map(waitRecord).join(""):'<p class="muted">Nenhuma inscrição.</p>')+'</div><h2 style="margin-top:24px">Meus resgates de cashback</h2><div class="customer-list">'+((data.cashback_requests||[]).length?data.cashback_requests.map(cashbackRecord).join(""):'<p class="muted">Nenhum resgate solicitado.</p>')+'</div>';
   const action=(button,fn)=>async()=>{if(busy)return;busy=true;button.disabled=true;try{await fn()}catch(err){msg(err.message)}finally{busy=false;button.disabled=false}};
   const refresh=panel.querySelector("[data-refresh-history]");refresh.onclick=action(refresh,async()=>{await refreshCustomerHistory();msg("Registros atualizados.")});
   panel.querySelectorAll("[data-cancel]").forEach(b=>b.onclick=action(b,async()=>{if(!confirm("Cancelar somente esta solicitação pendente?"))return;await api.rpc("cancel",{id:b.dataset.cancel});await refreshCustomerHistory();msg("Solicitação cancelada.")}));
   panel.querySelectorAll("[data-withdraw]").forEach(b=>b.onclick=action(b,async()=>{if(!confirm("Retirar o pedido de alteração?"))return;await api.rpc("withdraw_change",{id:b.dataset.withdraw});await refreshCustomerHistory();msg("Pedido retirado. O atendimento original não foi alterado.")}));
   panel.querySelectorAll("[data-ask-cancel]").forEach(b=>b.onclick=action(b,async()=>{if(!confirm("Solicitar o cancelamento? O horário permanece reservado até a aprovação do estúdio. Caso haja sinal pago, o estúdio verificará a devolução."))return;await api.rpc("change_request",{appointment_id:b.dataset.askCancel,kind:"cancel"});await refreshCustomerHistory();msg("Pedido enviado. Aguarde a confirmação do estúdio.")}));
   panel.querySelectorAll("[data-wait-accept]").forEach(b=>b.onclick=action(b,async()=>{if(!confirm("Aceitar esta oferta e enviar um pedido para aprovação?"))return;await api.rpc("wait_accept",{id:b.dataset.waitAccept});await refreshCustomerHistory();msg("Oferta aceita. Aguarde a aprovação da reserva.")}));
   panel.querySelectorAll("[data-wait-withdraw]").forEach(b=>b.onclick=action(b,async()=>{if(!confirm("Retirar esta inscrição?"))return;await api.rpc("wait_withdraw",{id:b.dataset.waitWithdraw});await refreshCustomerHistory();msg("Inscrição retirada.")}));
   panel.querySelectorAll("[data-cashback-withdraw]").forEach(b=>b.onclick=action(b,async()=>{if(!confirm("Retirar o resgate solicitado?"))return;await api.rpc("cashback_withdraw",{id:b.dataset.cashbackWithdraw});await refreshCustomerHistory();msg("Resgate retirado.")}));
   panel.querySelectorAll("[data-cashback]").forEach(b=>b.onclick=()=>{
     if(busy)return;
     const r=data.appointments.find(x=>x.id===b.dataset.cashback),target=details(panel,b.dataset.cashback);
     if(!r||!target)return;
     target.innerHTML='<form><div class="field"><label>Valor do desconto (R$)<input name="amount" type="number" min=".01" max="'+e(r.cashback_max)+'" step=".01" value="'+e(r.cashback_max)+'" required></label></div><p class="small muted">O saldo será abatido após aprovação. Cashback é desconto de serviço, não saque em dinheiro. Se cancelar o atendimento, o desconto volta ao saldo.</p><button class="btn primary smallbtn" type="submit">Solicitar resgate</button></form>';
     const f=target.querySelector("form");f.onsubmit=ev=>{ev.preventDefault();const amount=new FormData(f).get("amount");lock(f,async()=>{await api.rpc("cashback_request",{appointment_id:r.id,amount});await refreshCustomerHistory();msg("Resgate solicitado. Aguarde aprovação antes de pagar.")})};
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
         await api.rpc("change_request",{appointment_id:aid,kind:"reschedule",date:d,time});await refreshCustomerHistory();msg("Reagendamento solicitado. Aguarde a aprovação do estúdio.");
       })};
     })};
   });
 }
 const safeHttps=value=>{try{const u=new URL(String(value||""));return u.protocol==="https:"&&!u.username&&!u.password?u.href:""}catch{return ""}};
 const publicImage=(value,alt,cls="")=>safeHttps(value)?'<img class="'+e(cls)+'" src="'+e(safeHttps(value))+'" alt="'+e(alt)+'" loading="lazy" referrerpolicy="no-referrer">':"";
 function studioContent(c){
   const groups={gallery:"Inspirações",products:"Produtos recomendados",courses:"Cursos e workshops"};
   const links=(Array.isArray(c.media)?c.media:[]).filter(x=>x&&groups[x.type]);
   return '<section class="card panel" id="customer-about" hidden><h2>Sobre o estúdio</h2>'+
   (c.about?'<p class="editorial-copy">'+e(c.about)+'</p>':'')+
   '<div class="studio-contact">'+e(c.professional||'')+(c.phone?'<p>Telefone: '+e(c.phone)+'</p>':'')+(c.email?'<p>E-mail: '+e(c.email)+'</p>':'')+'</div>'+
   Object.entries(groups).map(([type,label])=>{const entries=links.filter(x=>x.type===type);
     return entries.length?'<h2 style="margin-top:24px">'+e(label)+'</h2><div class="editorial-grid">'+entries.map(x=>'<article class="editorial-item">'+publicImage(x.image,x.title,"editorial-image")+(x.category?'<p class="small muted">'+e(x.category)+'</p>':'')+'<h3>'+e(x.title)+'</h3><p class="editorial-copy">'+e(x.description)+'</p>'+(safeHttps(x.url)?'<a class="btn smallbtn" rel="noopener noreferrer" target="_blank" href="'+e(safeHttps(x.url))+'">Saiba mais</a>':'')+'</article>').join('')+'</div>':'';
   }).join('')+'</section>';
 }
 function portalEditorial(c){
   return (Array.isArray(c.notices)?c.notices:[]).map(n=>'<div class="portal-notice" role="status"><strong>'+e(n.name)+'</strong><p class="editorial-copy">'+e(n.text)+'</p></div>').join('')+
   '<nav class="customer-tabs" aria-label="Área da cliente"><button class="btn primary" type="button" data-customer-tab="booking" aria-current="page">Agendamentos</button><button class="btn" type="button" data-customer-tab="rules">Regras do estúdio</button><button class="btn" type="button" data-customer-tab="about">Sobre e inspirações</button></nav>';
 }
 function bindEditorialTabs(){
   const booking=root.querySelector(".customer-grid"),rules=root.querySelector("#customer-rules"),about=root.querySelector("#customer-about"),tabs=root.querySelectorAll("[data-customer-tab]");
   tabs.forEach(btn=>btn.onclick=()=>{const tab=btn.dataset.customerTab;booking.hidden=tab!=="booking";rules.hidden=tab!=="rules";about.hidden=tab!=="about";tabs.forEach(b=>{const active=b===btn;b.classList.toggle("primary",active);if(active)b.setAttribute("aria-current","page");else b.removeAttribute("aria-current")})});
 }
 async function sharedReceiptPage(){
   const key=receiptKey;
   root.innerHTML='<div class="auth-wrap"><section class="auth-card"><img class="official-login-logo" src="./logo-pintart.webp" alt="Pintart Esmalteria"><h1>Seu recibo</h1><div id="customer-message" role="status">Conferindo o acesso ao documento…</div><div id="shared-receipt"></div><button class="btn" id="receipt-back" type="button">Ir para a área da cliente</button><button class="btn" id="receipt-logout" type="button">Sair</button></section></div>';
   root.querySelector("#receipt-back").onclick=()=>{receiptKey=null;showPage().catch(err=>msg(err.message))};
   root.querySelector("#receipt-logout").onclick=async()=>{receiptKey=null;await api.logout();loginPage()};
   try{
     const r=await api.sharedReceipt(key);if(key!==receiptKey)return;
     const container=root.querySelector("#shared-receipt");
     container.innerHTML='<div class="receipt-document"><p class="small muted">RECIBO '+e(StudioReceipts.number(r))+'</p><h2>'+e(StudioReceipts.money(r.amount))+'</h2><p>'+e(r.client_name)+'</p><p>'+e(r.service_name)+' · '+e(StudioReceipts.date(r.payment_date))+'</p></div><button class="btn primary" type="button" id="open-receipt-pdf" disabled>Baixar PDF</button>';
     msg("Recibo disponível. Preparando PDF…");
     const logo=await fetch('./logo-pintart-pdf.jpg');if(!logo.ok)throw Error("Não foi possível preparar o documento.");
     const file=new File([StudioReceipts.buildPdf(r,new Uint8Array(await logo.arrayBuffer()))],'recibo-'+StudioReceipts.number(r)+'.pdf',{type:'application/pdf'});
     const button=root.querySelector("#open-receipt-pdf");if(!button||receiptKey!==key)return;
     button.disabled=false;msg("");
     button.onclick=()=>{const u=URL.createObjectURL(file),a=document.createElement("a");a.href=u;a.download=file.name;document.body.appendChild(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(u),10000)};
   }catch(err){msg(err.message)}
 }
 async function showPage(){
   if(receiptKey)return sharedReceiptPage();
   quote=null;const content=catalog.content||{};
   root.innerHTML='<div class="portal"><header class="portalheader"><div class="portal-brand">'+(publicImage(content.logo,content.studio||'Pintart','portal-logo')||'<img class="portal-logo official-portal-logo" src="./logo-pintart.webp" alt="Pintart Esmalteria">')+'<span class="portal-brand-name">'+e(content.studio||'Pintart')+'</span></div><button class="btn" id="customer-logout">Sair</button></header><section class="customer-hero">'+publicImage(content.cover,'Capa do estúdio','portal-cover')+'<div><p class="portal-greeting">Olá, '+e(catalog.name)+'!</p><h1>'+e(content.title||'Seu tempo, seu cuidado.')+'</h1><p>'+e(content.subtitle||'Escolha seu cuidado e acompanhe suas visitas ao estúdio.')+'</p></div></section>'+portalEditorial(content)+'<div id="customer-message" role="status"></div><div class="customer-grid"><section class="card panel"><h2>Solicitar um horário</h2>'+(catalog.priority_enabled?'<p class="muted small">'+(catalog.recurring?'Você tem acesso preferencial aos novos horários.':'As vagas são abertas quando a meta de recorrentes é atingida ou até '+e(catalog.release_days)+' dias antes da data.'+(catalog.wait_open?' Você pode entrar na lista de espera.':''))+'</p>':'')+''+(catalog.open&&catalog.services.length?'<form id="customer-booking"><div class="field"><label for="service">Procedimento</label><select id="service" name="service" required><option value="">Selecione</option>'+catalog.services.map(s=>'<option value="'+e(s.id)+'">'+e(s.name)+' · a partir de '+e(money(s.price))+'</option>').join("")+'</select></div><div class="field"><label for="date">Data desejada</label><input type="date" name="date" id="date" min="'+e(catalog.today)+'" required></div><button class="btn" type="submit">Consultar horários</button>'+(catalog.wait_open?'<div class="field" style="margin-top:18px"><label for="wait-period">Período da lista de espera</label><select id="wait-period" name="period"><option value="any">Qualquer horário</option><option value="morning">Manhã</option><option value="afternoon">Tarde</option></select></div><button class="btn smallbtn" type="button" id="wait-join">Entrar na lista de espera</button><p class="small muted">As ofertas aparecem nos seus registros. Acompanhe pelo botão Atualizar.</p>':'')+'</form><div id="customer-slots"></div><p class="small muted" style="margin-top:14px">O pedido não reserva horário. Após a aprovação, acompanhe o atendimento; se houver sinal exigido, a confirmação depende da conferência do crédito.</p>':'<div class="callout">'+(catalog.open?'O catálogo ainda não possui serviços ativos.':'A agenda online está fechada no momento.')+'</div>')+'</section><section class="card panel" id="customer-history"><p class="muted">Carregando seus registros…</p></section></div><section class="card panel" id="customer-rules" hidden><h2>Regras do estúdio</h2>'+(content.rules?'<p class="editorial-copy">'+e(content.rules)+'</p>':'<p class="muted">Nenhuma regra publicada no momento. Consulte o estúdio.</p>')+'</section>'+studioContent(content)+'</div>';
   bindEditorialTabs();
   const logout=root.querySelector("#customer-logout");
   logout.onclick=async()=>{if(busy)return;busy=true;try{await api.logout();loginPage()}finally{busy=false}};
   const f=root.querySelector("#customer-booking");
   if(f){
     const join=root.querySelector("#wait-join");
     if(join)join.onclick=()=>{if(!f.reportValidity())return;const data=new FormData(f);lock(f,async()=>{const res=await api.rpc("wait_join",{service_id:data.get("service"),date:data.get("date"),period:data.get("period")});await refreshCustomerHistory();msg(res.status==="Ofertada"?"Há uma oferta disponível na sua lista de espera.":"Inscrição registrada. Acompanhe as ofertas nos seus registros.")})};
     f.onchange=()=>{quote=null;root.querySelector("#customer-slots").innerHTML=""};
     f.onsubmit=ev=>{ev.preventDefault();const v=new FormData(f);lock(f,async()=>{
       quote=null;root.querySelector("#customer-slots").innerHTML="";
       const args={service_id:v.get("service"),date:v.get("date")};
       const q=await api.rpc("slots",args);quote={...args,price:q.price,duration:q.duration};
       const slots=root.querySelector("#customer-slots");
       slots.innerHTML='<p style="margin-top:14px"><strong>'+e(money(q.price))+'</strong> · '+e(q.duration)+' min</p>'+(q.slots.length?'<form id="customer-request"><fieldset><legend>Horários disponíveis</legend><div class="slot-options">'+q.slots.map(t=>'<label><input type="radio" name="time" value="'+e(t)+'" required>'+e(t)+'</label>').join("")+'</div></fieldset><button class="btn primary" type="submit">Solicitar este horário</button></form>':q.priority_limited?'<div class="callout">Esta data está na janela de preferência. A liberação geral está prevista para '+e(String(q.release_date).split('-').reverse().join('/'))+' ou antes, se a meta for atingida.'+(catalog.wait_open?' Você já pode entrar na lista de espera.':' Consulte outra data.')+'</div>':'<p class="muted">Nenhum horário disponível para esta data.</p>');
       const request=root.querySelector("#customer-request");
       if(request)request.onsubmit=ev=>{ev.preventDefault();if(!quote)return;const args={...quote,time:new FormData(request).get("time")};lock(request,async()=>{
         await api.rpc("request",args);quote=null;slots.innerHTML="";msg("Solicitação enviada. Aguarde a análise do estúdio.");await refreshCustomerHistory();
       })};
       msg("");
     })};
   }
   try{await refreshCustomerHistory()}catch(err){msg(err.message)}
 }
 async function invitePage(tokens){
   root.innerHTML='<div class="auth-wrap"><section class="auth-card"><p>Validando o link de confirmação…</p></section></div>';
   try{
     await api.beginInvitation(tokens);
     await api.logout();
     loginPage("E-mail confirmado. Após a liberação do cadastro pelo estúdio, entre com seu telefone e data de nascimento.");
   }catch(err){loginPage(err.message)}
 }
 if(inviteTokens)invitePage(inviteTokens);else loginPage(fragment.has("error")?"Link inválido ou expirado. Solicite outro ao estúdio.":"");
})();
