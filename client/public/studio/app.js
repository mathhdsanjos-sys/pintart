"use strict";
const paths={dashboard:'<rect x="3" y="3" width="7" height="7" rx="1"/><rect x="14" y="3" width="7" height="7" rx="1"/><rect x="3" y="14" width="7" height="7" rx="1"/><rect x="14" y="14" width="7" height="7" rx="1"/>',calendar:'<rect x="3" y="5" width="18" height="16" rx="2"/><path d="M16 3v4M8 3v4M3 10h18M8 14h2m4 0h2m-8 3h2"/>',users:'<path d="M16 21v-2a4 4 0 0 0-4-4H7a4 4 0 0 0-4 4v2m19 0v-2a4 4 0 0 0-3-3.9M15 3.2a4 4 0 0 1 0 7.6"/><circle cx="9.5" cy="7" r="4"/>',palette:'<path d="M12 3a9 9 0 1 0 0 18h2a2 2 0 0 0 1-3.7 2 2 0 0 1 1-3.7h2a3 3 0 0 0 3-3C21 6.5 17 3 12 3Z"/><circle cx="7.5" cy="11" r=".7"/><circle cx="10" cy="6.8" r=".7"/><circle cx="15" cy="7" r=".7"/>',wallet:'<rect x="3" y="5" width="18" height="15" rx="2"/><path d="M3 9h18M16 15h2M5 5l12-2"/>',box:'<path d="M3 7l9-4 9 4v10l-9 4-9-4V7m0 0 9 4 9-4m-9 4v10m-5-16 9 4"/>',truck:'<path d="M3 6h13v11H3zM16 10h3l3 4v3h-6"/><circle cx="7" cy="18" r="2"/><circle cx="18" cy="18" r="2"/>',chart:'<path d="M3 3v18h18M7 16v-5m5 5V6m5 10v-7"/>',image:'<rect x="3" y="3" width="18" height="18" rx="2"/><circle cx="8.5" cy="8.5" r="1.5"/><path d="m21 16-5-5L5 21"/>',bag:'<path d="M4 8h16l1 13H3L4 8Zm4 0V6a4 4 0 0 1 8 0v2"/>',course:'<path d="m2 10 10-5 10 5-10 5-10-5Zm4 2v5q6 5 12 0v-5m4-2v7"/>',message:'<path d="M20 11.5a8 8 0 0 1-8.5 8.5A9 9 0 0 1 8 19l-5 2 1.5-5A8.5 8.5 0 1 1 20 11.5Z"/><path d="M8 10h8m-8 4h5"/>',megaphone:'<path d="m3 11 17-6v14L3 13v-2Zm4 2 2 7h3l-2-6M22 10v4"/>',settings:'<circle cx="12" cy="12" r="3"/><path d="m9 3-1 3-3 1-2 4 2 2 1 4 3 1 2 3 3-1 2-3 4-1 1-4-3-2-1-4-4-1-2-2Z"/>',profile:'<rect x="3" y="4" width="18" height="16" rx="2"/><circle cx="8" cy="10" r="2"/><path d="M5 16q3-4 6 0m3-6h4m-4 4h4"/>',external:'<path d="M13 5h6v6m0-6-9 9m7-1v6H5V7h6"/>',bell:'<path d="M18 8a6 6 0 0 0-12 0c0 7-3 7-3 9h18c0-2-3-2-3-9m-8 12a2 2 0 0 0 4 0"/>',plus:'<path d="M12 5v14M5 12h14"/>',download:'<path d="M12 3v12m-5-5 5 5 5-5M4 15v5h16v-5"/>',clock:'<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',alert:'<path d="m12 3 10 17H2L12 3Zm0 6v4m0 3v.5"/>',check:'<path d="m5 12 4 4L19 6"/>',search:'<circle cx="10.5" cy="10.5" r="6.5"/><path d="m16 16 5 5"/>',edit:'<path d="m15 4 5 5M4 20l4-1L21 6l-3-3L5 16l-1 4Z"/>',close:'<path d="m6 6 12 12M6 18 18 6"/>',menu:'<path d="M4 6h16M4 12h16M4 18h16"/>',left:'<path d="m15 5-7 7 7 7"/>',right:'<path d="m9 5 7 7-7 7"/>',gift:'<rect x="3" y="9" width="18" height="4" rx="1"/><path d="M5 13v8h14v-8M12 9v12m0-12c-8 0-7-7-2-5 2 1 2 5 2 5Zm0 0c8 0 7-7 2-5-2 1-2 5-2 5Z"/>',cash:'<rect x="2" y="5" width="20" height="14" rx="2"/><circle cx="12" cy="12" r="3"/><path d="M5 12h1m12 0h1"/>',heart:'<path d="M20 5c-3-3-7 0-8 2-1-2-5-5-8-2-5 5 2 12 8 16 6-4 13-11 8-16Z"/>',list:'<path d="M8 6h13M8 12h13M8 18h13M3 6h1M3 12h1M3 18h1"/>',trash:'<path d="M3 6h18M9 6V3h6v3M5 6l1 15h12l1-15M10 10v7m4-7v7"/>',chevron:'<path d="m7 10 5 5 5-5"/>',copy:'<rect x="8" y="8" width="12" height="12" rx="2"/><path d="M16 8V4H4v12h4"/>',info:'<circle cx="12" cy="12" r="9"/><path d="M12 11v6m0-10V7.5"/>'};
const icon=(name)=>'<svg class="ico" aria-hidden="true" viewBox="0 0 24 24">'+(paths[name]||paths.info)+'</svg>';
const e=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));const money=v=>Number(v||0).toLocaleString('pt-BR',{style:'currency',currency:'BRL'});const num=v=>Number(v||0).toLocaleString('pt-BR',{maximumFractionDigits:2});const id=()=>globalThis.crypto?.randomUUID?.()||Date.now().toString(36)+Math.random().toString(36).slice(2);const today=new Intl.DateTimeFormat('sv-SE',{timeZone:'America/Sao_Paulo'}).format(new Date());const day=(offset=0,base=today)=>{const d=new Date(base+'T12:00:00');d.setDate(d.getDate()+offset);return d.toISOString().slice(0,10)};const fmt=(d,opts={day:'2-digit',month:'short'})=>d?new Date(d+'T12:00:00').toLocaleDateString('pt-BR',opts):'—';const mins=t=>Number(t.split(':')[0])*60+Number(t.split(':')[1]);const hour=m=>String(Math.floor(m/60)).padStart(2,'0')+':'+String(m%60).padStart(2,'0');const status=(s)=>'<span class="status '+({'Confirmado':'green','Concluído':'green','Pago':'green','Ativo':'green','Comprado':'green','Pendente':'amber','Pré-agendado':'amber','Aguardando confirmação':'amber','Aguardando':'amber','A pagar':'amber','Recompra':'amber','No show':'red','Cancelado':'red','Atrasado':'red','Bloqueado':'red','Pedido realizado':'blue','Agendado':'blue','Rascunho':'nude'}[s]||'')+'">'+e(s)+'</span>';
const blank=()=>({costControl:{lots:[],visits:[]},mediaCategories:{gallery:[],products:[]},recurrences:[],recurrencePlans:[],notificationReads:{},fiscalYears:[],fiscalMonths:[],fiscalTasks:[],fiscalInvoices:[],supplierQuotes:[],clients:[],services:[],appointments:[],stock:[],stockPackages:[],kits:[],suppliers:[],ledger:[],wait:[],shopping:{},movements:[],rules:[{id:'r1',name:'Lembrete de atendimento',when:'24h e 2h antes',text:'Olá, {{nome_cliente}}! Seu horário está chegando. Confirme sua presença.',on:false},{id:'r2',name:'Manutenção próxima',when:'7 dias antes · no dia · 3 dias depois',text:'Sua manutenção está próxima. Vamos reservar seu horário?',on:false},{id:'r3',name:'Aniversário',when:'Diariamente às 09h',text:'Feliz aniversário, {{nome_cliente}}!',on:false},{id:'r4',name:'Pós-aplicação',when:'48h após concluir',text:'Está satisfeita com o resultado?',on:false},{id:'r5',name:'Retenção preventiva',when:'2h após concluir, sem novo agendamento',text:'Que tal reservar seu próximo horário?',on:false}],notices:[],gallery:[],products:[],courses:[],exam:[],revisions:[],settings:{studio:'Pintart',professional:'Raquel',portalTitle:'Seu tempo, seu cuidado.',portalSubtitle:'Escolha seu cuidado e acompanhe suas visitas ao estúdio.',portalAbout:'',portalAddress:'',portalAdditional:'',portalShowPix:true,portalRules:'',portalLogo:'',portalCover:'',email:'',phone:'',pix:'',pixName:'',pixCity:'',portalPix:false,portalWait:false,portalCashback:false,days:'Segunda, quarta e quinta',start:'09:00',end:'18:00',months:3,priority:80,portalPriority:false,priorityReleaseDays:2,waitMinutes:45,maxNoShow:3,noShowDays:90,noShowAction:'Exigir sinal',cashback:5,stockWeeks:0,stockVisits:0,weekly:9,signal:25,group:true,shop:false,loyalty:true,publicOpen:false,rate:0,limit:0}});
let state=null, cloudStatus='offline', cloudError='', lastSaved=null, authMode='login';
function hydrate(payload){const initial=blank();return {...initial,...payload,settings:{...initial.settings,...payload.settings,stockWeeks:0,stockVisits:0}}}
function authPage(message=''){
 const a=document.getElementById('app');
 const title=authMode==='register'?'Primeiro acesso':'Acesso administrativo';
 a.innerHTML='<div class="auth-wrap"><section class="auth-card"><img class="official-login-logo" src="./logo-pintart.webp" alt="Pintart Esmalteria"><h1>'+title+'</h1><p class="muted">Gestão do Studio · acesso restrito às contas autorizadas.</p>'+(!StudioCloud.configured?'<div class="callout">O projeto Supabase da Pintart ainda não foi configurado. Esta versão não permite armazenar dados no navegador.</div>':'<form id="authForm"><div class="field"><label for="loginEmail">E-mail</label><input id="loginEmail" type="email" name="email" autocomplete="email" required></div><div class="field"><label for="loginPassword">Senha</label><input id="loginPassword" type="password" name="password" autocomplete="'+(authMode==='register'?'new-password':'current-password')+'" required minlength="8"></div><div id="authMessage" class="auth-message" role="status">'+e(message)+'</div><button class="btn primary" type="submit">'+(authMode==='register'?'Criar conta e confirmar e-mail':'Entrar')+'</button>'+(StudioCloud.registrationOpen?'<button class="btn" type="button" data-act="authMode">'+(authMode==='register'?'Já tenho conta':'Primeiro acesso')+'</button>':'')+'</form>')+'<p class="small muted" style="margin:16px 0 0">Acesso administrativo restrito. Clientes convidadas utilizam a área da cliente.</p>'+(StudioCloud.hasRemembered?.()?'<div class="auth-register"><p class="small muted">'+(StudioCloud.isRememberedLocked?.()?'Navegador lembrado. Entre com a mesma conta para desbloquear sem novo código.':'Há uma sessão lembrada neste navegador.')+'</p>'+(!StudioCloud.isRememberedLocked?.()?btn('Retomar sessão lembrada','resumeRemembered','smallbtn'):'')+btn('Esquecer este navegador','forgetBrowser','smallbtn')+'</div>':'')+'</section></div>';
}
function openAdministrativePayload(payload){state=hydrate(payload);lastSaved=JSON.stringify(state);render();refreshPortal();if(page==='launch')refreshLaunch();if(page==='automations')loadAutomation().finally(()=>refreshCare())}
function resetAdministrativeSession(message=''){serviceOpenCategories.clear();projectionStart=currentMonth;projectionDetail=currentMonth;projectionHorizon=12;cardFilter='';portalRowsError='';portalWaitError='';period='month';ledgerAnchor=today;ledgerFrom=today.slice(0,7)+'-01';ledgerTo=today;ledgerOrigin='';ledgerMethod='';ledgerType='';salesRows=null;salesCourses=[];salesCurrent=null;salesFilter='';academyRows=null;academyCurrent=null;academyLesson=null;careRows=null;careFilter='all';productMetrics=null;sidebarScroll=0;workspaceEpoch++;workspaceBalances=null;recSelected='';recDraft=null;clearReceipts();document.querySelector('.cloud-block')?.remove();taxScenario={};quoteProduct='';supplierCategory='';financeHistory=null;financeDocsData=null;financeAuditData=null;accountingEmailData=null;launchInfo=null;launchError='';portalRows=null;portalWaitRows=null;automationRows=null;emailStatus=null;relationshipRows=null;relationshipFilter='all';relationshipKind='all';dailyReportData=null;dailyHistoryFrom='';dailyHistoryTo='';dailyHistoryOffset=0;productMetrics=null;state=null;lastSaved=null;page='dashboard';authMode='login';close();authPage(message)}
function mfaLoginPage(factors){
 const app=document.getElementById('app');
 app.innerHTML='<div class="auth-wrap"><section class="auth-card"><img class="official-login-logo" src="./logo-pintart.webp" alt="Pintart Esmalteria"><h1>Verificação em dois fatores</h1><p class="muted">Abra seu aplicativo autenticador e digite o código atual de seis dígitos para continuar.</p><form id="mfaLoginForm"><div class="field"><label for="mfaFactor">Autenticador</label><select id="mfaFactor">'+factors.map(f=>'<option value="'+e(f.id)+'">'+e(f.name)+'</option>').join('')+'</select></div><div class="field"><label for="mfaCode">Código de verificação</label><input id="mfaCode" type="password" inputmode="numeric" autocomplete="one-time-code" pattern="[0-9]{6}" maxlength="6" required></div>'+(StudioCloud.canRemember?.()?'<label class="checkbox field" style="display:flex;flex-direction:row"><input id="mfaRemember" type="checkbox" checked> Lembrar este navegador por 30 dias (somente dispositivo particular)</label><p class="small muted">Quem usar este navegador poderá acessar a sessão. Desmarque em computadores compartilhados.</p>':'<p class="small muted">Neste navegador, a sessão não pode ser lembrada com segurança. Você precisará autenticar novamente após fechar a página.</p>')+'<div id="mfaLoginMessage" class="auth-message" role="status" aria-live="polite"></div><button class="btn primary" type="submit">Confirmar código e entrar</button><button class="btn" type="button" id="mfaCancel">Voltar ao login</button></form><p class="small muted" style="margin-top:16px">Não envie o código por mensagens. Se perdeu o autenticador, use outro previamente cadastrado ou procure o administrador.</p></section></div>';
 const form=app.querySelector('form'),code=app.querySelector('#mfaCode'),picker=app.querySelector('#mfaFactor'),message=app.querySelector('#mfaLoginMessage'),submit=form.querySelector('button[type=submit]'),cancel=app.querySelector('#mfaCancel');
 cancel.addEventListener('click',async()=>{cancel.disabled=true;submit.disabled=true;await StudioCloud.logout();resetAdministrativeSession()});
 form.addEventListener('submit',async ev=>{
   ev.preventDefault();if(submit.disabled)return;
   submit.disabled=true;cancel.disabled=true;message.textContent='Verificando…';
   try{const remember=!!app.querySelector("#mfaRemember")?.checked;openAdministrativePayload(await StudioCloud.verifyLogin(picker.value,code.value,remember));if(remember){const until=StudioCloud.rememberedUntil?.();notify(until?"Navegador lembrado até "+new Date(until*1000).toLocaleString("pt-BR",{timeZone:"America/Sao_Paulo"}):"Autenticação concluída; navegador não pôde ser lembrado.")}}
   catch(err){if(!StudioCloud.awaitingMfa())resetAdministrativeSession(err.message);else message.textContent=err.message}
   finally{code.value='';submit.disabled=false;cancel.disabled=false;code.focus()}
 });
 code.focus();
}
function blockedOverlay(detail){
 let old=document.querySelector('.cloud-block');if(old)old.remove();
 let box=document.createElement('div');box.className='cloud-block';box.innerHTML='<section class="auth-card"><h1>Sincronização interrompida</h1><p>'+e(detail)+'</p><div class="callout">A alteração local pode não ter sido gravada. Para não sobrescrever informações de outra sessão, o painel foi bloqueado.</div><div class="actions"><button class="btn primary" data-act="reloadCloud">Recarregar do banco (descartar alterações locais)</button><button class="btn" data-act="downloadUnsaved">Salvar cópia local criptografada</button><button class="btn" data-act="discardExpiredSession">Sair e descartar alterações locais</button></div></section>';document.body.appendChild(box);
}
StudioCloud.subscribe((status,detail)=>{cloudStatus=status;cloudError=detail||'';let indicator=document.getElementById('cloudIndicator');if(indicator){indicator.className='cloud-sync '+status;indicator.textContent=status==='saving'?'Sincronizando…':status==='error'?'Falha de sincronização':status==='online'?'Nuvem sincronizada':'Desconectado'}if(status==='error'&&state)blockedOverlay(detail)});
function save(){if(!state||!StudioCloud.hasSession()||StudioCloud.isBlocked())return;const serialized=JSON.stringify(state);if(lastSaved===serialized)return;lastSaved=serialized;launchInfo=null;StudioCloud.save(state).catch(()=>{});}
if(/(?:^#|&)(?:access_token|refresh_token|error|error_code)=/.test(location.hash)){history.replaceState(null,'',location.pathname+location.search)}
let page=location.hash.slice(1)||'dashboard',tab='',date=today,filter='',menu=false,portalService='',portalPhoto='',period='month',ledgerAnchor=today,ledgerFrom=today.slice(0,7)+'-01',ledgerTo=today,ledgerOrigin='',ledgerMethod='',ledgerType='',reportMonth=today.slice(0,7);let taxYear=today.slice(0,4),taxScenario={},quoteProduct='',supplierCategory='';let toastTimer;let financeHistory=null,financeLoading=false;let launchInfo=null,launchError="",launchBusy=false;
const client=x=>state.clients.find(c=>c.id===x)||{name:'Cliente removida',cashback:0};const service=x=>state.services.find(s=>s.id===x)||{name:'Serviço removido',price:0,duration:60};const kitCost=k=>(k?.items||[]).reduce((a,b)=>a+b.cost/b.qty*b.consume,0);const stockTotal=p=>StudioRules.usableStock(state,p,today);const usableSealed=p=>p.trackPackages?StudioRules.packageRows(state,p.id).filter(x=>x.status==="sealed"&&StudioRules.usablePackage(x,today)&&x.acquiredOn<=today).length:p.sealed;const stockVisits=p=>p.usage>0?Math.floor(stockTotal(p)/p.usage):0;const stockWeeks=p=>stockVisits(p)/Math.max(1,state.settings.weekly);const stockAlert=p=>!isArchived(p)&&(usableSealed(p)===0||usableSealed(p)<=p.min);const stockReason=p=>usableSealed(p)===0?'Sem unidade lacrada válida':'Estoque válido mínimo';const stockCost=p=>p.qty>0?p.cost/p.pack:0;
const currentMonth=today.slice(0,7);const ledgerRowsOrigin=x=>x.courseSaleId?'courses':x.appointmentId||x.pixAdvanceFor||x.pixRefundFor?'services':x.fixedExpenseId?'fixed':x.purchaseId?'purchases':'other';const ledgerDateMatches=d=>{const r=ledgerExportPeriod();return StudioRules.isDate(d)&&d>=r.from&&d<=r.to};const visibleLedger=()=>state.ledger.filter(x=>ledgerDateMatches(x.date)&&(!ledgerOrigin||ledgerRowsOrigin(x)===ledgerOrigin)&&(!ledgerType||x.type===ledgerType)&&(!ledgerMethod||x.method===ledgerMethod||x.method==='Misto'&&x.payments?.some(p=>p.method===ledgerMethod)));const sum=(a,type)=>a.filter(x=>x.type===type&&x.status==='Pago').reduce((s,x)=>s+x.amount,0);const nextMaint=c=>{let a=state.appointments.filter(x=>x.client===c.id&&x.status==='Concluído'&&!service(x.service).secondary&&service(x.service).maintenance>0).sort((a,b)=>b.date.localeCompare(a.date))[0];let last=a?.date||c.last;return last?day(a?service(a.service).maintenance:21,last):''};const upcoming=()=>activeRows('clients').map(c=>({...c,next:nextMaint(c)})).filter(c=>c.next&&c.next<=day(7)).sort((a,b)=>a.next.localeCompare(b.next));const findWait=()=>state.wait.filter(x=>x.status==='Aguardando');
const navs=[['OPERAÇÃO',[['dashboard','dashboard','Visão geral'],['agenda','calendar','Agenda'],['portalRequests','calendar','Solicitações do portal'],['clients','users','Clientes'],['services','palette','Serviços e preços']]],['GESTÃO',[['finance','wallet','Financeiro'],['inventory','box','Estoque e insumos'],['costControl','cash','Consumo e custos'],['suppliers','truck','Fornecedores'],['tax','chart','Fiscal e tributário'],['automations','message','WhatsApp e automações']]],['RELACIONAMENTO',[['portalShare','external','Portal da cliente'],['portalEditor','profile','Aparência e regras'],['gallery','image','Álbum de inspirações'],['courses','course','Cursos e publicações'],['notices','megaphone','Comunicados'],['store','bag','Vitrine e métricas'],['profile','profile','Perfil e contato']]],['ADMINISTRAÇÃO',[['launch','check','Preparar operação'],['settings','settings','Configurações']]]];
const labels=Object.fromEntries(navs.flatMap(g=>g[1].map(n=>[n[0],n[2]])));const btn=(label,action,cls='',ic='')=>'<button class="btn '+cls+'" data-act="'+e(action)+'">'+(ic?icon(ic):'')+e(label)+'</button>';const link=(label,p)=>'<button class="linkbtn" data-page="'+e(p)+'">'+e(label)+' '+icon('right')+'</button>';const pageBtn=(label,p,cls='',ic='')=>'<button class="btn '+cls+'" data-page="'+e(p)+'">'+(ic?icon(ic):'')+e(label)+'</button>';const empty=(s)=>'<div class="empty">'+e(s)+'</div>';const head=(title,subtitle,actions='')=>'<div class="pagehead"><div><h1>'+e(title)+'</h1><p>'+e(subtitle)+'</p></div><div class="actions">'+actions+'</div></div>';const panel=(title,subtitle,content,action='')=>'<section class="card panel"><div class="panel-head"><div><h2>'+e(title)+'</h2>'+(subtitle?'<p>'+e(subtitle)+'</p>':'')+'</div>'+(action?'<div class="actions panel-actions">'+action+'</div>':'')+'</div>'+content+'</section>';const kpi=(label,value,foot,ic,cls='')=>'<div class="card kpi"><div class="kpi-top"><span>'+label+'</span><span class="kpi-icon '+cls+'">'+icon(ic)+'</span></div><div class="kpi-val">'+value+'</div><div class="kpi-foot">'+foot+'</div></div>';const tabbar=(items)=>'<div class="tabs" role="group" aria-label="Seções desta área">'+items.map(([key,label])=>'<button class="tab '+(tab===key?'active':'')+'" data-tab="'+e(key)+'" aria-pressed="'+(tab===key?'true':'false')+'">'+e(label)+'</button>').join('')+'</div>';const actionColumn=h=>h===''||/^(ações|ação|opções|acesso)$/i.test(String(h||'').trim());
const table=(heads,rows,actions='',search=true)=>{
 const compact=heads.length<=8,labels=heads.map(h=>String(h||'Ações'));
 const header='<thead role="rowgroup"><tr role="row">'+heads.map((h,i)=>'<th role="columnheader" scope="col"'+(actionColumn(h)?' class="table-action-head"':'')+'>'+e(labels[i])+'</th>').join('')+'</tr></thead>';
 const body='<tbody role="rowgroup">'+rows.map(r=>'<tr role="row">'+r.map((c,i)=>'<td role="cell" data-label="'+e(labels[i]||'')+'"'+(actionColumn(heads[i])?' class="table-action-cell"':'')+'>'+(actionColumn(heads[i])?'<div class="table-actions">'+c+'</div>':c)+'</td>').join('')+'</tr>').join('')+'</tbody>';
 return '<section class="card tablecard '+(compact?'compact-table':'wide-table')+'">'+((search||actions)?'<div class="toolbar">'+(search?'<label class="search">'+icon('search')+'<input id="search" aria-label="Buscar registros" placeholder="Buscar registros" value="'+e(filter)+'"></label>':'')+(actions?'<div class="actions">'+actions+'</div>':'')+'</div>':'')+(!compact?'<p class="table-scroll-hint">Deslize para ver todas as colunas.</p>':'')+'<div class="tablewrap"'+(!compact?' tabindex="0" role="region" aria-label="Tabela com rolagem horizontal"':'')+'><table role="table">'+header+body+'</table></div>'+(!rows.length?empty('Nenhum registro encontrado.'):'')+'<div class="tablefoot">'+rows.length+' registro'+(rows.length===1?'':'s')+'</div></section>';
};const match=(x)=>!filter||JSON.stringify(x).toLowerCase().includes(filter.toLowerCase());const field=(name,label,value='',type='text',attrs='',full=false)=>'<div class="field '+(full?'full':'')+'"><label for="f_'+name+'">'+e(label)+'</label><input id="f_'+name+'" name="'+name+'" type="'+type+'" value="'+e(PintartPhone.displayField(name,value,type))+'" '+attrs+'></div>';const select=(name,label,opts,value='',full=false)=>'<div class="field '+(full?'full':'')+'"><label for="f_'+name+'">'+e(label)+'</label><select name="'+name+'" id="f_'+name+'">'+opts.map(o=>{let [v,l]=Array.isArray(o)?o:[o,o];return '<option value="'+e(v)+'" '+(String(v)===String(value)?'selected':'')+'>'+e(l)+'</option>'}).join('')+'</select></div>';const area=(name,label,value='')=>'<div class="field full"><label for="f_'+name+'">'+e(label)+'</label><textarea id="f_'+name+'" name="'+name+'">'+e(value)+'</textarea></div>';const check=(name,label,v=false)=>'<label class="checkbox field full" style="display:flex;flex-direction:row"><input name="'+name+'" type="checkbox" '+(v?'checked':'')+'>'+e(label)+'</label>';const notify=(t)=>{document.getElementById('toast').textContent=cloudStatus==='saving'?'Alteração local; sincronizando com o Supabase…':t;document.getElementById('toast').classList.add('show');clearTimeout(toastTimer);toastTimer=setTimeout(()=>document.getElementById('toast').classList.remove('show'),3500)};
const publicHttps=v=>{try{const u=new URL(String(v||''));return u.protocol==='https:'&&!u.username&&!u.password?u.href:''}catch{return ''}};
function photoField(name,label,value){
 return field(name,label,value||'','url','maxlength="2000"',true)+'<div class="field full"><label>Enviar foto pública (JPG, PNG ou WebP · até 3 MB)</label><input type="file" data-public-photo="'+e(name)+'" accept="image/jpeg,image/png,image/webp"><small>Use somente imagens que deseja publicar para as clientes.</small></div>';
}
function bindPhotoUploads(){
 document.querySelectorAll('#modalForm [data-public-photo]').forEach(input=>input.addEventListener('change',async()=>{
   const file=input.files?.[0];if(!file)return;
   if(!window.confirm('Esta imagem será armazenada como conteúdo público da Pintart. Confirma o envio?')){input.value='';return;}
   const target=document.getElementById('f_'+input.dataset.publicPhoto),submit=input.form?.querySelector('button[type=submit]');
   input.disabled=true;if(submit)submit.disabled=true;
   const error=document.getElementById('modalError');
   try{const url=await StudioCloud.uploadPublicPhoto(file);if(target)target.value=url;notify('Foto enviada. Salve as alterações para publicar.');}
   catch(err){if(error)error.textContent=err.message;else notify(err.message)}
   finally{input.value='';input.disabled=false;if(submit)submit.disabled=false}
 }));
}
let sidebarScroll=0;
function render(){const oldNav=document.querySelector('.navwrap');if(oldNav)sidebarScroll=oldNav.scrollTop||0;if(!state){authPage();return}if(page==='portal'){document.getElementById('app').innerHTML=portal();return}if(!labels[page])page='dashboard';const nav=navs.map(([g,items])=>'<div class="navgroup">'+g+'</div>'+items.map(([p,i,label])=>'<button class="nav '+(page===p?'active':'')+'" data-page="'+p+'">'+icon(i)+'<span>'+label+'</span>'+(p==='inventory'&&state.stock.filter(stockAlert).length?'<span class="num">'+state.stock.filter(stockAlert).length+'</span>':p==='portalRequests'&&(portalWaitRows||[]).some(w=>w.status==='Aguardando')?'<span class="num">'+(portalWaitRows||[]).filter(w=>w.status==='Aguardando').length+'</span>':'')+'</button>').join('')).join('');document.getElementById('app').innerHTML='<div class="shell '+(menu?'menuopen':'')+'"><div class="overlay" data-act="menu"></div><aside class="sidebar"><button class="brand" data-page="profile"><img src="'+e(publicHttps(state.settings.portalLogo)||'./logo-pintart.webp')+'" alt="Pintart Esmalteria"><small>GESTÃO DO STUDIO</small></button><div class="navwrap">'+nav+'</div><div class="sidebottom"><button class="nav" data-page="portal">'+icon('external')+' Prévia do portal</button><div class="sidefoot"><span><i class="demo-dot"></i> '+(location.hostname==='pintart-esmalteria.netlify.app'?'Operação oficial':location.hostname==='pintart-seven.vercel.app'?'Endereço antigo · use a Netlify':'Ambiente de testes · confira o banco')+'</span><span>v1.0</span></div></div></aside><div class="workspace"><header class="topbar"><button class="iconbtn mobilemenu" aria-label="Menu" data-act="menu">'+icon('menu')+'</button><div class="breadcrumb">Gestão '+icon('right')+' <strong>'+e(labels[page])+'</strong></div><div class="topright"><span id="cloudIndicator" class="cloud-sync '+cloudStatus+'">'+(cloudStatus==='saving'?'Sincronizando…':cloudStatus==='online'?'Nuvem sincronizada':'Desconectado')+'</span><button class="iconbtn" data-act="alerts" aria-label="Notificações">'+icon('bell')+(unreadNotifications().length?'<i class="red-dot"></i>':'')+'</button><button class="user" data-act="signout"><span class="avatar">'+e(state.settings.professional[0]||'R')+'</span><div><strong>'+e(state.settings.professional)+'</strong><small>Segurança da sessão</small></div>'+icon('chevron')+'</button></div></header><main class="content">'+views[page]()+'</main></div></div>';const newNav=document.querySelector('.navwrap');if(newNav)newNav.scrollTop=sidebarScroll}
function dashboard(){let a=state.appointments.filter(a=>a.date===today&&a.status!=='Cancelado').sort((a,b)=>a.time.localeCompare(b.time));let ledger=state.ledger.filter(x=>x.date.startsWith(currentMonth)),income=sum(ledger,'Entrada'),expenses=sum(ledger,'Saída'),maint=upcoming(),alerts=state.stock.filter(stockAlert),capacity=StudioRules.dayCapacity(state,today),occupied=StudioRules.agendaMetrics(state,[today],today).occupied,occup=capacity?Math.min(100,Math.round(occupied/capacity*100)):0;let data=Array.from({length:6},(_,i)=>{let start=day(-35+i*7),end=day(-29+i*7);let all=state.ledger.filter(x=>x.date>=start&&x.date<=end);return {label:fmt(start,{day:'2-digit',month:'2-digit'}),in:sum(all,'Entrada'),out:sum(all,'Saída')}});let max=Math.max(1000,...data.map(x=>Math.max(x.in,x.out)));max=Math.ceil(max/500)*500;let chart='<div class="legend"><span><i class="key"></i> Entradas</span><span><i class="key nude"></i> Saídas</span></div><div class="chart"><div class="yaxis">'+[max,max*.75,max*.5,max*.25,0].map(n=>'<span>'+num(n)+'</span>').join('')+'</div><div class="plot">'+data.map(x=>'<div class="bars"><div title="Entradas: '+money(x.in)+'" class="bar" style="height:'+x.in/max*100+'%"></div><div title="Saídas: '+money(x.out)+'" class="bar expense" style="height:'+x.out/max*100+'%"></div><div class="bar-label">'+x.label+'</div></div>').join('')+'</div></div><div class="chart-footer"><span>Resultado do mês</span><strong class="'+(income>=expenses?'positive':'negative')+'">'+money(income-expenses)+'</strong></div>';let agenda=StudioRules.blocksOn(state,today).map(b=>'<div class="agenda-item"><span class="time">'+e(b.start)+'</span><span class="vline"></span><div class="agenda-main"><strong>'+e(b.title)+'</strong><small>Bloqueio pessoal · até '+e(b.end)+'</small></div>'+status('Bloqueado')+'</div>').join('')+a.slice(0,5).map(x=>'<div class="agenda-item"><span class="time">'+e(x.time)+'</span><span class="vline"></span><div class="agenda-main"><strong>'+e(client(x.client).name)+'</strong><small>'+e(service(x.service).name)+' · '+x.duration+' min</small></div>'+apptStatus(x)+'</div>').join('')||empty('Nenhum horário hoje.');let tasks=[...(StudioRules.fixedReminders(state,today).length?[[StudioRules.fixedReminders(state,today).length+' despesas fixas em atenção','Confira os vencimentos e pagamentos','finance','wallet']]:[]),...alerts.slice(0,2).map(p=>[p.name,stockReason(p)+' · '+num(stockTotal(p))+' '+e(p.measure),'inventory','box']),...(maint.length?[[maint.length+' clientes com manutenção próxima','Inclui manutenções atrasadas','clients','clock']]:[]),...(findWait().length?[[findWait().length+' clientes na lista de espera','Confira as próximas vagas','agenda','list']]:[]),...(state.clients.some(c=>StudioRules.paymentAttention(c.notes)||StudioRules.overdueClientEntries(state,c.id,today).length)?[[state.clients.filter(c=>StudioRules.paymentAttention(c.notes)||StudioRules.overdueClientEntries(state,c.id,today).length).length+' clientes com atenção de pagamento','Confira pendências e prepare lembretes','automations','wallet']]:[])];let birthdays=state.clients.filter(c=>Array.from({length:8},(_,i)=>day(i).slice(5)).includes(c.birth?.slice(-5)));
return head('Visão geral','Olá, '+state.settings.professional+'! '+fmt(today,{weekday:'long',day:'numeric',month:'long',year:'numeric'}),btn('Exportar resumo','export:ledger','','download')+btn('Novo agendamento','booking','primary','plus'))+'<div class="grid kpis">'+kpi('Faturamento do mês',money(income),'<span class="positive">'+state.ledger.filter(x=>x.type==='Entrada'&&x.date.startsWith(currentMonth)).length+' entradas</span> registradas','wallet')+kpi('Resultado líquido',money(income-expenses),'Após saídas pagas','chart','green')+kpi('Agenda de hoje',a.length+' <span style="font-size:15px;color:var(--muted)">atend.</span>',a.filter(x=>x.status==='Confirmado').length+' confirmados','calendar','nude')+kpi('Estoque em atenção',alerts.length+' <span style="font-size:15px;color:var(--muted)">itens</span>','<span class="warning">Recompra recomendada</span>','box','rose')+'</div><div class="dashboard-row">'+panel('Desempenho financeiro','Movimentação das últimas 6 semanas',chart,link('Ver financeiro','finance'))+panel('Agenda de hoje',fmt(today,{weekday:'long',day:'numeric',month:'long'}),agenda,link('Abrir agenda','agenda'))+'</div><div class="dashboard-row">'+panel('Central de atenção','Prioridades da operação','<div class="alerts">'+(tasks.map(([title,sub,p,i])=>'<button class="alertitem" data-page="'+p+'" style="text-align:left"><span class="alerticon">'+icon(i)+'</span><span class="alertinfo"><strong>'+e(title)+'</strong><p>'+e(sub)+'</p></span>'+icon('right')+'</button>').join('')||empty('Tudo em dia.'))+'</div>')+panel('Ocupação da agenda','Capacidade de atendimento do dia','<div class="occupancy"><div class="donut" style="--p:'+occup+'%"><b>'+occup+'%</b></div><div style="flex:1"><h3>'+a.length+' horários reservados</h3><p class="muted small" style="margin:6px 0">'+num(occupied/60)+'h ocupadas de '+num(capacity/60)+'h</p><div class="progress"><i style="width:'+occup+'%"></i></div><p class="muted small" style="margin-top:8px">Meta prioritária: '+state.settings.priority+'%</p></div></div><div style="margin-top:18px;padding-top:13px;border-top:1px solid var(--line)"><div class="listrow"><span>'+icon('gift')+' Aniversariantes próximos</span><strong>'+birthdays.length+'</strong></div>'+birthdays.map(c=>'<div class="listrow"><span>'+e(c.name)+'</span><span class="muted small">'+e(c.birth.slice(-2)+'/'+c.birth.slice(-5,-3))+'</span></div>').join('')+'</div>')+'</div>'}
// A abertura mensal é explícita; o mês inicial preserva a agenda corrente na migração.
function releasedMonths(){return Array.isArray(state.settings.openMonths)?state.settings.openMonths:['2026-12']}
function monthReleasePanel(){
 const rows=releasedMonths().filter(m=>m>=today.slice(0,7)).sort();
 return panel('Liberação mensal da agenda','Somente os meses liberados aparecem para novas reservas online. O expediente, bloqueios e atendimentos existentes continuam valendo.',(rows.length?rows.map(m=>'<div class="listrow"><strong>'+e(fmt(m+'-01',{month:'long',year:'numeric'}))+'</strong>'+btn('Fechar mês','closeMonth:'+m,'smallbtn danger')+'</div>').join(''):empty('Nenhum mês futuro liberado.'))+ '<p class="small muted">Fechar um mês não cancela os atendimentos já registrados.</p>',btn('Liberar mês','releaseMonth','primary','plus'));
}
function releaseMonth(){
 form('Liberar agenda de um mês',field('month','Mês',today.slice(0,7),'month','required min="'+today.slice(0,7)+'"'),async v=>{
  if(!/^\d{4}-\d{2}$/.test(v.month)||v.month<today.slice(0,7))throw Error('Escolha um mês atual ou futuro.');
  const draft=structuredClone(state);draft.settings.openMonths=[...new Set([...releasedMonths(),v.month])].sort();await masterCommit(draft,'Mês liberado para as clientes.');
 });
}
async function closeMonth(m){if(!confirm('Fechar este mês para novas reservas? Os agendamentos existentes serão preservados.'))return;try{const draft=structuredClone(state);draft.settings.openMonths=releasedMonths().filter(x=>x!==m);await masterCommit(draft,'Mês fechado para novas reservas.')}catch(err){notify(err.message)}}
let specialRequestCache=[];
async function specialRequests(){
 try{const rows=await StudioCloud.customerWorkspace('admin_special_list');specialRequestCache=Array.isArray(rows)?rows:[];
 dialog('Solicitações de horários especiais','<p class="muted">Pedidos fora da agenda normal não bloqueiam horários. Se aceitar, registre o atendimento manualmente na agenda antes de confirmá-lo à cliente.</p>'+ (specialRequestCache.length?specialRequestCache.map(r=>'<div class="listrow"><div><strong>'+e(r.client)+' · '+e(r.status)+'</strong><p>'+e(fmt(r.desired_date))+' às '+e(String(r.desired_time).slice(0,5))+'</p><p>'+e(r.message)+'</p>'+(r.reply?'<p><strong>Resposta:</strong> '+e(r.reply)+'</p>':'')+(r.offer?'<p><strong>Proposta: '+money(r.offer.total)+'</strong> · '+e(r.customer_decision||'Aguardando cliente')+'</p>':'')+'</div><div class="actions">'+(r.status==='Pendente'?btn('Responder','specialReply:'+r.id,'primary smallbtn'):'')+(r.phone?'<a class="btn smallbtn" target="_blank" rel="noopener noreferrer" href="https://wa.me/'+e(String(r.phone).replace(/\D/g,''))+'">WhatsApp</a>':'')+'</div></div>').join(''):empty('Nenhuma solicitação especial.')),null);
 }catch(err){notify(err.message)}
}
function specialReply(rid){const r=specialRequestCache.find(x=>x.id===rid);if(!r)return;form('Responder solicitação de '+r.client,'<p class="muted field full">'+e(fmt(r.desired_date))+' às '+e(String(r.desired_time).slice(0,5))+' · '+e(r.message)+'</p>'+select('status','Decisão',[['Respondido','Enviar mensagem'],['Aprovado','Enviar proposta'],['Recusado','Recusar']],'Respondido')+field('base_amount','Valor base do atendimento (R$; para proposta)','','number','min="0.01" step="0.01"')+select('surcharge_kind','Tipo de acréscimo',[['percent','Percentual (%)'],['fixed','Valor fixo (R$)']],'percent')+field('surcharge','Acréscimo (zero = mesma tarifa)',0,'number','min="0" step="0.01"')+field('reply','Mensagem para a cliente','','text','required minlength="2" maxlength="1000"',true),async v=>{await StudioCloud.customerWorkspace('admin_special_reply',{id:rid,status:v.status,reply:v.reply,base_amount:v.base_amount,surcharge:v.surcharge,surcharge_kind:v.surcharge_kind});notify('Resposta disponível no portal da cliente.');});}
function attendanceToday(){return new Intl.DateTimeFormat('sv-SE',{timeZone:'America/Sao_Paulo'}).format(new Date())}
function attendanceNow(){return new Intl.DateTimeFormat('en-GB',{timeZone:'America/Sao_Paulo',hour:'2-digit',minute:'2-digit',hourCycle:'h23'}).format(new Date())}
function attendanceStage(a){
 const x=StudioRules.attendanceProgress(a);
 if(a.status==='No show')return status('No show');
 if(a.status==='Cancelado'||a.status==='Concluído')return apptStatus(a);
 if(x.stage==='finished')return status('Procedimento encerrado');
 if(x.stage==='in_progress')return '<span class="status green">Em atendimento</span>';
 if(x.stage==='arrived')return '<span class="status '+(x.lateMinutes?'amber':'green')+'">'+(x.lateMinutes?'Chegou '+x.lateMinutes+' min atrasada':'Chegou no horário')+'</span>';
 return apptStatus(a);
}
function attendanceActions(a,compact=false){
 const x=StudioRules.attendanceProgress(a),active=['Pendente','Confirmado'].includes(a.status),sameDay=a.date===attendanceToday();
 if(['Cancelado','No show'].includes(a.status))return '';
 const next=!x.arrival?['arrival','Chegou agora']:!x.start?['start','Iniciar atendimento']:!x.end?['end','Encerrar procedimento']:null;
 return '<div class="actions attendance-actions">'+(active&&sameDay&&next?btn(next[1],'attendanceQuick:'+a.id+':'+next[0],'primary smallbtn'):'')+btn(compact?'Registrar ocorrência / editar':'Editar andamento','attendanceEdit:'+a.id,'smallbtn','edit')+'</div>';
}
function attendanceLivePanel(ap){
 if(date!==attendanceToday())return '';
 const current=ap.filter(a=>['Pendente','Confirmado'].includes(a.status)&&StudioRules.attendanceProgress(a).stage==='in_progress');
 const waiting=ap.filter(a=>['Pendente','Confirmado'].includes(a.status)&&StudioRules.attendanceProgress(a).stage==='arrived');
 const next=ap.find(a=>['Pendente','Confirmado'].includes(a.status)&&StudioRules.attendanceProgress(a).stage==='scheduled'&&a.time>=attendanceNow());
 const row=(label,a)=>'<div class="listrow"><div><small>'+e(label)+'</small><strong style="display:block">'+e(client(a.client).name)+'</strong><small>'+e(service(a.service).name)+' · '+e(a.time)+'</small></div>'+btn('Abrir atendimento','appointment:'+a.id,'smallbtn')+'</div>';
 return '<section class="card panel attendance-live" aria-label="Acompanhamento do dia"><div class="calendar-head"><h2>Acompanhamento do dia</h2><strong data-attendance-clock>'+e(attendanceNow())+'</strong></div><div data-attendance-live-rows>'+ (current.length?current.map(a=>row('Em atendimento',a)).join(''):'<p class="muted small">Nenhum atendimento iniciado.</p>')+waiting.map(a=>row('Aguardando início',a)).join('')+(next?row('Próximo horário',next):'')+'</div></section>';
}
function attendanceDetails(a){
 const x=StudioRules.attendanceProgress(a),events=[];
 if(x.arrival)events.push('Chegada: '+x.arrival+(x.lateMinutes?' · '+x.lateMinutes+' min de atraso':' · no horário'));
 if(x.start)events.push('Início: '+x.start);
 if(x.end)events.push('Término: '+x.end);
 if(x.unreportedBroken)events.push(x.unreportedBroken+' unha(s) quebrada(s) não informada(s)');
 if(x.unreportedCorner)events.push(x.unreportedCorner+' canto(s) não informado(s)');
 if(x.missingInfo)events.push('Informação do procedimento incompleta');
 if(x.procedureChanged)events.push('Procedimento alterado durante o atendimento');
 if(x.extraMinutes)events.push('Tempo adicional estimado: '+x.extraMinutes+' min');
 return '<section class="card panel attendance-detail"><h3>Andamento do atendimento</h3>'+attendanceStage(a)+(events.length?'<ul>'+events.map(v=>'<li>'+e(v)+'</li>').join('')+'</ul>':'<p class="muted small">Nenhuma etapa registrada.</p>')+attendanceActions(a)+'</section>';
}
async function attendanceQuick(aid,step){
 const a=state.appointments.find(x=>x.id===aid);
 if(!a||a.date!==attendanceToday())return notify('Use editar registro para atendimento de outra data.');
 try{
  const reopen=modalEl?.querySelector('.attendance-detail');
  const draft=StudioRules.quickAttendance(state,aid,step,attendanceNow());
  await masterCommit(draft,'Andamento atualizado.',()=>{if(reopen)appointment(aid);else close()});
 }catch(err){notify(err.message)}
}
function attendanceEdit(aid){
 const a=state.appointments.find(x=>x.id===aid);if(!a)return;
 const x=StudioRules.attendanceProgress(a);
 form('Andamento · '+client(a.client).name,
  field('arrival','Chegada',x.arrival||'','time')+field('start','Início',x.start||'','time')+field('end','Término',x.end||'','time')+
  field('unreportedBroken','Unhas quebradas não informadas',x.unreportedBroken||0,'number','min="0" max="10" step="1"')+
  field('unreportedCorner','Cantos quebrados não informados',x.unreportedCorner||0,'number','min="0" max="10" step="1"')+
  check('missingInfo','Informação do procedimento incompleta',x.missingInfo)+check('procedureChanged','Procedimento alterado durante o atendimento',x.procedureChanged)+
  field('extraMinutes','Tempo adicional estimado (min)',x.extraMinutes||0,'number','min="0" max="720" step="1"')+
  '<p class="muted small field full">Horários e ocorrências objetivas ficam disponíveis no histórico da cliente. Não escreva observações privadas aqui. O registro não modifica cobrança, serviço ou outros agendamentos.</p>',
  async v=>{const draft=StudioRules.updateAttendance(state,aid,v);await masterCommit(draft,'Andamento salvo.',()=>appointment(aid));});
}
function refreshAttendanceClock(){
 if(!state||page!=='agenda'||tab)return;
 const node=document.querySelector('[data-attendance-clock]');
 if(node)node.textContent=attendanceNow();
 const rows=document.querySelector('[data-attendance-live-rows]');
 if(rows&&date===attendanceToday()){
  const ap=state.appointments.filter(a=>a.date===date&&a.status!=='Cancelado').sort((a,b)=>a.time.localeCompare(b.time));
  const holder=document.createElement('div');holder.innerHTML=attendanceLivePanel(ap);
  const next=holder.querySelector('[data-attendance-live-rows]');
  if(next&&rows.innerHTML!==next.innerHTML)rows.innerHTML=next.innerHTML;
 }
}
function agenda(){
 const waiting=tab==='wait',rules=tab==='rules',blocks=StudioRules.blocksOn(state,date),hours=StudioRules.workHours(state.settings,date);
 const ap=state.appointments.filter(a=>a.date===date&&a.status!=='Cancelado').sort((a,b)=>a.time.localeCompare(b.time));
 const held=(portalRows||[]).filter(x=>x.payment_required&&x.status==='Solicitado'&&x.date===date&&(!x.payment_expires_at||new Date(x.payment_expires_at).getTime()>Date.now()));
 const start=day(-((new Date(date+'T12:00:00').getDay()+6)%7),date),week=Array.from({length:7},(_,i)=>day(i,start));
 const title=head('Agenda','Organize atendimentos, horários de funcionamento e compromissos pessoais.',btn('Solicitações especiais','specialRequests','','calendar')+btn('Horário excepcional','agendaException','','calendar')+btn('Bloquear horário','agendaBlock','','clock')+btn('Novo agendamento','booking','primary','plus'));
 const tabs=tabbar([['','Calendário'],['wait','Lista de espera ('+(findWait().length+(portalWaitRows||[]).filter(w=>['Aguardando','Ofertada'].includes(w.status)).length)+')'],['rules','Abertura e regras'],['occupancy','Ocupação e retorno'],['recurring','Agendamento recorrente'],['blocks','Bloqueios pessoais']]);
 if(tab==='recurring')return title+tabs+recurrencePage();
 if(tab==='occupancy')return title+tabs+agendaOccupancy(week);
 if(tab==='blocks')return title+tabs+agendaBlocksPage();
 if(waiting)return title+tabs+portalWaitPanel()+panel('Inscrições manuais da profissional','Registros internos anteriores; separados das solicitações do portal.',table(['Cliente','Serviço','Data desejada','Período','Tipo','Status','Ações'],state.wait.filter(match).map(w=>[e(w.name),e(service(w.service).name),fmt(w.date),e(w.period),e(w.type),status(w.status),btn('Oferecer vaga','offer:'+w.id,'smallbtn')+btn('Editar','wait:'+w.id,'smallbtn','edit')]),btn('Nova inscrição','wait','primary','plus')));
 if(rules)return title+tabs+monthReleasePanel()+settingsFields('agenda')+agendaExceptionsPage();
 const weekhtml='<div class="weekbar">'+week.map(d=>'<button class="day '+(d===date?'active':'')+'" data-date="'+d+'">'+fmt(d,{weekday:'short'}).replace('.','')+'<b>'+d.slice(-2)+'</b><span>'+state.appointments.filter(a=>a.date===d&&a.status!=='Cancelado').length+' atend. · '+StudioRules.blocksOn(state,d).length+' bloq.</span></button>').join('')+'</div>';
 const points=new Set([...ap.map(a=>mins(a.time)),...held.map(a=>mins(a.time)),...blocks.map(b=>mins(b.start))]);
 const pauses=new Map();
 if(hours)hours.periods.forEach((r,i)=>{for(let t=mins(r.start);t<mins(r.end);t+=30)points.add(t);const next=hours.periods[i+1];if(next){points.add(mins(r.end));pauses.set(mins(r.end),next.start)}});

 const timeline=[...points].sort((a,b)=>a-b).map(t=>{
  const appointments=ap.filter(a=>mins(a.time)===t),personal=blocks.filter(b=>mins(b.start)===t),reservations=held.filter(a=>mins(a.time)===t);
  const overlapping=ap.some(a=>!['No show','Cancelado'].includes(a.status)&&mins(a.time)<t&&mins(a.time)+a.duration>t);
  const isBlocked=StudioRules.blocked(state,date,t,t+1)||held.some(a=>mins(a.time)<=t&&mins(a.time)+Number(a.duration)>t);
  const available=hours&&hours.periods.some(r=>t>=mins(r.start)&&t<mins(r.end))&&!overlapping&&!appointments.some(a=>!['No show','Cancelado'].includes(a.status))&&!isBlocked;
  const items=appointments.map(x=>'<div class="attendance-slot"><button class="slot" style="width:100%" data-act="appointment:'+e(x.id)+'"><div><strong>'+e(client(x.client).name)+'</strong><small>'+e(service(x.service).name)+' · '+e(x.time)+'–'+hour(mins(x.time)+x.duration)+' · '+money(x.price)+'</small></div>'+attendanceStage(x)+'</button>'+ (x.date===attendanceToday()&&['Pendente','Confirmado'].includes(x.status)?attendanceActions(x,true):'')+(x.status==='Confirmado'||x.status==='Pendente'?'<div class="actions attendance-actions">'+btn('Receber / concluir','complete:'+x.id,'smallbtn','cash')+'</div>':'')+'</div>').join('')+reservations.map(x=>'<button class="slot" style="width:100%" data-page="portalRequests"><div><strong>'+e(x.client)+'</strong><small>'+e(x.service)+' · '+e(x.time)+' · '+money(x.payment_amount)+'</small></div><span class="status amber">'+(x.payment_claimed?'Pix informado':'Pré-reserva Pix')+'</span></button>').join('')+personal.map(b=>'<button class="slot personal-slot" data-act="agendaBlock:'+e(b.id)+'"><div><strong>'+e(b.title)+'</strong><small>Compromisso pessoal · '+e(b.start)+'–'+e(b.end)+'</small></div>'+status('Bloqueado')+'</button>').join('');
  const special=(!isBlocked&&!available)?'<button class="btn smallbtn admin-override-slot" data-act="booking:'+hour(t)+'">'+icon('plus')+' Encaixar atendimento</button>':'';
  return '<div class="schedline"><span class="time">'+hour(t)+'</span><div class="agenda-slot-stack">'+items+(isBlocked?(items?'':'<span class="muted small">Horário bloqueado</span>'):pauses.has(t)?'<div class="schedule-break">'+icon('clock')+' <strong>Intervalo</strong><span>até '+e(pauses.get(t))+'</span></div>':available?'<button class="slot open" style="width:100%" data-act="slotMenu:'+hour(t)+'">'+icon('plus')+' Horário disponível</button>':items?'':overlapping?'<span class="muted small">Atendimento em andamento</span>':'<span class="muted small">Fora do funcionamento</span>')+special+'</div></div>';

 }).join('');
 return title+tabs+attendanceLivePanel(ap)+'<div class="card panel"><div class="calendar-head"><div><h2>'+fmt(date,{month:'long',year:'numeric'})+'</h2><p class="muted small">'+fmt(date,{weekday:'long',day:'numeric',month:'long'})+' · '+(hours?e(formatWorkPeriods(hours)):'Sem atendimento')+'</p></div><div class="actions">'+btn('','prev','smallbtn','left')+btn('Hoje','today','smallbtn')+btn('','next','smallbtn','right')+btn('Calendário e previsão','agendaForecast','smallbtn','calendar')+'</div></div>'+weekhtml+agendaDayCash(date)+(!hours?'<div class="callout info">Dia fechado para o portal. Você pode criar um agendamento manual pelo botão Novo agendamento.</div>':'')+'<div class="sched">'+(timeline||empty('Não há registros nesta data.'))+'</div></div>';
}
function agendaDayCash(d){
 const cash=StudioRules.dailyCashForecast(state,d);
 return '<div class="agenda-cash-day"><div><span>Recebido na data</span><strong>'+money(cash.received)+'</strong></div><div><span>A receber / previsto</span><strong>'+money(cash.forecast)+'</strong></div></div>';
}
function agendaForecast(month=date.slice(0,7)){
 if(!/^\d{4}-\d{2}$/.test(month)||!StudioRules.isDate(month+'-01'))return;
 const first=month+'-01',dt=new Date(first+'T12:00:00'),last=new Date(dt.getFullYear(),dt.getMonth()+1,0).getDate();
 const offset=dt.getDay(),days=Array.from({length:last},(_,i)=>day(i,first));
 const label=d=>fmt(d,{weekday:'long',day:'numeric',month:'long',year:'numeric'});
 const compact=v=>new Intl.NumberFormat('pt-BR',{notation:Math.abs(v)>=1000?'compact':'standard',maximumFractionDigits:Math.abs(v)>=1000?1:2}).format(v);
 const totals=days.reduce((sum,d)=>{const x=StudioRules.dailyCashForecast(state,d);return {received:sum.received+x.received,forecast:sum.forecast+x.forecast}}, {received:0,forecast:0});
 const cells=Array.from({length:offset},()=>'<span class="forecast-empty" aria-hidden="true"></span>').join('')+days.map(d=>{
  const x=StudioRules.dailyCashForecast(state,d),title=label(d)+' · recebido '+money(x.received)+' · previsto '+money(x.forecast);
  return '<button type="button" class="forecast-day '+(d===date?'selected ':'')+(d===today?'current':'')+'" data-act="agendaPick:'+d+'" aria-label="'+e(title)+'" title="'+e(title)+'"><b>'+Number(d.slice(-2))+'</b><span class="forecast-received">'+e(compact(x.received))+'</span><span class="forecast-due">'+e(compact(x.forecast))+'</span></button>';
 }).join('');
 dialog('Calendário e previsão','<div class="forecast-header"><h3>'+fmt(first,{month:'long',year:'numeric'})+'</h3><div class="actions">'+btn('Mês anterior','agendaForecastShift:'+month+':-1','smallbtn','left')+btn('Próximo mês','agendaForecastShift:'+month+':1','smallbtn','right')+'</div></div><div class="agenda-cash-day"><div><span>Recebido no mês</span><strong>'+money(totals.received)+'</strong></div><div><span>Previsto no mês</span><strong>'+money(totals.forecast)+'</strong></div></div><p class="forecast-key"><span class="forecast-received">● Recebido</span><span class="forecast-due">● A receber</span><span>Valores em R$</span></p><div class="forecast-calendar">'+['Dom','Seg','Ter','Qua','Qui','Sex','Sáb'].map(w=>'<span class="forecast-weekday">'+w+'</span>').join('')+cells+'</div><p class="small muted">Selecione uma data para abrir a agenda. O previsto soma cobranças pendentes e saldos dos atendimentos agendados, sem contar sinais já recebidos, faltas ou cancelamentos.</p>',null);
 modalEl.querySelector('.dialog')?.classList.add('forecast-dialog');
}
function agendaExceptionsPage(){
 const rows=(state.settings.agendaExceptions||[]).slice().sort((a,b)=>a.date.localeCompare(b.date));
 return panel('Horários especiais e exceções por data','Abra feriados, finais de semana ou dias normalmente fechados, ou ajuste/feche um dia específico sem mudar a semana padrão. Atendimentos existentes são preservados.',table(['Data','Funcionamento',''],rows.map(x=>[fmt(x.date,{day:'2-digit',month:'2-digit',year:'numeric'}),x.enabled?e(formatWorkPeriods(x)):'Fechado',btn('Editar','agendaException:'+x.date,'smallbtn','edit')+btn('Restaurar padrão','agendaExceptionRemove:'+x.date,'smallbtn')]),btn('Nova exceção','agendaException','primary','plus')));
}
function agendaExceptionForm(key=''){
 const old=(state.settings.agendaExceptions||[]).find(x=>x.date===key),h=StudioRules.workHours(state.settings,key||date);
 const item=old||{date:key||date,enabled:true,start:h?.start||'09:00',end:h?.end||'18:00',periods:h?.periods||[{start:'09:00',end:'18:00'}]};
 form('Funcionamento excepcional',field('date','Data',item.date,'date','required',true)+workDayEditor('exception','Atendimento neste dia',item)+'<p class="small muted field full">A agenda mantém as reservas existentes. As clientes só podem reservar nos períodos liberados. Encaixes manuais fora do expediente exigem confirmação; os bloqueios pessoais continuam protegidos.</p>',async v=>{
  if(!StudioRules.isDate(v.date))throw Error('Confira a data.');
  const next=StudioRules.normalizeWorkDay(readWorkDay(document.getElementById('modalForm'),'exception'),'data excepcional');
  const draft=structuredClone(state);if((draft.settings.agendaExceptions||[]).some(x=>x.date===v.date&&x.date!==old?.date))throw Error('Já existe uma exceção nesta data.');
  draft.settings.agendaExceptions=[...(draft.settings.agendaExceptions||[]).filter(x=>x.date!==old?.date),{date:v.date,...next}];
  await masterCommit(draft,'Exceção salva.',()=>{date=v.date;close();render()});
 });
 bindWorkPeriodEditor();
}
async function agendaExceptionRemove(key){
 if(!window.confirm('Restaurar os horários semanais desta data? As reservas existentes serão preservadas.'))return;
 const draft=structuredClone(state);draft.settings.agendaExceptions=(draft.settings.agendaExceptions||[]).filter(x=>x.date!==key);
 try{await masterCommit(draft,'Horário semanal restaurado.')}catch(err){notify(err.message)}
}
function agendaBlocksPage(){
 const rows=(state.settings.agendaBlocks||[]).slice().sort((a,b)=>b.date.localeCompare(a.date)||a.start.localeCompare(b.start));
 return panel('Compromissos pessoais','O portal só deixa de oferecer esses horários; o título e as observações são privados.',table(['Data','Compromisso','Horário','Ações'],rows.filter(match).map(b=>[fmt(b.date,{day:'2-digit',month:'2-digit',year:'numeric'}),'<strong>'+e(b.title)+'</strong><small>'+e(b.notes||'')+'</small>',e(b.start+' – '+b.end),btn('Editar','agendaBlock:'+b.id,'smallbtn','edit')+btn('Remover','removeAgendaBlock:'+b.id,'smallbtn danger','trash')]),btn('Novo bloqueio','agendaBlock','primary','plus')));
}
function agendaBlockForm(bid=''){
 const h=StudioRules.workHours(state.settings,date),old=(state.settings.agendaBlocks||[]).find(b=>b.id===bid);
 const b=old||{id:id(),title:'',date,start:h?.start||'09:00',end:h?.end||'18:00',notes:''};
 form(old?'Editar bloqueio':'Bloquear horário',field('title','Compromisso (privado)',b.title,'text','required maxlength="150"',true)+field('date','Data',b.date,'date','required')+check('allDay','Bloquear o dia inteiro',b.start==='00:00'&&b.end==='23:59')+field('start','Início',b.start,'time','required')+field('end','Fim',b.end,'time','required')+area('notes','Observações privadas',b.notes)+'<p class="small muted field full">Não altera atendimentos reservados. Em caso de conflito, ajuste o atendimento antes de salvar.</p>',async v=>{
  const item=StudioRules.validateBlock(state,{id:b.id,title:v.title,date:v.date,start:v.allDay?'00:00':v.start,end:v.allDay?'23:59':v.end,notes:v.notes},old?.id);
  const draft=structuredClone(state);draft.settings.agendaBlocks=[...(draft.settings.agendaBlocks||[]).filter(x=>x.id!==item.id),item];await masterCommit(draft,'Compromisso bloqueado.');date=item.date;render();
 });
}
async function removeAgendaBlock(bid){
 if(!window.confirm('Remover este bloqueio e liberar o intervalo para consulta de vagas?'))return;
 const draft=structuredClone(state);draft.settings.agendaBlocks=(draft.settings.agendaBlocks||[]).filter(x=>x.id!==bid);
 try{await masterCommit(draft,'Bloqueio removido.')}catch(err){notify(err.message)}
}
function agendaOccupancy(week){
 const s=state.settings,m=StudioRules.agendaMetrics(state,week,today),hrs=min=>num(min/60)+' h';
 const metrics='<div class="grid kpis">'+kpi('Ocupação da semana',m.capacity?m.occupation+'%':'—',hrs(m.occupied)+' de '+hrs(m.capacity),'calendar')+kpi('Capacidade com recorrentes',m.capacity?m.recurringOccupation+'%':'—','Meta por dia de preferência: '+e(s.priority)+'%','users','nude')+kpi('Atendimentos na semana',m.scheduled,'Reservas registradas','clock','green')+kpi('Clientes sem próxima reserva',m.followUp.length,'Com atendimento concluído','gift','rose')+'</div>';
 const rows=m.followUp.slice(0,20).map(c=>'<div class="listrow"><div><strong>'+e(c.name)+'</strong><p>Última visita: '+fmt(c.last)+'</p></div>'+btn('Ver perfil','clientProfile:'+c.id,'smallbtn')+'</div>').join('');
 return panel('Semana '+fmt(week[0])+' – '+fmt(week[6]),'Selecione a semana para acompanhar o preenchimento da agenda.', '<div class="actions">'+btn('Semana anterior','prev','smallbtn','left')+btn('Semana atual','today','smallbtn')+btn('Próxima semana','next','smallbtn','right')+'</div>')+metrics+(!m.valid?'<div class="callout">Revise os dias de atendimento em Abertura e regras para calcular a capacidade.</div>':'')+panel('Retenção de clientes','Clientes que já concluíram um atendimento e ainda não possuem nova reserva. Revise o histórico antes de entrar em contato.',rows||empty('Nenhuma cliente nessa situação.')+(m.followUp.length>20?'<p class="muted small">Exibindo as primeiras 20 de '+m.followUp.length+' clientes.</p>':''));
}

const archiveLabels={services:'Serviços',clients:'Clientes',stock:'Insumos',kits:'Kits descartáveis',suppliers:'Fornecedores',supplierQuotes:'Cotações',gallery:'Inspirações',products:'Produtos da vitrine',courses:'Publicações de cursos',notices:'Comunicados',fixedExpenses:'Despesas fixas'};
const archiveRows=(type,source=state)=>type==='fixedExpenses'?(source.settings.fixedExpenses||[]):(source[type]||[]);
const isArchived=x=>!!x?.archivedAt;
const activeRows=(type,source=state)=>archiveRows(type,source).filter(x=>!isArchived(x));
const archiveButton=(type,key)=>btn('Arquivar','archive:'+type+':'+key,'smallbtn danger');
const archiveListButton=type=>btn(({stock:'Insumos arquivados',kits:'Kits arquivados',suppliers:'Fornecedores arquivados',supplierQuotes:'Cotações arquivadas'}[type]||'Arquivados')+' ('+archiveRows(type).filter(isArchived).length+')','archiveList:'+type,'smallbtn');
const archiveName=(type,r)=>r.name|| (type==='supplierQuotes'?supplierName(r.supplier)+' · '+(state.stock.find(p=>p.id===r.product)?.name||'Insumo')+' · '+fmt(r.date):'Registro');
function archiveBlock(type,r,draft=state){
 const liveAppointment=a=>!['Concluído','Cancelado','No show','Falta'].includes(a.status);
 const serviceUsed=id=>draft.appointments.some(a=>(a.service===id||(a.addons||[]).some(x=>x.id===id))&&liveAppointment(a));
 const relevantService=x=>!isArchived(x)||serviceUsed(x.id);
 if(type==='services'&&draft.services.some(x=>x.id!==r.id&&relevantService(x)&&(x.replace===r.id||(x.allowedAddons||[]).includes(r.id))))return 'Retire este procedimento dos vínculos de adicionais ou substituições antes de arquivar.';
 if(type==='stock'){
  if(Number(r.open||0)>0||Number(r.sealed||0)>0||(draft.stockPackages||[]).some(x=>x.product===r.id&&['sealed','open'].includes(x.status)))return 'O insumo ainda tem saldo físico. Registre o consumo ou descarte corretamente antes de arquivar.';
  if(draft.services.some(x=>relevantService(x)&&(x.repairStock===r.id||String(x.recipe||'').split(',').some(v=>v.trim().split(':')[0]===r.id))))return 'Remova o insumo das fichas técnicas e dos reparos dos serviços antes de arquivar.';
 }
 if(type==='kits'&&draft.services.some(x=>relevantService(x)&&x.kit===r.id))return 'Retire o kit das fichas técnicas dos serviços antes de arquivar.';
 if(type==='suppliers'&&activeRows('stock',draft).some(x=>x.supplier===r.id))return 'Selecione outro fornecedor (ou nenhum) nos insumos que usam este contato.';
 if(type==='clients'){
  if(draft.appointments.some(a=>a.client===r.id&&liveAppointment(a)))return 'Finalize ou cancele os atendimentos em aberto antes de arquivar a cliente.';
  if((draft.recurrences||[]).some(x=>x.client===r.id&&!x.endedAt))return 'Encerre a recorrência ativa antes de arquivar.';
  if(Number(r.cashback||0)>0||draft.ledger.some(x=>(x.clientId===r.id||x.expenseClientId===r.id)&&x.status!=='Pago'))return 'Há saldo de fidelidade ou lançamentos em aberto. Regularize antes de arquivar.';
 }
 return '';
}
function archiveDraft(type,key,restore,source=state,at=new Date().toISOString()){
 const draft=structuredClone(source),row=archiveRows(type,draft).find(r=>r.id===key);
 if(!Object.hasOwn(archiveLabels,type)||!row||isArchived(row)===!restore)throw Error('Registro indisponível ou já atualizado.');
 if(!restore){const why=archiveBlock(type,row,draft);if(why)throw Error(why);
  row.archivedAt=at;
  if(type==='clients'){row.emailNotifications=false;row.maintenanceEmailConsent=false;row.slotAlerts=false;row.consent=false;}
  if(['services','suppliers','gallery','products','courses','notices','fixedExpenses'].includes(type)){row.archivedWasActive=row.active!==false;row.active=false;}
 }else{
  if(type==='services'&&(draft.kits.some(x=>x.id===row.kit&&isArchived(x))||draft.stock.some(x=>isArchived(x)&&(x.id===row.repairStock||String(row.recipe||'').split(',').some(v=>v.trim().split(':')[0]===x.id)))||draft.services.some(x=>x.id===row.replace&&isArchived(x))))throw Error('Restaure primeiro os insumos, kit ou serviço substituto vinculados.');
  if(type==='stock'&&draft.suppliers.some(x=>x.id===row.supplier&&isArchived(x)))throw Error('Restaure primeiro o fornecedor vinculado.');
  if(['services','suppliers','gallery','products','courses','notices','fixedExpenses'].includes(type))row.active=row.archivedWasActive!==false;
  delete row.archivedAt;delete row.archivedWasActive;
 }
 return draft;
}
function archivedRecords(type=''){
 const types=Object.hasOwn(archiveLabels,type)?[type]:Object.keys(archiveLabels);
 const body=types.map(t=>{const rows=archiveRows(t).filter(isArchived);return '<h3 class="report-section-title">'+e(archiveLabels[t])+'</h3>'+(rows.length?rows.map(r=>'<div class="listrow"><span><strong>'+e(archiveName(t,r))+'</strong><small>Arquivado em '+fmt(String(r.archivedAt).slice(0,10))+'</small></span>'+btn('Restaurar','restore:'+t+':'+r.id,'smallbtn')+'</div>').join(''):empty('Nenhum registro arquivado.'));}).join('');
 dialog('Cadastros arquivados','<div class="callout info">Os registros permanecem vinculados ao histórico. Restaurar devolve o cadastro à lista de uso.</div>'+body,null);
}
function archiveRecord(type,key,restore=false){
 if(!Object.hasOwn(archiveLabels,type))return;
 const row=archiveRows(type).find(x=>x.id===key);if(!row)return;
 const why=restore?'':archiveBlock(type,row);
 if(why)return dialog('Não foi possível arquivar','<div class="callout">'+e(why)+'</div>',null);
 const text=restore?'O registro voltará à lista de cadastros. O acesso de cliente, se bloqueado, deve ser liberado manualmente.':'O registro sairá das listas ativas, mas os vínculos e o histórico serão preservados. Você poderá restaurá-lo posteriormente.';
 dialog((restore?'Restaurar':'Arquivar')+' · '+archiveName(type,row),'<p>'+e(text)+'</p>'+(type==='clients'&&!restore?'<div class="callout info">Bloqueie o acesso ao portal e revogue vínculos antigos antes de arquivar. O sistema não encerrará atendimentos, nem apagará saldos.</div>':'')+(type==='services'&&!restore?'<div class="callout info">O serviço ficará indisponível para novas reservas no portal. Atendimentos já confirmados e registros anteriores serão mantidos.</div>':''),async()=>{
  if(!restore&&type==='services'){
   const waits=await StudioCloud.portalWaitlist(false),requests=await StudioCloud.portalAdminList();
   const matches=x=>x.service_id===key||x.service===row.name;
   if((waits?.waitlist||[]).some(x=>matches(x)&&['Aguardando','Ofertada'].includes(x.status))||(Array.isArray(requests)?requests:requests?.requests||[]).some(matches))throw Error('Resolva as solicitações pendentes para este serviço antes de arquivar.');
  }
  if(!restore&&type==='clients'){
   const access=await StudioCloud.phoneAdmin('status',key),launch=await StudioCloud.launch('status'),profile=launch.clients?.find(x=>x.id===key);
   if(!launch.integrity||!profile||access.enabled||profile.can_revoke)throw Error('Bloqueie o acesso na ficha da cliente e revogue eventual vínculo antigo em Preparar operação.');
   const waits=await StudioCloud.portalWaitlist(false),requests=await StudioCloud.portalAdminList();
   const matches=x=>x.client_id===key||x.client===row.name;
   if((waits?.waitlist||[]).some(x=>matches(x)&&['Aguardando','Ofertada'].includes(x.status))||(Array.isArray(requests)?requests:requests?.requests||[]).some(matches))throw Error('Resolva as solicitações do portal e da lista de espera antes de arquivar.');
  }
  const draft=archiveDraft(type,key,restore);
  await masterCommit(draft,restore?'Cadastro restaurado.':'Cadastro arquivado com histórico preservado.');
 },restore?'Restaurar cadastro':'Arquivar cadastro');
}
function cancelRevision(key){
 const row=state.revisions.find(x=>x.id===key);if(!row)return;
 if(row.date<=today)return notify('Reajustes que já entraram em vigência são parte do histórico. Programe um novo valor.');
 dialog('Cancelar reajuste','<p>Cancelar somente o reajuste futuro de '+e(service(row.service).name)+' em '+fmt(row.date)+'?</p>',async()=>{
 const draft=structuredClone(state);draft.revisions=draft.revisions.filter(x=>x.id!==key);await masterCommit(draft,'Reajuste futuro cancelado.');
 },'Cancelar reajuste');
}

function clients(){let rows=activeRows('clients').filter(match).map(c=>[ '<div style="display:flex;align-items:center;gap:10px"><span class="avatar">'+e(c.name.split(' ').map(x=>x[0]).slice(0,2).join(''))+'</span><div><button type="button" class="client-name-link" data-act="clientProfile:'+e(c.id)+'">'+e(c.name)+'</button><small>'+e(actualEmail(c.email)||'Sem e-mail')+'</small>'+(c.onlineBookingBlocked===true?'<small class="negative"><strong>Agendamento online suspenso</strong></small>':'')+'</div></div>',e(PintartPhone.displayPhone(c.phone)||'—'),fmt(c.last),nextMaint(c)?status(nextMaint(c)<today?'Atrasado':'Agendado')+' <small>'+fmt(nextMaint(c))+'</small>':'—',c.noshow?'<span class="negative">'+c.noshow+'</span>':'0',money(c.cashback),btn('Perfil','clientProfile:'+c.id,'smallbtn')+btn('Pagamentos','clientAccount:'+c.id,'smallbtn','cash')+archiveButton('clients',c.id)]);return head('Clientes','Histórico, manutenção, fidelidade e controle de faltas.',btn('Alterações de cadastro','workspacePending','','users')+archiveListButton('clients')+btn('Nova cliente','client','primary','plus'))+'<div class="grid kpis">'+kpi('Clientes cadastradas',activeRows('clients').length,'Base ativa do estúdio','users')+kpi('Manutenções próximas',upcoming().length,'Até os próximos 7 dias','clock','nude')+kpi('Faltas acumuladas',state.clients.reduce((s,c)=>s+c.noshow,0),'Registros do estúdio','alert','rose')+kpi('Saldo de fidelidade',money(state.clients.reduce((s,c)=>s+c.cashback,0)),'Cashback disponível','gift','green')+'</div>'+table(['Cliente','WhatsApp','Última visita','Manutenção','Faltas','Fidelidade',''],rows,btn('Exportar','export:clients','','download'))}
// Services: navigation, grouped catalogue and compact cards share the existing actions.
const serviceOpenCategories=new Set();
const serviceCategoryName=s=>String(s.cat||'').trim();
const serviceCategoryConfig=(source=state)=>Array.isArray(source.settings.portalCategoryConfig)?source.settings.portalCategoryConfig:[];
function serviceCategoryNames(source=state,includeArchived=false){
 const config=serviceCategoryConfig(source),rows=includeArchived?archiveRows('services',source):activeRows('services',source);
 const names=[...new Set([...config.map(x=>String(x.name||'').trim()),...rows.map(serviceCategoryName)].filter(Boolean))];
 return names.sort((a,b)=>(config.find(x=>x.name===a)?.order??1000)-(config.find(x=>x.name===b)?.order??1000)||a.localeCompare(b,'pt-BR'));
}
const serviceSearchText=x=>String(x??'').normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLocaleLowerCase('pt-BR');
const serviceMatches=(s,q)=>!q||serviceSearchText([s.name,s.cat,s.description,s.active?'Ativo':'Rascunho',money(StudioRules.effectivePrice(state,s,today))].join(' ')).includes(q);
// Display-only order lives in synchronized settings, not in service definitions.
function orderedServiceRows(rows,source=state){
 const ids=Array.isArray(source.settings?.serviceDisplayOrder)?source.settings.serviceDisplayOrder:[];
 const rank=new Map(ids.map((id,i)=>[id,i]));
 return rows.slice().sort((a,b)=>(rank.get(a.id)??Infinity)-(rank.get(b.id)??Infinity));
}
function serviceOrderDraft(source,fromId,toId){
 if(fromId===toId)return null;
 const rows=orderedServiceRows(activeRows('services',source),source);
 const from=rows.find(s=>s.id===fromId),to=rows.find(s=>s.id===toId);
 if(!from||!to||serviceCategoryName(from)!==serviceCategoryName(to))return null;
 const category=serviceCategoryName(from),group=rows.filter(s=>serviceCategoryName(s)===category);
 const old=group.findIndex(s=>s.id===fromId),next=group.findIndex(s=>s.id===toId);
 group.splice(old,1);group.splice(next,0,from);
 let j=0;const draft=structuredClone(source);
 draft.settings.serviceDisplayOrder=rows.map(s=>serviceCategoryName(s)===category?group[j++].id:s.id);
 return draft;
}
async function commitServiceOrder(fromId,toId){
 if(!state||page!=='services'||tab!==''||filter||!StudioCloud.hasSession()||masterBusy||StudioCloud.hasPending()||StudioCloud.isBlocked())return;
 const draft=serviceOrderDraft(state,fromId,toId);if(!draft)return;
 try{await masterCommit(draft,'Ordem dos serviços salva.',()=>{
  const handle=[...document.querySelectorAll('[data-service-reorder]')].find(el=>el.dataset.serviceReorder===fromId);
  handle?.focus({preventScroll:true});
 });}catch(err){notify(err.message||'Não foi possível salvar a ordem.');}
}
function servicesCard(s,showCategory=false,reorder=false){
 const category=serviceCategoryName(s);
 const photoCount=activeRows('gallery').filter(g=>g.serviceId===s.id).length;
 return '<article class="card svc-card"'+(reorder?' data-service-order-id="'+e(s.id)+'"':'')+'><div class="svc-card-heading">'+(reorder?'<button type="button" class="svc-reorder-handle" data-service-reorder="'+e(s.id)+'" aria-label="Reordenar '+e(s.name)+' (arraste ou use as setas)" title="Arraste para reordenar"><span aria-hidden="true">⠿</span></button>':'')+'<h3>'+e(s.name)+'</h3><strong class="svc-price">'+money(StudioRules.effectivePrice(state,s,today))+'</strong></div>'+
 (showCategory&&category?'<p class="small muted">'+e(category)+'</p>':'')+
 '<div class="svc-meta"><span>'+icon('clock')+' '+e(s.duration)+' min</span>'+(s.addonOnly?'':'<span>Manutenção: '+(s.maintenance?e(s.maintenance)+' dias':'—')+'</span>')+status(s.active?'Ativo':'Rascunho')+'</div>'+
 '<p class="small muted">'+e(s.addonOnly?'Serviço secundário · por unidade':'Serviço principal')+' · '+e(portalApprovalLabel(serviceReviewMode(s)))+' · '+photoCount+' foto(s)</p>'+
 '<div class="svc-card-actions">'+btn('Editar','service:'+s.id,'smallbtn','edit')+archiveButton('services',s.id)+'</div></article>';
}
const serviceCards=(rows,showCategory=false,reorder=false)=>'<div class="svc-card-grid"'+(reorder?' data-service-order-grid':'')+'>'+rows.map(s=>servicesCard(s,showCategory,reorder)).join('')+'</div>';
function serviceCategoryGroups(rows,query){
 const names=serviceCategoryNames(),config=serviceCategoryConfig();
 if(rows.some(s=>!serviceCategoryName(s)))names.push('');
 const groups=names.map(name=>{
  const all=rows.filter(s=>serviceCategoryName(s)===name),categoryMatch=!!query&&serviceSearchText(name||'Sem categoria').includes(query);
  const visible=all.filter(s=>categoryMatch||serviceMatches(s,query));
  if(query&&!categoryMatch&&!visible.length)return '';
  const content=visible.length?serviceCards(visible,false,!query&&all.length>1):'';
  const isOpen=!!query||serviceOpenCategories.has(name);
  return '<details class="card svc-category" data-service-category="'+e(name)+'"'+(isOpen?' open':'')+'><summary class="svc-category-summary"><span class="svc-category-icon">'+icon('box')+'</span><span class="svc-category-title"><strong>'+e(name||'Sem categoria')+'</strong><small>'+all.length+' serviço'+(all.length===1?'':'s')+(config.find(x=>x.name===name)?.visible===false?' · Oculta no portal':'')+'</small></span><span class="svc-chevron">'+icon('chevron')+'</span></summary>'+
   '<div class="svc-category-content">'+(content||empty('Nenhum serviço nesta categoria.'))+(name?'<div class="svc-category-actions">'+btn('Novo serviço nesta categoria','serviceForCategory:'+encodeURIComponent(name),'','plus')+'</div>':'')+'</div></details>';
 }).filter(Boolean);
 return '<div class="svc-section-head"><h2>Categorias</h2><div class="svc-category-actions">'+btn('Criar categoria','categoryCreate','','plus')+btn('Configurar categorias','categoryConfig','','settings')+'</div></div>'+
 (!query&&rows.length>1?'<p class="small muted svc-reorder-help">Segure o ícone de seis pontos e arraste o cartão para mudar a ordem dentro da categoria. No teclado, use as setas.</p>':'')+'<div class="svc-category-list">'+(groups.join('')||empty(query?'Nenhuma categoria ou serviço encontrado.':'Nenhuma categoria cadastrada. Crie a primeira categoria.'))+'</div>';
}
function services(){
 // The archive is a separate view; restoring/archiving still calls the existing protected flow.
 const rows=orderedServiceRows(activeRows('services')),archived=archiveRows('services').filter(isArchived),q=serviceSearchText(filter).trim();
 const nav=[['archived','Arquivados ('+archived.length+')'],['all','Todos'],['','Categorias'],['prices','Reajuste programado'],['servicePhotos','Catálogo']];
 const isSearch=['','all','archived'].includes(tab);
 const controls='<nav class="svc-nav" aria-label="Seções de serviços">'+nav.map(([key,label])=>'<button type="button" class="btn'+(tab===key?' primary':'')+'" data-tab="'+e(key)+'" aria-pressed="'+(tab===key?'true':'false')+'">'+e(label)+'</button>').join('')+'</nav>'+
 '<div class="svc-primary-actions">'+btn('Novo serviço','service','primary','plus')+(tab===''||tab==='all'?btn('Exportar','export:services','','download'):'')+'</div>'+
 (isSearch?'<label class="search svc-search">'+icon('search')+'<input id="search" type="text" aria-label="Buscar serviços ou categorias" placeholder="Buscar serviços ou categorias..." value="'+e(filter)+'"></label>':'');
 let content;
 if(tab==='servicePhotos')content=servicePhotoAdmin();
 else if(tab==='prices')content=panel('Nova tabela de preços','Cadastre uma data de vigência e o novo valor por procedimento.',btn('Programar reajuste','revision','primary','plus')+'<div style="margin-top:12px">'+state.revisions.map(r=>'<div class="listrow"><span><strong>'+e(service(r.service).name)+'</strong><br><small>Vigência '+fmt(r.date)+'</small></span><b>'+money(r.price)+'</b>'+(r.date>today?btn('Cancelar','delete:revisions:'+r.id,'smallbtn danger'):status('Vigente / histórico'))+'</div>').join('')+(!state.revisions.length?empty('Nenhum reajuste programado.'):'')+'</div>');
 else if(tab==='archived'){
  const found=archived.filter(s=>serviceMatches(s,q));
  content=panel('Serviços arquivados','Os registros permanecem vinculados ao histórico e podem ser restaurados.',found.length?'<div class="svc-archive-list">'+found.map(s=>'<div class="listrow"><span><strong>'+e(s.name)+'</strong><small>Arquivado em '+fmt(String(s.archivedAt).slice(0,10))+'</small></span>'+btn('Restaurar','restore:services:'+s.id,'smallbtn')+'</div>').join('')+'</div>':empty(q?'Nenhum serviço encontrado.':'Nenhum serviço arquivado.'));
 }else if(tab==='all'){
  const found=rows.filter(s=>serviceMatches(s,q));
  content='<div class="svc-section-head"><h2>Todos os serviços</h2><small>'+found.length+' serviço'+(found.length===1?'':'s')+'</small></div>'+(found.length?serviceCards(found,true):empty('Nenhum serviço encontrado.'));
 }else content=serviceCategoryGroups(rows,q);
 return '<section class="svc-page">'+head('Serviços e preços','Configure procedimentos, duração, manutenção e ficha técnica.')+controls+content+'</section>';
}
const reportMoney=cents=>money(cents/100);
function reportMonthPicker(){
 return '<label class="report-month-label" for="reportMonth">Mês de referência <input type="month" class="select" id="reportMonth" value="'+e(reportMonth)+'" aria-label="Mês de referência"></label>';
}
function reportMetrics(r){
 const p=r.performance,c=r.cash;
 return '<div class="grid kpis">'+kpi('Recebido',reportMoney(c.received),'Entradas pagas','cash','green')+
 kpi('Pago',reportMoney(c.paid),'Saídas pagas','wallet','rose')+
 kpi('Saldo do caixa',reportMoney(c.balance),'Entradas − saídas','chart')+
 kpi('A receber / a pagar',reportMoney(c.receivable)+' / '+reportMoney(c.payable),'Pendentes no mês','clock','nude')+'</div>'+
 '<div class="grid kpis">'+kpi('Atendimentos concluídos',num(p.count),'Data de conclusão','calendar')+
 kpi('Receita líquida de serviços',reportMoney(p.net),'Após cashback','cash','green')+
 kpi('Custo histórico de materiais',reportMoney(p.cost),'Não inclui o controle privado de consumo','box')+
 kpi('Saldo antes dos custos privados',reportMoney(p.margin),'Receita líquida − materiais históricos','chart')+'</div>';
}
function monthlyReportView(r){
 const c=r.cash,p=r.performance;
 return '<section class="monthly-report"><div class="report-title"><div><h2>'+e(state.settings.studio)+' · Relatório mensal</h2><p>'+e(new Date(r.month+'-01T12:00:00').toLocaleDateString('pt-BR',{month:'long',year:'numeric'}))+'</p></div><span>Relatório gerencial</span></div>'+
 reportMetrics(r)+
 '<div class="callout info">O caixa usa lançamentos pagos pela data registrada. Os serviços são contabilizados pela data da conclusão, sem somar o sinal Pix novamente. O saldo apresentado desconta somente custos históricos de materiais; não inclui os registros da aba Consumo e custos, despesas fixas, tributos ou taxas. Não é margem de lucro. Este relatório gerencial não substitui a contabilidade.</div>'+
 '<div class="grid split">'+panel('Composição do caixa','Sinais e estornos já estão incluídos nos totais',[
 ['Sinais Pix recebidos',c.advances],['Estornos Pix pagos',c.refunds],['Taxas vinculadas líquidas',r.adjustments.fees],['Reembolsos e estornos vinculados',r.adjustments.refunds],['Recebimentos pendentes',c.receivable],['Pagamentos pendentes',c.payable]].map(([l,v])=>'<div class="listrow"><span>'+e(l)+'</span><strong>'+reportMoney(v)+'</strong></div>').join(''))+
 panel('Composição dos serviços','Atendimentos concluídos no mês',[
 ['Preço bruto dos serviços',p.gross],['Descontos de cashback',p.discount],['Receita líquida dos serviços',p.net],['Custo histórico de materiais',p.cost],['Saldo antes dos custos privados',p.margin]].map(([l,v])=>'<div class="listrow"><span>'+e(l)+'</span><strong>'+reportMoney(v)+'</strong></div>').join(''))+'</div>'+
 '<h3 class="report-section-title">Centros de custo</h3>'+table(['Centro','Recebido','Pago','A receber','A pagar'],r.centers.map(x=>[e(x.name),reportMoney(x.received),reportMoney(x.paid),reportMoney(x.receivable),reportMoney(x.payable)]),'',false)+'<h3 class="report-section-title">Caixa e valores pendentes por categoria</h3>'+
 table(['Categoria','Recebido','Pago','A receber','A pagar'],r.categories.map(x=>[e(x.name),reportMoney(x.received),reportMoney(x.paid),reportMoney(x.receivable),reportMoney(x.payable)]),'',false)+
 '<h3 class="report-section-title">Movimentações por forma de pagamento</h3>'+table(['Forma','Recebido','Pago','A receber','A pagar'],r.paymentMethods.map(x=>[e(x.name),reportMoney(x.received),reportMoney(x.paid),reportMoney(x.receivable),reportMoney(x.payable)]),'',false)+'<h3 class="report-section-title">Resultado por serviço</h3>'+
 table(['Serviço','Concluídos','Receita líquida','Materiais históricos','Saldo antes dos custos privados'],r.services.map(x=>[e(x.name),num(x.count),reportMoney(x.net),reportMoney(x.cost),reportMoney(x.margin)]),'',false)+'</section>';
}
function ledgerFilterSelect(id,label,opts,value){return '<select id="'+id+'" class="select" aria-label="'+e(label)+'">'+opts.map(([v,l])=>'<option value="'+e(v)+'" '+(v===value?'selected':'')+'>'+e(l)+'</option>').join('')+'</select>'}
let projectionStart=currentMonth,projectionDetail=currentMonth,projectionHorizon=12,cardFilter='';
function cashProjectionView(){
 const p=StudioFinancePlanning.cashProjection(state,projectionStart,projectionHorizon,today),selected=p.rows.find(r=>r.month===projectionDetail)||p.rows[0],last=p.rows.at(-1);
 const result=r=>'<strong class="'+(r>0?'positive':r<0?'negative':'')+'">'+money(r)+'</strong>';
 const sum=k=>p.rows.reduce((n,r)=>n+r[k],0);
 return '<section class="card panel"><div class="report-controls finance-period-controls"><label class="field"><span>Início da projeção</span><input type="month" id="projectionStart" value="'+e(projectionStart)+'"></label><label class="field"><span>Horizonte</span><select id="projectionHorizon">'+[3,6,12,24].map(n=>'<option value="'+n+'" '+(n===projectionHorizon?'selected':'')+'>'+n+' meses</option>').join('')+'</select></label></div><p class="small muted">Saldo inicial considera apenas movimentos pagos antes do período. Atendimentos confirmados são estimativas, descontados sinais e lançamentos vinculados. Pendências anteriores ao período não estão incluídas no saldo projetado.</p></section>'+
 '<div class="grid kpis">'+kpi('Saldo inicial',money(p.opening),'Caixa efetivo antes do período','wallet')+kpi('Entradas previstas',money(sum('receivable')+sum('appointments')),'A receber + agenda confirmada','cash','green')+kpi('Saídas previstas',money(sum('payable')),'Fixas, parcelas e eventuais','wallet','rose')+kpi('Saldo final projetado',result(last.balance),'Estimativa, não saldo bancário','chart')+'</div>'+
 panel('Projeção mensal','Compare o que já aconteceu com o que ainda está previsto.',table(['Mês','Recebido','Pago','A receber','Agenda estimada','Fixas a pagar','Cartão a pagar','Eventuais a pagar','Resultado projetado','Saldo acumulado',''],p.rows.map(r=>[fmt(r.month+'-01',{month:'short',year:'numeric'}),money(r.received),money(r.paid),money(r.receivable),money(r.appointments),money(r.fixed),money(r.installments),money(r.sporadic),result(r.result),result(r.balance),btn('Detalhes','projectionDrill:'+r.month,'smallbtn')]),'',false))+
 panel('Saídas previstas · '+fmt(selected.month+'-01',{month:'long',year:'numeric'}),'Vencimentos ainda não liquidados.',table(['Vencimento','Descrição','Origem','Valor','Status',''],selected.details.map(x=>[fmt(x.date),e(x.desc),e(x.kind),money(x.amount),status(x.status),x.id?btn('Consultar',(state.ledger.find(l=>l.id===x.id)?.installmentGroupId?'installmentPay:':'ledger:')+x.id,'smallbtn'):'—']), '', false))+
 (p.overdue.length?panel('Lançamentos vencidos','Pendências fora ou dentro da projeção; não foram registradas como pagas.',table(['Vencimento','Descrição','Tipo','Valor'],p.overdue.map(x=>[fmt(x.date),e(x.desc),e(x.type),money(x.amount)]),'',false)):'');
}
function installmentsView(){
 const all=state.ledger.filter(x=>x.installmentGroupId),cards=[...new Set(all.map(x=>x.cardName))].sort(),rows=all.filter(x=>!cardFilter||x.cardName===cardFilter).sort((a,b)=>a.installmentDue.localeCompare(b.installmentDue)||a.installmentIndex-b.installmentIndex),pending=rows.filter(x=>x.status==='A pagar'),paid=rows.filter(x=>x.status==='Pago'),total=items=>items.reduce((s,x)=>s+Number(x.amount),0);
 return '<div class="grid kpis">'+kpi('Total de parcelas',money(total(rows)),rows.length+' parcela(s)','wallet')+kpi('Em aberto',money(total(pending)),pending.length+' parcela(s)','clock','rose')+kpi('Já pagas',money(total(paid)),paid.length+' parcela(s)','check','green')+'</div>'+
 panel('Compras e parcelas','Cada parcela é uma saída independente na data de vencimento; o pagamento só entra no caixa na data efetiva.',table(['Cartão','Compra','Parcela','Vencimento','Pagamento','Valor','Status',''],rows.map(x=>[e(x.cardName),e(x.installmentDescription),x.installmentIndex+'/'+x.installmentCount,fmt(x.installmentDue),x.status==='Pago'?fmt(x.date):'—',money(x.amount),status(x.status),financeLedgerActions(x)]),ledgerFilterSelect('cardFilter','Cartão',[['','Todos os cartões'],...cards.map(c=>[c,c])],cardFilter),false));
}
function installmentForm(){
 const known=[...new Set(state.ledger.filter(x=>x.installmentGroupId).map(x=>x.cardName))];
 form('Compra parcelada',field('desc','Descrição da compra','','text','required maxlength="350"',true)+categoryField('Materiais')+select('costCenter','Centro de custo',StudioRules.centers,'Materiais e estoque')+
 field('card','Apelido do cartão','','text','required maxlength="60" list="cardNames"')+'<datalist id="cardNames">'+known.map(x=>'<option value="'+e(x)+'"></option>').join('')+'</datalist>'+
 field('purchaseDate','Data da compra',today,'date','required max="'+today+'"')+field('firstDue','Primeiro vencimento',today,'date','required')+field('amount','Valor total da compra (R$)','','number','min=".01" step=".01" required')+select('count','Número de parcelas',Array.from({length:48},(_,i)=>[String(i+1),(i+1)+'x']),'1')+'<div class="field full callout info">Use apenas um apelido do cartão, nunca seu número ou código de segurança. As parcelas serão lançadas mês a mês, sem duplicar a despesa. Confira os vencimentos antes de confirmar.</div><div id="installmentPreview" class="field full"></div>',async v=>{
   if(v.purchaseDate>today)throw Error('Data da compra não pode ser futura.');
   const rows=StudioFinancePlanning.installmentRows(v,{today,id});
   if(!confirm('Registrar '+rows.length+' parcela(s), de '+fmt(rows[0].installmentDue)+' até '+fmt(rows.at(-1).installmentDue)+'?'))return;
   const draft=structuredClone(state);draft.ledger.push(...rows);await masterCommit(draft,'Compra parcelada registrada.'); 
 },'Registrar parcelas');
 const f=document.getElementById('modalForm');
 const preview=()=>{const out=document.getElementById('installmentPreview');try{const rows=StudioFinancePlanning.installmentRows(values(f),{today,id:()=>''});out.innerHTML='<strong>Prévia dos vencimentos</strong>'+rows.map(x=>'<div class="listrow"><span>'+x.installmentIndex+'/'+x.installmentCount+' · '+fmt(x.installmentDue)+'</span><strong>'+money(x.amount)+'</strong></div>').join('')}catch{out.innerHTML=''}};
 f.addEventListener('input',preview);f.addEventListener('change',preview);
}
function installmentPayForm(lid){
 const row=state.ledger.find(x=>x.id===lid&&x.installmentGroupId);
 if(!row||row.status!=='A pagar')return notify('Parcela já paga ou indisponível.');
 form('Registrar pagamento da parcela','<div class="field full"><strong>'+e(row.desc)+'</strong><p>'+e(row.cardName)+' · Vencimento '+fmt(row.installmentDue)+' · '+money(row.amount)+'</p></div>'+field('date','Data efetiva do pagamento',today,'date','required max="'+today+'"')+field('receiptRef','Referência do comprovante (opcional)','','text','maxlength="200"',true),async v=>{
   const updated=StudioFinancePlanning.settleInstallment(row,v.date,today,v.receiptRef),draft=structuredClone(state);
   draft.ledger=draft.ledger.map(x=>x.id===row.id?updated:x);await masterCommit(draft,'Pagamento da parcela registrado.');
 });
}

function finance(){
 const tabs=tabbar([['','Fluxo de caixa'],['projection','Projeções'],['installments','Cartão e parcelas'],['monthly','Relatório mensal'],['daily','Resumo diário'],['margin','Margem por cliente'],['close','Fechamento mensal'],['billing','Cobrança'],['courseSales','Vendas de cursos'],['fixed','Despesas fixas'],['documents','Documentos e auditoria']]);
 if(tab==='projection')return head('Financeiro','Projeção de entradas, saídas e resultado.',btn('Nova despesa','newExpense','primary','plus')+btn('Compra parcelada','installmentNew','','wallet'))+tabs+cashProjectionView();
 if(tab==='installments')return head('Financeiro','Controle de cartões, compras e vencimentos.',btn('Compra parcelada','installmentNew','primary','plus'))+tabs+installmentsView();
 if(tab==='daily')return head('Financeiro','Resumo de caixa e atendimentos por dia.',btn('Gerar resumo agora','dailyGenerate','primary','calendar'))+tabs+dailyReportPanel();
 if(tab==='documents')return head('Financeiro','Resumo de atendimentos, comprovantes e auditoria.',btn('Consultar resumo','attendanceReport','primary','download'))+tabs+financeDocumentsPage();
 if(tab==='courseSales')return head('Financeiro','Vendas, parcelas e recebimentos de cursos.',btn('Nova venda','courseSaleNew','primary','plus')+btn('Atualizar','courseSalesRefresh'))+tabs+courseSalesPage();
 if(tab==='fixed')return head('Financeiro','Cadastre contas mensais, vencimentos e formas de pagamento.',archiveListButton('fixedExpenses')+btn('Nova despesa fixa','fixedExpense','primary','plus'))+tabs+fixedExpensesPage();
 if(tab==='billing')return head('Financeiro','Acompanhe os saldos individuais das clientes.',btn('Atualizar saldos','workspaceBalances','','calendar'))+tabs+customerBalancePanel();
 if(tab==='close')return head('Financeiro','Acompanhe caixa, despesas, receitas e rentabilidade.')+tabs+financeClosingView();
 if(tab==='monthly'||tab==='margin'){
   const r=StudioRules.monthlyFinance(state,reportMonth);
   const actions=tab==='monthly'?btn('Exportar Excel','reportXLSX','primary','download')+btn('Exportar relatório CSV','reportCSV','','download')+btn('Imprimir / salvar PDF','reportPrint','primary','download')+btn('Consultar resumo','attendanceReport','','download'):'';
   return head('Financeiro','Acompanhe caixa, despesas, receitas e rentabilidade.',actions)+tabs+'<div class="report-controls report-screen-only">'+reportMonthPicker()+'</div>'+
   (tab==='monthly'?monthlyReportView(r):'<div class="callout info">Margem por cliente no mês de conclusão, após cashback e materiais. Não inclui despesas fixas ou impostos.</div>'+
   table(['Cliente','Atendimentos concluídos','Receita líquida','Custo histórico de materiais','Saldo antes dos custos privados'],r.clients.map(x=>[e(x.name),num(x.count),reportMoney(x.net),reportMoney(x.cost),reportMoney(x.margin)+(x.net?' ('+Math.round(x.margin/x.net*100)+'%)':'')]),'',false));
 }
 const range=ledgerExportPeriod(),all=visibleLedger(),report=StudioFinancePeriod.summarize(state,range,StudioRules),c=report.cash,p=report.performance;
 const cutoff=range.to<today?range.to:today,paidThrough=state.ledger.filter(x=>x.date<=cutoff&&x.status==='Pago');
 const signed=v=>'<strong class="'+(v>0?'positive':v<0?'negative':'')+'">'+reportMoney(v)+'</strong>';
 const shortDate=d=>fmt(d,{day:'2-digit',month:'2-digit',year:'numeric'});
 const rangeLabel=period==='all'?'Todo o histórico':shortDate(range.from)+(range.to===range.from?'':' a '+shortDate(range.to));
 const controls='<section class="card panel"><div class="report-controls finance-period-controls"><label class="field"><span>Período</span><select id="period" aria-label="Período">'+StudioFinancePeriod.modes.map(([v,l])=>'<option value="'+v+'" '+(period===v?'selected':'')+'>'+l+'</option>').join('')+'</select></label>'+
 (period==='custom'?btn('Alterar intervalo','ledgerPeriod','smallbtn','calendar'):period==='all'?'':'<label class="field"><span>Data de referência</span><input type="date" id="ledgerAnchor" aria-label="Data de referência" value="'+e(ledgerAnchor)+'"></label>'+btn('Anterior','ledgerShift:-1','','left')+btn('Próximo','ledgerShift:1','','right'))+btn('Hoje','ledgerToday','','calendar')+'</div><p class="small muted" style="margin:8px 0 0"><strong>'+e(rangeLabel)+'</strong> · Indicadores do período inteiro. Os filtros da tabela de lançamentos também se aplicam ao CSV.</p></section>';
 const summary=panel(report.daily?'Movimentação por dia':'Movimentação por mês','Recebimentos e pagamentos efetivos, pela data registrada no lançamento.',
 table([report.daily?'Data':'Mês','Recebido','Pago','Resultado',''],report.rows.map(r=>[e(report.daily?shortDate(r.key):fmt(r.key+'-01',{month:'long',year:'numeric'})),reportMoney(r.cash.received),reportMoney(r.cash.paid),signed(r.cash.balance),btn('Consultar','ledgerDrill:'+r.key,'smallbtn')]),'',false));
 return head('Financeiro','Acompanhe caixa, despesas, receitas e rentabilidade.',btn('Resumo de atendimentos','attendancePeriod','','download')+btn('Gasto com clientes','giftExpense','','gift')+btn('Exportar CSV','export:ledger','','download')+btn('Nova despesa','newExpense','','plus')+btn('Compra parcelada','installmentNew','','wallet')+btn('Novo lançamento','ledger','primary','plus'))+tabs+controls+
 '<div class="grid kpis">'+kpi('Faturamento recebido',reportMoney(c.received),'Entradas pagas','cash','green')+kpi('Despesas pagas',reportMoney(c.paid),'Saídas pagas','wallet','rose')+kpi('Resultado do período',signed(c.balance),c.balance>0?'Fechamento positivo':c.balance<0?'Fechamento negativo':'Fechamento equilibrado','chart',c.balance>0?'green':c.balance<0?'rose':'')+kpi('A receber / a pagar',reportMoney(c.receivable)+' / '+reportMoney(c.payable),'Valores pendentes; fora do resultado','clock','nude')+kpi('Saldo acumulado',money(sum(paidThrough,'Entrada')-sum(paidThrough,'Saída')),'Até '+shortDate(cutoff)+' · todas as origens','wallet')+kpi('Serviços concluídos',reportMoney(p.net),p.count+' atendimento(s) · receita líquida, separada do caixa','cash')+'</div>'+summary+
 (ledgerMethod&&ledgerMethod!=='Misto'?'<p class="small muted">O filtro inclui lançamentos mistos que contêm a forma selecionada; o lançamento aparece com seu valor integral.</p>':'')+
 table(['Data','Descrição','Centro de custo','Categoria','Forma','Valor','Status',''],all.filter(match).sort((a,b)=>b.date.localeCompare(a.date)).map(x=>[fmt(x.date),'<strong>'+e(x.desc)+'</strong>'+(x.receiptRef?'<small>Comprovante: '+e(x.receiptRef)+'</small>':'')+(x.financeAdjustment?'<small>Recebimento vinculado: '+e(x.relatedEntryId)+'</small>':''),e(StudioRules.costCenter(x)),e(x.cat)+(x.expenseClientId?'<small>'+e(client(x.expenseClientId).name)+'</small>':''),paymentLabel(x),'<strong class="'+(x.type==='Entrada'?'positive':'negative')+'">'+(x.type==='Entrada'?'+':'−')+money(x.amount)+'</strong>',status(x.status),financeLedgerActions(x)]),ledgerFilterSelect('ledgerOrigin','Origem',[['','Todas as origens'],['courses','Cursos'],['services','Atendimentos'],['fixed','Despesas fixas'],['purchases','Compras'],['other','Outros']],ledgerOrigin)+ledgerFilterSelect('ledgerType','Tipo',[['','Entradas e saídas'],['Entrada','Entradas'],['Saída','Saídas']],ledgerType)+ledgerFilterSelect('ledgerMethod','Forma presente no lançamento',[['','Todas as formas'],...['Pix','Cartão','Dinheiro','Transferência','Misto','Cashback'].map(x=>[x,x])],ledgerMethod));
}
function ledgerPeriodForm(){
 form('Intervalo personalizado',field('from','Data inicial',ledgerFrom,'date','required')+field('to','Data final',ledgerTo,'date','required'),v=>{
  if(!StudioRules.isDate(v.from)||!StudioRules.isDate(v.to)||v.from>v.to)throw Error('Selecione um intervalo válido.');
  ledgerFrom=v.from;ledgerTo=v.to;period='custom';close();render();
 },'Aplicar período');
}
function financeLedgerActions(x){
 if(x.installmentGroupId)return '<div class="actions">'+(x.status==='A pagar'?btn('Registrar pagamento','installmentPay:'+x.id,'smallbtn'):status('Pago'))+btn('Comprovantes','financeDocOpen:'+x.id,'smallbtn')+'</div>';
 if(x.courseSaleId)return '<div class="actions">'+btn('Ver venda','courseSaleFromLedger:'+x.courseSaleId,'smallbtn')+btn('Comprovantes','financeDocOpen:'+x.id,'smallbtn')+'</div>';
 const locked=x.appointmentId||x.purchaseId||x.pixAdvanceFor||x.pixRefundFor||x.financeAdjustment||state.ledger.some(l=>l.relatedEntryId===x.id);
 let content=locked?'<span class="muted small">Vinculado</span>':btn('Editar','ledger:'+x.id,'smallbtn','edit');
 if(StudioRules.adjustableReceipt(x)){
  if(StudioRules.adjustmentBalance(state,x.id,'fee')>0)content+=btn('Taxa','financeFee:'+x.id,'smallbtn');
  if(StudioRules.adjustmentBalance(state,x.id,'refund')>0)content+=btn('Reembolso','financeRefund:'+x.id,'smallbtn');
 }
 return '<div class="actions">'+content+btn('Comprovantes','financeDocOpen:'+x.id,'smallbtn')+'</div>';
}
function financeClosingView(){
 const r=StudioRules.monthlyFinance(state,reportMonth),loaded=financeHistory?.month===reportMonth,events=loaded?financeHistory.events:[],latest=events[0],closed=latest?.action==='close',past=reportMonth<today.slice(0,7);
 const next=loaded&&past?btn(closed?'Reabrir mês':'Fechar mês',closed?'financeReopen':'financeClose',closed?'smallbtn danger':'primary smallbtn'):'';
 const rows=loaded?(events.length?events.map(ev=>'<div class="listrow"><div><strong>'+e(ev.action==='close'?'Fechamento':'Reabertura')+' · '+e(new Date(ev.at).toLocaleString('pt-BR',{timeZone:'America/Sao_Paulo'}))+'</strong><p>'+e(ev.reason)+'</p><small>Versão dos dados '+e(ev.version)+(ev.snapshot?' · Recebido '+money(ev.snapshot.received)+' · Pago '+money(ev.snapshot.paid):'')+'</small></div></div>').join(''):empty('Nenhum evento registrado.')):empty('Consulte o banco para verificar o fechamento.');
 return '<div class="report-controls">'+reportMonthPicker()+btn('Consultar fechamento','financeRefresh','','calendar')+next+'</div>'+reportMetrics(r)+panel('Situação do mês',loaded?(closed?'Fechado — alterações financeiras retroativas bloqueadas.':'Aberto — lançamentos podem ser alterados.'):financeLoading?'Consultando…':'Situação não consultada.','<div class="callout info">'+(past?'Feche após conferir os recebimentos, pagamentos, saldos pendentes e comprovantes. Reabrir exige justificativa e fica registrado no histórico.':'O mês atual e meses futuros não podem ser fechados.')+' Pendências do mês fechado só podem ser corrigidas após reabertura. Não é escrituração fiscal.</div>'+rows);
}
async function refreshFinanceHistory(){
 if(financeLoading||!state)return;
 const month=reportMonth;financeLoading=true;
 try{const events=await StudioCloud.financeMonth('list',month);if(StudioCloud.hasSession())financeHistory={month,events};}
 catch(err){financeHistory=null;notify(err.message)}
 finally{financeLoading=false;if(state&&page==='finance')render()}
}
function financeClosingForm(reopen){
 const month=reportMonth,active=financeHistory?.month===month?financeHistory.events[0]:null;
 if(financeHistory?.month!==month||month>=today.slice(0,7)||!!reopen!==(active?.action==='close')){notify('Atualize a situação do mês.');return}
 const r=StudioRules.monthlyFinance(state,month);
 form(reopen?'Reabrir mês':'Fechar mês','<div class="callout warning field full">'+e(month)+(reopen?' · A reabertura libera alterações e fica no histórico.':' · O fechamento bloqueia alterações. Valores pendentes: '+reportMoney(r.cash.receivable)+' a receber e '+reportMoney(r.cash.payable)+' a pagar.')+'</div>'+field('reason','Justificativa', '', 'text','required maxlength="500"',true),v=>{
  if(financeLoading)return;
  const reason=String(v.reason||'').trim();if(!reason||reason.length>500)throw Error('Informe a justificativa.');
  const submit=modalEl.querySelector('button[type=submit]');if(submit)submit.disabled=true;
  financeLoading=true;
  StudioCloud.financeMonth(reopen?'reopen':'close',month,{expectedEventId:active?.id??null,reason}).then(events=>{if(StudioCloud.hasSession()){financeHistory={month,events};close();render();notify(reopen?'Mês reaberto.':'Fechamento registrado no banco.')}}).catch(err=>{financeHistory=null;const node=document.getElementById('modalError');if(node)node.textContent=err.message;else notify(err.message)}).finally(()=>{financeLoading=false;if(submit)submit.disabled=false});
 },reopen?'Confirmar reabertura':'Confirmar fechamento');
}
function financeAdjustmentForm(lid,kind){
 const l=state.ledger.find(x=>x.id===lid),available=StudioRules.adjustmentBalance(state,lid,kind);
 if(!StudioRules.adjustableReceipt(l)||available<=0){notify('Recebimento indisponível.');return}
 form(kind==='fee'?'Registrar taxa':'Registrar reembolso','<div class="callout warning field full">Recebimento: '+e(l.desc||l.id)+' · '+money(l.amount)+'. Saldo disponível para este ajuste: '+money(available)+'. Registre somente valor efetivamente pago e conferido. O sistema não movimentará dinheiro e o registro será imutável.</div>'+field('desc','Descrição / motivo','', 'text','required maxlength="500"',true)+field('amount','Valor pago (R$)',available,'number','min=".01" max="'+available+'" step=".01" required')+field('date','Data do pagamento',today,'date','min="'+e(l.date)+'" max="'+today+'" required')+select('method','Forma de pagamento',StudioRules.methods,l.method)+field('receiptRef','Referência do comprovante (opcional)','','text','maxlength="200"',true),v=>{
  if(StudioCloud.hasPending()||StudioCloud.isBlocked())throw Error('Aguarde a sincronização.');
  const next=StudioRules.addFinanceAdjustment(state,lid,kind,v,{id,today});
  const submit=modalEl.querySelector('button[type=submit]');if(submit)submit.disabled=true;
  state=next;lastSaved=JSON.stringify(next);
  StudioCloud.save(next).then(()=>{close();render();notify('Ajuste financeiro registrado.')}).catch(err=>{const node=document.getElementById('modalError');if(node)node.textContent=err.message;else notify(err.message)}).finally(()=>{if(submit)submit.disabled=false});
 },'Registrar pagamento');
}
let financeDocsData=null,financeAuditData=null,accountingEmailData=null;
function financeDocRows(rows){
 const A=StudioAccounting;
 return table(['Documento','Lançamento original','Situação','Integridade e ações'],rows.map(x=>[
  '<strong>'+e(x.file_name)+'</strong><small>'+e(x.category)+' · '+num(x.file_size/1024)+' KB</small>'+(x.note?'<small>'+e(x.note)+'</small>':''),
  '<strong>'+e(x.ledger_snapshot?.desc||x.ledger_id)+'</strong><small>'+fmt(x.ledger_date)+' · '+money(x.ledger_snapshot?.amount)+'</small><small>'+e(x.ledger_id)+'</small>',
  status(A.statusLabel(x.status))+(x.current_status!=='original'?'<small class="negative">'+e(x.current_status==='ausente'?'Lançamento original não está mais no caixa':'Lançamento alterado; registro original preservado')+'</small>':'')+(x.close_reason?'<small>'+e(x.close_reason)+'</small>':''),
  '<div class="actions">'+(A.included(x)?btn('Baixar','financeDocDownload:'+x.id,'smallbtn','download'):'')+(x.status==='ready'?btn('Invalidar','financeDocVoid:'+x.id,'smallbtn danger'):'')+(x.status==='pending'?(x.object_present?btn('Concluir envio','financeDocComplete:'+x.id,'smallbtn'):'')+btn('Descartar reserva','financeDocDiscard:'+x.id,'smallbtn danger'):'')+'</div><small title="'+e(x.sha256)+'">SHA-256 '+e(x.sha256?.slice(0,16))+'…</small>'+((A.included(x)&&!x.object_present)?'<small class="negative">Arquivo ausente no Storage</small>':'')
 ]),'',false);
}
function financeDocumentsPage(){
 const d=financeDocsData?.month===reportMonth?financeDocsData:null,a=financeAuditData?.month===reportMonth?financeAuditData:null;
 const docs=d?.rows||[],events=a?.rows||[],pending=docs.filter(x=>x.status==='pending').length;
 const formats=StudioAccounting;
 return '<div class="report-controls">'+reportMonthPicker()+btn('Consultar documentos','financeDocsRefresh','smallbtn','refresh')+'</div>'+
 '<div class="callout info">Somente a administração com segundo fator pode acessar os arquivos. PDF, JPG e PNG de até 2 MB; limite inicial de 20 MB ou 80 reservas. Invalidar preserva o histórico e o arquivo. Compartilhe documentos apenas com destinatários autorizados.</div>'+
 (d?'<div class="grid kpis">'+kpi('Comprovantes registrados',docs.filter(x=>formats.included(x)).length,'Inclui documentos invalidados','box')+kpi('Envios pendentes',pending,'Reveja antes de exportar','clock')+kpi('Espaço reservado',num(d.used_bytes/1048576)+' MB',num(d.used_files)+' de '+e(d.max_files)+' reservas · limite '+num(d.max_bytes/1048576)+' MB','chart')+'</div>':'')+
 panel('Comprovantes do mês','Vinculados aos lançamentos pela data original ou atual.',d?financeDocRows(docs):empty(financeLoading?'Consultando…':'Consulte o mês para verificar os documentos.'),btn('Anexar comprovante','financeDocUpload','primary','plus'))+
 panel('Resumo detalhado dos atendimentos','Um único PDF com atendimentos, pagamentos e recibos registrados.', '<p class="small muted">Inclui atendimentos, sinais, pagamentos mistos, estornos, totais e uma seção independente de recibos (inclusive cancelados), sem dupla contagem. Não inclui anexos originais, CPF, observações privadas ou contatos.</p>',btn('Consultar e baixar PDF','attendanceReport','primary','download'))+
 accountingEmailPanel()+
 panel('Histórico de exportações','Registro de preparo no banco e resultado de geração no navegador; não comprova download, impressão ou entrega.',a?table(['Data e usuário','Formato / período','Resultado','Versão e integridade'],events.map(ev=>[
  e(new Date(ev.occurred_at).toLocaleString('pt-BR',{timeZone:'America/Sao_Paulo'}))+'<small>'+e(ev.actor_email)+'</small>',
  '<strong>'+e(formats.formatLabel(ev.format))+'</strong><small>'+fmt(ev.period_from,{day:'2-digit',month:'2-digit',year:'numeric'})+' – '+fmt(ev.period_to,{day:'2-digit',month:'2-digit',year:'numeric'})+'</small>',
  status(formats.eventLabel(ev.action))+'<small>'+e(ev.metadata?.month_state||'')+'</small>',
  'v'+e(ev.state_version)+'<small>'+e(ev.export_id)+'</small>'+btn('Detalhes','financeAuditDetail:'+ev.id,'smallbtn')
 ]),'',false)+ '<p class="small muted">Até '+e(a.limit)+' eventos mais recentes que intersectam o mês.</p>':empty('Consulte o histórico.'),btn('Atualizar','financeDocsRefresh','smallbtn'))+'<details class="card panel"><summary>Exportação completa (opcional)</summary><p class="small muted">Arquivo ZIP para arquivo contábil completo, com comprovantes e auditoria. Não é utilizado no envio rotineiro de e-mail. Guarde em local privado.</p>'+btn('Gerar arquivo completo ZIP','financePackage','smallbtn','download')+'</details>';
}
function accountingEmailPanel(){
 const a=accountingEmailData?.month===reportMonth?accountingEmailData:null;
 const labels={sending:'Em processamento',accepted:'Aceito pela Brevo',failed:'Recusado pelo provedor',unknown:'Resultado incerto — não repita sem conferir'};
 const body=a?'<div class="listrow"><span>Destinatário autorizado</span><strong>'+e(a.recipient||'Não cadastrado')+'</strong></div>'+
 '<div class="listrow"><span>Transporte</span><strong>'+e(a.transport_ready?'Disponível':'Pausado ou indisponível')+'</strong></div>'+
 '<div class="actions">'+btn(a.recipient?'Alterar destinatário':'Cadastrar contador','accountingEmailConfig','smallbtn','edit')+(a.recipient?btn('Remover destinatário','accountingEmailDisable','smallbtn'):'')+
 (a.recipient&&a.transport_ready?btn('Enviar resumo PDF por e-mail','accountingEmailSend','primary','message'):'')+'</div>'+
 '<p class="small muted">O envio é iniciado por você, para a competência selecionada. Um PDF privado, até 3 MB, com os atendimentos e formas de pagamento. Não inclui comprovantes ou dados de contato. Confira o endereço e o conteúdo antes de transmitir; o aceite da Brevo não comprova recebimento.</p>'+
 (a.rows.length?table(['Data','Destinatário','Situação','Versão / arquivo'],a.rows.map(x=>[e(new Date(x.created_at).toLocaleString('pt-BR',{timeZone:'America/Sao_Paulo'})),e(x.recipient),e(labels[x.status]||'Envio não realizado'),e(x.format==='attendance_pdf'?'Resumo PDF':'Arquivo anterior')+' · v'+e(x.state_version)+'<small>'+num(x.artifact_bytes/1024)+' KB · '+e((x.artifact_sha256||'').slice(0,16))+'…</small>']),'',false):empty('Nenhum envio nesta competência.')):empty('Consulte os documentos para carregar a configuração de envio.');
 return panel('Envio à contabilidade','Envie o resumo detalhado em PDF sem baixar o arquivo.',body,btn('Atualizar envios','financeDocsRefresh','smallbtn','refresh'));
}
function accountingEmailConfigure(){
 const a=accountingEmailData;if(!a||a.month!==reportMonth||financeLoading)return;
 const month=reportMonth,epoch=workspaceEpoch;
 form('Destinatário da contabilidade',
 '<div class="callout warning field full">Informe somente o e-mail do contador autorizado a receber resumo financeiro identificado de clientes e atendimentos. Nenhum documento é enviado ao salvar.</div>'+
 field('recipient','E-mail do contador',a.recipient||'','email','required maxlength="254"',true)+
 field('repeat','Confirme o e-mail','','email','required maxlength="254"',true)+
 check('confirmed','Confirmo que o destinatário está autorizado a receber o resumo detalhado de atendimentos da Pintart.',false),async v=>{
   const recipient=v.recipient.trim().toLowerCase(),repeat=v.repeat.trim().toLowerCase();
   if(!v.confirmed||recipient!==repeat)throw Error('Confira os dois endereços e confirme a autorização.');
   financeLoading=true;
   try{const result=await StudioCloud.accountingEmail('configure',{month,enabled:true,recipient,repeat,confirmed:true});if(epoch!==workspaceEpoch||!state)return;accountingEmailData={...result,month};close();render();notify('Destinatário cadastrado. Nenhum arquivo foi enviado.');}
   finally{financeLoading=false}
 },'Confirmar destinatário');
}
async function accountingEmailDisable(){
 const a=accountingEmailData;if(!a?.recipient||financeLoading||a.month!==reportMonth)return;
 if(!window.confirm('Remover o destinatário autorizado? Nenhum novo resumo será enviado até configurar outro endereço.'))return;
 const month=reportMonth,epoch=workspaceEpoch;financeLoading=true;
 try{const result=await StudioCloud.accountingEmail('configure',{month,enabled:false,confirmed:true});if(epoch===workspaceEpoch&&state){accountingEmailData={...result,month};render();notify('Destinatário removido. Histórico preservado.');}}
 catch(err){if(epoch===workspaceEpoch)notify(err.message)}finally{financeLoading=false}
}
async function accountingEmailSend(){
 const a=accountingEmailData,month=reportMonth,epoch=workspaceEpoch;
 if(financeLoading||!state||a?.month!==month||!a.recipient||!a.transport_ready)return notify('Consulte os documentos e configure o destinatário autorizado.');
 form('Enviar resumo de atendimentos',
 '<div class="callout warning field full">Competência: <strong>'+e(month)+'</strong><br>Destinatário: <strong>'+e(a.recipient)+'</strong><br>O PDF contém nomes de clientes, procedimentos, valores e formas de pagamento, em ordem de atendimento. O servidor gerará a cópia com os dados sincronizados, sem comprovantes ou documentos pessoais. O envio não pode ser revogado depois do aceite.</div>'+
 check('confirmed','Revisei a competência, conferi o endereço e autorizo o envio deste resumo ao contador.',false),async v=>{
   if(!v.confirmed)throw Error('Confirme o envio.');
   if(reportMonth!==month||epoch!==workspaceEpoch||!state)throw Error('Competência alterada. Reabra o envio.');
   financeLoading=true;
   try{
     const result=await StudioCloud.accountingEmail('send',{month,expected_email:a.recipient,confirmed:true});
     if(epoch!==workspaceEpoch||!state)return;
     close();
     notify(result.duplicate?'Já existe tentativa para esta versão. Confira o histórico.':result.status==='accepted'?'Resumo PDF aceito pela Brevo. Confirme o recebimento com o contador.':result.status==='failed'?'Provedor recusou o envio. Confira o histórico.':'Resultado incerto. Confira o histórico antes de tentar novamente.');
   }finally{financeLoading=false;if(epoch===workspaceEpoch&&state&&page==='finance'&&tab==='documents')refreshFinanceDocuments()}
 },'Enviar PDF');
}
async function refreshFinanceDocuments(){
 if(financeLoading||!state||!StudioCloud.hasSession()||StudioCloud.isBlocked())return;
 const epoch=workspaceEpoch,month=reportMonth;financeLoading=true;
 try{
  const d=await StudioCloud.financeAccounting('list',{month}),a=await StudioCloud.financeAccounting('audit',{month});
  if(epoch===workspaceEpoch&&state&&month===reportMonth){financeDocsData={...d,month};financeAuditData={...a,month}}
  try{const email=await StudioCloud.accountingEmail('status',{month});if(epoch===workspaceEpoch&&state&&month===reportMonth)accountingEmailData={...email,month};}catch{if(epoch===workspaceEpoch&&state&&month===reportMonth)accountingEmailData=null;}
 }catch(err){if(epoch===workspaceEpoch){financeDocsData=null;financeAuditData=null;notify(err.message)}}
 finally{financeLoading=false;if(state&&page==='finance'&&tab==='documents')render()}
}
function financeAuditDetail(eid){
 const ev=financeAuditData?.rows.find(x=>x.id===eid);if(!ev)return;
 dialog('Auditoria da exportação','<div class="callout info">'+e(StudioAccounting.eventLabel(ev.action))+' · '+e(StudioAccounting.formatLabel(ev.format))+'</div><div class="listrow"><span>Identificador</span><strong>'+e(ev.export_id)+'</strong></div><div class="listrow"><span>Versão</span><strong>'+e(ev.state_version)+'</strong></div><p class="small">SHA-256 do snapshot:</p><p class="small" style="overflow-wrap:anywhere">'+e(ev.snapshot_hash)+'</p>'+(ev.metadata?.artifact_sha256?'<p class="small">SHA-256 do arquivo:</p><p class="small" style="overflow-wrap:anywhere">'+e(ev.metadata.artifact_sha256)+'</p><p class="small">'+num(ev.metadata.artifact_bytes/1024)+' KB</p>':'')+'<p class="small muted">O hash do arquivo foi calculado no navegador durante a geração. O histórico não confirma que ele foi salvo ou enviado.</p>',null);
}
async function financeEvidenceOpen(ledgerId){
 if(financeLoading||!state)return;
 const epoch=workspaceEpoch;financeLoading=true;
 try{
  const data=await StudioCloud.financeAccounting('list',{ledger_id:ledgerId});
  if(epoch!==workspaceEpoch||!state)return;
  const l=state.ledger.find(x=>x.id===ledgerId);
  dialog('Comprovantes do lançamento','<div class="callout info">'+e(l?.desc||ledgerId)+(l?' · '+money(l.amount):'')+'</div>'+(l?'<div class="actions">'+btn('Anexar arquivo','financeDocUpload:'+ledgerId,'primary','plus')+'</div>':'')+financeDocRows(data.rows),null);
 }catch(err){if(epoch===workspaceEpoch)notify(err.message)}
 finally{financeLoading=false}
}
function financeDocUploadForm(ledgerId=''){
 const choices=state.ledger.filter(x=>ledgerId?x.id===ledgerId:x.date.startsWith(reportMonth+'-')).sort((a,b)=>b.date.localeCompare(a.date));
 if(!choices.length)return notify('Registre e sincronize um lançamento desse mês antes de anexar.');
 form('Anexar comprovante',select('ledger_id','Lançamento',choices.map(x=>[x.id,fmt(x.date)+' · '+x.desc+' · '+money(x.amount)]),ledgerId||choices[0].id,true)+select('category','Tipo de documento',['Comprovante','Nota fiscal','Outro'],'Comprovante')+
 '<div class="field full"><label for="financeDocFile">Arquivo privado · PDF, JPG ou PNG (até 2 MB)</label><input id="financeDocFile" name="file" type="file" accept="application/pdf,image/jpeg,image/png" required></div>'+field('note','Referência ou observação','','text','maxlength="500"',true)+
 '<div class="callout info field full">O arquivo fica vinculado à versão do lançamento no momento do envio. Repita a seleção do mesmo arquivo para retomar um envio interrompido.</div>',async v=>{
  const epoch=workspaceEpoch,chosen=v.ledger_id;if(!choices.some(x=>x.id===chosen))throw Error('Selecione o lançamento.');
  financeLoading=true;
  try{await StudioCloud.uploadFinanceEvidence(chosen,v.file,v.category,v.note||'');if(epoch!==workspaceEpoch||!state)return;close();notify('Comprovante verificado e registrado.');}
  finally{financeLoading=false}
  if(epoch!==workspaceEpoch||!state)return;
  if(page==='finance'&&tab==='documents')await refreshFinanceDocuments();else await financeEvidenceOpen(chosen);
 },'Enviar arquivo');
}
async function financeDocDownload(fid){
 if(financeLoading||!state)return;
 const epoch=workspaceEpoch;financeLoading=true;
 try{
  const row=await StudioCloud.financeAccounting('get',{id:fid});
  if(!StudioAccounting.included(row))throw Error('Comprovante indisponível.');
  const bytes=await StudioCloud.readFinanceEvidence(row);
  if(epoch!==workspaceEpoch||!state||!StudioCloud.hasSession())return;
  const name=(StudioAccounting.safeName(row.file_name).replace(/\.[^.]*$/,'')||'comprovante')+'.'+StudioAccounting.ext[row.mime];
  financeDownload(bytes,row.mime,name);notify('Comprovante verificado e preparado.');
 }catch(err){if(epoch===workspaceEpoch)notify(err.message)}finally{financeLoading=false}
}
function financeDocStateForm(fid,action){
 const discard=action==='abandon';
 form(discard?'Descartar reserva':'Invalidar comprovante','<div class="callout warning field full">'+(discard?'O envio pendente deixará de ser utilizável. Se já houver arquivo, ele não será apagado automaticamente.':'O comprovante será marcado como inválido, mas permanecerá no histórico contábil e no pacote ZIP.')+'</div>'+field('reason','Justificativa obrigatória','','text','minlength="3" maxlength="300" required',true),async v=>{
  if(v.reason.trim().length<3)throw Error('Informe a justificativa.');
  const epoch=workspaceEpoch;financeLoading=true;let row;
  try{row=await StudioCloud.financeAccounting(action,{id:fid,reason:v.reason.trim()});if(epoch!==workspaceEpoch||!state)return;close();notify(discard?'Reserva descartada.':'Comprovante invalidado; histórico preservado.')}
  finally{financeLoading=false}
  if(epoch===workspaceEpoch&&state){if(page==='finance'&&tab==='documents')await refreshFinanceDocuments();else await financeEvidenceOpen(row.ledger_id)}
 },discard?'Descartar reserva':'Invalidar');
}
async function financeDocComplete(fid){
 if(financeLoading||!state)return;
 const epoch=workspaceEpoch;financeLoading=true;let row;
 try{
  row=await StudioCloud.financeAccounting('get',{id:fid});
  if(row.status!=='pending'||!row.object_present)throw Error('Envio pendente indisponível.');
  await StudioCloud.readFinanceEvidence(row);
  row=await StudioCloud.financeAccounting('complete',{id:fid,sha256:row.sha256});
  if(epoch!==workspaceEpoch||!state)return;close();notify('Comprovante verificado e registrado.');
 }catch(err){if(epoch===workspaceEpoch)notify(err.message);return}finally{financeLoading=false}
 if(epoch===workspaceEpoch&&state){if(page==='finance'&&tab==='documents')await refreshFinanceDocuments();else await financeEvidenceOpen(row.ledger_id)}
}
function financeDownload(bytes,type,name){
 const url=URL.createObjectURL(new Blob([bytes],{type})),a=document.createElement('a');a.href=url;a.download=name;document.body.appendChild(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),60000);
}
function ledgerExportPeriod(){return StudioFinancePeriod.bounds(period,ledgerAnchor,ledgerFrom,ledgerTo)}
function attendancePreviewMarkup(data){
 const r=StudioAttendanceReport.summarize(data),t=r.totals,M=StudioAttendanceReport.money,D=StudioAttendanceReport.date;
 return '<div class="callout info">Período: <strong>'+e(D(r.from))+' a '+e(D(r.to))+'</strong> · '+num(t.completed)+' atendimento(s) concluído(s). O caixa e os serviços são exibidos separadamente.</div>'+
 '<div class="listrow"><span>Valor líquido dos serviços</span><strong>'+e(M(t.net))+'</strong></div><div class="listrow"><span>Caixa recebido / pago</span><strong>'+e(M(t.received))+' / '+e(M(t.paid))+'</strong></div><div class="listrow"><span>Resultado do período</span><strong class="'+(t.balance>0?'positive':t.balance<0?'negative':'')+'">'+e(M(t.balance))+'</strong></div><div class="listrow"><span>A receber / a pagar</span><strong>'+e(M(t.receivable))+' / '+e(M(t.payable))+'</strong></div>'+
 (r.rows.length?r.rows.map(a=>'<div class="listrow"><div><strong>'+e(D(a.day)+' · '+a.time+' · '+a.client)+'</strong><p class="small">'+e(a.service)+'</p>'+(a.discount?'<small>Cashback: '+e(M(a.discount))+'</small>':'')+a.payments.map(p=>'<p class="small muted">'+e(p)+'</p>').join('')+(a.received-a.refunded!==a.net?'<small class="negative">Recebimento líquido vinculado: '+e(M(a.received-a.refunded))+' · confira a diferença</small>':'')+'</div><strong>'+e(M(a.net))+'</strong></div>').join(''):empty('Nenhum atendimento concluído neste período.'))+
 (r.receiptsAvailable?'<h3>Recibos registrados no período</h3><p class="small muted">Por data de pagamento. Não somados novamente ao caixa.</p>'+(r.receipts.length?r.receipts.map(x=>'<div class="listrow"><div><strong>'+e(D(x.day)+' · '+x.number+' · '+x.client)+'</strong><p class="small">'+e(x.service+' · '+x.method+' · '+(x.voided?'Cancelado — sem validade':'Ativo'))+'</p></div><strong>'+e(M(x.amount))+'</strong></div>').join(''):empty('Nenhum recibo registrado neste período.')):'')+
 '<p class="small muted">O PDF não inclui CPF, contatos, observações privadas ou anexos originais. Documento gerencial, não fiscal.</p>';
}
async function exportFinancial(format,selectedRange=null){
 if(!state||!StudioCloud.hasSession()||StudioCloud.isBlocked()||StudioCloud.hasPending()||financeLoading)return notify('Aguarde a sincronização ou entre novamente.');
 if(format==='attendance_pdf'&&selectedRange&&(selectedRange.from==='0001-01-01'||((new Date(selectedRange.to)-new Date(selectedRange.from))/86400000)>366))return notify('Selecione até um ano para gerar o resumo de atendimentos.');
 if(format==='package'&&!window.confirm('Este ZIP contém dados privados e não tem senha. Guarde e compartilhe somente com o contador autorizado. Gerar pacote?'))return;
 const epoch=workspaceEpoch,month=reportMonth,A=StudioAccounting;let data=null,finished=false;financeLoading=true;
 try{
  const args=format==='ledger_csv'?{...ledgerExportPeriod(),origin:ledgerOrigin,type:ledgerType,method:ledgerMethod}:{month};
  data=await StudioCloud.financeAccounting('prepare',{format,...(format==='attendance_pdf'&&selectedRange?selectedRange:args)});
  if(epoch!==workspaceEpoch||!state||!StudioCloud.hasSession())return;
  if(data.format!==format||!data.payload||!data.export_id||!/^[a-f0-9]{64}$/.test(data.snapshot_hash||''))throw Error('Resposta da exportação inválida.');
  if(format==='print'){
   if(page!=='finance'||tab!=='monthly'||reportMonth!==month)throw Error('O mês em exibição mudou.');
   const end=await StudioCloud.financeAccounting('finish',{export_id:data.export_id,outcome:'print_requested'});
   if(end.action!=='print_requested')throw Error('Não foi possível registrar a impressão.');
   finished=true;window.print();notify('Impressão solicitada. A impressão ou salvamento depende do navegador.');return;
  }
  let bytes,type,name;
  if(format==='ledger_csv'){
   bytes=new TextEncoder().encode(A.ledgerCSV(data.payload.ledger,StudioRules));type='text/csv;charset=utf-8';name='pintart-lancamentos-'+(period==='all'?'todos':data.from+'-a-'+data.to)+'.csv';
  }else if(format==='attendance_pdf'){
   bytes=StudioAttendanceReport.build(data);type='application/pdf';name='pintart-resumo-atendimentos-'+data.from+'-a-'+data.to+'.pdf';
  }else{
   const r=StudioRules.monthlyFinance(data.payload,month);
   if(format==='xlsx'){
    bytes=StudioFinanceXlsx.report(data.payload,r,StudioRules.costCenter,data.events,{id:data.export_id,version:data.version,prepared_at:data.prepared_at,snapshot_hash:data.snapshot_hash,month_state:data.month_state});type='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';name='pintart-financeiro-'+month+'.xlsx';
   }else if(format==='monthly_csv'){
    bytes=new TextEncoder().encode(StudioRules.monthlyFinanceCSV(r));type='text/csv;charset=utf-8';name='pintart-relatorio-'+month+'.csv';
   }else if(format==='package'){
    const pending=data.attachments.filter(x=>x.status==='pending').length;
    if(pending&&!window.confirm(pending+' envio(s) pendente(s) aparecerão apenas no inventário, sem arquivo. Deseja continuar?'))throw Error('Pacote cancelado. Revise os envios pendentes.');
    bytes=await A.buildPackage(data,StudioRules,StudioFinanceXlsx,row=>StudioCloud.readFinanceEvidence(row));type='application/zip';name='pintart-contabilidade-'+month+'.zip';
   }else throw Error('Formato inválido.');
  }
  if(epoch!==workspaceEpoch||!state||!StudioCloud.hasSession())return;
  const hash=await A.sha256(bytes),end=await StudioCloud.financeAccounting('finish',{export_id:data.export_id,outcome:'generated',sha256:hash,size:bytes.length});
  if(end.action!=='generated'||end.metadata?.artifact_sha256!==hash)throw Error('Não foi possível registrar a integridade da exportação.');
  finished=true;
  if(epoch!==workspaceEpoch||!state||!StudioCloud.hasSession())return;
  if(format==='attendance_pdf'){
   dialog('Resumo detalhado de atendimentos',attendancePreviewMarkup(data),()=>{if(epoch!==workspaceEpoch||!StudioCloud.hasSession()||StudioCloud.isBlocked())throw Error('Sessão encerrada.');financeDownload(bytes,type,name);close();notify('PDF gerado e auditado. Guarde-o em local privado.')},'Baixar PDF');
  }else{financeDownload(bytes,type,name);notify('Arquivo gerado e auditado. Guarde-o em local privado.');}
 }catch(err){
  if(data?.export_id&&!finished&&epoch===workspaceEpoch&&StudioCloud.hasSession())try{await StudioCloud.financeAccounting('finish',{export_id:data.export_id,outcome:'failed'})}catch{/* prepared remains visible; no false completion */}
  if(epoch===workspaceEpoch)notify(err.message||'Não foi possível preparar a exportação.');
 }finally{financeLoading=false;if(epoch===workspaceEpoch&&state&&page==='finance'&&tab==='documents')refreshFinanceDocuments()}
}
function exportFinanceXlsx(){return exportFinancial('xlsx')}
function monthlyReportAction(action){return exportFinancial(action==='reportPrint'?'print':'monthly_csv')}
function inventory(){let alerts=state.stock.filter(stockAlert);let h=head('Estoque e insumos','Controle físico independente da agenda. Para registrar custos e rendimento real, use Consumo e custos.',pageBtn('Consumo e custos','costControl','','cash')+btn('Registrar compra','purchase','primary','plus')+archiveListButton('stock')+archiveListButton('kits')+btn('Novo insumo','stock','','plus'));let tabs=tabbar([['','Inventário'],['shopping','Lista de compras ('+alerts.length+')'],['kits','Kits descartáveis'],['packages','Embalagens e lotes'],['history','Movimentações']]);let k='<div class="grid kpis">'+kpi('Valor estimado em estoque',money(state.stock.reduce((s,p)=>s+StudioRules.stockValue(state,p),0)),'Saldo físico, inclusive vencidos até descarte','box')+kpi('Insumos cadastrados',activeRows('stock').length,'Produtos e insumos','list')+kpi('Recompras sugeridas',alerts.length,'Alertas automáticos','alert','rose')+kpi('Custo kit padrão',money(kitCost(activeRows('kits')[0])),'Por atendimento','cash','nude')+'</div>';if(tab==='packages'){const active=(state.stockPackages||[]).filter(x=>['sealed','open'].includes(x.status)),expired=active.filter(x=>packageExpiry(x)==='Vencida').length,soon=active.filter(x=>packageExpiry(x)==='Vence em até 30 dias').length;return h+tabs+k+'<div class="callout info">'+expired+' vencida(s) · '+soon+' vencendo em até 30 dias. Confira o saldo físico e a validade. Registros de atendimento não alteram este saldo.</div>'+packageRowsView()}if(tab==='shopping')return h+tabs+k+table(['Produto','Motivo','Saldo válido','Qtd. sugerida','Custo estimado','Fornecedor','Status',''],alerts.filter(match).map(p=>{let q=Math.max(1,Math.ceil(Number(p.min||0)+1-usableSealed(p)));return [e(p.name),e(stockReason(p)),num(stockTotal(p))+' '+e(p.measure),q+' emb.',money(q*p.cost),e(state.suppliers.find(f=>f.id===p.supplier)?.name||'—')+(StudioDirectory.active(state.suppliers.find(f=>f.id===p.supplier))?supplierWhatsApp(state.suppliers.find(f=>f.id===p.supplier),'Olá! Gostaria de cotar '+q+' embalagem(ns) de '+p.name+'.'):''),status(state.shopping[p.id]||'Pendente'),btn(state.shopping[p.id]==='Pedido realizado'?'Receber':'Registrar pedido',state.shopping[p.id]==='Pedido realizado'?'purchase:'+p.id:'order:'+p.id,'smallbtn')]}),btn('Exportar lista','export:shopping','','download'));if(tab==='kits')return h+tabs+k+'<div class="grid three">'+activeRows('kits').map(k=>'<div class="card itemcard"><div class="tile-icon">'+icon('box')+'</div><h3>'+e(k.name)+'</h3><p>'+k.items.length+' descartáveis · custo por atendimento</p><div class="kpi-val">'+money(kitCost(k))+'</div>'+k.items.map(x=>'<div class="listrow"><span>'+e(x.name)+'</span><strong>'+money(x.cost/x.qty*x.consume)+'</strong></div>').join('')+'<div class="actions">'+btn('Editar kit','kit:'+k.id,'smallbtn','edit')+archiveButton('kits',k.id)+'</div></div>').join('')+'<div class="card itemcard"><h3>Novo kit</h3><p>Agrupe os consumíveis por procedimento.</p><div class="actions">'+btn('Criar kit','kit','primary','plus')+'</div></div></div>';if(tab==='history')return h+tabs+k+table(['Data','Insumo','Movimento','Quantidade','Observação'],state.movements.filter(match).map(m=>[fmt(m.date),e(state.stock.find(p=>p.id===m.product)?.name||'—'),e(m.type),num(m.qty),e(m.note)+(m.packageId?'<small class="package-id">Unidade '+e(m.packageId)+'</small>':'')]),btn('Exportar','export:movements' ,'','download'));return h+tabs+k+table(['Insumo','Aberto em uso','Lacrados','Saldo válido','Fornecedor','Status',''],activeRows('stock').filter(match).map(p=>['<strong>'+e(p.name)+'</strong><small>'+e(p.brand)+' · '+e(p.cat)+'</small>',num(p.open)+' / '+num(p.pack)+' '+e(p.measure)+'<div class="progress"><i class="'+(p.open/p.pack<.3?'warn':'')+'" style="width:'+Math.min(100,p.open/p.pack*100)+'%"></i></div>',p.sealed+' un.', '<strong>'+num(stockTotal(p))+' '+e(p.measure)+'</strong>',e(state.suppliers.find(s=>s.id===p.supplier)?.name||'—'),stockAlert(p)?status('Recompra'):status('Ativo'),btn('Gerenciar','stockDetail:'+p.id,'smallbtn','edit')+archiveButton('stock',p.id)]),btn('Exportar','export:stock','','download'))}
function supplierName(fid){return state.suppliers.find(s=>s.id===fid)?.name||'Não informado'}
function supplierWhatsApp(f,message=''){
 const url=StudioDirectory.whatsapp(f);
 return url?'<a class="btn smallbtn" target="_blank" rel="noopener noreferrer" href="'+e(url+(message?'?text='+encodeURIComponent(message):''))+'">'+icon('message')+' WhatsApp</a>':'';
}
function suppliers(){
 const h=head('Diretório profissional','Fornecedores, manutenção, cotações e histórico real de compras.',archiveListButton('suppliers')+archiveListButton('supplierQuotes')+btn('Novo contato','supplier','primary','plus'))+tabbar([['','Contatos'],['quotes','Cotações'],['compare','Comparar preços'],['purchaseHistory','Histórico de compras']]);
 if(tab==='quotes'){
  const rows=activeRows('supplierQuotes').filter(match).slice().sort((a,b)=>b.date.localeCompare(a.date));
  return h+panel('Cotações registradas','Valores informados manualmente; não representam compras realizadas.',table(['Fornecedor','Insumo','Data / validade','Quantidade','Preço por embalagem','Frete','Total',''],rows.map(q=>[e(supplierName(q.supplier)),e(state.stock.find(p=>p.id===q.product)?.name||'Insumo')+'<small>'+num(q.packSize)+' '+e(q.measure)+'</small>',fmt(q.date)+'<small>'+(q.validUntil?'Até '+fmt(q.validUntil):'Sem validade informada')+'</small>',q.qty,money(q.price),money(q.freight),money(StudioDirectory.landed(q)),btn('Editar','supplierQuote:'+q.id,'smallbtn','edit')+archiveButton('supplierQuotes',q.id)]),btn('Nova cotação','supplierQuote','primary','plus')+btn('Exportar','export:supplierQuotes','','download')));
 }
 if(tab==='compare'){
  const selected=activeRows('stock').find(p=>p.id===quoteProduct)||activeRows('stock')[0];
  if(!selected)return h+panel('Comparar cotações','Cadastre um insumo antes de comparar fornecedores.',empty('Nenhum insumo cadastrado.'));
  const picker='<label class="field"><span>Insumo</span><select id="quoteProduct">'+activeRows('stock').map(p=>'<option value="'+e(p.id)+'" '+(p.id===selected.id?'selected':'')+'>'+e(p.name)+'</option>').join('')+'</select></label>';
  const rows=StudioDirectory.comparison(state,selected.id,today);
  return h+panel('Comparar cotações','Mesma unidade e conteúdo da embalagem. Cotação mais recente e vigente de cada fornecedor; frete rateado pela quantidade.',picker+
    '<p class="muted">'+num(selected.pack)+' '+e(selected.measure)+' por embalagem. Preços dependem das quantidades e condições cotadas; confirme antes de comprar.</p>'+
    table(['Fornecedor','Qtde cotada','Preço + frete por emb.','Custo total cotado','Data',''],rows.map((q,i)=>[e(supplierName(q.supplier))+(i===0?' <span class="status green">Menor custo cotado</span>':''),q.qty,money(StudioDirectory.perPack(q)),money(StudioDirectory.landed(q)),fmt(q.date),btn('Preferir fornecedor','preferSupplier:'+q.id,'smallbtn')+supplierWhatsApp(state.suppliers.find(f=>f.id===q.supplier),'Olá! Gostaria de confirmar a cotação de '+selected.name+'.')]),btn('Nova cotação','supplierQuote','','plus'),false));
 }
 if(tab==='purchaseHistory'){
  const rows=StudioDirectory.purchases(state).filter(x=>match({supplier:x.supplier?.name||'Não informado',product:x.product?.name,date:x.ledger.date}));
  return h+panel('Compras registradas no estoque','Valores conciliados com os lançamentos pagos. Compras antigas sem fornecedor ou quantidade de embalagens não são atribuídas retroativamente.',
  table(['Data','Fornecedor','Insumo','Quantidade','Valor pago','Custo por embalagem'],rows.map(x=>[fmt(x.ledger.date),e(x.supplier?.name||'Não informado'),e(x.product?.name||'Insumo'),x.movement.packageCount?x.movement.packageCount+' emb. de '+num(x.movement.packSize)+' '+e(x.movement.measure||''):num(x.movement.qty)+' un. de consumo',money(x.ledger.amount),x.movement.packageCount?money(x.ledger.amount/x.movement.packageCount):'—']),btn('Registrar compra','purchase','primary','plus')));
 }
 const cats='<label class="field"><span>Categoria</span><select id="supplierCategory"><option value="">Todas</option>'+StudioDirectory.categories.map(c=>'<option '+(c===supplierCategory?'selected':'')+'>'+e(c)+'</option>').join('')+'</select></label>';
 const filtered=activeRows('suppliers').filter(f=>match(f)&&(!supplierCategory||f.cat===supplierCategory));
 return h+'<div class="grid kpis">'+kpi('Contatos ativos',state.suppliers.filter(StudioDirectory.active).length,'Fornecedores e prestadores','truck')+kpi('Cotações registradas',activeRows('supplierQuotes').length,'Condições informadas no painel','list')+kpi('Compras vinculadas',StudioDirectory.purchases(state).filter(x=>x.supplier).length,'Com fornecedor identificado','cash')+kpi('Insumos a repor',state.stock.filter(stockAlert).length,'Consulte lista de compras','box')+'</div>'+table(['Empresa / contato','Categoria','Cidade / contato','Condições','Situação',''],filtered.map(f=>['<strong>'+e(f.name)+'</strong><small>'+e(f.contact||'')+'</small>',e(f.cat||'—'),e(f.city||'—')+'<small>'+e(PintartPhone.displayPhone(f.phone)||f.email||'Não informado')+'</small>',e(f.terms||f.notes||'—'),status(StudioDirectory.active(f)?'Ativo':'Inativo'),btn('Editar','supplier:'+f.id,'smallbtn','edit')+archiveButton('suppliers',f.id)+supplierWhatsApp(f)]),cats, true);
}
function supplierQuoteForm(qid=''){if(qid&&archiveRows('supplierQuotes').some(x=>x.id===qid&&isArchived(x)))return notify('Restaure este cadastro antes de editar.');
 const q=state.supplierQuotes.find(x=>x.id===qid)||{id:id(),supplier:'',product:state.stock.find(p=>p.id===quoteProduct)?.id||'',date:today,validUntil:'',qty:1,price:'',freight:0,note:''};
 const suppliers=state.suppliers.filter(StudioDirectory.active);
 if(!suppliers.length||!activeRows('stock').length){notify('Cadastre fornecedor ativo e insumo antes de cotar.');return}
 form('Cotação de insumo',select('supplier','Fornecedor ativo',[['','Selecione'],...suppliers.map(f=>[f.id,f.name])],q.supplier,true)+select('product','Insumo / embalagem',[['','Selecione'],...activeRows('stock').map(p=>[p.id,p.name+' · '+num(p.pack)+' '+p.measure])],q.product,true)+field('date','Data da cotação',q.date,'date','required max="'+today+'"')+field('validUntil','Validade da cotação (opcional)',q.validUntil,'date')+field('qty','Quantidade cotada (emb.)',q.qty,'number','min="1" max="100000" step="1" required')+field('price','Preço por embalagem (R$)',q.price,'number','min="0" step=".01" required')+field('freight','Frete total (R$)',q.freight,'number','min="0" step=".01" required')+area('note','Condições / referência',q.note)+'<div class="callout info full">Use a mesma embalagem do cadastro do insumo. Uma cotação por fornecedor, insumo e data; a cotação não movimenta estoque nem financeiro.</div>',v=>{
  const next=StudioDirectory.quote(state,v,q.id,today);
  if(qid&&(q.packSize!==next.packSize||q.measure!==next.measure)&&q.product===next.product)throw Error('A unidade original da cotação mudou. Cadastre outra cotação.');
  saveItem(state.supplierQuotes,next);
 });
}
function preferSupplier(qid){
 const q=state.supplierQuotes.find(x=>x.id===qid);if(!q)return;
 const p=state.stock.find(x=>x.id===q.product),s=state.suppliers.find(x=>x.id===q.supplier&&StudioDirectory.active(x));
 if(!p||!s||!StudioDirectory.comparison(state,p.id,today).some(x=>x.id===qid)){notify('Cotação não está vigente para este insumo.');return}
 dialog('Definir fornecedor preferencial','<p>Usar <strong>'+e(s.name)+'</strong> como referência de reposição para '+e(p.name)+'? Isso não cria pedido nem altera o custo de estoque.</p>',()=>saveItem(state.stock,{...p,supplier:s.id}),'Confirmar');
}

const fiscalValue=v=>v===null||v===undefined?'Não informado':money(v);
const fiscalHref=(url,label)=>'<a class="btn" target="_blank" rel="noopener noreferrer" href="'+url+'">'+e(label)+' '+icon('external')+'</a>';
let receiptRows=null,receiptTotal=0,receiptOffset=0,receiptLoading=false,receiptError='',receiptCurrent=null,receiptEpoch=0;let receiptPrepared=null;
function clearReceipts(){receiptRows=null;receiptTotal=0;receiptOffset=0;receiptError='';receiptCurrent=null;receiptPrepared=null;receiptEpoch++;receiptLoading=false}
function taxReceipts(){
 const rows=(receiptRows||[]).map(r=>[e(StudioReceipts.number(r)),e(r.client_name),e(r.service_name),StudioReceipts.date(r.payment_date),money(r.amount),r.voided_at?'<span class="pill">Cancelado</span>':'<span class="pill green">Emitido</span>',btn('Abrir','receiptView:'+r.id,'smallbtn','external')]);
 const controls=btn('Novo recibo','receiptNew','primary','plus')+btn('Atualizar','receiptRefresh','','refresh');
 const nav=receiptTotal>100?'<div class="actions receipt-pagination">'+(receiptOffset>0?btn('Anterior','receiptPrev'):'')+'<span>'+Math.min(receiptOffset+1,receiptTotal)+'–'+Math.min(receiptOffset+100,receiptTotal)+' de '+receiptTotal+'</span>'+(receiptOffset+100<receiptTotal?btn('Próxima','receiptNext'):'')+'</div>':'';
 return panel('Recibos de pagamento','Selecione uma cliente e um procedimento; emita um comprovante após confirmar o recebimento.',
 '<div class="callout info">O recibo não substitui a nota fiscal e não cria um novo lançamento financeiro. O PDF é privado. Envie o anexo por e-mail pelo painel ou compartilhe pelo WhatsApp.</div>'+
 (receiptLoading?empty('Consultando recibos…'):receiptError?'<p class="modal-error">'+e(receiptError)+'</p>':receiptRows===null?empty('Atualize para consultar os recibos.'):table(['Recibo','Cliente','Procedimento','Pagamento','Valor','Situação',''],rows,'',false)+nav),controls);
}
async function loadReceipts(offset=0){
 if(receiptLoading||!state||page!=='tax'||tab!=='taxReceipts')return;
 const epoch=receiptEpoch,year=taxYear;
 receiptRows=null;receiptError='';receiptLoading=true;receiptOffset=Math.max(0,offset);render();
 try{const q=await StudioCloud.receipts('list',{year:Number(year),offset:receiptOffset});if(receiptEpoch!==epoch)return;if(!Array.isArray(q?.rows)||!Number.isSafeInteger(q.total))throw Error('Resposta de recibos inválida.');receiptRows=q.rows;receiptTotal=q.total;}
 catch(err){if(receiptEpoch===epoch)receiptError=err.message}
 finally{if(receiptEpoch===epoch){receiptLoading=false;if(state&&page==='tax'&&tab==='taxReceipts'){if(taxYear!==year)loadReceipts(0);else render()}}}
}
function receiptErrorAt(err){const el=document.getElementById('modalError');if(el)el.textContent=err.message||'Não foi possível concluir.';else notify(err.message)}
function receiptBusy(v){document.querySelectorAll('#modalForm button, #modalForm input, #modalForm select, #modalForm textarea').forEach(el=>{if(v){el.dataset.receiptWasDisabled=el.disabled?'1':'0';el.disabled=true}else if(el.dataset.receiptWasDisabled!==undefined){el.disabled=el.dataset.receiptWasDisabled==='1';delete el.dataset.receiptWasDisabled}})}
function receiptAppointmentDetail(a){
 const lines=Array.isArray(a?.addons)?a.addons:[];
 return lines.length?'Serviços secundários do atendimento: '+lines.map(x=>x.name+' × '+x.qty+' ('+money(x.unitPrice*x.qty)+')').join('; ')+'.':'';
}
function receiptNew(){
 if(!activeRows('clients').length||!activeRows('services').length)return notify('Cadastre ao menos uma cliente e um serviço.');
 const rid=crypto.randomUUID(),s=state.settings;
 const customers=[['','Selecione uma cliente'],...activeRows('clients').slice().sort((a,b)=>a.name.localeCompare(b.name,'pt-BR')).map(c=>[c.id,c.name])];
 const procedures=[['','Selecione um procedimento'],...activeRows('services').slice().sort((a,b)=>a.name.localeCompare(b.name,'pt-BR')).map(c=>[c.id,c.name+(c.active?'':' (inativo)')])];
 form('Emitir recibo de pagamento',
 select('clientId','Cliente',customers,'',true)+select('serviceId','Procedimento',procedures,'',true)+select('appointmentId','Atendimento concluído (opcional)',[['','Recibo avulso']],'',true)+'<div class="field full small muted" id="receipt-addon-detail" aria-live="polite"></div>'+
 field('serviceDate','Data do procedimento',today,'date','min="1900-01-01" max="'+today+'"')+
 field('paymentDate','Data do pagamento',today,'date','required min="1900-01-01" max="'+today+'"')+
 field('amount','Valor efetivamente recebido (R$)','','number','required min=".01" max="1000000000" step=".01"')+
 select('paymentMethod','Forma de pagamento',[['','Selecione'],...StudioReceipts.methods],'')+
 field('issuerName','Nome do emitente',s.studio,'text','required maxlength="120"',true)+
 field('issuerProfessional','Responsável',s.professional,'text','maxlength="120"')+field('issuerDocument','CPF/CNPJ do emitente (opcional)','','text','maxlength="60"')+
 area('note','Informações adicionais para a cliente','')+check('confirmed','Confirmo que recebi o valor informado e conferi os dados.'),async v=>{
  if(!v.clientId||!v.serviceId||!v.paymentMethod||!v.confirmed)return receiptErrorAt(Error('Selecione a cliente, o procedimento, a forma de pagamento e confirme o recebimento.'));
  const appointment=v.appointmentId?state.appointments.find(a=>a.id===v.appointmentId&&a.client===v.clientId&&a.service===v.serviceId&&a.status==='Concluído'):null;
  if(v.appointmentId&&!appointment)return receiptErrorAt(Error('Atendimento não encontrado. Selecione novamente.'));
  const note=[receiptAppointmentDetail(appointment),String(v.note||'').trim()].filter(Boolean).join('\n');
  if(note.length>600)return receiptErrorAt(Error('A discriminação e as informações adicionais juntas devem ter até 600 caracteres. Reduza a observação.'));
  if(!window.confirm('Emitir o recibo com o valor de '+money(v.amount)+'? O documento será registrado no histórico.'))return;
  const epoch=receiptEpoch;receiptBusy(true);
  try{const q=await StudioCloud.receipts('issue',{id:rid,client_id:v.clientId,service_id:v.serviceId,appointment_id:v.appointmentId,service_date:v.serviceDate,payment_date:v.paymentDate,amount:v.amount,payment_method:v.paymentMethod,issuer_name:v.issuerName,issuer_professional:v.issuerProfessional,issuer_document:v.issuerDocument,note,confirmed:!!v.confirmed});
   if(receiptEpoch!==epoch||!state)return;
   taxYear=q.receipt.payment_date.slice(0,4);receiptShow(q);notify('Recibo registrado.');await loadReceipts(0);
  }catch(err){if(receiptEpoch===epoch){receiptBusy(false);receiptErrorAt(err)}}
 },'Emitir recibo');
 const f=document.getElementById('modalForm');const by=n=>f.elements.namedItem(n);
 by('note').maxLength=600;by('clientId').required=true;by('serviceId').required=true;by('paymentMethod').required=true;by('confirmed').required=true;
 function refreshAppointments(){
   const c=by('clientId').value,sid=by('serviceId').value;
   const a=state.appointments.filter(x=>x.client===c&&x.service===sid&&x.status==='Concluído').sort((a,b)=>b.date.localeCompare(a.date));
   by('appointmentId').innerHTML='<option value="">Recibo avulso</option>'+a.map(x=>'<option value="'+e(x.id)+'">'+e(fmt(x.date)+' · '+money(StudioRules.netPrice(x)))+'</option>').join('');
   by('serviceDate').readOnly=false;document.getElementById('receipt-addon-detail').textContent='';
   if(sid){by('amount').value=Number(StudioRules.effectivePrice(state,service(sid),today)).toFixed(2)}
 }
 by('clientId').addEventListener('change',refreshAppointments);by('serviceId').addEventListener('change',refreshAppointments);
 by('appointmentId').addEventListener('change',()=>{const a=state.appointments.find(x=>x.id===by('appointmentId').value);by('serviceDate').readOnly=!!a;document.getElementById('receipt-addon-detail').textContent=receiptAppointmentDetail(a);if(a){by('serviceDate').value=a.date;by('paymentDate').value=a.completedAt||a.date;by('amount').value=Number(StudioRules.netPrice(a)).toFixed(2);by('paymentMethod').value=a.paymentMethod||''}});
}
async function receiptOpen(rid){const epoch=receiptEpoch;try{const q=await StudioCloud.receipts('get',{id:rid});if(receiptEpoch===epoch&&state)receiptShow(q)}catch(err){notify(err.message)}}
function receiptShow(q){
 const r=q.receipt,c=StudioReceipts.contact(q.contact);receiptCurrent=q;receiptPrepared=null;receiptPdfFile(r).then(f=>{if(receiptCurrent===q){receiptPrepared=f;const button=document.getElementById('receipt-share-file');if(button)button.disabled=false}}).catch(()=>{});
 const fields=[['Cliente',r.client_name],['Procedimento',r.service_name],['Data do procedimento',StudioReceipts.date(r.service_date)],['Data do pagamento',StudioReceipts.date(r.payment_date)],['Forma de pagamento',r.payment_method],['Emitente',r.issuer_name],['Responsável',r.issuer_professional],['CPF/CNPJ (emitente)',PintartPhone.displayDocument(r.issuer_document)],['Informações adicionais',r.note]];
 dialog('Recibo '+StudioReceipts.number(r),'<div class="receipt-document"><img src="./logo-pintart.webp" alt="Pintart Esmalteria"><p class="muted small">RECIBO DE PAGAMENTO</p><strong class="receipt-amount">'+money(r.amount)+'</strong>'+
 (r.voided_at?'<div class="callout">CANCELADO · '+e(r.void_reason)+'</div>':'')+
 fields.filter(x=>x[1]).map(([l,v])=>'<div class="listrow"><span>'+e(l)+'</span><strong>'+e(v)+'</strong></div>').join('')+
 '<p class="small muted">Este recibo não substitui a nota fiscal.</p></div><div class="actions receipt-actions">'+btn('Baixar PDF','receiptPdf','primary','download')+
 (!r.voided_at?((c.consent&&c.email?btn('Enviar PDF por e-mail','receiptEmailPdf','','message'):'')+
 (c.consent&&c.phone?'<button class="btn primary" id="receipt-share-file" type="button" data-act="receiptWhatsPdf" disabled>'+icon('message')+' Enviar PDF pelo WhatsApp</button>'+btn('Enviar link protegido','receiptWhatsLink','','message'):'')+
 btn('Cancelar recibo','receiptVoid:'+r.id,'danger')):'')+'</div>'+
 (!r.voided_at?'<p class="small muted">'+(c.consent&&c.phone?'Destinatário: '+e(PintartPhone.displayPhone(c.phone))+'. No compartilhamento de arquivo, selecione WhatsApp e confira a conversa. Se seu dispositivo não compartilhar arquivos, envie um link protegido, válido por 7 dias, sem baixar o PDF.':c.consent?'Cadastre o WhatsApp da cliente para enviar o PDF.':'Confirme a autorização de contato no cadastro antes de compartilhar.')+'</p><div id="receipt-link-actions"></div>':'')+'<div id="receipt-email-history"><p class="small muted">Consulte o histórico de envios por e-mail.</p></div><div class="actions">'+btn('Atualizar envios','receiptEmailHistory','smallbtn','refresh')+'</div>',null);
 receiptEmailHistory();
}
async function receiptPdfFile(r){
 const res=await fetch('./logo-pintart-pdf.jpg');if(!res.ok)throw Error('Não foi possível carregar a logo oficial. Tente novamente.');
 const bytes=StudioReceipts.buildPdf(r,new Uint8Array(await res.arrayBuffer()));return new File([bytes],'recibo-'+StudioReceipts.number(r)+'.pdf',{type:'application/pdf'});
}
async function receiptDownload(){
 const q=receiptCurrent;if(!q)return;
 try{const f=receiptPrepared||await receiptPdfFile(q.receipt);if(!state||receiptCurrent!==q)return;
  const u=URL.createObjectURL(f),a=document.createElement('a');a.href=u;a.download=f.name;document.body.appendChild(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(u),10000);
 }catch(err){receiptErrorAt(err)}
}
async function receiptSharePdf(){
 const q=receiptCurrent;if(!q)return;
 try{
   const c=StudioReceipts.contact(q.contact);
   if(q.receipt.voided_at||!c.consent||!c.phone)throw Error('Confira o contato e a autorização da cliente.');
   const f=receiptPrepared;if(!f)throw Error('Aguarde a preparação do PDF.');
   if(!navigator.share||!navigator.canShare?.({files:[f]}))throw Error('Este navegador não compartilha arquivos. Use Enviar link protegido, sem baixar o PDF.');
   // Called directly from the button to preserve the browser's transient activation.
   await navigator.share({files:[f],title:'Recibo '+StudioReceipts.number(q.receipt),text:'Olá! Segue o recibo da Pintart Esmalteria.'});
 }catch(err){if(err.name!=='AbortError')receiptErrorAt(err)}
}
async function receiptShareLink(){
 const q=receiptCurrent;if(!q||masterBusy)return;
 const c=StudioReceipts.contact(q.contact);
 if(q.receipt.voided_at||!c.consent||!c.phone)return receiptErrorAt(Error('Confira o contato e a autorização da cliente.'));
 if(!window.confirm('Gerar link protegido para '+q.receipt.client_name+' ('+PintartPhone.displayPhone(c.phone)+')? O link expira em 7 dias e substitui eventual link anterior.'))return;
 masterBusy=true;
 try{
   const result=await StudioCloud.receiptShare(q.receipt.id);
   if(!state||receiptCurrent!==q)return;
   const link=new URL('./cliente.html',location.href);link.hash='recibo='+result.key;
   const text='Olá! Seu recibo '+StudioReceipts.number(q.receipt)+' da Pintart Esmalteria está disponível neste link. Entre com seu telefone e data de nascimento para acessar o PDF. Link válido por 7 dias: '+link.href;
   const target=document.getElementById('receipt-link-actions');
   if(target)target.innerHTML='<div class="callout info">Link gerado. Somente a cliente identificada no portal pode abrir o recibo.</div><div class="actions"><a class="btn primary" target="_blank" rel="noopener noreferrer" href="'+e('https://wa.me/'+String(c.phone).replace(/\D/g,'')+'?text='+encodeURIComponent(text))+'">Abrir WhatsApp de '+e(q.receipt.client_name)+'</a></div>';
 }catch(err){receiptErrorAt(err)}finally{masterBusy=false}
}
function receiptEmailHistoryMarkup(result){
 const target=document.getElementById('receipt-email-history');
 if(!target)return;
 const labels={queued:'Na fila',sending:'Em processamento',accepted:'Aceito pela Brevo',failed:'Não enviado',unknown:'Resultado incerto — confira a caixa de entrada antes de qualquer novo envio',skipped:'Envio não realizado'};
 target.innerHTML='<h3>Histórico de envio por e-mail</h3>'+(!result.rows.length?'<p class="muted small">Nenhum envio solicitado.</p>':result.rows.map(x=>'<div class="listrow"><span>'+e(x.recipient)+'<small>'+e(new Date(x.created_at).toLocaleString('pt-BR'))+'</small></span><strong>'+e(labels[x.status]||'Estado indisponível')+'</strong></div>').join(''))+'<p class="muted small">Aceito pelo provedor não significa recebido na caixa de entrada. Solicitações são processadas em ciclos de até 10 minutos, sujeitas ao limite diário e disponibilidade do serviço.</p>';
}
async function receiptEmailHistory(){
 const q=receiptCurrent;if(!q||masterBusy)return;
 try{const result=await StudioCloud.receiptEmail('history',q.receipt.id);if(state&&receiptCurrent===q)receiptEmailHistoryMarkup(result);}
 catch(err){if(state&&receiptCurrent===q){const el=document.getElementById('receipt-email-history');if(el)el.textContent='Histórico indisponível. Atualize os envios.';}}
}
async function receiptSendEmailPdf(){
 const q=receiptCurrent;if(!q||masterBusy)return;
 const c=StudioReceipts.contact(q.contact);
 if(q.receipt.voided_at||!c.consent||!c.email)return receiptErrorAt(Error('Confira o e-mail e a autorização de contato da cliente.'));
 if(!window.confirm('Enviar o recibo '+StudioReceipts.number(q.receipt)+' em PDF para '+c.email+' ('+q.receipt.client_name+')? Confira o endereço e o conteúdo antes de confirmar.'))return;
 masterBusy=true;receiptBusy(true);
 try{
   const result=await StudioCloud.receiptEmail('queue',q.receipt.id,c.email,true);
   if(!state||receiptCurrent!==q)return;
   receiptEmailHistoryMarkup(result);
   const row=result.rows.find(x=>x.id===result.id);
   notify(row?.status==='queued'?'Solicitação registrada. Aguarde o processamento.':'Já existe uma solicitação para este recibo. Confira o histórico.');
 }catch(err){if(state&&receiptCurrent===q)receiptErrorAt(err)}
 finally{masterBusy=false;if(state&&receiptCurrent===q)receiptBusy(false)}
}
function receiptDraft(channel){
 const q=receiptCurrent;if(!q)return;
 try{const href=StudioReceipts.draft(q.receipt,q.contact,channel),c=StudioReceipts.contact(q.contact),to=channel==='email'?c.email:PintartPhone.displayPhone(c.phone);
  if(!window.confirm('Abrir mensagem para '+to+'? Confira o destinatário antes de enviar.'))return;
  if(channel==='email')window.location.href=href;else window.open(href,'_blank','noopener,noreferrer');
 }catch(err){receiptErrorAt(err)}
}
function receiptVoid(rid){
 form('Cancelar recibo',area('reason','Motivo do cancelamento','')+'<p class="muted small full">O documento permanecerá no histórico como cancelado. Nenhuma movimentação financeira será alterada.</p>',async v=>{
  const epoch=receiptEpoch;receiptBusy(true);
  try{const q=await StudioCloud.receipts('void',{id:rid,reason:v.reason});if(receiptEpoch!==epoch||!state)return;if(salesCurrent){for(const i of salesCurrent.installments)for(const p of i.payments)if(p.receipt_id===rid)p.receipt_id=null;if(page==='finance'&&tab==='courseSales')render();}receiptShow(q);await loadReceipts(receiptOffset);}
  catch(err){if(receiptEpoch===epoch){receiptBusy(false);receiptErrorAt(err)}}
 },'Confirmar cancelamento');
}

function tax(){
 const o=StudioFiscal.overview(state,taxYear,today,StudioRules.monthlyFinance);
 const yearControl='<label class="field"><span>Ano-calendário</span><input id="taxYear" aria-label="Ano-calendário" type="number" min="1900" max="2199" step="1" value="'+e(taxYear)+'"></label>';
 const h=head('Fiscal e tributário','Organize o faturamento, as obrigações e as referências fiscais.',yearControl+btn('Configurar ano','taxParams','primary','settings'))+
 '<div class="callout info">Controle gerencial. Regime e valores devem ser conferidos com a contabilidade. Não calcula nem transmite a apuração oficial. Referências automáticas verificadas para 2026; outros anos exigem parâmetros próprios.</div>'+
 tabbar([['','Visão anual'],['taxCalendar','Calendário fiscal'],['taxSimulation','Simulador'],['taxReceipts','Recibos'],['taxInvoices','Notas fiscais']]);
 if(tab==='taxCalendar')return h+taxCalendar(o.profile);
 if(tab==='taxSimulation')return h+taxSimulation();
 if(tab==='taxInvoices')return h+taxInvoices();
 if(tab==='taxReceipts')return h+taxReceipts();
 const limit=o.limit,percent=o.percent;
 const rows=o.months.map(m=>[fmt(m.key+'-01',{month:'long'}),money(m.cash),money(m.services),m.record?money(m.gross):'—',m.record?e(m.record.source):m.eligible?'Não informado':'Fora do período',m.eligible?btn(m.record?'Editar':'Informar','taxMonth:'+m.key,'','edit'):'—']);
 return h+'<div class="grid kpis">'+kpi('Regime informado',e(o.profile?.regime||'Não configurado'),'Ano '+e(taxYear),'settings')+
 kpi('Receita fiscal informada',fiscalValue(o.gross),o.known+' de '+o.expected+' meses com informação','cash')+
 kpi('Limite anual de referência',fiscalValue(limit),o.profile?.id==='2026'&&o.profile.regime==='MEI'?'MEI 2026 · proporcional ao início':'Parâmetro confirmado manualmente','chart')+
 kpi('Margem até o limite',limit!==null&&o.gross!==null?money(limit-o.gross):'—','Com base somente nos meses informados','wallet')+'</div>'+
 panel('Acompanhamento do limite','Receita bruta informada, incluindo receitas externas quando aplicáveis.',
 '<h3>'+(limit===null?'Limite ainda não configurado':percent===null?'Faturamento fiscal ainda não informado':num(percent)+'% do limite de referência')+'</h3><div class="progress"><i style="width:'+Math.max(0,Math.min(100,percent??0))+'%"></i></div>'+
 '<p class="muted" style="margin-top:14px">'+(percent!==null&&percent>=100?'Limite atingido ou ultrapassado nos valores informados. Revise com a contabilidade.':percent!==null&&percent>=80?'Atenção: valores informados próximos ao limite.':'Acompanhe os valores confirmados.')+'</p>'+
 (!o.complete?'<div class="callout">Cobertura incompleta: não é possível concluir que o faturamento anual está dentro do limite. Informe cada competência, inclusive meses sem receita.</div>':'<p class="small muted">O mês em andamento pode estar parcial. A cobertura não certifica conformidade fiscal.</p>')+
 '<div class="actions">'+fiscalHref('https://www.gov.br/empresas-e-negocios/pt-br/empreendedor','Portal do Empreendedor')+'</div>')+
 panel('Receitas por competência','Caixa recebido e serviços líquidos no painel são referências gerenciais, não receita bruta fiscal.',table(['Competência','Caixa recebido','Serviços líquidos','Receita fiscal','Fonte / conferência',''],rows,'',false));
}
function taxProfileForm(){
 const p=state.fiscalYears.find(x=>x.id===taxYear)||{};
 form('Configuração fiscal · '+taxYear,select('regime','Regime confirmado', [['','Selecione'],...StudioFiscal.regimes],p.regime||'')+
 select('startMonth','Primeiro mês de atividade neste ano', [['','Selecione'],...Array.from({length:12},(_,i)=>[i+1,fmt(StudioFiscal.monthKey(taxYear,i+1)+'-01',{month:'long'})])],p.startMonth||'')+
 field('limit','Limite anual aplicável (R$), se houver',p.limit??'','number','min="0.01" max="1000000000" step=".01"')+
 '<div class="callout info full">Para MEI em 2026, o limite de referência é R$ 6.750 por mês desde a abertura, até R$ 81 mil. Se a empresa já existia antes do ano, selecione janeiro. Mudanças de regime dentro do ano exigem análise contábil separada. Para outros anos/regimes, informe o limite aplicável já confirmado; não reutilizamos os parâmetros antigos.</div>',v=>{
 const n=StudioFiscal.profile(taxYear,v);
 if(state.fiscalMonths.some(x=>x.id.startsWith(taxYear+'-')&&+x.id.slice(5)<n.startMonth))throw Error('Existem competências informadas antes do primeiro mês selecionado.');
 saveItem(state.fiscalYears,n);
 });
}
function taxMonthForm(key){
 const o=StudioFiscal.overview(state,taxYear,today,StudioRules.monthlyFinance),m=o.months.find(x=>x.key===key&&x.eligible);
 if(!m)return;
 if(!o.profile){notify('Primeiro configure o regime e o ano.');return;}
 form('Receita fiscal · '+key,field('gross','Receita bruta fiscal confirmada (R$)',m.gross??'','number','min="0" max="1000000000" step=".01" required')+
 field('source','Fonte / conferência (ex.: relatório mensal)',m.record?.source||'','text','maxlength="300" required',true)+
 '<div class="callout info full">Informe o total fiscal da competência, incluindo valores fora do painel e confirmando o tratamento de descontos, estornos e outras receitas. Zero deve ser informado expressamente.</div>',v=>{
 const gross=StudioFiscal.amount(v.gross,'Receita'),source=v.source.trim();
 if(gross===null||!source||source.length>300)throw Error('Informe o valor e a fonte.');
 saveItem(state.fiscalMonths,{id:key,gross,source,recordedAt:today});
 });
}
function taxCalendar(p){
 const tasks=state.fiscalTasks.filter(x=>x.year===taxYear).sort((a,b)=>a.due.localeCompare(b.due));
 const suggestions=StudioFiscal.suggestions(p).filter(x=>!tasks.some(t=>t.id===x.id));
 return panel('Obrigações cadastradas','Prazos efetivos confirmados por você. O cadastro não transmite declarações nem realiza pagamentos.',
 table(['Obrigação','Competência','Vencimento confirmado','Valor','Situação','Comprovante / observação',''],tasks.map(t=>[e(t.title),e(t.competence),fmt(t.due,{day:'2-digit',month:'2-digit',year:'numeric'}),fiscalValue(t.amount),status(t.status==='Concluído'?'Concluído':t.due<today?'Atrasado':'Pendente'),e([t.receiptRef,t.note,t.completedAt?'Concluído em '+t.completedAt:''].filter(Boolean).join(' · ')),btn('Editar','taxTask:'+t.id,'','edit')]),btn('Nova obrigação','taxTask','primary','plus'),false))+
 panel('Sugestões de calendário','Datas nominais baseadas nas regras verificadas para 2026. Confira dias úteis, prorrogações e a aplicabilidade antes de cadastrar.',
 suggestions.length?table(['Obrigação','Competência','Data nominal',''],suggestions.map(t=>[e(t.title),e(t.competence),fmt(t.due,{day:'2-digit',month:'2-digit',year:'numeric'}),btn('Conferir e cadastrar','taxSuggest:'+t.id,'','plus')]),'',false):empty('Nenhuma sugestão automática para esta configuração. Cadastre as obrigações aplicáveis manualmente.'),fiscalHref('https://www8.receita.fazenda.gov.br/SimplesNacional/','Portal do Simples Nacional'));
}
function taxTaskForm(key,suggest=false){
 const old=key?state.fiscalTasks.find(x=>x.id===key):null;
 const p=state.fiscalYears.find(x=>x.id===taxYear);
 const template=suggest?StudioFiscal.suggestions(p).find(x=>x.id===key):null;
 if(key&&!old&&!template)return;
 const t=old||template||{id:id(),year:taxYear,title:'',competence:taxYear,due:'',status:'Pendente'};
 form('Obrigação fiscal',field('title','Obrigação',t.title,'text','maxlength="120" required',true)+
 field('competence','Competência (AAAA ou AAAA-MM)',t.competence,'text','maxlength="7" required')+
 field('due','Vencimento efetivo (conferido)',t.due,'date','required')+
 field('amount','Valor confirmado (R$)',t.amount??'','number','min="0" max="1000000000" step=".01"')+
 select('status','Situação',['Pendente','Concluído'],t.status||'Pendente')+
 field('completedAt','Data de conclusão',t.completedAt||'','date','max="'+today+'"')+
 field('receiptRef','Referência de comprovante/protocolo',t.receiptRef||'','text','maxlength="200"',true)+
 field('note','Fonte da data / observação',t.note||'','text','maxlength="500" required',true)+
 '<div class="callout info full">Confirme o vencimento no canal oficial antes de salvar. Concluído significa apenas que você registrou a conclusão.</div>',v=>{
 const title=v.title.trim(),note=v.note.trim(),receiptRef=v.receiptRef.trim(),competence=v.competence.trim(),completedAt=v.completedAt||'';
 if(!title||!note||!(competence===taxYear||StudioRules.validMonth(competence)&&competence.slice(0,4)===taxYear)||!StudioRules.isDate(v.due)||!['Pendente','Concluído'].includes(v.status)||v.status==='Concluído'&&(!StudioRules.isDate(completedAt)||completedAt>today)||v.status==='Pendente'&&completedAt)throw Error('Confira competência, vencimento, fonte e data de conclusão.');
 saveItem(state.fiscalTasks,{id:t.id,year:taxYear,title,competence,due:v.due,amount:StudioFiscal.amount(v.amount),status:v.status,completedAt,receiptRef,note});
 });
}
function taxSimulation(){
 const r=StudioFiscal.simulate(taxScenario),pct=n=>n===null?'Não informado':num(n)+'%';
 return panel('Simulação comparativa','Parâmetros manuais; valores não são salvos nem enviados a um órgão fiscal.',
 '<div class="grid kpis">'+kpi('MEI · DAS informado',fiscalValue(r.fixed),'Valor fixo informado','cash')+
 kpi('Simples · cenário A',fiscalValue(r.a.tax),r.a.invalid?'Parâmetros incompatíveis':'Alíquota efetiva: '+pct(r.a.rate),'chart')+
 kpi('Simples · cenário B',fiscalValue(r.b.tax),r.b.invalid?'Parâmetros incompatíveis':'Alíquota efetiva: '+pct(r.b.rate),'chart')+
 kpi('Outro cenário',fiscalValue(r.other),'Base mensal × percentual informado','wallet')+'</div><p><strong>Relação FS12 / RBT12 (Fator R): '+pct(r.factor)+'</strong></p><p class="muted">A fórmula ilustrativa do Simples é (RBT12 × alíquota nominal − parcela a deduzir) ÷ RBT12. Confirme os períodos de referência, enquadramento, anexos, deduções, fator R e regras do ano com a contabilidade. A relação calculada não determina o anexo nem a elegibilidade.</p>',btn('Preencher cenários','taxSim','primary','edit'));
}
function taxSimulationForm(){
 const f=(k,label,max=1000000000)=>field(k,label,taxScenario[k]??'','number','min="0" max="'+max+'" step=".01"');
 form('Parâmetros da simulação · '+taxYear,f('base','Base mensal (R$)')+f('rbt','RBT12 confirmado (R$)')+f('fs','FS12 confirmado (R$)')+f('fixed','DAS mensal MEI confirmado (R$)')+f('rateA','Cenário A · alíquota nominal (%)',100)+f('deductA','Cenário A · dedução (R$)')+f('rateB','Cenário B · alíquota nominal (%)',100)+f('deductB','Cenário B · dedução (R$)')+f('other','Outro cenário · percentual efetivo (%)',100)+'<div class="callout info full">Deixe em branco o que não foi confirmado. Informe os parâmetros adequados ao ano e à atividade. Resultado ilustrativo, sem calcular todos os tributos.</div>',v=>{StudioFiscal.simulate(v);taxScenario=v;close();render()},'Simular');
}
function taxInvoiceAppointment(key){
 return state.appointments.find(x=>x.id===key&&x.status==='Concluído'&&String(x.completedAt||'').slice(0,4)===taxYear);
}
function taxInvoices(){
 const rows=state.appointments.filter(a=>a.status==='Concluído'&&String(a.completedAt||'').slice(0,4)===taxYear).sort((a,b)=>a.completedAt.localeCompare(b.completedAt));
 const fiscalProfile=state.fiscalYears.find(x=>x.id===taxYear),refs=new Map(state.fiscalInvoices.map(r=>[r.id,r]));
 const issued=rows.filter(a=>refs.get(a.id)?.status==='Emitida externamente').length,notApplicable=rows.filter(a=>refs.get(a.id)?.status==='Não aplicável (validado)').length;
 return panel('NFS-e · Blumenau (SC) · Emissor Nacional','Emissão oficial assistida, sem mensalidade de integração.', '<div class="listrow"><span>Regime fiscal informado para '+e(taxYear)+'</span><strong>'+e(fiscalProfile?.regime||'Não configurado')+'</strong></div><div class="callout info"><strong>Como emitir</strong><p>1. Confira os dados do atendimento. 2. Acesse o Emissor Nacional com gov.br (prata/ouro) e selecione o CNPJ da empresa, ou use seu acesso já habilitado. 3. Confira os parâmetros fiscais, emita e baixe o XML oficial. 4. Importe o XML no atendimento para vincular a nota.</p><p>A transmissão automática por API exige certificado digital válido e homologação e não está habilitada. Esta integração não transmite notas à Receita nem solicita senha ou certificado.</p></div><div class="actions">'+fiscalHref('https://www.nfse.gov.br/EmissorNacional','Abrir emissor oficial')+fiscalHref('https://www.nfse.gov.br/consultapublica/','Consultar nota emitida')+fiscalHref('https://www.producaorestrita.nfse.gov.br/EmissorNacional/Login','Ambiente de testes (sem validade fiscal)')+fiscalHref('https://www.gov.br/nfse/pt-br/biblioteca/documentacao-tecnica/documentacao-atual','Documentação oficial')+fiscalHref('https://nfse.blumenau.sc.gov.br/','Orientação de Blumenau')+(!fiscalProfile?btn('Configurar regime','taxParams','smallbtn','settings'):'')+'</div>')+
 '<div class="grid kpis">'+kpi('A conferir',String(rows.length-issued-notApplicable),'Atendimentos concluídos','list')+kpi('Emitidas externamente',String(issued),'Referência registrada','check')+kpi('Não aplicáveis',String(notApplicable),'Validação manual','settings')+'</div>'+
 panel('Controle de notas fiscais','Vincule uma nota ao atendimento concluído. Os valores do painel permanecem gerenciais.',table(['Data','Cliente','Serviço','Valor líquido do painel','Controle fiscal','Referência',''],rows.map(a=>{
 const r=refs.get(a.id);
 return [fmt(a.completedAt),e(client(a.client).name),e(service(a.service).name),money(StudioRules.netPrice(a)),status(r?.status||'A conferir'),e(r?.reference||r?.note||'—'),'<div class="actions">'+btn('Conferir dados','taxInvoicePrepare:'+a.id,'smallbtn','list')+(r?.status==='Emitida externamente'?'':btn('Importar XML','taxInvoiceImport:'+a.id,'smallbtn','upload'))+btn('Registrar','taxInvoice:'+a.id,'smallbtn','edit')+'</div>'];
 }),fiscalHref('https://www.gov.br/nfse/pt-br','Portal nacional NFS-e'),false)+'<p class="small muted">A importação não altera atendimento, receita fiscal ou financeiro. Não valida a assinatura do XML, a situação atual da nota nem a obrigação de emitir. Guarde os documentos oficiais com a contabilidade. Este controle vincula uma nota por atendimento.</p>');
}
function taxInvoicePrepare(key){
 const a=taxInvoiceAppointment(key);if(!a)return;
 const c=client(a.client),r=state.fiscalInvoices.find(x=>x.id===key);
 const summary=['Cliente: '+c.name,'Procedimento: '+service(a.service).name,'Data de conclusão: '+fmt(a.completedAt,{day:'2-digit',month:'2-digit',year:'numeric'}),'Valor líquido gerencial: '+money(StudioRules.netPrice(a))];
 if(Array.isArray(a.addons)&&a.addons.length)summary.push('Adicionais: '+a.addons.map(x=>String(x.name||'Adicional')+' × '+String(x.qty||1)).join('; '));
 dialog('Conferir dados para emissão', '<div class="callout info">Este resumo não é uma DPS nem uma nota fiscal. Confira a competência, valor fiscal, código do serviço, incidência e município no emissor oficial com a contabilidade.</div>'+
 [['Cliente',c.name],['Procedimento',service(a.service).name],['Data de conclusão',fmt(a.completedAt,{day:'2-digit',month:'2-digit',year:'numeric'})],['Valor líquido no painel',money(StudioRules.netPrice(a))],['Controle da nota',r?.status||'A conferir'],['Referência registrada',r?.reference||'—']].map(([label,value])=>'<div class="listrow"><span>'+e(label)+'</span><strong>'+e(value)+'</strong></div>').join('')+
 (r?.status==='Emitida externamente'?'<div class="callout warning">Já existe referência de emissão. Confira a nota antes de emitir outra.</div>':'')+
 '<div class="field"><label for="tax-prepared-text">Resumo para preenchimento manual</label><textarea id="tax-prepared-text" rows="6" readonly>'+e(summary.join('\n'))+'</textarea><p class="small muted">O valor gerencial não determina a base fiscal. Nenhum CPF é incluído no resumo; copie apenas se necessário.</p></div>'+
 '<div class="actions">'+btn('Copiar resumo','taxInvoiceCopy','smallbtn','copy')+fiscalHref('https://www.nfse.gov.br/EmissorNacional','Abrir emissor oficial')+(r?.status==='Emitida externamente'?'':btn('Importar XML emitido','taxInvoiceImport:'+a.id,'smallbtn','upload'))+btn('Registrar resultado externo','taxInvoice:'+a.id,'smallbtn','edit')+'</div>',null);
}
async function taxInvoiceCopy(){
 const el=document.getElementById('tax-prepared-text');if(!el)return;
 try{await navigator.clipboard.writeText(el.value);notify('Resumo copiado. Confira os dados antes de emitir.')}catch{el.focus();el.select();notify('Resumo selecionado. Use copiar no navegador.')}
}
function taxInvoiceImport(key){
 const a=taxInvoiceAppointment(key);if(!a)return;
 const existing=state.fiscalInvoices.find(x=>x.id===key);
 if(existing?.status==='Emitida externamente'){notify('Já existe uma referência. Confira a nota antes de registrar outra.');return}
 const epoch=workspaceEpoch,frm=()=>document.getElementById('modalForm');
 dialog('Importar XML oficial', '<p>Selecione o XML baixado do Emissor Nacional referente a este atendimento. O arquivo é lido apenas neste navegador e não será armazenado ou enviado. Somente a chave, uma referência resumida e a confirmação serão salvas.</p><div class="listrow"><span>Atendimento</span><strong>'+e(client(a.client).name)+' · '+e(service(a.service).name)+' · '+e(fmt(a.completedAt))+'</strong></div><div class="field"><label for="nfse-file">Arquivo XML (até 2 MB)</label><input id="nfse-file" name="invoiceFile" type="file" accept=".xml,application/xml,text/xml" required></div><p class="small muted">Somente NFS-e nacional de produção; não selecione DPS, PDF, evento ou XML de teste.</p>',async v=>{
 const file=v.invoiceFile,activeForm=frm();
 if(!file||typeof file.text!=='function'||!file.size||file.size>StudioFiscal.maxXmlBytes||!/\.xml$/i.test(file.name))throw Error('Escolha um arquivo XML com até 2 MB.');
 const invoice=StudioFiscal.parseInvoiceXml(await file.text());
 if(epoch!==workspaceEpoch||!StudioCloud.hasSession()||StudioCloud.isBlocked()||frm()!==activeForm||!taxInvoiceAppointment(key))return;
 StudioFiscal.invoiceImportRecord(state.fiscalInvoices,key,invoice,today);
 taxInvoiceReview(key,invoice);
 },'Conferir XML');
}
function taxInvoiceReview(key,invoice){
 const a=taxInvoiceAppointment(key);if(!a)return;
 const c=client(a.client),cpf=String(c.cpf||'').replace(/\D/g,''),different=cpf.length===11&&invoice.customerId.length===11&&invoice.customerId!==cpf;
 if(different)throw Error('O CPF do tomador no XML não corresponde ao cadastro da cliente. Confira a nota.');
 const dateDiff=invoice.competence!==a.completedAt,amountDiff=Math.round(invoice.gross*100)!==Math.round(StudioRules.netPrice(a)*100);
 const items=[['Atendimento',c.name+' · '+service(a.service).name],['Data do atendimento concluído',a.completedAt],['Valor líquido gerencial',money(StudioRules.netPrice(a))],['Número da NFS-e',invoice.number],['Competência no XML',invoice.competence],['Valor do serviço no XML',money(invoice.gross)],['Prestador no XML',(invoice.issuerName||'')+' · CNPJ '+PintartPhone.displayDocument(invoice.issuerId)],['Tomador no XML',(invoice.customerName||'Não informado')+(invoice.customerId?' · documento final '+invoice.customerId.slice(-4):'')]];
 dialog('Conferir e vincular NFS-e', '<div class="callout info">Leitura local dos campos do XML. Consulte a nota no emissor oficial para confirmar autenticidade, situação e correspondência com a empresa e o atendimento.</div>'+items.map(([label,value])=>'<div class="listrow"><span>'+e(label)+'</span><strong>'+e(value)+'</strong></div>').join('')+
 '<div class="field"><label for="nfse-key">Chave de acesso</label><textarea id="nfse-key" readonly rows="2">'+e(invoice.key)+'</textarea></div>'+
 (dateDiff||amountDiff?'<div class="callout warning">A competência ou o valor do XML difere da referência gerencial. A diferença pode ser legítima, mas confira com a contabilidade antes de vincular.</div>':'')+
 '<div class="actions">'+fiscalHref('https://www.nfse.gov.br/consultapublica/','Consultar no portal oficial')+'</div><label class="checkbox field full" style="display:flex;flex-direction:row"><input type="checkbox" name="confirmed" value="yes" required>Confirmei no emissor oficial que a nota está válida, pertence à Pintart e corresponde a este atendimento, inclusive eventuais diferenças.</label>',v=>{
 if(v.confirmed!=='yes')throw Error('Confirme a conferência no portal oficial.');
 const current=taxInvoiceAppointment(key);
 if(!current||current.client!==a.client||current.service!==a.service||current.completedAt!==a.completedAt||StudioRules.netPrice(current)!==StudioRules.netPrice(a))throw Error('O atendimento foi alterado. Confira o XML novamente.');
 saveItem(state.fiscalInvoices,StudioFiscal.invoiceImportRecord(state.fiscalInvoices,key,invoice,today));
 },'Vincular nota');
}
function taxInvoiceForm(key){
 const a=taxInvoiceAppointment(key);if(!a)return;
 const r=state.fiscalInvoices.find(x=>x.id===key)||{};
 form('Controle fiscal do atendimento',select('status','Situação',['A conferir','Emitida externamente','Não aplicável (validado)'],r.status||'A conferir',true)+field('reference','Número / chave / referência externa',r.reference||'','text','maxlength="200"',true)+field('note','Observação / fonte',r.note||'','text','maxlength="500"',true)+'<p class="small muted full">Prefira a chave oficial de 50 dígitos. Em caso de cancelamento ou substituição, confira no emissor oficial e descreva a alteração; este registro não cancela nem substitui notas.</p>',v=>{
 const reference=v.reference.trim(),note=v.note.trim();
 if(!['A conferir','Emitida externamente','Não aplicável (validado)'].includes(v.status)||v.status==='Emitida externamente'&&!reference||v.status==='Não aplicável (validado)'&&!note)throw Error('Registre a referência da nota ou a fonte da não aplicabilidade.');
 StudioFiscal.assertUniqueInvoice(state.fiscalInvoices,key,reference);
 saveItem(state.fiscalInvoices,{id:key,status:v.status,reference,note,recordedAt:today});
 });
}
function inspirationLinks(item){return Array.isArray(item.inspirationLinks)?item.inspirationLinks:item.serviceId?[{serviceId:item.serviceId,addons:item.inspirationAddons||[]}]:[];}
function inspirationCardSummary(item){
 return inspirationLinks(item).map(link=>{try{const q=StudioRules.inspirationQuote(state,link.serviceId,today,link.addons||[]);return '<p><strong>'+e(service(link.serviceId).name)+' · '+money(q.price)+' · '+e(q.duration)+' min</strong></p>'+(q.addons.length?'<p class="small muted">'+q.addons.map(a=>e(a.qty+' × '+a.name)).join(' · ')+'</p>':'');}catch{return '<p class="small warning">Combinação indisponível. Revise o vínculo.</p>'}}).join('');
}
function mediaCards(type,collection=activeRows(type)){return collection.length?'<div class="grid three">'+collection.map(it=>'<div class="card itemcard">'+(it.image&&/^https?:\/\//i.test(it.image)?'<img class="photo" src="'+e(it.image)+'" alt="'+e(it.name)+'" loading="lazy">':'<div class="tile-icon">'+icon(type==='gallery'?'image':type==='products'?'bag':'course')+'</div>')+'<h3>'+e(it.name)+'</h3><p>'+e(it.cat||'')+'</p><p>'+e(it.desc||'')+'</p>'+(type==='gallery'?inspirationCardSummary(it):'')+'<div class="actions">'+status(it.active?'Ativo':'Rascunho')+btn('Editar',type+':'+it.id,'smallbtn','edit')+archiveButton(type,it.id)+'</div></div>').join('')+'</div>':panel(type==='gallery'?'Seu portfólio':type==='products'?'Catálogo de recomendações':'Seus cursos','Nenhum conteúdo publicado.',empty('Cadastre o primeiro item para começar.')+btn('Adicionar',type,'primary','plus'))}
function servicePhotoAdmin(){
 const photos=activeRows('gallery').filter(x=>x.serviceId&&x.galleryRole!=='inspiration');
 return panel('Fotos dos serviços','As fotos vinculadas ficam em Serviços e Agenda no portal da cliente. Abra a categoria ou Todos para anexar outras fotos ao procedimento.', '<div class="actions">'+'<button type="button" class="btn smallbtn" data-tab="">Voltar às categorias</button>'+archiveListButton('gallery')+'</div>')+(photos.length?mediaCards('gallery',photos):panel('Fotos vinculadas','Anexe fotos editando o serviço na lista de serviços.',empty('Nenhuma foto vinculada aos serviços.')));
}
function gallery(){return head('Álbum de inspirações','Organize fotos do seu trabalho e referências externas.',btn('Fotos das clientes','workspaceInspiration','','image')+btn('Categorias','mediaCats:gallery','','settings')+archiveListButton('gallery')+btn('Adicionar inspiração','gallery','primary','plus')) +mediaCards('gallery',activeRows('gallery').filter(x=>!x.serviceId||x.galleryRole==='inspiration'))}
let productMetrics=null,productPeriod={from:day(-29),to:today};
function store(){return head('Vitrine e métricas','Produtos recomendados, links de compra e acompanhamento real de cliques.',btn('Categorias','mediaCats:products','','settings')+archiveListButton('products')+btn('Novo produto','products','primary','plus'))+tabbar([['','Produtos'],['analytics','Métricas']])+(tab==='analytics'?productMetricsMarkup():mediaCards('products'))}
function productMetricsMarkup(){
 const r=productMetrics;if(!r)return panel('Métricas reais','Visualizações e cliques únicos por cliente, produto e dia.',empty('Consulte um período para carregar os eventos.'),btn('Consultar período','productMetrics','primary','calendar'));
 const v=r.products.reduce((n,x)=>n+Number(x.views),0),c=r.products.reduce((n,x)=>n+Number(x.clicks),0),ctr=(a,b)=>a?num(100*b/a)+'%':'—';
 return panel('Métricas · '+fmt(r.from)+' a '+fmt(r.to),'Deduplicadas por cliente autenticada, produto e dia. Cliques não equivalem a vendas.', '<div class="grid kpis">'+kpi('Visualizações',v,'Únicas por dia','image')+kpi('Cliques',c,'Únicos por dia','external')+kpi('CTR',ctr(v,c),'Cliques / visualizações','chart')+'</div>'+table(['Produto','Categoria','Visualizações','Cliques','CTR'],r.products.map(x=>[e(x.name),e(x.category),x.views,x.clicks,ctr(x.views,x.clicks)]))+ '<h3>Categorias</h3>'+table(['Categoria','Visualizações','Cliques'],r.categories.map(x=>[e(x.category),x.views,x.clicks]))+'<h3>Origem</h3>'+table(['Origem','Visualizações','Cliques'],r.origins.map(x=>[e({direct:'Direto',instagram:'Instagram',whatsapp:'WhatsApp',other:'Outros'}[x.origin]||x.origin),x.views,x.clicks])),btn('Alterar período','productMetrics','','calendar')+btn('Exportar CSV','productMetricsExport','smallbtn','download'));
}
function productMetricsForm(){
 form('Período da vitrine',select('range','Período',[['custom','Personalizado'],['today','Hoje'],['7','Últimos 7 dias'],['30','Últimos 30 dias']], 'custom',true)+field('from','Data inicial',productPeriod.from,'date','required')+field('to','Data final',productPeriod.to,'date','required'),async v=>{
 const from=v.range==='custom'?v.from:v.range==='today'?today:day(1-Number(v.range)),to=v.range==='custom'?v.to:today;
 const r=await StudioCloud.portalReports('admin_product_metrics',{from,to});if(!state||!StudioCloud.hasSession())return;
 productPeriod={from,to};productMetrics=r;close();render();
 },'Consultar');
}
function exportProductMetrics(){
 if(!productMetrics)return;
 const r=productMetrics,rows=[['Produto','Categoria','Visualizações','Cliques'],...r.products.map(x=>[x.name,x.category,x.views,x.clicks])];
 const csv=rows.map(row=>row.map(v=>'"'+String(StudioRules.safeCsvCell(v)).replace(/"/g,'""')+'"').join(';')).join('\r\n');
 const url=URL.createObjectURL(new Blob(['\ufeff'+csv],{type:'text/csv;charset=utf-8'})),a=document.createElement('a');a.href=url;a.download='vitrine-'+r.from+'-'+r.to+'.csv';a.click();setTimeout(()=>URL.revokeObjectURL(url),10000);
}
let salesRows=null,salesCourses=[],salesCurrent=null,salesFilter='',salesLoading=false;
function courseSalesPage(){
 const c=salesCurrent;
 if(c){
  const paid=Number(c.paid),remaining=Number(c.remaining),fees=Number(c.fees);
  return '<div class="actions">'+btn('Voltar às vendas','courseSalesBack')+btn('Atualizar','courseSalesRefresh')+(c.status!=='Cancelada'&&paid===0?btn('Cancelar venda','courseSaleCancel','danger'):'')+'</div>'+
  panel(c.course_name,c.client_name+' · Venda em '+fmt(c.sale_date,{day:'2-digit',month:'2-digit',year:'numeric'}),'<div class="grid kpis">'+kpi('Valor bruto',money(c.gross),'Desconto '+money(c.discount),'cash')+kpi('Recebido após devoluções',money(paid),'Devolvido '+money(c.refunded||0)+' · Taxas '+money(fees),'check','green')+kpi('A receber',money(remaining),c.status,'clock','nude')+kpi('Líquido recebido',money(paid-fees),c.access_active?'Matrícula ativa':'Matrícula não liberada','wallet')+'</div><p>'+e(c.note||'')+'</p><p class="small muted">'+(c.release_on_paid?'Liberação automática ao quitar.':'Liberação manual pelo painel de cursos.')+'</p>'+(c.cancel_reason?'<div class="callout warning">Cancelada: '+e(c.cancel_reason)+'</div>':''))+
  panel('Parcelas e recebimentos','Confirme o valor realmente recebido. Cada recebimento gera um lançamento próprio.',c.installments.length?c.installments.map(i=>'<div class="academy-module"><div class="academy-row"><div><strong>Parcela '+e(i.installment_no)+' · '+fmt(i.due_date,{day:'2-digit',month:'2-digit',year:'numeric'})+'</strong><p class="small muted">Previsto '+money(i.amount)+' · Recebido '+money(i.paid)+' · Saldo '+money(i.remaining)+'</p></div><div class="actions">'+status(c.status==='Cancelada'?'Cancelada':Number(i.remaining)===0?'Pago':i.due_date<today?'Atrasado':'Pendente')+(Number(i.remaining)>0&&c.status!=='Cancelada'?btn('Registrar recebimento','courseSalePay:'+i.id,'primary smallbtn','plus'):'')+'</div></div>'+i.payments.map(p=>courseSalePaymentMarkup(c,p)).join('')+'</div>').join(''):empty('Cortesia integral: não há cobrança nem recibo de pagamento.'));
 }
 if(!salesRows)return panel('Vendas de cursos','',empty(salesLoading?'Consultando…':'Atualize a lista de vendas.'),btn('Atualizar','courseSalesRefresh'));
 const rows=salesRows.filter(s=>!salesFilter||s.course_id===salesFilter),active=rows.filter(s=>s.status!=='Cancelada');
 const total=(key,list=active)=>list.reduce((v,s)=>v+Number(s[key]||0),0);
 return '<div class="grid kpis">'+kpi('Vendas líquidas',money(total('total')),'Todas as datas · após desconto','cash')+kpi('Recebido após devoluções',money(total('paid')),'Devolvido '+money(total('refunded',rows)),'check','green')+kpi('A receber',money(total('remaining')),'Saldo de parcelas','clock','nude')+kpi('Taxas de recebimento',money(total('fees',rows)),'Líquidas · inclui vendas canceladas','wallet')+'</div>'+
 (salesFilter?'<div class="actions"><span>'+e(salesCourses.find(x=>x.id===salesFilter)?.title||'Curso selecionado')+'</span>'+btn('Mostrar todas','courseSalesAll')+'</div>':'')+
 table(['Venda','Curso / aluna','Valor líquido','Recebido','A receber','Situação','Ações'],rows.filter(match).map(s=>[fmt(s.sale_date),'<strong>'+e(s.course_name)+'</strong><small>'+e(s.client_name)+'</small>',money(s.total),money(s.paid),money(s.remaining),status(s.status),btn('Gerenciar','courseSaleOpen:'+s.id,'smallbtn')]),'',true);
}
async function courseSalesLoad(sid=''){
 if(salesLoading||!StudioCloud.hasSession()||StudioCloud.isBlocked())return;
 salesLoading=true;const epoch=workspaceEpoch;
 try{
  if(sid){const result=await StudioCloud.courseSales('detail',{sale:sid});if(epoch!==workspaceEpoch||!state)return;if(!result?.id)throw Error('Venda não localizada.');salesCurrent=result;}
  else{const rows=await StudioCloud.courseSales('list'),courses=await StudioCloud.academy('admin_list');if(epoch!==workspaceEpoch||!state)return;if(!Array.isArray(rows)||!Array.isArray(courses))throw Error('Resposta de vendas inválida.');salesRows=rows;salesCourses=courses;salesCurrent=null}
  if(page==='finance'&&tab==='courseSales')render();
 }catch(err){notify(err.message)}finally{salesLoading=false}
}
function courseSalesNavigate(course='',sid=''){
 go('finance');if(page!=='finance')return;tab='courseSales';salesCurrent=null;salesFilter=course;filter='';render();return courseSalesLoad(sid);
}
async function courseSalesCommit(action,args,message){
 if(masterBusy||StudioCloud.hasPending()||StudioCloud.isBlocked())throw Error('Aguarde a sincronização ou recarregue o painel.');
 masterBusy=true;const epoch=workspaceEpoch;
 try{
  const q=await StudioCloud.courseSales(action,args);
  if(epoch!==workspaceEpoch||!StudioCloud.hasSession())return;
  state=hydrate(q.payload);lastSaved=JSON.stringify(state);salesCurrent=q.sale;salesRows=null;clearReceipts();workspaceBalances=null;launchInfo=null;close();render();notify(message);
 }finally{masterBusy=false}
}
async function courseSaleForm(){
 if(!salesCourses.length){try{const rows=await StudioCloud.academy('admin_list');if(!StudioCloud.hasSession()||page!=='finance'||tab!=='courseSales')return;salesCourses=rows}catch(err){notify(err.message);return}}
 if(!salesCourses.length){notify('Cadastre um curso na Área de membros antes de registrar a venda.');return}
 if(!activeRows('clients').length){notify('Cadastre uma cliente antes de registrar a venda.');return}
 const rid=crypto.randomUUID(),courses=[['','Selecione'],...salesCourses.map(c=>[c.id,c.title+(c.active?'':' (rascunho)')])],clients=[['','Selecione'],...activeRows('clients').slice().sort((a,b)=>a.name.localeCompare(b.name)).map(c=>[c.id,c.name])];
 form('Registrar venda de curso',select('course','Curso',courses,salesFilter,true)+select('client','Cliente / aluna',clients,'',true)+field('sale_date','Data da venda',today,'date','max="'+today+'" required')+field('first_due','Primeiro vencimento',today,'date','required')+
 field('gross','Valor bruto (R$)','','number','required min=".01" max="1000000" step=".01"')+field('discount','Desconto / cortesia (R$)',0,'number','required min="0" max="1000000" step=".01"')+
 select('installments','Parcelas mensais',Array.from({length:12},(_,i)=>[String(i+1),i===0?'À vista / 1 parcela':(i+1)+' parcelas']), '1')+select('method','Forma prevista',StudioRules.methods,'Pix')+
 '<div class="field full callout info" id="course-sale-preview" role="status">Informe o valor para visualizar as parcelas.</div>'+
 check('release_on_paid','Liberar acesso automaticamente após a quitação',true)+area('note','Observações internas da venda')+
 '<p class="field full small muted">A venda gera valores a receber. Confirme o recebimento real depois; nenhuma cobrança é enviada ao cliente.</p>',async v=>{
   if(!v.course||!v.client)throw Error('Selecione o curso e a cliente.');
   const plan=StudioAcademy.salePlan(v.gross,v.discount,v.installments,v.first_due);
   if(!StudioRules.isDate(v.sale_date)||v.sale_date>today||v.first_due<v.sale_date)throw Error('Confira as datas da venda e vencimento.');
   if(!window.confirm('Registrar venda de '+money(plan.total)+' para '+client(v.client).name+'?'))return;
   await courseSalesCommit('create',{...v,id:rid,release_on_paid:!!v.release_on_paid},plan.total===0?'Cortesia registrada.':'Venda registrada no financeiro.');
 },'Registrar venda');
 const f=document.getElementById('modalForm');for(const n of ['course','client'])f.elements[n].required=true;f.elements.note.maxLength=500;
 const preview=()=>{const v=values(f),target=f.querySelector('#course-sale-preview');try{const p=StudioAcademy.salePlan(v.gross,v.discount,v.installments,v.first_due);target.innerHTML='<strong>Total: '+money(p.total)+'</strong>'+(p.installments.length?'<div class="academy-row">'+p.installments.map((x,i)=>'<span>'+e(i+1)+'. '+e(fmt(x.date,{day:'2-digit',month:'2-digit',year:'numeric'}))+' · '+money(x.amount)+'</span>').join('')+'</div>':'<p>Cortesia integral · sem lançamento no caixa.</p>')}catch(err){target.textContent=err.message}};
 f.addEventListener('input',preview);preview();
}
function courseSalePaymentForm(iid){
 const s=salesCurrent,i=s?.installments.find(x=>x.id===iid);if(!i||Number(i.remaining)<=0||s.status==='Cancelada')return notify('Parcela indisponível.');
 const rid=crypto.randomUUID();
 form('Registrar recebimento','<div class="field full callout info">'+e(s.client_name)+' · Parcela '+e(i.installment_no)+' · Saldo '+money(i.remaining)+'</div>'+
 field('payment_date','Data do recebimento',today,'date','min="'+e(s.sale_date)+'" max="'+today+'" required')+
 field('amount','Valor recebido (R$)',i.remaining,'number','min=".01" max="'+e(i.remaining)+'" step=".01" required')+paymentFields({method:i.method})+
 select('card_kind','Tipo de cartão (se utilizado)',[['','Não se aplica / não informado'],['Crédito','Crédito'],['Débito','Débito']],'',true)+
 field('fee','Taxa efetivamente descontada (R$)',0,'number','min="0" max="'+e(i.remaining)+'" step=".01" required')+select('fee_method','Forma da taxa',StudioRules.methods,i.method==='Cartão'?'Cartão':'Pix')+
 field('proof_ref','Referência do comprovante (opcional)','','text','maxlength="200"',true)+check('confirmed','Confirmei o crédito ou o dinheiro recebido.',false)+
 '<p class="field full small muted">Recebimentos parciais mantêm o saldo pendente. A taxa é uma saída separada. Se a parcela pertencer a mês fechado, reabra-o com justificativa.</p>',async v=>{
  if(!v.confirmed)throw Error('Confirme que recebeu o pagamento.');
  const payment=getPayment(v),fee=StudioRules.number(v.fee,'Taxa',0,payment.amount);
  if(payment.amount>Number(i.remaining)||fee>payment.amount||!StudioRules.isDate(v.payment_date)||v.payment_date<s.sale_date||v.payment_date>today)throw Error('Confira valor, taxa e data.');
  if(!window.confirm('Confirmar recebimento de '+money(payment.amount)+'?'))return;
  await courseSalesCommit('payment',{sale:s.id,installment:i.id,id:rid,...payment,fee,fee_method:v.fee_method,card_kind:v.card_kind,payment_date:v.payment_date,proof_ref:v.proof_ref,confirmed:true},'Recebimento e saldo atualizados.');
 },'Confirmar recebimento');
 bindPaymentFields();document.getElementById('modalForm').elements.confirmed.required=true;
}
function courseSalePaymentMarkup(s,p){
 const can=s.status!=='Cancelada'&&!p.corrected&&Number(p.net??p.amount)>0;
 const adjust=(p.adjustments||[]).map(a=>'<div class="small muted">'+e(a.kind==='correction'?'Correção':a.kind==='reverse'?'Estorno':'Reembolso')+' · '+fmt(a.adjustment_date,{day:'2-digit',month:'2-digit',year:'numeric'})+' · '+money(a.amount)+(Number(a.fee_recovered)>0?' · Taxa recuperada '+money(a.fee_recovered):'')+' · '+e(a.reason)+(a.proof_ref?' · '+e(a.proof_ref):'')+'</div>').join('');
 return '<div class="academy-row"><div><strong>'+fmt(p.payment_date,{day:'2-digit',month:'2-digit',year:'numeric'})+' · '+money(p.amount)+'</strong> '+(p.corrected?status('Corrigido'):p.adjusted?status('Ajustado'):'')+'<div class="small muted">'+paymentLabel(p)+(p.card_kind?' · '+e(p.card_kind):'')+(Number(p.fee)>0?' · Taxa '+money(p.fee):'')+(p.proof_ref?' · '+e(p.proof_ref):'')+(p.adjusted?' · Saldo recebido '+money(p.net):'')+'</div>'+adjust+'</div><div class="actions">'+(p.adjusted?(p.receipt_history_id?btn('Recibo cancelado','receiptView:'+p.receipt_history_id,'smallbtn'):''):(p.receipt_id?btn('Abrir recibo','receiptView:'+p.receipt_id,'smallbtn'):btn('Emitir recibo','courseSaleReceipt:'+p.id,'smallbtn')))+(can?btn('Reembolso','courseSaleAdjust:'+p.id+':refund','smallbtn')+btn('Estorno','courseSaleAdjust:'+p.id+':reverse','smallbtn')+(!p.adjusted?btn('Corrigir','courseSaleAdjust:'+p.id+':correct','smallbtn')+btn('Anular erro','courseSaleAdjust:'+p.id+':annul','smallbtn'):''):'')+'</div></div>';
}
function courseSaleAdjustForm(pid,kind){
 const s=salesCurrent,i=s?.installments.find(x=>x.payments.some(p=>p.id===pid)),p=i?.payments.find(x=>x.id===pid);
 if(!p||s.status==='Cancelada'||p.corrected||Number(p.net??p.amount)<=0||!['refund','reverse','correct','annul'].includes(kind))return notify('Recebimento indisponível.');
 const correction=['correct','annul'].includes(kind),annul=kind==='annul',net=Number(p.net??p.amount),feeNet=Number(p.fee_net??p.fee),max=correction?Number(i.remaining)+net:net;
 if(correction&&p.adjusted)return notify('Recebimento com devolução real não pode ser corrigido.');
 const title={refund:'Registrar reembolso',reverse:'Registrar estorno',correct:'Corrigir recebimento',annul:'Anular recebimento incorreto'}[kind],id=crypto.randomUUID(),replacement=crypto.randomUUID();
 const intro='<div class="field full callout warning">'+e(s.client_name)+' · '+e(s.course_name)+' · '+money(net)+'<p>'+ (correction?'Use apenas para corrigir um lançamento incorreto. Não representa devolução de dinheiro. O histórico será mantido.':'Registre apenas a devolução realizada fora da plataforma. Este formulário não transfere dinheiro. O saldo da parcela será reaberto.')+' O recibo original, se houver, será cancelado. Meses fechados exigem reabertura.</p></div>';
 const fields=annul?'':field(correction?'payment_date':'adjustment_date',correction?'Data correta do recebimento':'Data da devolução',correction?p.payment_date:today,'date','min="'+e(correction?s.sale_date:p.payment_date)+'" max="'+today+'" required')+field('amount',correction?'Valor correto (R$)':'Valor devolvido (R$)',net,'number','min=".01" max="'+e(max)+'" step=".01" required')+paymentFields({method:p.method==='Misto'?'Pix':p.method})+
 (correction?select('card_kind','Tipo de cartão',[['','Não se aplica / não informado'],['Crédito','Crédito'],['Débito','Débito']],p.card_kind||'',true)+field('fee','Taxa correta (R$)',p.fee,'number','min="0" max="'+e(max)+'" step=".01" required'):field('fee_recovered','Taxa realmente recuperada (R$)',0,'number','min="0" max="'+e(feeNet)+'" step=".01" required'))+select('fee_method','Forma da taxa',StudioRules.methods,p.fee_method||'Pix')+field('proof_ref','Referência do comprovante (opcional)',correction?p.proof_ref:'','text','maxlength="200"',true);
 form(title,intro+fields+area('reason','Justificativa obrigatória')+check('revoke_access','Revogar acesso desta aluna ao curso',false)+check('confirmed',correction?'Confirmo que o registro original está incorreto.':'Confirmo que a devolução realmente aconteceu.',false),async v=>{
  if(!v.confirmed||v.reason.trim().length<3||v.reason.trim().length>300)throw Error('Confirme o ajuste e informe justificativa de 3 a 300 caracteres.');
  const args={sale:s.id,payment:p.id,id,reason:v.reason,confirmed:true,revoke_access:!!v.revoke_access};
  if(!annul){
   const payment=getPayment(v);if(payment.amount>max)throw Error('Valor acima do saldo ajustável.');
   Object.assign(args,payment,{fee_method:v.fee_method,proof_ref:v.proof_ref});
   if(correction)Object.assign(args,{replacement_id:replacement,payment_date:v.payment_date,card_kind:v.card_kind,fee:StudioRules.number(v.fee,'Taxa',0,payment.amount)});
   else Object.assign(args,{adjustment_date:v.adjustment_date,fee_recovered:StudioRules.number(v.fee_recovered,'Taxa recuperada',0,feeNet)});
  }
  if(!window.confirm(title+'? O ajuste ficará no histórico financeiro.'))return;
  await courseSalesCommit(correction?'correct':kind,args,'Ajuste registrado; saldo e caixa atualizados.');
 },title);
 if(!annul)bindPaymentFields();const f=document.getElementById('modalForm');f.elements.confirmed.required=true;f.elements.reason.maxLength=300;f.elements.reason.required=true;
}
function courseSaleCancel(){
 const s=salesCurrent;if(!s||s.status==='Cancelada'||Number(s.paid)>0)return;
 form('Cancelar venda sem saldo recebido','<div class="field full callout warning">'+e(s.course_name)+' · '+e(s.client_name)+'<p>As parcelas pendentes serão retiradas do fluxo de caixa. A matrícula permanece como está, salvo se você escolher revogar o acesso.</p></div>'+area('reason','Justificativa obrigatória')+check('revoke_access','Revogar acesso desta aluna ao curso',false),async v=>{
  if(v.reason.trim().length<3||v.reason.trim().length>300)throw Error('Informe justificativa de 3 a 300 caracteres.');
  if(!window.confirm('Cancelar esta venda?'))return;
  await courseSalesCommit('cancel',{sale:s.id,reason:v.reason,revoke_access:!!v.revoke_access},'Venda cancelada.');
 },'Cancelar venda');
}
function courseSaleReceipt(pid){
 const s=salesCurrent,p=s?.installments.flatMap(i=>i.payments).find(x=>x.id===pid);if(!p)return;
 if(p.adjusted)return notify('Recebimento ajustado. Consulte o histórico.');
 if(p.receipt_id)return receiptOpen(p.receipt_id);
 const cfg=state.settings;
 form('Recibo de pagamento de curso','<div class="field full callout info">'+e(s.client_name)+' · '+e(s.course_name)+' · '+money(p.amount)+'<p>O valor, a data e a forma de pagamento vêm do recebimento confirmado.</p></div>'+
 field('issuer_name','Emitente',cfg.studio,'text','required maxlength="120"',true)+field('issuer_professional','Responsável',cfg.professional,'text','maxlength="120"')+field('issuer_document','CPF/CNPJ do emitente (opcional)','','text','maxlength="60"')+
 area('note','Informações adicionais para a cliente')+check('confirmed','Confirmo a emissão do recibo vinculado.',false),async v=>{
 if(!v.confirmed)throw Error('Confirme a emissão.');
 const epoch=workspaceEpoch;
 const q=await StudioCloud.courseSales('receipt',{sale:s.id,payment:p.id,...v,confirmed:true});
 if(epoch!==workspaceEpoch||!StudioCloud.hasSession())return;
 p.receipt_id=q.receipt.id;taxYear=q.receipt.payment_date.slice(0,4);render();receiptShow(q);notify('Recibo registrado.');
 },'Emitir recibo');
 document.getElementById('modalForm').elements.confirmed.required=true;document.getElementById('modalForm').elements.note.maxLength=300;
}

let academyRows=null,academyCurrent=null,academyLesson=null,academyLoading=false;
function courses(){
 const tabs=tabbar([['','Catálogo e divulgação'],['members','Área de membros']]);
 if(tab!=='members')return head('Cursos e workshops','Organize a divulgação e a área de membros.',archiveListButton('courses')+btn('Novo post','courses','primary','plus'))+tabs+mediaCards('courses');
 const header=head('Cursos e workshops','Gerencie aulas e libere acessos individualmente.',btn('Novo curso','academyCourse','primary','plus')+btn('Teste dos convites','academyInviteTest','smallbtn')+btn('Atualizar','academyRefresh','smallbtn'));
 if(!academyCurrent)return header+tabs+(!academyRows?panel('Área de membros','',empty(academyLoading?'Carregando cursos…':'Consulte os cursos cadastrados.'),btn('Carregar','academyRefresh')):table(['Curso','Carga horária','Acessos ativos','Situação',''],academyRows.map(c=>[e(c.title),e(c.hours)+' h',e(c.students),status(c.active?'Publicado':'Rascunho'),btn('Gerenciar','academyOpen:'+c.id,'smallbtn')]),'',false));
 const c=academyCurrent;
 return header+tabs+'<div class="actions">'+btn('Voltar aos cursos','academyBack')+btn('Editar curso','academyCourse:'+c.id)+btn('Vendas deste curso','courseSalesFor:'+c.id,'primary')+'</div>'+
 panel(c.title,c.active?'Publicado para alunas matriculadas':'Rascunho · não visível às alunas','<p class="muted">'+e(c.description)+'</p><p>'+e(c.hours)+' h · Certificado após 100% das aulas obrigatórias</p>')+
 (c.modules.some(m=>m.active&&m.lessons.some(l=>l.active&&l.required))?'':'<div class="callout" role="status"><strong>Certificado indisponível</strong><p>Para liberar a conclusão do curso, mantenha pelo menos uma aula obrigatória visível em um módulo ativo. Aulas opcionais não contam para o progresso.</p></div>')+
 panel('Módulos e aulas','Defina a ordem de exibição de módulos e aulas.',c.modules.length?c.modules.map(m=>'<div class="academy-module"><div class="actions academy-row"><strong>'+e(m.position)+'. '+e(m.title)+'</strong>'+status(m.active?'Ativo':'Oculto')+btn('Editar','academyModule:'+m.id,'smallbtn')+btn('Nova aula','academyLessonNew:'+m.id,'smallbtn')+'</div>'+m.lessons.map(l=>'<div class="academy-row"><span>'+e(l.position)+'. '+e(l.title)+' <span class="muted">'+(l.required?'· Obrigatória':'· Opcional')+(l.active?'':' · Oculta')+'</span></span><div class="actions">'+btn('Editar','academyLessonEdit:'+m.id+':'+l.id,'smallbtn')+btn('Materiais e dúvidas','academyLessonOpen:'+l.id,'smallbtn')+'</div></div>').join('')+'</div>').join(''):empty('Nenhum módulo cadastrado.'),btn('Novo módulo','academyModule','primary','plus'))+
 panel('Matrículas','Somente alunas com acesso ativo veem Meus cursos no portal. E-mail automático para contatos autorizados; WhatsApp com mensagem pronta.',c.enrollments.length?'<div class="tablewrap"><table><thead><tr><th>Aluna / código</th><th>Progresso</th><th>Certificado</th><th>Convite por e-mail</th><th>Acesso</th></tr></thead><tbody>'+c.enrollments.map(x=>'<tr><td>'+e(x.name)+'<br><small>'+e(x.student_code||'')+'</small>'+(x.student_code?'<div class="actions">'+btn('Copiar código','academyCopyCode:'+x.id,'smallbtn')+'</div>':'')+'</td><td>'+e(x.progress.percent)+'%</td><td>'+(x.certificate?'<div>Emitido</div><small>'+e(academyEmailLabel(x.certificate_status))+'</small><div class="actions">'+btn('Certificado','academyCertificate:'+x.id,'smallbtn')+'</div>':'Aguardando conclusão')+'</td><td>'+e(academyEmailLabel(x.invite_status))+'</td><td>'+btn(x.active?'Revogar':'Liberar','academyEnrollToggle:'+x.id,'smallbtn')+(x.active&&c.active?btn('Convite','academyInvite:'+x.id,'smallbtn'):'')+'</td></tr>').join('')+'</tbody></table></div>':empty('Nenhuma matrícula.'),btn('Liberar aluna','academyEnroll','primary','plus'));
}
async function academyLoad(cid=''){
 if(academyLoading||!StudioCloud.hasSession())return;academyLoading=true;const epoch=workspaceEpoch;
 try{const r=await StudioCloud.academy(cid?'admin_detail':'admin_list',cid?{course:cid}:{});
  if(epoch!==workspaceEpoch||!StudioCloud.hasSession())return;
  if(cid)academyCurrent=r;else{academyRows=r;academyCurrent=null;}
  if(page==='courses'&&tab==='members')render();
 }catch(err){notify(err.message)}finally{academyLoading=false}
}
async function academySave(action,args,cid){
 const epoch=workspaceEpoch,r=await StudioCloud.academy(action,args);
 if(epoch!==workspaceEpoch||!StudioCloud.hasSession())return;
 close();await academyLoad(cid||r.id);notify('Informações salvas.');
 if(action==='admin_enroll'&&args.active&&page==='courses'&&tab==='members'&&academyCurrent?.active&&academyCurrent?.id===cid){
  const enrollment=academyCurrent.enrollments.find(x=>x.client_id===args.client&&x.active);
  if(enrollment)await academyInvite(enrollment.id);
 }
}
function academyCourseForm(edit=false){
 const c=edit?academyCurrent:{title:'',description:'',hours:1,threshold:100,instructor:state.settings.professional||'Raquel Milene Prust',certificate_text:'',support_url:'',position:(academyRows?.length||0)+1,active:false};
 if(!c)return;
 form(edit?'Editar curso':'Novo curso',
 field('title','Nome do curso',c.title,'text','required maxlength="150"',true)+area('description','Apresentação',c.description)+field('hours','Carga horária (h)',c.hours,'number','min="0.01" max="1000" step=".01" required')+
 '<div class="field full"><label>Emissão do certificado</label><p class="muted">Automática ao concluir 100% das aulas obrigatórias. O PDF e o código de validação são enviados por e-mail às alunas autorizadas.</p><input type="hidden" name="threshold" value="100"></div>'+field('instructor','Nome da instrutora',c.instructor,'text','required maxlength="150"',true)+area('certificate_text','Texto adicional do certificado (até 300 caracteres)',c.certificate_text)+field('support_url','Link do grupo (WhatsApp / Telegram · opcional)',c.support_url,'url','maxlength="500"',true)+field('position','Ordem de exibição',c.position,'number','min="1" max="999" required')+'<p class="muted small field full">1 aparece primeiro, 2 aparece depois e assim por diante.</p>'+check('active','Publicar para alunas matriculadas',c.active),
 v=>academySave('admin_course',{...v,id:c.id||null,active:!!v.active,support_url:StudioAcademy.group(v.support_url)},c.id));
}
function academyModuleForm(mid){
 const c=academyCurrent;if(!c)return;const m=c.modules.find(x=>x.id===mid)||{title:'',position:c.modules.length+1,active:true};
 form(mid?'Editar módulo':'Novo módulo',field('title','Título',m.title,'text','required maxlength="150"',true)+field('position','Ordem de exibição',m.position,'number','min="1" max="999" required')+'<p class="muted small field full">1 aparece primeiro, 2 aparece depois e assim por diante.</p>'+check('active','Módulo visível',m.active),
 v=>academySave('admin_module',{...v,course:c.id,id:m.id||null,active:!!v.active},c.id));
}
function academyLessonForm(mid,lid){
 const c=academyCurrent,m=c?.modules.find(x=>x.id===mid);if(!m)return;const l=m.lessons.find(x=>x.id===lid)||{title:'',position:m.lessons.length+1,description:'',video:'',required:true,active:true};
 form(lid?'Editar aula':'Nova aula',field('title','Título',l.title,'text','required maxlength="150"',true)+area('description','Descrição / instruções',l.description)+field('video','Link de vídeo (YouTube ou Vimeo)',l.video,'url','',true)+field('position','Ordem de exibição',l.position,'number','min="1" max="999" required')+'<p class="muted small field full">1 aparece primeiro, 2 aparece depois e assim por diante.</p>'+check('required','Obrigatória para o certificado',l.required)+check('active','Aula visível',l.active),
 v=>academySave('admin_lesson',{...v,course:c.id,module:m.id,id:l.id||null,video:StudioAcademy.video(v.video),required:!!v.required,active:!!v.active},c.id));
}
function academyEnrollForm(){
 const c=academyCurrent;if(!c)return;const eligible=activeRows('clients').filter(x=>!c.enrollments.some(y=>y.client_id===x.id&&y.active)).sort((a,b)=>a.name.localeCompare(b.name));
 if(!eligible.length){notify('Não há clientes disponíveis para liberar.');return}
 form('Liberar curso para aluna',select('client','Cliente / aluna',eligible.map(x=>[x.id,x.name]),'',true)+'<p class="muted small field full">A matrícula libera acesso ao conteúdo de um curso publicado. O convite por e-mail entra na fila se a aluna tiver autorizado avisos por e-mail e possuir endereço válido. A mensagem do WhatsApp será preparada para envio manual. Não registra cobrança ou venda.</p>',
 v=>academySave('admin_enroll',{course:c.id,client:v.client,active:true},c.id),'Liberar acesso');
}
function academyEmailLabel(v){return ({queued:'Na fila',sending:'Processando',accepted:'Aceito pelo provedor',failed:'Falhou',unknown:'Não confirmado',skipped:'Não enviado',not_queued:'Não agendado'})[v]||'Não agendado'}
async function academyInviteTest(send=false){
 const epoch=workspaceEpoch;
 try{
  const v=await StudioCloud.academy(send?'admin_invite_test':'admin_invite_test_status');
  if(epoch!==workspaceEpoch||!StudioCloud.hasSession()||page!=='courses'||tab!=='members')return;
  const last=v.last;
  const when=value=>value?new Date(value).toLocaleString('pt-BR',{timeZone:'America/Sao_Paulo'}):'—';
  const details=last?'<div class="listrow"><span>Último teste</span><strong>'+e(academyEmailLabel(last.status))+'</strong></div><p class="small muted">Solicitado: '+e(when(last.created_at))+' · Conclusão: '+e(when(last.completed_at))+(last.http_status?' · HTTP '+e(last.http_status):'')+'</p>':'<p class="muted small">Nenhum teste solicitado.</p>';
  const link=StudioAcademy.inviteWhatsApp(state.settings.phone,v.message);
  dialog('Teste dos convites','<p>Envie um convite fictício apenas ao e-mail oficial. Nenhuma aluna, matrícula, agendamento ou lançamento será criado.</p><div class="listrow"><span>Destinatário</span><strong>'+e(v.recipient)+'</strong></div>'+details+'<p class="small muted">'+(v.ready?(v.can_send?'Disponível para um teste.':'Limite de um teste a cada 24 horas e quota preventiva de e-mails.'):'Transporte de e-mail indisponível.')+' Aceite do provedor não confirma entrega na caixa de entrada.</p><h3>Mensagem de teste</h3><p class="editorial-copy">'+e(v.message)+'</p><div class="actions">'+btn('Consultar resultado','academyInviteTest','smallbtn')+(link?'<a class="btn" target="_blank" rel="noopener noreferrer" href="'+e(link)+'">Preparar teste no WhatsApp do estúdio</a>':'')+'</div>'+(link?'<p class="small muted">O WhatsApp abre com texto fictício; confirme manualmente se desejar enviar.</p>':''),v.can_send?()=>academyInviteTest(true):null,'Enviar teste por e-mail');
 }catch(err){notify(err.message)}
}
async function academyCopyText(value,success){
 const text=String(value||'');if(!text){notify('Código ou convite indisponível.');return}
 try{await navigator.clipboard.writeText(text);notify(success);return}catch{}
 const t=document.createElement('textarea');t.value=text;t.readOnly=true;t.style.position='fixed';t.style.opacity='0';document.body.appendChild(t);t.select();
 let copied=false;try{copied=document.execCommand('copy')}catch{}finally{t.remove()}
 if(copied)notify(success);else window.prompt('Selecione e copie o texto:',text);
}
function academyCopyCode(rid){
 const enrollment=academyCurrent?.enrollments.find(x=>x.id===rid);
 return academyCopyText(enrollment?.student_code,'Código de aluna copiado.');
}
function academyCopyInvitation(){
 return academyCopyText(document.getElementById('academy-invite-message')?.textContent,'Convite completo copiado.');
}
async function academyInvite(rid,queueEmail=false){
 const c=academyCurrent;if(!c||!c.active)return;const epoch=workspaceEpoch;
 try{
  const v=await StudioCloud.academy(queueEmail?'admin_invite_email':'admin_invite',{course:c.id,id:rid});
  if(epoch!==workspaceEpoch||!StudioCloud.hasSession()||academyCurrent?.id!==c.id)return;
  const enrollment=c.enrollments.find(x=>x.id===rid);if(enrollment)enrollment.invite_status=v.invite_status;
  if(queueEmail&&v.invite_status==='queued')notify('Convite colocado na fila de e-mails.');
  const emailAction=['not_queued','skipped'].includes(v.invite_status)?'<p class="muted small">Após confirmar o e-mail e a autorização de avisos no cadastro, solicite o envio. Não é reenviado automaticamente se já houve uma tentativa.</p>'+btn('Agendar envio por e-mail','academyInviteEmail:'+rid,'smallbtn'):'';
  const link=StudioAcademy.inviteWhatsApp(v.phone,v.message);
  dialog('Convite de acesso · '+v.name,'<p><strong>Código de aluna:</strong> '+e(v.student_code)+'</p><div class="actions">'+btn('Copiar código','academyCopyCode:'+rid,'smallbtn')+btn('Copiar convite completo','academyCopyInvitation','smallbtn')+'</div><p><strong>E-mail:</strong> '+e(academyEmailLabel(v.invite_status))+'</p>'+emailAction+'<p id="academy-invite-message" class="editorial-copy">'+e(v.message)+'</p>'+(link?'<div class="actions"><a class="btn primary" target="_blank" rel="noopener noreferrer" href="'+e(link)+'">Abrir WhatsApp para enviar</a></div><p class="muted small">Confira a destinatária e toque em enviar no WhatsApp. A plataforma não dispara mensagens sem sua ação.</p>':'<p class="muted small">WhatsApp indisponível: confirme o número com DDD e a autorização de mensagens no cadastro da aluna.</p>'));
 }catch(err){notify(err.message)}
}
async function academyCertificate(rid,operation='view'){
 const c=academyCurrent;if(!c)return;const epoch=workspaceEpoch;
 try{
  const v=await StudioCloud.academy(operation==='queue'?'admin_certificate_email':'admin_certificate',{course:c.id,id:rid});
  if(epoch!==workspaceEpoch||!StudioCloud.hasSession()||academyCurrent?.id!==c.id)return;
  const cert=v.certificate,enrollment=c.enrollments.find(x=>x.id===rid);if(enrollment)enrollment.certificate_status=v.email_status;
  if(operation==='download'){StudioAcademy.download(StudioAcademy.certificate(cert),'Certificado '+cert.course);return}
  if(operation==='queue')notify(v.email_status==='queued'?'Certificado colocado na fila de e-mails.':'Envio indisponível ou já solicitado. Confira o status e a autorização no cadastro.');
  const link=StudioAcademy.inviteWhatsApp(v.phone,v.message);
  const emailAction=['not_queued','skipped'].includes(v.email_status)?'<p class="muted small">Confirme o e-mail e a autorização de notificações. O sistema não repete tentativas já realizadas.</p>'+btn('Agendar envio por e-mail','academyCertificateEmail:'+rid,'smallbtn'):'';
  dialog('Certificado de conclusão · '+cert.student,'<p><strong>'+e(cert.course)+'</strong></p><p>Código de validação: <strong id="academy-certificate-code">'+e(cert.code)+'</strong></p><div class="actions">'+btn('Copiar código de validação','academyCopyCertificateCode','smallbtn')+btn('Baixar PDF','academyCertificateDownload:'+rid,'primary')+'</div><p>E-mail: <strong>'+e(academyEmailLabel(v.email_status))+'</strong></p>'+emailAction+'<p id="academy-certificate-message" class="editorial-copy">'+e(v.message)+'</p>'+btn('Copiar mensagem','academyCopyCertificateMessage','smallbtn')+(link?'<div class="actions"><a class="btn" target="_blank" rel="noopener noreferrer" href="'+e(link)+'">Abrir WhatsApp para enviar</a></div><p class="small muted">O WhatsApp abre com o código e os links. Confirme o envio à aluna.</p>':'<p class="small muted">WhatsApp indisponível: confira o telefone e a autorização de mensagens.</p>'));
 }catch(err){notify(err.message)}
}
function academyEnrollToggle(rid){
 const c=academyCurrent,x=c?.enrollments.find(r=>r.id===rid);if(!x)return;
 dialog(x.active?'Revogar acesso':'Liberar acesso','<p>'+e(x.name)+' · '+e(c.title)+'</p><p class="muted">O progresso e o certificado já emitido são preservados.</p>',()=>academySave('admin_enroll',{course:c.id,client:x.client_id,active:!x.active},c.id),x.active?'Revogar':'Liberar');
}
async function academyOpenLesson(lid){
 const c=academyCurrent;if(!c)return;const epoch=workspaceEpoch;
 try{const l=await StudioCloud.academy('admin_lesson_detail',{course:c.id,lesson:lid});if(epoch!==workspaceEpoch||!StudioCloud.hasSession()||academyCurrent?.id!==c.id)return;academyLesson=l;
 dialog(l.title,'<h3>Materiais em PDF</h3><div class="actions">'+btn('Adicionar PDF','academyMaterialNew','primary','plus')+'</div>'+
 (l.materials.length?l.materials.map(m=>'<div class="academy-row"><span>'+e(m.title)+' · '+Math.ceil(m.size/1000)+' KB · '+(m.active?'Visível':'Oculto')+'</span><div class="actions">'+btn('Baixar','academyMaterialDownload:'+m.id,'smallbtn')+btn(m.active?'Ocultar':'Mostrar','academyMaterialToggle:'+m.id,'smallbtn')+'</div></div>').join(''):'<p class="muted">Nenhum material.</p>')+
 '<h3>Dúvidas e comentários</h3>'+(l.comments.length?l.comments.map(q=>'<div class="academy-comment"><div class="academy-row"><strong>'+e(q.author)+'</strong>'+status(({pending:'Pendente',published:'Publicado',hidden:'Oculto'})[q.status])+btn('Moderar / responder','academyComment:'+q.id,'smallbtn')+'</div><p>'+e(q.body)+'</p>'+(q.reply?'<p><strong>Instrutora:</strong> '+e(q.reply)+'</p>':'')+'</div>').join(''):'<p class="muted">Nenhuma dúvida.</p>'),null);
 }catch(err){notify(err.message)}
}
async function academyLessonSave(action,args){
 const c=academyCurrent,l=academyLesson;if(!c||!l)return;
 const epoch=workspaceEpoch;await StudioCloud.academy(action,{...args,course:c.id,lesson:l.id});if(epoch!==workspaceEpoch||!StudioCloud.hasSession())return;await academyOpenLesson(l.id);
}
function academyMaterialForm(){
 if(!academyLesson)return;
 form('Adicionar apostila',field('title','Nome do material','','text','maxlength="150" required',true)+'<div class="field full"><label for="academy-pdf">PDF privado (até 1 MB)</label><input id="academy-pdf" name="pdf" type="file" accept="application/pdf,.pdf" required></div><p class="field full small muted">Limite total inicial de 10 MB. Envie somente materiais próprios ou autorizados.</p>',async v=>academyLessonSave('admin_material',{title:v.title,pdf:await StudioAcademy.upload(v.pdf)}));
}
function academyMaterialToggle(rid){
 const m=academyLesson?.materials.find(x=>x.id===rid);if(!m)return;
 academyLessonSave('admin_material',{id:m.id,active:!m.active}).catch(err=>notify(err.message));
}
async function academyMaterialDownload(rid){
 try{const r=await StudioCloud.academy('admin_download',{course:academyCurrent.id,lesson:academyLesson.id,id:rid});StudioAcademy.download(StudioAcademy.pdfBytes(r.pdf),r.title)}catch(err){notify(err.message)}
}
function academyCommentForm(rid){
 const q=academyLesson?.comments.find(x=>x.id===rid);if(!q)return;
 form('Moderar comentário','<div class="field full"><strong>'+e(q.author)+'</strong><p>'+e(q.body)+'</p></div>'+select('status','Visibilidade',[['pending','Aguardando moderação'],['published','Publicar para as alunas'],['hidden','Ocultar']],q.status,true)+area('reply','Resposta da instrutora (até 1500 caracteres)',q.reply),
 v=>academyLessonSave('admin_comment',{id:rid,status:v.status,reply:v.reply,base_amount:v.base_amount,surcharge:v.surcharge,surcharge_kind:v.surcharge_kind}));
}
let automationRows=null,emailStatus=null,automationLoading=false;
let relationshipRows=null,relationshipLoading=false,dailyReportData=null,dailyReportLoading=false,dailyHistoryFrom='',dailyHistoryTo='',dailyHistoryOffset=0,relationshipFilter='all',relationshipKind='all';
const careRelationshipKinds=new Set(['birthday','post_application','retention']);
const relationshipStates=[['all','Todas'],['pending','A enviar'],['sent','Envio registrado'],['dismissed','Dispensadas'],['unavailable','Sem autorização'],['care','Fila de pós-venda'],['closed','Encerradas']];
function relationshipState(n){if(n.manual_sent_at)return 'sent';if(n.manual_dismissed_at)return 'dismissed';if(!n.active)return 'closed';if(careRelationshipKinds.has(n.kind))return 'care';return n.whatsapp_allowed?'pending':'unavailable'}
function filteredRelationships(){
 return (relationshipRows||[]).filter(n=>(relationshipFilter==='all'||relationshipState(n)===relationshipFilter)&&(relationshipKind==='all'||n.kind===relationshipKind));
}
function nextRelationship(){
 const n=filteredRelationships().find(x=>relationshipState(x)==='pending');
 if(n)return relationshipPreview(n.id);
 notify('Nenhum contato autorizado pendente nesta seleção.');
}
const relationshipKinds={confirmation:'Confirmação',reminder:'Lembrete de atendimento',appointment_reminder:'Lembrete de atendimento',cancellation:'Cancelamento',cancelled:'Cancelamento',reschedule:'Reagendamento',maintenance:'Manutenção',birthday:'Aniversário',post_application:'Pós-aplicação',retention:'Retenção',payment:'Cobrança'};
function relationshipControls(){
 if(relationshipRows===null)return '';
 const options=[['all','Todos os tipos'],...[...new Set(relationshipRows.map(n=>n.kind).filter(k=>typeof k==='string'))].sort().map(k=>[k,relationshipKinds[k]||relationshipRows.find(n=>n.kind===k)?.title||k])];
 const selected=filteredRelationships(),pending=selected.filter(n=>relationshipState(n)==='pending').length;
 return '<div class="grid split">'+select('relationshipFilter','Situação do contato',relationshipStates,relationshipFilter)+select('relationshipKind','Tipo de aviso',options,relationshipKind)+'</div><div class="actions" style="margin:12px 0"><span class="small muted">'+selected.length+' '+(selected.length===1?'aviso':'avisos')+' nesta seleção · '+pending+' '+(pending===1?'contato':'contatos')+' a enviar</span>'+(pending?btn('Preparar próximo contato','relationshipNext','primary','message'):'')+'</div>';
}
function relationshipPanel(){
 const rows=relationshipRows===null?empty('Atualize para consultar as notificações.'):filteredRelationships().length?filteredRelationships().map(n=>{
   const care=careRelationshipKinds.has(n.kind),settled=n.manual_sent_at||n.manual_dismissed_at,actionable=relationshipState(n)==='pending';
   return '<div class="listrow"><div><strong>'+e(n.label)+' · '+e(n.title)+'</strong><p class="small muted">'+e(n.message)+'</p><p class="small muted">'+e(n.active?(n.read_at?'Lida no portal':'Disponível no portal · não lida'):'Encerrada ou substituída')+' · '+e(n.manual_sent_at?'Envio manual registrado':n.manual_dismissed_at?'Contato dispensado':care?'WhatsApp: fila de pós-venda':n.whatsapp_allowed?'WhatsApp manual disponível':'Sem consentimento ou telefone válido')+'</p></div><div class="actions">'+(actionable?btn('Preparar WhatsApp','relationshipPreview:'+n.id,'smallbtn','message'):'')+(n.active&&!settled&&!care?btn('Dispensar contato','relationshipDismiss:'+n.id,'smallbtn'):'')+'</div></div>';
 }).join(''):empty('Nenhuma notificação nesta seleção.');
 return panel('Notificações individuais','O portal recebe os avisos automaticamente; WhatsApp é manual e sujeito a consentimento. O histórico distingue leitura da cliente e envio registrado pela profissional.',relationshipControls()+rows,btn('Atualizar fila','relationshipRefresh','smallbtn','refresh'));
}
async function loadRelationships(action='list'){
 if(relationshipLoading||!state||!StudioCloud.hasSession())return false;
 const epoch=workspaceEpoch;relationshipLoading=true;
 try{const r=await StudioCloud.relationship(action);if(epoch!==workspaceEpoch||!state||!StudioCloud.hasSession())return false;if(!Array.isArray(r?.rows))throw Error('Resposta inválida da fila de notificações.');relationshipRows=r.rows;if(relationshipKind!=='all'&&!relationshipRows.some(x=>x.kind===relationshipKind))relationshipKind='all';if(page==='automations')render();return true}
 catch(err){notify(err.message);return false}finally{relationshipLoading=false}
}
async function relationshipPreview(rid){
 const epoch=workspaceEpoch;
 try{const r=await StudioCloud.relationship('preview',{id:rid});if(epoch!==workspaceEpoch||!state||!StudioCloud.hasSession())return;
 const text=r.message+'\n\nAcesse seu portal: '+new URL('./cliente.html',location.href).href;
 dialog('Preparar mensagem · '+r.label,'<p class="small muted">Revise a mensagem, abra o WhatsApp e envie. O sistema não confirma a entrega.</p><textarea id="relationship-message" rows="6">'+e(text)+'</textarea>'+whatsappDraftActions('relationship',rid)+check('confirmed','Confirmo que enviei manualmente.',false)+check('next','Preparar o próximo contato após registrar',false),async v=>{if(!v.confirmed)throw Error('Confirme somente após o envio.');await StudioCloud.relationship('sent',{id:rid,confirmed:true});close();notify('Envio manual registrado.');await loadRelationships();if(v.next)await nextWhatsApp()},'Registrar envio');
 }catch(err){notify(err.message)}
}
async function relationshipWhats(rid){
 const field=document.getElementById('relationship-message');if(!field)return;const epoch=workspaceEpoch;
 const target=window.open('about:blank','_blank');if(!target)return notify('Permita abrir uma nova aba para o WhatsApp.');target.opener=null;
 try{const r=await StudioCloud.relationship('preview',{id:rid});if(epoch!==workspaceEpoch||!/^\+55\d{10,11}$/.test(r.phone)||!field.isConnected||!StudioCloud.hasSession())throw Error('Contato indisponível.');target.location.href='https://wa.me/'+r.phone.slice(1)+'?text='+encodeURIComponent(field.value)}
 catch(err){target.close();notify(err.message)}
}
async function relationshipDismiss(rid){if(!window.confirm('Dispensar apenas o contato manual? O aviso no portal continuará visível.'))return;try{await StudioCloud.relationship('dismiss',{id:rid});await loadRelationships();notify('Contato dispensado.')}catch(err){notify(err.message)}}
function dailyReportSummary(row){
 const d=row.summary||{};
 return '<div class="grid kpis">'+kpi('Recebimentos',money(d.received),'Caixa pago','wallet')+kpi('Despesas pagas',money(d.paid),'Caixa pago','wallet')+kpi('Saldo líquido',money(d.balance),'Entradas menos saídas','chart')+kpi('Atendimentos concluídos',num(d.completed),'Na data de conclusão','calendar')+'</div>'+
 '<div class="listrow"><span>Receita bruta de serviços</span><strong>'+money(d.gross)+'</strong></div><div class="listrow"><span>Descontos concedidos</span><strong>'+money(d.discount)+'</strong></div><div class="listrow"><span>Receita líquida de serviços</span><strong>'+money(d.net_services)+'</strong></div><div class="listrow"><span>Recebimentos de cursos (já incluídos no caixa)</span><strong>'+money(d.course_received)+'</strong></div><div class="listrow"><span>Faltas / cancelamentos do dia</span><strong>'+num(d.no_show)+' / '+num(d.cancellations)+'</strong></div>'+
 table(['Forma de pagamento','Recebido','Pago'],(d.methods||[]).map(m=>[e(m.method),money(m.received),money(m.paid)]),'Nenhum pagamento registrado.',false)+'<p class="small muted">Versão '+e(row.source_version)+' · '+(row.automatic?'Geração automática':'Geração manual')+' · '+e(careTime(row.generated_at))+'</p>';
}
function dailyReportHealthPanel(data){
 const h=data?.health;if(!h)return '';
 const jobs=h.jobs||{},lastCheck=h.last_checked_at?Date.parse(h.last_checked_at):NaN;
 const recent=Number.isFinite(lastCheck)&&Date.now()-lastCheck<=30*60*1000;
 const warnings=[];
 if(data.email_enabled){
  if(!h.transport_enabled||!h.global_email_enabled)warnings.push('Envios gerais pausados.');
  if(!h.provider_configured)warnings.push('Provedor de e-mail não configurado.');
  else if(!recent)warnings.push('Sem verificação recente do transporte; consulte novamente ou verifique a integração.');
  if(Number(h.attempted_24h)>=Number(h.daily_cap))warnings.push('Limite preventivo de envios atingido nas últimas 24 horas.');
 }
 const statusLabels={succeeded:'Executado',failed:'Falha',running:'Em execução',starting:'Iniciando',connecting:'Conectando',sending:'Processando'};
 const jobRows=[['pintart-relationship-daily-report','Geração dos resumos'],['pintart-email-notifications','Processamento dos envios']].map(([key,label])=>{
  const j=jobs[key],status=!j?.active?'Inativo':!j.last_run_at?'Sem execução nas últimas 24h':statusLabels[j.last_status]||'Situação indisponível';
  if(!j?.active||!j.last_run_at||Number(j.failed_24h)>0)warnings.push(label+': '+(!j?.active?'rotina inativa':!j.last_run_at?'sem execução recente':num(j.failed_24h)+' falha(s) nas últimas 24h')+'.');
  return '<div class="listrow"><div><strong>'+e(label)+'</strong><p class="small muted">'+e(j?.last_run_at?careTime(j.last_run_at):'Sem registro de execução')+' · '+num(j?.succeeded_24h||0)+' conclusões / '+num(j?.failed_24h||0)+' falhas nas últimas 24h</p></div><strong>'+e(status)+'</strong></div>';
 }).join('');
 const transport=!h.transport_enabled||!h.global_email_enabled?'Pausado':!h.provider_configured?'Não configurado':recent?'Verificado recentemente':'Aguardando verificação';
 return panel('Acompanhamento do envio','O aceite do provedor não comprova recebimento na caixa de entrada.',(warnings.length?'<div class="callout info">'+warnings.map(w=>'<p>'+e(w)+'</p>').join('')+'</div>':'')+
 '<div class="listrow"><div><strong>Transporte de e-mail</strong><p class="small muted">Última verificação: '+e(h.last_checked_at?careTime(h.last_checked_at):'Sem registro')+'</p></div><strong>'+e(transport)+'</strong></div>'+
 '<div class="listrow"><span>Tentativas nas últimas 24h</span><strong>'+num(h.attempted_24h)+' / '+num(h.daily_cap)+'</strong></div>'+jobRows+
 '<p class="small muted">Uma reserva ainda não enviada pode aguardar até o fim do dia seguinte se houver novos horários ou interrupção técnica. Mensagens recusadas, incertas ou já aceitas não são reenviadas automaticamente.</p>');
}
function dailyHistoryPanel(data){
 const rows=data?.rows||[],total=data?.history_total??rows.length,limit=data?.history_limit||30,offset=data?.history_offset||0;
 const inputs='<div class="formgrid"><label class="field"><span>De</span><input id="daily-history-from" type="date" max="'+e(today)+'" value="'+e(dailyHistoryFrom)+'"></label><label class="field"><span>Até</span><input id="daily-history-to" type="date" max="'+e(today)+'" value="'+e(dailyHistoryTo)+'"></label></div><div class="actions">'+btn('Pesquisar','dailyHistorySearch','primary','calendar')+btn('Limpar filtros','dailyHistoryClear','smallbtn')+'</div>';
 const list=rows.length?rows.map(r=>{
  const event=(data.email_events||[]).find(x=>x.report_id===r.id),status=event?({accepted:'Aceito pelo provedor',failed:'Recusado',unknown:'Resultado incerto',queued:'Aguardando',sending:'Processando',skipped:'Não enviado'})[event.status]||'Indisponível':'';
  return '<div class="listrow"><div><strong>'+e(StudioAttendanceReport.date(r.report_date))+'</strong><p class="small muted">'+e(careTime(r.generated_at))+' · '+(r.automatic?'Automático':'Manual')+(r.pdf_available===true?' · PDF disponível':'')+'</p>'+(event?'<p class="small muted">E-mail: '+e(status)+(event.completed_at?' · '+e(careTime(event.completed_at)):'')+'</p>':'')+'</div>'+btn('Consultar','dailyDetail:'+r.id,'smallbtn')+'</div>';
 }).join(''):empty(data?'Nenhum resumo encontrado no período.':'Carregue o histórico.');
 const pages=data?'<div class="listrow"><span class="small muted">'+e(total?num(offset+1)+'–'+num(Math.min(offset+rows.length,total))+' de '+num(total)+' resumos':'0 resumos')+'</span><div class="actions">'+(offset>0?btn('Anterior','dailyHistoryPrev','smallbtn'):'')+(offset+limit<total?btn('Próxima','dailyHistoryNext','smallbtn'):'')+'</div></div>':'';
 return panel('Pesquisar resumos anteriores','Selecione um dia ou intervalo. O histórico mantém as gerações anteriores.',inputs+list+pages);
}
function dailyReportPanel(){
 const data=dailyReportData,latest=data?.latest??data?.rows?.[0];
 const progress=!data?.enabled?'Geração automática pausada.':data?.today_generated?(data.today_pending>0?'Já foi gerado um resumo; existem novos horários em aberto.':'Resumo de hoje gerado.'):data?.today_pending>0?'Aguardando '+num(data.today_pending)+' atendimento(s) em aberto.':data?.today_completed>0?'Atendimentos encerrados; aguardando o processamento do envio.':'Nenhum atendimento concluído hoje.';
 return panel('Resumo automático após o último atendimento','Sem horário fixo. Solicita o envio ao encerrar os horários do dia, pelo calendário de Brasília.',data?'<div class="listrow"><span>Geração automática</span><strong>'+e(data.enabled?'Ativa · ao encerrar o último atendimento':'Pausada')+'</strong></div>'+btn('Configurar geração automática','dailyConfig','smallbtn','settings')+'<p class="small muted">'+e(progress)+'</p>'+'<div class="listrow"><span>Envio do resumo por e-mail</span><strong>'+e(data.email_enabled?'Ativo · pintartesmalteriaa@gmail.com':'Pausado')+'</strong></div>'+btn('Configurar envio por e-mail','dailyEmailConfig','smallbtn','message')+(data.email_enabled?'<p class="small muted">PDF único e confidencial. Envio exclusivo ao e-mail oficial da Pintart, uma vez por dia. Se a solicitação imediata não for processada, o ciclo automático de 10 minutos continua como contingência.</p>':''):empty('Carregue a programação.'),btn('Atualizar','dailyRefresh','smallbtn'))+dailyReportHealthPanel(data)+
 (latest?panel('Último resumo · '+StudioAttendanceReport.date(latest.report_date),'Retrato da base no momento da geração. Para incorporar lançamentos posteriores, gere um novo resumo.',dailyReportSummary(latest),btn('Consultar','dailyDetail:'+latest.id,'smallbtn')):panel('Resumo diário','',empty('Nenhum resumo gerado ainda.')))+dailyHistoryPanel(data);
}
async function loadDailyReports(action='daily_list',args={}){
 if(dailyReportLoading||!state||!StudioCloud.hasSession())return;
 const epoch=workspaceEpoch,query={from:dailyHistoryFrom,to:dailyHistoryTo,offset:dailyHistoryOffset,...args};dailyReportLoading=true;
 try{const r=await StudioCloud.relationship(action,query);if(epoch!==workspaceEpoch||!state)return;dailyReportData=r;dailyHistoryFrom=query.from;dailyHistoryTo=query.to;dailyHistoryOffset=r.history_offset??query.offset;if(page==='finance'&&tab==='daily')render();return r}
 catch(err){notify(err.message);throw err}finally{dailyReportLoading=false}
}
function searchDailyHistory(clear=false){
 if(dailyReportLoading)return notify('Aguarde a consulta em andamento.');
 const from=clear?'':document.getElementById('daily-history-from')?.value||'',to=clear?'':document.getElementById('daily-history-to')?.value||'';
 if((from&&to&&from>to)||(from&&from>today)||(to&&to>today))return notify('Selecione um período válido.');
 return loadDailyReports('daily_list',{from,to,offset:0}).catch(()=>{});
}
function dailyHistoryPage(direction){
 const data=dailyReportData;if(!data||dailyReportLoading)return;
 const limit=data.history_limit||30,offset=Math.max(0,(data.history_offset||0)+direction*limit);
 if(offset>=(data.history_total||0))return;
 return loadDailyReports('daily_list',{offset}).catch(()=>{});
}
async function dailyDetail(id){
 if(!state||!StudioCloud.hasSession()||dailyReportLoading||financeLoading)return;
 const epoch=workspaceEpoch;dailyReportLoading=true;
 try{
  const result=await StudioCloud.relationship('daily_detail',{id});
  if(epoch!==workspaceEpoch||!state||!StudioCloud.hasSession()||page!=='finance'||tab!=='daily')return;
  const row=result.row,snapshot=result.snapshot;if(!row||row.id!==id)throw Error('Resumo não localizado.');
  const valid=snapshot&&snapshot.from===row.report_date&&snapshot.to===row.report_date&&snapshot.version===row.source_version;
  if(snapshot&&!valid)throw Error('O conteúdo histórico do PDF não corresponde ao resumo.');
  const detail=valid?'<h3>Detalhamento preservado</h3>'+attendancePreviewMarkup(snapshot):'<p class="small muted">Esta geração anterior preserva os totais, mas não possui cópia detalhada do PDF.</p>';
  dialog('Resumo diário · '+StudioAttendanceReport.date(row.report_date),dailyReportSummary(row)+detail,valid?async()=>{
   if(epoch!==workspaceEpoch||!StudioCloud.hasSession()||!state)throw Error('Entre novamente.');
   financeDownload(StudioAttendanceReport.build(snapshot),'application/pdf','pintart-resumo-diario-'+row.report_date+'.pdf');notify('PDF histórico preparado.');
  }:null,'Baixar PDF histórico');
 }catch(err){if(epoch===workspaceEpoch)notify(err.message)}finally{dailyReportLoading=false}
}
function dailyConfig(){if(!dailyReportData)return loadDailyReports().catch(()=>{});form('Resumo automático',check('enabled','Gerar ao encerrar o último atendimento do dia',dailyReportData.enabled)+'<p class="field full small muted">Sem horário fixo. Horários confirmados ou pendentes bloqueiam a geração até serem concluídos, cancelados ou marcados como falta. Dias sem atendimentos concluídos não geram envio automático.</p>',async v=>{await loadDailyReports('daily_config',{enabled:!!v.enabled});close();notify('Configuração salva.');});}
function dailyEmailConfig(){
 const data=dailyReportData;if(!data)return loadDailyReports().catch(()=>{});
 const recipient='pintartesmalteriaa@gmail.com';
 if(!(data.email_test_recipients||[]).includes(recipient)&&!data.email_enabled){notify('Primeiro conclua o teste no e-mail oficial da Pintart, na aba WhatsApp e automações.');return go('automations')}
 form('Envio do resumo diário','<div class="field full"><label>Destinatário exclusivo</label><strong>'+e(recipient)+'</strong></div>'+check('enabled','Enviar PDF após o encerramento do dia',data.email_enabled)+check('confirmed','Confirmo o destino exclusivo e o recebimento do teste.',false)+'<p class="field full small muted">Um único PDF confidencial com atendimentos concluídos, valores, formas de pagamento e recibos. Nenhum outro destinatário é permitido. A ativação exige teste aceito nos últimos sete dias.</p>',async v=>{if(v.enabled&&!v.confirmed)throw Error('Confirme o recebimento e o endereço.');await StudioCloud.emailTransport('daily',{enabled:!!v.enabled,recipient:recipient,confirmed:!!v.confirmed});await loadDailyReports();close();notify('Configuração de e-mail salva.');});
}
function dailyGenerate(){form('Gerar resumo do dia',field('date','Data',today,'date','required max="'+today+'"',true),async v=>{await loadDailyReports('daily_generate',{date:v.date});close();notify('Resumo gerado.');},'Gerar');}

function automationPanel(){
 const names={stock:'Estoque baixo',appointment:'Lembrete de atendimento',maintenance:'Manutenção',birthday:'Aniversário',cashback:'Cashback disponível'};
 const otherRows=automationRows?.filter(r=>r.kind!=='birthday');
 const rows=otherRows===undefined?empty('Atualize para consultar os alertas gerados pelo banco.'):otherRows.length?otherRows.map(r=>{
   const d=r.details||{};
   const detail=r.kind==='stock'?(d.reason||'')+' · '+num(d.visits)+' atendimentos estimados':r.kind==='appointment'?(r.service||'')+' · '+fmt(r.due_on)+' às '+(d.time||''):r.kind==='cashback'?'Saldo de '+money(d.balance):fmt(r.due_on);
   return '<div class="listrow"><div><strong>'+e(names[r.kind]||'Alerta')+' · '+e(r.label)+'</strong><p class="muted">'+e(detail)+'</p></div><div class="actions">'+btn('Marcar tratado','autoDone:'+r.id,'smallbtn')+btn('Dispensar','autoDismiss:'+r.id,'smallbtn')+'</div></div>';
 }).join(''):empty('Nenhum alerta pendente.');
 return panel('Alertas automáticos','Gerados diariamente no Supabase às 09h, horário de Brasília. Marcar tratado não significa envio ou pagamento.',rows,btn('Atualizar agora','autoRefresh','','calendar'));
}
async function loadAutomation(action='list',alertId){
 if(automationLoading||!StudioCloud.hasSession()||StudioCloud.isBlocked())return;
 if(StudioCloud.hasPending()){notify('Aguarde a sincronização antes de atualizar os alertas.');return}
 automationLoading=true;
 try{
   const result=await StudioCloud.automationTask(action,alertId);
   if(!StudioCloud.hasSession())return;
   automationRows=Array.isArray(result?.alerts)?result.alerts:[];
   try{emailStatus=await StudioCloud.emailStatus()}catch{emailStatus=null}
   if(page==='automations')render();
   await loadRelationships(action==='refresh'?'refresh':'list');
   if(action==='done'||action==='dismiss')notify('Alerta tratado.');
 }catch(err){notify(err.message)}finally{automationLoading=false}
}
function emailAutomationPanel(){
 const st=emailStatus,counts=st?.counts||{},states={accepted:'Aceito pelo provedor',failed:'Recusado pelo provedor',unknown:'Resultado incerto',queued:'Aguardando envio',sending:'Processando',skipped:'Expirado ou inelegível'};
 return panel('Notificações por e-mail','Confirmação, cancelamento, reagendamento, lembretes e manutenção com consentimento específico.',
 '<div class="callout '+(st?.configured?'info':'warning')+'"><strong>'+e(!st?'Status indisponível':st.configured?st.enabled?'Transmissão ativa':'Chave presente · transmissão comercial pausada':'Chave privada do Brevo ausente')+'</strong><p>'+e(st?.last_checked_at?'Última verificação: '+careTime(st.last_checked_at):'Aguardando verificação do serviço.')+'</p><p>Os lembretes respeitam as regras ativadas de atendimento e manutenção. Só habilite o envio após receber o e-mail de teste.</p></div>'+
 (st?'<div class="listrow"><span>Mensagens aceitas pelo provedor</span><b>'+e(counts.accepted||0)+'</b></div><div class="listrow"><span>Falhas ou situação incerta</span><b>'+e((counts.failed||0)+(counts.unknown||0))+'</b></div><div class="listrow"><span>Tentativas nas últimas 24h</span><b>'+e(st.attempted_today)+' / '+e(st.daily_cap)+'</b></div>':'')+
 '<div class="actions">'+(st?.configured?btn('Solicitar e-mail de teste','emailTest','smallbtn','message'):'')+(st?.enabled?btn('Pausar envio comercial','emailPause','smallbtn'):st?.configured&&st.test_accepted_recently?btn('Ativar envio comercial','emailEnable','primary'): '')+'</div>'+
 (st?.tests?.length?'<h3 class="section-title">Testes recentes</h3>'+st.tests.map(x=>'<div class="listrow"><div><strong>'+e(x.recipient)+'</strong><p class="small muted">'+e(careTime(x.created_at))+'</p></div><span>'+e(states[x.status]||x.status)+'</span></div>').join(''):'')+
 (st?.events?.length?'<h3 class="section-title">Notificações recentes</h3>'+st.events.map(x=>'<div class="listrow"><div><strong>'+e(x.label)+'</strong><p class="small muted">'+e(({confirmation:'Confirmação',cancellation:'Cancelamento',reschedule:'Reagendamento',reminder_24h:'Lembrete 24h',reminder_2h:'Lembrete 2h',academy_invite:'Convite de curso',maintenance_7d:'Manutenção 7 dias',maintenance_due:'Manutenção no dia',maintenance_3d:'Manutenção atrasada'})[x.kind]||x.kind)+' · '+e(careTime(x.created_at))+'</p></div><span>'+e(states[x.status]||x.status)+'</span></div>').join(''):'')+
 '<p class="muted small">Aceite do Brevo não comprova entrega. Não há reenvio automático de resultados incertos. WhatsApp continua manual.</p>',btn('Atualizar status','autoRefresh','smallbtn'));
}
function emailTestForm(){
 form('Teste de entrega por e-mail',field('recipient','E-mail de teste que você controla','','email','required maxlength="254"',true)+check('confirmed','Confirmo que controlo esse endereço e desejo receber um único teste.',false)+'<p class="small muted field full">Sem dados de clientes. O processamento ocorre no próximo ciclo de até 10 minutos; confira também o spam.</p>',async v=>{if(!v.confirmed)throw Error('Confirme o endereço de teste.');await StudioCloud.emailTransport('test',{recipient:v.recipient,confirmed:true});close();notify('Teste solicitado; aguarde o próximo ciclo.');await loadAutomation()},'Solicitar teste');
}
async function emailSetEnabled(enabled){
 if(enabled&&!window.confirm('Você recebeu o e-mail de teste na caixa de entrada e autoriza as notificações automáticas apenas às clientes que consentiram?'))return;
 try{await StudioCloud.emailTransport('config',{enabled});notify(enabled?'Envio comercial ativado.':'Envio comercial pausado.');await loadAutomation()}catch(err){notify(err.message)}
}
let whatsappQueueLoading=false;
function pendingWhatsApp(){
 const followups=(careRows||[]).filter(r=>r.status==='ready'&&r.record_status==='open'&&!r.manual_sent).map(r=>({kind:'care',id:r.id,when:r.due_at||r.due_on||'',label:r.label}));
 const notices=(relationshipRows||[]).filter(r=>relationshipState(r)==='pending').map(r=>({kind:'relationship',id:r.id,when:r.due_at||r.created_at||r.due_on||'',label:r.label}));
 const seen=new Set();
 return [...followups,...notices].filter(r=>{const key=r.kind+':'+r.id;if(seen.has(key))return false;seen.add(key);return true}).sort((a,b)=>String(a.when||'9999').localeCompare(String(b.when||'9999')));
}
function freeWhatsAppPanel(){
 const queue=pendingWhatsApp(),loaded=careRows!==null&&relationshipRows!==null;
 return panel('WhatsApp · modo gratuito','As tarefas e avisos são preparados automaticamente. Abra a conversa, confira o texto e confirme o envio no WhatsApp; nenhuma API paga ou cobrança é ativada.',
 '<div class="control-stack"><div class="summary"><strong>'+ (loaded?queue.length+' contato(s) pronto(s) para envio':'Consultar fila de contatos')+'</strong><p>'+ (loaded?(queue.length?'A fila inclui apenas contatos aptos a serem preparados. O consentimento é conferido novamente antes de abrir a conversa.':'Nenhum contato apto nesta consulta. Mensagens agendadas continuam no banco.'):'Atualize para reunir notificações e acompanhamentos.')+'</p></div><div class="actions">'+btn('Preparar próximo contato','whatsappNext','primary','message')+btn('Atualizar contatos','whatsappRefresh','smallbtn','clock')+'</div></div>');
}
async function refreshWhatsAppQueue(){
 if(whatsappQueueLoading||careLoading||relationshipLoading||automationLoading)return false;
 whatsappQueueLoading=true;const epoch=workspaceEpoch;
 try{if(!await loadRelationships('refresh')||epoch!==workspaceEpoch||!StudioCloud.hasSession())return false;if(!await refreshCare())return false;return epoch===workspaceEpoch&&StudioCloud.hasSession()&&careRows!==null&&relationshipRows!==null;}
 finally{whatsappQueueLoading=false;if(page==='automations'&&state)render()}
}
async function nextWhatsApp(refresh=true){
 if(refresh&&!await refreshWhatsAppQueue())return notify('Aguarde a atualização da fila e tente novamente.');
 const next=pendingWhatsApp()[0];if(!next)return notify('Nenhum contato pronto para envio neste momento.');
 return next.kind==='care'?carePreview(next.id):relationshipPreview(next.id);
}
function whatsappDraftActions(type,rid){
 return '<div class="actions">'+btn('Abrir WhatsApp',type+'Whats:'+rid,'primary','message')+btn('Copiar mensagem','whatsappCopy:'+type,'smallbtn')+'</div>';
}
async function copyWhatsAppDraft(type){
 if(!['care','relationship'].includes(type))return;
 const field=document.getElementById(type+'-message');if(!field)return;
 try{await navigator.clipboard.writeText(field.value);notify('Mensagem copiada.')}catch{field.focus();field.select();notify('Texto selecionado. Use copiar no navegador.')}
}
function automations(){return head('WhatsApp e automações','Configure réguas e mensagens para as clientes.',btn('Configurações','settingsPage','','settings'))+freeWhatsAppPanel()+emailAutomationPanel()+carePanel()+paymentFollowUpPanel()+automationPanel()+relationshipPanel()+'<div class="grid split">'+state.rules.map(r=>'<div class="card itemcard"><div style="display:flex;justify-content:space-between;align-items:center"><div class="tile-icon">'+icon('message')+'</div><button class="switch '+(r.on?'on':'')+'" aria-label="Ativar '+e(r.name)+'" aria-pressed="'+r.on+'" data-act="toggleRule:'+r.id+'"></button></div><h3>'+e(r.name)+'</h3><p>'+e(r.when)+'</p><div style="background:#f5f7f9;border-radius:7px;padding:13px;margin-top:13px;font-size:13px">'+e(r.text)+'</div><div class="actions">'+btn('Editar mensagem','rule:'+r.id,'smallbtn','edit')+'</div></div>').join('')+'</div>'}
function termTopicsForm(){
 form('Termo de compromisso',area('topics','Um tópico por linha (cada item deve ser aceito separadamente)',(state.settings.portalTermTopics||[]).join('\n'))+'<div class="callout info field full">Cadastre apenas políticas reais do estúdio. Alterações exigirão novo aceite dos tópicos modificados. Deixe vazio se ainda não houver termo definido.</div>',async v=>{
  const topics=String(v.topics||'').split(/\r?\n/).map(x=>x.trim()).filter(Boolean);
  if(topics.length>20||topics.some(x=>x.length<3||x.length>1000))throw Error('Use até 20 tópicos de 3 a 1.000 caracteres.');
  const draft=structuredClone(state);draft.settings.portalTermTopics=topics;await masterCommit(draft,'Termo atualizado.');
 });
}
async function portalAccepts(cid=''){
 try{const rows=await StudioCloud.portalReports('admin_acceptances',cid?{client_id:cid}:{});
 if(!state||!StudioCloud.hasSession())return;
 dialog('Histórico de ciência das clientes',table(['Cliente','Registro','Conteúdo','Aceite'],rows.map(x=>[e(x.name),e(x.content?.id==='studio-rules'&&x.kind==='term'?'Regras do estúdio':({term:'Termo',notice:'Comunicado',price:'Reajuste'}[x.kind]||x.kind)),e(x.content?.text||x.content?.service+' · '+fmt(x.content?.date)+' · '+money(x.content?.price)),e(new Date(x.accepted_at).toLocaleString('pt-BR',{timeZone:'America/Sao_Paulo'}))]),null,false)+'<p class="muted small">Últimos 250 registros; versões antigas são mantidas no banco.</p>',null);
 }catch(err){notify(err.message)}
}
function notices(){return head('Comunicados','Programe avisos de férias e informações para as clientes.',btn('Histórico de ciência','portalAccepts','','check')+archiveListButton('notices')+btn('Novo comunicado','notice','primary','plus'))+table(['Título','Início','Fim','Status',''],activeRows('notices').map(n=>[e(n.name)+(n.mandatory?'<small>Ciência obrigatória</small>':''),fmt(n.start),fmt(n.end),status(n.active?'Ativo':'Rascunho'),btn('Editar','notice:'+n.id,'smallbtn','edit')+archiveButton('notices',n.id)]))}
const costUnitMoney=n=>Number(n).toLocaleString('pt-BR',{style:'currency',currency:'BRL',minimumFractionDigits:2,maximumFractionDigits:4});
function costControl(){
 const book=StudioRules.costBook(state),visits=StudioRules.effectiveCostVisits(state),details=visits.map(v=>({v,d:StudioRules.costVisitDetails(state,v)}));
 const finished=details.filter(x=>x.d.total!==null),known=finished.reduce((n,x)=>n+x.d.total,0);
 const h=head('Consumo e custos','Controle gerencial privado. Registre o uso real de materiais, descartáveis, cortesias e brindes quando quiser.',btn('Novo produto / embalagem','costLot','primary','plus')+btn('Registrar consumo avulso','costVisit','','plus'));
 const tabs=tabbar([['','Produtos e rendimento'],['costVisits','Consumo por cliente']]);
 const k='<div class="grid kpis">'+kpi('Embalagens em uso',book.lots.filter(x=>!x.closedOn).length,'Controle de consumo manual','box')+kpi('Atendimentos registrados',visits.length,'Fichas concluídas e registros avulsos','users')+kpi('Custo médio por atendimento',finished.length?money(known/finished.length):'—',finished.length+' registro(s) com custo completo','cash','green')+kpi('Custos a apurar',details.length-finished.length,'Aguardando rendimento real','clock','nude')+'</div>';
 const hint='<div class="callout info">Os produtos registrados na ficha técnica de um atendimento concluído aparecem aqui automaticamente, uma vez por atendimento. Use o registro avulso somente para consumos fora da ficha, sem duplicar os lançamentos. Esses registros não alteram estoque físico, pagamentos, agenda ou o caixa. O valor de compra aqui é apenas referência para calcular custos; registre a despesa financeira uma única vez.</div>';
 if(tab==='costVisits')return h+tabs+k+hint+table(['Data','Cliente / procedimento','Itens','Custo apurado','Valor cobrado','Diferença parcial',''],details.filter(x=>match(x.v)).sort((a,b)=>b.v.date.localeCompare(a.v.date)).map(({v,d})=>[fmt(v.date,{day:'2-digit',month:'2-digit',year:'numeric'}),'<strong>'+e(v.client||'Sem referência')+'</strong><small>'+e(v.procedure||'')+' · '+(v.source==='technical'?'Ficha técnica':'Avulso')+'</small>',v.items.length,money(d.known)+(d.pending?'<small>'+d.pending+' item(ns) a apurar</small>':''),v.charge===null?'—':money(v.charge),d.balance===null?'—':money(d.balance),btn('Detalhar','costVisitDetail:'+v.id,'smallbtn')+(v.source==='technical'?btn('Abrir ficha','exam:'+v.appointment,'smallbtn','edit'):btn('Editar','costVisit:'+v.id,'smallbtn','edit'))]),'',true);
 return h+tabs+k+hint+table(['Produto / categoria','Quantidade','Custo da compra','Custo / unidade','Atendimentos','Custo médio / atendimento',''],book.lots.filter(match).map(l=>{const s=StudioRules.costLotStats(state,l);return ['<strong>'+e(l.name)+'</strong><small>'+e([l.brand,l.color,l.category].filter(Boolean).join(' · '))+(l.batch?'<small>Lote '+e(l.batch)+'</small>':'')+'</small><small>'+fmt(l.acquiredOn)+' · '+e(l.closedOn?'Encerrada':'Em uso')+'</small>',l.qty==null?'—':num(l.qty)+' '+e(l.unit),l.cost==null?'—':money(l.cost),s.unit===null?'A apurar':costUnitMoney(s.unit)+(l.unit?' / '+e(l.unit):''),s.visits+(l.closedOn?'':' registrado(s)')+(s.averageQty!==null?'<small>'+num(s.averageQty)+' '+e(l.unit)+'/atend.</small>':''),s.review?'<span class="negative">Revisar dados</span>':s.average===null?'A apurar':money(s.average),btn('Rastrear lote','costLotDetail:'+l.id,'smallbtn')+btn(l.closedOn?'Editar rendimento':'Encerrar uso','costClose:'+l.id,'smallbtn')+btn('Editar','costLot:'+l.id,'smallbtn','edit')]}),'',true);
}
function costLotForm(lid=''){
 const l=StudioRules.costBook(state).lots.find(x=>x.id===lid),d=l||{};
 form(l?'Editar produto / embalagem':'Novo produto / embalagem',field('name','Nome do produto',d.name||'','text','required maxlength="150"',true)+field('brand','Marca (opcional)',d.brand||'','text','maxlength="100"')+field('color','Cor / referência (opcional)',d.color||'','text','maxlength="100"')+field('batch','Número do lote (opcional)',d.batch||'','text','maxlength="100"')+field('supplier','Fornecedor / loja (opcional)',d.supplier||'','text','maxlength="150"')+field('category','Categoria (opcional, livre)',d.category||'','text','maxlength="100"')+field('unit','Unidade de medida (g, ml, un... opcional)',d.unit||'','text','maxlength="40"')+field('qty','Quantidade comprada (opcional)',d.qty??'','number','min="0.000001" step="any"')+field('cost','Valor pago (R$, opcional)',d.cost??'','number','min="0" step="0.01"')+field('acquiredOn','Data da compra (opcional)',d.acquiredOn||'','date','max="'+today+'"')+field('openedOn','Data da abertura (opcional)',d.openedOn||'','date','max="'+today+'"')+field('expiry','Validade (opcional)',d.expiry||'','date')+area('notes','Observações do produto / lote (opcional)',d.notes||'')+'<p class="muted field full">Cadastre somente o que souber. Sem quantidade ou preço, os cálculos ficam a apurar até você completar os dados. Nenhuma marca, cor ou produto é predefinido.</p>',async v=>{const draft=StudioRules.saveCostLot(state,v,{id,today,lotId:lid});await masterCommit(draft,'Produto de controle cadastrado.');});
}
function costCloseForm(lid){
 const l=StudioRules.costBook(state).lots.find(x=>x.id===lid);if(!l)return;
 const s=StudioRules.costLotStats(state,l);
 form('Rendimento real · '+l.name,'<div class="summary field full"><strong>'+(l.cost==null?'Preço a apurar':money(l.cost))+' · '+(l.qty==null?'Quantidade a apurar':num(l.qty)+' '+e(l.unit))+'</strong><p>'+s.uses+' uso(s) registrado(s) no controle.</p></div>'+field('closedOn','Data em que terminou o uso',l.closedOn||today,'date','required max="'+today+'" min="'+e(l.acquiredOn||'')+'"')+field('totalVisits','Total de atendimentos que este produto rendeu',l.totalVisits||s.uses||'','number','required min="'+Math.max(1,s.uses)+'" step="1"')+'<p class="muted field full">Pode informar o total real, mesmo que não tenha registrado cada cliente. O custo médio será o preço pago dividido pelo total de atendimentos. Usos não medidos serão estimados após o encerramento.</p>',async v=>{const draft=StudioRules.closeCostLot(state,lid,v,{today});await masterCommit(draft,'Rendimento salvo. Custo médio calculado.');});
}
function costLineFields(index,item={}){
 const lots=StudioRules.costBook(state).lots;
 return '<div class="formgrid field full cost-item-line">'+select('lot_'+index,'Produto utilizado',[['','Selecione'],...lots.map(l=>[l.id,[l.name,l.brand,l.color,l.batch?'Lote '+l.batch:'',l.qty==null?'':num(l.qty)+' '+l.unit,l.acquiredOn?fmt(l.acquiredOn):''].filter(Boolean).join(' · ')+(l.closedOn?' (encerrada)':'')])],item.lotId||'')+field('qty_'+index,'Quantidade utilizada (opcional)',item.qty??'','number','min="0.000001" step="any"')+field('occ_'+index,'Ocorrência observada neste uso (opcional)',item.occurrence||'','text','maxlength="500"',true)+'</div>';
}
function costVisitForm(vid=''){
 const book=StudioRules.costBook(state),v=book.visits.find(x=>x.id===vid);
 if(!book.lots.length){notify('Cadastre ao menos um produto / embalagem de controle.');return costLotForm();}
 const items=v?.items||[{},{}];
 const fields=field('date','Data do atendimento',v?.date||today,'date','required max="'+today+'"')+field('client','Cliente (referência interna, opcional)',v?.client||'','text','maxlength="150"')+field('procedure','Procedimento (opcional)',v?.procedure||'','text','maxlength="150"')+field('charge','Valor cobrado (R$, opcional)',v?.charge??'','number','min="0" step="0.01"')+'<p class="muted field full">Use o registro avulso apenas quando não lançar os materiais na ficha técnica do atendimento. Informe a quantidade em g, ml ou unidades se souber. Se não souber, deixe em branco para apurar a média quando o produto terminar.</p><div id="cost-use-items" class="field full">'+items.map((x,i)=>costLineFields(i,x)).join('')+'</div><div class="field full">'+btn('Adicionar outro produto','costAddLine','smallbtn','plus')+'</div>'+area('notes','Observações privadas',v?.notes||'');
 form(v?'Editar consumo':'Registrar consumo por atendimento',fields,async input=>{const rows=Object.keys(input).filter(k=>/^lot_\d+$/.test(k)).map(k=>({lotId:input[k],qty:input[k.replace('lot_','qty_')],occurrence:input[k.replace('lot_','occ_')]}));if(rows.some(x=>!x.lotId&&(String(x.qty||'').trim()||String(x.occurrence||'').trim())))throw Error('Selecione o produto correspondente à quantidade.');const draft=StudioRules.saveCostVisit(state,{...input,items:rows.filter(x=>x.lotId)},{id,today,visitId:vid});await masterCommit(draft,'Consumo privado salvo.');});
}
function costAddLine(){
 const wrap=document.getElementById('cost-use-items');if(!wrap)return;const count=wrap.querySelectorAll('.cost-item-line').length;if(count>=100)return notify('Máximo de 100 itens por registro.');wrap.insertAdjacentHTML('beforeend',costLineFields(count));
}
function costVisitDetail(vid){
 const v=StudioRules.effectiveCostVisits(state).find(x=>x.id===vid);if(!v)return;const d=StudioRules.costVisitDetails(state,v);
 dialog('Consumo · '+(v.client||'Registro privado'),'<div class="summary"><strong>'+fmt(v.date)+' · '+e(v.procedure||'Atendimento')+'</strong><p>Custo apurado: '+money(d.known)+(d.pending?' · '+d.pending+' item(ns) a apurar':'')+'</p>'+(v.charge!==null?'<p>Valor cobrado: '+money(v.charge)+(d.balance!==null?' · Diferença antes de outros custos: '+money(d.balance):'')+'</p>':'')+'</div>'+d.rows.map(x=>'<div class="listrow"><div><strong>'+e(x.name)+'</strong><p class="muted small">'+e([x.category,x.stage,x.brand,x.color,x.batch?'Lote '+x.batch:''].filter(Boolean).join(' · '))+' · '+(x.qty===null?'Uso sem medição':num(x.qty)+' '+e(x.unit))+'</p>'+(x.occurrence?'<p class="small">Ocorrência: '+e(x.occurrence)+'</p>':'')+'</div><b>'+(x.cost===null?'A apurar':money(x.cost)+(x.qty===null?' (estimado)':''))+'</b></div>').join('')+(v.notes?'<p>'+e(v.notes)+'</p>':'')+'<div class="actions">'+(v.source==='technical'?btn('Abrir ficha técnica','exam:'+v.appointment,'smallbtn','edit'):btn('Editar consumo','costVisit:'+v.id,'smallbtn','edit'))+'</div>',null);
}

function costLotDetail(lid){
 const trace=StudioRules.traceCostLot(state,lid),l=trace.lot;if(!l)return;
 const used=trace.uses.sort((a,b)=>b.visit.date.localeCompare(a.visit.date)),incidents=used.filter(x=>x.item.occurrence).length,visitCount=new Set(used.map(x=>x.visit.id)).size;
 dialog('Rastreabilidade · '+l.name,'<div class="summary"><strong>'+e([l.brand,l.color,l.batch?'Lote '+l.batch:'Lote não informado'].filter(Boolean).join(' · '))+'</strong><p>'+trace.lots.length+' embalagem(ns) · '+visitCount+' atendimento(s) registrado(s) · '+incidents+' ocorrência(s) anotada(s)</p></div><h3>Embalagens rastreadas</h3>'+trace.lots.map(x=>'<div class="listrow"><div><strong>'+e(x.supplier||'Fornecedor não informado')+'</strong><p class="muted small">Compra '+fmt(x.acquiredOn)+' · abertura '+fmt(x.openedOn)+' · validade '+fmt(x.expiry)+'</p>'+(x.notes?'<p>'+e(x.notes)+'</p>':'')+'</div>'+btn('Editar','costLot:'+x.id,'smallbtn','edit')+'</div>').join('')+'<h3>Histórico de usos registrados</h3><p class="muted small">Agrupa embalagens com o mesmo produto, marca, cor e número de lote informados. Sem lote, mostra somente a embalagem selecionada. Uma ocorrência não comprova que o produto causou o problema.</p>'+(used.length?used.map(({visit:v,item:i,lot:x})=>'<div class="listrow"><div><strong>'+e(v.client||'Sem referência')+'</strong><p class="small muted">'+fmt(v.date)+' · '+e(v.procedure||'Atendimento')+' · '+e(x.supplier||'Fornecedor não informado')+'</p>'+(i.occurrence?'<p class="small">Ocorrência: '+e(i.occurrence)+'</p>':'')+'</div>'+btn('Detalhar consumo','costVisitDetail:'+v.id,'smallbtn')+'</div>').join(''):empty('Nenhum uso registrado.')),null);
}
function settingsFields(section='all'){let s=state.settings;let a=section==='agenda';return '<div class="grid split">'+panel('Agenda inteligente','Janelas de abertura, horários e prioridade','<div class="listrow company-detail-row"><span>Horários por dia</span><strong>'+e(weekHoursSummary(s))+'</strong></div><div class="listrow"><span>Abertura da agenda</span><strong>Por mês</strong></div><div class="listrow"><span>Meta de recorrentes</span><strong>'+e(s.priority)+'% da capacidade diária</strong></div><div class="switchrow"><span><strong>Preferência no portal</strong><small>Libera novas clientes ao atingir a meta ou até '+e(s.priorityReleaseDays)+' dias antes.</small></span><button class="switch '+(s.portalPriority?'on':'')+'" aria-label="Preferência no portal" aria-pressed="'+s.portalPriority+'" data-act="toggle:portalPriority"></button></div><div class="listrow"><span>Oferta da lista de espera</span><strong>'+s.waitMinutes+' min</strong></div><div class="actions" style="margin-top:15px">'+btn('Editar regras','agendaSettings','','edit')+'</div>')+panel('Políticas de atendimento','Pagamento individual e fidelidade','<div class="listrow"><span>Falta sem aviso</span><strong>Red flag · 100% antecipado</strong></div><div class="listrow"><span>Novo alongamento</span><strong>Mínimo 50% · confirmação em 48h</strong></div><p class="small muted">Altere a classificação e o percentual individual no perfil de cada cliente.</p><div class="listrow"><span>Sinal Pix opcional</span><strong>'+s.signal+'%</strong></div><div class="actions" style="margin-top:15px">'+btn('Editar parâmetros','policy','','edit')+'</div>')+(a?'':panel('Preferências do portal','Ativação de módulos e fidelidade',['group','publicOpen','shop','loyalty','portalPix','portalWait','portalCashback'].map((k,i)=>'<div class="switchrow"><span><strong>'+['Agrupamento de horários','Agendamento no portal','Vitrine pública','Fidelidade','Pix do sinal no portal','Lista de espera no portal','Resgate de cashback no portal'][i]+'</strong></span><button class="switch '+(s[k]?'on':'')+'" aria-label="'+['Agrupamento','Agendamento','Vitrine','Fidelidade','Pix do sinal no portal','Lista de espera no portal','Resgate de cashback no portal'][i]+'" aria-pressed="'+s[k]+'" data-act="toggle:'+k+'"></button></div>').join(''))+panel('Integrações','Estado desta versão','<div class="listrow"><span>Banco de dados (Supabase)</span>'+status(StudioCloud.hasSession()?'Ativo':'Não conectado')+'</div><div class="listrow"><span>WhatsApp / OTP</span>'+status('Não conectado')+'</div><div class="listrow"><span>Pix estático</span>'+status(s.pix&&s.pixName&&s.pixCity?'Configurado':'Não configurado')+'</div><div class="listrow"><span>Conciliação bancária e emissão fiscal</span>'+status('Não conectado')+'</div><div class="callout">Os dados ficam no Supabase. Ambiente de homologação: não utilize dados reais até a validação.</div>') )+'</div>'}
function changePolicyForm(){form('Prazo geral de cancelamento e reagendamento',field('hours','Antecedência em horas',state.settings.cancelNoticeHours??24,'number','min="0" max="8760" step="1" required'),async v=>{const draft=structuredClone(state);draft.settings.cancelNoticeHours=StudioRules.number(v.hours,'Antecedência',0,8760,true);await masterCommit(draft,'Prazo geral atualizado.');});}
function settings(){return head('Configurações','Personalize as regras de operação e os módulos do estúdio.',btn('Cadastros arquivados','archiveList','smallbtn'))+settingsFields()+panel('Cancelamento e reagendamento','Antecedência geral: '+e(state.settings.cancelNoticeHours??24)+' horas. Cada cliente pode ter um prazo próprio.',btn('Editar prazo geral','changePolicyForm','smallbtn','edit'))+panel('Segurança da conta','Autenticação em dois fatores · gratuita','<p class="muted">Adicione um aplicativo autenticador. Depois de confirmar a ativação, o banco exige o segundo fator. A sessão lembrada deste navegador dura até 30 dias a partir da verificação. Para voltar sem código, feche a aba sem encerrar a sessão e utilize sempre o mesmo endereço e navegador. Use Bloquear painel para voltar com a senha. Sair e esquecer revoga a sessão. Cadastre um segundo dispositivo ou guarde a recuperação do seu autenticador em segurança.</p>'+((StudioCloud.rememberedUntil?.()||0)>0?'<p class="small"><strong>Navegador lembrado até '+e(new Date(StudioCloud.rememberedUntil()*1000).toLocaleString('pt-BR',{timeZone:'America/Sao_Paulo'}))+'</strong></p>':'<p class="small muted">Este navegador não está com sessão lembrada.</p>')+'<div class="actions" style="margin-top:14px">'+btn('Gerenciar autenticação em dois fatores','mfaSettings','primary','settings')+'</div>')+panel('Cópia de segurança','Proteção de dados · sem custos adicionais','<p class="muted">Baixe uma cópia operacional criptografada: gestão, solicitações do portal, lista de espera, vínculos de clientes e auditorias. Exige o segundo fator. Guarde o arquivo em outro dispositivo ou armazenamento privado e mantenha a senha separada. Faça uma cópia após dias de atendimento e confira se consegue abri-la.</p><div class="actions" style="margin-top:14px">'+btn('Gerar backup protegido','backupCloud','primary','download') +btn('Verificar arquivo','backupVerify')+btn('Conferir com o banco','backupCompare')+'</div><p class="small muted" style="margin-top:12px">Não inclui senhas, tokens, autenticadores, contas Auth nem arquivos externos. Verificar e comparar não alteram o banco; a restauração ainda é administrativa e deve ser ensaiada em ambiente separado.</p>')}
const officialCustomerPortal='https://pintart-esmalteria.pintartesmalteriaa.workers.dev/studio/cliente.html';
const publicBioUrl=new URL('./bio.html',officialCustomerPortal).href;
const customerPortalMessage='Olá! Acesse o portal da Pintart Esmalteria para consultar serviços, horários e agendar seu atendimento: ';
function portalShare(){
 const s=state.settings,open=!!s.publicOpen,url=e(officialCustomerPortal);
 const qr=()=>{try{if(typeof qrcode!=='function')return '';const code=qrcode(0,'M');code.addData(officialCustomerPortal);code.make();return '<img class="portal-share-qr" src="'+e(code.createDataURL(4,12))+'" alt="QR Code do portal da cliente">'}catch{return ''}};
 const shortcuts=[
  ['Detalhes do perfil','Nome, contato e identidade do estúdio.',pageBtn('Abrir perfil','profile','','profile')],
  ['Configurações da agenda','Abertura de meses, prioridade e políticas.',pageBtn('Abrir agenda','agenda','','calendar')],
  ['Serviços disponíveis','Catálogo, valores, duração e disponibilidade.',pageBtn('Editar serviços','services','','palette')],
  ['Expediente','Dias, horários e intervalos de atendimento.',btn('Editar expediente','businessHours','','clock')],
  ['Períodos indisponíveis','Registre compromissos e bloqueios.',btn('Bloquear horário','agendaBlock','','clock')],
  ['Dias e horários específicos','Cadastre uma exceção ao expediente.',btn('Liberar horário','agendaException','','calendar')],
  ['Regras e apresentação','Textos, fotos e orientações do portal.',pageBtn('Editar apresentação','portalEditor','','edit')],
  ['Acesso das clientes','Consulte cadastros e permissões de acesso.',pageBtn('Gerenciar acesso','launch','','users')]
 ];
 return head('Portal da cliente','Gerencie a divulgação e o agendamento online.')+
 '<div class="portal-management-tabs">'+tabbar([['','Agendamento online'],['bio','Página de bio']])+'</div>'+
 (tab==='bio'?
 panel('Página de bio pública','Divulgue o estúdio sem exigir login. Os agendamentos continuam protegidos no portal.',
 '<div class="portal-bio-preview"><div class="portal-bio-identity"><img src="./logo-pintart.webp" alt="Logo Pintart"><h3>Bio da Pintart</h3><p>Personalize a foto, apresentação, WhatsApp, Instagram e endereço. Somente os campos que você salvar e publicar ficarão acessíveis ao público.</p></div><a class="btn primary" href="./bio.html" target="_blank" rel="noopener noreferrer">Abrir página pública</a></div>'+
 '<div class="actions portal-share-actions">'+btn('Editar e publicar bio','publicBioEdit','primary','edit')+btn('Copiar link da bio','publicBioCopy','','copy')+btn('Compartilhar bio','publicBioShare','','external')+'</div>')+
 panel('Link para divulgação','Compartilhe no Instagram, WhatsApp ou cartão de visitas.',
 '<div class="field"><label for="portalShareUrl">Endereço da página pública</label><input type="url" id="portalShareUrl" value="'+e(publicBioUrl)+'" readonly autocomplete="off" spellcheck="false"></div>'):
 panel('Agendamento online','O mesmo endereço pode ser enviado a todas as clientes.',
 '<div class="portal-share-link"><div class="portal-share-main"><span class="portal-open-status '+(open?'is-open':'is-closed')+'">'+(open?'Reservas abertas conforme a agenda':'Reservas fechadas para novos horários')+'</span><div class="field"><label for="portalShareUrl">Endereço do portal</label><input type="url" id="portalShareUrl" value="'+url+'" readonly autocomplete="off" spellcheck="false"></div></div>'+qr()+'</div>'+
 '<div class="actions portal-share-actions">'+btn('Copiar link','copyCustomerPortal','primary','copy')+btn('Compartilhar','shareCustomerPortal','','external')+
 '<a class="btn" href="https://wa.me/?text='+encodeURIComponent(customerPortalMessage+officialCustomerPortal)+'" target="_blank" rel="noopener noreferrer">'+icon('message')+' WhatsApp</a>'+
 '<a class="btn" href="'+url+'" target="_blank" rel="noopener noreferrer">'+icon('external')+' Abrir portal</a></div>')+
 panel('Configurações do agendamento','', '<div class="portal-shortcuts">'+shortcuts.map(([title,description,action])=>'<article class="portal-shortcut"><div><h3>'+e(title)+'</h3><p>'+e(description)+'</p></div>'+action+'</article>').join('')+'</div>'));
}
async function publicBioEdit(){
 try{
  const b=await StudioCloud.publicBio();
  const fields=field('title','Nome público',b.title,'text','required maxlength="100"',true)+field('subtitle','Frase de apresentação',b.subtitle,'text','maxlength="240"',true)+area('about','Sobre o estúdio',b.about)+photoField('photo','Foto pública (HTTPS)',b.photo)+field('whatsapp','WhatsApp público (inclua +55 e DDD)',b.whatsapp,'tel','maxlength="30"')+field('instagram','Instagram (sem @)',b.instagram,'text','maxlength="31"')+area('address','Endereço público',b.address)+select('theme','Cor de fundo',[['nude','Nude Pintart'],['navy','Azul Pintart'],['rose','Rosé']],b.theme,true)+select('published','Visibilidade',[['true','Publicar na internet'],['false','Salvar e retirar do ar']],String(b.published),true)+'<div class="callout info field full">Apenas preencha contatos comerciais que deseja divulgar. Os dados de clientes não são utilizados nesta página.</div>';
  form('Editar bio pública',fields,async v=>{
   const data={...v,revision:b.revision,published:v.published==='true',title:String(v.title||'').trim(),subtitle:String(v.subtitle||'').trim(),about:String(v.about||'').trim(),photo:String(v.photo||'').trim(),whatsapp:String(v.whatsapp||'').replace(/\D/g,''),instagram:String(v.instagram||'').trim().replace(/^@/,''),address:String(v.address||'').trim()};
   if(!data.title||data.title.length>100||data.subtitle.length>240||data.about.length>1000||data.address.length>400)throw Error('Confira os limites dos textos.');
   if(data.photo&&!publicHttps(data.photo))throw Error('Informe uma foto HTTPS válida.');
   if(data.whatsapp&&!/^55\d{10,11}$/.test(data.whatsapp))throw Error('Informe o WhatsApp com +55, DDD e número.');
   if(data.instagram&&!/^[A-Za-z0-9_.]{1,30}$/.test(data.instagram))throw Error('Informe somente o nome de usuário do Instagram.');
   await StudioCloud.publicBio('save',data);close();render();notify(data.published?'Bio publicada.':'Bio retirada do ar.');
  },'Salvar alterações');bindPhotoUploads();
 }catch(err){notify(err.message);}
}
async function sharePublicBio(){
 try{if(navigator.share){await navigator.share({title:'Pintart Esmalteria',url:publicBioUrl});return;}}catch(err){if(err?.name==='AbortError')return;}
 await copyCustomerPortal(publicBioUrl);
}
async function copyCustomerPortal(url=officialCustomerPortal){
 try{await navigator.clipboard.writeText(url);notify('Link do portal copiado.');return true}catch{}
 const input=document.getElementById('portalShareUrl');
 if(!input)return false;
 input.focus();input.select();try{input.setSelectionRange(0,input.value.length)}catch{}
 let copied=false;try{copied=document.execCommand('copy')}catch{}
 notify(copied?'Link do portal copiado.':'Link selecionado. Use a opção Copiar do navegador.');
 return copied;
}
async function shareCustomerPortal(){
 if(typeof navigator.share==='function'){
  try{await navigator.share({title:'Pintart Esmalteria',text:'Acesse o portal da cliente da Pintart Esmalteria.',url:officialCustomerPortal});return}
  catch(err){if(err?.name==='AbortError')return}
 }
 const copied=await copyCustomerPortal();
 if(copied)notify('Link copiado. Cole na conversa ou use o botão WhatsApp.');
}
function portalEditor(){
 const s=state.settings;
 const preview='<div class="callout info"><strong>'+e(s.portalTitle)+'</strong><p>'+e(s.portalSubtitle)+'</p></div>'+ (publicHttps(s.portalCover)?'<img class="editorial-preview" src="'+e(publicHttps(s.portalCover))+'" alt="Foto de capa">':'');
 return head('Aparência e regras','Edite a apresentação, identidade visual e regras do site das clientes.',pageBtn('Link do portal','portalShare','','external')+btn('Editar conteúdo','portalEditorForm','primary','edit'))+
 panel('Apresentação e fotos','Conteúdo publicado na área da cliente. Envie novas imagens ou altere os textos quando desejar.','<img class="portal-editor-logo" src="'+e(publicHttps(s.portalLogo)||'./logo-pintart.webp')+'" alt="Logo do estúdio">'+preview+ '<p class="muted">'+e(s.portalAbout||'Apresentação não cadastrada.')+'</p>',btn('Editar','portalEditorForm','smallbtn','edit'))+
 panel('Sobre o estúdio','Informações exibidas somente para as clientes que entrarem no portal.',studioPublicDetails(s),btn('Editar informações','portalDetailsForm','smallbtn','edit'))+
 panel('Regras do estúdio','Exibidas em uma aba exclusiva no portal.',s.portalRules?'<p style="white-space:pre-wrap">'+e(s.portalRules)+'</p>':empty('Nenhuma regra publicada.'),btn('Editar regras','portalRulesForm','smallbtn','edit'))+
 panel('Termo de compromisso','Cada tópico exige confirmação individual no cadastro ou antes do próximo agendamento.',(s.portalTermTopics||[]).length?'<ol>'+(s.portalTermTopics||[]).map(t=>'<li>'+e(t)+'</li>').join('')+'</ol>':empty('Nenhum termo cadastrado.'),btn('Editar tópicos','termTopics','smallbtn','edit')+btn('Histórico de ciência','portalAccepts','smallbtn','check'))+
 panel('Conteúdo complementar','Ative ou desative os itens manualmente. Somente itens publicados serão exibidos.', '<div class="actions">'+pageBtn('Comunicados','notices')+pageBtn('Álbum de inspirações','gallery')+pageBtn('Vitrine','store')+pageBtn('Cursos','courses')+pageBtn('Perfil e contato','profile')+'<a class="btn" href="./cliente.html" target="_blank" rel="noopener noreferrer">Abrir área da cliente</a></div>');
}
function studioPublicDetails(s){
 return [['Endereço',s.portalAddress||'Não informado'],['Chave Pix no portal',s.portalShowPix===false?'Oculta':PintartPhone.displayPix(s.pix)||'Não cadastrada'],['Informações adicionais',s.portalAdditional||'Não informadas']].map(([label,value])=>'<div class="listrow company-detail-row"><span>'+e(label)+'</span><strong style="white-space:pre-wrap;overflow-wrap:anywhere">'+e(value)+'</strong></div>').join('');
}
function portalDetailsForm(){
 const s=state.settings;
 const fields=area('portalAddress','Endereço do estúdio (rua, número, bairro, cidade e CEP)',s.portalAddress)+area('portalAdditional','Informações adicionais (estacionamento, acesso, orientações etc.)',s.portalAdditional)+select('portalShowPix','Exibir a chave Pix cadastrada para as clientes?',[['true','Sim, exibir'],['false','Não, ocultar']],String(s.portalShowPix!==false),true)+'<div class="callout info field full">Chave atual: '+e(PintartPhone.displayPix(s.pix)||'Não cadastrada')+'. Para alterá-la, abra Perfil e contato. Mostrar a chave não ativa o sinal ou confirma pagamentos. Evite publicar dados pessoais que não deseja compartilhar.</div>';
 form('Editar informações do estúdio',fields,v=>{
  for(const [key,max] of Object.entries({portalAddress:600,portalAdditional:4000})){const value=String(v[key]||'').trim();if(value.length>max)throw Error('O conteúdo ultrapassa '+max+' caracteres.');}
  s.portalAddress=String(v.portalAddress||'').trim();s.portalAdditional=String(v.portalAdditional||'').trim();s.portalShowPix=v.portalShowPix==='true';
  save();close();render();notify('Informações do estúdio atualizadas.');
 });
}
function portalEditorForm(rulesOnly=false){
 const s=state.settings;
 const fields=rulesOnly?area('portalRules','Regras do estúdio (use # Título em uma linha para criar cada categoria)',s.portalRules)+'<p class="callout info field full">Ao publicar regras, a cliente deverá confirmar a ciência da versão atual. Se você alterar o conteúdo, será solicitada uma nova ciência, mantendo o histórico anterior.</p>':
 field('portalTitle','Título principal',s.portalTitle,'text','required maxlength="150"',true)+area('portalSubtitle','Subtítulo',s.portalSubtitle)+area('portalAbout','Apresentação do estúdio',s.portalAbout)+photoField('portalLogo','Link do logotipo',s.portalLogo)+photoField('portalCover','Link da imagem de capa',s.portalCover);
 form(rulesOnly?'Editar regras do portal':'Editar apresentação e imagens',fields,v=>{
  const limits={portalTitle:150,portalSubtitle:600,portalAbout:4000,portalRules:12000,portalLogo:2000,portalCover:2000};
  for(const [k,value] of Object.entries(v)){if(!limits[k])continue;if(String(value).length>limits[k])throw Error('O conteúdo ultrapassa o limite de '+limits[k]+' caracteres.');if(['portalLogo','portalCover'].includes(k)&&value&&!publicHttps(value))throw Error('Use um endereço HTTPS válido para a foto.');}
  for(const k of Object.keys(limits))if(Object.hasOwn(v,k))s[k]=String(v[k]).trim();
  save();close();render();notify('Conteúdo atualizado.');
 });
 if(!rulesOnly)bindPhotoUploads();
}
function profile(){let s=state.settings;return head('Perfil da empresa','Identidade, contato e informações do estúdio.',btn('Editar informações do portal','portalDetailsForm','','edit')+btn('Editar horário','businessHours','','clock')+btn('Editar perfil','profile','primary','edit'))+panel('Dados do estúdio','Dados administrativos e informações do portal','<div class="company-identity"><img src="'+e(publicHttps(s.portalLogo)||'./logo-pintart.webp')+'" alt="Logo do estúdio"><div><h2>'+e(s.studio.toUpperCase())+'</h2><p class="muted">Nail studio · '+e(s.professional)+'</p></div></div>'+[['Profissional',s.professional],['WhatsApp',PintartPhone.displayPhone(s.phone)],['E-mail',s.email],['Chave Pix',PintartPhone.displayPix(s.pix)||'Não configurada'],['Banco Pix',s.pixBank||'Banco Itaú Unibanco S.A.'],['Endereço',s.portalAddress||'Não informado'],['Horários por dia',weekHoursSummary(s)]].map(([l,v])=>'<div class="listrow company-detail-row"><span>'+l+'</span><strong>'+e(v||'—')+'</strong></div>').join(''))}
function portal(){let s=state.settings;return '<div class="portal"><div class="portalheader"><span class="wordmark" style="color:var(--navy)">'+e(s.studio.toUpperCase())+'</span>'+pageBtn('Voltar ao painel','dashboard','','dashboard')+' <a class="btn primary" href="./cliente.html" target="_blank" rel="noopener noreferrer">Área da cliente</a></div><div class="callout info">Prévia do catálogo. O portal permite solicitações de clientes cadastradas com telefone e data de nascimento, conforme as regras e a aprovação da profissional.</div><section class="portalhero"><h1>Seu tempo, seu cuidado.</h1><p>Conheça os procedimentos de '+e(s.studio)+'.</p></section><h2 style="margin-bottom:15px">Procedimentos</h2><div class="grid three">'+state.services.filter(x=>x.active).map(x=>'<div class="card itemcard"><div class="tile-icon">'+icon('palette')+'</div><h3>'+e(x.name)+'</h3><p>'+x.duration+' min · '+e(x.cat)+'</p><div class="kpi-val">'+money(x.price)+'</div></div>').join('')+'</div></div>'}
let portalEventRows=[],portalWaitRows=null,portalRows=null,portalLoading=false,portalRowsError='',portalWaitError='';
function portalDepositDescription(r){
 if(!r.payment_required)return '';
 const expiry=r.payment_expires_at?new Date(r.payment_expires_at).toLocaleString('pt-BR',{timeZone:'America/Sao_Paulo',dateStyle:'short',timeStyle:'short'}):'Sem expiração automática';
 return '<div class="callout info"><strong>'+e(r.payment_claimed?'Pix informado · conferir extrato':'Aguardando pagamento da cliente')+'</strong><p>'+money(r.payment_amount)+' ('+num(r.payment_percent)+'%) · '+e(expiry)+'</p></div>';
}
function portalRequests(){
  const actions=btn('Solicitações especiais','specialRequests','primary','calendar')+btn('Regras de aprovação','serviceApproval','','settings')+btn('Atualizar solicitações','portalRefresh','','calendar');
  const kindLabel={cancel:'Cancelamento',reschedule:'Reagendamento',cashback:'Resgate de cashback'};
  const rows=portalRows===null?'<div class="empty">Atualize para consultar as solicitações.</div>':portalRows.length?portalRows.map(r=>'<div class="listrow"><div><strong>'+e(kindLabel[r.kind]||((portalWaitRows||[]).some(w=>w.request_id===r.id)?'Horário aceito da fila de espera':'Nova reserva'))+' · '+e(r.client)+'</strong><p>'+e(r.service)+' · '+fmt(r.date)+' às '+e(r.time)+'</p>'+(r.inspiration_title?'<p>Inspiração: '+e(r.inspiration_title)+'</p>':'')+addonSummary(r.addons)+(r.reminder_text?'<p class="small muted">Lembrete confirmado: '+e(r.reminder_text)+'</p>':'')+(r.kind==='reschedule'?'<p class="muted">Anterior: '+fmt(r.old_date)+' às '+e(r.old_time)+'</p>':'')+'<small>'+num(r.duration)+' min · '+money(r.price)+(r.requires_review&&!r.payment_required?' · Rever política de faltas/sinal':'')+(r.signal_received>0?' · Sinal recebido: '+money(r.signal_received):'')+(r.kind==='cashback'?' · Desconto solicitado: '+money(r.amount):'')+'</small>'+portalDepositDescription(r)+(r.kind==='cancel'&&r.signal_received>0?'<p class="negative small">Registre o estorno integral no atendimento antes de aprovar.</p>':'')+'</div><div class="actions">'+(r.appointment_id?btn('Ver atendimento','appointment'+':'+r.appointment_id,'smallbtn'):'')+(r.payment_required&&!r.payment_claimed?'':btn(r.payment_required?'Conferir Pix e confirmar':(portalWaitRows||[]).some(w=>w.request_id===r.id)?'Confirmar na agenda':'Aprovar','portalApprove:'+r.id,'primary smallbtn'))+btn('Recusar','portalReject:'+r.id,'smallbtn danger')+'</div></div>').join(''):empty('Nenhuma solicitação pendente.');
  return head('Solicitações do portal','Analise reservas, reagendamentos, cancelamentos e resgates de cashback.',actions)+
    '<div class="callout info">Agendamento direto é a regra. Exceções de aprovação configuradas por serviço aparecem aqui. Se houver sinal obrigatório, a reserva exige conferência do pagamento. Reagendamentos preservam o histórico e o sinal. Clientes convidadas podem acessar <a href="./cliente.html" target="_blank" rel="noopener noreferrer">a área da cliente</a>. A agenda online pode ser aberta em Configurações.</div>'+
    panel('Pedidos pendentes','',(portalRowsError?'<div class="callout">'+e(portalRowsError)+'</div>':'')+rows)+portalWaitPanel();
}
function portalWaitPanel(){
 const periods={morning:'Manhã',afternoon:'Tarde',any:'Qualquer horário'};
 const list=portalWaitRows||[],active=list.filter(w=>['Aguardando','Ofertada'].includes(w.status)),history=list.filter(w=>!['Aguardando','Ofertada'].includes(w.status));
 const renderRows=items=>items.length?items.map(w=>{
   const wishes=w.desired_times?.length?w.desired_times.join(', '):w.desired_time||periods[w.period]||w.period;
   const offers=w.offer_times?.length?w.offer_times.join(', '):w.offer_time||'';const dates=(w.desired_dates?.length?w.desired_dates:[w.date]).map(d=>fmt(d)).join(', ');
   return '<div class="listrow"><div><strong>'+e(w.client)+'</strong><p>'+e(w.service)+' · '+dates+' · '+e(wishes)+'</p>'+((w.addons||[]).length?'<p>Adicionais: '+e(w.addons.map(x=>service(x.id).name+' × '+x.qty).join(', '))+'</p>':'')+(w.note?'<p class="muted small">Observação: '+e(w.note)+'</p>':'')+'<small>'+e(w.status==='Aguardando'?'Aguardando tratativa':w.status==='Ofertada'?'Aguardando a cliente':w.status==='Aceita'?'Escolha confirmada pela cliente · '+fmt(w.offer_date||w.date)+' '+(w.offer_time||''):w.status)+(w.status==='Ofertada'?' · Oferecidos em '+fmt(w.offer_date||w.date)+': '+e(offers)+' · Até '+e(new Date(w.expires_at).toLocaleString('pt-BR',{timeZone:'America/Sao_Paulo'})):'')+'</small></div><div class="actions">'+(['Aguardando','Ofertada'].includes(w.status)?btn(w.status==='Ofertada'?'Rever oferta':'Oferecer horários','waitOffer:'+w.id,'primary smallbtn')+btn('Encerrar','waitDecline:'+w.id,'smallbtn danger'):'')+'</div></div>'
 }).join(''):empty('Nenhuma inscrição.');
 const groups=[['recurring','Clientes recorrentes'],['new','Novas clientes'],['unknown','Sem classificação']];
 const rows=portalWaitRows===null?empty('Carregando lista de espera…'):groups.map(([key,label])=>{const items=active.filter(w=>(['recurring','new'].includes(w.segment)?w.segment:'unknown')===key);return items.length?'<h3 style="margin-top:16px">'+label+' ('+items.length+')</h3>'+renderRows(items):''}).join('')||empty('Nenhuma inscrição ativa.');
 return panel('Lista de espera do portal ('+active.length+')','Escolha uma data, inclusive alternativa, e horários livres. A cliente confirma uma das opções; o valor e a agenda são revalidados conforme a regra do serviço.',(portalWaitError?'<div class="callout">'+e(portalWaitError)+'</div>':'')+rows+(history.length?'<h3 style="margin-top:20px">Histórico recente</h3>'+renderRows(history):''),btn('Atualizar fila e agenda','waitRefresh','','calendar'));
}
async function refreshPortal(refreshWait=false){
 if(portalLoading||!StudioCloud.hasSession()||StudioCloud.isBlocked()||StudioCloud.hasPending())return;
 const epoch=workspaceEpoch;portalLoading=true;
 try{
   // Event history is independent of the pending-actions list.
   try{const events=await StudioCloud.portalEvents();if(epoch===workspaceEpoch)portalEventRows=events||[];}catch(err){console.warn('Notificações não atualizadas',err.message);}
   // Treat the two requests independently so a failure in one never hides the other.
   try{const list=await StudioCloud.portalWaitlist(refreshWait);if(epoch===workspaceEpoch){portalWaitRows=list?.waitlist||[];portalWaitError='';}}catch(err){if(epoch===workspaceEpoch)portalWaitError='Fila de espera: '+err.message;}
   try{const rows=await StudioCloud.portalAdminList();if(epoch===workspaceEpoch){portalRows=rows;portalRowsError='';}}catch(err){if(epoch===workspaceEpoch)portalRowsError='Pedidos: '+err.message;}
   if(epoch===workspaceEpoch&&refreshWait&&!masterBusy&&!StudioCloud.hasPending()&&!StudioCloud.isBlocked()){
     masterBusy=true;
     try{const payload=await StudioCloud.load();if(epoch===workspaceEpoch&&StudioCloud.hasSession()){state=hydrate(payload);lastSaved=JSON.stringify(state);}}
     catch(err){notify('Fila consultada; atualização da agenda: '+err.message);}
     finally{masterBusy=false;}
   }
   if(epoch===workspaceEpoch&&StudioCloud.hasSession()&&(page==='portalRequests'||page==='agenda'||page==='dashboard'))render();
 }finally{portalLoading=false}
}
async function waitOfferForm(wid){
 if(portalLoading||StudioCloud.hasPending())return notify('Aguarde a sincronização.');
 const row=(portalWaitRows||[]).find(w=>w.id===wid);if(!row)return;
 const dates=(row.desired_dates?.length?row.desired_dates:[row.date]);
 let q=null,chosenDate=row.offer_date||dates.find(d=>d>=today)||today,loading=false;
 form('Oferecer horários','<div class="field full"><strong>'+e(row.client)+'</strong><p>'+e(row.service)+' · Preferências: '+dates.map(d=>fmt(d)).join(', ')+'</p>'+(row.note?'<p class="muted">Observação: '+e(row.note)+'</p>':'')+'<p class="small muted">Você pode oferecer uma data diferente. A cliente só terá a oferta aceita após confirmar a opção.</p></div>'+field('offerDate','Data da oferta',chosenDate,'date','min="'+today+'" required',true)+'<div class="field full" id="waitOfferChoices"><p class="muted">Consultando disponibilidade…</p></div>',async v=>{
  if(loading||!q||chosenDate!==v.offerDate)throw Error('Consulte os horários da data escolhida.');
  const times=q.times.filter((t,i)=>v['offer'+i]===t);
  if(!times.length||times.length>12)throw Error('Selecione de 1 a 12 horários.');
  await StudioCloud.portalWaitAction('offer',wid,times,chosenDate);close();await refreshPortal();notify('Oferta publicada no portal da cliente.');
 },'Enviar opções');
 const input=document.getElementById('f_offerDate'),choices=document.getElementById('waitOfferChoices'),submit=choices.closest('form').querySelector('button[type=submit]');
 async function loadDate(){
  const d=input.value;chosenDate=d;q=null;loading=true;submit.disabled=true;choices.innerHTML='<p class="muted">Consultando disponibilidade…</p>';
  try{
   const result=await StudioCloud.portalWaitAction('options',wid,[],d);
   if(!choices.isConnected||input.value!==d)return;q=result;
   choices.innerHTML='<p><strong>'+money(q.price)+'</strong> · '+num(q.duration)+' min</p>'+(q.times?.length?'<div style="display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:8px">'+q.times.map((t,i)=>'<label style="display:flex;align-items:center;gap:6px;padding:8px;border:1px solid var(--line);border-radius:8px"><input type="checkbox" name="offer'+i+'" value="'+e(t)+'" style="width:auto;height:auto"> '+e(t)+'</label>').join('')+'</div>':'<p class="muted">Não há horários livres. Escolha outra data.</p>');
  }catch(err){if(choices.isConnected&&input.value===d)choices.innerHTML='<p class="negative">'+e(err.message)+'</p>'}
  finally{if(choices.isConnected&&input.value===d){loading=false;submit.disabled=!q?.times?.length}}
 }
 input.onchange=loadDate;await loadDate();
}
async function waitDecline(wid){
 if(!confirm('Encerrar esta inscrição da fila de espera?'))return;
 try{await StudioCloud.portalWaitAction('decline',wid);await refreshPortal();notify('Inscrição encerrada.')}catch(err){notify(err.message)}
}
async function decidePortal(requestId,decision,payment=null){
  const row=(portalRows||[]).find(x=>x.id===requestId);
  if(decision==='approve'&&row?.payment_required&&!payment){
   if(!row.payment_claimed)return notify('Aguarde a cliente informar o Pix.');
   return form('Conferir Pix e confirmar reserva','<div class="field full"><p>Confira no extrato bancário o crédito de <strong>'+money(row.payment_amount)+'</strong>. Não aprove apenas com base na declaração da cliente.</p></div>'+field('credit_date','Data do crédito',today,'date','required')+field('bank_reference','Identificador bancário do Pix','','text','required minlength="8" maxlength="80"')+check('payment_confirmed','Conferi no banco o recebimento exato.',false),async v=>{
     if(!v.payment_confirmed)throw Error('Confirme o crédito no banco.');
     if(await decidePortal(requestId,decision,{payment_confirmed:true,credit_date:v.credit_date,bank_reference:v.bank_reference}))close();
   },'Confirmar Pix e horário');
  }
  if(decision==='reject'&&row?.payment_claimed&&!window.confirm('O Pix foi informado. Confira o extrato e trate eventual devolução diretamente com a cliente. Recusar a pré-reserva?'))return;
  if(portalLoading||StudioCloud.hasPending()||StudioCloud.isBlocked()) {notify('Aguarde a sincronização.');return}
  if(!payment&&!window.confirm(decision==='approve'?'Aprovar esta solicitação? O banco vai revalidar as condições.':'Recusar esta solicitação?'))return;
  portalLoading=true;
  const overlay=document.createElement('div');overlay.className='backup-overlay';overlay.setAttribute('role','status');
  overlay.innerHTML='<section class="auth-card"><h2>Processando solicitação…</h2><p>Aguarde a confirmação do banco.</p></section>';
  document.body.appendChild(overlay);
  try{
    const value=await StudioCloud.portalAdminDecision(requestId,decision,payment);
    if(value.payload)openAdministrativePayload(value.payload);
    portalRows=null;
    notify(decision==='approve'?(value.result.awaiting_signal?'Horário reservado como pendente; aguarde o sinal.':value.result.kind==='cancel'?'Cancelamento aprovado.':value.result.kind==='reschedule'?'Reagendamento aprovado.':value.result.kind==='cashback'?'Desconto aprovado e saldo atualizado.':'Horário confirmado na agenda.'):'Solicitação recusada.');return true;
  }catch(err){if(payment)throw err;notify(err.message);return false;}finally{overlay.remove();portalLoading=false;refreshPortal()}
}
function longestLaunchWindow(week){
 let longest=0;
 for(const date of week){
  const h=StudioRules.workHours(state.settings,date);
  if(!h)continue;
  for(const r of h.periods){
   let cursor=mins(r.start);const end=mins(r.end);
   for(const b of StudioRules.blocksOn(state,date)){
    if(mins(b.end)<=cursor||mins(b.start)>=end)continue;
    longest=Math.max(longest,Math.min(end,mins(b.start))-cursor);
    cursor=Math.max(cursor,mins(b.end));if(cursor>=end)break;
   }
   longest=Math.max(longest,end-cursor);
  }
 }
 return longest;
}
function operationGuide(){
 const topic=(title,body)=>'<details style="padding:12px 0"><summary style="cursor:pointer"><strong>'+title+'</strong></summary><p>'+body+'</p></details>';
 const link=(url,label)=>'<a href="'+url+'" target="_blank" rel="noopener noreferrer">'+label+'</a>';
 return panel('Guia da Raquel','Confira a hospedagem antes de divulgar o portal. Os links abaixo apenas abrem informações dos fornecedores.',
 topic('Antes de divulgar o link','Use o '+link('https://pintart-esmalteria.netlify.app/','portal das clientes')+' e o '+link('https://pintart-esmalteria.netlify.app/admin','painel administrativo')+'. Acompanhe os créditos mensais da '+link('https://www.netlify.com/pricing/','Netlify')+'. Antes de mudar de plano, confira os limites e a cobrança por uso.'),
 topic('Acesso e privacidade','Use o autenticador do painel em dispositivo próprio. Telefone e nascimento podem ser conhecidos por terceiros. Antes de divulgar o portal com dados pessoais ou saldos, adote uma confirmação de identidade mais forte e teste com duas contas distintas. Nunca compartilhe o acesso da administração.')+
 topic('Agenda e fechamento do dia','Revise solicitações, bloqueios e fila de espera. Confirme com a cliente antes de reservar. Registre pagamentos e despesas, confira o caixa e finalize cada atendimento. Após o último, confira o PDF no e-mail oficial e consulte o histórico no Financeiro. Se faltar, confira as pendências e o registro de envio antes de reenviar.')+
 topic('Cópia de segurança','Gere uma cópia protegida ao fechar o caixa. Guarde a senha separada do arquivo, verifique a cópia e compare com o banco. Em caso de divergência, preserve as versões e teste a recuperação em ambiente separado. A cópia do painel não substitui a recuperação das contas e dos arquivos. '+link('https://supabase.com/pricing','Compare os planos do Supabase')+' se precisar de backups automáticos do banco.')+
 '<div class="actions">'+btn('Gerar backup protegido','backupCloud','primary','download')+btn('Verificar arquivo','backupVerify')+btn('Conferir com o banco','backupCompare')+'</div>'+
 topic('E-mail e WhatsApp','Confira o consentimento e o número antes de enviar. A Pintart limita os envios a 240 e-mails em 24 horas. Se houver fila frequente, revise esse limite e o '+link('https://www.brevo.com/pricing/','plano da Brevo')+'. No WhatsApp, revise a conversa e confirme o envio. A automação requer integração oficial, modelos aprovados quando aplicável e avaliação das '+link('https://business.whatsapp.com/products/platform-pricing','tarifas da Meta')+'.')+
 topic('Notas fiscais e cursos','Emita a NFS-e pelo emissor oficial e guarde o comprovante. O recibo não substitui a nota. Antes de contratar integração, valide o certificado digital e a homologação com a contabilidade. Para cursos, cadastre módulos e aulas antes de convidar alunas. O código da aluna dá acesso ao curso. O certificado depende da conclusão.'));
}
function launch(){
 const s=state.settings, week=Array.from({length:7},(_,i)=>day(i)),m=StudioRules.agendaMetrics(state,week,today),hours=m.valid?longestLaunchWindow(week):0;
 const live=launchInfo?.integrity===true,phoneReady=state.clients.filter(c=>/^\+55\d{10,11}$/.test(String(c.phone||''))&&StudioRules.isDate(c.birth)).length;
 const checkRow=(ok,label,detail,p)=>'<div class="listrow"><div><strong>'+e(label)+'</strong><p class="muted small">'+e(detail)+'</p></div><div class="actions"><span class="'+(ok?'positive':'muted')+'">'+(ok?'Conferido':'Revisar')+'</span>'+(p?pageBtn('Abrir',p,'smallbtn'):'')+'</div></div>';
 const rows=live?activeRows('clients').filter(match).map(c=>{const a=launchInfo.clients.find(x=>x.id===c.id);return [e(c.name),e(c.email||'—'),e(a?.status||'Atualize a lista'),btn('Acesso por telefone','phoneManage:'+c.id,'smallbtn')+(a?.can_bind?btn('Vincular conta antiga','launchBind:'+c.id,'smallbtn'):a?.can_revoke?btn('Revogar vínculo antigo','launchRevoke:'+c.id,'smallbtn danger'):'')]}):[];
 return head('Preparar operação','Confira os dados do estúdio, acesse a lista de contas e prepare o primeiro agendamento.',btn('Atualizar verificações','launchRefresh','primary','refresh'))+
 panel('Antes de abrir a agenda','Verificações de configuração; confirme os dados reais antes de iniciar.',checkRow(!!(s.studio?.trim()&&s.professional?.trim()&&s.phone?.trim()&&s.email?.trim()),'Identidade e contato','Nome, profissional, WhatsApp e e-mail.','profile')+checkRow(m.valid&&hours>0,'Horários de atendimento','Maior intervalo de expediente nos próximos 7 dias após bloqueios pessoais, antes de descontar reservas — '+hours+' min.','agenda')+checkRow(state.services.some(x=>x.active&&x.duration>0&&x.duration<=hours&&x.price>=0),'Catálogo','Pelo menos um serviço ativo compatível com a jornada.','services')+checkRow(live,'Banco e segundo fator',live?'Integridade relacional e autorização administrativa verificadas.':'Atualize as verificações para consultar o servidor.')+checkRow(phoneReady>0,'Cadastro piloto',phoneReady?phoneReady+' cadastro(s) com telefone e nascimento. Confira o acesso na ficha.':'Nenhum cadastro com telefone e nascimento completos.')+checkRow(!!s.portalRules?.trim(),'Regras do estúdio',s.portalRules?.trim()?'Revise o texto antes de divulgar.':'Preencha as regras de atendimento e as condições de agendamento.','portalEditor')+checkRow(!s.portalPix||!!(s.pix&&s.pixName&&s.pixCity),'Pix opcional',s.portalPix?'Revise a conta de recebimento.':'Pix desativado.','profile'))+
 operationGuide()+
 panel('Acesso das clientes','A cliente pode criar o próprio cadastro no portal e entrar com telefone e nascimento; confira a identidade e controle o acesso pelo perfil da cliente.',(launchBusy?'<p class="muted">Consultando o servidor…</p>':'')+(launchError?'<div class="callout">'+e(launchError)+'</div>':'')+(!live?empty('Atualize as verificações para consultar as contas.'):rows.length?table(['Cliente','E-mail','Vínculo por e-mail (antigo)','Acesso'],rows):empty('Nenhuma cliente cadastrada. Comece pelo cadastro de clientes.'))+'<div class="callout">Para cadastros novos, use Criar perfil no portal ou cadastre a cliente no painel com telefone +55, DDD e nascimento corretos. Na ficha da cliente, use Acesso por telefone para conferir, liberar ou bloquear o acesso. Os vínculos Auth desta lista servem somente às contas antigas com e-mail.</div>',pageBtn('Cadastrar clientes','clients','smallbtn'))+
 panel('Publicação do portal',s.publicOpen?'Reservas abertas conforme as regras configuradas.':'Os pedidos de novos horários estão fechados.', '<div class="actions"><a class="btn" href="./cliente.html" target="_blank" rel="noopener noreferrer">Abrir portal da cliente</a>'+pageBtn('Configurações de abertura','settings','primary')+'</div><p class="muted small">Confira as regras do estúdio e os serviços antes de divulgar. Faça um teste de login, solicitação, aprovação e cancelamento com uma conta piloto. Compartilhe o endereço oficial da área da cliente.</p>');
}
async function refreshLaunch(){
 if(!state||launchBusy)return;
 launchBusy=true;launchError='';launchInfo=null;if(page==='launch')render();
 try{launchInfo=await StudioCloud.launch('status');if(!launchInfo.integrity)launchError='Inconsistência relacional. Não libere acessos.'}
 catch(err){launchError=err.message||'Não foi possível verificar os acessos.'}
 finally{launchBusy=false;if(state&&page==='launch')render()}
}
function launchForm(cid,revoke){
 const a=launchInfo?.clients.find(x=>x.id===cid),c=state.clients.find(x=>x.id===cid);
 if(!launchInfo?.integrity||!a||!c||!(revoke?a.can_revoke:a.can_bind))return notify('Atualize a lista antes de continuar.');
 dialog(revoke?'Revogar acesso':'Liberar acesso', '<p><strong>'+e(c.name)+'</strong> · '+e(c.email)+'</p><div class="callout">'+(revoke?'O acesso ao portal será bloqueado e as ofertas de espera retiradas. Agendamentos e histórico não serão excluídos.':'Confirme a identidade da cliente, o telefone, a data de nascimento e o e-mail. Depois da confirmação inicial do e-mail, a cliente entra sem senha ou código.')+'</div>'+field('reason','Justificativa','','text','required maxlength="300"',true),async v=>{
   if(launchBusy)return;
   launchBusy=true;
   try{launchInfo=await StudioCloud.launch(revoke?'revoke':'bind',{id:cid,revision:a.revision,reason:v.reason});launchError='';close();notify(revoke?'Acesso revogado.':'Vínculo registrado.');}
   catch(err){const el=document.getElementById('modalError');if(el)el.textContent=err.message;else notify(err.message)}
   finally{launchBusy=false;if(state&&page==='launch')render()}
 },revoke?'Revogar':'Liberar');
}
let masterBusy=false,recSelected='',recDraft=null;
const weekdays=['Domingo','Segunda-feira','Terça-feira','Quarta-feira','Quinta-feira','Sexta-feira','Sábado'];
const currentTime=()=>new Intl.DateTimeFormat('pt-BR',{timeZone:'America/Sao_Paulo',hour:'2-digit',minute:'2-digit',hourCycle:'h23'}).format(new Date());
const apptStatus=a=>status(a.recurrenceId&&a.status==='Pendente'?'Pré-agendado':a.status);
const recFuture=sid=>StudioRecurring.future(state,sid,today,currentTime());
const recPlan=sid=>(state.recurrencePlans||[]).find(p=>p.sequenceId===sid);
const recSeq=sid=>(state.recurrences||[]).find(r=>r.id===sid);
async function masterCommit(draft,message,after){
 if(masterBusy||StudioCloud.hasPending()||StudioCloud.isBlocked())throw Error('Aguarde a sincronização ou recarregue o painel.');
 masterBusy=true;
 try{await StudioCloud.save(draft);if(!StudioCloud.hasSession())return;state=hydrate(draft);lastSaved=JSON.stringify(state);launchInfo=null;render();notify(message);if(after)after();else close();}
 finally{masterBusy=false}
}
function allNotifications(){
 if(!state)return [];
 return [
 ...(portalEventRows||[]).map(x=>({key:'event:'+x.id,name:x.client,detail:x.message,act:String(x.title||'').includes('especial')?'specialRequests':'clientProfile:'+x.client_id,link:String(x.title||'').includes('especial')?'Ver pedidos especiais':'Ver cliente'})),
 ...(portalRows||[]).map(x=>({key:'portal-request:'+x.id,name:x.client,detail:'Solicitação pendente · '+x.service+' · '+fmt(x.date),act:'portalRefresh',link:'Ver pedidos'})),
 ...(portalWaitRows||[]).filter(x=>x.status==='Aguardando').map(x=>({key:'portal-wait:'+x.id,name:x.client,detail:'Nova solicitação de fila de espera · '+fmt(x.date),act:'waitNotice:'+x.id,link:'Ver fila'})),
 ...(portalWaitRows||[]).filter(x=>x.status==='Aceita'&&(portalRows||[]).some(r=>r.id===x.request_id)).map(x=>({key:'portal-wait-accepted:'+x.id,name:x.client,detail:'Horário escolhido pela cliente · '+fmt(x.offer_date||x.date)+' às '+x.offer_time,act:'waitNotice:'+x.id,link:'Confirmar na agenda'})),
 ...state.stock.filter(stockAlert).map(p=>({key:'stock:'+p.id+':'+stockReason(p)+':'+usableSealed(p)+':'+stockVisits(p),name:p.name,detail:stockReason(p),act:'stockDetail:'+p.id,link:'Ver insumo'})),
 ...upcoming().map(c=>({key:'maintenance:'+c.id+':'+c.next,name:c.name,detail:'Manutenção: '+fmt(c.next),act:'clientProfile:'+c.id,link:'Ver cliente'})),
 ...state.ledger.filter(x=>x.installmentGroupId&&x.status==='A pagar'&&x.date<=day(3)).map(x=>({key:'card:'+x.id+':'+(x.date<today?'overdue':x.date===today?'today':'soon'),name:x.desc,detail:(x.date<today?'Parcela vencida: ':'Parcela a pagar: ')+fmt(x.date)+' · '+money(x.amount),act:'installmentPay:'+x.id,link:'Ver parcela'})),
 ...StudioRules.fixedReminders(state,today).map(x=>({key:'fixed:'+x.id+':'+x.month+':'+(x.days<0?'overdue':x.days===0?'today':'soon'),name:x.name,detail:(x.days<0?'Vencida: ':x.days===0?'Vence hoje: ':'Vence em '+x.days+' dia(s): ')+fmt(x.due)+' · '+money(x.amount),act:x.entry?'ledger:'+x.entry.id:'fixedPost:'+x.id+':'+x.month,link:'Ver conta'})),
 ...state.ledger.filter(x=>x.courseEntryKind==='due'&&x.date<=day(3)).map(x=>({key:'course-due:'+x.id+':'+x.amount+':'+(x.date<today?'overdue':x.date===today?'today':'soon'),name:x.desc,detail:(x.date<today?'Parcela vencida: ':'Parcela a receber: ')+fmt(x.date)+' · '+money(x.amount),act:'courseSaleFromLedger:'+x.courseSaleId,link:'Ver venda'})),
 ...state.clients.filter(c=>c.signupSource==='portal'&&c.registeredAt).map(c=>({key:'signup:'+c.id+':'+c.registeredAt,name:c.name,detail:'Novo perfil criado no portal.',act:'clientProfile:'+c.id,link:'Ver cadastro'}))
 ];
}
function unreadNotifications(){return allNotifications().filter(n=>!state.notificationReads?.[n.key])}
function notificationsDialog(){
 const unread=unreadNotifications();
 dialog('Central de notificações',unread.length?'<div class="actions" style="justify-content:flex-end;margin-bottom:12px">'+btn('Marcar todas como lidas','noticeReadAll','smallbtn','check')+'</div>'+unread.map(n=>'<div class="notification-row listrow"><div><strong>'+e(n.name)+'</strong><p class="muted small">'+e(n.detail)+'</p></div><div class="actions">'+btn(n.link,n.act,'smallbtn')+btn('Marcar como lido','noticeRead:'+encodeURIComponent(n.key),'smallbtn','check')+'</div></div>').join(''):empty('Você está em dia. Não há notificações pendentes.'),null);
}
async function openNotifications(refresh=false){
 if(masterBusy)return;
 if(refresh&&!StudioCloud.hasPending()&&!StudioCloud.isBlocked()&&StudioCloud.hasSession()){
  masterBusy=true;
  try{const p=await StudioCloud.load();if(!StudioCloud.hasSession())return;state=hydrate(p);lastSaved=JSON.stringify(state);render()}
  catch(err){notify('Não foi possível atualizar: '+err.message)}
  finally{masterBusy=false}
 }
 if(state){try{portalEventRows=await StudioCloud.portalEvents();}catch(err){notify("Não foi possível atualizar todos os avisos: "+err.message)}notificationsDialog();}
}
async function markNotifications(key){
 const pending=unreadNotifications().filter(n=>!key||n.key===key);
 if(!pending.length)return notificationsDialog();
 const draft=structuredClone(state),read={};
 for(const n of allNotifications())if(state.notificationReads?.[n.key])read[n.key]=state.notificationReads[n.key];
 for(const n of pending)read[n.key]=new Date().toISOString();
 draft.notificationReads=read;
 try{await masterCommit(draft,'Notificações marcadas como lidas.',notificationsDialog)}catch(err){notify(err.message)}
}
async function phoneManage(cid,action='status'){
 if(action==='enable'&&isArchived(client(cid)))return notify('Restaure a cliente antes de liberar seu acesso.');
 if(masterBusy)return;
 if(action!=='status'&&!window.confirm(action==='disable'?'Bloquear o acesso desta cliente por telefone e encerrar suas sessões?':'Liberar o acesso desta cliente com telefone e nascimento?'))return;
 masterBusy=true;
 try{const info=await StudioCloud.phoneAdmin(action,cid);if(!state)return;dialog('Acesso por telefone · '+client(cid).name,
 '<div class="listrow"><span>Acesso</span>'+status(info.enabled?'Ativo':'Bloqueado')+'</div><div class="listrow"><span>Telefone com +55</span><strong>'+e(info.has_phone?'Cadastrado':'Ausente')+'</strong></div><div class="listrow"><span>Data de nascimento</span><strong>'+e(info.has_birth?'Cadastrada':'Ausente')+'</strong></div><p class="muted small">O acesso das clientes é independente das contas administrativas.</p><div class="actions">'+(info.enabled?btn('Bloquear acesso','phoneDisable:'+cid,'danger'):btn('Liberar acesso','phoneEnable:'+cid,'primary'))+'</div>',null);
 }catch(err){notify(err.message)}finally{masterBusy=false}
}
function recurrencePage(){
 const seq=recSeq(recSelected);
 if(!seq){
  const rows=(state.recurrences||[]).slice().reverse().map(s=>{const future=recFuture(s.id),p=recPlan(s.id);return [e(client(s.client).name),e(service(s.service).name),e(weekdays[s.weekday])+' · '+e(s.time),'A cada '+e(s.frequency)+' sem.',fmt(s.end,{day:'2-digit',month:'2-digit',year:'numeric'}),future.length,s.endedAt?status('Encerrado'):p?status('Aguardando confirmação'):status('Ativo'),btn('Gerenciar','recOpen:'+s.id,'smallbtn','right')]});
  return '<div class="callout info">Recurso exclusivo da profissional. Os pré-agendamentos reservam o horário; as propostas de alterações mantêm o horário original até você confirmar a resposta da cliente.</div>'+panel('Sequências recorrentes','Organize e acompanhe os horários fixos das clientes.',table(['Cliente','Procedimento','Dia e horário','Frequência','Até','Futuros','Situação',''],rows,'',false),btn('Nova recorrência','recNew','primary','plus'));
 }
 const list=StudioRecurring.sorted(state.appointments.filter(a=>a.recurrenceId===seq.id)),future=recFuture(seq.id),plan=recPlan(seq.id);
 return '<div class="actions" style="margin-bottom:12px">'+btn('Voltar às sequências','recBack','','left')+'</div>'+panel(client(seq.client).name+' · '+service(seq.service).name,'A cada '+seq.frequency+' semana(s) · '+weekdays[seq.weekday]+' · '+seq.time+' · até '+fmt(seq.end,{day:'2-digit',month:'2-digit',year:'numeric'}),
 '<div class="actions">'+(!seq.endedAt&&!plan?btn('Alterar horário ou frequência','recConfig:'+seq.id,'primary','edit')+(future.some(a=>a.status==='Pendente')?btn('Confirmar pendentes','recConfirm:'+seq.id,'','check'):'')+btn('Encerrar recorrência','recEnd:'+seq.id,'danger'):'')+'</div>'+
 (seq.endedAt?'<div class="callout">Recorrência encerrada. O histórico permanece na agenda.</div>':'')+
 (plan?planPanel(plan):'')+
 table(['Data','Horário','Duração','Valor','Situação','Ações'],list.map(a=>[fmt(a.date,{day:'2-digit',month:'2-digit',year:'numeric'}),e(a.time),a.duration+' min',money(a.price),apptStatus(a),btn('Ver','appointment:'+a.id,'smallbtn')+(!seq.endedAt&&!plan&&future.some(x=>x.id===a.id)?btn('Sugerir nova data','recSingle:'+a.id,'smallbtn','edit')+btn('Cancelar','recCancel:'+a.id,'smallbtn danger'):'')]),'',false));
}
function planPanel(p){
 return '<div class="rec-plan"><h3>Proposta aguardando confirmação</h3><p class="muted small">Os horários antigos continuam reservados. As novas datas ainda não foram efetivadas e serão verificadas novamente quando você aprovar.</p>'+
 '<div class="rec-plan-list">'+p.moves.map(m=>'<div class="listrow"><span>'+e(fmt(m.oldDate)+' · '+m.oldTime)+' → </span><strong>'+e(fmt(m.newDate)+' · '+m.newTime)+'</strong></div>').join('')+p.add.map(a=>'<div class="listrow"><span>Novo atendimento</span><strong>'+e(fmt(a.date)+' · '+a.time)+'</strong></div>').join('')+p.cancel.map(id=>{const a=state.appointments.find(x=>x.id===id);return '<div class="listrow"><span>Cancelar após aprovação</span><strong>'+e(a?fmt(a.date)+' · '+a.time:id)+'</strong></div>'}).join('')+'</div><div class="actions">'+btn('Mensagem para cliente','recMessage:'+p.id,'','message')+btn('Confirmar após resposta','recApprove:'+p.id,'primary','check')+btn('Descartar proposta','recDiscard:'+p.id,'danger')+'</div></div>';
}
function recurrenceConfig(sid=''){
 const s=sid?recSeq(sid):null;if(s&&(s.endedAt||recPlan(s.id)))return notify('Conclua ou descarte a proposta anterior.');
 if(!activeRows('clients').length||!state.services.some(x=>x.active))return notify('Cadastre uma cliente e um serviço ativo.');
 const existing=s?recFuture(s.id):[];
 const st=existing[0]?.date||today,defDay=s?.weekday??new Date(st+'T12:00:00Z').getUTCDay(),defTime=s?.time||StudioRules.workHours(state.settings,st,true)?.start||state.settings.start;
 const c=s?s.client:activeRows('clients')[0].id,svc=s?s.service:state.services.find(x=>x.active).id;
 form(s?'Alterar sequência futura':'Novo agendamento recorrente',
 (s?'<div class="field full"><strong>'+e(client(c).name)+' · '+e(service(svc).name)+'</strong><small>Alteração em toda a sequência futura; os atendimentos anteriores serão preservados.</small></div>':select('client','Cliente',activeRows('clients').map(x=>[x.id,x.name]),c,true)+select('service','Procedimento',state.services.filter(x=>x.active).map(x=>[x.id,x.name]),svc,true))+
 field('start','A partir de',st,'date','required min="'+today+'"')+select('weekday','Dia da semana',weekdays.map((d,i)=>[i,d]),defDay)+timeChoices('time','Horário fixo',defTime)+numericChoices('frequency','Repetir a cada (semanas)',[1,2,3,4,5,6,8,12],s?.frequency||4)+
 select('months','Repetir por',[2,3,4,5,6,12].map(n=>[n,n+' meses']).concat([['custom','Data final personalizada']]),s?'custom':12)+field('end','Data final personalizada (se escolhida)',s?.end>=st?s.end:StudioRecurring.addMonths(st,12),'date','min="'+today+'"')+
 '<div class="callout info field full">A agenda será apenas simulada. Você poderá editar/excluir horários e revisar conflitos antes de salvar.</div>',
 v=>{const start=v.start,end=v.months==='custom'?v.end:StudioRecurring.addMonths(start,Number(v.months));const config={...(s||{}),id:s?.id||id(),client:s?s.client:v.client,service:s?s.service:v.service,start,end,weekday:Number(v.weekday),time:v.time,frequency:Number(v.frequency),createdAt:s?.createdAt||new Date().toISOString(),endedAt:''};const rows=StudioRecurring.generate(config,today,existing,id);recDraft={config,rows,targetIds:existing.map(a=>a.id),mode:s?'change':'new'};recurrencePreview()},'Gerar prévia');
}
function recurrenceSingle(aid){
 const old=state.appointments.find(a=>a.id===aid),s=old&&recSeq(old.recurrenceId);
 if(!s||s.endedAt||recPlan(s.id)||!recFuture(s.id).some(a=>a.id===aid))return notify('Atendimento não disponível para alteração.');
 recDraft={config:s,rows:[{id:old.id,existingId:old.id,date:old.date,time:old.time}],targetIds:[old.id],mode:'single'};recurrencePreview();
}
function collectPreview(){
 if(!recDraft)return;
 const form=document.getElementById('modalForm');if(!form)return;
 recDraft.rows=recDraft.rows.map((r,i)=>({...r,date:form.elements.namedItem('rd'+i)?.value??r.date,time:form.elements.namedItem('rt'+i)?.value??r.time}));
}
function recurrencePreview(){
 if(!recDraft)return;
 const x=recDraft,r=StudioRecurring.review(state,x.config,x.rows,x.targetIds,today,currentTime(),StudioRules);
 const removed=x.targetIds.filter(a=>!x.rows.some(b=>b.existingId===a));
 const errors=r.rows.filter(a=>a.issues.length).length,exceptions=r.rows.filter(a=>a.warnings.some(w=>w.startsWith('Encaixe:'))).length;
 dialog(x.mode==='new'?'Prévia dos agendamentos':'Prévia da nova proposta',
 '<div class="rec-summary"><strong>'+r.rows.length+' horário(s)</strong><span class="'+(errors?'negative':'positive')+'">'+(errors?errors+' com erro':exceptions?exceptions+' encaixe(s)':'Sem conflitos')+'</span></div><p class="small muted">Revise os horários. Encaixes administrativos aparecem como avisos e exigem confirmação. Compromissos pessoais e dados inválidos continuam impedindo o salvamento.</p>'+
 '<div class="rec-preview">'+r.rows.map((row,i)=>'<div class="rec-preview-row '+(row.issues.length?'conflicted':'')+'"><div class="rec-index">'+(i+1)+'</div><div class="rec-slots">'+field('rd'+i,'Data',row.date,'date','min="'+today+'" required')+timeChoices('rt'+i,'Horário',row.time)+'</div><div class="rec-preview-info"><strong>'+row.duration+' min · '+money(row.price)+'</strong>'+row.issues.map(v=>'<small class="negative">'+e(v)+'</small>').join('')+row.warnings.map(v=>'<small class="warning">'+e(v)+'</small>').join('')+'</div>'+btn('Excluir','recRemove:'+i,'smallbtn danger','trash')+'</div>').join('')+'</div>'+
 (removed.length?'<div class="callout">'+removed.length+' atendimento(s) existentes serão cancelados somente após a aprovação da proposta: '+removed.map(a=>{const v=state.appointments.find(x=>x.id===a);return e(v?fmt(v.date)+' '+v.time:a)}).join(', ')+'.</div>':'')+
 '<div class="actions receipt-actions">'+btn('Rever conflitos','recReview','','refresh')+(r.valid?(x.mode==='new'?btn('Salvar como pré-agendado','recSave:pending','','clock')+btn('Confirmar todos','recSave:confirm','primary','check'):btn('Salvar proposta pendente','recSave:proposal','primary','check')):'')+'</div>',null);
 const f=document.getElementById('modalForm');f?.addEventListener('change',()=>{collectPreview();recurrencePreview()});
}
async function recurrenceSave(action){
 if(!recDraft)return;
 collectPreview();
 const x=recDraft,r=StudioRecurring.review(state,x.config,x.rows,x.targetIds,today,currentTime(),StudioRules);
 if(!r.valid)return recurrencePreview();
 if(r.rows.some(a=>a.warnings.some(w=>w.startsWith('Encaixe:')))&&!window.confirm('A sequência contém encaixes fora do expediente ou sobrepostos. Confirma as exceções administrativas?'))return;
 const draft=structuredClone(state);
 try{
   if(x.mode==='new'){
    const st=action==='pending'?'Pendente':'Confirmado';
    if(!window.confirm('Salvar os '+r.rows.length+' horários como '+(st==='Pendente'?'pré-agendados':'confirmados')+'? Todos serão reservados juntos.'))return;
    draft.recurrences.push(x.config);draft.appointments.push(...r.rows.map(a=>StudioRecurring.makeAppointment(a,x.config,st)));
   }else{
    const p=StudioRecurring.plan(x.config,r,x.targetIds,state,id(),x.mode==='change',new Date().toISOString());
    if(!p.moves.length&&!p.add.length&&!p.cancel.length&&!p.meta)return notify('Nenhuma alteração realizada.');
    if(!window.confirm('Salvar a proposta sem efetivar as novas datas? Os horários originais continuarão reservados até a confirmação.'))return;
    draft.recurrencePlans.push(p);
   }
   await masterCommit(draft,x.mode==='new'?'Recorrência registrada.':'Proposta salva. Aguardando confirmação.',()=>{recSelected=x.config.id;recDraft=null;close();tab='recurring';render()})
 }catch(err){notify(err.message);const el=document.getElementById('modalError');if(el)el.textContent=err.message}
}
async function recurrenceApprove(pid){
 const p=state.recurrencePlans.find(x=>x.id===pid);if(!p||masterBusy)return;
 if(!window.confirm('Você recebeu a confirmação da cliente? Aprovar toda a proposta, incluindo novos horários, possíveis encaixes administrativos e os cancelamentos exibidos?'))return;
 masterBusy=true;
 try{const result=await StudioCloud.recurringApprove(pid);state=hydrate(result);lastSaved=JSON.stringify(state);recSelected=p.sequenceId;close();render();notify('Alteração efetivada.')}
 catch(err){notify(err.message)}
 finally{masterBusy=false}
}
async function recurrenceDiscard(pid){
 const p=state.recurrencePlans.find(x=>x.id===pid);if(!p||!window.confirm('Descartar a proposta? Nenhum agendamento original será alterado.'))return;
 const draft=structuredClone(state);draft.recurrencePlans=draft.recurrencePlans.filter(x=>x.id!==pid);
 try{await masterCommit(draft,'Proposta descartada.')}catch(err){notify(err.message)}
}
async function recurrenceStatus(sid,kind,aid=''){
 const s=recSeq(sid);if(!s||s.endedAt||recPlan(sid))return notify('Resolva a proposta pendente primeiro.');
 const list=recFuture(sid).filter(a=>aid?a.id===aid:kind==='confirm'?a.status==='Pendente':true);
 if(!list.length&&kind!=='end')return notify('Nenhum atendimento disponível.');
 if(!window.confirm(kind==='confirm'?'Confirmar os '+list.length+' pré-agendamentos após resposta da cliente?':kind==='end'?'Encerrar a sequência e cancelar os '+list.length+' atendimentos futuros? O histórico será preservado.':'Cancelar apenas este atendimento?'))return;
 try{
  let draft=structuredClone(state);
  for(const a of list)draft=StudioRules.changeStatus(draft,a.id,kind==='confirm'?'Confirmado':'Cancelado');
  if(kind==='end')draft.recurrences=draft.recurrences.map(r=>r.id===sid?{...r,endedAt:new Date().toISOString()}:r);
  await masterCommit(draft,kind==='confirm'?'Atendimentos confirmados.':kind==='end'?'Recorrência encerrada.':'Atendimento cancelado.');
 }catch(err){notify(err.message)}
}
function recurrenceMessage(pid,channel=''){
 const p=state.recurrencePlans.find(x=>x.id===pid),s=p&&recSeq(p.sequenceId);if(!s)return;
 const c=client(s.client),lines=['Olá, '+c.name+'! A Pintart preparou uma sugestão de ajuste para seus horários de '+service(s.service).name+'.',...p.moves.map(m=>fmt(m.oldDate,{day:'2-digit',month:'2-digit',year:'numeric'})+' às '+m.oldTime+' → '+fmt(m.newDate,{day:'2-digit',month:'2-digit',year:'numeric'})+' às '+m.newTime),...p.add.map(a=>'Novo horário: '+fmt(a.date,{day:'2-digit',month:'2-digit',year:'numeric'})+' às '+a.time),...p.cancel.map(a=>{const v=state.appointments.find(x=>x.id===a);return 'Cancelar: '+(v?fmt(v.date,{day:'2-digit',month:'2-digit',year:'numeric'})+' às '+v.time:'atendimento') }),'Você confirma a proposta? Os horários originais permanecem até sua confirmação.'];
 const body=lines.join('\n');
 if(channel==='copy'){navigator.clipboard?.writeText(body).then(()=>notify('Mensagem copiada.')).catch(()=>notify('Selecione e copie o texto.'));return}
 if(channel==='wa'){if(!c.consent||!c.phone)return notify('Confira telefone e autorização de contato.');if(window.confirm('Abrir a mensagem para '+PintartPhone.displayPhone(c.phone)+'?'))window.open('https://wa.me/'+normalizePhone(c.phone).replace(/\D/g,'')+'?text='+encodeURIComponent(body),'_blank','noopener,noreferrer');return}
 if(channel==='email'){const em=actualEmail(c.email);if(!em||!c.emailNotifications)return notify('Confira e-mail e autorização de contato.');if(window.confirm('Abrir e-mail para '+em+'?'))window.location.href='mailto:'+encodeURIComponent(em)+'?subject='+encodeURIComponent('Pintart | Sugestão de horários')+'&body='+encodeURIComponent(body);return}
 dialog('Enviar sugestão à cliente','<p class="small muted">Revise a mensagem; o envio ocorre no aplicativo escolhido.</p><textarea readonly class="rec-message">'+e(body)+'</textarea><div class="actions">'+btn('Copiar mensagem','recCopy:'+pid,'smallbtn','copy')+(c.consent&&c.phone?btn('Abrir WhatsApp','recWa:'+pid,'primary','message'):'')+(actualEmail(c.email)&&c.emailNotifications?btn('Abrir e-mail','recEmail:'+pid,'','message'):'')+'</div>',null);
}

const views={launch,dashboard,agenda,portalShare,portalRequests,clients,services,finance,inventory,costControl,suppliers,tax,gallery,store,courses,automations,notices,settings,profile,portalEditor};
let handler=null;const modalEl=document.getElementById('modal');function close(){if(typeof receiptCurrent!=='undefined'){receiptCurrent=null;receiptPrepared=null;}modalEl.classList.add('hidden');modalEl.innerHTML='';handler=null}function dialog(title,body,fn,label='Salvar'){handler=fn;modalEl.classList.remove('hidden');modalEl.innerHTML='<div class="dialog"><div class="dialog-head"><h2 id="modal-title">'+e(title)+'</h2><button class="iconbtn" aria-label="Fechar" data-act="close">'+icon('close')+'</button></div><form id="modalForm"><div class="dialog-body">'+body+'<div id="modalError" class="modal-error" role="alert"></div></div><div class="dialog-footer">'+btn('Fechar','close')+(fn?'<button type="submit" class="btn primary">'+e(label)+'</button>':'')+'</div></form></div>';modalEl.querySelectorAll('button[data-act],button[data-page]').forEach(b=>b.type='button');modalEl.querySelector('input,select,textarea')?.focus()}
function form(title,fields,fn,label='Salvar'){dialog(title,'<div class="formgrid">'+fields+'</div>',fn,label)}
function saveItem(arr,item){let i=arr.findIndex(x=>x.id===item.id);if(i<0)arr.push(item);else arr[i]=item;save();render();close();notify('Registro salvo.')}
function requireNum(x,name,min=0){let v=Number(x);if(!Number.isFinite(v)||v<min)throw Error(name+' deve ser maior ou igual a '+min+'.');return v}
function values(f){return Object.fromEntries(new FormData(f))}
function normalizePhone(v){return PintartPhone.normalize(v)}
function actualEmail(v){return String(v||'').toLowerCase().endsWith('.invalid')?'':String(v||'')}
function addonSelection(form){
 return Array.from(form.querySelectorAll('[data-admin-addon]')).map(el=>({id:el.dataset.adminAddon,qty:Number(el.value)})).filter(x=>x.qty>0);
}
function adminAddonFields(sid,selected=[]){
 const choices=StudioRules.compatibleAddons(state,sid);
 return choices.length?'<h3>Adicionais</h3><div class="formgrid">'+choices.map(x=>'<div class="field"><label for="addon-'+e(x.id)+'">'+e(x.name)+' · '+money(x.price)+' / unidade · '+e(x.duration)+' min</label><input id="addon-'+e(x.id)+'" data-admin-addon="'+e(x.id)+'" type="number" min="0" max="'+e(x.addonMax||1)+'" step="1" value="'+e(selected.find(r=>r.id===x.id)?.qty||0)+'" required></div>').join('')+'</div>':'<p class="small muted">Nenhum adicional vinculado a este procedimento.</p>';
}
function addonSummary(lines){
 return (lines||[]).length?'<div class="card field full" style="padding:14px"><h3>Adicionais</h3>'+lines.map(x=>'<div class="listrow"><span>'+e(x.name)+' × '+e(x.qty)+'</span><strong>'+money(x.unitPrice*x.qty)+' · '+e(x.unitDuration*x.qty)+' min</strong></div>').join('')+'</div>':'';
}
function booking(serviceId='',publicMode=false,time=''){if(!activeRows('clients').length||!state.services.some(s=>s.active&&!s.addonOnly)){notify('Cadastre uma cliente e um serviço ativo primeiro.');return}if(publicMode&&!state.settings.publicOpen)return waitForm('',true);let f=select('client','Cliente',activeRows('clients').map(c=>[c.id,c.name]))+select('service','Procedimento',state.services.filter(s=>s.active&&!s.addonOnly).map(s=>[s.id,s.name+' — '+money(s.price)]),serviceId)+field('date','Data',date,'date','required')+field('time','Horário',time||StudioRules.workHours(state.settings,date,true)?.start||state.settings.start,'time','required')+'<div class="field full" id="admin-booking-addons"></div><input type="hidden" name="extras" value="0">'+select('status','Status',['Pendente','Confirmado'],publicMode?'Pendente':'Confirmado')+area('notes','Observações',portalPhoto?'Inspiração: '+(state.gallery.find(g=>g.id===portalPhoto)?.name||''):'');if(publicMode)f='<div class="callout info field full">Simulação com cliente de exemplo; não é um agendamento real.</div>'+f+check('accept','Li as condições de cancelamento, atraso, sinal e cuidados.',false);form('Novo agendamento',f+'<div class="summary field full" id="quote"></div>',async v=>{let c=client(v.client),s=service(v.service),{duration,price,addons=[]}=StudioRules.bookingQuote(state,v.client,v.service,v.date,v.extras,addonSelection(document.getElementById('modalForm')));let last=c.last;if(publicMode&&!v.accept)throw Error('Confirme as condições para prosseguir.');if(v.date<today)throw Error('Escolha uma data atual ou futura.');if(publicMode){if(!StudioRules.workHours(state.settings,v.date))throw Error('Este dia não está liberado para agendamento online.');let limit=new Date(today+'T12:00:00');limit.setMonth(limit.getMonth()+state.settings.months);if(v.date>limit.toISOString().slice(0,10))throw Error('Data fora da janela de agendamento.');}if(s.max&&last&&v.date>day(s.max,last))throw Error('Prazo máximo excedido. Selecione '+service(s.replace).name+' para atualizar duração e valor.');if(publicMode&&c.noshow>=state.settings.maxNoShow&&state.settings.noShowAction==='Bloquear')throw Error('Agendamento online bloqueado. Procure atendimento manual.');const slot={date:v.date,time:v.time,duration};if(publicMode){StudioRules.checkSlot(state,slot);return notify('Simulação: horário disponível. Nenhum agendamento foi criado.');}const warnings=StudioRules.adminSlotWarnings(state,slot);if(warnings.length&&!window.confirm('Encaixe administrativo — '+warnings.join(' ')+' Confirma mesmo assim? Este horário não será liberado no portal.'))return;const draft=structuredClone(state);draft.appointments.push({id:id(),client:v.client,service:v.service,date:v.date,time:v.time,duration,price,status:v.status,extras:Number(v.extras),notes:v.notes,inspiration:portalPhoto,...(addons.length?{addons}:{})});await masterCommit(draft,warnings.length?'Encaixe administrativo confirmado.':'Agendamento confirmado.',()=>{portalPhoto='';date=v.date;close();render()});},'Confirmar agendamento');const update=()=>{let v=values(document.getElementById('modalForm')),s=service(v.service),c=client(v.client),q=document.getElementById('quote');try{let quote=StudioRules.bookingQuote(state,v.client,v.service,v.date,v.extras,addonSelection(document.getElementById('modalForm')));q.innerHTML='<strong>'+money(quote.price)+'</strong> · '+quote.duration+' min'+(s.max&&c.last&&v.date>day(s.max,c.last)?'<p class="negative">Prazo excedido: recomendado '+e(service(s.replace).name)+'.</p>':'');if(!publicMode){const warnings=StudioRules.adminSlotWarnings(state,{date:v.date,time:v.time,duration:quote.duration});if(warnings.length)q.innerHTML+='<div class="callout field full"><strong>Encaixe administrativo</strong>'+warnings.map(w=>'<p>'+e(w)+'</p>').join('')+'<small>Somente você poderá confirmar este encaixe.</small></div>'}}catch(err){q.textContent=err.message}};const frm=modalEl.querySelector('form'),refreshAddons=()=>{document.getElementById('admin-booking-addons').innerHTML=adminAddonFields(frm.elements.service.value);update()};frm.elements.service.addEventListener('change',refreshAddons);frm.addEventListener('input',update);refreshAddons()}
function pixAppointmentPanel(a){
 const adv=StudioRules.pixAdvance(state,a.id),remaining=StudioRules.roundMoney(StudioRules.netPrice(a)-adv.received),active=['Pendente','Confirmado'].includes(a.status);
 return '<div class="card" style="padding:14px;margin:12px 0"><h3>Pix e recebimentos</h3>'+(StudioRules.discount(a)>0?'<div class="listrow"><span>Desconto de cashback</span><b>'+money(StudioRules.discount(a))+'</b></div>':'')+((active&&a.portalSignalRequired)?'<div class="listrow"><span>Sinal obrigatório</span><b>'+money(a.portalSignalRequired)+'</b></div>'+(adv.received<a.portalSignalRequired?'<p class="negative small">Aguardando sinal conferido; não confirme ou conclua.</p>':''):'')+'<div class="listrow"><span>Sinal recebido</span><b>'+money(adv.received)+'</b></div>'+(adv.refund?'<p class="muted small">Sinal integralmente estornado.</p>':'')+
   (active?'<div class="listrow"><span>Saldo a receber</span><b>'+money(remaining)+'</b></div><div class="actions" style="margin-top:10px">'+(remaining>0?btn('Gerar Pix','pixCode:'+a.id,'smallbtn','wallet'):'')+(!adv.original&&remaining>0?btn('Registrar sinal recebido','pixReceive:'+a.id,'smallbtn'):'')+(adv.received>0?btn('Registrar estorno','pixRefund:'+a.id,'smallbtn danger'):'')+'</div><p class="muted small" style="margin-top:8px">Gerar o código não confirma pagamento. Confira o extrato do banco recebedor antes de registrar.</p>':'')+'</div>';
}
function pixCodeForm(aid){
 const a=state.appointments.find(x=>x.id===aid);
 if(!a||!['Pendente','Confirmado'].includes(a.status))return;
 const adv=StudioRules.pixAdvance(state,aid),remaining=StudioRules.roundMoney(StudioRules.netPrice(a)-adv.received),cfg=state.settings;
 if(remaining<=0){notify('Atendimento sem saldo a receber.');return}
 try{StudioPix.key(cfg.pix);StudioPix.merchant(cfg.pixName,25,'o nome do titular Pix');StudioPix.merchant(cfg.pixCity,15,'a cidade do recebedor')}catch(err){notify(err.message+' Edite o Perfil da empresa.');return}
 const choices=[];
 if(!adv.original){try{choices.push(['signal','Sinal · '+money(a.portalSignalRequired||StudioPix.signalAmount(StudioRules.netPrice(a),cfg.signal))])}catch{}}
 choices.push(['balance','Saldo do atendimento · '+money(remaining)]);
 form('Gerar Pix estático',select('kind','Cobrança',choices,choices[0][0],true)+'<div class="callout info field full">O QR e o código são gerados no navegador, sem envio a terceiros. Confira a chave cadastrada e oriente a cliente a validar o recebedor e valor no aplicativo bancário.</div>',v=>{
   const amount=v.kind==='signal'?(a.portalSignalRequired||StudioPix.signalAmount(StudioRules.netPrice(a),cfg.signal)):remaining;
   const code=StudioPix.build({pixKey:cfg.pix,name:cfg.pixName,city:cfg.pixCity,amount,txid:StudioPix.txid(a.id,v.kind)});
   const qr=qrcode(0,'M');qr.addData(code);qr.make();const image=qr.createDataURL(5,20);
   dialog('Pix · '+money(amount),'<div class="summary" style="margin-bottom:12px"><b>'+money(amount)+'</b> · '+e(cfg.pixName)+'</div><div style="text-align:center"><img alt="QR Code Pix estático" src="'+e(image)+'" style="max-width:260px;width:100%;height:auto;image-rendering:pixelated;background:white"></div><div class="field"><label for="pix-copy">Pix copia e cola</label><textarea id="pix-copy" rows="4" readonly>'+e(code)+'</textarea></div><div class="actions">'+btn('Copiar código','copyPix','primary','copy')+'</div><div class="callout info" style="margin-top:12px">Este código estático não tem vencimento técnico e não comprova o pagamento. Nenhum lançamento foi criado. Não reutilize códigos antigos; confira o valor e o destinatário no banco.</div>',null);
 },'Gerar código');
}
function pixReceiptForm(aid,refund=false){
 const a=state.appointments.find(x=>x.id===aid);
 if(!a||!['Pendente','Confirmado'].includes(a.status))return;
 const adv=StudioRules.pixAdvance(state,aid);
 if((refund&&adv.received<=0)||(!refund&&adv.original)){notify('Operação indisponível para este atendimento.');return}
 let proposed=StudioRules.netPrice(a);
 try{proposed=a.portalSignalRequired||StudioPix.signalAmount(StudioRules.netPrice(a),state.settings.signal)}catch{}
 form(refund?'Registrar estorno Pix':'Registrar sinal Pix recebido',
   (refund?'<div class="summary field full">Estorno integral: <strong>'+money(adv.received)+'</strong></div>':field('amount','Valor efetivamente creditado (R$)',proposed,'number','min=".01" max="'+e(StudioRules.netPrice(a))+'" step=".01" required'))+
   field('date',refund?'Data do estorno':'Data do crédito',today,'date','max="'+today+'" required')+
   field('reference','Referência única no extrato (ID da transação)', '', 'text','minlength="8" maxlength="80" required',true)+
   check('confirmed',refund?'Conferi o estorno integral efetivamente debitado no banco.':'Conferi o crédito efetivamente recebido no extrato do banco.',false)+
   '<div class="callout info field full">Não use apenas comprovante enviado pela cliente. O registro é financeiro e ficará vinculado ao atendimento; não poderá ser editado ou apagado.</div>',v=>{
     state=refund?StudioRules.refundPixAdvance(state,aid,v,{today,id}):StudioRules.recordPixAdvance(state,aid,v,{today,id});
     save();close();render();notify(refund?'Estorno registrado; aguarde a sincronização.':'Sinal registrado no caixa; aguarde a sincronização.');
   },refund?'Registrar estorno conferido':'Registrar crédito conferido');
}
function careRecord(aid){return state.exam.find(x=>x.appointment===aid)}
function nailHistorySummary(cid,exclude=''){
 const r=StudioCare.repairHistory(state,cid,exclude);
 const rows=StudioCare.digits.filter(k=>r[k]).map(k=>'<div class="listrow"><div><strong>'+e(StudioCare.label(k))+'</strong><p class="muted small">Último registro: '+fmt(r[k].last)+' · '+e(r[k].status)+(r[k].note?' · '+e(r[k].note):'')+'</p></div><b>'+r[k].count+' registro(s)</b></div>');
 return rows.length?'<div class="card care-history"><h3>Histórico de unhas que precisam de atenção</h3>'+rows.join('')+'</div>':'';
}
function lastCareSummary(a){
 const rows=StudioCare.history(state,a.client,a.id).filter(x=>x.appointment.status==='Concluído'&&x.record);
 if(!rows.length)return '';
 const last=rows[0],r=last.record;
 return '<div class="card care-history"><h3>Última ficha registrada · '+fmt(last.appointment.date)+'</h3><p>'+e([r.tech,r.color,r.shape,r.length,r.professional,r.protocol?.removal!==''&&r.protocol?.removal!=null?'Remoção '+r.protocol.removal+'%':'',r.protocol?.gelType].filter(Boolean).join(' · ')||'Ficha anterior')+'</p><p class="small muted">'+e(r.notes||'')+'</p>'+btn('Consultar ficha anterior','exam:'+last.appointment.id,'smallbtn','edit')+'</div>'+nailHistorySummary(a.client,a.id);
}
function nailFields(k,r,history){
 const n=r?.nailsMap?.[k]||{},prior=history[k];
 return '<details class="nail-card" '+(n.status&&n.status!=='Não avaliada'?'open':'')+'><summary><strong>'+e(StudioCare.label(k).split(' · ')[1])+'</strong><span>'+e(n.status||'Não avaliada')+(prior?' · histórico de atenção':'')+'</span></summary><div class="formgrid">'+select(k+'_status','Situação',StudioCare.states,n.status||'Não avaliada')+select(k+'_detachment','Descolamento observado?',StudioCare.choices.map(x=>[x,x||'Não informado']),n.detachment||'')+field(k+'_size','Numeração do molde',n.size||'','text','maxlength="30"')+select(k+'_intervention','Intervenção',StudioCare.interventions.map(x=>[x,x||'Nenhuma']),n.intervention||'')+field(k+'_date','Data do reparo',n.date||'','date','max="'+today+'"')+field(k+'_note','Motivo / observação',n.note||'','text','maxlength="350"',true)+'<div class="field full"><label for="f_'+k+'_photo">Foto privada (até 1 MB)</label><input id="f_'+k+'_photo" name="'+k+'_photo" type="file" accept="image/jpeg,image/png,image/webp">'+(n.photo?'<div class="actions">'+btn('Ver foto','nailPhoto:'+r.appointment+':'+k,'smallbtn','image')+'</div>'+check(k+'_remove','Desvincular foto anterior (não exclui o arquivo)',false)+'<div id="nail-preview-'+k+'"></div>':'')+'</div></div></details>';
}
function technicalProductLine(i,item={}){
 const lots=StudioRules.costBook(state).lots;
 const options=[['','Não informado'],...lots.map(l=>[l.id,[l.name,l.brand,l.color,l.batch?'Lote '+l.batch:'',l.unit,l.acquiredOn?fmt(l.acquiredOn):'',l.closedOn?'Encerrada':''].filter(Boolean).join(' · ')])];
 if(item.lotId&&!lots.some(l=>l.id===item.lotId))options.push([item.lotId,'Embalagem não localizada (referência preservada)']);
 const stages=[['','Selecione, se desejar'],...StudioCare.steps.map(x=>x[1]),'Gel','Finalizador','Fibra / reposição','Descartável','Cortesia / café / lanche','Brinde / lembrancinha','Outro'];
 const stageOpts=stages.includes(item.stage)||!item.stage?stages:[...stages,item.stage];
 return '<div class="formgrid field full cost-item-line">'+select('tech_stage_'+i,'Etapa / tipo de consumo',stageOpts,item.stage||'')+select('tech_lot_'+i,'Produto / embalagem',options,item.lotId||'')+field('tech_qty_'+i,'Quantidade utilizada (opcional)',item.qty??'','number','min="0.000001" step="any"')+field('tech_occ_'+i,'Ocorrência / observação (opcional)',item.occurrence||'','text','maxlength="500"')+'</div>';
}
function technicalAddLine(){
 const wrap=document.getElementById('technical-materials');if(!wrap)return;
 const count=wrap.querySelectorAll('.cost-item-line').length;
 if(count>=100)return notify('Máximo de 100 itens por ficha.');
 wrap.insertAdjacentHTML('beforeend',technicalProductLine(count));
}
function technicalProtocolFields(r){
 const p=r.protocol||{},choices=StudioCare.choices.map(x=>[x,x||'Não informado']);
 const percentages=[['','Não informado'],...Array.from({length:101},(_,i)=>[String(i),i+'%'])];
 const lines=p.items?.length?p.items:[{},{},{}];
 return '<section class="card care-history"><h3>Preparação e procedimento</h3><p class="small muted">Todos os campos abaixo são opcionais. Registre apenas o que realizou; não é necessário preencher para atender ou receber.</p><div class="formgrid">'+select('protocol_removal','Remoção de produto (%)',percentages,String(p.removal??''))+StudioCare.steps.map(([k,label])=>select('protocol_'+k,label,choices,p.steps?.[k]||'')).join('')+select('protocol_gum','Removeu a goma da capa base?',choices,p.gum||'')+select('protocol_changed','Alterou a preparação habitual?',choices,p.changed||'')+select('protocol_gelType','Tipo de gel utilizado',StudioCare.gelKinds.map(x=>[x,x||'Não informado']),p.gelType||'')+'</div></section><section class="card care-history"><h3>Materiais, cortesias e outros consumos</h3><p class="small muted">Selecione produtos cadastrados em Consumo e custos. Pode anotar gel, preparadores, fibra, lixas, palitos, café, bolachas ou brindes no mesmo registro, inclusive sem quantidade. Ao concluir o atendimento, eles aparecem automaticamente na análise privada. Não altera a agenda, estoque físico ou caixa. Quantidades ausentes ficam a apurar.</p>'+(!StudioRules.costBook(state).lots.length?'<div class="callout info">Nenhum produto de controle cadastrado. Você pode salvar a ficha normalmente e adicionar produtos depois, em Consumo e custos.</div>':'')+'<div id="technical-materials">'+lines.map((item,i)=>technicalProductLine(i,item)).join('')+'</div><div class="actions">'+btn('Adicionar material ou cortesia','technicalAddLine','smallbtn','plus')+'</div></section>';
}
function careExam(aid){
 const a=state.appointments.find(x=>x.id===aid);if(!a)return;
 const r=careRecord(aid)||{},allowed=['Pendente','Confirmado','Concluído'].includes(a.status);
 if(!allowed){dialog('Ficha de atendimento','<p>'+e(r.notes||'Não há ficha registrada.')+'</p>'+(r.nails?'<p>'+e(r.nails)+'</p>':'')+(r.formatVersion===2?'<p>'+e([r.tech,r.color,r.professional].filter(Boolean).join(' · '))+'</p>'+StudioCare.digits.map(k=>'<div class="listrow"><span>'+e(StudioCare.label(k))+'</span><b>'+e(r.nailsMap[k]?.status)+'</b></div>').join(''):'') ,null);return}
 const history=StudioCare.repairHistory(state,a.client,a.id);
 const oldTech=StudioCare.techniques.includes(r.tech)?r.tech:r.tech?'Outra / não se aplica':'';
 const body='<div class="summary"><strong>'+e(client(a.client).name)+'</strong><p>'+e(service(a.service).name)+' · '+fmt(a.date)+' às '+e(a.time)+'</p></div><p class="small muted">Ficha interna. Esta informação e as fotos não são mostradas no portal das clientes.</p>'+lastCareSummary(a)+'<div class="formgrid">'+select('tech','Técnica aplicada',[['','Não informada'],...StudioCare.techniques],oldTech)+field('professional','Profissional responsável',r.professional||state.settings.professional,'text','required maxlength="120"')+field('color','Cor / produtos e géis utilizados',r.color||'','text','maxlength="300"',true)+field('shape','Formato',r.shape||'','text','maxlength="80"')+field('length','Comprimento',r.length||'','text','maxlength="80"')+field('mold','Marca / modelo do molde F1',r.mold||'','text','maxlength="120"',true)+area('notes','Anamnese, preferências e observações internas',r.notes||'')+'</div>'+technicalProtocolFields(r)+(r.nails?'<div class="callout info"><strong>Mapa de texto anterior (preservado)</strong><p>'+e(r.nails)+'</p></div>':'')+'<h3>Mapa individual das unhas</h3><p class="small muted">Abra cada dedo para registrar numeração, status e reparos. Não avaliada é diferente de íntegra.</p><div class="nail-hands">'+['L','R'].map(hand=>'<section><h3>Mão '+(hand==='L'?'esquerda':'direita')+'</h3>'+StudioCare.digits.filter(k=>k.startsWith(hand)).map(k=>nailFields(k,r,history)).join('')+'</section>').join('')+'</div>'+check('photoAuthorized','Tenho autorização da cliente para registrar essas fotos de forma privada',r.photoAuthorized===true)+'<p class="small muted">As fotos não serão publicadas. A cópia de segurança contém os vínculos; os arquivos devem ser copiados separadamente no Storage. Não inclua documentos ou outras informações que não sejam necessárias ao atendimento. A ficha não altera o estoque nem o valor.</p>';
 dialog('Ficha técnica de atendimento',body,async v=>{
  const current=state.appointments.find(x=>x.id===aid),old=careRecord(aid);
  const record=StudioCare.record(current,old,v,today,id());
  const uploads=StudioCare.digits.filter(k=>v[k+'_photo']?.size>0);
  record.photoAuthorized=!!v.photoAuthorized;
  if((uploads.length||StudioCare.digits.some(k=>record.nailsMap[k].photo))&&!record.photoAuthorized)throw Error('Confirme a autorização para manter as fotos privadas.');
  for(const k of uploads){const f=v[k+'_photo'];if(f.size>1048576||!['image/jpeg','image/png','image/webp'].includes(f.type))throw Error('Foto inválida em '+StudioCare.label(k)+'. Use JPG, PNG ou WebP de até 1 MB.');}
  const epoch=workspaceEpoch;
  for(const k of uploads){record.nailsMap[k].photo=await StudioCloud.uploadNailPhoto(aid,k,v[k+'_photo']);if(epoch!==workspaceEpoch||!StudioCloud.hasSession())throw Error('Sessão encerrada.');}
  const draft=structuredClone(state);draft.exam=draft.exam.filter(x=>x.id!==record.id);draft.exam.push(record);
  await masterCommit(draft,'Ficha técnica salva com segurança.',()=>careExam(aid));
 },'Salvar ficha técnica');
}
async function showNailPhoto(aid,k){
 const r=careRecord(aid),key=r?.nailsMap?.[k]?.photo;
 if(!StudioCare.photoKey(aid,k,key))return notify('Foto não encontrada.');
 const node=document.getElementById('nail-preview-'+k),epoch=workspaceEpoch;if(!node)return;
 node.textContent='Carregando foto privada…';
 try{const src=await StudioCloud.readNailPhoto(key);if(epoch===workspaceEpoch&&node.isConnected&&/^data:image\/(jpeg|png|webp);base64,/.test(src))node.innerHTML='<img class="nail-private-image" alt="Registro privado de '+e(StudioCare.label(k))+'" src="'+e(src)+'">';}
 catch(err){if(node.isConnected)node.textContent=err.message;}
}
function timelineMarkup(rows){
 return rows.length?rows.map(({appointment:a,record:r})=>'<div class="listrow care-timeline"><div><strong>'+e(service(a.service).name)+'</strong><p class="muted small">'+fmt(a.date,{day:'2-digit',month:'2-digit',year:'numeric'})+' · '+e(a.time)+' · '+e(service(a.service).cat||'')+' · '+money(a.price)+'</p>'+(r?'<p class="small">'+e([r.professional,r.tech,r.color].filter(Boolean).join(' · '))+'</p>':'')+(a.notes?'<p class="small muted">'+e(a.notes)+'</p>':'')+'</div><div class="actions">'+status(a.status)+btn('Ver atendimento','appointment:'+a.id,'smallbtn')+(r?btn('Ficha','exam:'+a.id,'smallbtn','edit'):'')+'</div></div>').join(''):empty('Nenhum atendimento neste filtro.');
}
function careTimeline(cid,criteria={}){
 const c=client(cid),rows=StudioCare.history(state,cid),professionals=[...new Set(rows.map(x=>x.record?.professional).filter(Boolean))];
 dialog('Histórico · '+c.name,'<div class="formgrid">'+field('from','De',criteria.from||'','date')+field('to','Até',criteria.to||'','date')+select('service','Procedimento',[['','Todos'],...state.services.map(s=>[s.id,s.name])],criteria.service||'')+select('status','Status',[['','Todos'],'Confirmado','Pendente','Concluído','No show','Cancelado'],criteria.status||'')+select('professional','Profissional',[['','Todas'],...professionals],criteria.professional||'')+'</div>'+nailHistorySummary(cid)+'<h3>Atendimentos</h3>'+timelineMarkup(StudioCare.filterHistory(rows,criteria))+'<div class="actions">'+btn('Histórico de acompanhamento','careClient:'+cid,'smallbtn','message')+btn('Voltar ao perfil','clientProfile:'+cid,'smallbtn')+'</div>',v=>{if(v.from&&v.to&&v.to<v.from)throw Error('Período inválido.');careTimeline(cid,v)},'Aplicar filtros');
}
let careRows=null,careLoading=false,careFilter='all';
const careKinds={post_application:'Pós-aplicação',retention:'Retenção preventiva',birthday:'Aniversário'};
const careLabels={ready:'Pronto para envio',scheduled:'Programado',outside_window:'Fora da janela de contato',paused:'Pausado',done:'Tratado',dismissed:'Dispensado',obsolete:'Cancelado automaticamente',already_booked:'Cliente já agendou',no_consent:'Sem autorização',invalid_visit:'Atendimento indisponível',expired:'Expirado'};
const careReasons={already_booked:'Cliente já possui agendamento futuro',no_consent:'Consentimento retirado ou telefone inválido',invalid_visit:'Atendimento indisponível',manual:'Dispensado manualmente'};
const careOutcomes={satisfied:'Satisfeita',needs_return:'Precisa de retorno',no_response:'Sem resposta'};
const careTime=v=>v?new Date(v).toLocaleString('pt-BR',{timeZone:'America/Sao_Paulo',dateStyle:'short',timeStyle:'short'}):'—';
function careRowsMarkup(rows){
 return rows.length?rows.map(r=>{
  const outcome=r.outcomes?.at(-1),label=r.manual_sent?'Envio manual confirmado':careLabels[r.status]||r.status;
  return '<div class="listrow care-timeline"><div><strong>'+e(r.label)+' · '+e(careKinds[r.kind]||r.kind)+'</strong><p class="small muted">'+e(r.service||'')+' · '+e(r.due_at?careTime(r.due_at):fmt(r.due_on))+'</p><p class="small '+(outcome?.outcome==='needs_return'?'negative':'muted')+'">'+e(label)+(r.reason?' · '+e(careReasons[r.reason]||r.reason):'')+'</p>'+(outcome?'<p class="small"><strong>'+e(careOutcomes[outcome.outcome]||outcome.outcome)+'</strong> · '+e(outcome.note||'')+'</p>':'')+'</div><div class="actions">'+(r.status==='ready'?btn('Preparar mensagem','carePreview:'+r.id,'smallbtn primary','message'):'')+(r.record_status==='open'?btn('Dispensar','careDismiss:'+r.id,'smallbtn'):'')+(r.manual_sent&&r.kind!=='birthday'?btn('Registrar retorno','careOutcome:'+r.id,'smallbtn','edit'):'')+'</div></div>';
 }).join(''):empty('Nenhum acompanhamento neste filtro.');
}
function carePanel(){
 const rows=careRows===null?null:careRows.filter(r=>careFilter==='all'||(careFilter==='pending'?r.record_status==='open':careFilter==='attention'?r.outcomes?.at(-1)?.outcome==='needs_return':r.kind===careFilter));
 return panel('Pós-venda e relacionamento','As tarefas são programadas no banco; o WhatsApp fica manual e o envio deve ser confirmado por você.', '<div class="control-stack care-controls"><div class="actions">'+btn('Configurar janela','careWindow','smallbtn','settings')+btn('Atualizar fila','careRefresh','smallbtn','clock')+'</div><div class="tabs care-filter">'+[['all','Todos'],['pending','Pendentes'],['attention','Atenção'],['post_application','Pós-aplicação'],['retention','Retenção'],['birthday','Aniversários']].map(([k,l])=>btn(l,'careFilter:'+k,careFilter===k?'smallbtn primary':'smallbtn')).join('')+'</div></div>'+(rows===null?empty('Atualize a fila para consultar os acompanhamentos.'):careRowsMarkup(rows)));
}
async function refreshCare(cid=''){
 if(careLoading||!StudioCloud.hasSession()||StudioCloud.isBlocked())return false;
 careLoading=true;const epoch=workspaceEpoch;
 try{
  if(!cid)await StudioCloud.careTask('refresh');
  const r=await StudioCloud.careTask('list',cid?{client:cid}:{});
  if(epoch!==workspaceEpoch||!StudioCloud.hasSession())return;
  if(!Array.isArray(r))throw Error('Resposta de acompanhamento inválida.');
  if(cid)dialog('Acompanhamento · '+client(cid).name,careRowsMarkup(r)+'<div class="actions">'+btn('Voltar ao perfil','clientProfile:'+cid,'smallbtn')+'</div>',null);
  else{careRows=r;if(page==='automations')render();}return true;
 }catch(err){notify(err.message);return false}finally{careLoading=false}
}
function careWindow(){
 form('Horário de contato',field('start','Início',state.settings.careStart||'09:00','time','required')+field('end','Fim',state.settings.careEnd||'18:00','time','required')+'<p class="small muted field full">São horários de Brasília. Fora da janela, o envio sugerido aguarda o próximo período. Não altera sua agenda de atendimento.</p>',async v=>{if(v.start>=v.end)throw Error('O início deve ser anterior ao fim.');const draft=structuredClone(state);Object.assign(draft.settings,{careStart:v.start,careEnd:v.end});await masterCommit(draft,'Janela de contato salva.');});
}
async function carePreview(rid){
 const epoch=workspaceEpoch;
 try{
  const r=await StudioCloud.careTask('preview',{id:rid});
  if(epoch!==workspaceEpoch||!StudioCloud.hasSession())return;
  if(!/^\+55\d{10,11}$/.test(r.phone))throw Error('Telefone indisponível.');
  const message=String(r.message||'').replaceAll('{{link_agendamento}}',new URL('./cliente.html',location.href).href);
  dialog('Preparar mensagem · '+r.label,'<p class="small muted">Revise a mensagem. Abra o WhatsApp, envie manualmente e só depois confirme o envio abaixo.</p><textarea id="care-message" rows="6">'+e(message)+'</textarea>'+whatsappDraftActions('care',rid)+check('confirmed','Confirmo que enviei a mensagem à cliente',false)+check('next','Preparar o próximo contato após registrar',false),async v=>{if(!v.confirmed)throw Error('Confirme apenas depois de enviar.');await StudioCloud.careTask('sent',{id:rid,confirmed:true});close();notify('Envio manual registrado.');await refreshCare();if(v.next)await nextWhatsApp()},'Registrar envio');
 }catch(err){notify(err.message)}
}
async function careWhats(rid){
 const field=document.getElementById('care-message');if(!field)return;const epoch=workspaceEpoch;
 // Reserve a browser tab only in response to this click, then verify consent again.
 const target=window.open('about:blank','_blank');if(!target)return notify('Permita a abertura de uma nova aba e tente novamente.');target.opener=null;
 try{const r=await StudioCloud.careTask('preview',{id:rid});if(epoch!==workspaceEpoch||!/^\+55\d{10,11}$/.test(r.phone)||!StudioCloud.hasSession()||!field.isConnected)throw Error('Mensagem indisponível.');target.location.href='https://wa.me/'+r.phone.slice(1)+'?text='+encodeURIComponent(field.value);}
 catch(err){target.close();notify(err.message)}
}
function careOutcome(rid){
 form('Registrar retorno da cliente',select('outcome','Resultado',Object.entries(careOutcomes),'satisfied')+area('note','Observação privada (até 500 caracteres)',''),async v=>{if(String(v.note||'').length>500)throw Error('Observação muito longa.');await StudioCloud.careTask('outcome',{id:rid,outcome:v.outcome,note:v.note});close();notify('Retorno registrado.');await refreshCare()});
}
async function careDismiss(rid){if(!window.confirm('Dispensar este acompanhamento?'))return;try{await StudioCloud.careTask('dismiss',{id:rid});close();notify('Acompanhamento dispensado.');await refreshCare()}catch(err){notify(err.message)}}
function careRule(r){
 const fixed=r.id==='r5'?'2h após concluir, se não houver novo agendamento':r.id==='r3'?'Aniversário às 09h':'';
 form('Editar automação', (r.id==='r4'?field('delayHours','Horas após concluir uma aplicação',r.delayHours||48,'number','min="1" max="720" step="1" required',true):'<p class="field full muted">'+e(fixed)+'</p>')+area('text','Template da mensagem',r.id==='r5'&&r.text==='Que tal reservar seu próximo horário?'?'Olá, {{nome_cliente}}! Que tal reservar seu próximo horário? {{link_agendamento}}':r.text)+check('on','Ativar a regra para os próximos eventos',r.on)+'<p class="small muted field full">Variáveis: {{nome_cliente}}, {{procedimento}}, {{link_agendamento}}. A fila é automática; o envio é manual. Não são criadas tarefas retroativas.</p>',async v=>{
  const text=String(v.text||'').trim();if(!text||text.length>2000)throw Error('Informe uma mensagem de até 2000 caracteres.');
  const draft=structuredClone(state),item=draft.rules.find(x=>x.id===r.id);Object.assign(item,{text,on:!!v.on,when:r.id==='r4'?Number(v.delayHours)+'h após concluir':fixed});if(r.id==='r4')item.delayHours=StudioRules.number(v.delayHours,'Horas',1,720,true);await masterCommit(draft,'Regra de acompanhamento salva.');
 });
}

function appointment(aid){let a=state.appointments.find(a=>a.id===aid);if(!a)return;let c=client(a.client),s=service(a.service);dialog('Detalhes do atendimento','<div class="listrow"><div><h3>'+e(c.name)+'</h3><p class="muted">'+e(s.name)+'</p></div>'+apptStatus(a)+'</div><div class="listrow"><span>Horário</span><b>'+fmt(a.date)+' · '+e(a.time)+'</b></div><div class="listrow"><span>Duração</span><b>'+a.duration+' min</b></div><div class="listrow"><span>Valor</span><b>'+money(a.price)+'</b></div><div class="listrow"><span>Observações</span><span>'+e(a.notes||'—')+'</span></div>'+addonSummary(a.addons)+attendanceDetails(a)+clientAttention(c)+lastCareSummary(a)+'<div class="callout info">Ao concluir um atendimento, apenas o saldo ainda não recebido será lançado; o cashback é atualizado. O consumo é registrado separadamente na aba Consumo e custos.</div>'+pixAppointmentPanel(a)+(['Concluído','Cancelado','No show'].includes(a.status)?(a.status==='Concluído'?(a.cost>0?'<div class="listrow"><span>Custo histórico de materiais</span><b>'+money(a.cost)+'</b></div>':'')+'<div class="listrow"><span>Pagamento</span><b>'+e(a.paymentMethod||'Não informado')+'</b></div>':'<div class="callout">Atendimento encerrado.</div>'):'<div class="actions">'+btn('Concluir e receber','complete:'+a.id,'primary','check')+btn('Editar adicionais','appointmentAddons:'+a.id,'smallbtn','edit')+btn('Confirmar','confirm:'+a.id,'smallbtn')+btn('No show','noshow:'+a.id,'danger smallbtn')+btn('Cancelar','cancel:'+a.id,'smallbtn')+'</div>')+'<div class="actions" style="margin-top:12px">'+btn(careRecord(a.id)?'Consultar ficha':'Ficha de atendimento','exam:'+a.id,'smallbtn','edit')+btn('Ver perfil','clientProfile:'+a.client,'smallbtn')+btn('Pagamentos da cliente','clientAccount:'+a.client,'smallbtn','cash')+'</div>',null)}
function appointmentAddonsForm(aid){
 const a=state.appointments.find(x=>x.id===aid);
 if(!a||!['Pendente','Confirmado'].includes(a.status))return;
 if((a.addons||[]).some(x=>!StudioRules.compatibleAddons(state,a.service).some(y=>y.id===x.id)))return notify('Há adicionais históricos que não estão mais vinculados. Preserve o atendimento ou restaure o vínculo antes de editar.');
 const old=StudioRules.addonTotals(a.addons||[]),basePrice=StudioRules.roundMoney(a.price-old.price),baseDuration=a.duration-old.duration;
 const quote=()=>{const lines=StudioRules.addonLines(state,a.service,a.date,addonSelection(document.getElementById('modalForm'))),total=StudioRules.addonTotals(lines);return {...a,addons:lines,price:StudioRules.roundMoney(basePrice+total.price),duration:baseDuration+total.duration}};
 form('Editar adicionais', '<div class="field full"><p>Atualize a quantidade dos adicionais. O valor-base do atendimento é preservado.</p>'+adminAddonFields(a.service,a.addons||[])+'</div><div class="summary field full" id="addon-edit-quote"></div>',async ()=>{
  const next=quote();const warnings=StudioRules.adminSlotWarnings(state,next,a.id);if(next.duration>a.duration&&warnings.length&&!window.confirm('O ajuste gera um encaixe administrativo. '+warnings.join(' ')+' Confirma?'))return;
  if(StudioRules.netPrice(next)<Math.max(StudioRules.pixAdvance(state,a.id).received,Number(a.portalSignalRequired||0)))throw Error('O valor não pode ficar abaixo do sinal obrigatório ou já recebido.');
  const draft=structuredClone(state);draft.appointments[draft.appointments.findIndex(x=>x.id===aid)]=next;
  await masterCommit(draft,'Adicionais atualizados.',()=>{close();render()});
 },'Salvar adicionais');
 const update=()=>{const el=document.getElementById('addon-edit-quote');try{const n=quote();el.textContent=money(n.price)+' · '+n.duration+' min';if(n.duration>a.duration){const warn=StudioRules.adminSlotWarnings(state,n,a.id);if(warn.length)el.innerHTML+='<div class="callout">'+warn.map(w=>'<p>'+e(w)+'</p>').join('')+'</div>'}}catch(err){el.textContent=err.message}};
 document.getElementById('modalForm').addEventListener('input',update);update();
}
function complete(aid){
 const a=state.appointments.find(x=>x.id===aid);if(!a||['Concluído','Cancelado','No show'].includes(a.status))return;
 const adv=StudioRules.pixAdvance(state,aid).received,remaining=StudioRules.roundMoney(StudioRules.netPrice(a)-adv);
 const summary='<div class="summary field full">Valor total: <strong>'+money(a.price)+'</strong><p>Desconto de cashback: '+money(StudioRules.discount(a))+'</p><p>Sinal já recebido: '+money(adv)+'</p><p>Saldo a receber: <strong>'+money(remaining)+'</strong></p></div>';
 form('Concluir e receber · '+client(a.client).name,summary+
  (remaining>0?paymentFields({method:'Pix'})+cardTypeField()+check('confirmed','Conferi o recebimento integral do saldo.',false):'<p class="muted field full">O saldo está quitado pelo sinal ou cashback.</p>')+
  '<div class="field full"><h3>Valor pago a mais (opcional)</h3><p class="small muted">Registre separadamente a diferença real, sem alterar o preço do procedimento. Se for crédito para outra visita, ajuste o saldo individual no perfil.</p></div>'+
  field('extraAmount','Valor extra (R$)',0,'number','min="0" step=".01"')+select('extraMethod','Forma do valor extra',StudioRules.methods,'Pix')+field('extraReason','Motivo / descrição do extra','','text','maxlength="300"',true)+check('extraConfirmed','Conferi também o recebimento do valor extra.',false),
  async v=>{
   if(remaining>0&&!v.confirmed)throw Error('Confirme o recebimento do saldo.');
   const extraAmount=Number(v.extraAmount||0);if(!Number.isFinite(extraAmount)||extraAmount<0)throw Error('Valor extra inválido.');
   if(extraAmount>0&&!String(v.extraReason||'').trim())throw Error('Informe o motivo do valor extra.');
   const extra=extraAmount>0?{amount:extraAmount,method:v.extraMethod,desc:v.extraReason,confirmed:!!v.extraConfirmed}:null;
   const method=remaining>0?v.method:StudioRules.netPrice(a)===0&&StudioRules.discount(a)>0?'Cashback':'Pix';
   const draft=StudioRules.completeAppointment(state,aid,{today,id,method,parts:paymentParts(v),cardKind:v.cardKind,extra});
   await masterCommit(draft,'Atendimento concluído; recebimentos e fidelidade atualizados.',()=>appointment(aid));
  },'Confirmar conclusão e recebimento');
 if(remaining>0){bindPaymentFields();bindCardType();}
}

function clientForm(cid=''){if(cid&&archiveRows('clients').some(x=>x.id===cid&&isArchived(x)))return notify('Restaure este cadastro antes de editar.');let c=state.clients.find(x=>x.id===cid)||{id:id(),name:'',phone:'',email:'',birth:'',last:'',cashback:0,notes:'',noshow:0,consent:false};form(cid?'Editar cliente':'Cadastrar cliente',field('name','Nome completo',c.name,'text','required',true)+field('phone','WhatsApp (+55, DDD e número)',c.phone||'+55','tel','maxlength="30" placeholder="+55 (47) 99999-9999"')+field('email','E-mail (opcional)',actualEmail(c.email),'email','maxlength="254"')+field('birth','Data de nascimento (para acesso ao portal)',c.birth?.length===5?'':c.birth,'date')+field('last','Última manutenção',c.last,'date')+field('cancelNoticeHours','Antecedência para cancelar/reagendar (horas; vazio = regra geral)',c.cancelNoticeHours??'','number','min="0" max="8760" step="1" placeholder="Regra geral"')+check('onlineBookingBlocked','Suspender agendamento online desta cliente (privado)',c.onlineBookingBlocked===true)+'<p class="field full small muted">A cliente continuará acessando o portal, mas não receberá horários para reserva ou reagendamento. A agenda e os atendimentos existentes não serão alterados. Você poderá agendar manualmente e reativar o acesso quando quiser.</p>'+area('notes','Observações internas',c.notes)+'<p class="field full muted small">Ex.: “Demoro 30 minutos a mais no procedimento Alongamento” (use o nome exato do serviço) ou “Costuma atrasar o pagamento”. As clientes não veem este campo.</p>'+check('consent','Cliente autorizou mensagens de WhatsApp (marque apenas se confirmado)',c.consent)+check('emailNotifications','Cliente autorizou avisos de agendamento por e-mail',c.emailNotifications)+check('maintenanceEmailConsent','Cliente autorizou lembretes de manutenção por e-mail',c.maintenanceEmailConsent)+check('slotAlerts','Cliente autorizou avisos de vagas disponíveis (portal e, se permitido, e-mail)',c.slotAlerts),async v=>{let p=normalizePhone(v.phone),email=v.email.toLowerCase().trim();if(email.endsWith('.invalid'))throw Error('Informe um e-mail válido ou deixe o campo vazio.');if(!email)email=c.email?.endsWith('.invalid')?c.email:'portal-'+c.id+'@pintart.invalid';if(!v.name.trim())throw Error('Informe o nome completo.');if(state.clients.some(x=>x.id!==c.id&&(String(x.email).toLowerCase()===email||(p&&x.phone===p))))throw Error('E-mail ou WhatsApp já cadastrado.');const changed={...c,...v,name:v.name.trim(),email,phone:p,consent:!!v.consent,emailNotifications:!!actualEmail(email)&&!!v.emailNotifications,maintenanceEmailConsent:!!actualEmail(email)&&!!v.maintenanceEmailConsent,slotAlerts:!!v.slotAlerts,birth:v.birth};if(v.cancelNoticeHours==='')delete changed.cancelNoticeHours;else changed.cancelNoticeHours=StudioRules.number(v.cancelNoticeHours,'Antecedência de cancelamento e reagendamento',0,8760,true);if(v.onlineBookingBlocked)changed.onlineBookingBlocked=true;else delete changed.onlineBookingBlocked;const draft=structuredClone(state);const index=draft.clients.findIndex(x=>x.id===c.id);if(index<0)draft.clients.push(changed);else draft.clients[index]=changed;await masterCommit(draft,'Cadastro salvo e sincronizado.');});const ef=document.getElementById('f_email');ef?.addEventListener('input',()=>{const f=ef.form;for(const name of ['emailNotifications','maintenanceEmailConsent']){const input=f?.elements[name];if(input)input.checked=false}})}
function clientAttention(c){
 const list=state.services.map(s=>({s,n:StudioRules.noteExtraMinutes(c.notes,s.name)})).filter(x=>x.n>0);
 const risk=StudioRules.paymentAttention(c.notes),pending=StudioRules.overdueClientEntries(state,c.id,today);
 if(!list.length&&!risk&&!pending.length)return '';
 return '<div class="callout info"><strong>Orientações internas</strong>'+list.map(({s,n})=>'<p>'+e(s.name)+': '+(c.custom?.[s.id]!=null?'duração manual de '+e(c.custom[s.id])+' min tem prioridade.':'+'+e(n)+' min adicionados às próximas reservas.')+'</p>').join('')+
 (risk?'<p>Atenção ao prazo de pagamento. Confira a condição antes do atendimento.</p>':'')+
 (pending.length?'<p>'+e(pending.length)+' recebimento(s) vencido(s) · '+money(pending.reduce((n,x)=>n+Number(x.amount),0))+'</p>'+btn('Preparar lembrete','paymentReminder:'+c.id,'smallbtn'):'')+'</div>';
}
function paymentFollowUpPanel(){
 const clients=state.clients.filter(c=>StudioRules.paymentAttention(c.notes)||StudioRules.overdueClientEntries(state,c.id,today).length);
 return panel('Acompanhamento de pagamentos','Alertas privados a partir das observações e dos recebimentos vinculados. Não enviamos cobrança sem conferência.',clients.length?clients.map(c=>'<div class="listrow"><div><strong>'+e(c.name)+'</strong>'+clientAttention(c)+'</div>'+btn('Perfil','clientProfile:'+c.id,'smallbtn')+archiveButton('clients',c.id)+'</div>').join(''):empty('Nenhuma atenção de cobrança no momento.'),btn('Saldos individuais','workspaceBilling','smallbtn'));
}
function paymentReminder(cid){
 const c=state.clients.find(x=>x.id===cid);
 if(!c)return;
 const entries=StudioRules.overdueClientEntries(state,cid,today);
 if(!entries.length)return notify('Não há recebimento vencido vinculado a esta cliente.');
 const total=entries.reduce((n,x)=>n+Number(x.amount),0);
 const message='Olá, '+c.name.split(' ')[0]+'! Tudo bem? Passando para lembrar do pagamento de '+money(total)+' que consta pendente em nosso controle. Se já realizou o pagamento, por favor nos avise para conferirmos. Obrigada, '+state.settings.studio+'.';
 dialog('Lembrete de pagamento','<p>Confira o valor e o histórico antes de enviar. A observação interna não é incluída na mensagem.</p>'+entries.map(x=>'<div class="listrow"><span>'+e(x.desc)+' · '+fmt(x.date)+'</span><b>'+money(x.amount)+'</b></div>').join('')+'<div class="field"><label for="payment-draft">Mensagem editável</label><textarea id="payment-draft" rows="5">'+e(message)+'</textarea></div><div class="actions">'+btn('Copiar mensagem','copyPaymentDraft','smallbtn')+(c.consent&&/^\+55\d{10,11}$/.test(c.phone)?btn('Abrir WhatsApp','sendPaymentDraft:'+c.id,'primary smallbtn'):'<p class="muted small">WhatsApp só disponível com autorização registrada.</p>')+'</div>',null);
}
function clientProfileMetric(label,value){return '<div class="client-profile-metric"><span>'+e(label)+'</span><strong>'+value+'</strong></div>';}
function clientProfileGroup(title,actions){return '<section class="client-profile-group"><h3>'+e(title)+'</h3><div class="client-profile-actions">'+actions+'</div></section>';}
function clientEmergencyMarkup(data){
 const name=String(data?.emergency_name||'').trim(),raw=String(data?.emergency_phone||'').trim();
 let phone='';try{phone=PintartPhone.normalize(raw)}catch{}
 const whatsapp=phone?PintartPhone.whatsappUrl(phone):'';
 return '<div class="client-emergency-details">'+(name?'<strong>'+e(name)+'</strong>':'<strong>Nome não cadastrado</strong>')+(raw?'<span>'+e(PintartPhone.displayPhone(raw))+'</span>':'<span>Telefone não cadastrado</span>')+'</div>'+
 (phone?'<div class="client-emergency-actions"><a class="btn primary" href="tel:'+e(phone)+'">Ligar</a>'+(whatsapp?'<a class="btn" href="'+e(whatsapp)+'" target="_blank" rel="noopener noreferrer">'+icon('message')+' WhatsApp</a>':'')+'</div>':raw?'<p class="small muted">Confira o telefone cadastrado antes de ligar.</p>':'');
}
async function loadClientEmergency(cid,target){
 if(!target)return;
 const epoch=workspaceEpoch;
 try{
  const data=await StudioCloud.customerWorkspace('admin_profile',{client_id:cid});
  if(!state||!StudioCloud.hasSession()||epoch!==workspaceEpoch||!target.isConnected)return;
  target.innerHTML=clientEmergencyMarkup(data);
 }catch{
  if(state&&epoch===workspaceEpoch&&target.isConnected)target.textContent='Não foi possível consultar o contato. Abra Dados pessoais para tentar novamente.';
 }
}
const clientFlagLabels={green:'Verde · sem restrição individual',yellow:'Amarela · atenção',red:'Vermelha · restrição'};
function clientPaymentFlagMarkup(c){
 const policy=StudioRules.clientPaymentPolicy(c);
 return '<span class="'+(policy.flag==='green'?'positive':policy.flag==='red'?'negative':'muted')+'">'+e(clientFlagLabels[policy.flag])+'</span> · '+policy.percent+'% antecipado';
}
function clientPaymentPolicyForm(cid){
 const c=client(cid),policy=StudioRules.clientPaymentPolicy(c);
 form('Classificação e pagamento · '+c.name,
   select('flag','Classificação interna',Object.entries(clientFlagLabels),policy.flag,true)+
   field('percent','Pagamento antecipado (%)',policy.percent,'number','min="0" max="100" step="1"',true)+
   '<p class="field full small muted">Uma falta sem aviso define a classificação vermelha e 100%. Você pode mudar a classificação e o percentual a qualquer momento. Verde remove a restrição individual, sem apagar o histórico de faltas. O sinal de novos alongamentos é independente.</p>',
   async v=>{const draft=structuredClone(state),i=draft.clients.findIndex(x=>x.id===cid);if(i<0)throw Error('Cliente não encontrada.');draft.clients[i]=StudioRules.setClientPaymentPolicy(draft.clients[i],v.flag,v.percent);await masterCommit(draft,'Classificação individual salva.',()=>clientProfile(cid));});
 const flag=document.getElementById('f_flag'),percent=document.getElementById('f_percent');
 const sync=(changed=false)=>{if(!flag||!percent)return;percent.disabled=flag.value==='green';if(flag.value==='green')percent.value='0';else if(changed)percent.value=flag.value==='red'?'100':'50';};
 flag?.addEventListener('change',()=>sync(true));sync();
}
function cardTypeField(){return select('cardKind','Tipo de cartão',[['Não especificado','Não especificado'],['Crédito','Crédito'],['Débito','Débito']],'Não especificado',true);}
function paymentParts(v){return Object.fromEntries(StudioRules.methods.map((m,i)=>[m,v['pay'+i]]));}
function bindCardType(){
 const f=document.getElementById('modalForm'),input=f?.elements.cardKind;if(!input)return;
 const update=()=>{const show=f.elements.method?.value==='Cartão'||f.elements.method?.value==='Misto';input.closest('.field').hidden=!show;};
 f.elements.method?.addEventListener('change',update);update();
}
function clientAccount(cid){
 const c=client(cid),rows=StudioRules.clientFinancialRows(state,cid);
 const received=rows.filter(l=>l.type==='Entrada'&&l.status==='Pago').reduce((n,l)=>n+Number(l.amount),0);
 const refunds=rows.filter(l=>l.type==='Saída'&&l.status==='Pago'&&(l.pixRefundFor||l.financeAdjustment==='refund'||l.courseEntryKind==='refund')).reduce((n,l)=>n+Number(l.amount),0);
 const due=rows.filter(l=>l.type==='Entrada'&&l.status==='Pendente').reduce((n,l)=>n+Number(l.amount),0);
 const upcoming=state.appointments.filter(a=>a.client===cid&&['Confirmado','Pendente'].includes(a.status)).sort((a,b)=>a.date.localeCompare(b.date));
 dialog('Pagamentos · '+c.name,
 '<div class="agenda-cash-day client-cash-summary"><div><span>Recebido (bruto)</span><strong>'+money(received)+'</strong></div><div><span>Em aberto (cobranças)</span><strong>'+money(due)+'</strong></div><div><span>Estornos identificados</span><strong>'+money(refunds)+'</strong></div></div>'+
 '<div class="actions">'+btn('Registrar recebimento avulso','clientMoney:'+cid+':receive','primary','cash')+btn('Criar cobrança avulsa','clientMoney:'+cid+':charge','smallbtn','plus')+btn('Saldo / crédito manual','workspaceBalance:'+cid,'smallbtn')+'</div>'+
 '<section class="client-payment-section"><h3>Atendimentos a receber</h3>'+(upcoming.length?upcoming.map(a=>'<div class="listrow"><div><strong>'+e(service(a.service).name)+'</strong><small>'+fmt(a.date)+' · '+e(a.time)+' · Restante '+money(Math.max(0,StudioRules.netPrice(a)-StudioRules.pixAdvance(state,a.id).received))+'</small></div>'+btn('Abrir atendimento','appointment:'+a.id,'smallbtn')+'</div>').join(''):empty('Nenhum atendimento em aberto.'))+'</section>'+
 '<section class="client-payment-section"><h3>Histórico financeiro</h3>'+(rows.length?rows.map(l=>'<div class="listrow client-money-row"><div><strong>'+e(l.desc)+'</strong><small>'+fmt(l.date,{day:'2-digit',month:'2-digit',year:'numeric'})+' · '+status(l.status)+'</small>'+(l.status==='Pago'?'<small>'+paymentLabel(l)+'</small>':'')+'</div><div><strong>'+money(l.amount)+'</strong>'+(StudioRules.canSettleClientCharge(l,cid)?btn('Receber','clientSettle:'+cid+':'+l.id,'smallbtn'):'')+'</div></div>').join(''):empty('Nenhum lançamento financeiro vinculado.'))+'</section>',null);
}
function clientMoneyForm(cid,mode,lid=''){
 const old=lid?state.ledger.find(l=>l.id===lid):null,charge=mode==='charge';
 if(lid&&!StudioRules.canSettleClientCharge(old,cid))return notify('Cobrança indisponível.');
 form((charge?'Criar cobrança':old?'Receber cobrança':'Recebimento avulso')+' · '+client(cid).name,
 '<p class="field full small muted">'+(charge?'Cria um valor a receber, sem movimentar o caixa.':old?'O pagamento reduz o valor pendente; se parcial, o restante permanece na cobrança.':'Use para valores independentes de um atendimento. Para quitar um procedimento, abra-o na agenda e use Concluir e receber, evitando lançamento em duplicidade.')+'</p>'+
 (old?'<div class="field full summary">'+e(old.desc)+' · Saldo '+money(old.amount)+'</div>':field('desc','Descrição / motivo','','text','required maxlength="500"',true))+
 field('date',charge?'Vencimento':'Data efetiva do recebimento',today,'date','required '+(charge?'':'max="'+today+'"'))+
 field('amount','Valor (R$)',old?.amount??'','number','min=".01" step=".01" required '+(old?'max="'+old.amount+'"':''))+
 (charge?'':paymentFields({method:'Pix'})+cardTypeField()+field('receiptRef','Referência do comprovante (opcional)','','text','maxlength="200"',true)+check('confirmed','Conferi o recebimento efetivo.',false)),
 async v=>{
  const input={...v,mode,parts:paymentParts(v),confirmed:!!v.confirmed};
  const draft=old?StudioRules.settleClientCharge(state,cid,lid,input,{id,today}):StudioRules.addClientEntry(state,cid,input,{id,today});
  await masterCommit(draft,charge?'Cobrança criada.':'Recebimento registrado no financeiro.',()=>clientAccount(cid));
 },charge?'Criar cobrança':'Registrar recebimento');
 if(!charge){bindPaymentFields();bindCardType();}
}
function clientProfile(cid){
 const c=client(cid),a=state.appointments.filter(a=>a.client===cid).sort((a,b)=>b.date.localeCompare(a.date)),cost=a.reduce((s,x)=>s+(x.cost||0),0);
 const contact=PintartPhone.whatsappUrl(c.phone),phone=e(PintartPhone.displayPhone(c.phone)||'—');
 dialog('Perfil · '+c.name,'<div class="client-profile-layout">'+
  '<section class="client-emergency-card" aria-labelledby="client-emergency-title"><div class="client-emergency-head"><h3 id="client-emergency-title">'+icon('alert')+' Contato de emergência</h3>'+btn('Cadastrar / editar','workspaceProfile:'+cid,'smallbtn','edit')+'</div><div id="client-emergency-contact" aria-live="polite"><p class="muted">Consultando contato…</p></div></section>'+
  '<section class="client-profile-summary" aria-label="Resumo da cliente">'+
  clientProfileMetric('Agendamento online (privado)','<span class="'+(c.onlineBookingBlocked===true?'negative':'positive')+'">'+(c.onlineBookingBlocked===true?'Suspenso':'Liberado')+'</span>')+
  clientProfileMetric('WhatsApp',contact?'<a href="'+e(contact)+'" target="_blank" rel="noopener noreferrer">'+phone+'</a>':phone)+
  clientProfileMetric('Próxima manutenção',e(fmt(nextMaint(c))))+
  clientProfileMetric('Fidelidade',money(c.cashback))+
  clientProfileMetric('Custo histórico de materiais',money(cost))+
  clientProfileMetric('Faltas',e(c.noshow??0))+clientProfileMetric('Pagamento antecipado (privado)',clientPaymentFlagMarkup(c))+'</section>'+
  '<section class="client-profile-notes"><h3>Observações internas</h3><p>'+e(c.notes||'Sem observações')+'</p>'+clientAttention(c)+'</section>'+
  '<div class="client-profile-groups">'+
  clientProfileGroup('Cadastro e acesso',btn('Dados pessoais','workspaceProfile:'+cid,'smallbtn')+btn('Editar cadastro','client:'+cid,'smallbtn','edit')+btn('Ciências e termos','portalAccepts:'+cid,'smallbtn')+btn('Acesso por telefone','phoneManage:'+cid,'smallbtn'))+
  clientProfileGroup('Financeiro e regras',btn('Pagamentos e cobranças','clientAccount:'+cid,'primary smallbtn','cash')+btn('Saldo e cobrança','workspaceBalance:'+cid,'smallbtn')+btn('Duração personalizada','duration:'+cid,'smallbtn')+btn('Classificação e pagamento','clientPaymentPolicy:'+cid,'smallbtn','settings')+btn('Perdoar faltas','forgive:'+cid,'smallbtn'))+
  clientProfileGroup('Atendimentos e histórico',btn('Referências enviadas','workspaceInspiration:'+cid,'smallbtn')+btn('Acompanhamentos','careClient:'+cid,'smallbtn','message')+btn('Filtrar histórico','careTimeline:'+cid,'smallbtn','list'))+
  '</div><section class="client-profile-history">'+nailHistorySummary(cid)+'<h3>Linha do tempo</h3>'+timelineMarkup(StudioCare.history(state,cid).slice(0,15))+(a.length>15?btn('Ver todo o histórico','careTimeline:'+cid,'smallbtn'):'')+'</section></div>',null);
 loadClientEmergency(cid,modalEl.querySelector('#client-emergency-contact'));
}
// Separate customer workspace: no PII or images are cached in the main business snapshot.
let workspaceEpoch=0,workspaceBalances=null;
async function workspaceQuery(action,args={},fn){
 const epoch=workspaceEpoch;
 try{const result=await StudioCloud.customerWorkspace(action,args);if(state&&StudioCloud.hasSession()&&epoch===workspaceEpoch&&fn)fn(result);return result}
 catch(err){if(state&&epoch===workspaceEpoch)notify(err.message);return null}
}
function customerBalancePanel(){
 const items=workspaceBalances;
 return '<div class="callout info">Créditos e débitos individuais não movimentam o caixa automaticamente. Registre somente diferenças não lançadas no financeiro. O valor devido soma recebimentos vencidos e o saldo devedor manual; o cashback permanece separado.</div>'+
 (items===null?empty('Consultando saldos no banco…'):table(['Cliente','Saldo manual','Crédito disponível','Valores vencidos',''],items.filter(x=>match(x)).map(x=>[e(x.name),'<strong class="'+(x.balance<0?'negative':x.balance>0?'positive':'')+'">'+money(x.balance)+'</strong>',money(x.credit),'<strong class="'+(x.overdue>0?'negative':'')+'">'+money(x.overdue)+'</strong>',btn('Gerenciar','workspaceBalance:'+x.id,'smallbtn')]),'',true));
}
async function refreshCustomerBalances(){
 await workspaceQuery('admin_balances',{},data=>{workspaceBalances=data;if(page==='finance'&&tab==='billing')render()});
}
function openCustomerBalance(cid){
 return workspaceQuery('admin_balance',{client_id:cid},data=>{
   const events=data.events||[],eventId=id();
   form('Saldo e cobrança · '+client(cid).name,
     '<div class="field full"><div class="listrow"><span>Saldo manual atual</span><b>'+money(data.balance)+'</b></div><div class="listrow"><span>Crédito</span><b>'+money(data.credit)+'</b></div><div class="listrow"><span>Recebimentos vencidos no financeiro</span><b>'+money(data.ledger_overdue)+'</b></div><div class="listrow"><span>Total em atraso</span><b>'+money(data.overdue)+'</b></div>'+(Number(data.overdue)>0?btn('Preparar cobrança','workspaceBalanceReminder:'+cid,'smallbtn'):'')+'</div>'+
     select('mode','Operação',[['credit','Adicionar crédito'],['debit','Adicionar débito'],['set','Definir saldo manual (positivo ou negativo)']],'credit',true)+field('amount','Valor (R$)','','number','step=".01" required',true)+field('reason','Motivo do ajuste','','text','required maxlength="300"',true)+
     '<p class="field full small muted">Os ajustes são registrados no histórico. Para corrigir um lançamento, faça outro ajuste. Não duplique cobranças do financeiro e não use este registro como comprovante de pagamento.</p><div class="field full"><h3>Histórico de ajustes</h3>'+ (events.length?events.map(ev=>'<div class="listrow"><div><strong>'+e(ev.reason)+'</strong><p class="small muted">'+e(new Date(ev.created_at).toLocaleString('pt-BR',{timeZone:'America/Sao_Paulo'}))+'</p></div><b class="'+(ev.amount<0?'negative':'positive')+'">'+money(ev.amount)+'</b></div>').join(''):empty('Nenhum ajuste registrado.'))+'</div>',
     async v=>{
       const amount=Number(v.amount),mode=v.mode;if(!Number.isFinite(amount)||v.amount===''||(mode!=='set'&&amount<=0))throw Error('Informe um valor válido.');
       const delta=StudioRules.roundMoney(mode==='set'?amount-Number(data.balance):mode==='debit'?-amount:amount);
       if(!delta)throw Error('O saldo já é este.');if(!confirm('Registrar ajuste de '+money(delta)+'? Novo saldo manual: '+money(Number(data.balance)+delta)+'.'))return;
       const result=await StudioCloud.customerWorkspace('admin_balance_add',{client_id:cid,amount:delta.toFixed(2),reason:v.reason,expected_balance:data.balance,event_id:eventId});
       if(!state||!StudioCloud.hasSession())return;notify('Saldo registrado.');close();if(page==='finance'&&tab==='billing')await refreshCustomerBalances();openCustomerBalance(cid);
     },'Registrar ajuste');
 });
}
function customerBalanceReminder(cid){
 return workspaceQuery('admin_balance',{client_id:cid},data=>{
   const c=client(cid);if(Number(data.overdue)<=0)return notify('Não há valor em atraso.');
   const message='Olá, '+c.name.split(' ')[0]+'! Tudo bem? Consta um valor de '+money(data.overdue)+' em atraso no nosso controle. '+(Number(data.credit)>0?'Também registramos '+money(data.credit)+' de crédito, a conferir com o estúdio. ':'')+'Se já pagou, por favor nos avise para conferirmos. Obrigada, '+state.settings.studio+'.';
   dialog('Preparar cobrança · '+c.name,'<div class="callout info">Confira o saldo, o crédito e os pagamentos recentes antes de enviar. O WhatsApp será aberto com uma mensagem editável, sem envio automático.</div><div class="field"><label for="payment-draft">Mensagem</label><textarea id="payment-draft" rows="6">'+e(message)+'</textarea></div><div class="actions">'+btn('Copiar mensagem','copyPaymentDraft','smallbtn')+(c.consent&&/^\+55\d{10,11}$/.test(c.phone)?btn('Abrir WhatsApp','workspaceSendReminder:'+cid,'primary smallbtn'):'<p class="small muted">WhatsApp exige autorização de contato registrada.</p>')+'</div>',null);
 });
}
function openPendingProfiles(){
 return workspaceQuery('admin_pending',{},rows=>dialog('Alterações de cadastro',rows.length?rows.map(x=>'<div class="listrow"><div><strong>'+e(x.name)+'</strong><p class="small muted">Aguardando conferência</p></div>'+btn('Analisar','workspaceProfile:'+x.id,'smallbtn')+'</div>').join(''):empty('Nenhuma alteração aguardando aprovação.'),null));
}
function openCustomerProfile(cid){
 return workspaceQuery('admin_profile',{client_id:cid},data=>{
   let req=data.pending;
   let pending=req?'<div class="field full callout info"><strong>Alteração solicitada</strong>'+[['name','Nome'],['phone','Telefone'],['birth','Nascimento'],['email','E-mail']].filter(([k])=>req.base[k]!==req.new[k]).map(([k,l])=>'<div class="listrow"><div><strong>'+l+'</strong><p>'+e(k==='birth'&&req.base[k]?fmt(req.base[k]):PintartPhone.displayField(k,req.base[k])||'—')+' → '+e(k==='birth'&&req.new[k]?fmt(req.new[k]):PintartPhone.displayField(k,req.new[k])||'—')+'</p></div></div>').join('')+'<p class="small">Confirme com a cliente por um canal conhecido antes de alterar os dados de acesso.</p><div class="actions">'+btn('Aprovar alterações','workspaceProfileApprove:'+cid+':'+req.request_id,'primary smallbtn')+btn('Recusar','workspaceProfileReject:'+cid+':'+req.request_id,'smallbtn danger')+'</div></div>':'';
   form('Dados pessoais · '+client(cid).name,
     pending+'<div class="field full"><div class="listrow"><span>Nome</span><b>'+e(data.name)+'</b></div><div class="listrow"><span>Telefone</span><b>'+e(PintartPhone.displayPhone(data.phone))+'</b></div><div class="listrow"><span>Nascimento</span><b>'+e(data.birth?fmt(data.birth,{day:'2-digit',month:'2-digit',year:'numeric'}):'—')+'</b></div><div class="listrow"><span>E-mail</span><b>'+e(data.email||'—')+'</b></div>'+btn('Editar cadastro principal','client:'+cid,'smallbtn')+'</div>'+
     field('cpf','CPF',data.cpf||'','text','maxlength="14" inputmode="numeric"',true)+field('emergency_name','Contato de emergência',data.emergency_name||'','text','maxlength="120"',true)+field('emergency_phone','Telefone de emergência (+55 e DDD)',data.emergency_phone||'','tel','maxlength="30"',true),
     async v=>{if(v.emergency_phone)v.emergency_phone=normalizePhone(v.emergency_phone);await StudioCloud.customerWorkspace('admin_details_save',{...v,client_id:cid});if(state&&StudioCloud.hasSession()){notify('Dados pessoais salvos.');openCustomerProfile(cid)}});
 });
}
async function decideCustomerProfile(cid,requestId,approve){
 if(!confirm(approve?'Confirme que verificou a identidade da cliente por um canal conhecido. Aplicar as alterações?':'Recusar as alterações solicitadas?'))return;
 await workspaceQuery(approve?'admin_approve_profile':'admin_reject_profile',{client_id:cid,request_id:requestId},result=>{
   if(result.payload){openAdministrativePayload(result.payload);workspaceBalances=null;}
   notify(approve?'Cadastro atualizado.':'Alteração recusada.');openCustomerProfile(cid);
 });
}
function openCustomerInspirations(cid){
 return workspaceQuery('admin_inspirations',cid?{client_id:cid}:{},rows=>dialog(cid?'Referências · '+client(cid).name:'Fotos das clientes',
 '<div class="callout info">As fotos permanecem privadas por padrão. Só podem ser publicadas se a cliente tiver autorizado.</div>'+
 (rows.length?rows.map(x=>'<div class="listrow"><div><strong>'+e(x.title)+'</strong><p>'+e(x.client)+' · '+e(x.published?'Publicada':x.allow_publish?'Privada · publicação autorizada':'Privada · sem autorização para publicação')+'</p><small>'+e(x.caption)+'</small></div>'+btn('Ver foto','workspacePhoto:'+x.id+':'+cid,'smallbtn')+'</div>').join(''):empty('Nenhuma foto enviada.')),null));
}
function openCustomerPhoto(photoId,cid){
 return workspaceQuery('admin_inspirations',cid?{client_id:cid}:{},async rows=>{
   const item=rows.find(x=>x.id===photoId);if(!item)return notify('Foto indisponível.');
   await workspaceQuery('admin_image',{id:photoId},data=>{
     if(!/^[A-Za-z0-9+/=]+$/.test(data.photo||''))return notify('Imagem inválida.');
     dialog(item.title,'<img class="private-review-photo" src="data:image/jpeg;base64,'+e(data.photo)+'" alt="'+e(item.title)+'"><p class="editorial-copy">'+e(item.caption)+'</p><p class="muted">Enviada por '+e(item.client)+'</p><div class="actions">'+btn('Voltar','workspaceInspiration:'+cid,'smallbtn')+(item.published?btn('Retirar do álbum','workspaceUnpublish:'+item.id+':'+cid,'smallbtn danger'):item.allow_publish?btn('Publicar no álbum','workspacePublish:'+item.id+':'+cid,'primary smallbtn'):'<p class="small muted">A cliente não autorizou a publicação.</p>')+'</div>',null);
   });
 });
}
async function publishCustomerPhoto(photoId,publish,cid){
 if(!confirm(publish?'Publicar esta foto no álbum de inspirações para todas as clientes?':'Retirar esta foto do álbum geral? Ela continuará no perfil da cliente.'))return;
 await workspaceQuery('admin_publish',{id:photoId,publish},()=>{notify(publish?'Foto publicada.':'Foto retirada do álbum geral.');openCustomerInspirations(cid)});
}
const serviceReviewMode=s=>s.reviewMode|| (s.approvalMode==='new'?'new':'automatic');
const portalApprovalOptions=[['always','Sempre exigir aprovação'],['new','Exigir aprovação de novas clientes'],['automatic','Confirmar automaticamente']];
const portalApprovalLabel=mode=>portalApprovalOptions.find(x=>x[0]===mode)?.[1]||portalApprovalOptions[2][1];
function categoryCreateForm(){
 const names=serviceCategoryNames(state,true);
 form('Criar categoria',field('name','Nome da categoria','','text','required maxlength="80"',true)+check('visible','Visível no portal da cliente',true),async v=>{
  const name=String(v.name||'').trim();
  if(!name||name.length>80||names.some(x=>x.toLocaleLowerCase('pt-BR')===name.toLocaleLowerCase('pt-BR')))throw Error('Informe um nome de categoria distinto e válido.');
  const draft=structuredClone(state),config=serviceCategoryConfig(draft);
  if(serviceCategoryNames(draft,true).some(x=>x.toLocaleLowerCase('pt-BR')===name.toLocaleLowerCase('pt-BR')))throw Error('Já existe uma categoria com esse nome.');
  const order=Math.min(999,Math.max(0,...config.map(x=>Number(x.order)||0),names.length)+1);
  draft.settings.portalCategoryConfig=[...config,{name,order,visible:!!v.visible}];
  serviceOpenCategories.add(name);filter='';tab='';
  await masterCommit(draft,'Categoria criada.');
 });
}
function categoryConfigForm(){
 const existing=[...new Set(state.services.map(s=>String(s.cat||'').trim()).filter(Boolean))];
 const config=Array.isArray(state.settings.portalCategoryConfig)?state.settings.portalCategoryConfig:[];
 const names=[...new Set([...config.map(x=>x.name).filter(Boolean),...existing])];
 if(!names.length)return categoryCreateForm();
 const rows=names.map((name,i)=>{const cfg=config.find(x=>x.name===name);return '<div class="field full card" style="padding:14px"><div class="formgrid">'+field('catName'+i,'Nome da categoria',name,'text','required maxlength="80"')+field('catOrder'+i,'Ordem no portal',cfg?.order??i+1,'number','required min="1" max="999" step="1"')+check('catVisible'+i,'Visível no portal da cliente',cfg?.visible!==false)+'</div></div>'}).join('');
 form('Categorias do portal','<p class="muted field full">Aqui você pode renomear, ordenar e ocultar categorias inteiras, sem excluir procedimentos nem histórico.</p>'+rows,async v=>{
  const draft=structuredClone(state);
  const next=names.map((name,i)=>({name:String(v['catName'+i]||'').trim(),order:StudioRules.number(v['catOrder'+i],'Ordem',1,999,true),visible:!!v['catVisible'+i]}));
  if(next.some(x=>!x.name||x.name.length>80)||new Set(next.map(x=>x.name.toLocaleLowerCase('pt-BR'))).size!==next.length)throw Error('Use nomes de categoria distintos e válidos.');
  draft.services.forEach(s=>{const i=names.indexOf(String(s.cat||'').trim());if(i>=0)s.cat=next[i].name});
  draft.settings.portalCategoryConfig=next;await masterCommit(draft,'Categorias atualizadas.',()=>{close();render()});
 });
}
function slotMenu(time){
 dialog('Horário disponível · '+time,'<p>'+fmt(date)+'</p><div class="actions">'+btn('Novo agendamento','booking:'+time,'primary','plus')+btn('Divulgar horário disponível','slotAlert:'+time,'','bell')+'</div>',null);
}
function slotAlertForm(time){
 const dayChosen=date,eligible=activeRows('clients').filter(c=>c.slotAlerts===true&&c.onlineBookingBlocked!==true);
 form('Divulgar horário disponível', '<div class="summary field full"><strong>'+fmt(dayChosen)+' · '+e(time)+'</strong><p>O aviso contém a data, o horário e o acesso à agenda. A disponibilidade será conferida novamente pelo servidor.</p></div>'+select('audience','Quem deve receber?',[['','Selecione'],['waitlist','Lista de espera (prioridade por chegada)'],['selected','Clientes específicas autorizadas'],['all','Todas as clientes que autorizaram avisos']],'',true)+'<div class="field full" id="slot-alert-clients" hidden>'+eligible.map((c,i)=>check('recipient'+i,c.name,false)).join('')+(eligible.length?'':'<p class="muted">Nenhuma cliente autorizou avisos de disponibilidade.</p>')+'</div><p class="field full small muted">O envio não cria uma reserva. Os avisos ficam no histórico de relacionamento. E-mails respeitam consentimento e limite diário.</p>',async v=>{
  const ids=eligible.filter((c,i)=>v['recipient'+i]).map(c=>c.id);
  if(v.audience==='selected'&&!ids.length)throw Error('Selecione pelo menos uma cliente.');
  const result=await StudioCloud.relationship('slot_alert',{date:dayChosen,time,audience:v.audience,client_ids:ids});
  close();notify(result.message||('Avisos registrados: '+(result.count||0)));await refreshPortal(true);
 },'Enviar avisos');
 const f=document.getElementById('modalForm');f.elements.audience.onchange=()=>{document.getElementById('slot-alert-clients').hidden=f.elements.audience.value!=='selected'};
}
function serviceApprovalForm(){
 if(!activeRows('services').length)return notify('Cadastre um serviço primeiro.');
 const rows=state.services.map((s,i)=>isArchived(s)?'':select('approval'+i,s.name,portalApprovalOptions,serviceReviewMode(s),true)).join('');
 form('Aprovação por serviço','<div class="callout info field full">Novas clientes são aquelas sem atendimento concluído. Sinal obrigatório, política de faltas e conflitos de horário mantêm a reserva em análise. Alterações não retroagem aos pedidos existentes.</div>'+rows,async v=>{
   const draft=structuredClone(state);draft.services.forEach((s,i)=>{if(isArchived(s))return;if(!portalApprovalOptions.some(o=>o[0]===v['approval'+i]))throw Error('Regra inválida.');s.approvalMode=v['approval'+i];s.reviewMode=v['approval'+i]});await masterCommit(draft,'Regras de aprovação atualizadas.');
 });
}
async function compressPublicExample(file){
 if(!file||!['image/jpeg','image/png','image/webp'].includes(file.type)||file.size>15*1024*1024)throw Error('Selecione fotos JPG, PNG ou WebP de até 15 MB.');
 const bmp=await createImageBitmap(file);
 try{
  const can=document.createElement('canvas'),ctx=can.getContext('2d');
  for(const side of [1100,900,700,500]){
   const ratio=Math.min(1,side/Math.max(bmp.width,bmp.height));can.width=Math.max(1,Math.round(bmp.width*ratio));can.height=Math.max(1,Math.round(bmp.height*ratio));ctx.fillStyle='#fff';ctx.fillRect(0,0,can.width,can.height);ctx.drawImage(bmp,0,0,can.width,can.height);
   for(const quality of [.8,.65,.5]){const blob=await new Promise(resolve=>can.toBlob(resolve,'image/jpeg',quality));if(blob&&blob.size<=220000)return new File([blob],'exemplo.jpg',{type:'image/jpeg'});}
  }throw Error('Não foi possível compactar a foto.');
 }finally{bmp.close()}
}
function serviceForm(sid='',presetCategory=''){if(sid&&archiveRows('services').some(x=>x.id===sid&&isArchived(x)))return notify('Restaure este cadastro antes de editar.');
 const s=state.services.find(x=>x.id===sid)||{id:id(),name:'',cat:presetCategory,price:0,duration:60,maintenance:21,max:0,replace:'',active:true,recipe:'',kit:'',secondary:false},gallery=activeRows('gallery');
 const primaryOnly=html=>html.replace(/^(<div class="field [^"]*)"/, '$1 svc-type-fields" data-service-type="primary" data-deadline-field="true"'+(s.addonOnly?' hidden':''));
 const addonOptions=activeRows('services').filter(x=>x.id!==s.id&&x.addonOnly===true);
 const primaryOptions=activeRows('services').filter(x=>x.id!==s.id&&!x.addonOnly);
 const type=select('serviceType','Tipo de serviço',[['primary','Serviço principal'],['secondary','Serviço secundário (reposição ou reparo)']],s.addonOnly?'secondary':'primary',true);
 const addonConfig='<section class="field full svc-type-fields" data-service-type="primary"'+(s.addonOnly?' hidden':'')+'><h3>Serviços secundários permitidos</h3><p class="small muted">A cliente poderá selecionar a quantidade dos serviços vinculados junto com este atendimento.</p>'+(addonOptions.length?addonOptions.map((x,i)=>{const r=s.addonRates?.[x.id]||x;return '<div class="field full linked-addon-config">'+check('allowedAddon'+i,x.name,(s.allowedAddons||[]).includes(x.id))+field('addonName'+i,'Nome neste serviço',r.name,'text','maxlength="150"')+field('addonPrice'+i,'Valor neste serviço (R$)',r.price,'number','min="0" step=".01"')+field('addonDuration'+i,'Minutos neste serviço',r.duration,'number','min="1" max="1440" step="1"')+field('addonLimit'+i,'Quantidade máxima',r.addonMax||1,'number','min="1" max="20" step="1"')+select('addonApplication'+i,'Aplicação',[['decoration','Decoração / estética'],['repair','Reposição ou reparo']],r.applicationKind||(/repar|reposi|quebrad/i.test(x.name)?'repair':'decoration'))+area('addonRule'+i,'Observação de aplicação',r.rule||'')+'</div>'}).join(''):'<p class="small muted">Cadastre primeiro um serviço secundário.</p>')+area('addonReminder','Lembrete antes de agendar (opcional)',s.addonReminder||'')+'</section><section class="field full svc-type-fields" data-service-type="secondary"'+(!s.addonOnly?' hidden':'')+'><h3>Vincular aos serviços principais</h3><p class="small muted">O preço e a duração são por unidade. Informe qualquer número inteiro de minutos, a partir de 1. Não tem prazo próprio de manutenção e só pode ser agendado com os serviços principais vinculados.</p>'+field('addonMax','Quantidade máxima por atendimento',s.addonMax||(s.addonOnly?1:10),'number','min="1" max="20" step="1"')+(primaryOptions.length?primaryOptions.map((x,i)=>check('allowedPrimary'+i,x.name+' · '+x.cat,(x.allowedAddons||[]).includes(s.id))).join(''):'<p class="small muted">Nenhum serviço principal cadastrado.</p>')+'</section>';

 const linked=gallery.filter(g=>g.serviceId===s.id&&g.galleryRole!=='inspiration'),available=gallery.filter(g=>g.galleryRole!=='inspiration'&&(!g.serviceId||g.serviceId===s.id)&&publicHttps(g.image));
 const examples='<div class="field full"><h3>Fotos de exemplo</h3><p class="small muted">Vincule fotos de exemplo ou anexe novas. As imagens vinculadas aparecem em Serviços e Agenda, com o valor vigente do procedimento; ficam fora do álbum geral de inspirações. Só use fotos autorizadas para publicação.</p><div class="formgrid">'+available.map((g,i)=>'<label class="checkbox field full" style="display:flex;align-items:center;gap:10px;flex-direction:row"><input type="checkbox" name="example'+i+'" '+(g.serviceId===s.id?'checked':'')+'><img src="'+e(publicHttps(g.image))+'" alt="" loading="lazy" style="width:56px;height:56px;object-fit:contain;background:var(--bg);border-radius:8px">'+e(g.name)+(g.active?'':' (rascunho)')+'</label>').join('')+'</div><label for="service-photos">Anexar novas fotos (até 6 por vez)</label><input id="service-photos" type="file" multiple accept="image/jpeg,image/png,image/webp"><small>As novas fotos ficam vinculadas a este procedimento e são publicadas no catálogo quando ativas.</small></div>';
 form(sid?'Editar serviço':'Novo serviço',
 field('name','Nome',s.name,'text','required',true)+field('cat','Categoria',s.cat,'text','required maxlength="100" list="pintart-service-categories"')+'<datalist id="pintart-service-categories">'+serviceCategoryNames().map(x=>'<option value="'+e(x)+'"></option>').join('')+'</datalist>'+type+field('price','Valor (R$) — por unidade se secundário',s.price,'number','min="0" step=".01" required')+field('duration','Duração (min) — por unidade se secundário',s.duration,'number','min="'+(s.addonOnly?1:5)+'" max="1440" step="1" required')+
 area('description','Descrição para as clientes (o que está incluso)',s.description||'')+select('approvalMode','Confirmação de agendamento',portalApprovalOptions,serviceReviewMode(s),true)+addonConfig+examples+
 primaryOnly(field('maintenance','Prazo de manutenção (dias)',s.maintenance,'number','min="0"'))+primaryOnly(field('max','Limite desde manutenção (dias)',s.max,'number','min="0"'))+primaryOnly(select('replace','Substituto após prazo',[['','Nenhum'],...activeRows('services').filter(x=>x.id!==s.id&&!x.addonOnly).map(x=>[x.id,x.name])],s.replace))+select('kit','Kit descartável',[['','Nenhum'],...activeRows('kits').map(k=>[k.id,k.name])],s.kit,true)+area('recipe','Ficha técnica de estoque (somente ID:quantidade, separados por vírgula)',s.recipe)+select('repairStock','Insumo adicional por reparo',[['','Não configurado'],...activeRows('stock').map(p=>[p.id,p.name])],s.repairStock||'',true)+field('repairConsumption','Consumo por unha reparada',s.repairConsumption||0,'number','min="0" step=".000001"')+'<p class="muted field full small">IDs dos insumos: '+activeRows('stock').map(p=>e(p.id+': '+p.name)).join(' · ')+'</p>'+check('application','Aplicação inicial (ativa pós-venda quando a regra estiver ligada)',s.application===true)+'<div class="field full svc-type-fields" data-service-type="primary" data-deadline-field="true"'+(s.addonOnly?' hidden':'')+'>'+check('secondary','Não reiniciar prazo de manutenção',s.secondary)+'</div>'+check('active','Ativo no portal',s.active),async v=>{
  if(!portalApprovalOptions.some(o=>o[0]===v.approvalMode)||String(v.description||'').length>1200)throw Error('Informe uma descrição de até 1.200 caracteres e uma regra de aprovação válida.');
  const recipe=StudioRules.parseRecipe(v.recipe,activeRows('stock')).map(x=>x.pid+':'+x.q).join(','),repairConsumption=StudioRules.number(v.repairConsumption,'Consumo adicional',0);
  if(v.repairStock&&repairConsumption<=0)throw Error('Informe o consumo por reparo.');if(!v.repairStock&&repairConsumption>0)throw Error('Selecione o insumo para reparos.');
  const chosen=available.filter((g,i)=>v['example'+i]),files=Array.from(document.getElementById('service-photos')?.files||[]);
  if(files.length>6||chosen.length+files.length>12)throw Error('Selecione até 12 fotos por serviço e até 6 novas por vez.');
  const {description,approvalMode,name,cat,price,duration,maintenance,max,replace,kit,repairStock}=v;
  const isAddon=v.serviceType==='secondary';
  if(!['primary','secondary'].includes(v.serviceType))throw Error('Selecione o tipo de serviço.');
  const item={...s,name,cat:cat.trim(),addonOnly:isAddon,addonMax:isAddon?StudioRules.number(v.addonMax||1,'Quantidade máxima',1,20,true):(s.addonMax||1),allowedAddons:isAddon?[]:addonOptions.filter((x,i)=>v['allowedAddon'+i]).map(x=>x.id),addonReminder:isAddon?'':String(v.addonReminder||'').trim(),description:description.trim(),approvalMode,reviewMode:approvalMode,price:StudioRules.roundMoney(StudioRules.number(price,'Preço')),duration:StudioRules.serviceDuration(duration,isAddon),maintenance:isAddon?0:StudioRules.number(maintenance||0,'Prazo de manutenção',0,3650,true),max:isAddon?0:StudioRules.number(max||0,'Limite de manutenção',0,3650,true),replace:isAddon?'':replace,kit,repairStock,recipe,repairConsumption,application:isAddon?false:!!v.application,secondary:isAddon||!!v.secondary,active:!!v.active};
  if(!isAddon)item.addonRates=Object.fromEntries(addonOptions.flatMap((x,i)=>v['allowedAddon'+i]?[[x.id,{name:String(v['addonName'+i]||x.name).trim(),price:StudioRules.roundMoney(StudioRules.number(v['addonPrice'+i],'Valor do adicional',0)),duration:StudioRules.serviceDuration(v['addonDuration'+i],true),addonMax:StudioRules.number(v['addonLimit'+i],'Quantidade máxima',1,20,true),applicationKind:v['addonApplication'+i]==='repair'?'repair':'decoration',rule:String(v['addonRule'+i]||'').slice(0,500),active:true}]]:[]));
  if(item.addonReminder.length>500)throw Error('O lembrete deve ter até 500 caracteres.');
  if(!item.addonOnly&&state.services.some(x=>x.id!==item.id&&(x.allowedAddons||[]).includes(item.id)))throw Error('Remova os vínculos de adicional antes de transformar este serviço em principal.');
  if(isAddon&&!s.addonOnly&&((state.appointments||[]).some(a=>a.service===s.id&&['Pendente','Confirmado'].includes(a.status))||state.services.some(x=>x.replace===s.id)||(s.allowedAddons||[]).length))throw Error('Este serviço principal possui agendamentos ou vínculos. Remova-os antes de alterar seu tipo.');
  if(item.allowedAddons.length>30)throw Error('Vincule até 30 serviços secundários por serviço principal.');
  if(isAddon&&primaryOptions.some((x,i)=>v['allowedPrimary'+i]&&!(x.allowedAddons||[]).includes(s.id)&&(x.allowedAddons||[]).length>=30))throw Error('Um dos serviços principais já possui 30 vínculos.');
  const urls=[];for(const file of files)urls.push(await StudioCloud.uploadPublicPhoto(await compressPublicExample(file)));
  const draft=structuredClone(state);const i=draft.services.findIndex(x=>x.id===s.id);if(i<0)draft.services.push(item);else draft.services[i]=item;
  if(isAddon)primaryOptions.forEach((x,i)=>{const row=draft.services.find(r=>r.id===x.id),old=row.allowedAddons||[],wanted=!!v['allowedPrimary'+i];if(wanted!==old.includes(s.id))row.allowedAddons=wanted?[...old,s.id]:old.filter(a=>a!==s.id);});
  const selected=new Set(chosen.map(g=>g.id));draft.gallery=draft.gallery.map(g=>selected.has(g.id)?{...g,serviceId:s.id,galleryRole:'service_example'}:g.serviceId===s.id&&available.some(x=>x.id===g.id)?{...g,serviceId:'',galleryRole:'inspiration'}:g);
  urls.forEach((url,i)=>draft.gallery.push({id:id(),name:name+' — exemplo '+(linked.length+i+1),cat:'Unhas feitas por mim',desc:'',image:url,serviceId:s.id,galleryRole:'service_example',active:item.active}));
  await masterCommit(draft,'Serviço, vínculos e exemplos atualizados.');
 });
 const typePicker=document.getElementById('f_serviceType');
 const syncServiceType=()=>{
  const isAddon=typePicker?.value==='secondary',durationInput=document.getElementById('f_duration');
  if(durationInput){durationInput.min=String(isAddon?1:5);durationInput.step='1';}
  document.querySelectorAll('#modalForm .svc-type-fields').forEach(el=>{el.hidden=el.dataset.serviceType!==typePicker?.value;if(el.dataset.deadlineField==='true')el.querySelectorAll('input,select').forEach(input=>input.disabled=el.hidden);});
 };
 if(typePicker){typePicker.addEventListener('change',syncServiceType);syncServiceType();}
}
const packageState=x=>x.status==='sealed'?'Lacrada':x.status==='open'?'Aberta':x.status==='empty'?'Esgotada':'Descartada';
const packageExpiry=x=>x.expiry?(x.expiry<today&&['sealed','open'].includes(x.status)?'Vencida':x.expiry<=day(30)&&['sealed','open'].includes(x.status)?'Vence em até 30 dias':''):'';
function packageRowsView(pid=''){
 const all=(state.stockPackages||[]).filter(x=>!pid||x.product===pid);
 const rows=all.filter(x=>pid||match(x)||match(state.stock.find(p=>p.id===x.product)||{})).sort((a,b)=>Number(['empty','discarded'].includes(a.status))-Number(['empty','discarded'].includes(b.status))||(a.expiry||'9999-99-99').localeCompare(b.expiry||'9999-99-99')||a.acquiredOn.localeCompare(b.acquiredOn));
 return table(['Insumo / unidade','Lote / entrada','Validade','Condição','Saldo','Custo original','Fornecedor',''],rows.map(x=>{
  const p=state.stock.find(p=>p.id===x.product)||{},expiry=packageExpiry(x);
  return ['<strong>'+e(p.name||'Insumo')+'</strong><small class="package-id">'+e(x.id)+'</small>',e(x.lot||'Não informado')+'<small>'+fmt(x.acquiredOn)+'</small>',e(x.expiry?new Date(x.expiry+'T12:00:00').toLocaleDateString('pt-BR'):'Não informada')+(expiry?'<small class="'+(expiry==='Vencida'?'negative':'')+'">'+e(expiry)+'</small>':''),'<span class="status '+({sealed:'blue',open:'green',empty:'nude',discarded:'red'}[x.status]||'')+'">'+e(packageState(x))+'</span>',num(x.remaining)+' '+e(p.measure||''),money(x.cost),e(state.suppliers.find(y=>y.id===x.supplier)?.name||'—'),['sealed','open'].includes(x.status)?btn('Descartar','discardPack:'+x.id,'smallbtn'):'—'];
 }),pid?'':btn('Exportar embalagens','export:stockPackages','','download'),!pid);
}
function stockForm(pid=''){if(pid&&archiveRows('stock').some(x=>x.id===pid&&isArchived(x)))return notify('Restaure este cadastro antes de editar.');
 const existing=state.stock.find(x=>x.id===pid),p=existing||{id:id().slice(0,8),name:'',brand:'',cat:'',measure:'g',pack:25,cost:0,sealed:0,open:0,min:1,usage:1,supplier:''};
 const tracked=!!p.trackPackages,lockPack=tracked&&StudioRules.packageRows(state,p.id).length>0;
 form(pid?'Editar insumo':'Novo insumo',field('name','Produto',p.name,'text','required',true)+field('brand','Marca',p.brand)+field('cat','Categoria',p.cat)+
 (lockPack?'<div class="callout info field full">Unidade e conteúdo: '+num(p.pack)+' '+e(p.measure)+'. O histórico de embalagens não pode ser alterado.</div>':select('measure','Unidade',['g','ml','un','par','folha'],p.measure)+field('pack','Conteúdo por embalagem',p.pack,'number','min=".01" step=".01" required'))+
 (tracked?'<div class="callout info field full">Saldo atual: '+p.sealed+' lacradas e '+num(p.open)+' '+e(p.measure)+' em uso. Registre compras, aberturas e descartes para movimentar.</div>':field('cost','Último custo (R$)',p.cost,'number','min="0" step=".01" required')+field('sealed','Unidades lacradas',p.sealed,'number','min="0" step="1" required')+field('open','Saldo aberto',p.open,'number','min="0" step=".01" required'))+
 field('min','Mínimo de embalagens lacradas',p.min,'number','min="0" required')+field('usage','Consumo médio por atendimento',p.usage,'number','min=".01" step=".01" required')+select('supplier','Fornecedor',[['','Não informado'],...activeRows('suppliers').map(f=>[f.id,f.name])],p.supplier,true)+
 (!existing?'<div class="callout field full">A contagem inicial será registrada por embalagem, sem inventar lote ou validade. Informe o lote e a validade ao registrar compras.</div>':''),v=>{
  const pack=lockPack?p.pack:StudioRules.number(v.pack,'Conteúdo por embalagem',.01),cost=tracked?p.cost:StudioRules.number(v.cost,'Custo'),sealed=tracked?p.sealed:StudioRules.number(v.sealed,'Embalagens lacradas',0,1000000,true),open=tracked?p.open:StudioRules.number(v.open,'Saldo aberto',0,pack),min=StudioRules.number(v.min,'Mínimo',0,1000000,true),usage=StudioRules.number(v.usage,'Consumo médio',.01);
  const item={...p,...v,measure:lockPack?p.measure:v.measure,pack,cost,sealed,open,min,usage};
  if(existing)return saveItem(state.stock,item);
  const draft=JSON.parse(JSON.stringify(state));draft.stock.push(item);
  state=StudioRules.activateTracking(draft,item.id,{id,today});save();close();render();notify('Insumo cadastrado com controle por embalagem.');
 });
}
function stockDetail(pid){
 const p=state.stock.find(x=>x.id===pid);if(!p)return;
 const packs=StudioRules.packageRows(state,pid),expired=packs.filter(x=>packageExpiry(x)==='Vencida').length;
 dialog(p.name,'<div class="listrow"><span>Saldo aberto</span><b>'+num(p.open)+' '+e(p.measure)+'</b></div><div class="listrow"><span>Unidades lacradas</span><b>'+p.sealed+'</b></div><div class="listrow"><span>Saldo válido</span><b>'+num(stockTotal(p))+' '+e(p.measure)+'</b></div><div class="listrow"><span>Valor físico estimado</span><b>'+money(StudioRules.stockValue(state,p))+'</b></div>'+
 (expired?'<div class="callout warning">'+expired+' embalagem(ns) vencida(s). Descarte antes de utilizar.</div>':'')+
 (stockAlert(p)?'<div class="callout">'+e(stockReason(p))+'. Item incluído na lista de compras.</div>':'')+
 '<div class="actions">'+btn('Abrir próxima unidade','openStock:'+pid,'primary')+btn('Registrar compra','purchase:'+pid,'smallbtn')+(p.trackPackages?'':btn('Ajustar saldo','adjust:'+pid,'smallbtn'))+btn('Editar','stock:'+pid,'smallbtn','edit')+'</div>'+
 (p.trackPackages?'<h3 class="report-section-title">Embalagens e lotes</h3>'+packageRowsView(pid):'<div class="callout info">Ative o controle por embalagem para preservar o saldo atual e registrar cada unidade. Lotes e validades anteriores ficam desconhecidos.</div><div class="actions">'+btn('Ativar controle por embalagem','trackStock:'+pid,'primary')+'</div>'),null);
}
function discardPackageForm(pid){
 const x=(state.stockPackages||[]).find(x=>x.id===pid),p=state.stock.find(p=>p.id===x?.product);if(!x||!p)return;
 form('Registrar descarte','<div class="callout warning field full">'+e(p.name)+' · '+e(x.lot||'Lote não informado')+' · '+num(x.remaining)+' '+e(p.measure)+'. O descarte é definitivo no histórico e não gera pagamento.</div>'+area('reason','Motivo obrigatório'),v=>{state=StudioRules.discardPackage(state,pid,v.reason,{id,today});save();close();render();notify('Descarte registrado. Saldo atualizado.');},'Confirmar descarte');
}
function purchase(pid=''){if(!activeRows('stock').length){notify('Cadastre um insumo antes de registrar uma compra.');return}form('Registrar compra de insumos',select('product','Insumo',activeRows('stock').map(p=>[p.id,p.name]),pid,true)+select('supplier','Fornecedor da compra',[['','Não informado'],...state.suppliers.filter(StudioDirectory.active).map(f=>[f.id,f.name])],state.suppliers.some(f=>f.id===state.stock.find(p=>p.id===pid)?.supplier&&StudioDirectory.active(f))?state.stock.find(p=>p.id===pid).supplier:'',true)+field('qty','Quantidade de embalagens',1,'number','min="1" step="1" required')+field('total','Valor total pago (R$)',(state.stock.find(p=>p.id===pid)||activeRows('stock')[0])?.cost||0,'number','min="0" step=".01" required')+field('date','Data da compra',today,'date','required')+select('method','Forma de pagamento',[['','Selecione'],...StudioRules.methods],'',true)+field('lot','Número do lote','','text')+field('expiry','Validade','','date'),v=>{state=StudioRules.registerPurchase(state,v,{id,method:v.method,today});save();close();render();notify('Compra registrada no estoque e no financeiro.')});const picker=modalEl.querySelector('#f_product'),supplier=modalEl.querySelector('#f_supplier');picker?.addEventListener('change',()=>{const p=state.stock.find(p=>p.id===picker.value);supplier.value=state.suppliers.some(f=>f.id===p?.supplier&&StudioDirectory.active(f))?p.supplier:''})}
function kitForm(kid=''){if(kid&&archiveRows('kits').some(x=>x.id===kid&&isArchived(x)))return notify('Restaure este cadastro antes de editar.');let k=state.kits.find(x=>x.id===kid)||{id:id(),name:'',items:[]};form('Kit de descartáveis',field('name','Nome do kit',k.name,'text','required',true)+area('items','Um item por linha: nome | preço da embalagem | quantidade | consumo por serviço',k.items.map(x=>[x.name,x.cost,x.qty,x.consume].join(' | ')).join('\n'))+'<div class="callout info field full">Exemplo: Palito de laranjeira | 15 | 100 | 2</div><div class="summary field full" id="kitQuote">Custo por atendimento: '+money(kitCost(k))+'</div>',v=>{let items=parseKit(v.items);saveItem(state.kits,{...k,name:v.name,items})});modalEl.querySelector('textarea').addEventListener('input',ev=>{try{document.getElementById('kitQuote').textContent='Custo por atendimento: '+money(kitCost({items:parseKit(ev.target.value)}))}catch{document.getElementById('kitQuote').textContent='Confira o formato dos itens.'}})}
function parseKit(t){return t.split('\n').filter(x=>x.trim()).map(x=>{let [name,cost,qty,consume]=x.split('|').map(v=>v.trim());if(!name||!Number.isFinite(+cost)||+cost<0||!Number.isFinite(+qty)||+qty<=0||!Number.isFinite(+consume)||+consume<0)throw Error('Use o formato nome | preço | quantidade | consumo.');return {name,cost:+cost,qty:+qty,consume:+consume}})}
const payOptions=[...StudioRules.methods,'Misto'];
function paymentLabel(x){
 return e(x.method||'—')+(x.cardKind&&x.cardKind!=='Não especificado'?' · Cartão '+e(x.cardKind):'')+(x.method==='Misto'&&Array.isArray(x.payments)?x.payments.map(p=>'<small>'+e(p.method)+' · '+money(p.amount)+'</small>').join(''):'');
}
function paymentFields(x){
 return select('method','Forma de pagamento',payOptions,x.method||'Pix',true)+'<div class="field full split-payment" id="splitPayment"><p class="small muted">Preencha pelo menos duas formas. A soma deve ser igual ao total.</p><div class="formgrid">'+StudioRules.methods.map((m,i)=>field('pay'+i,m+' (R$)',x.payments?.find(p=>p.method===m)?.amount??'','number','min="0" step=".01"')).join('')+'</div></div>';
}
function bindPaymentFields(){
 const f=document.getElementById('modalForm');if(!f)return;
 const update=()=>{const el=f.querySelector('#splitPayment');if(el)el.hidden=f.elements.method.value!=='Misto';};
 f.elements.method.addEventListener('change',update);update();
}
function getPayment(v){return StudioRules.paymentDetails(v.method,v.amount,Object.fromEntries(StudioRules.methods.map((m,i)=>[m,v['pay'+i]])))}
function categoryField(value){return field('cat','Categoria',value||'','text','required list="expenseCategories" maxlength="150"')+'<datalist id="expenseCategories">'+['Serviços','Materiais','Marketing',...StudioRules.expenseCategories,...new Set(state.ledger.map(x=>x.cat).filter(Boolean))].map(x=>'<option value="'+e(x)+'"></option>').join('')+'</datalist>'}
function ledgerForm(lid='',kind='',occurrence=null){
 const stored=state.ledger.find(x=>x.id===lid);
 const l=stored||{id:id(),date:occurrence?.due||today,type:kind==='gift'||kind==='expense'||occurrence?'Saída':'Entrada',desc:occurrence?.name||'',cat:occurrence?.template?.cat||(kind==='gift'?'Lembrancinhas':occurrence?'Outras despesas fixas':kind==='expense'?'Outros':'Serviços'),amount:occurrence?.amount||0,status:occurrence?'A pagar':'Pago',method:occurrence?.method||'Pix',payments:occurrence?.payments,costCenter:occurrence?'Despesas fixas':kind==='gift'?'Relacionamento com clientes':undefined};
 if(l.installmentGroupId)return installmentPayForm(l.id);
 if(l.courseSaleId||l.appointmentId||l.purchaseId||l.pixAdvanceFor||l.pixRefundFor||l.financeAdjustment||state.ledger.some(x=>x.relatedEntryId===l.id)){notify('Lançamento vinculado ao registro de origem.');return}
 const fixed=!!(occurrence||l.fixedExpenseId),due=occurrence?.due||l.dueDate,month=occurrence?.month||l.fixedMonth;
 form(fixed?'Despesa fixa · '+(month||''):kind==='gift'?'Gasto com clientes':'Lançamento financeiro',
 field('desc','Descrição',l.desc,'text','required maxlength="500"',true)+(fixed?'<div class="field full callout info">Vencimento: '+fmt(due,{day:'2-digit',month:'2-digit',year:'numeric'})+' · Uma ocorrência por mês. Informe a data efetiva ao pagar.</div>':select('type','Tipo',['Entrada','Saída'],l.type))+
 (kind==='gift'?select('cat','Categoria',['Lembrancinhas','Presentes de aniversário'],l.cat):categoryField(l.cat))+
 (fixed?'':select('costCenter','Centro de custo',StudioRules.centers,StudioRules.costCenter(l)))+field('receiptRef','Referência do comprovante (opcional)',l.receiptRef||'','text','maxlength="200"',true)+
 (fixed?'':select('clientLink','Cliente vinculada (opcional)',[['','Sem vínculo'],...state.clients.filter(c=>!isArchived(c)||c.id===(l.clientId||l.expenseClientId)).map(c=>[c.id,c.name+(isArchived(c)?' (arquivada)':'')])],l.clientId||l.expenseClientId||'',true))+
 field('date','Data do pagamento / vencimento',l.date,'date','required')+field('amount','Valor total (R$)',l.amount,'number','min=".01" step=".01" required')+
 select('status','Status',fixed?['A pagar','Pago']:['Pago','Pendente','A pagar'],l.status)+paymentFields(l),async v=>{
  if(!StudioRules.isDate(v.date))throw Error('Data inválida.');
  const type=fixed?'Saída':v.type,paid=v.status==='Pago',payment=getPayment(v);
  if(paid&&v.date>today)throw Error('Data de pagamento não pode ser futura.');
  const row={...l,desc:v.desc.trim(),type,cat:v.cat.trim(),costCenter:fixed?'Despesas fixas':['Lembrancinhas','Presentes de aniversário'].includes(v.cat)&&type==='Saída'?'Relacionamento com clientes':v.costCenter,receiptRef:v.receiptRef.trim(),date:fixed&&!paid?due:v.date,status:v.status,...payment};
  if(!row.desc||!row.cat)throw Error('Informe descrição e categoria.');
  if(payment.method!=='Misto')delete row.payments;
  delete row.clientId;delete row.expenseClientId;
  if(v.clientLink&&state.clients.some(c=>c.id===v.clientLink)){if(type==='Entrada')row.clientId=v.clientLink;else row.expenseClientId=v.clientLink;}
  if(fixed)Object.assign(row,{fixedExpenseId:l.fixedExpenseId||occurrence.id,fixedMonth:month,dueDate:due});
  const draft=structuredClone(state);draft.ledger=[...draft.ledger.filter(x=>x.id!==row.id),row];
  await masterCommit(draft,'Lançamento salvo.');
 });
 bindPaymentFields();
 if(fixed&&l.status!=='Pago'){
  const f=document.getElementById('modalForm');
  if(f)f.elements.status.addEventListener('change',()=>{f.elements.date.value=f.elements.status.value==='Pago'?today:due;});
 }
}
function fixedExpensesPage(){
 const rows=StudioRules.fixedOccurrences(state,reportMonth),reminders=StudioRules.fixedReminders(state,today),templates=state.settings.fixedExpenses||[];
 const upcoming=reminders.filter(x=>x.days>=0),overdue=reminders.filter(x=>x.days<0);
 return '<div class="grid kpis">'+kpi('Previsto no mês',money(rows.reduce((s,x)=>s+x.amount,0)),'Contas cadastradas','wallet')+kpi('Pago no mês de referência',money(rows.filter(x=>x.entry?.status==='Pago').reduce((s,x)=>s+x.amount,0)),'Por competência da conta','check','green')+kpi('Vencidas',money(overdue.reduce((s,x)=>s+x.amount,0)),overdue.length+' conta(s) pendente(s)','alert','rose')+kpi('Vencem em breve',money(upcoming.reduce((s,x)=>s+x.amount,0)),upcoming.length+' conta(s) em atenção','clock','nude')+'</div>'+
 '<div class="report-controls">'+reportMonthPicker()+'</div>'+
 panel('Contas do mês','Projeções não entram no caixa até gerar o lançamento. Após pagar, informe a data real.',table(['Vencimento','Descrição','Forma','Valor','Status','Ações'],rows.map(x=>[fmt(x.due,{day:'2-digit',month:'2-digit',year:'numeric'}),e(x.name),paymentLabel(x),money(x.amount),status(x.entry?.status==='Pago'?'Pago':x.due<today?'Atrasado':x.entry?'A pagar':'Pendente'),x.entry?btn(x.entry.status==='Pago'?'Ver / editar':'Pagar / editar','ledger:'+x.entry.id,'smallbtn','edit'):btn('Lançar / pagar','fixedPost:'+x.id+':'+x.month,'smallbtn','plus')]),'',false))+
 (overdue.length?panel('Contas vencidas','Inclui competências anteriores ainda não liquidadas.',table(['Vencimento','Descrição','Valor','Ações'],overdue.map(x=>[fmt(x.due,{day:'2-digit',month:'2-digit',year:'numeric'}),e(x.name),money(x.amount),x.entry?btn('Pagar / editar','ledger:'+x.entry.id,'smallbtn'):btn('Lançar / pagar','fixedPost:'+x.id+':'+x.month,'smallbtn')]),'',false)):'')+
 panel('Despesas cadastradas','Edite valores, vencimentos e alertas. Lançamentos anteriores permanecem como registrados.',table(['Despesa','Vence dia','Valor','Forma','Lembrete','Situação','Ações'],templates.filter(f=>!isArchived(f)&&match(f)).map(f=>[e(f.name),e(f.dueDay),money(f.amount),paymentLabel(f),e(f.reminderDays)+' dias antes',status(f.active?'Ativo':'Inativo'),btn('Editar','fixedExpense:'+f.id,'smallbtn','edit')+archiveButton('fixedExpenses',f.id)]),'',true),archiveListButton('fixedExpenses')+btn('Nova despesa fixa','fixedExpense','primary','plus'));
}
function fixedExpenseForm(fid=''){if(fid&&archiveRows('fixedExpenses').some(x=>x.id===fid&&isArchived(x)))return notify('Restaure este cadastro antes de editar.');
 const old=(state.settings.fixedExpenses||[]).find(x=>x.id===fid);
 const f=old||{id:id(),name:'',cat:'Aluguel',amount:0,method:'Pix',dueDay:10,startMonth:currentMonth,reminderDays:3,active:true};
 form(old?'Editar despesa fixa':'Nova despesa fixa',field('name','Descrição',f.name,'text','required maxlength="150"',true)+categoryField(f.cat)+field('startMonth','Primeiro mês',f.startMonth,'month','required')+field('dueDay','Dia mensal de vencimento',f.dueDay,'number','min="1" max="31" required')+field('reminderDays','Lembrar quantos dias antes?',f.reminderDays,'number','min="0" max="31" required')+field('amount','Valor previsto (R$)',f.amount,'number','min=".01" step=".01" required')+paymentFields(f)+check('active','Gerar previsão mensal enquanto ativa',f.active)+'<p class="field full small muted">Se o mês não tiver o dia escolhido, vence no último dia do mês. Desativar interrompe as projeções não lançadas; as contas já lançadas continuam registradas.</p>',async v=>{
  const name=v.name.trim(),cat=v.cat.trim();if(!name||!cat||!StudioRules.validMonth(v.startMonth)||v.startMonth.slice(0,4)<String(Number(today.slice(0,4))-10))throw Error('Confira descrição, categoria e primeiro mês (até 10 anos atrás).');
  const item={id:f.id,name,cat,startMonth:v.startMonth,dueDay:StudioRules.number(v.dueDay,'Dia',1,31,true),reminderDays:StudioRules.number(v.reminderDays,'Lembrete',0,31,true),active:!!v.active,...getPayment(v)};
  const draft=structuredClone(state);draft.settings.fixedExpenses=[...(draft.settings.fixedExpenses||[]).filter(x=>x.id!==item.id),item];await masterCommit(draft,'Despesa fixa salva.');
 });
 bindPaymentFields();
}
function fixedPost(fid,month){
 const x=StudioRules.fixedOccurrences(state,month).find(x=>x.id===fid);
 if(!x)return notify('Conta indisponível.');
 return x.entry?ledgerForm(x.entry.id):ledgerForm('','fixed',x);
}
function supplierForm(fid=''){if(fid&&archiveRows('suppliers').some(x=>x.id===fid&&isArchived(x)))return notify('Restaure este cadastro antes de editar.');
 const f=state.suppliers.find(x=>x.id===fid)||{id:id(),name:'',cat:'Materiais',phone:'',notes:'',active:true};
 form('Fornecedor / prestador',field('name','Empresa / nome',f.name,'text','maxlength="150" required',true)+select('cat','Categoria',StudioDirectory.categories,f.cat)+select('active','Situação',['Ativo','Inativo'],StudioDirectory.active(f)?'Ativo':'Inativo')+field('contact','Pessoa de contato',f.contact||'','text','maxlength="120"')+field('phone','WhatsApp (+55 e DDD)',f.phone||'')+field('email','E-mail',f.email||'','email','maxlength="254"')+field('city','Cidade / região',f.city||'','text','maxlength="120"')+field('website','Site (HTTPS)',f.website||'','url','maxlength="500"',true)+area('terms','Condições comerciais / prazo',f.terms||'')+area('notes','Observações internas',f.notes||''),v=>{
 const n=StudioDirectory.supplier({...v,phone:normalizePhone(v.phone)},f);
 saveItem(state.suppliers,n);
 });
}
function waitForm(wid='',publicMode=false){let w=state.wait.find(x=>x.id===wid)||{id:id(),name:'',service:activeRows('services')[0]?.id,date:date,period:'Qualquer',type:'Nova cliente',status:'Aguardando'};form('Lista de espera',field('name','Nome',w.name,'text','required',true)+select('service','Procedimento',state.services.filter(s=>!isArchived(s)||s.id===w.service).map(s=>[s.id,s.name+(isArchived(s)?' (arquivado)':'')]),w.service)+field('date','Data desejada',w.date,'date','required')+select('period','Período',['Manhã','Tarde','Qualquer'],w.period)+select('type','Tipo',['Nova cliente','Recorrente'],w.type)+(publicMode?check('accept','Autorizo o contato sobre vagas (simulado).'):select('status','Status',['Aguardando','Notificada','Agendada','Expirada','Recusada'],w.status)),v=>{if(publicMode&&!v.accept)throw Error('Confirme o aceite.');saveItem(state.wait,{...w,...v})})}
const weekdayNames=['Segunda','Terça','Quarta','Quinta','Sexta','Sábado','Domingo'];
const normalizedWord=v=>String(v).normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase().trim().replace(/-feira$/,'');
function selectedWeekdays(value){const vals=String(value||'').replace(/\s+e\s+/gi,',').split(/[,;]+/).map(normalizedWord);return weekdayNames.filter(x=>vals.includes(normalizedWord(x)))}
function weekdayFields(value){const chosen=selectedWeekdays(value);return '<fieldset class="field full weekday-picker"><legend>Dias de atendimento</legend>'+weekdayNames.map((d,i)=>'<label><input type="checkbox" name="weekday'+i+'" '+(chosen.includes(d)?'checked':'')+'><span>'+e(d)+'</span></label>').join('')+'</fieldset>'}
function numericChoices(name,label,options,value,suffix=''){const vals=[...new Set([...options,Number(value)].filter(Number.isFinite))].sort((a,b)=>a-b);return select(name,label,vals.map(n=>[n,num(n)+suffix]),value)}
const range=(start,end,step=1)=>Array.from({length:Math.floor((end-start)/step)+1},(_,i)=>start+i*step);
function timeChoices(name,label,value){const opts=range(0,1425,15).map(n=>String(Math.floor(n/60)).padStart(2,'0')+':'+String(n%60).padStart(2,'0'));if(value&&!opts.includes(value))opts.push(value);return select(name,label,opts.sort(),value)}
function formatWorkPeriods(row){return StudioRules.periodsOf(row).map(x=>x.start+' – '+x.end).join(' / ')}
function weekHoursSummary(s){const all=StudioRules.weeklyHours(s);return [1,2,3,4,5,6,0].map(i=>StudioRules.dayNames[i]+': '+(all[i].enabled?formatWorkPeriods(all[i]):'Fechado')).join(' · ')}
let workPeriodSerial=0;
function workPeriodRow(key,period={start:'',end:''}){
 const uid='work-period-'+key+'-'+(++workPeriodSerial);
 return '<div class="work-period" data-work-period><div class="field"><label for="'+uid+'-start">Abre</label><input id="'+uid+'-start" type="time" data-hour-start value="'+e(period.start)+'" required></div><div class="field"><label for="'+uid+'-end">Fecha</label><input id="'+uid+'-end" type="time" data-hour-end value="'+e(period.end)+'" required></div><button class="btn smallbtn work-period-remove" type="button" data-hours-remove aria-label="Remover período">Remover</button></div>';
}
function workDayEditor(key,label,row){
 return '<div class="weekly-hours-row workday-editor field full" data-workday="'+e(key)+'" data-original-periods="'+e(JSON.stringify(StudioRules.periodsOf(row)))+'"><div class="workday-heading"><label class="weekday-enable"><input data-hours-enabled type="checkbox" '+(row.enabled?'checked':'')+'> '+e(label)+'</label><span class="muted small" data-hours-status></span></div><div class="workday-body" data-hours-body><div class="work-periods" data-hours-list>'+StudioRules.periodsOf(row).map(p=>workPeriodRow(key,p)).join('')+'</div><button class="btn smallbtn work-period-add" type="button" data-hours-add>'+icon('plus')+' Adicionar período</button></div></div>';
}
function businessHoursFields(s){
 const all=StudioRules.weeklyHours(s);
 return '<div class="field full"><p class="small muted">Defina os períodos de atendimento de cada dia. Adicione quantos precisar (até oito); os espaços entre eles ficam indisponíveis automaticamente no portal. Você pode fazer encaixes manuais com confirmação. Desmarque os dias fechados. Reservas anteriores são preservadas.</p><div class="weekly-hours">'+[1,2,3,4,5,6,0].map(i=>workDayEditor(i,StudioRules.dayNames[i],all[i])).join('')+'</div></div>';
}
function readWorkDay(form,key){
 const box=form.querySelector('[data-workday="'+key+'"]');
 if(!box)throw Error('Configuração de expediente não encontrada.');
 const row={enabled:box.querySelector('[data-hours-enabled]').checked,periods:Array.from(box.querySelectorAll('[data-work-period]'),r=>({start:r.querySelector('[data-hour-start]').value,end:r.querySelector('[data-hour-end]').value}))};
 if(!row.enabled){try{StudioRules.normalizeWorkDay(row)}catch{row.periods=JSON.parse(box.dataset.originalPeriods);}}
 return row;
}
function bindWorkPeriodEditor(){
 const f=document.getElementById('modalForm');if(!f)return;
 const sync=box=>{const open=box.querySelector('[data-hours-enabled]').checked,rows=Array.from(box.querySelectorAll('[data-work-period]'));box.querySelector('[data-hours-status]').textContent=open?(rows.length===1?'1 período':rows.length+' períodos'):'Fechado';box.querySelector('[data-hours-body]').hidden=!open;rows.forEach(r=>r.querySelector('[data-hours-remove]').disabled=rows.length<=1);box.querySelector('[data-hours-add]').disabled=rows.length>=8;box.querySelectorAll('input[type="time"]').forEach(x=>{x.required=open;x.disabled=!open})};
 f.querySelectorAll('[data-workday]').forEach(sync);
 f.addEventListener('change',ev=>{if(ev.target.matches('[data-hours-enabled]'))sync(ev.target.closest('[data-workday]'))});
 f.addEventListener('click',ev=>{const btn=ev.target.closest('[data-hours-add],[data-hours-remove]');if(!btn)return;const box=btn.closest('[data-workday]'),list=box.querySelector('[data-hours-list]');if(btn.hasAttribute('data-hours-add')&&list.children.length<8){list.insertAdjacentHTML('beforeend',workPeriodRow(box.dataset.workday));sync(box);list.lastElementChild.querySelector('[data-hour-start]').focus()}else if(btn.hasAttribute('data-hours-remove')&&list.children.length>1){btn.closest('[data-work-period]').remove();sync(box)}});
}
function settingsForm(type){let s=state.settings,fields='';if(type==='profile')fields=field('studio','Nome do estúdio',s.studio,'text','required')+field('professional','Profissional',s.professional,'text','required')+field('phone','WhatsApp (+55, DDD e número)',s.phone||'+55','tel','maxlength="30" placeholder="+55 (47) 99999-9999"')+field('email','E-mail',s.email,'email')+field('pix','Chave Pix cadastrada no banco',s.pix,'text','',true)+field('pixBank','Banco da chave Pix',s.pixBank||'Banco Itaú Unibanco S.A.','text','maxlength="100"',true)+field('pixName','Nome do titular da conta Pix',s.pixName||'','text','maxlength="100"',true)+field('pixCity','Cidade do recebedor Pix',s.pixCity||'','text','maxlength="80"',true)+businessHoursFields(s);if(type==='businessHours')fields=businessHoursFields(s);if(type==='agendaSettings')fields=businessHoursFields(s)+numericChoices('priority','Meta diária de capacidade com recorrentes',range(0,100,5),s.priority,'%')+numericChoices('priorityReleaseDays','Liberar para novas clientes (dias antes)',range(0,30),s.priorityReleaseDays)+numericChoices('waitMinutes','Tempo de resposta (min)',[5,10,15,20,30,45,60,90,120,180,240,720,1440],s.waitMinutes);if(type==='policy')fields='<p class="field full muted">Restrições obrigatórias são definidas individualmente no perfil da cliente. Abaixo, configure apenas o Pix opcional e a fidelidade.</p>'+numericChoices('signal','Sinal Pix opcional (%)',range(5,100,5),s.signal,'%')+numericChoices('cashback','Cashback (%)',range(0,100,1),s.cashback,'%');if(type==='taxParams')fields=field('limit','Limite de referência (R$)',s.limit,'number','min="1" step=".01"')+field('rate','Percentual de provisão (%)',s.rate,'number','min="0" max="100" step=".01"');form(type==='profile'?'Editar perfil':type==='businessHours'?'Editar horário de funcionamento':'Editar parâmetros',fields,async v=>{if(['profile','businessHours','agendaSettings'].includes(type)){Object.assign(v,StudioRules.normalizeWeeklyHours(StudioRules.dayNames.map((_,i)=>readWorkDay(document.getElementById('modalForm'),i)),s));}if(type==='agendaSettings'){StudioRules.number(v.priority,'Meta de recorrentes',0,100,true);StudioRules.number(v.priorityReleaseDays,'Dias de liberação',0,30,true);}if(type==='profile'){v.studio=v.studio.trim();v.professional=v.professional.trim();if(!v.studio||!v.professional)throw Error('Informe o nome do estúdio e da profissional.');v.phone=normalizePhone(v.phone);v.email=v.email.trim().toLowerCase();if(s.portalPix&&!String(v.pix||'').trim())throw Error('Desative o Pix no portal antes de remover a chave.');}if(type==='profile'&&String(v.pix||'').trim()){v.pix=StudioPix.key(v.pix);StudioPix.merchant(v.pixName,25,'o nome do titular Pix');StudioPix.merchant(v.pixCity,15,'a cidade do recebedor');}const draft=structuredClone(state);for(let k in v)draft.settings[k]=typeof s[k]==='number'?+v[k]:v[k];await masterCommit(draft,'Configurações atualizadas.');});if(['profile','businessHours','agendaSettings'].includes(type))bindWorkPeriodEditor()}
const mediaDefaults=Object.freeze({gallery:['Unhas feitas por mim','Inspirações da internet'],products:['Cuidados com as unhas','Esmaltes','Alongamento','Acessórios','Outros'],courses:['Curso','Workshop','Aula','Masterclass','Publicação','Evento']});
const categoryKey=v=>String(v||'').normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLocaleLowerCase('pt-BR').trim().replace(/\s+/g,' ');
function mediaCategories(type,source=state){
 const all=[...(mediaDefaults[type]||[]),...((Array.isArray(source.mediaCategories?.[type])?source.mediaCategories[type]:[])),...(source[type]||[]).map(x=>x.cat).filter(Boolean)];
 const keys=new Set();
 return all.filter(x=>typeof x==='string'&&x.trim()&&!keys.has(categoryKey(x))&&keys.add(categoryKey(x)));
}
function addMediaCategory(draft,type,input){
 if(!['gallery','products'].includes(type))throw Error('Categoria inválida.');
 const name=String(input||'').normalize('NFC').trim().replace(/\s+/g,' ');
 if(name.length<2||name.length>60||/[\u0000-\u001f\u007f]/.test(name)||name==='__new__')throw Error('Informe um nome entre 2 e 60 caracteres.');
 if(mediaCategories(type,draft).some(x=>categoryKey(x)===categoryKey(name)))throw Error('Esta categoria já existe. Selecione-a na lista.');
 const existing=Array.isArray(draft.mediaCategories?.[type])?draft.mediaCategories[type]:[];
 if(existing.length>=100)throw Error('Limite de 100 categorias personalizadas atingido.');
 draft.mediaCategories={...(draft.mediaCategories||{}),[type]:[...existing,name]};return name;
}
function mediaCategoryDialog(type){
 if(!['gallery','products'].includes(type))return;
 form(type==='gallery'?'Categorias de inspirações':'Categorias da vitrine',
 '<div class="field full"><strong>Categorias disponíveis</strong><div class="category-list">'+mediaCategories(type).map(x=>'<span class="category-chip">'+e(x)+'</span>').join('')+'</div></div>'+
 field('category','Nome da nova categoria','','text','maxlength="60" minlength="2" required',true),async v=>{
  try{const draft=structuredClone(state);const name=addMediaCategory(draft,type,v.category);await masterCommit(draft,'Categoria criada: '+name,()=>{render();mediaCategoryDialog(type)})}
  catch(err){const el=document.getElementById('modalError');if(el)el.textContent=err.message;else notify(err.message)}
 },'Criar categoria');
}
function inspirationAddonSelection(container){
 return Array.from(container?.querySelectorAll('[data-inspiration-addon]')||[]).map(el=>({id:el.dataset.inspirationAddon,qty:Number(el.value)})).filter(x=>x.qty>0);
}
function inspirationAddonMarkup(primaryId,selection=[]){
 const linked=StudioRules.compatibleAddons(state,primaryId);
 const isRepair=x=>x.applicationKind==='repair'||(x.applicationKind!=='decoration'&&/repar|reposi|quebrad|canto|descolad|ro[ií]d/i.test(x.name));
 const repairs=linked.filter(isRepair),options=linked.filter(x=>!isRepair(x));
 const invalid=selection.some(a=>!options.some(x=>x.id===a.id&&a.qty>=1&&a.qty<=Number(x.addonMax||1)));
 return (invalid?'<p class="callout small">Há adicionais antigos indisponíveis. Revise a combinação antes de salvar.</p>':'')+
 (options.length?options.map(x=>{
   const max=Math.min(20,Math.max(1,Number(x.addonMax)||1)),selected=selection.find(a=>a.id===x.id)?.qty||0;
   return '<div class="inspiration-addon-row"><label for="inspiration-addon-'+e(x.id)+'"><strong>'+e(x.name)+'</strong><small class="muted">'+money((x.linkedPrice?x.price:StudioRules.effectivePrice(state,x,today)))+' / unidade · '+e(x.duration)+' min</small></label><select id="inspiration-addon-'+e(x.id)+'" data-inspiration-addon="'+e(x.id)+'" aria-label="Quantidade de '+e(x.name)+'">'+Array.from({length:max+1},(_,i)=>'<option value="'+i+'"'+(i===selected?' selected':'')+'>'+i+(i===0?' — Não incluir':'')+'</option>').join('')+'</select></div>';
 }).join(''):'<p class="small muted">Nenhum adicional de decoração vinculado a este serviço.</p>')+
 '<div class="callout small"><strong>Reposições e reparos no agendamento</strong><p>'+(repairs.length?'A cliente poderá incluir, se precisar: '+repairs.map(x=>e(x.name)).join(' · ')+'. Não fazem parte da composição da foto.':'Nenhuma reposição ou reparo vinculado ao serviço. Para oferecer essa opção, configure o vínculo nos serviços, não na inspiração.')+'</p></div><div id="inspiration-combination-total" class="inspiration-combination-total" role="status"></div>';
}
function bindInspirationAddons(item){
 const picker=document.getElementById('f_serviceId'),role=document.getElementById('f_galleryRole'),box=document.getElementById('inspiration-addons-editor'),rows=document.getElementById('inspiration-addons-rows');
 if(!picker||!role||!box||!rows)return;
 const update=()=>{const total=document.getElementById('inspiration-combination-total');if(!total)return;
   try{const q=StudioRules.inspirationQuote(state,picker.value,today,inspirationAddonSelection(rows));total.innerHTML='<strong>Valor da inspiração: '+money(q.price)+'</strong><span>Duração total: '+e(q.duration)+' min</span><small class="muted">Valores vigentes hoje. Os reajustes e o tempo final serão calculados na data do agendamento.</small>';}
   catch(err){total.textContent=err.message;}
 };
 const render=(selection=[])=>{box.hidden=role.value!=='inspiration'||!picker.value;rows.innerHTML=box.hidden?'':inspirationAddonMarkup(picker.value,selection);update()};
 picker.addEventListener('change',()=>render());role.addEventListener('change',()=>render());rows.addEventListener('change',update);
 render(item.inspirationAddons||[]);
}
function multiInspirationMarkup(item){
 const links=inspirationLinks(item),services=activeRows('services').filter(x=>x.active&&!x.addonOnly);
 return '<div class="field full" id="multi-inspiration-links"><h3>Serviços e composição de cada inspiração</h3><p class="small muted">Marque os procedimentos compatíveis. Defina apenas a decoração de cada opção. Os reparos vinculados ao serviço ficam disponíveis para a cliente no agendamento, sem inclusão automática.</p>'+services.map((x,i)=>{const l=links.find(z=>z.serviceId===x.id);return '<details class="linked-addon-config" '+(l?'open':'')+'><summary>'+e(x.cat+' · '+x.name)+'</summary><label><input type="checkbox" data-inspiration-service="'+e(x.id)+'" '+(l?'checked':'')+'> Disponível neste catálogo</label><div data-inspiration-config="'+e(x.id)+'">'+inspirationAddonMarkup(x.id,l?.addons||[]).replaceAll('id="inspiration-addon-','id="inspiration-'+e(x.id)+'-addon-').replaceAll('for="inspiration-addon-','for="inspiration-'+e(x.id)+'-addon-').replace('id="inspiration-combination-total"','data-multi-total')+'</div></details>'}).join('')+'</div>';
}
function readMultiInspiration(form){
 return [...form.querySelectorAll('[data-inspiration-service]:checked')].map(el=>({serviceId:el.dataset.inspirationService,addons:inspirationAddonSelection(el.closest('details').querySelector('[data-inspiration-config]'))}));
}
function bindMultiInspiration(){
 const form=document.getElementById('modalForm'),role=document.getElementById('f_galleryRole'),box=document.getElementById('multi-inspiration-links'),legacy=document.getElementById('f_serviceId');if(!form||!box||!role)return;
 const sync=()=>{box.hidden=role.value!=='inspiration';if(legacy){legacy.closest('.field').hidden=!box.hidden;legacy.disabled=!box.hidden;}box.querySelectorAll('[data-inspiration-service]').forEach(el=>{const config=el.closest('details').querySelector('[data-inspiration-config]');config.hidden=!el.checked;if(el.checked){try{const q=StudioRules.inspirationQuote(state,el.dataset.inspirationService,today,inspirationAddonSelection(config));config.querySelector('[data-multi-total]').textContent=money(q.price)+' · '+q.duration+' min';}catch(err){config.querySelector('[data-multi-total]').textContent=err.message;}}});};
 form.addEventListener('change',sync);sync();
}
function contentForm(type,cid=''){
 if(cid&&archiveRows(type).some(x=>x.id===cid&&isArchived(x)))return notify('Restaure este cadastro antes de editar.');
 const c=state[type].find(x=>x.id===cid)||{id:id(),name:'',cat:'',desc:'',image:'',url:'',active:false},custom=['gallery','products'].includes(type);
 const cats=mediaCategories(type);if(c.cat&&!cats.includes(c.cat))cats.push(c.cat);
 form(type==='gallery'?'Inspiração':type==='products'?'Produto recomendado':'Curso / workshop',
 field('name','Título',c.name,'text','required',true)+select('cat','Categoria',[['','Selecione uma categoria'],...cats,...(custom?[['__new__','+ Criar nova categoria…']]:[])],c.cat,true)+
 (custom?'<div id="newMediaCategory" class="field full" hidden><label for="f_newCategory">Nome da nova categoria</label><input id="f_newCategory" name="newCategory" type="text" maxlength="60" minlength="2" disabled></div>':'')+
 area('desc','Descrição',c.desc)+(type==='gallery'?select('galleryRole','Exibir no portal',[['inspiration','Álbum de inspirações'],['service_example','Fotos de exemplo do serviço']],c.galleryRole||(c.serviceId?'service_example':'inspiration'),true)+select('serviceId','Serviço vinculado (opcional para inspirações)',[['','Sem vínculo'],...state.services.filter(s=>(s.active||s.id===c.serviceId)&&!s.addonOnly).map(s=>[s.id,s.name+' · '+money(StudioRules.effectivePrice(state,s,today))])],c.serviceId||'',true)+multiInspirationMarkup(c):'')+photoField('image','URL da imagem (https://)',c.image)+(type!=='gallery'?field('url',type==='products'?'Link de compra':'Link da aula',c.url,'url','',true):'')+check('active','Publicar no portal',c.active),
 async v=>{try{
   if(!v.cat)throw Error('Selecione uma categoria.');if([v.image,v.url].some(x=>x&&!publicHttps(x)))throw Error('Use URLs HTTPS válidas.');
   const draft=structuredClone(state),category=v.cat==='__new__'&&custom?addMediaCategory(draft,type,v.newCategory):v.cat;
   if(!mediaCategories(type,draft).includes(category)&&category!==c.cat)throw Error('Categoria inválida.');
   if(type==='gallery'&&v.serviceId&&!draft.services.some(s=>s.id===v.serviceId&&!s.addonOnly))throw Error('Serviço indisponível.');if(type==='gallery'&&v.galleryRole==='service_example'&&!v.serviceId)throw Error('Vincule um serviço à foto de exemplo.');
   const {newCategory,...saved}=v,item={...c,...saved,cat:category,active:!!v.active},i=draft[type].findIndex(x=>x.id===c.id);
   if(type==='gallery'){
    if(v.galleryRole==='inspiration'){item.inspirationLinks=readMultiInspiration(document.getElementById('modalForm'));for(const link of item.inspirationLinks)StudioRules.inspirationQuote(draft,link.serviceId,today,link.addons);item.serviceId='';item.inspirationAddons=[];}
    else{delete item.inspirationLinks;item.inspirationAddons=[];}
   }
   if(i===-1)draft[type].push(item);else draft[type][i]=item;
   await masterCommit(draft,'Conteúdo salvo.',()=>{close();render()});
 }catch(err){const el=document.getElementById('modalError');if(el)el.textContent=err.message;else notify(err.message)}});
 if(custom){const selectCat=document.getElementById('f_cat'),wrapper=document.getElementById('newMediaCategory'),input=document.getElementById('f_newCategory');
  const toggle=()=>{const creating=selectCat.value==='__new__';wrapper.hidden=!creating;input.required=creating;input.disabled=!creating;if(creating)input.focus()};
  selectCat?.addEventListener('change',toggle);
 }
 if(type==='gallery')bindMultiInspiration();
 bindPhotoUploads()
}
function exportCSV(type){if(type==='ledger')return exportFinancial('ledger_csv');let arr=type==='shopping'?state.stock.filter(stockAlert).map(p=>({produto:p.name,motivo:stockReason(p),saldoValido:stockTotal(p),unidade:p.measure,status:state.shopping[p.id]||'Pendente'})):type==='ledger'?visibleLedger():state[type];if(!Array.isArray(arr)||!arr.length){notify('Não há dados para exportar.');return}let keys=[...new Set(arr.flatMap(Object.keys))],safe=StudioRules.safeCsvCell;let content='\uFEFF'+[keys.map(safe).join(';'),...arr.map(x=>keys.map(k=>safe(x[k])).join(';'))].join('\n');let url=URL.createObjectURL(new Blob([content],{type:'text/csv;charset=utf-8'})),a=document.createElement('a');a.href=url;a.download='pintart-'+type+'.csv';a.click();URL.revokeObjectURL(url);notify('CSV preparado.')}

function mfaSettingsDialog(){
 if(document.querySelector('.mfa-overlay')||!state||!StudioCloud.hasSession())return;
 if(StudioCloud.hasPending()||StudioCloud.isBlocked()){notify('Aguarde a sincronização.');return}
 const app=document.getElementById('app'),overlay=document.createElement('div');overlay.className='backup-overlay mfa-overlay';
 overlay.setAttribute('role','dialog');overlay.setAttribute('aria-modal','true');overlay.setAttribute('aria-label','Autenticação em dois fatores');
 document.body.appendChild(overlay);app.inert=true;
 let busy=false;
 const dismiss=()=>{overlay.remove();app.inert=false};
 const screen=(body)=>{overlay.innerHTML='<section class="auth-card"><h1>Autenticação em dois fatores</h1>'+body+'<p id="mfaSettingsMessage" class="auth-message" role="status" aria-live="polite"></p><button class="btn" type="button" id="mfaClose">Fechar</button></section>';overlay.querySelector('#mfaClose').addEventListener('click',()=>{if(!busy)dismiss()})};
 const setBusy=value=>{busy=value;overlay.querySelectorAll('button,input').forEach(el=>el.disabled=value)};
 const message=text=>{overlay.querySelector('#mfaSettingsMessage').textContent=text};
 const showList=async()=>{
   screen('<p class="muted">Consultando a conta…</p>');setBusy(true);
   try{
     const factors=await StudioCloud.listFactors(),totp=factors.filter(f=>f.type==='totp'),verified=factors.filter(f=>f.status==='verified');
     screen('<p>'+ (verified.length?'Proteção ativa. Novos acessos exigem o segundo fator.':'Proteção ainda não ativada. Adicione um autenticador e confirme o primeiro código.')+'</p><div class="mfa-factor-list">'+totp.map((f,i)=>'<div class="listrow"><div><strong>'+e(f.name)+'</strong><p class="small muted">'+(f.status==='verified'?'Verificado':'Ativação pendente')+'</p></div><button class="btn smallbtn" type="button" data-mfa-remove="'+i+'">Remover</button></div>').join('')+'</div>'+(factors.some(f=>f.type!=='totp')?'<p class="small muted">A conta também possui fatores gerenciados fora deste painel.</p>':'')+'<p class="small muted">Se perder o único autenticador, pode perder o acesso. Prefira ter um segundo dispositivo ou uma recuperação segura do aplicativo.</p><button class="btn primary" type="button" id="mfaAdd">Adicionar aplicativo autenticador</button>');
     overlay.querySelector('#mfaAdd').disabled=totp.some(f=>f.status==='unverified');
     overlay.querySelector('#mfaAdd').addEventListener('click',async()=>{
       if(busy)return;setBusy(true);message('Preparando configuração…');
       try{showEnrollment(await StudioCloud.enrollTotp())}catch(err){message(err.message);setBusy(false)}
     });
     overlay.querySelectorAll('[data-mfa-remove]').forEach(button=>button.addEventListener('click',async()=>{
       if(busy)return;
       const f=totp[Number(button.dataset.mfaRemove)];
       const description=f.status==='verified'?(verified.length===1?'Remover o último autenticador desativa a exigência do segundo fator e encerra esta sessão. Continuar?':'Remover este autenticador encerra esta sessão. Confira se você ainda tem outro autenticador. Continuar?'):'Cancelar esta ativação pendente?';
       if(!window.confirm(description))return;
       setBusy(true);message('Removendo…');
       try{
         const result=await StudioCloud.removeFactor(f.id);
         if(result.signedOut){dismiss();resetAdministrativeSession('Autenticador removido. Entre novamente.');return}
         await showList();
       }catch(err){message(err.message);setBusy(false)}
     }));
     busy=false;
   }catch(err){message(err.message);setBusy(false)}
 };
 function showEnrollment(enrollment){
   const factorId=enrollment.id;
   screen('<p>1. No Google Authenticator, Microsoft Authenticator ou outro aplicativo TOTP, adicione uma conta.</p><div class="mfa-qr" id="mfaQr"></div><p class="small muted">Se estiver no mesmo celular, adicione manualmente a chave abaixo como uma conta baseada em tempo.</p><div class="mfa-secret" id="mfaSecret"></div><p class="small muted">Não compartilhe nem fotografe esta chave. Guarde a recuperação do autenticador em local privado.</p><form id="mfaEnrollForm"><div class="field"><label for="mfaEnrollCode">2. Código de seis dígitos do aplicativo</label><input id="mfaEnrollCode" type="password" inputmode="numeric" autocomplete="one-time-code" pattern="[0-9]{6}" maxlength="6" required></div><button class="btn primary" type="submit">Confirmar e ativar</button><button class="btn" type="button" id="mfaBack">Voltar sem ativar</button></form>');
   const qr=overlay.querySelector('#mfaQr');
   if(/^\s*<svg[\s>]/i.test(enrollment.qr)){const img=document.createElement('img');img.src='data:image/svg+xml;charset=utf-8,'+encodeURIComponent(enrollment.qr);img.alt='QR code de configuração do autenticador';qr.appendChild(img)}
   overlay.querySelector('#mfaSecret').textContent=enrollment.secret;
   // The enrollment secret is not retained anywhere besides the current screen.
   enrollment=null;busy=false;
   const form=overlay.querySelector('form'),code=overlay.querySelector('#mfaEnrollCode');
   overlay.querySelector('#mfaBack').addEventListener('click',()=>{if(!busy)showList()});
   form.addEventListener('submit',async ev=>{
     ev.preventDefault();if(busy)return;
     const entered=code.value;setBusy(true);message('Verificando código…');
     try{const payload=await StudioCloud.confirmEnrollment(factorId,entered);dismiss();openAdministrativePayload(payload);notify('Autenticação em dois fatores ativada.');}
     catch(err){if(!StudioCloud.hasSession()){dismiss();resetAdministrativeSession(err.message);return}message(err.message);setBusy(false);code.value='';code.focus()}
   });
   code.focus();
 }
 showList();
}
function backupDialog(mode){
 if(document.querySelector('.backup-overlay'))return;
 const checking=mode==='verify'||mode==='compare';const comparing=mode==='compare';
 const overlay=document.createElement('div');overlay.className='backup-overlay';overlay.setAttribute('role','dialog');overlay.setAttribute('aria-modal','true');overlay.setAttribute('aria-label',checking?'Verificar backup':'Gerar backup');
 overlay.innerHTML='<section class="auth-card"><h1>'+(comparing?'Conferir backup com o banco':checking?'Verificar arquivo de backup':mode==='unsynced'?'Cópia local não sincronizada':'Gerar backup protegido')+'</h1><p class="muted">'+(comparing?'Compare a cópia salva com os dados atuais. O arquivo e a senha não saem deste navegador. Nenhuma restauração será realizada.':checking?'Selecione o arquivo criptografado e informe sua senha. A verificação é local e não altera seus cadastros.':mode==='unsynced'?'Esta cópia pode conter alterações não gravadas e não deve substituir o banco sem revisão.':'A cópia operacional contém gestão e registros privados do portal e auditorias, no mesmo instante de leitura. Não contém credenciais Auth, autenticadores ou arquivos externos.')+'</p><form id="backupForm">'+(checking?'<div class="field"><label for="backupFile">Arquivo .pintart</label><input id="backupFile" type="file" accept=".pintart,application/json" required></div>':'')+'<div class="field"><label for="backupPassword">Senha do backup</label><input id="backupPassword" type="password" autocomplete="'+(checking?'current-password':'new-password')+'" '+(checking?'':'minlength="16" ')+'maxlength="1024" required></div>'+(!checking?'<div class="field"><label for="backupRepeat">Repita a senha</label><input id="backupRepeat" type="password" autocomplete="new-password" minlength="16" maxlength="1024" required></div><p class="small muted">Use uma senha longa, exclusiva, diferente da senha de login. Sem ela, não será possível abrir o arquivo.</p>':'')+'<div id="backupMessage" class="auth-message" role="status"></div><button type="submit" class="btn primary">'+(comparing?'Comparar com banco':checking?'Verificar integridade':'Baixar arquivo criptografado')+'</button><button type="button" class="btn" id="backupCancel">Fechar</button></form></section>';
 document.body.appendChild(overlay);
 const f=overlay.querySelector('form'),submit=f.querySelector('button[type=submit]'),cancel=overlay.querySelector('#backupCancel'),message=overlay.querySelector('#backupMessage'),password=overlay.querySelector('#backupPassword'),repeat=overlay.querySelector('#backupRepeat');
 cancel.addEventListener('click',()=>overlay.remove());
 f.addEventListener('submit',async ev=>{
  ev.preventDefault();if(submit.disabled)return;
  submit.disabled=true;cancel.disabled=true;message.textContent='Processando com criptografia…';
  try{
   if(!state||!StudioCloud.hasSession())throw Error('Entre novamente antes de acessar os backups.');
   if(checking){
    const file=overlay.querySelector('#backupFile').files[0];
    if(!file||file.size>StudioBackup.maxFileBytes)throw Error('Arquivo ausente ou muito grande.');
    const record=await StudioBackup.decrypt(await file.text(),password.value);
    const inspection=StudioBackup.inspect(record);
    let summary='Arquivo íntegro. '+(record.source==='cloud'?'Versão '+record.version:'Cópia local não sincronizada')+' · '+new Date(record.createdAt).toLocaleString('pt-BR',{timeZone:'America/Sao_Paulo'})+' · '+record.payload.clients.length+' clientes, '+record.payload.appointments.length+' atendimentos e '+record.payload.ledger.length+' lançamentos.';
    if(inspection.scope==='operational')summary+=' Cópia operacional: '+inspection.groups.map(x=>x.name+' ('+x.count+')').join('; ')+'.';
    if(inspection.warnings.length)summary+=' '+inspection.warnings.join(' ');
    if(comparing){
      if(inspection.scope!=='operational')throw Error('A comparação exige um backup operacional desta nova versão.');
      const comparison=StudioBackup.compare(record,await StudioCloud.fullSnapshot());
      summary+=' Banco na versão '+comparison.currentVersion+'. '+(comparison.identical?'Os registros incluídos coincidem com a cópia.':comparison.groups.some(x=>x.changed)?'Diferenças encontradas: '+comparison.groups.filter(x=>x.changed).map(x=>x.name+(x.archived===null?'': ' ('+x.archived+' na cópia / '+x.current+' no banco)')).join('; ')+'.':'A versão mudou; o conteúdo incluído coincide.');
    }
    message.textContent=summary+' Nenhum dado foi alterado. A leitura/comparação não comprova restauração.';

   }else{
    if(password.value!==repeat.value)throw Error('As senhas não coincidem.');
    const snapshot=mode==='unsynced'?{source:'unsynced',version:null,payload:JSON.parse(JSON.stringify(state))}:await StudioCloud.fullSnapshot();
    const encrypted=await StudioBackup.encrypt(snapshot,password.value);
    const url=URL.createObjectURL(new Blob([encrypted],{type:'application/octet-stream'})),link=document.createElement('a');
    link.href=url;link.download='pintart-'+(mode==='unsynced'?'local':'v'+snapshot.version)+'-'+new Date().toISOString().replace(/[:.]/g,'-')+'.pintart';
    document.body.appendChild(link);link.click();link.remove();setTimeout(()=>URL.revokeObjectURL(url),60000);
    message.textContent='Arquivo criptografado preparado. Confirme o download no navegador e guarde-o em um local privado.';
   }
  }catch(err){message.textContent=err.message||'Não foi possível processar o backup.'}
  finally{password.value='';if(repeat)repeat.value='';submit.disabled=false;cancel.disabled=false}
 });
 password.focus();
}
function act(action){let [a,b,c]=action.split(':');if(financeLoading||launchBusy||masterBusy){notify('Aguarde a operação em andamento.');return}
 if(a==='attendanceQuick')return attendanceQuick(b,c);if(a==='attendanceEdit')return attendanceEdit(b);if(a==='changePolicyForm')return changePolicyForm();if(a==='specialRequests')return specialRequests();if(a==='specialReply')return specialReply(b);if(a==='releaseMonth')return releaseMonth();if(a==='closeMonth')return closeMonth(b);
 if(a==='costLot')return costLotForm(b);if(a==='costLotDetail')return costLotDetail(b);if(a==='costClose')return costCloseForm(b);if(a==='costVisit')return costVisitForm(b);if(a==='costVisitDetail')return costVisitDetail(b);if(a==='costAddLine')return costAddLine();if(a==='technicalAddLine')return technicalAddLine();
 if(a==='emailTest')return emailTestForm();if(a==='emailEnable'||a==='emailPause')return emailSetEnabled(a==='emailEnable');
 if(a==='whatsappNext')return nextWhatsApp();if(a==='whatsappRefresh')return refreshWhatsAppQueue();if(a==='whatsappCopy')return copyWhatsAppDraft(b);if(a==='relationshipNext')return nextRelationship();if(a==='relationshipRefresh')return loadRelationships('refresh');if(a==='relationshipPreview')return relationshipPreview(b);if(a==='relationshipWhats')return relationshipWhats(b);if(a==='relationshipDismiss')return relationshipDismiss(b);
 if(a==='dailyRefresh')return loadDailyReports().catch(()=>{});if(a==='dailyConfig')return dailyConfig();if(a==='dailyEmailConfig')return dailyEmailConfig();if(a==='dailyGenerate')return dailyGenerate();if(a==='dailyHistorySearch')return searchDailyHistory();if(a==='dailyHistoryClear')return searchDailyHistory(true);if(a==='dailyHistoryPrev')return dailyHistoryPage(-1);if(a==='dailyHistoryNext')return dailyHistoryPage(1);if(a==='dailyDetail')return dailyDetail(b);
 if(a==='agendaBlock')return agendaBlockForm(b);if(a==='removeAgendaBlock')return removeAgendaBlock(b);if(a==='fixedExpense')return fixedExpenseForm(b);if(a==='fixedPost')return fixedPost(b,c);if(a==='giftExpense')return ledgerForm('','gift');if(a==='newExpense')return ledgerForm('','expense');if(a==='installmentNew')return installmentForm();if(a==='installmentPay')return installmentPayForm(b);if(a==='projectionDrill'){projectionDetail=b;render();return;}
 if(a==='resumeRemembered')return startAdministrative();if(a==='authMode'){if(!StudioCloud.registrationOpen)return;authMode=authMode==='login'?'register':'login';authPage();return}
 if(a==='signout'){
   if(StudioCloud.hasPending()){notify('Aguarde a sincronização.');return}
   const until=StudioCloud.rememberedUntil?.()||0;
   dialog('Segurança da sessão',(until?'<div class="callout info">Navegador lembrado até '+e(new Date(until*1000).toLocaleString('pt-BR',{timeZone:'America/Sao_Paulo'}))+'. Bloqueie o painel para pedir somente a senha ao retornar.</div>':'<p class="muted">Para lembrar este navegador, selecione a opção de 30 dias na próxima verificação.</p>')+
     '<div class="actions">'+(until?btn('Bloquear painel','lockPanel','primary','settings'):'')+btn('Sair e esquecer navegador','forgetBrowser','danger')+'</div><p class="small muted">Esquecer revoga a sessão e exige o autenticador no próximo acesso.</p>',null);return;
 }
 if(a==='lockPanel'){StudioCloud.lockPanel().then(()=>resetAdministrativeSession('Painel bloqueado. Entre com sua senha.')).catch(err=>notify(err.message));return}
 if(a==='forgetBrowser'){if(StudioCloud.hasPending())return notify('Aguarde a sincronização.');if(!window.confirm('Encerrar e esquecer este navegador? O autenticador será exigido no próximo acesso.'))return;StudioCloud.logout().then(()=>resetAdministrativeSession());return}
 if(a==='discardExpiredSession'){if(!window.confirm('Sair e descartar alterações locais não sincronizadas? Salve uma cópia protegida antes, se necessário.'))return;StudioCloud.logout().then(()=>resetAdministrativeSession('Entre novamente.'));return}
 if(a==='reloadCloud'){StudioCloud.load().then(payload=>{state=hydrate(payload);lastSaved=JSON.stringify(state);launchInfo=null;document.querySelector('.cloud-block')?.remove();close();render()}).catch(err=>blockedOverlay(err.message));return}
 if(a==='downloadUnsaved'){if(state&&StudioCloud.hasSession())backupDialog('unsynced');return}
 if(a==='mfaSettings'){mfaSettingsDialog();return}
 if(a==='backupCloud'||a==='backupVerify'||a==='backupCompare'){if(state&&StudioCloud.hasSession()&&!StudioCloud.isBlocked())backupDialog(a==='backupCloud'?'cloud':a==='backupCompare'?'compare':'verify');return}
 if(!state||!StudioCloud.hasSession()||StudioCloud.isBlocked())return;
 if(a==='recNew')return recurrenceConfig();if(a==='recConfig')return recurrenceConfig(b);if(a==='recOpen'){recSelected=b;render();return}if(a==='recBack'){recSelected='';render();return}if(a==='recSingle')return recurrenceSingle(b);if(a==='recReview'){collectPreview();return recurrencePreview()}if(a==='recRemove'){collectPreview();recDraft?.rows.splice(Number(b),1);return recurrencePreview()}if(a==='recSave')return recurrenceSave(b);if(a==='recApprove')return recurrenceApprove(b);if(a==='recDiscard')return recurrenceDiscard(b);if(a==='recConfirm')return recurrenceStatus(b,'confirm');if(a==='recEnd')return recurrenceStatus(b,'end');if(a==='recCancel'){const ap=state.appointments.find(x=>x.id===b);if(ap)return recurrenceStatus(ap.recurrenceId,'cancel',b);return}if(a==='recMessage'||a==='recCopy'||a==='recWa'||a==='recEmail')return recurrenceMessage(b,a==='recCopy'?'copy':a==='recWa'?'wa':a==='recEmail'?'email':'');

 if(a==='ledgerToday'){period='day';ledgerAnchor=today;render();return}if(a==='ledgerShift'){try{const next=StudioFinancePeriod.shift(period,ledgerAnchor,Number(b));StudioFinancePeriod.bounds(period,next);ledgerAnchor=next;render()}catch{notify('Período inválido.')}return}if(a==='ledgerDrill'){ledgerAnchor=b.length===7?b+'-01':b;period=b.length===7?'month':'day';render();return}if(a==='ledgerPeriod')return ledgerPeriodForm();if(a==='courseSalesFor')return courseSalesNavigate(b);if(a==='courseSaleFromLedger')return courseSalesNavigate('',b);if(a==='courseSalesRefresh')return courseSalesLoad(salesCurrent?.id||'');if(a==='courseSalesAll'){salesFilter='';return courseSalesLoad()}if(a==='courseSalesBack'){salesCurrent=null;render();return courseSalesLoad()}if(a==='courseSaleOpen')return courseSalesLoad(b);if(a==='courseSaleNew')return courseSaleForm();if(a==='courseSalePay')return courseSalePaymentForm(b);if(a==='courseSaleCancel')return courseSaleCancel();if(a==='courseSaleReceipt')return courseSaleReceipt(b);if(a==='courseSaleAdjust')return courseSaleAdjustForm(b,c);
 if(a==='academyRefresh')return academyLoad(academyCurrent?.id||'');if(a==='academyOpen')return academyLoad(b);if(a==='academyBack'){academyCurrent=null;academyLesson=null;render();return academyLoad()}if(a==='academyCourse')return academyCourseForm(!!b);if(a==='academyModule')return academyModuleForm(b);if(a==='academyLessonNew'||a==='academyLessonEdit')return academyLessonForm(b,c);if(a==='academyEnroll')return academyEnrollForm();if(a==='academyEnrollToggle')return academyEnrollToggle(b);if(a==='academyCertificate')return academyCertificate(b);if(a==='academyCertificateEmail')return academyCertificate(b,'queue');if(a==='academyCertificateDownload')return academyCertificate(b,'download');if(a==='academyCopyCertificateCode')return academyCopyText(document.getElementById('academy-certificate-code')?.textContent,'Código de validação copiado.');if(a==='academyCopyCertificateMessage')return academyCopyText(document.getElementById('academy-certificate-message')?.textContent,'Mensagem copiada.');if(a==='academyCopyCode')return academyCopyCode(b);if(a==='academyCopyInvitation')return academyCopyInvitation();if(a==='academyInviteTest')return academyInviteTest();if(a==='academyInvite')return academyInvite(b);if(a==='academyInviteEmail')return academyInvite(b,true);if(a==='academyLessonOpen')return academyOpenLesson(b);if(a==='academyMaterialNew')return academyMaterialForm();if(a==='academyMaterialToggle')return academyMaterialToggle(b);if(a==='academyMaterialDownload')return academyMaterialDownload(b);if(a==='academyComment')return academyCommentForm(b);
 if(a==='exam')return careExam(b);if(a==='nailPhoto')return showNailPhoto(b,c);if(a==='careTimeline')return careTimeline(b);if(a==='careClient')return refreshCare(b);if(a==='careRefresh')return refreshCare();if(a==='careWindow')return careWindow();if(a==='carePreview')return carePreview(b);if(a==='careWhats')return careWhats(b);if(a==='careOutcome')return careOutcome(b);if(a==='careDismiss')return careDismiss(b);if(a==='careFilter'){careFilter=b;render();return}if(a==='rule'&&['r3','r4','r5'].includes(b))return careRule(state.rules.find(x=>x.id===b));
 if(a==='businessHours')return settingsForm('businessHours');
 if(a==='agendaForecast')return agendaForecast();if(a==='agendaForecastShift'){const d=new Date(b+'-01T12:00:00');d.setMonth(d.getMonth()+Number(c));return agendaForecast(d.getFullYear()+'-'+String(d.getMonth()+1).padStart(2,'0'));}if(a==='agendaPick'){if(StudioRules.isDate(b)){date=b;close();render();}return;}if(a==='clientAccount')return clientAccount(b);if(a==='clientMoney')return clientMoneyForm(b,c);if(a==='clientSettle')return clientMoneyForm(b,'receive',c);if(a==='agendaException')return agendaExceptionForm(b);if(a==='agendaExceptionRemove')return agendaExceptionRemove(b);
 if(a==='termTopics')return termTopicsForm();if(a==='portalAccepts')return portalAccepts(b);
 if(a==='productMetrics')return productMetricsForm();if(a==='productMetricsExport')return exportProductMetrics();
 if(a==='workspaceBilling'){go('finance');tab='billing';render();return refreshCustomerBalances()}
 if(a==='workspaceBalanceReminder')return customerBalanceReminder(b);if(a==='workspaceSendReminder'){const c=client(b),f=document.getElementById('payment-draft');if(c.consent&&f&&/^\+55\d{10,11}$/.test(c.phone))window.open('https://wa.me/'+c.phone.slice(1)+'?text='+encodeURIComponent(f.value),'_blank','noopener,noreferrer');return}if(a==='workspaceBalances')return refreshCustomerBalances();if(a==='workspaceBalance')return openCustomerBalance(b);if(a==='workspacePending')return openPendingProfiles();if(a==='workspaceProfile')return openCustomerProfile(b);if(a==='workspaceProfileApprove'||a==='workspaceProfileReject')return decideCustomerProfile(b,c,a==='workspaceProfileApprove');if(a==='workspaceInspiration')return openCustomerInspirations(b||'');if(a==='workspacePhoto')return openCustomerPhoto(b,c||'');if(a==='workspacePublish'||a==='workspaceUnpublish')return publishCustomerPhoto(b,a==='workspacePublish',c||'');
 if(a==='serviceApproval')return serviceApprovalForm();if(a==='mediaCats')return mediaCategoryDialog(b);
 if(a==='receiptNew')return receiptNew();if(a==='receiptView')return receiptOpen(b);if(a==='receiptRefresh')return loadReceipts(receiptOffset);if(a==='receiptPrev')return loadReceipts(receiptOffset-100);if(a==='receiptNext')return loadReceipts(receiptOffset+100);if(a==='receiptPdf')return receiptDownload();if(a==='receiptShare'||a==='receiptWhatsPdf')return receiptSharePdf();if(a==='receiptWhatsLink')return receiptShareLink();if(a==='receiptEmailPdf')return receiptSendEmailPdf();if(a==='receiptEmailHistory')return receiptEmailHistory();if(a==='receiptEmail')return receiptDraft('email');if(a==='receiptWhatsApp')return receiptDraft('whatsapp');if(a==='receiptVoid')return receiptVoid(b);
 if(a==='launchRefresh')return refreshLaunch();if(a==='launchBind'||a==='launchRevoke')return launchForm(b,a==='launchRevoke');
 if(a==='supplierQuote')return supplierQuoteForm(b);if(a==='preferSupplier')return preferSupplier(b);if(a==='taxParams')return taxProfileForm();if(a==='taxMonth')return taxMonthForm(b);if(a==='taxTask'||a==='taxSuggest')return taxTaskForm(b,a==='taxSuggest');if(a==='taxSim')return taxSimulationForm();if(a==='taxInvoicePrepare')return taxInvoicePrepare(b);if(a==='taxInvoiceCopy')return taxInvoiceCopy();if(a==='taxInvoiceImport')return taxInvoiceImport(b);if(a==='taxInvoice')return taxInvoiceForm(b);
 if(a==='financeDocsRefresh')return refreshFinanceDocuments();if(a==='financeDocOpen')return financeEvidenceOpen(b);if(a==='financeDocUpload')return financeDocUploadForm(b||'');if(a==='financeDocDownload')return financeDocDownload(b);if(a==='financeDocComplete')return financeDocComplete(b);if(a==='financeDocVoid'||a==='financeDocDiscard')return financeDocStateForm(b,a==='financeDocVoid'?'void':'abandon');if(a==='financeAuditDetail')return financeAuditDetail(b);if(a==='attendanceReport')return exportFinancial('attendance_pdf');if(a==='attendancePeriod')return exportFinancial('attendance_pdf',ledgerExportPeriod());if(a==='financePackage')return exportFinancial('package');if(a==='accountingEmailConfig')return accountingEmailConfigure();if(a==='accountingEmailDisable')return accountingEmailDisable();if(a==='accountingEmailSend')return accountingEmailSend();
 if(a==='reportXLSX')return exportFinanceXlsx();if(a==='financeRefresh')return refreshFinanceHistory();if(a==='financeClose'||a==='financeReopen')return financeClosingForm(a==='financeReopen');if(a==='financeFee'||a==='financeRefund')return financeAdjustmentForm(b,a==='financeFee'?'fee':'refund');if(a==='reportCSV'||a==='reportPrint')return monthlyReportAction(a);
 if(a==='publicBioEdit')return publicBioEdit();if(a==='publicBioCopy')return copyCustomerPortal(publicBioUrl);if(a==='publicBioShare')return sharePublicBio();if(a==='copyCustomerPortal')return copyCustomerPortal();if(a==='shareCustomerPortal')return shareCustomerPortal();
 if(['reset','publicWait','publicBooking','inspire'].includes(a))return;
 if(a==='appointmentAddons')return appointmentAddonsForm(b);if(a==='autoRefresh')return loadAutomation('refresh');if(a==='autoDone'||a==='autoDismiss')return loadAutomation(a==='autoDone'?'done':'dismiss',b);if(a==='pixCode')return pixCodeForm(b);if(a==='pixReceive'||a==='pixRefund')return pixReceiptForm(b,a==='pixRefund');if(a==='copyPix'){const el=document.getElementById('pix-copy');if(!el)return;el.select();if(navigator.clipboard)navigator.clipboard.writeText(el.value).then(()=>notify('Código Pix copiado.')).catch(()=>notify('Selecione e copie o código manualmente.'));else notify('Selecione e copie o código manualmente.');return}if(a==='portalRefresh')return refreshPortal(true);if(a==='waitRefresh')return refreshPortal(true);if(a==='waitNotice'){go('portalRequests');return;}if(a==='waitOffer')return waitOfferForm(b);if(a==='waitDecline')return waitDecline(b);if(a==='portalApprove'||a==='portalReject')return decidePortal(b,a==='portalApprove'?'approve':'reject');if(a==='close')return close();if(a==='menu'){menu=!menu;render();return}if(a==='slotMenu')return slotMenu(b+':'+c);if(a==='slotAlert')return slotAlertForm(b+':'+c);if(a==='categoryConfig')return categoryConfigForm();if(a==='categoryCreate')return categoryCreateForm();if(a==='serviceForCategory')return serviceForm('',decodeURIComponent(b||''));if(a==='booking')return booking('',false,b?b+':'+c:'');if(a==='publicBooking')return booking(b,true);if(a==='publicWait')return waitForm('',true);if(a==='appointment')return appointment(b);if(a==='complete')return complete(b);if(['confirm','noshow','cancel'].includes(a)){try{state=StudioRules.changeStatus(state,b,{confirm:'Confirmado',noshow:'No show',cancel:'Cancelado'}[a]);save();close();render();notify('Status atualizado.')}catch(err){notify(err.message)}return}if(a==='paymentReminder')return paymentReminder(b);if(a==='copyPaymentDraft'){const field=document.getElementById('payment-draft');if(!field)return;field.select();if(navigator.clipboard)navigator.clipboard.writeText(field.value).then(()=>notify('Mensagem copiada.')).catch(()=>notify('Selecione e copie manualmente.'));return}if(a==='sendPaymentDraft'){const c=state.clients.find(x=>x.id===b),field=document.getElementById('payment-draft');if(c?.consent&&field&&/^\+55\d{10,11}$/.test(c.phone)&&StudioRules.overdueClientEntries(state,b,today).length)window.open('https://wa.me/'+c.phone.slice(1)+'?text='+encodeURIComponent(field.value),'_blank','noopener,noreferrer');return}if(a==='portalEditorForm')return portalEditorForm();if(a==='portalDetailsForm')return portalDetailsForm();if(a==='portalRulesForm')return portalEditorForm(true);if(a==='client')return clientForm(b);if(a==='clientProfile')return clientProfile(b);if(a==='service')return serviceForm(b);if(a==='stock')return stockForm(b);if(a==='stockDetail')return stockDetail(b);if(a==='purchase')return purchase(b);if(a==='kit')return kitForm(b);if(a==='ledger')return ledgerForm(b);if(a==='supplier')return supplierForm(b);if(a==='wait')return waitForm(b);if(a==='export')return exportCSV(b);if(['profile','agendaSettings','policy','taxParams'].includes(a))return settingsForm(a);if(['gallery','products','courses'].includes(a))return contentForm(a,b);if(a==='prev'||a==='next'||a==='today'){date=a==='today'?today:day(a==='next'?1:-1,date);render();return}if(a==='order'){state.shopping[b]='Pedido realizado';save();render();notify('Pedido marcado.');return}if(a==='trackStock'){try{state=StudioRules.activateTracking(state,b,{id,today});save();close();render();notify('Controle por embalagem ativado.');}catch(err){notify(err.message)}return}if(a==='discardPack')return discardPackageForm(b);if(a==='openStock'){let p=state.stock.find(x=>x.id===b);if(p?.trackPackages){try{state=StudioRules.openTrackedPackage(state,b,{id,today});save();close();render();notify('Embalagem aberta.');}catch(err){notify(err.message)}return}if(!p||p.sealed<=0){notify('Não há embalagens lacradas.');return}if(p.open>0){notify('Finalize o saldo aberto antes de abrir outra unidade.');return}p.sealed--;p.open=p.pack;state.movements.push({id:id(),date:today,product:p.id,type:'Abertura',qty:p.pack,note:'Abertura manual'});save();close();render();notify('Unidade aberta. Alertas recalculados.');return}if(a==='adjust'){let p=state.stock.find(x=>x.id===b);if(!p||p.trackPackages){notify('Movimente uma embalagem identificada para alterar o saldo.');return}return form('Ajustar saldo',field('open','Saldo atual ('+p.measure+')',p.open,'number','min="0" max="'+p.pack+'" step=".01" required')+area('note','Motivo do ajuste'),v=>{if(!v.note.trim())throw Error('Informe o motivo.');state.movements.push({id:id(),date:today,product:p.id,type:'Ajuste',qty:+v.open-p.open,note:v.note});p.open=+v.open;save();close();render();notify('Saldo ajustado.')})}if(a==='duration'){let x=client(b);return form('Duração personalizada',select('service','Serviço',activeRows('services').map(s=>[s.id,s.name]))+field('duration','Tempo em minutos',90,'number','min="5" required'),v=>{x.custom=x.custom||{};x.custom[v.service]=+v.duration;save();close();render();notify('Duração personalizada salva.')})}if(a==='clientPaymentPolicy')return clientPaymentPolicyForm(b);if(a==='forgive'){let x=client(b);return form('Perdoar faltas',area('note','Justificativa'),v=>{if(!v.note.trim())throw Error('Informe uma justificativa.');const policy=StudioRules.clientPaymentPolicy(x);Object.assign(x,StudioRules.setClientPaymentPolicy(x,policy.flag,policy.percent));x.noshow=0;x.notes=(x.notes||'')+' | Faltas perdoadas: '+v.note;save();close();render();notify('Contador zerado.')})}if(a==='offer'){let w=state.wait.find(x=>x.id===b);w.status='Notificada';save();render();notify('Oferta registrada localmente. Nenhum WhatsApp enviado.');return}if(a==='toggleRule'){let r=state.rules.find(x=>x.id===b);r.on=!r.on;save();render();return}if(a==='toggle'){
 if(b==='portalPix'&&!state.settings.portalPix){
   const cfg=state.settings;
   try{StudioPix.key(cfg.pix);StudioPix.merchant(cfg.pixName,25,'o nome do titular Pix');StudioPix.merchant(cfg.pixCity,15,'a cidade do recebedor');StudioPix.signalAmount(100,cfg.signal)}
   catch(err){notify(err.message+' Confira o Perfil e os parâmetros de sinal.');return}
   if(!window.confirm('Ao ativar, clientes autenticadas com atendimento ativo poderão receber a chave Pix, nome e cidade do recebedor para pagar o sinal. Confira a conta cadastrada. Ativar?'))return;
 }
 state.settings[b]=!state.settings[b];save();render();return}if(a==='rule'){let r=state.rules.find(x=>x.id===b);return form('Editar automação',field('when','Momento do disparo',r.when,'text','required',true)+area('text','Template da mensagem',r.text)+check('on','Ativa (configuração local)',r.on),v=>saveItem(state.rules,{...r,...v,on:!!v.on}))}if(a==='notice'){if(b&&archiveRows('notices').some(x=>x.id===b&&isArchived(x)))return notify('Restaure este cadastro antes de editar.');let n=state.notices.find(x=>x.id===b)||{id:id(),name:'',start:today,end:day(7),text:'',active:true};return form('Comunicado',field('name','Título',n.name,'text','required',true)+field('start','Início',n.start,'date','required')+field('end','Fim',n.end,'date','required')+area('text','Mensagem',n.text) +check('mandatory','Exigir confirmação de leitura',!!n.mandatory)+check('active','Ativo',n.active),v=>{if(v.end<v.start)throw Error('Data final anterior à inicial.');saveItem(state.notices,{...n,...v,active:!!v.active,mandatory:!!v.mandatory})})}if(a==='revision'){return form('Reajuste de preço',select('service','Serviço',activeRows('services').map(s=>[s.id,s.name]))+field('price','Novo preço (R$)',150,'number','min="0" step=".01" required')+field('date','Vigência',day(1),'date','required'),v=>{if(!state.services.some(s=>s.id===v.service)||!StudioRules.isDate(v.date)||v.date<today)throw Error('Informe um serviço e vigência atual ou futura.');if(state.revisions.some(r=>r.service===v.service&&r.date===v.date))throw Error('Já existe reajuste para esta data.');saveItem(state.revisions,{id:id(),...v,price:StudioRules.roundMoney(StudioRules.number(v.price,'Preço'))})})}if(a==='delete'&&b==='revisions')return cancelRevision(c);if(a==='archive')return archiveRecord(b,c);if(a==='restore')return archiveRecord(b,c,true);if(a==='archiveList')return archivedRecords(b);if(a==='inspire'){portalPhoto=b;return booking('',true)}if(a==='productClick'){let p=state.products.find(x=>x.id===b);if(p&&/^https?:\/\//i.test(p.url)){p.clicks=(p.clicks||0)+1;save();window.open(p.url,'_blank','noopener,noreferrer')}else notify('Link de compra não configurado.');return}if(a==='settingsPage')return go('settings');if(a==='alerts')return openNotifications(true);if(a==='noticeRead')return markNotifications(decodeURIComponent(b));if(a==='noticeReadAll')return markNotifications();if(a==='phoneManage')return phoneManage(b);if(a==='phoneEnable'||a==='phoneDisable')return phoneManage(b,a==='phoneEnable'?'enable':'disable');if(a==='reset'){return dialog('Restaurar demonstração','<p>Isso excluirá os registros de teste deste navegador e restaurará os exemplos iniciais.</p>',()=>{notify('Restauração de dados não disponível.')},'Restaurar')}}
function go(p){if(!state||StudioCloud.isBlocked()||financeLoading||launchBusy||masterBusy)return;recSelected='';recDraft=null;academyCurrent=null;academyLesson=null;salesCurrent=null;salesFilter='';page=p;tab='';filter='';menu=false;close();history.replaceState(null,'','#'+p);render();if(p==='portalRequests'||p==='agenda')refreshPortal(true);if(p==='automations'){loadAutomation().finally(()=>refreshCare())}if(p==='launch')refreshLaunch();window.scrollTo(0,0)}
// Pointer events cover mouse, pen and touch; the handle reserves the touch gesture.
let serviceDrag=null;
function clearServiceDrag(){
 const d=serviceDrag;if(!d)return;serviceDrag=null;
 if(d.frame)cancelAnimationFrame(d.frame);
 d.card.classList.remove('svc-dragging');d.target?.classList.remove('svc-drop-target');d.ghost?.remove();
 try{if(d.capture.hasPointerCapture(d.pointer))d.capture.releasePointerCapture(d.pointer)}catch{}
}
function updateServiceDrag(d){
 if(serviceDrag!==d||!d.active)return;
 if(!d.grid.isConnected||!d.card.isConnected){clearServiceDrag();return;}
 const rect=d.grid.getBoundingClientRect();
 let next=null;
 if(d.x>=rect.left-12&&d.x<=rect.right+12&&d.y>=rect.top-12&&d.y<=rect.bottom+12){
  const direct=document.elementFromPoint(d.x,d.y)?.closest('[data-service-order-id]');
  if(direct&&direct.parentElement===d.grid)next=direct;
  else{
   const cards=[...d.grid.querySelectorAll('[data-service-order-id]')];
   let best=Infinity;for(const card of cards){const r=card.getBoundingClientRect(),dist=Math.hypot(d.x-(r.left+r.right)/2,d.y-(r.top+r.bottom)/2);if(dist<best){best=dist;next=card}}
  }
 }
 if(next===d.card)next=null;
 if(d.target!==next){d.target?.classList.remove('svc-drop-target');d.target=next;next?.classList.add('svc-drop-target')}
 if(d.ghost){d.ghost.style.left=Math.max(8,Math.min(d.x+12,window.innerWidth-200))+'px';d.ghost.style.top=Math.max(8,Math.min(d.y-42,window.innerHeight-40))+'px'}
}
function serviceDragScroll(d){
 if(serviceDrag!==d||!d.active)return;
 const edge=80,delta=d.y<edge?-Math.ceil((edge-d.y)/5):d.y>window.innerHeight-edge?Math.ceil((d.y-window.innerHeight+edge)/5):0;
 if(delta){window.scrollBy(0,delta);updateServiceDrag(d)}
 d.frame=requestAnimationFrame(()=>serviceDragScroll(d));
}
document.addEventListener('pointerdown',ev=>{
 if(page!=='services'||tab!==''||filter||!state||masterBusy||StudioCloud.hasPending()||StudioCloud.isBlocked()||serviceDrag||ev.button!==0||ev.isPrimary===false)return;
 const handle=ev.target.closest?.('[data-service-reorder]'),card=ev.target.closest?.('[data-service-order-id]'),grid=card?.parentElement;
 if(!card||!grid?.hasAttribute('data-service-order-grid')||(!handle&&(ev.pointerType!=='mouse'||ev.target.closest('button,a,input,select,textarea'))))return;
 const capture=handle||card;
 serviceDrag={pointer:ev.pointerId,capture,card,grid,x:ev.clientX,y:ev.clientY,startX:ev.clientX,startY:ev.clientY,active:false,target:null};
 try{capture.setPointerCapture(ev.pointerId)}catch{}
});
document.addEventListener('pointermove',ev=>{
 const d=serviceDrag;if(!d||ev.pointerId!==d.pointer)return;
 d.x=ev.clientX;d.y=ev.clientY;
 if(!d.active&&Math.hypot(d.x-d.startX,d.y-d.startY)<6)return;
 if(!d.active){d.active=true;d.card.classList.add('svc-dragging');d.ghost=document.createElement('div');d.ghost.className='svc-drag-ghost';d.ghost.textContent=d.card.querySelector('h3')?.textContent||'Mover serviço';document.body.append(d.ghost);d.frame=requestAnimationFrame(()=>serviceDragScroll(d))}
 ev.preventDefault();updateServiceDrag(d);
},{passive:false});
document.addEventListener('pointerup',ev=>{
 const d=serviceDrag;if(!d||ev.pointerId!==d.pointer)return;
 if(d.active){d.x=ev.clientX;d.y=ev.clientY;updateServiceDrag(d)}
 const from=d.card.dataset.serviceOrderId,to=d.target?.dataset.serviceOrderId,active=d.active&&d.grid.isConnected;
 clearServiceDrag();if(active&&to){ev.preventDefault();void commitServiceOrder(from,to)}
});
document.addEventListener('pointercancel',ev=>{if(serviceDrag?.pointer===ev.pointerId)clearServiceDrag()});
document.addEventListener('lostpointercapture',ev=>{if(serviceDrag?.pointer===ev.pointerId)clearServiceDrag()});
document.addEventListener('keydown',ev=>{
 if(ev.key==='Escape'&&serviceDrag){clearServiceDrag();return;}
 const h=ev.target.closest?.('[data-service-reorder]');if(!h||!['ArrowUp','ArrowDown','ArrowLeft','ArrowRight','Home','End'].includes(ev.key))return;
 const card=h.closest('[data-service-order-id]'),cards=[...card.parentElement.querySelectorAll('[data-service-order-id]')],i=cards.indexOf(card);
 const next=ev.key==='Home'?0:ev.key==='End'?cards.length-1:i+(['ArrowUp','ArrowLeft'].includes(ev.key)?-1:1);
 ev.preventDefault();if(cards[next]&&next!==i)void commitServiceOrder(card.dataset.serviceOrderId,cards[next].dataset.serviceOrderId)
});
document.addEventListener('toggle',ev=>{const detail=ev.target;if(page!=='services'||filter||!detail.matches?.('details[data-service-category]')||!detail.isConnected)return;if(detail.open)serviceOpenCategories.add(detail.dataset.serviceCategory);else serviceOpenCategories.delete(detail.dataset.serviceCategory)},true);
document.addEventListener('click',ev=>{let b=ev.target.closest('button[data-act],button[data-page],button[data-tab],button[data-date],.overlay[data-act]');if(!b)return;ev.preventDefault();if(b.dataset.page)return go(b.dataset.page);if(b.dataset.tab!==undefined){if(financeLoading)return;tab=b.dataset.tab;filter='';render();if(page==='tax'&&tab==='taxReceipts')loadReceipts(0);if(page==='agenda'&&tab==='wait')refreshPortal();if(page==='finance'&&tab==='billing')refreshCustomerBalances();if(page==='finance'&&tab==='documents')refreshFinanceDocuments();if(page==='finance'&&tab==='daily')loadDailyReports().catch(()=>{});if(page==='finance'&&tab==='courseSales'){salesFilter='';salesCurrent=null;courseSalesLoad();}if(page==='courses'&&tab==='members')academyLoad(academyCurrent?.id||'');return}if(b.dataset.date){date=b.dataset.date;render();return}if(b.dataset.act)act(b.dataset.act)});document.addEventListener('submit',ev=>{if(ev.target.id==='authForm'){
 ev.preventDefault();const f=ev.target,v=values(f),submit=f.querySelector('button[type=submit]'),msg=document.getElementById('authMessage');submit.disabled=true;msg.textContent='Aguarde…';
 if(authMode==='register'){StudioCloud.register(v.email.trim().toLowerCase(),v.password).then(()=>{authMode='login';authPage('Confirme seu e-mail na mensagem do Supabase e entre com a senha criada. O administrador precisa estar autorizado.')}).catch(err=>{msg.textContent=err.message;submit.disabled=false});return}
 StudioCloud.login(v.email.trim().toLowerCase(),v.password).then(result=>{if(result.requiresMfa)mfaLoginPage(result.factors);else openAdministrativePayload(result.payload)}).catch(err=>{msg.textContent=err.message;submit.disabled=false});return
 }if(ev.target.id!=='modalForm'||!state||StudioCloud.isBlocked())return;ev.preventDefault();if(!handler||financeLoading||launchBusy||masterBusy)return;try{const frm=ev.target,result=handler(values(frm));if(result&&typeof result.then==='function'){const submit=frm.querySelector('button[type=submit]');if(submit)submit.disabled=true;result.catch(err=>{const error=frm.querySelector('#modalError');if(error&&frm.isConnected)error.textContent=err.message||'Não foi possível salvar.';else notify(err.message)}).finally(()=>{if(submit)submit.disabled=false})}}catch(err){let el=document.getElementById('modalError');if(el)el.textContent=err.message||'Não foi possível salvar.';else notify(err.message)}});document.addEventListener('input',ev=>{if(ev.target.id==='search'){let q=ev.target.value;filter=q;render();let el=document.getElementById('search');el?.focus();el?.setSelectionRange(q.length,q.length)}});document.addEventListener('change',ev=>{if(ev.target.id==='f_relationshipFilter'&&relationshipStates.some(x=>x[0]===ev.target.value)){relationshipFilter=ev.target.value;render()}if(ev.target.id==='f_relationshipKind'&&(ev.target.value==='all'||(relationshipRows||[]).some(x=>x.kind===ev.target.value))){relationshipKind=ev.target.value;render()}if(ev.target.id==='quoteProduct'){quoteProduct=ev.target.value;render()}if(ev.target.id==='supplierCategory'){supplierCategory=ev.target.value;render()}if(ev.target.id==='taxYear'){if(StudioFiscal.yearOK(ev.target.value)){taxYear=ev.target.value;taxScenario={};render();if(page==='tax'&&tab==='taxReceipts')loadReceipts(0)}else{ev.target.value=taxYear;notify('Selecione um ano válido.')}}if(ev.target.id==='period'){if(ev.target.value==='custom'){ev.target.value=period;ledgerPeriodForm()}else{period=ev.target.value;render()}}if(ev.target.id==='ledgerAnchor'){try{StudioFinancePeriod.bounds(period,ev.target.value);ledgerAnchor=ev.target.value;render()}catch{ev.target.value=ledgerAnchor;notify('Selecione uma data válida.')}}if(ev.target.id==='ledgerOrigin'){ledgerOrigin=ev.target.value;render()}if(ev.target.id==='ledgerType'){ledgerType=ev.target.value;render()}if(ev.target.id==='ledgerMethod'){ledgerMethod=ev.target.value;render()}if(ev.target.id==='projectionStart'&&StudioRules.validMonth(ev.target.value)){projectionStart=ev.target.value;projectionDetail=projectionStart;render()}if(ev.target.id==='projectionHorizon'){projectionHorizon=Number(ev.target.value);render()}if(ev.target.id==='cardFilter'){cardFilter=ev.target.value;render()}if(ev.target.id==='reportMonth'){if(financeLoading){ev.target.value=reportMonth;return}if(StudioRules.validMonth(ev.target.value)){reportMonth=ev.target.value;financeHistory=null;financeDocsData=null;financeAuditData=null;render();if(page==='finance'&&tab==='documents')refreshFinanceDocuments()}else{ev.target.value=reportMonth;notify('Selecione um mês válido.')}}});document.addEventListener('keydown',ev=>{if(ev.key==='Escape')close()});window.addEventListener('hashchange',()=>{if(!state)return;page=location.hash.slice(1)||'dashboard';tab='';render();if(page==='portalRequests'||page==='agenda')refreshPortal();if(page==='launch')refreshLaunch()});window.addEventListener('focus',()=>{if(state&&(page==='portalRequests'||page==='agenda'))refreshPortal()});window.addEventListener('beforeunload',ev=>{if(StudioCloud.hasPending()||StudioCloud.isBlocked()){ev.preventDefault();ev.returnValue=''}});let expiringSession=false;
function checkAdministrativeExpiry(){
 if(expiringSession||!state||!StudioCloud.isExpired?.())return;
 if(StudioCloud.hasPending()||StudioCloud.isBlocked()){
   if(!document.querySelector('.cloud-block'))blockedOverlay('Sessão de 30 dias encerrada. Preserve alterações não sincronizadas antes de sair.');
   return;
 }
 if(StudioCloud.isRememberedLocked?.()){StudioCloud.dropLocalSession();resetAdministrativeSession('Painel bloqueado em outra aba. Entre com sua senha.');return;}
 expiringSession=true;StudioCloud.logout().then(()=>resetAdministrativeSession('Sessão encerrada. Entre novamente com o autenticador.')).finally(()=>{expiringSession=false});
}
async function startAdministrative(){
 if(!StudioCloud.hasRemembered?.()){authPage();return}
 document.getElementById('app').innerHTML='<div class="auth-wrap"><p>Verificando sessão lembrada…</p></div>';
 try{const payload=await StudioCloud.resume();if(payload)openAdministrativePayload(payload);else authPage()}
 catch(err){authPage(err.message)}
}
window.addEventListener('focus',checkAdministrativeExpiry);
window.addEventListener('storage',checkAdministrativeExpiry);
if(typeof setInterval==='function')setInterval(checkAdministrativeExpiry,30000);
if(typeof setInterval==='function'){
 setInterval(refreshAttendanceClock,15000);
 setInterval(()=>{if(state&&page==='agenda'&&!tab&&date===attendanceToday()&&!document.hidden&&modalEl.classList.contains('hidden')&&!masterBusy&&!portalLoading&&!StudioCloud.hasPending()&&!StudioCloud.isBlocked())refreshPortal(true)},90000);
}
startAdministrative();


