"use strict";
(() => {
 const root=document.getElementById("customer-app");
 const api=window.PintartPortal;
 const e=v=>String(v??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
 const money=v=>Number(v).toLocaleString("pt-BR",{style:"currency",currency:"BRL"});
 const date=v=>String(v).split("-").reverse().join("/");
 let catalog=null, quote=null, selectedInspiration=null, busy=false, studentMode=false, factors=[],productObserver=null,productSeen=new Set();
 const fragment=new URLSearchParams(location.hash.slice(1));
 let receiptKey=/^[a-f0-9]{64}$/.test(fragment.get("recibo")||"")?fragment.get("recibo"):null;
 const inviteType=fragment.get("type");
 const inviteTokens=["invite","recovery"].includes(inviteType)&&fragment.has("access_token")&&fragment.has("refresh_token")?
   {access_token:fragment.get("access_token"),refresh_token:fragment.get("refresh_token"),expires_at:Number(fragment.get("expires_at")),expires_in:Number(fragment.get("expires_in"))}:null;
 if(location.hash)window.history.replaceState(null,"",location.pathname+location.search);
 const msg=s=>{if(catalog&&!api.hasSession()){studentMode?studentLoginPage(s):loginPage(s);return}const m=document.getElementById("customer-message");if(m)m.textContent=s};
 function lock(form,fn){
   if(busy)return;
   busy=true;const disabledBefore=new Map(Array.from(form.querySelectorAll("button, input, select, textarea"),x=>[x,x.disabled]));disabledBefore.forEach((_,x)=>x.disabled=true);
   Promise.resolve().then(fn).catch(err=>{const box=form.querySelector("#pin-box");if(box){
       if(err.firstAccessPending){box.hidden=false;const label=box.querySelector("label");if(label)label.textContent=err.recovery?"Código de segurança":"Código do primeiro acesso";form.querySelector('[type="submit"]').textContent="Confirmar código";}
       else if(err.accessStatus){box.hidden=true;const input=box.querySelector("input");if(input)input.value="";form.querySelector('[type="submit"]').textContent=form.id==="customer-registration"?"Criar meu perfil":"Entrar";}
     }msg(err.message)}).finally(()=>{
     busy=false;disabledBefore.forEach((wasDisabled,x)=>{if(x.isConnected)x.disabled=wasDisabled});
   });
 }
 function cpfField(){return '<div class="field"><label for="cpf-login">CPF</label><input id="cpf-login" name="cpf" inputmode="numeric" maxlength="14" pattern="[0-9]{11}|[0-9]{3}\\.[0-9]{3}\\.[0-9]{3}\\x2d[0-9]{2}" placeholder="000.000.000-00" required></div>'}
 function pinField(){return '<div class="field" id="pin-box" hidden><label for="pin">Código do primeiro acesso</label><input id="pin" name="pin" autocomplete="one-time-code" inputmode="numeric" maxlength="6" pattern="[0-9]{6}"></div>'}
 function phoneField(){return '<div class="field"><label for="phone">WhatsApp com código do país e DDD</label><input type="tel" id="phone" name="phone" autocomplete="tel" inputmode="tel" value="+55" placeholder="+55 (47) 99999-9999" maxlength="30" required><small class="muted">Brasil: +55 · informe o DDD da sua região e o número.</small></div>'}
 function phoneInput(form){form.elements.phone?.addEventListener("blur",()=>{try{form.elements.phone.value=window.PintartPhone.displayPhone(form.elements.phone.value)}catch{}})}
 // Use explicit day/month/year selections so the browser locale cannot invert a date.
 function birthFields(){
   const year=Number(new Date().toLocaleDateString("sv-SE",{timeZone:"America/Sao_Paulo"}).slice(0,4));
   const months=["Janeiro","Fevereiro","Março","Abril","Maio","Junho","Julho","Agosto","Setembro","Outubro","Novembro","Dezembro"];
   const opts=(values,label)=>'<option value="">'+label+'</option>'+values.map(([v,l])=>'<option value="'+e(v)+'">'+e(l)+'</option>').join("");
   return '<fieldset class="field birth-fieldset"><legend>Data de nascimento</legend><div class="birth-parts"><label for="birth-day">Dia<select id="birth-day" name="birth_day" required autocomplete="bday-day">'+opts(Array.from({length:31},(_,i)=>[i+1,i+1]),"Dia")+'</select></label><label for="birth-month">Mês<select id="birth-month" name="birth_month" required autocomplete="bday-month">'+opts(months.map((m,i)=>[i+1,m]),"Mês")+'</select></label><label for="birth-year">Ano<select id="birth-year" name="birth_year" required autocomplete="bday-year">'+opts(Array.from({length:year-1899},(_,i)=>[year-i,year-i]),"Ano")+'</select></label></div></fieldset>';
 }
 function birthValue(fields){
   const d=Number(fields.get("birth_day")),m=Number(fields.get("birth_month")),y=Number(fields.get("birth_year"));
   const today=new Date().toLocaleDateString("sv-SE",{timeZone:"America/Sao_Paulo"});
   const iso=String(y).padStart(4,"0")+"-"+String(m).padStart(2,"0")+"-"+String(d).padStart(2,"0");
   const dt=new Date(Date.UTC(y,m-1,d));
   if(![d,m,y].every(Number.isInteger)||y<1900||y>Number(today.slice(0,4))||m<1||m>12||d<1||d>31||dt.getUTCFullYear()!==y||dt.getUTCMonth()!==m-1||dt.getUTCDate()!==d||iso>today)throw Error("Selecione uma data de nascimento válida.");
   return iso;
 }
 // UI stays available after login/logout; the browser owns the installation permission.
 function customerInstallButton(){
   return '<div class="customer-install-options"><button class="btn customer-install-button" type="button" data-pintart-install aria-haspopup="dialog"><span class="customer-install-icon" aria-hidden="true">↓</span><span>Instalar app Pintart</span></button></div>';
 }
 function loginPage(message=""){
   studentMode=false;
   imageObserver?.disconnect();productObserver?.disconnect();productSeen.clear();catalog=null;quote=null;factors=[];activeAcademy=null;
   root.innerHTML='<div class="auth-wrap"><section class="auth-card"><img class="official-login-logo" src="./logo-pintart.webp" alt="Pintart Esmalteria"><h1>Área da cliente</h1><p class="muted">'+(receiptKey?'<strong>Entre para acessar seu recibo de pagamento.</strong>':'Entre com o CPF e a data de nascimento cadastrados no estúdio. Confirme o e-mail no primeiro acesso ou quando for necessária uma validação de segurança.')+'</p><form id="customer-login">'+cpfField()+birthFields()+pinField()+'<div id="customer-message" role="status" class="auth-message">'+e(message)+'</div><button class="btn primary" type="submit">Entrar</button></form><div class="auth-register"><p class="small muted">Ainda não tem cadastro? Crie seu perfil sem precisar agendar.</p><button class="btn" id="create-profile" type="button">Criar meu perfil</button>'+'</div>'+(receiptKey?'':'<div class="auth-shortcuts"><button class="btn" id="student-entry" type="button">Área da aluna</button>'+customerInstallButton()+'</div>')+'</section></div>';
   const form=root.querySelector("form");phoneInput(form);root.querySelector("#create-profile").onclick=()=>registrationPage();
   const studentEntry=root.querySelector("#student-entry");if(studentEntry)studentEntry.onclick=()=>openStudentLogin();
   form.onsubmit=ev=>{ev.preventDefault();const f=new FormData(form);lock(form,async()=>{
     catalog=await api.loginPhone(f.get("cpf"),birthValue(f),f.get("pin"));await showPage()
   })};
 }

 function openStudentLogin(){
   if(busy)return;history.replaceState(null,"",location.pathname+"?aluna=1");studentLoginPage();
 }
 function openCustomerLogin(){
   if(busy)return;history.replaceState(null,"",location.pathname);loginPage();
 }
 function studentLoginPage(message=""){
   studentMode=true;imageObserver?.disconnect();productObserver?.disconnect();productSeen.clear();catalog=null;quote=null;factors=[];activeAcademy=null;
   root.innerHTML='<div class="auth-wrap"><section class="auth-card"><img class="official-login-logo" src="./logo-pintart.webp" alt="Pintart Esmalteria"><h1>Área da aluna</h1><p class="muted">Acesse os cursos que a Raquel liberou para você. Use o código de aluna recebido no convite e os dados cadastrados no estúdio.</p><form id="student-login"><div class="field"><label for="student-code">Código de aluna</label><input id="student-code" name="code" type="text" placeholder="PTA-…" maxlength="40" autocomplete="off" spellcheck="false" autocapitalize="characters" required><small class="muted">Copie o código do convite. Não é o código de validação de certificado.</small></div>'+cpfField()+birthFields()+pinField()+'<div id="customer-message" role="status" class="auth-message">'+e(message)+'</div><button class="btn primary" type="submit">Entrar na Área da aluna</button><button class="btn" type="button" id="student-back">Voltar à área da cliente</button></form></section></div>';
   const form=root.querySelector("#student-login");phoneInput(form);
   root.querySelector("#student-back").onclick=()=>openCustomerLogin();
   form.onsubmit=ev=>{ev.preventDefault();const f=new FormData(form);lock(form,async()=>{
     const code=String(f.get("code")||"").trim().toUpperCase();
     if(!/^PTA-[0-9A-F]{20}$/.test(code))throw Error("Confira o código de aluna. Copie e cole o código PTA enviado pela Raquel.");
     catalog=await api.loginStudent(f.get("cpf"),birthValue(f),code,f.get("pin"));await showPage();
   })};
 }
 const acceptanceItems=items=>(items||[]).map(x=>({kind:x.kind,id:x.id,version:x.version}));
 const isStudioRulesItem=x=>x?.kind==="term"&&x.id==="studio-rules";
 function requirementsFields(items){return items.length?'<fieldset class="portal-requirements"><legend>Leia e confirme cada item</legend>'+items.map((x,i)=>isStudioRulesItem(x)?'<section class="rules-ack-item"><div class="rules-ack-copy">'+rulesMarkup(x.text,true)+'</div><label class="customer-consent rules-ack-confirm"><input type="checkbox" name="ack'+i+'" required><span>Li e estou ciente das regras do estúdio.</span></label></section>':'<label class="customer-consent"><input type="checkbox" name="ack'+i+'" required><span>'+(x.title?'<strong>'+e(x.title)+'</strong> ':'')+e(x.text)+'</span></label>').join("")+'</fieldset>':''}
 async function registrationPage(){
  if(busy)return;busy=true;catalog=null;quote=null;factors=[];activeAcademy=null;
  root.innerHTML='<div class="auth-wrap"><section class="auth-card"><p>Carregando termo de compromisso…</p></section></div>';
  let terms;
  try{terms=await api.publicTerms();if(!Array.isArray(terms))throw Error("Termo indisponível.")}catch(err){busy=false;loginPage("Não foi possível carregar o termo. Tente novamente.");return}finally{busy=false;}
  root.innerHTML='<div class="auth-wrap"><section class="auth-card"><img class="official-login-logo" src="./logo-pintart.webp" alt="Pintart Esmalteria"><h1>Crie seu perfil</h1><p class="muted">Cadastre-se mesmo sem agendar um atendimento. Confirme seu e-mail uma única vez. Depois, entre com CPF e data de nascimento.</p><form id="customer-registration"><div class="field"><label for="signup-name">Nome completo</label><input id="signup-name" name="name" type="text" autocomplete="name" maxlength="120" minlength="3" required></div>'+phoneField()+cpfField()+birthFields()+pinField()+'<div class="field"><label for="signup-email">E-mail</label><input id="signup-email" name="email" type="email" autocomplete="email" maxlength="254" required></div><label class="customer-consent"><input type="checkbox" name="accept" required><span>Confirmo que os dados são meus e autorizo seu uso pelo estúdio para manter meu cadastro e os atendimentos.</span></label>'+requirementsFields(terms)+'<div id="customer-message" role="status" class="auth-message"></div><button type="submit" class="btn primary">Criar perfil</button><button id="back-login" type="button" class="btn">Já tenho cadastro</button></form></section></div>';
  const form=root.querySelector("form");phoneInput(form);
  root.querySelector("#back-login").onclick=()=>loginPage();
  form.onsubmit=ev=>{ev.preventDefault();const v=new FormData(form);lock(form,async()=>{catalog=await api.registerPhone({cpf:v.get("cpf"),pin:v.get("pin"),name:v.get("name"),phone:v.get("phone"),birth:birthValue(v),email:v.get("email"),accept:v.get("accept")==="on",terms:acceptanceItems(terms)});await showPage()})};
 }
 function mfaPage(){
   root.innerHTML='<div class="auth-wrap"><section class="auth-card"><img class="official-login-logo" src="./logo-pintart.webp" alt="Pintart Esmalteria"><h1>Confirme seu acesso</h1><form><div class="field"><label for="factor">Autenticador</label><select id="factor" name="factor">'+factors.map(f=>'<option value="'+e(f.id)+'">'+e(f.name)+'</option>').join("")+'</select></div><div class="field"><label for="code">Código de seis dígitos</label><input id="code" name="code" inputmode="numeric" autocomplete="one-time-code" pattern="[0-9]{6}" maxlength="6" required></div><div id="customer-message" role="status"></div><button class="btn primary" type="submit">Verificar</button><button class="btn" type="button" id="back">Voltar</button></form></section></div>';
   const form=root.querySelector("form");
   form.onsubmit=ev=>{ev.preventDefault();const f=new FormData(form);lock(form,async()=>{catalog=await api.verify(f.get("factor"),f.get("code"));await showPage()})};
   root.querySelector("#back").onclick=async()=>{await api.logout();loginPage()};
 }
 const kindLabel=kind=>kind==="cancel"?"Cancelamento":kind==="reschedule"?"Reagendamento":"Reserva";
 function attendanceHistory(r){
   const x=r.attendance;
   if(!x||typeof x!=="object")return "";
   const rows=[];
   const safeTime=v=>typeof v==="string"&&/^([01][0-9]|2[0-3]):[0-5][0-9]$/.test(v);
   const count=(v,max)=>Number.isInteger(v)&&v>0&&v<=max?v:0;
   if(safeTime(x.arrival))rows.push("Chegada: "+x.arrival+(count(x.lateMinutes,1439)?" · "+x.lateMinutes+" min de atraso":" · no horário"));
   if(safeTime(x.start))rows.push("Início: "+x.start);
   if(safeTime(x.end))rows.push("Término: "+x.end);
   if(count(x.unreportedBroken,10))rows.push(x.unreportedBroken+" unha(s) quebrada(s) não informada(s)");
   if(count(x.unreportedCorner,10))rows.push(x.unreportedCorner+" canto(s) quebrado(s) não informado(s)");
   if(x.missingInfo===true)rows.push("Informações do procedimento incompletas");
   if(x.procedureChanged===true)rows.push("Procedimento alterado durante o atendimento");
   if(count(x.extraMinutes,720))rows.push("Tempo adicional estimado: "+x.extraMinutes+" min");
   return rows.length?'<details class="customer-detail"><summary>Registro do atendimento</summary><ul>'+rows.map(v=>'<li>'+e(v)+'</li>').join("")+'</ul></details>':"";
 }
 function depositDeadline(value){
   return value?new Date(value).toLocaleString("pt-BR",{timeZone:"America/Sao_Paulo",dateStyle:"short",timeStyle:"short"}):"";
 }
 function depositWhatsApp(){
   const phone=String(catalog?.content?.phone||"").replace(/[^0-9]/g,"");
   return /^55[0-9]{10,11}$/.test(phone)?'<a class="btn" href="https://wa.me/'+e(phone)+'?text='+encodeURIComponent("Olá, Raquel! Estou enviando o comprovante do Pix da minha pré-reserva.")+'" target="_blank" rel="noopener noreferrer">Enviar comprovante pelo WhatsApp</a>':studioWhatsApp();
 }
 function depositWaiting(target,data){
   target.innerHTML='<div class="callout info"><strong>Pagamento informado · aguardando confirmação da Raquel</strong><p>O horário permanece pré-reservado, mas ainda não está confirmado.</p>'+ (data.payment_expires_at?'<p>Prazo de confirmação: '+e(depositDeadline(data.payment_expires_at))+'. Se vencer sem confirmação, o horário será liberado. Se já pagou, fale com o estúdio.</p>':'<p>Sem prazo automático de confirmação. Aguarde a conferência do estúdio.</p>')+depositWhatsApp()+'</div>';
 }
 async function renderDeposit(target,id){
   const result=await api.rpc("deposit_details",{id});
   if(result.payment_claimed){depositWaiting(target,result);return;}
   const code=StudioPix.build({...result,txid:StudioPix.txid(id,"signal")});
   const qr=qrcode(0,"M");qr.addData(code);qr.make();
   target.innerHTML='<div class="callout info"><h3>Pré-reserva · pagamento obrigatório</h3><p><strong>'+e(money(result.amount))+' ('+e(result.payment_percent)+'%)</strong></p><p>Confira o recebedor '+e(result.name)+' e o valor. O horário fica reservado para fazer o Pix até '+e(depositDeadline(result.payment_expires_at))+'. Não pague após esse limite sem falar com o estúdio.</p><img class="pix-qr" alt="QR Code Pix" src="'+e(qr.createDataURL(5,20))+'"><label>Chave Pix<input readonly value="'+e(result.pixKey)+'"></label><label>Pix copia e cola<textarea rows="4" readonly>'+e(code)+'</textarea></label><div class="actions"><button class="btn smallbtn" type="button" data-deposit-copy>Copiar código Pix</button>'+depositWhatsApp()+'</div><p>Após transferir e enviar o comprovante pelo WhatsApp, informe o pagamento abaixo. A confirmação depende da conferência no banco.</p><button type="button" class="btn primary" data-deposit-claim>Já paguei</button></div>';
   const copy=target.querySelector("[data-deposit-copy]");copy.onclick=async()=>{const field=target.querySelector("textarea");try{await navigator.clipboard.writeText(field.value);msg("Código Pix copiado.")}catch{field.focus();field.select();msg("Selecione e copie o código.")}};
   const claim=target.querySelector("[data-deposit-claim]");claim.onclick=async()=>{
     if(busy||!confirm("Confirma que realizou o Pix e enviou o comprovante ao estúdio?"))return;
     busy=true;claim.disabled=true;
     try{const res=await api.rpc("deposit_claim",{id});depositWaiting(target,res);await refreshCustomerHistory();msg("Pagamento informado. Aguarde a confirmação da Raquel.");}
     catch(err){msg(err.message);if(claim.isConnected)claim.disabled=false;}finally{busy=false;}
   };
 }
 function record(r,request=false){
   const active=["Pendente","Confirmado"].includes(r.status);
   const paid=Number(r.signal_received||0),required=Number(r.signal_required||0),discount=Number(r.cashback_discount||0);
   const payment=!request&&active&&(required>0||paid>0)?
     '<p class="small muted">'+(required>0?'Sinal exigido: '+e(money(required))+' · ':'')+'Recebimento conferido: '+e(money(paid))+(required>paid?' · Aguardando conferência do estúdio':'')+'</p>':'';
   const redemption=!request&&discount>0?'<p class="small muted">Desconto de cashback: '+e(money(discount))+(active?' · Saldo a pagar: '+e(money(Math.max(0,Number(r.price)-discount-paid))):'')+'</p>':'';
   const deposit=request&&r.payment_required?'<p class="small muted">Pagamento antecipado: '+e(money(r.payment_amount))+'</p>'+(r.status==="Solicitado"?(r.payment_claimed?'<p class="callout">Pagamento informado. Aguarde confirmação da Raquel.'+(r.payment_expires_at?' Até '+e(depositDeadline(r.payment_expires_at)):'')+'</p>':'<p class="callout">Pré-reservado para pagamento até '+e(depositDeadline(r.payment_expires_at))+'</p>'):r.status==="Cancelado"&&r.payment_claimed?'<p class="callout">Pré-reserva cancelada. Se houve Pix, fale com o estúdio para conferir o pagamento.</p>'+depositWhatsApp():''):'';
   const controls=request&&r.status==="Solicitado"?(r.payment_required?(r.payment_claimed?depositWhatsApp():'<div class="actions"><button class="btn primary smallbtn" data-deposit="'+e(r.id)+'">Pagar / informar Pix</button><button class="btn smallbtn" data-cancel="'+e(r.id)+'">Cancelar pré-reserva</button></div>'):'<button class="btn smallbtn" data-cancel="'+e(r.id)+'">Cancelar solicitação</button>'):!request?
      '<div class="actions">'+(Number(r.cashback_max||0)>0?'<button class="btn smallbtn" data-cashback="'+e(r.id)+'">Usar cashback</button>':'')+(r.can_pix?'<button class="btn smallbtn" data-pay="'+e(r.id)+'">Pagar por Pix</button>':'')+(r.can_change?'<button class="btn smallbtn" data-reschedule="'+e(r.id)+'">Reagendar</button><button class="btn smallbtn" data-ask-cancel="'+e(r.id)+'">'+(r.can_cancel_direct?'Cancelar atendimento':'Solicitar cancelamento')+'</button>':'')+'</div>':'';
   return '<article class="customer-record customer-record-expanded"><div><strong>'+e(r.service)+'</strong><p class="muted">'+e(date(r.date))+' · '+e(r.time)+' · '+e(money(r.price))+'</p><span class="status '+(r.status==="Confirmado"||r.status==="Aprovado"?"green":r.status==="Solicitado"||r.status==="Pendente"?"amber":"")+'">'+e(r.status)+'</span>'+payment+redemption+deposit+'</div>'+controls+(!request?attendanceHistory(r):'')+(!request||r.payment_required?'<div data-detail="'+e(r.id)+'" class="customer-detail"></div>':'')+'</article>';
 }
 const waitPeriod=p=>({morning:"Manhã",afternoon:"Tarde",any:"Qualquer horário"}[p]||p);
 function waitRecord(r){
   const active=["Aguardando","Ofertada"].includes(r.status),offered=r.status==="Ofertada";
   const wishes=r.desired_times?.length?"Horários desejados: "+r.desired_times.join(", "):r.desired_time?"Horário específico: "+r.desired_time:waitPeriod(r.period);
   const offers=r.offer_times?.length?r.offer_times:[r.offer_time].filter(Boolean);const dates=(r.desired_dates?.length?r.desired_dates:[r.date]).map(date).join(", ");
   return '<article class="customer-record customer-record-expanded"><div><strong>'+e(r.service)+'</strong><p class="muted">'+e(dates)+' · '+e(wishes)+'</p>'+(r.note?'<p class="small muted">Observação: '+e(r.note)+'</p>':'')+'<span class="status">'+e(r.status==="Aguardando"?"Aguardando resposta do estúdio":r.status==="Ofertada"?"Horários oferecidos":r.status)+'</span>'+(offered?'<p><strong>Escolha um dos horários em '+e(date(r.offer_date||r.date))+' · '+e(money(r.offer_price))+'</strong></p><p class="small muted">Responda até '+e(new Date(r.expires_at).toLocaleString("pt-BR",{timeZone:"America/Sao_Paulo"}))+' (Brasília). '+'A confirmação segue a regra de aprovação do serviço.</p>':'')+'</div><div class="actions">'+(offered?offers.map(t=>'<button class="btn primary smallbtn" data-wait-accept="'+e(r.id)+'" data-wait-time="'+e(t)+'">Confirmar '+e(t)+'</button>').join(""):'')+(active?'<button class="btn smallbtn" data-wait-withdraw="'+e(r.id)+'">Retirar inscrição</button>':'')+'</div></article>';
 }
 function cashbackRecord(r){
   return '<article class="customer-record"><div><strong>'+e(r.service)+'</strong><p class="muted">'+e(date(r.date))+' · '+e(money(r.amount))+'</p><span class="status">'+e(r.status)+'</span></div>'+(r.status==="Solicitado"?'<button class="btn smallbtn" data-cashback-withdraw="'+e(r.id)+'">Retirar pedido</button>':'')+'</article>';
 }
 function changeRecord(r){
   return '<article class="customer-record"><div><strong>'+e(kindLabel(r.kind))+' · '+e(r.service)+'</strong><p class="muted">'+e(date(r.old_date))+' às '+e(r.old_time)+(r.kind==="reschedule"?' → '+e(date(r.date))+' às '+e(r.time):'')+'</p><span class="status">'+e(r.status==="Solicitado"?'Pendente de autorização':r.status)+'</span>'+(r.status==="Solicitado"?'<p class="callout">Seu horário original continua reservado até a decisão de Raquel.</p>'+studioWhatsApp():'')+'</div>'+(r.status==="Solicitado"?'<button class="btn smallbtn" data-withdraw="'+e(r.id)+'">Retirar pedido</button>':'')+'</article>';
 }
 function details(panel,id){
   const target=Array.from(panel.querySelectorAll("[data-detail]")).find(x=>x.dataset.detail===id);
   panel.querySelectorAll("[data-detail]").forEach(x=>x.innerHTML="");
   return target;
 }
 // Distinct, labelled topics within a portal tab; cards and form controls retain their existing actions.
 function customerTopic(id,title,body,options={}){
   const level=options.level===3?'h3':'h2',headingId='topic-'+id;
   return '<section class="customer-topic'+(options.primary?' customer-topic-primary':'')+'" aria-labelledby="'+e(headingId)+'"><header class="customer-topic-heading"><'+level+' id="'+e(headingId)+'">'+e(title)+'</'+level+'>'+(options.action||'')+'</header><div class="customer-topic-body">'+body+'</div></section>';
 }
 function customerRequestsSection(rows){
   return '<section class="customer-requests-section" aria-labelledby="customer-requests-title"><header class="customer-requests-heading"><h2 id="customer-requests-title">Minhas solicitações</h2><p>Acompanhe o status dos seus pedidos ao estúdio.</p></header><div class="customer-requests-body customer-list">'+(rows.length?rows.map(r=>record(r,true)).join(""):'<p class="muted">Nenhuma solicitação registrada.</p>')+'</div></section>';
 }
 async function refreshCustomerHistory(){
   const data=await api.rpc("mine");
   const panel=document.getElementById("customer-history");if(!panel)return;
   const openOffers=(data.waitlist||[]).filter(w=>w.status==="Ofertada").length,agendaTab=root.querySelector('[data-customer-tab="booking"]');
   if(agendaTab)agendaTab.textContent="Agenda"+(openOffers?" ("+openOffers+" oferta"+(openOffers===1?"":"s")+")":"");
   panel.innerHTML=customerTopic('appointments','Meus atendimentos','<p class="muted topic-intro">Saldo de cashback: <strong>'+e(money(data.cashback))+'</strong></p>'+ (Number.isInteger(data.attendance_no_shows)?'<p class="muted">Faltas registradas: <strong>'+e(data.attendance_no_shows)+'</strong></p>':'')+'<div class="customer-list">'+(data.appointments.length?data.appointments.map(r=>record(r)).join(""):'<p class="muted">Nenhum atendimento registrado.</p>')+'</div>',{primary:true,action:'<button class="btn smallbtn" type="button" data-refresh-history>Atualizar</button>'})+
   customerRequestsSection(data.requests)+
   customerTopic('changes','Alterações solicitadas','<div class="customer-list">'+((data.changes||[]).length?data.changes.map(changeRecord).join(""):'<p class="muted">Nenhuma alteração registrada.</p>')+'</div>')+
   ((data.waitlist||[]).length?customerTopic('wait-history','Minha lista de espera','<div class="customer-list">'+data.waitlist.map(waitRecord).join("")+'</div>'):'')+
   customerTopic('cashback-history','Meus resgates de cashback','<div class="customer-list">'+((data.cashback_requests||[]).length?data.cashback_requests.map(cashbackRecord).join(""):'<p class="muted">Nenhum resgate solicitado.</p>')+'</div>');
   const action=(button,fn)=>async()=>{if(busy)return;busy=true;button.disabled=true;try{await fn()}catch(err){msg(err.message)}finally{busy=false;button.disabled=false}};
   const refresh=panel.querySelector("[data-refresh-history]");refresh.onclick=action(refresh,async()=>{await refreshCustomerHistory();msg("Registros atualizados.")});
   panel.querySelectorAll("[data-cancel]").forEach(b=>b.onclick=action(b,async()=>{if(!confirm("Cancelar somente esta solicitação pendente?"))return;await api.rpc("cancel",{id:b.dataset.cancel});await refreshCustomerHistory();msg("Solicitação cancelada.")}));
   panel.querySelectorAll("[data-withdraw]").forEach(b=>b.onclick=action(b,async()=>{if(!confirm("Retirar o pedido de alteração?"))return;await api.rpc("withdraw_change",{id:b.dataset.withdraw});await refreshCustomerHistory();msg("Pedido retirado. O atendimento original não foi alterado.")}));
   panel.querySelectorAll("[data-ask-cancel]").forEach(b=>b.onclick=action(b,async()=>{const row=data.appointments.find(x=>x.id===b.dataset.askCancel);if(!confirm(row?.can_cancel_direct?"Cancelar este atendimento? O horário será liberado. Se houver sinal, o estúdio tratará a devolução.":"Solicitar o cancelamento fora do prazo? Seu atendimento permanece ativo até a autorização de Raquel."))return;const result=await api.rpc("change_request",{appointment_id:b.dataset.askCancel,kind:"cancel"});await refreshCustomerHistory();msg(result.status==="Aprovado"?"Atendimento cancelado.":"Pedido pendente de autorização. Seu atendimento ainda está reservado.");}));
   panel.querySelectorAll("[data-wait-accept]").forEach(b=>b.onclick=action(b,async()=>{const row=(data.waitlist||[]).find(w=>w.id===b.dataset.waitAccept);if(!row||!confirm("Confirmar "+b.dataset.waitTime+" em "+date(row.offer_date||row.date)+" por "+money(row.offer_price)+"?"))return;const res=await api.rpc("wait_accept",{id:b.dataset.waitAccept,time:b.dataset.waitTime,offer_date:row.offer_date||row.date,confirmed_price:Number(row.offer_price).toFixed(2)});await refreshCustomerHistory();if(res.payment_required&&res.request_id){const target=details(panel,res.request_id);if(target)await renderDeposit(target,res.request_id);msg("Oferta pré-reservada. Faça o Pix para solicitar confirmação.");}else msg(res.confirmed?(res.awaiting_signal?"Horário reservado. Aguarde a conferência do sinal.":"Horário confirmado na agenda!"):"Oferta aceita. Aguarde a aprovação da reserva.")}));
   panel.querySelectorAll("[data-wait-withdraw]").forEach(b=>b.onclick=action(b,async()=>{if(!confirm("Retirar esta inscrição?"))return;await api.rpc("wait_withdraw",{id:b.dataset.waitWithdraw});await refreshCustomerHistory();msg("Inscrição retirada.")}));
   panel.querySelectorAll("[data-cashback-withdraw]").forEach(b=>b.onclick=action(b,async()=>{if(!confirm("Retirar o resgate solicitado?"))return;await api.rpc("cashback_withdraw",{id:b.dataset.cashbackWithdraw});await refreshCustomerHistory();msg("Resgate retirado.")}));
   panel.querySelectorAll("[data-cashback]").forEach(b=>b.onclick=()=>{
     if(busy)return;
     const r=data.appointments.find(x=>x.id===b.dataset.cashback),target=details(panel,b.dataset.cashback);
     if(!r||!target)return;
     target.innerHTML='<form><div class="field"><label>Valor do desconto (R$)<input name="amount" type="number" min=".01" max="'+e(r.cashback_max)+'" step=".01" value="'+e(r.cashback_max)+'" required></label></div><p class="small muted">O saldo será abatido após aprovação. Cashback é desconto de serviço, não saque em dinheiro. Se cancelar o atendimento, o desconto volta ao saldo.</p><button class="btn primary smallbtn" type="submit">Solicitar resgate</button></form>';
     const f=target.querySelector("form");f.onsubmit=ev=>{ev.preventDefault();const amount=new FormData(f).get("amount");lock(f,async()=>{await api.rpc("cashback_request",{appointment_id:r.id,amount});await refreshCustomerHistory();msg("Resgate solicitado. Aguarde aprovação antes de pagar.")})};
   });
   panel.querySelectorAll("[data-deposit]").forEach(b=>b.onclick=action(b,async()=>{const target=details(panel,b.dataset.deposit);if(target)await renderDeposit(target,b.dataset.deposit);}));
   panel.querySelectorAll("[data-pay]").forEach(b=>b.onclick=action(b,async()=>{
     const target=details(panel,b.dataset.pay);if(!target)return;
     const choice=await api.rpc("pix_details",{appointment_id:b.dataset.pay,kind:"signal"});
     const renderPix=async(kind,initial=null)=>{
       const result=initial||await api.rpc("pix_details",{appointment_id:b.dataset.pay,kind});
       const code=StudioPix.build({...result,txid:StudioPix.txid(b.dataset.pay,kind)});
       const qr=qrcode(0,"M");qr.addData(code);qr.make();
       target.innerHTML='<div class="callout info"><div class="actions"><button type="button" class="btn smallbtn" data-pix-kind="signal" aria-pressed="'+(kind==='signal')+'">Pagar sinal</button><button type="button" class="btn smallbtn" data-pix-kind="full" aria-pressed="'+(kind==='full')+'">Pagar valor integral</button></div><strong>'+e(kind==='full'?'Valor integral: ':'Sinal: ')+e(money(result.amount))+'</strong><p>Confira o recebedor '+e(result.name)+' e o valor no aplicativo bancário. O pagamento será conferido pelo estúdio. Não reutilize códigos antigos.</p><img class="pix-qr" alt="QR Code Pix" src="'+e(qr.createDataURL(5,20))+'"><label>Pix copia e cola<textarea rows="4" readonly>'+e(code)+'</textarea></label><button type="button" class="btn smallbtn" data-copy>Copiar código</button><p class="small muted">Se já pagou, não pague novamente.</p></div>';
       target.querySelectorAll("[data-pix-kind]").forEach(el=>el.onclick=action(el,()=>renderPix(el.dataset.pixKind)));
       target.querySelector("[data-copy]").onclick=async()=>{const field=target.querySelector("textarea");try{await navigator.clipboard.writeText(field.value);msg("Código copiado.")}catch{field.focus();field.select();msg("Selecione e copie o código.")}};
     };
     await renderPix("signal",choice);
   }));
   panel.querySelectorAll("[data-reschedule]").forEach(b=>b.onclick=()=>{
     if(busy)return;
     const target=details(panel,b.dataset.reschedule);if(!target)return;
     const aid=b.dataset.reschedule,row=data.appointments.find(x=>x.id===aid);
     target.innerHTML='<form><div class="field"><label>Nova data<input type="date" name="date" min="'+e(catalog.today)+'" required></label></div><button class="btn smallbtn" type="submit">Consultar novos horários</button></form><div data-slots></div><p class="small muted">Alterações com pelo menos '+e(row?.cancel_notice_hours??24)+' horas de antecedência são confirmadas automaticamente. Fora do prazo, seu horário original continua reservado até a autorização de Raquel.</p>'+(!row?.can_cancel_direct?studioWhatsApp():'');
     const f=target.querySelector("form"),slots=target.querySelector("[data-slots]");
     f.onchange=()=>{slots.innerHTML=""};
     f.onsubmit=ev=>{ev.preventDefault();const d=new FormData(f).get("date");lock(f,async()=>{
       slots.innerHTML="";try{const q=await api.rpc("change_slots",{appointment_id:aid,date:d});
       slots.innerHTML=q.slots.length?'<p><strong>'+e(q.name||'Novo horário')+' · '+e(money(q.price))+' · '+e(q.duration)+' min</strong></p><form><fieldset><legend>Novos horários</legend><div class="slot-options">'+q.slots.map(t=>'<label><input type="radio" name="time" value="'+e(t)+'" required>'+e(t)+((q.recommended||[]).includes(t)?'<small class="slot-recommended">Recomendado</small>':'')+'</label>').join("")+'</div></fieldset><button class="btn primary smallbtn" type="submit">Solicitar reagendamento</button></form>':'<p class="muted">Nenhuma vaga compatível.</p>';
       const change=slots.querySelector("form");if(change)change.onsubmit=event=>{event.preventDefault();const time=new FormData(change).get("time");lock(change,async()=>{
         if(!confirm("Confirmar alteração para "+date(d)+" às "+time+" por "+money(q.price)+" · "+q.duration+" min?"))return;const result=await api.rpc("change_request",{appointment_id:aid,kind:"reschedule",date:d,time,confirmed_price:q.price,confirmed_duration:q.duration});await refreshCustomerHistory();msg(result.status==="Aprovado"?"Reagendamento confirmado.":"Pedido pendente de autorização. O horário antigo continua reservado.");
       })};
       }catch(err){slots.textContent=err.message;}
     })};
   });
 }
 function studioWhatsApp(){const phone=String(catalog?.content?.phone||"").replace(/\D/g,"");return /^55\d{10,11}$/.test(phone)?'<a class="btn smallbtn" href="https://wa.me/'+e(phone)+'" target="_blank" rel="noopener noreferrer">Falar com Raquel pelo WhatsApp</a>':"";}
 function rulesMarkup(value,expanded=false){const sections=[];let title="Regras gerais",lines=[];for(const line of String(value||"").split("\n")){if(/^#\s+/.test(line)){if(lines.some(l=>l.trim()))sections.push({title,text:lines.join("\n")});title=line.replace(/^#\s+/,"").trim();lines=[];}else lines.push(line);}if(lines.some(l=>l.trim()))sections.push({title,text:lines.join("\n")});return sections.length?sections.map((r,i)=>'<details class="service-photo-disclosure"'+(expanded?' open':'')+'><summary>'+e(r.title)+'</summary><p class="editorial-copy">'+e(r.text)+'</p></details>').join(""):'<p class="muted">Nenhuma regra publicada no momento. Consulte o estúdio.</p>';}
 const safeHttps=value=>{try{const u=new URL(String(value||""));return u.protocol==="https:"&&!u.username&&!u.password?u.href:""}catch{return ""}};
 const publicImage=(value,alt,cls="")=>safeHttps(value)?'<img class="'+e(cls)+'" src="'+e(safeHttps(value))+'" alt="'+e(alt)+'" loading="lazy" referrerpolicy="no-referrer">':"";

 document.addEventListener?.("click",event=>{
   const trigger=event.target.closest?.(".inspiration-zoom, #customer-inspirations .reference-photo, #customer-inspirations .editorial-image");
   const img=trigger?.matches("img")?trigger:trigger?.querySelector("img");
   if(!img)return;
   const dialog=document.createElement("dialog");dialog.className="inspiration-viewer";
   const close=document.createElement("button");close.type="button";close.className="btn";close.textContent="Fechar foto";
   const enlarged=document.createElement("img");enlarged.src=img.currentSrc||img.src;enlarged.alt=img.alt;
   dialog.append(close,enlarged);document.body.append(dialog);
   close.onclick=()=>dialog.close();dialog.addEventListener("close",()=>{dialog.remove();trigger.focus?.()},{once:true});
   dialog.showModal();
 });
 function studioContent(c){
   const groups={courses:"Cursos e workshops"};
   const links=(Array.isArray(c.media)?c.media:[]).filter(x=>x&&groups[x.type]);
   const contactRows=[['Profissional',c.professional],['WhatsApp',c.phone],['E-mail',c.email],['Endereço',c.address]].filter(([,value])=>value);
   const periods=row=>row?.enabled?(Array.isArray(row.periods)&&row.periods.length?row.periods.map(r=>r.start+' – '+r.end).join(' / '):[row.start,row.end].filter(Boolean).join(' – ')):'Fechado';
   const days=['Domingo','Segunda','Terça','Quarta','Quinta','Sexta','Sábado'];
   const weekly=c.weekly_hours&&typeof c.weekly_hours==='object'?[1,2,3,4,5,6,0].map(i=>'<div class="studio-hours-line"><span>'+days[i]+'</span><strong>'+e(periods(c.weekly_hours[i]))+'</strong></div>').join(''):'<p>'+e([c.days,c.start&&c.end?c.start+' – '+c.end:''].filter(Boolean).join(' · ')||'Consulte o estúdio.')+'</p>';
   const specials=(Array.isArray(c.special_hours)?c.special_hours:[]).filter(r=>r?.enabled&&/^\d{4}-\d{2}-\d{2}$/.test(r.date));
   const hours='<div class="studio-hours-grid"><section class="studio-hours-block"><h3>Horários de funcionamento</h3>'+weekly+'</section><section class="studio-hours-block studio-special-hours"><h3>Horários especiais</h3>'+(specials.length?specials.map(r=>'<div class="studio-hours-line"><span>'+e(date(r.date))+'</span><strong>'+e(periods(r))+'</strong></div>').join(''):'<p class="muted">Nenhum horário especial liberado no momento.</p>')+'</section></div>';
   const whatsapp=window.PintartPhone.whatsappUrl(c.phone);
   const contactValue=(label,value)=>label==='Endereço'?'<a class="studio-map-link" href="https://www.google.com/maps/search/?api=1&amp;query='+e(encodeURIComponent(value))+'" target="_blank" rel="noopener noreferrer">'+e(value)+' <span>Abrir no mapa ↗</span></a>':label==='WhatsApp'&&whatsapp?'<a class="studio-map-link" href="'+e(whatsapp)+'" target="_blank" rel="noopener noreferrer">'+e(window.PintartPhone.displayPhone(value))+' <span>Conversar no WhatsApp ↗</span></a>':label==='WhatsApp'?e(window.PintartPhone.displayPhone(value)):e(value);
   const pix=c.pix?'<div class="studio-pix"><h3>Pagamento via Pix</h3><label for="studio-pix">Chave Pix</label><div class="studio-pix-row"><input id="studio-pix" type="text" readonly value="'+e(window.PintartPhone.displayPix(c.pix))+'"><button class="btn smallbtn" type="button" data-copy-studio-pix>Copiar chave</button></div><p class="small"><strong>Banco:</strong> '+e(c.pix_bank||'Banco Itaú Unibanco S.A.')+'</p>'+(c.pix_name?'<p class="small muted">Titular: '+e(c.pix_name)+'</p>':'')+'<p class="small muted">Confira o recebedor no aplicativo do banco e o valor com o estúdio antes de pagar.</p></div>':'';
   return '<section class="card panel" id="customer-about" hidden><h2>Sobre o estúdio</h2>'+
   (c.about?'<p class="editorial-copy">'+e(c.about)+'</p>':'')+
   (contactRows.length?'<dl class="studio-contact">'+contactRows.map(([label,value])=>'<div><dt>'+e(label)+'</dt><dd>'+contactValue(label,value)+'</dd></div>').join('')+'</dl>':'')+
   hours+pix+(c.additional?customerTopic('studio-additional','Informações adicionais','<p class="editorial-copy">'+e(c.additional)+'</p>'):'')+
   Object.entries(groups).map(([type,label])=>{const entries=links.filter(x=>x.type===type);
     return entries.length?customerTopic('studio-'+type,label,'<div class="editorial-grid">'+entries.map(x=>'<article class="editorial-item">'+publicImage(x.image,x.title,"editorial-image")+(x.category?'<p class="small muted">'+e(x.category)+'</p>':'')+'<h3>'+e(x.title)+'</h3><p class="editorial-copy">'+e(x.description)+'</p>'+(safeHttps(x.url)?'<a class="btn smallbtn" rel="noopener noreferrer" target="_blank" href="'+e(safeHttps(x.url))+'">Saiba mais</a>':'')+'</article>').join('')+'</div>'):'';
   }).join('')+'</section>';
 }
 function bindStudioPixCopy(){
   const copyPix=root.querySelector('[data-copy-studio-pix]');
   if(copyPix)copyPix.onclick=async()=>{const field=root.querySelector('#studio-pix');try{await navigator.clipboard.writeText(StudioPix.key(catalog.content.pix));msg("Chave Pix copiada.")}catch{const raw=String(catalog.content.pix||"");field.value=raw;field.focus();field.select();msg("Selecione e copie a chave Pix.");field.addEventListener("blur",()=>{field.value=window.PintartPhone.displayPix(raw)},{once:true})}};
 }
 async function refreshStudioAbout(){
   const previous=root.querySelector("#customer-about");
   if(!previous||previous.hidden)return;
   const fresh=await api.rpc("catalog");
   if(!previous.isConnected||previous.hidden||!fresh?.content)return;
   catalog.content=fresh.content;
   if(Array.isArray(fresh.open_months))catalog.open_months=fresh.open_months;
   previous.outerHTML=studioContent(fresh.content);
   const current=root.querySelector("#customer-about");if(current)current.hidden=false;
   bindStudioPixCopy();
 }
 function productContent(c){
   const products=(c.media||[]).filter(x=>x.type==='products');
   const cats=[...new Set(products.map(x=>x.category||'Outros'))];
   return '<section class="card panel" id="customer-products" hidden><div class="actions overview-head"><h2>Produtos recomendados</h2><label>Categoria <select id="product-category"><option value="">Todas</option>'+cats.map(x=>'<option>'+e(x)+'</option>').join('')+'</select></label></div><p class="small muted">Seleção de produtos da profissional. Os links podem gerar comissão para o estúdio.</p><div class="editorial-grid">'+products.map(x=>'<article class="editorial-item" data-product-card="'+e(x.id)+'" data-product-category="'+e(x.category||'Outros')+'">'+publicImage(x.image,x.title,'editorial-image')+'<p class="small muted">'+e(x.category||'Outros')+'</p><h3>'+e(x.title)+'</h3><p class="editorial-copy">'+e(x.description)+'</p>'+(safeHttps(x.url)?'<a class="btn smallbtn primary" data-product-click="'+e(x.id)+'" href="'+e(safeHttps(x.url))+'" target="_blank" rel="noopener noreferrer sponsored">Ver produto</a>':'')+'</article>').join('')+'</div></section>';
 }
 function bindProducts(){
   const target=root.querySelector('#customer-products');if(!target||target.hidden)return;
   const cards=[...target.querySelectorAll('[data-product-card]')],selector=target.querySelector('#product-category');
   const src=(new URLSearchParams(location.search).get('utm_source')||document.referrer||'').toLowerCase();
   const origin=/instagram/.test(src)?'instagram':/whatsapp|wa\.me/.test(src)?'whatsapp':src?'other':'direct';
   const record=(key,event)=>{const k=event+':'+key;if(productSeen.has(k))return;productSeen.add(k);api.rpc('product_event',{product_id:key,event,origin}).catch(()=>productSeen.delete(k))};
   const watch=()=>{if(selector)for(const node of cards)node.hidden=!!selector.value&&node.dataset.productCategory!==selector.value;productObserver?.disconnect();
     const visible=cards.filter(x=>!x.hidden);
     if('IntersectionObserver' in window){productObserver=new IntersectionObserver(entries=>{for(const x of entries)if(x.isIntersecting){productObserver.unobserve(x.target);record(x.target.dataset.productCard,'view')}},{threshold:.15});visible.forEach(x=>productObserver.observe(x))}
     else visible.forEach(x=>record(x.dataset.productCard,'view'));
   };
   if(selector)selector.onchange=watch;target.querySelectorAll('[data-product-click]').forEach(a=>a.onclick=()=>{record(a.dataset.productClick,'view');record(a.dataset.productClick,'click')});watch();
 }
 let activeAcademy=null;
 function academyVerifyPage(){
   root.innerHTML='<div class="auth-wrap"><section class="auth-card"><img class="official-login-logo" src="./logo-pintart.webp" alt="Pintart Esmalteria"><h1>Validar certificado de curso</h1><p class="muted">Confira a autenticidade de um certificado emitido nos cursos da Pintart. Informe o código e o nome que constam no documento. O código de aluna (PTA) é utilizado na Área da aluna.</p><form id="verify-cert"><div class="field"><label for="cert-code">Código de validação</label><input id="cert-code" name="code" maxlength="36" required></div><div class="field"><label for="cert-name">Nome completo conforme certificado</label><input id="cert-name" name="student" maxlength="200" required></div><button class="btn primary" type="submit">Validar</button><button class="btn" id="verify-back" type="button">Voltar</button></form><div id="customer-message" role="status"></div><div id="certificate-result"></div></section></div>';
   root.querySelector("#verify-back").onclick=()=>{history.replaceState(null,"",location.pathname);loginPage()};
   const form=root.querySelector("#verify-cert");
   form.onsubmit=ev=>{ev.preventDefault();const f=new FormData(form);lock(form,async()=>{
     if(/^PTA-/i.test(f.get("code").trim())){
       const output=root.querySelector("#certificate-result");
       output.innerHTML='<p class="muted">Este é um código de aluna, não um código de certificado. Use a Área da aluna para entrar no curso.</p><button class="btn" type="button" id="student-from-cert">Área da aluna</button>';
       output.querySelector("#student-from-cert").onclick=()=>openStudentLogin();return;
     }
     const result=await api.academy("verify",{code:f.get("code").trim(),student:f.get("student").trim()});
     root.querySelector("#certificate-result").innerHTML=result.valid?'<div class="callout"><strong>Certificado válido</strong><p>'+e(result.course)+'</p><p>'+e(result.hours)+' h · '+e(date(result.issued_on))+'</p></div>':'<p class="muted">Certificado não localizado. Confira o código e o nome completo.</p>';
   })};
 }
 const academyProgress=(p)=>'<div class="academy-progress"><progress max="100" value="'+e(Number(p.percent)||0)+'" aria-label="Progresso"></progress><strong>'+e(Number(p.percent)||0)+'%</strong></div><p class="small muted">'+e(p.done)+' de '+e(p.total)+' aulas obrigatórias concluídas</p>';
 async function loadAcademy(){
   const target=root.querySelector("#customer-academy");if(!target)return;activeAcademy=null;
   target.innerHTML='<h2>Meus cursos</h2><p class="muted">Carregando…</p>';
   try{
     const rows=await api.academy("list");if(!target.isConnected||target.hidden)return;
     if(!Array.isArray(rows)||!rows.length){target.innerHTML='<h2>Meus cursos</h2><p class="muted">Nenhum curso liberado no momento. Fale com a Raquel para conferir sua matrícula.</p>';const tab=root.querySelector('[data-customer-tab="academy"]');if(tab)tab.hidden=true;root.querySelector('[data-customer-tab="overview"]')?.click();msg("Nenhum curso liberado no momento.");return;}
     target.innerHTML='<h2>Meus cursos</h2><p class="small muted">Código de aluna: <strong>'+e(rows[0].student_code||"")+'</strong></p>'+(rows.length?'<div class="academy-courses">'+rows.map(c=>'<article class="academy-course-tile"><h3>'+e(c.title)+'</h3><p class="editorial-copy">'+e(c.description)+'</p><p>'+e(c.hours)+' h</p>'+academyProgress(c.progress)+'<button class="btn primary" data-academy-course="'+e(c.id)+'">Acessar curso</button></article>').join("")+'</div>':'<p class="muted">Você ainda não possui cursos liberados. Consulte a profissional para obter acesso.</p>');
     target.querySelectorAll("[data-academy-course]").forEach(b=>b.onclick=()=>academyOpen(b.dataset.academyCourse));
   }catch(err){if(target.isConnected&&!target.hidden){target.innerHTML='<h2>Meus cursos</h2><p class="muted">'+e(err.message)+'</p><button class="btn" data-academy-retry>Atualizar</button>';target.querySelector("[data-academy-retry]").onclick=()=>loadAcademy();msg(err.message)}}
 }
 async function academyWork(fn){if(busy)return;busy=true;try{await fn()}catch(err){msg(err.message)}finally{busy=false}}
 async function academyOpen(cid,resume=false){
   await academyWork(async()=>{
     const c=await api.academy("detail",{course:cid});activeAcademy=c;
     const target=root.querySelector("#customer-academy");if(!target||target.hidden)return;
     academyCourseMarkup(c);
     if(resume&&c.modules.some(m=>m.lessons.some(l=>l.id===c.last_lesson)))await academyShowLesson(c.last_lesson);
   });
 }
 function academyCourseMarkup(c){
   const target=root.querySelector("#customer-academy");if(!target||target.hidden)return;
   const canResume=c.modules.some(m=>m.lessons.some(l=>l.id===c.last_lesson));
   target.innerHTML='<div class="actions"><button class="btn" data-academy-back>Meus cursos</button>'+(c.support_url?'<a class="btn" href="'+e(window.StudioAcademy.group(c.support_url))+'" target="_blank" rel="noopener noreferrer">Grupo de suporte</a>':'')+'</div><h2>'+e(c.title)+'</h2><p class="editorial-copy">'+e(c.description)+'</p>'+academyProgress(c.progress)+
     '<div id="academy-cert">'+academyCertMarkup(c)+'</div>'+(canResume?'<button class="btn primary" data-academy-lesson="'+e(c.last_lesson)+'">Retomar última aula</button>':'')+
     '<div class="academy-study"><aside class="academy-curriculum" aria-label="Módulos">'+(c.modules.length?c.modules.map(m=>'<section class="academy-module"><h3>'+e(m.title)+'</h3><progress max="100" value="'+window.StudioAcademy.percent(m.lessons)+'" aria-label="Progresso do módulo"></progress>'+m.lessons.map(l=>'<button class="btn academy-lesson-btn" data-academy-lesson="'+e(l.id)+'">'+(l.completed?'✓ ':'')+e(l.title)+(l.required?'':' · Opcional')+'</button>').join("")+'</section>').join(""):'<p class="muted">Nenhuma aula disponível.</p>')+'</aside><div id="academy-lesson"><p class="muted">Selecione uma aula.</p></div></div>';
   target.querySelector("[data-academy-back]").onclick=()=>{if(!busy)loadAcademy()};
   target.querySelectorAll("[data-academy-lesson]").forEach(b=>b.onclick=()=>academyWork(()=>academyShowLesson(b.dataset.academyLesson)));
   academyBindCert(c);
 }
 function academyCertMarkup(c){
   if(!c.certificate&&Number(c.progress?.total)===0)return '<p class="small muted">Este curso ainda não tem aulas obrigatórias disponíveis. A conclusão ficará disponível quando a instrutora publicar uma aula obrigatória.</p>';
   return c.certificate?'<div class="callout"><strong>Seu certificado está disponível!</strong><p>Baixe o PDF emitido em seu nome. O e-mail é enviado aos endereços cadastrados com autorização de notificações.</p><p>Código de validação: <strong>'+e(c.certificate.code)+'</strong></p><button class="btn primary" data-academy-certificate>Baixar certificado PDF</button></div>':'<p class="small muted">Certificado e código de validação liberados somente após concluir 100% das aulas obrigatórias.</p>';
 }
 function academyBindCert(c){
   const target=root.querySelector("[data-academy-certificate]");
   if(target)target.onclick=()=>{try{window.StudioAcademy.download(window.StudioAcademy.certificate(c.certificate),"Certificado "+c.title)}catch(err){msg(err.message)}};
 }
 async function academyShowLesson(lid){
   const c=activeAcademy;if(!c)return;
   const l=await api.academy("lesson",{course:c.id,lesson:lid});
   if(activeAcademy!==c)return;
   const target=root.querySelector("#academy-lesson");if(!target)return;
   c.last_lesson=l.id;
   const video=l.video?window.StudioAcademy.video(l.video):"";
   target.innerHTML='<article><h2>'+e(l.title)+'</h2>'+(video?'<div class="academy-video"><iframe src="'+e(video)+'" title="'+e(l.title)+'" loading="lazy" referrerpolicy="strict-origin-when-cross-origin" allow="accelerometer; autoplay; encrypted-media; picture-in-picture; fullscreen" allowfullscreen></iframe></div>':'')+'<p class="editorial-copy">'+e(l.description)+'</p><button class="btn primary" data-academy-complete '+(l.completed?'disabled':'')+'>'+(l.completed?'✓ Aula concluída':'Marcar como concluída')+'</button>'+
   '<h3>Materiais complementares</h3>'+(l.materials.length?l.materials.map(m=>'<button class="btn academy-material-btn" data-academy-download="'+e(m.id)+'">'+e(m.title)+' · PDF ('+Math.ceil(m.size/1000)+' KB)</button>').join(""):'<p class="small muted">Nenhum material disponível.</p>')+
   '<h3>Dúvidas e comentários</h3>'+(l.comments.map(q=>'<div class="academy-comment"><strong>'+e(q.mine?'Você':q.author)+'</strong>'+(q.mine&&q.status!=="published"?'<span class="small muted"> · '+(q.status==="pending"?'Aguardando moderação':'Oculto')+'</span>':'')+'<p>'+e(q.body)+'</p>'+(q.reply?'<div class="academy-reply"><strong>Resposta da instrutora</strong><p>'+e(q.reply)+'</p></div>':'')+'</div>').join(""))+
   '<form id="academy-comment-form"><div class="field"><label for="academy-comment">Enviar uma dúvida</label><textarea id="academy-comment" name="body" maxlength="1500" required></textarea><small class="muted">Não inclua dados pessoais. O comentário será revisado antes de ser publicado às outras alunas.</small></div><button class="btn" type="submit">Enviar</button></form></article>';
   target.querySelector("[data-academy-complete]").onclick=()=>academyWork(async()=>{
     const r=await api.academy("complete",{course:c.id,lesson:l.id});
     const fresh=await api.academy("detail",{course:c.id});activeAcademy=fresh;academyCourseMarkup(fresh);await academyShowLesson(l.id);
     msg(r.certificate?"Parabéns! Você concluiu o curso. Seu certificado está disponível.":"Aula concluída. Progresso salvo.");
   });
   target.querySelectorAll("[data-academy-download]").forEach(b=>b.onclick=()=>academyWork(async()=>{
     const r=await api.academy("download",{course:c.id,lesson:l.id,id:b.dataset.academyDownload});window.StudioAcademy.download(window.StudioAcademy.pdfBytes(r.pdf),r.title);
   }));
   const form=target.querySelector("#academy-comment-form");
   form.onsubmit=ev=>{ev.preventDefault();const f=new FormData(form);lock(form,async()=>{await api.academy("comment",{course:c.id,lesson:l.id,body:f.get("body")});await academyShowLesson(l.id);msg("Dúvida enviada para moderação.")})};
 }
 function portalEditorial(c){
   return (Array.isArray(c.notices)?c.notices:[]).map(n=>'<div class="portal-notice" role="status"><strong>'+e(n.name)+'</strong><p class="editorial-copy">'+e(n.text)+'</p></div>').join('')+
   '<nav class="customer-tabs" aria-label="Área da cliente">'+[["overview","Visão geral"],["notifications","Notificações"],["services","Serviços"],["booking","Agenda"],["finance","Meus pagamentos"],["inspirations","Inspirações"],["academy","Meus cursos"],...((c.media||[]).some(x=>x.type==="products")?[["products","Vitrine"]]:[]),["profile","Meu perfil"],["rules","Regras do estúdio"],["about","Sobre o estúdio"]].map(([key,label])=>'<button class="btn'+(key==='overview'?' primary':'')+'" type="button" data-customer-tab="'+key+'"'+(key==='academy'?' hidden':'')+(key==='overview'?' aria-current="page"':'')+'>'+label+'</button>').join('')+'</nav>';
 }
 const workspaceSections={overview:"#customer-overview",notifications:"#customer-notifications",services:"#customer-services",booking:".customer-grid",finance:"#customer-finance",inspirations:"#customer-inspirations",academy:"#customer-academy",products:"#customer-products",profile:"#customer-profile",rules:"#customer-rules",about:"#customer-about"};
 function bindEditorialTabs(onBooking){
   const tabs=root.querySelectorAll("[data-customer-tab]");
   tabs.forEach(btn=>btn.onclick=event=>{if(busy)return;const tab=btn.dataset.customerTab;
     Object.entries(workspaceSections).forEach(([k,sel])=>{const section=root.querySelector(sel);if(section)section.hidden=k!==tab});
     tabs.forEach(b=>{const active=b===btn;b.classList.toggle("primary",active);if(active)b.setAttribute("aria-current","page");else b.removeAttribute("aria-current")});
     msg("");
     if(tab!=="products")productObserver?.disconnect();if(tab!=="academy"){activeAcademy=null;const a=root.querySelector("#customer-academy");if(a)a.innerHTML="";}
     const fn={overview:loadOverview,notifications:loadCustomerNotices,profile:loadProfile,finance:()=>loadFinancialHistory(),services:loadServices,inspirations:loadInspirations,academy:loadAcademy,booking:async()=>{await refreshCustomerHistory();await onBooking?.()},products:async()=>bindProducts(),about:refreshStudioAbout}[tab];
     if(fn)fn().catch(err=>msg(err.message));
     // Apenas o toque/clique direto na aba Agenda: o fluxo vindo de serviços e inspirações conserva o foco do formulário.
     if(tab==="booking"&&event?.isTrusted&&window.matchMedia("(max-width: 720px)").matches){
       root.querySelector(".booking-paths")?.scrollIntoView({block:"start",behavior:"auto"});
     }
   });
 }
 function relationshipMarkup(data){
   const rows=Array.isArray(data.rows)?data.rows:[];
   return '<div class="actions overview-head"><h2>Suas notificações</h2><button type="button" class="btn smallbtn" data-notice-refresh>Atualizar</button>'+(data.unread?'<button class="btn smallbtn" data-notice-read-all>Marcar todas como lidas</button>':'')+'</div><p class="small muted">Mensagens do estúdio para o seu perfil. Ofertas de encaixe têm prazo de resposta; abrir um aviso não confirma um agendamento.</p><div class="customer-list">'+(rows.length?rows.map(n=>'<article class="customer-record"><div><strong>'+e(n.title)+'</strong>'+(n.read_at?'':' <span class="status amber">Nova</span>')+'<p>'+e(n.message)+'</p>'+(n.kind==='wait_offer'?'<p class="small muted">Responder até '+e(new Date(n.expires_at).toLocaleString('pt-BR',{timeZone:'America/Sao_Paulo'}))+'</p>':'')+'<div class="actions"><button type="button" class="btn smallbtn" data-notice-tab="'+e(n.tab==='booking'?'booking':'overview')+'">'+(n.tab==='booking'?'Ir à agenda':'Ver visão geral')+'</button>'+(!n.read_at?'<button type="button" class="btn smallbtn" data-notice-read="'+e(n.id)+'">Marcar como lida</button>':'')+'</div></div></article>').join(""):'<p class="muted">Não há notificações ativas.</p>')+'</div>';
 }
 function customerNoticeBadge(result){
   const tab=root.querySelector('[data-customer-tab="notifications"]');if(tab)tab.textContent='Notificações'+(result.unread?' ('+Number(result.unread)+')':'');
 }
 async function loadCustomerNotices(action='list',args={}){
   const target=root.querySelector("#customer-notifications");if(!target)return;
   if(action==='list')target.innerHTML='<p class="muted">Carregando notificações…</p>';
   try{
     const data=await api.relationship(action,args);if(!target.isConnected)return;
     customerNoticeBadge(data);target.innerHTML=relationshipMarkup(data);
     target.querySelector('[data-notice-refresh]').onclick=()=>loadCustomerNotices();
     const all=target.querySelector('[data-notice-read-all]');if(all)all.onclick=()=>loadCustomerNotices('read_all');
     target.querySelectorAll('[data-notice-read]').forEach(b=>b.onclick=()=>{b.disabled=true;loadCustomerNotices('read',{id:b.dataset.noticeRead})});
     target.querySelectorAll('[data-notice-tab]').forEach(b=>b.onclick=()=>root.querySelector('[data-customer-tab="'+b.dataset.noticeTab+'"]')?.click());
   }catch(err){if(target.isConnected){target.innerHTML='<p>'+e(err.message)+'</p><button class="btn smallbtn" data-notice-refresh>Tentar novamente</button>';target.querySelector('[data-notice-refresh]').onclick=()=>loadCustomerNotices();msg(err.message)}}
 }
 function overviewShortcuts(){
   const items=[
     ["booking","Agendar horário","Escolha seu próximo cuidado","calendar"],
     ["services","Serviços","Veja opções, valores e duração","sparkle"],
     ["inspirations","Inspirações","Encontre sua próxima referência","heart"],
     ["notifications","Notificações","Acompanhe os avisos do estúdio","bell"],
     ["finance","Meus pagamentos","Veja seu histórico e valores pendentes","wallet"]
   ];
   return '<div class="overview-shortcut-grid">'+items.map(([tab,title,desc,icon])=>'<button type="button" class="overview-shortcut '+(tab==="booking"?"overview-shortcut-primary":"")+'" data-overview-tab="'+tab+'"><span class="overview-shortcut-icon" aria-hidden="true">'+overviewIcon(icon)+'</span><span class="overview-shortcut-copy"><strong>'+title+'</strong><small>'+desc+'</small></span><span class="overview-arrow" aria-hidden="true">›</span></button>').join("")+'</div>';
 }
 function overviewIcon(name){
   const shapes={calendar:'<rect x="3" y="5" width="18" height="16" rx="3"/><path d="M16 3v4M8 3v4M3 10h18m-13 5h3m3 0h2"/>',sparkle:'<path d="m12 3 2.5 6.5L21 12l-6.5 2.5L12 21l-2.5-6.5L3 12l6.5-2.5L12 3ZM19 3v4m-2-2h4"/>',heart:'<path d="M20.6 5.6a5.2 5.2 0 0 0-7.4 0L12 6.8l-1.2-1.2a5.2 5.2 0 0 0-7.4 7.4L12 21l8.6-8a5.2 5.2 0 0 0 0-7.4Z"/>',bell:'<path d="M18 8a6 6 0 0 0-12 0c0 7-3 7-3 9h18c0-2-3-2-3-9M10 21h4"/>',wallet:'<rect x="3" y="5" width="18" height="14" rx="3"/><path d="M21 9h-6a3 3 0 0 0 0 6h6m-6-3h.01"/>',gift:'<rect x="3" y="8" width="18" height="4" rx="1"/><path d="M5 12v9h14v-9M12 8v13m0-13C5 8 5 2 9 3c2 0 3 5 3 5Zm0 0c7 0 7-6 3-5-2 0-3 5-3 5Z"/>'};
   return '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'+(shapes[name]||shapes.calendar)+'</svg>';
 }
 function overviewMarkup(data){
   const appointments=Array.isArray(data.appointments)?data.appointments:[];
   const ordered=appointments.slice().sort((a,b)=>String(a.date+" "+a.time).localeCompare(String(b.date+" "+b.time)));
   return '<div class="overview-section"><div class="overview-section-head"><h2>Próximos atendimentos</h2><button type="button" class="btn smallbtn" data-overview-tab="booking" data-overview-history>Minha agenda</button></div><div class="customer-list overview-appointments">'+(ordered.length?ordered.map(a=>'<article class="overview-appointment"><div class="overview-date"><strong>'+e(String(a.date).split("-")[2]||"")+'</strong><small>'+e(date(a.date))+'</small></div><div class="overview-appointment-info"><strong>'+e(a.service)+'</strong><p>'+e(a.time)+' · '+e(money(a.price))+'</p></div><span class="status '+(a.status==="Confirmado"?"green":"amber")+'">'+e(a.status)+'</span></article>').join(""):'<div class="overview-empty"><span class="overview-shortcut-icon" aria-hidden="true">'+overviewIcon("calendar")+'</span><div><strong>Nenhum atendimento futuro</strong><p class="muted">Agende um horário quando quiser.</p></div></div>')+'</div></div>'+
   '<div class="overview-section"><h2>Meus valores</h2><div class="customer-kpis">'+
    [["Valores em atraso",data.overdue,"debt","wallet"],["Crédito disponível",data.credit,"credit","wallet"],["Cashback",data.cashback,"","gift"]].map(([label,value,cls,icon])=>'<div class="customer-kpi '+cls+'"><span class="overview-kpi-icon" aria-hidden="true">'+overviewIcon(icon)+'</span><p>'+e(label)+'</p><strong>'+e(money(value||0))+'</strong></div>').join("")+'</div>'+
    '<p class="small muted">Crédito e cashback são controles separados. Valores em atraso incluem saldos devedores e recebimentos vencidos; confirme com o estúdio antes de pagar.</p></div>';
 }
 function bindOverviewShortcuts(target){
   target.querySelectorAll("[data-overview-tab]").forEach(button=>button.onclick=()=>{
     if(busy)return;
     const tab=root.querySelector('[data-customer-tab="'+button.dataset.overviewTab+'"]');
     if(!tab||tab.hidden)return;
     tab.click();
     const section=button.hasAttribute("data-overview-history")?root.querySelector("#customer-history"):root.querySelector(workspaceSections[button.dataset.overviewTab]);
     if(section){section.scrollIntoView({block:"start"});section.setAttribute("tabindex","-1");section.focus({preventScroll:true});}
   });
 }
 async function loadWorkspaceSection(target,action,label,retry){
   target.innerHTML='<p class="muted">Carregando '+e(label)+'…</p>';
   try{return await api.workspace(action)}catch(err){
     if(target.isConnected){target.innerHTML='<p>Não foi possível carregar '+e(label)+'.</p><button type="button" class="btn smallbtn" data-workspace-retry>Tentar novamente</button>';target.querySelector('[data-workspace-retry]').onclick=()=>retry().catch(error=>msg(error.message))}
     throw err;
   }
 }
 async function loadOverview(){
   const target=root.querySelector("#customer-overview");if(!target)return;
   target.innerHTML='<div class="overview-head overview-section-head"><h2>Visão geral</h2><button type="button" class="btn smallbtn" data-overview-refresh>Atualizar</button></div>'+overviewShortcuts()+'<div class="overview-details"></div>';
   bindOverviewShortcuts(target);
   target.querySelector("[data-overview-refresh]").onclick=()=>loadOverview().catch(err=>msg(err.message));
   const details=target.querySelector(".overview-details");
   const data=await loadWorkspaceSection(details,"overview","sua visão geral",loadOverview);if(!details.isConnected)return;
   details.innerHTML=overviewMarkup(data);
   bindOverviewShortcuts(details);
 }
 // Render only fields explicitly permitted by the customer-finance RPC.
 function financialHistoryMarkup(data,offset=0){
   const list=(rows,empty)=>Array.isArray(rows)&&rows.length?'<div class="customer-list finance-customer-list">'+rows.map(r=>{
     const paid=r.status==="paid",refund=r.status==="refund",status=paid?"Pago":refund?"Estornado":r.status==="scheduled"?"Agendado":"Pendente";
     const parts=paid&&Array.isArray(r.parts)?r.parts:[],method=(paid||refund)&&r.method?'<p class="small muted">'+e(r.method)+(r.card_kind?' · '+e(r.card_kind):'')+'</p>':'';
     return '<article class="customer-record finance-customer-row"><div><strong>'+e(r.label)+'</strong><p class="small muted">'+e(date(r.day))+'</p>'+method+parts.map(p=>'<p class="small muted">'+e(p.method)+' · '+e(money(p.amount))+'</p>').join('')+'</div><div class="finance-customer-value"><strong>'+e(money(r.amount))+'</strong><span class="status '+(paid?'green':refund?'':'amber')+'">'+status+'</span></div></article>';
   }).join('')+'</div>':'<p class="muted">'+e(empty)+'</p>';
   const total=Number(data.history_count||0);
   return '<div class="overview-section-head"><h2>Meus pagamentos</h2><button type="button" class="btn smallbtn" data-finance-refresh>Atualizar</button></div>'+
    '<div class="customer-kpis finance-customer-kpis">'+[["Total pago",data.paid],["Em aberto",data.pending],["Estornos",data.refunded]].map(([label,val])=>'<div class="customer-kpi"><p>'+label+'</p><strong>'+e(money(val||0))+'</strong></div>').join('')+'</div>'+
    '<p class="small muted">Valores registrados pelo estúdio. Pagamentos ainda não conferidos não aparecem como recebidos.</p>'+
    ((Number(data.manual_debt)>0||Number(data.credit)>0)?'<div class="customer-kpis finance-manual-balances">'+(Number(data.manual_debt)>0?'<div class="customer-kpi"><p>Saldo manual devedor</p><strong>'+e(money(data.manual_debt))+'</strong></div>':'')+(Number(data.credit)>0?'<div class="customer-kpi"><p>Crédito disponível</p><strong>'+e(money(data.credit))+'</strong></div>':'')+'</div><p class="small muted">Saldos manuais separados dos atendimentos e cobranças. Confirme com o estúdio antes de pagar.</p>':'')+
    customerTopic("finance-pending","Valores pendentes",list(data.pending_rows,"Nenhum valor pendente."),{level:3})+
    customerTopic("finance-history","Histórico financeiro",list(data.history,"Nenhum pagamento registrado.")+
      (total>50?'<div class="actions finance-pagination">'+(offset>0?'<button class="btn smallbtn" data-finance-offset="'+Math.max(0,offset-50)+'">Anterior</button>':'')+
      '<span class="small muted">'+(offset+1)+'–'+Math.min(offset+50,total)+' de '+total+'</span>'+(offset+50<total?'<button class="btn smallbtn" data-finance-offset="'+(offset+50)+'">Próxima</button>':'')+'</div>':''),{level:3});
 }
 async function loadFinancialHistory(offset=0){
   const target=root.querySelector("#customer-finance");if(!target)return;
   target.innerHTML='<p class="muted">Carregando seus pagamentos…</p>';
   try{
     const data=await api.workspace("financial_history",{offset});
     if(!target.isConnected)return;
     target.innerHTML=financialHistoryMarkup(data,offset);
     target.querySelector("[data-finance-refresh]").onclick=()=>loadFinancialHistory(offset);
     target.querySelectorAll("[data-finance-offset]").forEach(b=>b.onclick=()=>loadFinancialHistory(Number(b.dataset.financeOffset)));
   }catch(err){
     if(target.isConnected){target.innerHTML='<h2>Meus pagamentos</h2><p>Não foi possível carregar os pagamentos.</p><button class="btn" data-finance-retry>Tentar novamente</button>';target.querySelector("[data-finance-retry]").onclick=()=>loadFinancialHistory(offset);}
     msg(err.message);
   }
 }
 function profileMarkup(data){
   const p=data.pending||data;
   const field=(name,label,val,type="text",attr="")=>'<div class="field"><label for="profile-'+name+'">'+label+'</label><input id="profile-'+name+'" name="'+name+'" type="'+type+'" value="'+e(window.PintartPhone.displayField(name,val,type))+'" '+attr+'></div>';
   return '<h2>Meu perfil</h2>'+(data.pending?'<div class="callout info">Alterações de cadastro aguardando aprovação da Raquel. Continue usando os dados atuais para entrar.</div>':'')+
   '<form id="personal-profile"><div class="profile-grid">'+field("name","Nome completo",p.name,"text",'required maxlength="120" autocomplete="name"')+
   field("cpf","CPF"+(data.cpf?' (cadastrado: '+e(data.cpf)+')':''),"","text",'inputmode="numeric" maxlength="14" placeholder="000.000.000-00"')+
   field("birth","Data de nascimento",p.birth,"date",'required min="1900-01-01" max="'+e(catalog.today)+'" autocomplete="bday"')+
   field("email","E-mail",p.email,"email",'maxlength="254" autocomplete="email"')+
   field("phone","Telefone / WhatsApp (+55 e DDD)",p.phone,"tel",'required maxlength="30" autocomplete="tel"')+'</div>'+
   '<p class="small muted">O CPF fica mascarado no portal. Deixe em branco para manter o CPF cadastrado. Alterações no nome, telefone, nascimento e e-mail precisam de confirmação pelo estúdio.</p>'+
   customerTopic('emergency-contact','Contato de emergência','<div class="profile-grid">'+field("emergency_name","Nome do contato",data.emergency_name,"text",'maxlength="120"')+field("emergency_phone","Telefone do contato (+55 e DDD)",data.emergency_phone,"tel",'maxlength="30" placeholder="+55 (47) 99999-9999"')+'</div><p class="small muted">Informe apenas alguém que concorda em ser seu contato de emergência.</p>',{level:3})+'<button type="submit" class="btn primary">Salvar meu perfil</button></form>';
 }
 async function loadProfile(){
   const target=root.querySelector("#customer-profile");if(!target)return;
   const data=await loadWorkspaceSection(target,"profile","seu perfil",loadProfile);if(!target.isConnected)return;
   target.innerHTML=profileMarkup(data);const f=target.querySelector("form");phoneInput(f);
   f.elements.emergency_phone.addEventListener("blur",()=>{try{if(f.elements.emergency_phone.value)f.elements.emergency_phone.value=window.PintartPhone.displayPhone(f.elements.emergency_phone.value)}catch{}});
   f.onsubmit=ev=>{ev.preventDefault();const payload=Object.fromEntries(new FormData(f));lock(f,async()=>{payload.phone=window.PintartPhone.normalize(payload.phone,true);if(payload.emergency_phone)payload.emergency_phone=window.PintartPhone.normalize(payload.emergency_phone,true);const result=await api.workspace("profile_save",payload);await loadProfile();msg(result.pending?"Perfil salvo. As alterações de identificação aguardam aprovação.":"Perfil atualizado.")})};
 }
 // The public catalog and booking use the very same service and photo IDs.
 let serviceSaved=null, selectedEditorial=null;
 function servicePhotos(service){
   return (Array.isArray(service?.photos)?service.photos:[]).filter(p=>p&&p.id&&safeHttps(p.image));
 }
 const publicServices=()=> (catalog.services||[]).filter(s=>!s.addon_only);
 const categoryOf=s=>String(s.category||"").trim()||"Sem categoria";
 function serviceGroups(services){
   const groups=new Map();
   for(const service of services){const category=categoryOf(service);if(!groups.has(category))groups.set(category,[]);groups.get(category).push(service);}
   return groups;
 }
 function categoryOptions(groups,placeholder){return '<option value="">'+e(placeholder)+'</option>'+Array.from(groups.keys(),c=>'<option value="'+e(c)+'">'+e(c)+'</option>').join("");}
 function bookingCategoryFields(){
   return '<div class="field"><label for="booking-category">Categoria</label><select id="booking-category" name="category" required>'+categoryOptions(serviceGroups(publicServices()),"Escolha a categoria")+'</select></div><div class="field" id="booking-service-field" hidden><label for="service">Serviço</label><select id="service" name="service" required disabled><option value="">Escolha o serviço</option></select></div>';
 }
 function syncBookingCategory(f,serviceId,reset=false){
   const category=f.elements.category,service=f.elements.service;if(!category||!service)return;
   const chosen=publicServices().find(s=>s.id===serviceId),groups=serviceGroups(publicServices());
   if(reset)category.value="";else if(chosen)category.value=categoryOf(chosen);
   const options=groups.get(category.value)||[];
   service.innerHTML='<option value="">Escolha o serviço</option>'+options.map(s=>'<option value="'+e(s.id)+'">'+e(s.name)+' · '+e(money(s.price))+'</option>').join("");
   service.disabled=!options.length;const wrapper=f.querySelector?.("#booking-service-field");if(wrapper)wrapper.hidden=!options.length;
   service.value=options.some(s=>s.id===serviceId)?serviceId:"";
 }
 function catalogServiceMarkup(){
   const services=publicServices();
   const saveButton=p=>{const saved=serviceSaved?.has(p.id);return '<button type="button" class="btn service-save-button" data-save-service-photo="'+e(p.id)+'" data-save="'+(!saved)+'"'+(!serviceSaved?' disabled':'')+'>'+(saved?'Remover dos salvos':'Salvar no meu perfil')+'</button>'};
   const bookingButton=s=>catalog.open?'<button type="button" class="btn primary service-book-button" data-book-service="'+e(s.id)+'">Agendar serviço</button>':'';
   return '<h2>Serviços</h2><p class="muted service-intro">Conheça os procedimentos, valores e exemplos de cada serviço. '+(catalog.open?'Escolha o tipo de unha para ver os procedimentos correspondentes.':'A agenda online está fechada no momento.')+'</p>'+
    (services.length?'<div class="service-category-list">'+Array.from(serviceGroups(services),([category,items])=>'<details class="service-group"><summary><span>'+e(category)+'</span><span class="service-group-arrow" aria-hidden="true">⌄</span></summary><div class="service-group-body">'+'<div class="service-catalog">'+items.map(s=>{
      const photos=servicePhotos(s);
      return '<article class="service-catalog-card"><div class="service-card-heading"><div>'+'<h3>'+e(s.name)+'</h3></div><div class="service-price"><strong>'+e(money(s.price))+'</strong></div></div>'+
        (s.description?'<p class="editorial-copy">'+e(s.description)+'</p>':'')+(s.maximum_days>0?'<p class="small muted">Manutenção até '+e(s.maximum_days)+' dias</p>':s.maintenance_days>0?'<p class="small muted">Prazo de manutenção: '+e(s.maintenance_days)+' dias</p>':'')+
        (photos.length?'<details class="service-photo-disclosure"><summary>Ver fotos ('+photos.length+')</summary><div class="service-photo-grid'+(photos.length===1?' single-photo':'')+'">'+photos.map(p=>'<figure class="service-photo-card">'+publicImage(p.image,p.title||s.name,'editorial-image service-photo')+'<figcaption>'+e(p.title||s.name)+'</figcaption>'+ '<div class="actions service-photo-actions">'+saveButton(p)+'</div></figure>').join('')+'</div></details>':'')+
        '<div class="service-card-footer"><small class="muted">Valor vigente. O preço é confirmado na data escolhida.</small>'+ (catalog.open?'<div class="actions service-actions">'+bookingButton(s)+'</div>':'')+'</div></article>';
    }).join('')+'</div></div></details>').join('')+'</div>':'<p class="muted">Nenhum serviço ativo no momento.</p>');
 }
 function clearBookingReference(){selectedInspiration=null;selectedEditorial=null;}
 function keepReferenceForService(serviceId){
   if(!selectedEditorial||(selectedEditorial.serviceId&&selectedEditorial.serviceId!==serviceId))clearBookingReference();
 }
 function openBooking(serviceId,reference=null){
   if(busy||!catalog.open)return;
   const f=root.querySelector("#customer-booking");
   if(!f)return;
   root.querySelector('[data-customer-tab="booking"]')?.click();
   syncBookingCategory(f,serviceId,!serviceId);
   f.elements.service.value=serviceId||"";
   selectedEditorial=reference;selectedInspiration=reference?.ref||null;
   f.elements.service.dispatchEvent(new Event("change",{bubbles:true}));
   renderServiceExamples();renderBookingAddons();
   (serviceId?f.elements.date:(f.elements.category||f.elements.service)).focus();
 }
 function startServiceBooking(serviceId){
   if(!publicServices().some(s=>s.id===serviceId))return msg("Este serviço não está mais disponível.");
   openBooking(serviceId);
 }
 function inspirationServices(photo){
   if(photo.kind!=="studio")return [];
   if(Array.isArray(photo.inspiration_links))return publicServices().filter(s=>photo.inspiration_links.some(l=>l.serviceId===s.id));
   return publicServices().filter(s=>s.id===photo.service_id||(s.photos||[]).some(p=>p.id===photo.id));
 }
 function inspirationService(photo){return inspirationServices(photo)[0];}
 function inspirationPackage(photo,service){
   const link=Array.isArray(photo.inspiration_links)?photo.inspiration_links.find(x=>x.serviceId===service?.id):null;if(Array.isArray(photo.inspiration_links)&&!link)return null;const rows=link?.addons??photo.inspiration_addons??[];
   if(!Array.isArray(rows)||rows.length>30)return null;
   if(!service)return rows.length?null:{selection:[],price:null,duration:null,items:[]};
   const seen=new Set(),items=[];
   for(const row of rows){
     if(!row||typeof row!=="object")return null;
     const a=(service.addons||[]).find(x=>x.id===row.id),qty=row.qty;
     if(!a||seen.has(row.id)||!Number.isInteger(qty)||qty<1||qty>Math.min(20,Number(a.max_qty)||1))return null;
     seen.add(row.id);items.push({id:a.id,name:a.name,qty,price:Number(a.price),duration:Number(a.duration)});
   }
   const price=Number(service.price)+items.reduce((n,a)=>n+a.price*a.qty,0),duration=Number(service.duration)+items.reduce((n,a)=>n+a.duration*a.qty,0);
   if(!Number.isFinite(price)||!Number.isFinite(duration)||duration>1440)return null;
   return {selection:items.map(a=>({id:a.id,qty:a.qty})),price,duration,items};
 }
 function startInspirationBooking(photo,serviceId){
   if(!photo||busy||!catalog.open)return;
   const service=serviceId?inspirationServices(photo).find(x=>x.id===serviceId):inspirationService(photo);
   if(photo.kind==="studio"&&(photo.service_id||photo.service_example||photo.service_linked||Array.isArray(photo.inspiration_links))&&!service)return msg("O serviço vinculado a esta referência não está mais disponível.");
   if(!publicServices().length)return msg("Nenhum serviço ativo no momento.");
   const combination=inspirationPackage(photo,service);if(!combination)return msg("Os adicionais desta inspiração precisam ser revisados pelo estúdio.");
   const ref=photo.kind==="studio"?photo.id:"upload:"+photo.id;
   openBooking(service?.id,{ref,title:photo.title,serviceId:service?.id||null,addons:combination.selection,locked:photo.kind==="studio"&&!!service,photo});
 }
 function renderServices(){
   const target=root.querySelector("#customer-services");if(!target)return;
   const opened=Array.from(target.querySelectorAll("details"),d=>d.open);
   target.innerHTML=catalogServiceMarkup();target.querySelectorAll("details").forEach((d,i)=>{if(opened[i])d.open=true});
   target.querySelectorAll("[data-book-service]").forEach(b=>b.onclick=()=>startServiceBooking(b.dataset.bookService));
   target.querySelectorAll("[data-save-service-photo]").forEach(b=>b.onclick=async()=>{
     if(busy||!serviceSaved)return;
     const id=b.dataset.saveServicePhoto,save=b.dataset.save==="true";
     busy=true;b.disabled=true;
     try{
       await api.workspace("favorite",{id,kind:"studio",save});
       if(save)serviceSaved.add(id);else serviceSaved.delete(id);
       b.dataset.save=String(!save);b.textContent=save?"Remover dos salvos":"Salvar no meu perfil";
       msg(save?"Referência salva no seu perfil.":"Referência removida dos salvos.");
     }catch(err){msg(err.message)}finally{busy=false;b.disabled=false}
   });
 }
 async function loadServices(){
   const target=root.querySelector("#customer-services");if(!target)return;
   serviceSaved=null;renderServices();
   try{
     const data=await api.workspace("inspirations");if(!target.isConnected)return;
     serviceSaved=new Set((data.favorites||[]).filter(f=>f.kind==="studio").map(f=>f.id));
     if(!target.hidden)renderServices();
   }catch(err){if(target.isConnected&&!target.hidden)msg("O catálogo está disponível, mas não foi possível carregar as referências salvas. Tente abrir Serviços novamente.")}
 }
 const favoriteKey=x=>x.kind+":"+x.id;
 let inspirationCategory="";
 function inspirationMarkup(data){
   const all=[...(data.studio||[]),...(data.shared||[])],saved=new Set((data.favorites||[]).map(favoriteKey));
   const exampleIds=new Set((catalog.services||[]).flatMap(s=>(s.photos||[]).map(p=>p.id)));
   // Keep previously saved references accessible, but do not duplicate service examples in the public album.
   const editorial=all.filter(x=>x.kind!=="studio"||(!x.service_example&&!exampleIds.has(x.id)));
   const photo=x=>x.kind==='studio'?'<button type="button" class="inspiration-zoom" aria-label="Ampliar foto: '+e(x.title)+'">'+publicImage(x.image,x.title,"editorial-image")+'</button>':'<div class="reference-photo" data-private-image="'+e(x.id)+'" role="img" aria-label="'+e(x.title)+'">Carregando foto…</div>';
   const card=(x,category="")=>{
     const linked=inspirationServices(x).filter(s=>!category||categoryOf(s)===category),service=linked[0];
     const combinations=linked.map(s=>({service:s,quote:inspirationPackage(x,s)})).filter(x=>x.quote);
     const linkChoices=combinations.length>1?'<label>Serviço / intervalo da manutenção<select data-inspiration-service-choice>'+combinations.map(({service:s,quote:q})=>'<option value="'+e(s.id)+'">'+e(s.name+' · '+money(q.price)+' · '+q.duration+' min')+'</option>').join('')+'</select></label>':'';

     const isSaved=saved.has(favoriteKey(x)),upload=x.kind==='upload';
     const combination=inspirationPackage(x,service);
     const canBook=catalog.open&&publicServices().length>0&&!!combination&&(x.kind!=='studio'||!!service);
     const combinationMarkup=linkChoices|| (service&&combination?'<div class="inspiration-price"><strong>'+e(service.name)+'</strong>'+(combination.items.length?'<small>'+combination.items.map(a=>e(a.qty+' × '+a.name)).join(' · ')+'</small>':'')+'<strong class="inspiration-total">'+e(money(combination.price))+' · '+e(combination.duration)+' min</strong><small class="muted">Decoração inclusa. Reposição e reparos não inclusos. Valor e tempo finais na data escolhida.</small></div>':'');
     const book='<button type="button" class="btn primary" data-book-inspiration="'+e(x.id)+'" data-book-kind="'+e(x.kind)+'" data-inspiration-book-service="'+e(service?.id||"")+'"'+(canBook?'':' disabled')+'>Agendar com essa inspiração</button>';
     const manage=upload?'<button type="button" class="btn danger" data-delete-upload="'+e(x.id)+'">Excluir foto</button>':'<button type="button" class="btn" data-favorite-id="'+e(x.id)+'" data-kind="'+e(x.kind)+'" data-save="'+(!isSaved)+'">'+(isSaved?'Remover dos salvos':'Salvar no meu perfil')+'</button>';
     return '<article class="editorial-item">'+photo(x)+(x.category?'<small class="muted">'+e(x.category)+'</small>':'')+'<h3>'+e(x.title)+'</h3>'+(x.caption?'<p class="editorial-copy">'+e(x.caption)+'</p>':'')+
       combinationMarkup+(linkChoices?'<p class="small muted">Decoração inclusa. Reposição e reparos não inclusos.</p>':'')+
       (upload?'<p class="small muted">'+(x.published?'Publicada pelo estúdio':x.allow_publish?'Privada · autorização para publicação concedida':'Privada · somente você e Raquel')+'</p>':'')+
       (!canBook?'<p class="small muted">'+(!catalog.open?'Agenda online fechada.':!combination?'Combinação indisponível. O estúdio precisa revisar os adicionais.':'Serviço indisponível no momento.')+'</p>':'')+'<div class="actions editorial-actions">'+book+manage+'</div></article>';
   };
   const available=all.filter(x=>saved.has(favoriteKey(x)));
   const cats=[...new Set(editorial.flatMap(x=>inspirationServices(x).map(categoryOf)))].sort((a,b)=>a.localeCompare(b,"pt-BR"));
   const unlinked=editorial.filter(x=>!inspirationServices(x).length);
   if(inspirationCategory&&!cats.includes(inspirationCategory)&&inspirationCategory!=="__unlinked")inspirationCategory="";
   const filtered=inspirationCategory==="__unlinked"?unlinked:editorial.filter(x=>inspirationServices(x).some(s=>categoryOf(s)===inspirationCategory));
   const categoryPicker='<div class="field"><label for="inspiration-category">Escolha a modalidade</label><select id="inspiration-category"><option value="">Selecione uma categoria</option>'+cats.map(c=>'<option value="'+e(c)+'"'+(inspirationCategory===c?' selected':'')+'>'+e(c)+'</option>').join('')+(unlinked.length?'<option value="__unlinked"'+(inspirationCategory==="__unlinked"?' selected':'')+'>Outras referências</option>':'')+'</select></div>';
   return customerTopic('inspiration-album','Inspirações',categoryPicker+'<div class="editorial-grid inspiration-grid">'+(inspirationCategory?(filtered.length?filtered.map(x=>card(x,inspirationCategory==="__unlinked"?"":inspirationCategory)).join(""):'<p class="muted">Nenhuma inspiração nesta categoria.</p>'):'<p class="muted">Selecione a modalidade para visualizar as inspirações.</p>')+'</div>' ,{primary:true,action:'<button type="button" class="btn smallbtn" data-inspiration-refresh>Atualizar</button>'})+
   customerTopic('saved-references','Minhas referências salvas','<div class="editorial-grid inspiration-grid">'+(available.length?available.map(x=>card(x)).join(""):'<p class="muted">Salve as inspirações de que gostar para consultar aqui.</p>')+'</div>')+
   customerTopic('private-photos','Minhas fotos','<p class="small muted topic-intro">As fotos que você anexar ficam privadas para você e Raquel; elas só aparecem no álbum geral se você autorizar e Raquel publicar.</p><div class="editorial-grid inspiration-grid">'+((data.uploads||[]).length?data.uploads.map(x=>card(x)).join(""):'<p class="muted">Nenhuma foto anexada.</p>')+'</div>')+
   customerTopic('attach-reference','Anexar referência','<form id="inspiration-upload" class="reference-form"><div class="field"><label>Título<input name="title" maxlength="120" required placeholder="Ex.: francesinha delicada"></label></div><div class="field"><label>Observação (opcional)<textarea name="caption" maxlength="500" rows="3"></textarea></label></div><div class="field"><label>Foto (JPG, PNG ou WebP, até 15 MB antes da compactação)<input name="photo" type="file" accept="image/jpeg,image/png,image/webp" required></label></div><label class="customer-consent"><input type="checkbox" name="allow_publish"><span>Autorizo Raquel a publicar esta foto como inspiração para outras clientes, se desejar.</span></label><p class="small muted">Não envie documentos, imagens íntimas ou fotos de outras pessoas sem permissão. Até 12 fotos por perfil. A foto será compactada.</p><button type="submit" class="btn primary">Salvar referência privada</button></form>');
 }
 async function compactReference(file){
   if(!file||!["image/jpeg","image/png","image/webp"].includes(file.type)||file.size>15*1024*1024)throw Error("Selecione uma imagem JPG, PNG ou WebP de até 15 MB.");
   const bmp=await createImageBitmap(file);
   try{
     const canvas=document.createElement("canvas"),ctx=canvas.getContext("2d");
     for(const side of [1100,900,700,500]){
       const ratio=Math.min(1,side/Math.max(bmp.width,bmp.height));canvas.width=Math.max(1,Math.round(bmp.width*ratio));canvas.height=Math.max(1,Math.round(bmp.height*ratio));
       ctx.fillStyle="#fff";ctx.fillRect(0,0,canvas.width,canvas.height);ctx.drawImage(bmp,0,0,canvas.width,canvas.height);
       for(const quality of [.82,.7,.58,.45]){const str=canvas.toDataURL("image/jpeg",quality).split(",")[1];if(str&&str.length<=200000)return str;}
     }
     throw Error("Não foi possível compactar a foto.");
   }finally{bmp.close()}
 }
 let imageObserver=null;
 async function loadInspirations(){
   const target=root.querySelector("#customer-inspirations");if(!target)return;
   const data=await loadWorkspaceSection(target,"inspirations","suas inspirações",loadInspirations);if(!target.isConnected)return;imageObserver?.disconnect();
   target.innerHTML=inspirationMarkup(data);
   const categoryPicker=target.querySelector("#inspiration-category");if(categoryPicker)categoryPicker.onchange=()=>{inspirationCategory=categoryPicker.value;loadInspirations().catch(err=>msg(err.message));};
   const pictures=new Map();
   const loadPhoto=async node=>{try{let key=node.dataset.privateImage;if(!pictures.has(key))pictures.set(key,api.workspace("image",{id:key}));const img=await pictures.get(key);if(node.isConnected&&/^[A-Za-z0-9+/=]+$/.test(img.photo)){const image=document.createElement("img");image.className="editorial-image";image.alt=node.getAttribute("aria-label")||"Referência";image.src="data:image/jpeg;base64,"+img.photo;node.replaceWith(image)}}catch{if(node.isConnected)node.textContent="Foto indisponível."}};
   if("IntersectionObserver" in window){imageObserver=new IntersectionObserver(entries=>{entries.forEach(x=>{if(x.isIntersecting){imageObserver.unobserve(x.target);loadPhoto(x.target)}})},{rootMargin:"100px"});target.querySelectorAll("[data-private-image]").forEach(n=>imageObserver.observe(n))}
   else target.querySelectorAll("[data-private-image]").forEach(loadPhoto);
   const action=(b,fn)=>async()=>{if(busy)return;busy=true;b.disabled=true;try{await fn()}catch(err){msg(err.message)}finally{busy=false;b.disabled=false}};
   target.querySelectorAll("[data-book-inspiration]").forEach(b=>b.onclick=()=>startInspirationBooking([...(data.studio||[]),...(data.shared||[]),...(data.uploads||[])].find(x=>x.id===b.dataset.bookInspiration&&x.kind===b.dataset.bookKind),b.closest(".editorial-item")?.querySelector("[data-inspiration-service-choice]")?.value||b.dataset.inspirationBookService));
   const refresh=target.querySelector("[data-inspiration-refresh]");refresh.onclick=action(refresh,loadInspirations);
   target.querySelectorAll("[data-favorite-id]").forEach(b=>b.onclick=action(b,async()=>{await api.workspace("favorite",{id:b.dataset.favoriteId,kind:b.dataset.kind,save:b.dataset.save==="true"});await loadInspirations();msg(b.dataset.save==="true"?"Inspiração salva no seu perfil.":"Inspiração removida dos salvos.")}));
   target.querySelectorAll("[data-delete-upload]").forEach(b=>b.onclick=action(b,async()=>{if(!confirm("Excluir esta foto do seu perfil e do álbum, se estiver publicada?"))return;await api.workspace("delete_upload",{id:b.dataset.deleteUpload});await loadInspirations();msg("Foto excluída.")}));
   const f=target.querySelector("#inspiration-upload");f.onsubmit=ev=>{ev.preventDefault();const v=new FormData(f);lock(f,async()=>{const photo=await compactReference(v.get("photo"));await api.workspace("upload",{title:v.get("title"),caption:v.get("caption"),allow_publish:v.get("allow_publish")==="on",photo});await loadInspirations();msg("Foto armazenada no seu perfil.")})};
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
 async function showRequirements(items){
   root.innerHTML='<div class="auth-wrap"><section class="auth-card"><img class="official-login-logo" src="./logo-pintart.webp" alt="Pintart Esmalteria"><h1>'+e(items.some(isStudioRulesItem)?'Ciência das regras do estúdio':'Termos e comunicados')+'</h1><p class="muted">Leia os itens atualizados e confirme sua ciência para prosseguir. Uma nova confirmação será pedida quando houver alterações.</p><form id="requirements-form">'+requirementsFields(items)+'<div id="customer-message" role="status"></div><button type="submit" class="btn primary">Li e estou ciente</button><button type="button" class="btn" id="requirements-logout">Sair</button></form></section></div>';
   const f=root.querySelector('form');
   root.querySelector('#requirements-logout').onclick=async()=>{await api.logout();studentMode?studentLoginPage():loginPage()};
   f.onsubmit=ev=>{ev.preventDefault();if(!f.checkValidity()){f.reportValidity();return;}lock(f,async()=>{await api.rpc('accept_requirements',{accepted:acceptanceItems(items)});catalog=await api.rpc('catalog');await showPage()})};
 }
 async function showStudentWorkspace(){
   const content=catalog.content||{};
   root.innerHTML='<div class="portal"><header class="portalheader"><div class="portal-brand">'+(publicImage(content.logo,content.studio||"Pintart","portal-logo")||'<img class="portal-logo official-portal-logo" src="./logo-pintart.webp" alt="Pintart Esmalteria">')+'<span class="portal-brand-name">'+e(content.studio||"Pintart")+'</span></div><button class="btn" id="student-logout">Sair</button></header><section class="customer-hero"><div><p class="portal-greeting">Olá, '+e(catalog.name)+'!</p><h1>Área da aluna</h1><p>Acompanhe suas aulas, materiais e certificados.</p></div></section><div id="customer-message" role="status"></div><section class="card panel" id="customer-academy"><p>Carregando seus cursos…</p></section></div>';
   root.querySelector("#student-logout").onclick=async()=>{if(busy)return;busy=true;try{await api.logout();studentLoginPage()}finally{busy=false}};
   await loadAcademy();
 }
 function bookingMonthClosed(catalog,date){return Array.isArray(catalog.open_months)&&!catalog.open_months.includes(String(date).slice(0,7));}
 function bookingSlotDisposition(result,catalog){
   if(!Array.isArray(result?.slots)||result.replacement||result.maintenance_deadline)return "invalid";
   if(result.slots.length)return "available";
   if(result.priority_limited)return "priority";
   return catalog.wait_open?"wait":"unavailable";
 }
 function customerAddonSelection(form){
   return Array.from(form.querySelectorAll("[data-customer-addon]")).filter(el=>!el.disabled).map(el=>({id:el.dataset.customerAddon,qty:Number(el.value)})).filter(x=>Number.isInteger(x.qty)&&x.qty>0);
 }
 const normalizedServiceText=value=>String(value||"").normalize("NFD").replace(/[\u0300-\u036f]/g,"").toLowerCase();
 const isMaintenanceService=service=>/\bmanutenc(?:ao|oes)\b/.test(normalizedServiceText([service.name,service.category,service.subcategory].join(" ")));
 const isRepairAddon=addon=>addon.application_kind==="repair"||(addon.application_kind!=="decoration"&&/\b(?:reposicao|reposicoes|reparo|reparos|quebrad[ao]s?|cantos?|cantinhos?|descolad[ao]s?|roid[ao]s?)\b/.test(normalizedServiceText(addon.name)));
 function bookingRepairUnconfigured(form){
   return form.querySelector('[name="repair_needed"]:checked')?.value==="yes";
 }
 function syncRepairFallback(form){
   const note=form.querySelector("#repair-unconfigured-note");
   if(note)note.hidden=!bookingRepairUnconfigured(form);
 }
 function renderBookingAddons(){
   const f=root.querySelector("#customer-booking"),target=root.querySelector("#booking-addons");if(!f||!target)return;
   const service=publicServices().find(s=>s.id===f.elements.service.value);
   if(!service){target.innerHTML="";return;}
   const locked=selectedEditorial?.locked===true&&selectedEditorial.serviceId===service.id;
   const allOptions=Array.isArray(service.addons)?service.addons:[];
   const options=locked?allOptions.filter(x=>isRepairAddon(x)||(selectedEditorial.addons||[]).some(a=>a.id===x.id)):allOptions;
   const repairOptions=options.filter(isRepairAddon),decorationOptions=options.filter(x=>!isRepairAddon(x));
   const repairPrompt=isMaintenanceService(service)||repairOptions.length>0;
   const preset=new Map((selectedEditorial?.serviceId===service.id?selectedEditorial.addons||[]:[]).map(a=>[a.id,a.qty]));
   const quantityOptions=x=>{const min=preset.get(x.id)||0,max=locked&&!isRepairAddon(x)?min:Math.min(20,Math.max(1,Number(x.max_qty)||1));return Array.from({length:Math.max(0,max-min+1)},(_,i)=>{const qty=min+i;return '<option value="'+qty+'">'+qty+(qty===min&&min?' — Incluído':'')+'</option>'}).join("")};
   const contact=String(catalog.content?.phone||"").replace(/\D/g,"");
   const contactLink=/^55\d{10,11}$/.test(contact)?'<a class="btn smallbtn" href="https://wa.me/'+e(contact)+'" target="_blank" rel="noopener noreferrer">Falar com o estúdio</a>':'<button type="button" class="btn smallbtn" id="repair-contact">Ver contato do estúdio</button>';
   const fallback='<fieldset class="repair-choice"><legend>Precisa de reposição?</legend><label><input type="radio" name="repair_needed" value="no" checked>Não, nenhuma</label><label><input type="radio" name="repair_needed" value="yes">Sim, preciso</label></fieldset><div id="repair-unconfigured-note" class="callout repair-contact-note" hidden><p>Nenhuma reposição ou reparo está vinculado a este serviço. Se precisar de um reparo, fale com o estúdio antes de reservar.</p>'+contactLink+'</div>';
   const rowMarkup=x=>'<div class="booking-addon-row"><label for="qty-'+e(x.id)+'"><strong>'+e(x.name)+'</strong><small class="muted">'+e(money(x.price))+' por unidade · '+e(x.duration)+' min</small>'+(preset.has(x.id)?'<small class="inspiration-included">Incluído nesta inspiração</small>':'')+'</label>'+(locked&&!isRepairAddon(x)?'<input type="hidden" data-customer-addon="'+e(x.id)+'" value="'+e(preset.get(x.id)||0)+'"><span>Incluído</span>':'<select id="qty-'+e(x.id)+'" aria-label="Quantidade de '+e(x.name)+'" data-customer-addon="'+e(x.id)+'">'+quantityOptions(x)+'</select>')+'</div>';
   const decorationMarkup=decorationOptions.length?'<div class="booking-decoration"><h3>'+e(locked?'Decoração da inspiração':'Adicionais de decoração')+'</h3><p class="small muted">'+e(locked?'A decoração escolhida pela profissional já está incluída.':'Escolha apenas os adicionais desejados.')+'</p>'+decorationOptions.map(rowMarkup).join("")+'</div>':'';
   const repairMarkup=repairOptions.length?'<div class="booking-repairs"><h3>Reposição e reparos (opcional)</h3><p class="small muted">Selecione a quantidade das unhas quebradas ou dos cantinhos que precisam de reparo. Se não precisar, deixe em zero.</p>'+repairOptions.map(rowMarkup).join("")+'</div>':repairPrompt?fallback:'';
   target.innerHTML=(options.length||repairPrompt?'<div class="booking-addons-card">'+decorationMarkup+repairMarkup+(options.length?'<div class="booking-addon-total" id="booking-addon-total" aria-live="polite"></div>':'')+'</div>':'')+(service.reminder?'<div class="booking-reminder"><p>'+e(service.reminder)+'</p><label class="customer-consent"><input type="checkbox" name="reminder_ack" value="true" required><span>Conferi as informações antes de continuar.</span></label></div>':'');
   const contactButton=target.querySelector("#repair-contact");
   if(contactButton)contactButton.onclick=()=>root.querySelector('[data-customer-tab="about"]')?.click();
   updateBookingAddonTotal();
 }
 function updateBookingAddonTotal(){
   const f=root.querySelector("#customer-booking"),target=root.querySelector("#booking-addon-total");if(!f||!target)return;
   const service=publicServices().find(s=>s.id===f.elements.service.value);if(!service)return;
   const rows=customerAddonSelection(f),extra=rows.reduce((sum,row)=>sum+Number((service.addons||[]).find(x=>x.id===row.id)?.price||0)*row.qty,0);
   const minutes=rows.reduce((sum,row)=>sum+Number((service.addons||[]).find(x=>x.id===row.id)?.duration||0)*row.qty,0);
   target.innerHTML='<strong>Estimativa: '+e(money(Number(service.price)+extra))+'</strong><small>Tempo previsto: '+e(Number(service.duration)+minutes)+' min · o valor e o tempo finais serão confirmados na data escolhida.</small>';
 }
 function renderServiceExamples(){
  const f=root.querySelector("#customer-booking"),target=root.querySelector("#service-examples");if(!f||!target)return;
  const service=(catalog.services||[]).find(s=>s.id===f.elements.service.value);
  const photos=servicePhotos(service);
  const chosen=selectedEditorial||photos.find(x=>x.id===selectedInspiration);
  const chosenMarkup=chosen?'<div class="actions chosen-reference"><span>Inspiração escolhida: <strong>'+e(chosen.title)+'</strong></span><button type="button" class="btn smallbtn" id="clear-example">Remover</button></div>':'';
  if(!service){
    target.innerHTML=chosenMarkup+(chosen?'<p class="small muted">Selecione o procedimento para continuar com esta inspiração.</p>':'');
    const clear=target.querySelector("#clear-example");if(clear)clear.onclick=()=>{clearBookingReference();f.dispatchEvent(new Event("change",{bubbles:true}));renderServiceExamples();renderBookingAddons()};return;
  }
  target.innerHTML=(service.description?'<p class="editorial-copy">'+e(service.description)+'</p>':'')+'<p><strong>'+e(money(service.price))+'</strong> · '+e(service.duration)+' min <small class="muted">(valor vigente, consulte a data)</small></p>'+(photos.length?'<details class="booking-examples"><summary>Ver fotos de exemplo (opcional)</summary><p class="small muted">Fotos ilustrativas deste procedimento. Não é necessário selecionar nenhuma.</p><div class="booking-examples-grid">'+photos.map(x=>'<figure class="booking-example" data-example-id="'+e(x.id)+'">'+publicImage(x.image,x.title,"editorial-image")+'<figcaption>'+e(x.title)+'</figcaption></figure>').join('')+'</div></details>':'')+chosenMarkup;
  const clear=target.querySelector("#clear-example");if(clear)clear.onclick=()=>{clearBookingReference();f.dispatchEvent(new Event("change",{bubbles:true}));renderServiceExamples();renderBookingAddons()};
 }
 async function showPage(){
   if(receiptKey)return sharedReceiptPage();
   if(catalog.content?.requirements?.length)return showRequirements(catalog.content.requirements);
   if(studentMode)return showStudentWorkspace();
   quote=null;clearBookingReference();serviceSaved=null;const content=catalog.content||{};
   root.innerHTML='<div class="portal customer-portal"><header class="portalheader customer-brand-header"><span class="customer-header-label">Área da cliente</span><div class="portal-brand">'+(publicImage(content.logo,content.studio||'Pintart','portal-logo customer-custom-logo')||'<img class="portal-logo official-portal-logo" src="./logo-pintart.webp" alt="Pintart Esmalteria">')+'</div><button class="btn" id="customer-logout">Sair</button><div class="customer-install-row">'+customerInstallButton()+'</div></header><section class="customer-hero">'+publicImage(content.cover,'Capa do estúdio','portal-cover')+'<div><p class="portal-greeting">Olá, '+e(catalog.name)+'!</p><h1>'+e(content.title||'Seu tempo, seu cuidado.')+'</h1><p>'+e(content.subtitle||'Escolha seu cuidado e acompanhe suas visitas ao estúdio.')+'</p></div></section>'+portalEditorial(content)+'<div id="customer-message" role="status"></div><section class="card panel" id="customer-overview"><p>Carregando visão geral…</p></section><section class="card panel" id="customer-notifications" hidden></section><section class="card panel" id="customer-profile" hidden></section><section class="card panel" id="customer-finance" hidden></section><section class="card panel" id="customer-services" hidden></section><section class="card panel" id="customer-inspirations" hidden></section><section class="card panel" id="customer-academy" hidden></section><div class="customer-grid" hidden><nav class="booking-paths" aria-label="Escolha como agendar"><button type="button" class="booking-path booking-path-normal" data-booking-jump="customer-booking-panel"><strong>Agendar um horário</strong><span>Consultar horários disponíveis na agenda</span></button><button type="button" class="booking-path booking-path-special" data-booking-jump="customer-special"><strong>Precisa de um horário fora da agenda disponível?</strong><span>Solicitar horário especial à Raquel</span></button></nav><section class="card panel booking-destination" id="customer-booking-panel" aria-labelledby="customer-booking-title" tabindex="-1"><h2 id="customer-booking-title" class="booking-section-title">Agendar um horário</h2>'+(catalog.priority_enabled?'<p class="muted small">'+(catalog.recurring?'Você tem acesso preferencial aos novos horários.':'As vagas são abertas quando a meta de recorrentes é atingida ou até '+e(catalog.release_days)+' dias antes da data.')+'</p>':'')+''+(catalog.open&&publicServices().length?'<form id="customer-booking">'+bookingCategoryFields()+'<div id="service-examples"></div><div id="booking-addons"></div><div class="field"><label for="date">Data desejada</label><input type="date" name="date" id="date" min="'+e(catalog.today)+'" required></div><button class="btn primary" type="submit">Ver horários disponíveis</button><p id="booking-status" class="booking-status" role="status" aria-live="polite"></p>'+(catalog.wait_open?'<fieldset id="wait-alternative" hidden disabled class="booking-wait-panel"><h3>Lista de espera</h3><p class="small muted">Sem vaga? Receba um aviso por ordem de chegada quando surgir um horário compatível.</p><div class="field" style="margin-top:18px"><label for="wait-period">Período da lista de espera</label><select id="wait-period" name="period"><option value="any">Qualquer horário</option><option value="morning">Manhã</option><option value="afternoon">Tarde</option><option value="exact">Horários específicos</option></select></div><div class="field" id="wait-exact" hidden><label for="wait-time">Horários desejados nesta data</label><div id="wait-time-list"><input type="time" id="wait-time" name="desired_time" step="60" aria-label="Primeiro horário desejado"></div><button class="btn smallbtn" type="button" id="wait-add-time">+ Adicionar horário</button><p class="small muted">Informe até 12 horários dentro do expediente. As preferências valem para todas as datas selecionadas.</p></div><div class="field"><label>Outras datas disponíveis (opcional)</label><div id="wait-date-list"></div><button class="btn smallbtn" type="button" id="wait-add-date">+ Adicionar data</button><small class="muted">Até 5 datas adicionais. Você poderá receber uma oferta para outra data também.</small></div><div class="field"><label for="wait-note">Observações sobre sua disponibilidade</label><textarea id="wait-note" name="wait_note" maxlength="500" rows="3" placeholder="Ex.: também consigo na terça depois das 14h"></textarea></div><button class="btn smallbtn" type="button" id="wait-join">Entrar na lista de espera</button><p class="small muted">Quando surgir uma vaga compatível, acompanhe o aviso e confirme em Minha lista de espera.</p></fieldset>':'')+'</form><div id="customer-slots"></div><p class="small muted" style="margin-top:14px">O horário é confirmado na hora, exceto quando houver regra especial de aprovação ou sinal obrigatório.</p>':'<div class="callout">'+(catalog.open?'O catálogo ainda não possui serviços ativos.':'A agenda online está fechada no momento.')+'</div>')+'</section><section class="card panel booking-destination booking-special-panel" id="customer-special" aria-labelledby="customer-special-title" tabindex="-1"><h2 id="customer-special-title" class="booking-section-title">Precisa de um horário fora da agenda disponível?</h2><p class="booking-special-explanation">Solicite um horário especial à Raquel. Aguarde a confirmação: o pedido não é uma reserva automática.</p><form id="special-booking"><div class="field"><label>Data desejada<input type="date" name="date" min="'+e(catalog.today)+'" required></label></div><div class="field"><label>Horário desejado<input type="time" name="time" required></label></div><div class="field"><label>Serviço e motivo do pedido<textarea name="message" rows="3" minlength="3" maxlength="500" required placeholder="Ex.: manutenção, domingo às 10h"></textarea></label></div><button type="submit" class="btn primary">Enviar solicitação</button></form><div id="special-history"></div></section><section class="card panel" id="customer-history"><p class="muted">Carregando seus registros…</p></section></div><section class="card panel" id="customer-rules" hidden><h2>Regras do estúdio</h2>'+(String(content.rules||"").trim()?'<p class="rules-ack-status">Você já confirmou a ciência da versão atual das regras.</p>':'')+rulesMarkup(content.rules)+'</section>'+studioContent(content)+productContent(content)+'</div>';
   bindEditorialTabs(()=>refreshSpecial());
   root.querySelectorAll("[data-booking-jump]").forEach(button=>button.onclick=()=>{const panel=root.querySelector("#"+button.dataset.bookingJump);if(!panel)return;panel.focus({preventScroll:true});panel.scrollIntoView({block:"start"});});
   const specialForm=root.querySelector("#special-booking"),specialHistory=root.querySelector("#special-history");
   async function refreshSpecial(){
     if(!specialHistory?.isConnected)return;
     try{const rows=await api.workspace("special_list");if(!specialHistory.isConnected)return;specialHistory.innerHTML=customerTopic('special-history','Meus pedidos especiais',rows.length?rows.map(r=>'<article class="customer-record"><div><strong>'+e(date(r.desired_date))+' · '+e(String(r.desired_time).slice(0,5))+'</strong><p>'+e(r.message)+'</p><span class="status">'+e(r.status)+'</span>'+(r.reply?'<p><strong>Resposta de Raquel:</strong> '+e(r.reply)+'</p>':'<p class="muted">Aguardando resposta.</p>')+(r.offer?'<p><strong>Proposta: '+e(money(r.offer.total))+'</strong> · base '+e(money(r.offer.base_amount))+' + '+e(r.offer.kind==='percent'?r.offer.surcharge+'%':money(r.offer.surcharge))+'</p><p>O horário ainda não está reservado.</p>'+(r.customer_decision?'<p>Resposta: '+e(r.customer_decision)+'</p>':'<div class="actions"><button class="btn primary" data-special-id="'+e(r.id)+'" data-special-decision="Aceita">Aceitar condição</button><button class="btn" data-special-id="'+e(r.id)+'" data-special-decision="Recusada">Recusar</button></div>'):'')+'</div></article>').join(""):'<p class="muted">Nenhum pedido especial.</p>',{level:3});specialHistory.querySelectorAll('[data-special-decision]').forEach(b=>b.onclick=async()=>{if(busy)return;busy=true;try{await api.workspace('special_decision',{id:b.dataset.specialId,decision:b.dataset.specialDecision});await refreshSpecial();msg('Resposta registrada. Aguarde a confirmação do horário pelo estúdio.')}catch(err){msg(err.message)}finally{busy=false;}});}catch(err){specialHistory.textContent=err.message}
   }
   if(specialForm){specialForm.onsubmit=ev=>{ev.preventDefault();const v=Object.fromEntries(new FormData(specialForm));lock(specialForm,async()=>{await api.workspace("special_submit",v);specialForm.reset();await refreshSpecial();msg("Pedido enviado. Aguarde a resposta de Raquel; o horário ainda não está reservado.")})};refreshSpecial();}
   const bookingForm=root.querySelector("#customer-booking");
   if(bookingForm&&Array.isArray(catalog.open_months)){const hint=document.createElement("p");hint.className="muted small";const months=catalog.open_months.filter(m=>m>=catalog.today.slice(0,7));hint.textContent=months.length?"Meses liberados: "+months.map(m=>new Date(m+"-15T12:00:00").toLocaleDateString("pt-BR",{month:"long",year:"numeric"})).join(", "):"Nenhum mês liberado para novas reservas.";bookingForm.prepend(hint);}

   const academyTab=root.querySelector('[data-customer-tab="academy"]');
   api.academy("list").then(rows=>{if(academyTab?.isConnected&&api.hasSession())academyTab.hidden=!(Array.isArray(rows)&&rows.length>0)}).catch(()=>{});
   bindStudioPixCopy();
   const logout=root.querySelector("#customer-logout");
   logout.onclick=async()=>{if(busy)return;busy=true;try{await api.logout();loginPage()}finally{busy=false}};
   const f=root.querySelector("#customer-booking");
   if(f){
     const join=root.querySelector("#wait-join"),addDate=root.querySelector("#wait-add-date"),dateList=root.querySelector("#wait-date-list");
     if(addDate)addDate.onclick=()=>{if(dateList.querySelectorAll("input").length>=5)return msg("Até cinco datas adicionais.");const holder=document.createElement("div");holder.className="actions";const input=document.createElement("input");input.type="date";input.name="extra_date";input.min=catalog.today;input.setAttribute("aria-label","Data adicional da fila");const remove=document.createElement("button");remove.type="button";remove.className="btn smallbtn";remove.textContent="Remover";remove.onclick=()=>holder.remove();holder.append(input,remove);dateList.append(holder);input.focus()};
     const period=f.elements.period, exact=root.querySelector("#wait-exact");
     if(period)period.onchange=()=>{exact.hidden=period.value!=="exact"};
     const add=root.querySelector("#wait-add-time"),timeList=root.querySelector("#wait-time-list");
     if(add)add.onclick=()=>{if(timeList.querySelectorAll('input').length>=12)return msg("Você pode selecionar até 12 horários.");const holder=document.createElement("div");holder.className="actions";holder.style.marginTop="6px";const input=document.createElement("input");input.type="time";input.name="desired_time";input.step="60";input.setAttribute("aria-label","Horário adicional");const remove=document.createElement("button");remove.type="button";remove.className="btn smallbtn";remove.textContent="Remover";remove.onclick=()=>holder.remove();holder.append(input,remove);timeList.append(holder);input.focus();};
     if(join)join.onclick=()=>{if(root.querySelector("#wait-alternative")?.hidden||!quote||busy)return;if(!f.reportValidity()||bookingRepairUnconfigured(f))return;const data=new FormData(f),chosenAddons=customerAddonSelection(f),specific=data.get("period")==="exact",times=specific?[...new Set(data.getAll("desired_time").filter(Boolean))].sort():[];if(specific&&!times.length)return msg("Selecione pelo menos um horário desejado.");lock(f,async()=>{try{const args={service_id:data.get("service"),date:data.get("date"),addons:chosenAddons,reminder_ack:data.get("reminder_ack")==="true",...(selectedInspiration?{inspiration_id:selectedInspiration}:{})};const latest=await api.rpc("slots",args);if(bookingSlotDisposition(latest,catalog)!=="wait"){if(Array.isArray(latest?.slots)&&!latest.replacement&&!latest.maintenance_deadline)renderSlots(latest,args);else{resetQuote();bookingStatus("Consulte os horários novamente.");}return;}const res=await api.rpc("wait_join",{service_id:data.get("service"),date:data.get("date"),period:specific?"any":data.get("period"),desired_times:times,desired_dates:[...new Set([data.get("date"),...data.getAll("extra_date").filter(Boolean)])],note:String(data.get("wait_note")||""),inspiration_id:selectedInspiration,addons:chosenAddons,reminder_ack:data.get("reminder_ack")==="true"});await refreshCustomerHistory();const message=res.status==="Ofertada"?"Há uma oferta disponível na sua lista de espera.":"Você entrou na fila. Acompanhe os avisos em Minha lista de espera.";resetQuote();bookingStatus(message);msg(message)}catch(err){resetQuote();bookingStatus(err.message);if(!api.hasSession())msg(err.message)}})};
     let slotTimer=null;
     const waitPanel=root.querySelector("#wait-alternative"),slots=root.querySelector("#customer-slots"),status=root.querySelector("#booking-status");
     const bookingStatus=text=>{if(status)status.textContent=text;};
     const setWait=visible=>{if(waitPanel){waitPanel.hidden=!visible;waitPanel.disabled=!visible;}};
     const resetQuote=()=>{quote=null;slots.innerHTML="";setWait(false);bookingStatus("");};
     const renderMaintenanceDeadline=(q,args)=>{
       resetQuote();
       const info=q.maintenance_deadline||{},current=publicServices().find(s=>s.id===args.service_id),r=q.replacement;
       const next=r&&publicServices().find(s=>s.id===r.id&&categoryOf(s)===categoryOf(current||{}));
       const earlier=info.last_valid_date&&info.last_valid_date>=catalog.today;
       const oldRef=selectedEditorial,photo=oldRef?.photo;
       let pkg=next&&photo&&inspirationServices(photo).some(s=>s.id===next.id)?inspirationPackage(photo,next):null;
       const oldRows=args.addons||[], oldPreset=oldRef?.addons||[];
       const key=a=>String(a?.name||"").trim().toLocaleLowerCase("pt-BR");
       const mapRow=row=>{
         const source=(current?.addons||[]).find(x=>x.id===row.id);
         const candidates=(next?.addons||[]).filter(x=>x.id===row.id||!!source&&key(x)===key(source));
         const exact=candidates.find(x=>x.id===row.id), a=exact||(candidates.length===1?candidates[0]:null);
         return a&&row.qty<=Math.min(20,Number(a.max_qty)||1)?{id:a.id,qty:row.qty}:null;
       };
       const mapped=oldRows.map(mapRow), mappedPreset=oldPreset.map(mapRow);
       if(next&&photo&&!pkg&&!inspirationServices(photo).some(s=>s.id===next.id)&&mappedPreset.every(Boolean))pkg={selection:mappedPreset};
       const sameRows=(a,b)=>a.length===b.length&&a.every(r=>r&&b.some(x=>x.id===r.id&&x.qty===r.qty));
       const keepPhoto=!!(photo&&pkg&&sameRows(mappedPreset,pkg.selection));
       const incompatible=!!next&&(mapped.some(x=>!x)||new Set(mapped.filter(Boolean).map(x=>x.id)).size!==mapped.length||!!oldRef&&!keepPhoto);
       const transferable=mapped.filter(Boolean).filter(row=>!keepPhoto||isRepairAddon((next?.addons||[]).find(x=>x.id===row.id)||{}));
       bookingStatus("O prazo desta manutenção foi excedido.");
       slots.innerHTML='<div class="callout maintenance-deadline"><h3>Escolha como continuar</h3>'+
         (info.elapsed_days!=null?'<p>Na data escolhida serão <strong>'+e(info.elapsed_days)+' dias</strong> desde o último atendimento. O serviço atual permite até '+e(info.maximum_days)+' dias.</p>':'<p>O intervalo selecionado não atende ao prazo deste serviço.</p>')+
         (next?'<div class="maintenance-option"><strong>'+e(r.name)+'</strong><p>'+e(money(r.price))+' · '+e(r.duration)+' min <small class="muted">(serviço principal; o total será atualizado com os adicionais)</small></p>'+
           (incompatible?'<p class="callout">Não foi possível preservar todos os adicionais e a decoração nesta faixa. Nada foi removido. Escolha outra data ou peça ao estúdio para configurar a combinação correspondente.</p>':'<p class="small">Sua decoração e os reparos selecionados serão mantidos.</p><button type="button" class="btn primary" id="replace-service">Atualizar para esta manutenção</button>')+'</div>':'<p>Não há outra manutenção compatível configurada para esta modalidade e prazo. Fale com o estúdio se precisar manter a data.</p>')+
         (earlier?'<div class="maintenance-option"><strong>Manter o serviço atual</strong><p>Escolha uma data até '+e(date(info.last_valid_date))+'.</p><button type="button" class="btn" id="maintenance-earlier">Escolher uma data mais próxima</button></div>':'<p class="small muted">O prazo do serviço atual já terminou. Você pode solicitar orientação ao estúdio.</p>')+'</div>';
       const earlierButton=slots.querySelector("#maintenance-earlier");if(earlierButton)earlierButton.onclick=()=>{if(busy)return;f.elements.date.value=bookingMonthClosed(catalog,info.last_valid_date)?"":info.last_valid_date;resetQuote();f.elements.date.focus();bookingStatus("Escolha uma data até "+date(info.last_valid_date)+".");autoSlots();};
       const replaceButton=slots.querySelector("#replace-service");if(replaceButton)replaceButton.onclick=()=>{
         if(busy||incompatible)return;
         syncBookingCategory(f,next.id);f.elements.service.value=next.id;
         if(keepPhoto){selectedEditorial={...oldRef,serviceId:next.id,addons:pkg.selection,locked:true};selectedInspiration=oldRef.ref;}else clearBookingReference();
         renderServiceExamples();renderBookingAddons();
         for(const row of transferable){const field=Array.from(f.querySelectorAll("[data-customer-addon]")).find(el=>el.dataset.customerAddon===row.id&&el.tagName==="SELECT");if(field&&Array.from(field.options).some(o=>o.value===String(row.qty)))field.value=String(row.qty);}
         updateBookingAddonTotal();resetQuote();bookingStatus("Confira o novo valor e os adicionais. Os horários serão recalculados para esta manutenção.");f.elements.service.focus();autoSlots();
       };
     };
     const renderSlots=(q,args,previousTime="",previousAck="")=>{
       if(!Array.isArray(q?.slots))throw Error("Não foi possível consultar os horários. Tente novamente.");
       const disposition=bookingSlotDisposition(q,catalog);
       quote={...args,price:q.price,duration:q.duration,payment_percent:q.payment_percent,payment_amount:q.payment_amount};setWait(disposition==="wait");
       if(disposition==="priority"){
         slots.innerHTML='<div class="callout">Esta data está na janela de preferência. '+(q.release_date?'Liberação geral prevista para '+e(date(q.release_date))+'. ':'')+'Consulte outra data.</div>';
         bookingStatus("Ainda não há liberação geral para esta data.");return;
       }
       if(!q.slots.length){slots.innerHTML="";bookingStatus(disposition==="wait"?"Nenhum horário disponível nesta data. Você pode entrar na lista de espera.":"Nenhum horário disponível nesta data. Escolha outra data.");return;}
       bookingStatus(q.slots.length+" "+(q.slots.length===1?"horário disponível.":"horários disponíveis.")+" Selecione um horário abaixo.");
       slots.innerHTML='<p style="margin-top:14px"><strong>'+e(money(q.price))+'</strong> · '+e(q.duration)+' min</p>'+(Number(q.payment_amount)>0?'<p class="callout info">Para reservar este horário, é necessário pagar antecipadamente <strong>'+e(money(q.payment_amount))+' ('+e(q.payment_percent)+'%)</strong> por Pix. A confirmação será feita pelo estúdio.</p>':'')+'<form id="customer-request"><fieldset><legend>Horários disponíveis</legend><div class="slot-options">'+q.slots.map(t=>'<label><input type="radio" name="time" value="'+e(t)+'"'+(t===previousTime?' checked':'')+' required>'+e(t)+'</label>').join("")+'</div></fieldset>'+(q.price_ack?'<label class="customer-consent"><input type="checkbox" name="price_ack" value="'+e(q.price_ack.version)+'"'+(previousAck===String(q.price_ack.version)?' checked':'')+' required><span>Estou ciente do reajuste para '+e(money(q.price_ack.price))+' vigente a partir de '+e(date(q.price_ack.date))+'.</span></label>':'')+'<button class="btn primary" type="submit">'+(Number(q.payment_amount)>0?'Pré-reservar e pagar Pix':'Confirmar agendamento')+'</button></form>';
       const request=root.querySelector("#customer-request");
       if(request)request.onsubmit=ev=>{ev.preventDefault();if(!quote||busy)return;const fdata=new FormData(request),args={...quote,time:fdata.get("time"),price_ack:fdata.get("price_ack"),inspiration_id:selectedInspiration};lock(request,async()=>{
         try{
           const res=await api.rpc("request",args);quote=null;slots.innerHTML="";setWait(false);bookingStatus(res.payment_required?"Horário pré-reservado. Faça o Pix e informe o pagamento.":res.confirmed?"Agendamento confirmado!":"Solicitação enviada. Aguarde a análise do estúdio.");await refreshCustomerHistory();if(res.payment_required){await renderDeposit(slots,res.id);return;}if(res.confirmed&&res.appointment_id){const pay=Array.from(root.querySelectorAll("[data-pay]")).find(b=>b.dataset.pay===res.appointment_id);if(pay){slots.innerHTML='<div class="callout"><strong>Agendamento confirmado!</strong><p>Se desejar, pague agora por Pix.</p><button type="button" class="btn primary" id="booking-pay-now">Pagar por Pix (opcional)</button></div>';slots.querySelector("#booking-pay-now").onclick=()=>{pay.click();pay.scrollIntoView({block:"center",behavior:"smooth"})};}}
         }catch(err){bookingStatus(err.message);throw err;}
       })};
     };
     // Refresh the actual server availability; never reveal the queue after a failed lookup.
     let refreshing=false;
     const availabilityTimer=setInterval(async()=>{
       if(!f.isConnected){clearInterval(availabilityTimer);return;}
       if(document.hidden||busy||refreshing||!quote||(!root.querySelector("#customer-request")&&waitPanel?.hidden!==false))return;
       const captured=quote,request=root.querySelector("#customer-request");refreshing=true;
       try{
         const latest=await api.rpc("slots",{service_id:captured.service_id,date:captured.date,addons:captured.addons,reminder_ack:captured.reminder_ack,...(captured.inspiration_id?{inspiration_id:captured.inspiration_id}:{})});
         if(quote!==captured||busy||(request&&!request.isConnected))return;
         if(latest?.maintenance_deadline||latest?.replacement){resetQuote();renderMaintenanceDeadline(latest,captured);return;}
         if(!Array.isArray(latest?.slots)){resetQuote();bookingStatus("A disponibilidade mudou. Consulte os horários novamente.");return;}
         const previous=Array.from(request?.querySelectorAll('input[name="time"]')||[]).map(r=>r.value);
         const previousAck=request?.querySelector('[name="price_ack"]');
         if(JSON.stringify(previous)!==JSON.stringify(latest.slots)||latest.priority_limited||latest.price!==captured.price||latest.duration!==captured.duration||latest.payment_amount!==captured.payment_amount||String(previousAck?.value||"")!==String(latest.price_ack?.version||""))
           renderSlots(latest,captured,request?.querySelector('input[name="time"]:checked')?.value||"",previousAck?.checked?previousAck.value:"");
       }catch(err){if(quote===captured&&!busy&&(!request||request.isConnected)){resetQuote();bookingStatus("Não foi possível atualizar a disponibilidade. Consulte os horários novamente.");}}
       finally{refreshing=false;}
     },15000);
     const autoSlots=()=>{clearTimeout(slotTimer);if(f.elements.service.value&&f.elements.date.value&&!bookingRepairUnconfigured(f)&&f.checkValidity())slotTimer=setTimeout(()=>{if(!busy&&f.isConnected&&!bookingRepairUnconfigured(f)&&f.checkValidity())f.requestSubmit()},250);};
     f.onchange=ev=>{
       if(ev.target.closest?.("#wait-alternative"))return;
       resetQuote();
       if(ev.target===f.elements.category){syncBookingCategory(f);keepReferenceForService("");renderServiceExamples();renderBookingAddons()}
       else if(!ev.target||ev.target===f||ev.target===f.elements.service){keepReferenceForService(f.elements.service.value);renderServiceExamples();renderBookingAddons()}
       syncRepairFallback(f);updateBookingAddonTotal();autoSlots();
     };
     f.addEventListener("input",ev=>{if(ev.target.matches?.("[data-customer-addon]")){resetQuote();updateBookingAddonTotal();autoSlots()}});
     f.onsubmit=ev=>{ev.preventDefault();clearTimeout(slotTimer);if(busy)return;if(bookingRepairUnconfigured(f)){syncRepairFallback(f);bookingStatus("Fale com o estúdio para incluir as reposições antes de reservar.");return;}
       const v=new FormData(f),chosenAddons=customerAddonSelection(f),args={service_id:v.get("service"),date:v.get("date"),addons:chosenAddons,reminder_ack:v.get("reminder_ack")==="true",...(selectedInspiration?{inspiration_id:selectedInspiration}:{})};
       lock(f,async()=>{
         resetQuote();bookingStatus("Consultando horários disponíveis…");
         try{
           if(bookingMonthClosed(catalog,args.date)){
             // The administrator may have opened this month since login.
             const fresh=await api.rpc("catalog");catalog.open_months=fresh.open_months;
             if(bookingMonthClosed(catalog,args.date)){bookingStatus("Este mês ainda não foi liberado pelo estúdio. Escolha uma data liberada ou solicite um horário especial.");return;}
           }
           const q=await api.rpc("slots",args);
           if(q.maintenance_deadline||q.replacement){renderMaintenanceDeadline(q,args);return;}
           renderSlots(q,args);msg("");
         }catch(err){resetQuote();bookingStatus(err.message||"Não foi possível consultar os horários. Tente novamente.");if(!api.hasSession())msg(err.message);}
       });
     };

   }
   try{await loadOverview()}catch(err){msg(err.message)}
   const noticeTab=root.querySelector('[data-customer-tab="notifications"]');api.relationship("list").then(result=>{if(noticeTab?.isConnected)customerNoticeBadge(result)}).catch(()=>{});
 }
 async function invitePage(tokens){
   root.innerHTML='<div class="auth-wrap"><section class="auth-card"><p>Validando o link de confirmação…</p></section></div>';
   try{
     await api.beginInvitation(tokens);
     await api.logout();
     loginPage("E-mail confirmado. Após a liberação do cadastro pelo estúdio, entre com seu CPF e data de nascimento.");
   }catch(err){loginPage(err.message)}
 }
 if(inviteTokens)invitePage(inviteTokens);else if(new URLSearchParams(location.search).get("certificado")==="1")academyVerifyPage();else if(!receiptKey&&new URLSearchParams(location.search).get("aluna")==="1")studentLoginPage();else if(!receiptKey&&!fragment.has("error")&&performance.getEntriesByType("navigation")[0]?.type==="reload"&&api.resume)api.resume().then(data=>{if(!data)return loginPage();catalog=data;return showPage()}).catch(()=>loginPage());else loginPage(fragment.has("error")?"Link inválido ou expirado. Solicite outro ao estúdio.":"");
})();



