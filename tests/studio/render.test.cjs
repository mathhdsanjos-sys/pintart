"use strict";
const {test}=require("node:test");
const assert=require("node:assert/strict");
const fs=require("node:fs"),vm=require("node:vm"),path=require("node:path");
const load=name=>fs.readFileSync(path.join(__dirname,"../../client/public/studio",name),"utf8");
function sandbox(){
  const nodes=new Map(),node=()=>({innerHTML:"",textContent:"",classList:{add(){},remove(){}},querySelector(){return null},querySelectorAll(){return []},addEventListener(){}});
  const ctx={document:{getElementById(k){if(!nodes.has(k))nodes.set(k,node());return nodes.get(k)},addEventListener(){},querySelector(){return null}},location:{hash:"",pathname:"/studio/index.html",href:"https://example.invalid/studio/index.html",search:""},history:{replaceState(){}},StudioCloud:{configured:true,subscribe(){},isBlocked:()=>false,hasSession:()=>true,hasPending:()=>false},Date,Intl,Math,JSON,Set,Map,URL,TextEncoder,Uint8Array,structuredClone,console};
  ctx.window=ctx;ctx.addEventListener=()=>{};vm.createContext(ctx);
  vm.runInContext(load("rules.js"),ctx);vm.runInContext(load("finance-planning.js"),ctx);vm.runInContext(load("fiscal.js"),ctx);vm.runInContext(load("directory.js"),ctx);vm.runInContext(load("phone.js"),ctx);vm.runInContext(load("recurring.js"),ctx);vm.runInContext(load("care.js"),ctx);vm.runInContext(load("accounting.js"),ctx);vm.runInContext(load("finance-period.js"),ctx);vm.runInContext(load("attendance-report.js"),ctx);vm.runInContext(load("app.js"),ctx);
  vm.runInContext("state=hydrate({});",ctx);
  return {ctx,nodes,run:code=>vm.runInContext(code,ctx)};
}
test("cada tela administrativa abre com estado inicial sem depender de dados fictícios",()=>{
  const {run}=sandbox();
  for(const view of ["dashboard","agenda","clients","services","finance","inventory","costControl","suppliers","tax","gallery","store","courses","automations","notices","settings","profile","portalEditor"]) {
    const html=run(view+"()");
    assert.equal(typeof html,"string");assert.ok(html.includes("<"),view);assert.ok(!html.includes("NaN"),view);
  }
});
test("planejamento tributário sem limite não quebra o HTML",()=>{
  const {run}=sandbox();
  const html=run("tax()");
  assert.ok(html.includes("Limite ainda não configurado"));assert.ok(html.includes("width:0%"));assert.ok(!html.includes("NaN"));
  assert.ok(run("state.settings.limit=1000;tax()").includes("Limite ainda não configurado"));
  assert.match(run("taxYear='2026';state.fiscalYears=[{id:taxYear,regime:'MEI',startMonth:1,limit:null}];tax()"),/81.000/);
});
test("capacidade de agenda acompanha horários configurados",()=>{
  const {run}=sandbox();
  assert.match(run("state.settings.start='10:00';state.settings.end='15:00';state.settings.days='Domingo, Segunda, Terça, Quarta, Quinta, Sexta, Sábado';dashboard()"),/ocupadas de 5h/);
});
test("homologação com cadastros fechados não exibe primeiro acesso",()=>{
  const {run,nodes}=sandbox();run("authPage()");
  assert.ok(!nodes.get("app").innerHTML.includes("Primeiro acesso"));
});

test("configurações oferece exportação protegida e verificação sem restauração automática",()=>{
 const {run}=sandbox(),html=run("settings()");
 assert.match(html,/Gerar backup protegido/);
 assert.match(html,/Verificar arquivo/);
 assert.match(html,/Conferir com o banco/);
 assert.match(html,/auditorias/);
 assert.match(html,/restauração ainda é administrativa/);
});
test("configurações exibe a opção gratuita de autenticação em dois fatores",()=>{
 const {run}=sandbox(),html=run("settings()");
 assert.match(html,/Segurança da conta/);
 assert.match(html,/Gerenciar autenticação em dois fatores/);
 assert.match(html,/banco exige o segundo fator/);
});

test("painel de pedidos apresenta dados escapados e ações de aprovação/recusa",()=>{
 const {run}=sandbox();
 const html=run("portalRows=[{id:'test-1',client:'<script>x</script>',service:'Manicure',date:'2099-01-01',time:'09:00',duration:60,price:50,requires_review:true}];portalRequests()");
 assert.match(html,/&lt;script&gt;/);assert.match(html,/portalApprove:test-1/);assert.match(html,/portalReject:test-1/);assert.match(html,/Rever política/);
 assert.match(run("portal()"),/cliente\.html/);
});

test("fila de WhatsApp exige consentimento, histórico e aviso ativo",()=>{
 const {run}=sandbox();
 const html=run(`relationshipRows=[{id:'a',label:'Cliente A',title:'Atendimento',message:'<script>x</script>',kind:'confirmation',active:true,whatsapp_allowed:true},{id:'b',label:'Cliente B',title:'Atendimento',kind:'confirmation',active:true,whatsapp_allowed:false},{id:'c',label:'Cliente C',title:'Atendimento',kind:'confirmation',active:true,whatsapp_allowed:true,manual_sent_at:'now'},{id:'d',label:'Cliente D',title:'Atendimento',kind:'confirmation',active:false,whatsapp_allowed:true}];relationshipPanel()`);
 assert.match(html,/relationshipPreview:a/);assert.match(html,/&lt;script&gt;/);assert.doesNotMatch(html,/relationshipPreview:[bcd]/);assert.match(html,/Envio manual registrado/);assert.match(html,/Sem consentimento/);
});
test("resumo diário preserva separação entre serviços, caixa e pagamentos",()=>{
 const {run}=sandbox(),html=run(`dailyReportData={time:'18:30',mode:'after_last_appointment',enabled:true,email_enabled:true,email_recipient:'studio-teste@example.invalid',today_pending:2,today_completed:1,rows:[{id:'daily-one',report_date:'2026-12-21',generated_at:'2026-12-21T21:30:00Z',automatic:true,source_version:13,summary:{received:100,paid:30,balance:70,completed:1,gross:90,discount:10,net_services:80,course_received:20,methods:[{method:'Pix',received:60,paid:30},{method:'Dinheiro',received:40,paid:0}]}}]};dailyReportPanel()`);
 assert.doesNotMatch(html,/Ativa · 18:30/);assert.match(html,/último atendimento/);assert.match(html,/Aguardando 2 atendimento/);assert.match(html,/Envio do resumo por e-mail<\/span><strong>Ativo/);assert.match(html,/Pix/);assert.match(html,/Dinheiro/);assert.match(html,/dailyDetail:daily-one/);assert.match(html,/já incluídos no caixa/);assert.doesNotMatch(html,/NaN/);
});
test("e-mail só oferece ativação comercial após teste aceito",()=>{
 const {run}=sandbox();
 assert.doesNotMatch(run(`emailStatus={configured:true,enabled:false,tests:[],events:[],attempted_today:0,daily_cap:240};emailAutomationPanel()`),/data-act="emailEnable"/);
 assert.match(run(`emailStatus.test_accepted_recently=true;emailAutomationPanel()`),/data-act="emailEnable"/);
 assert.match(run(`emailStatus.enabled=true;emailAutomationPanel()`),/data-act="emailPause"/);
});

test("alertas exibem dados escapados e distinguem o tratamento de envio",()=>{
 const {run}=sandbox(),html=run("automationRows=[{id:'a',kind:'stock',label:'<script>x</script>',details:{reason:'Saldo baixo',visits:2}}];automationPanel()");
 assert.match(html,/&lt;script&gt;/);assert.match(html,/autoDone:a/);assert.match(html,/autoDismiss:a/);
 assert.match(html,/não significa envio ou pagamento/);
});
test("painel Pix informa sinal confirmado e ação de estorno",()=>{
 const {run}=sandbox(),html=run("state.ledger=[{id:'l',pixAdvanceFor:'a',amount:25}];pixAppointmentPanel({id:'a',price:50,status:'Confirmado'})");
 assert.match(html,/Sinal recebido/);assert.match(html,/Saldo a receber/);assert.match(html,/pixRefund:a/);
 assert.doesNotMatch(html,/pixReceive:a/);assert.match(html,/Confira o extrato/);
});

test("admin distingue nova reserva, reagendamento e cancelamento com sinal",()=>{
 const {run}=sandbox(),html=run(`portalRows=[{id:'x',appointment_id:'app1',kind:'reschedule',client:'<Jo>',service:'Unhas',old_date:'2099-01-01',old_time:'09:00',date:'2099-01-02',time:'10:00',duration:60,price:50,signal_received:10},{id:'y',appointment_id:'app2',kind:'cancel',client:'Nome',service:'Unhas',date:'2099-01-01',time:'09:00',duration:60,price:50,signal_received:12}];portalRequests()`);
 assert.match(html,/Reagendamento/);assert.match(html,/Anterior:/);assert.match(html,/&lt;Jo&gt;/);assert.match(html,/Cancelamento/);assert.match(html,/estorno integral/);assert.match(html,/appointment:app2/);
});
test("Pix do portal desativado por padrão e sinal obrigatório visível no atendimento",()=>{
 const {run}=sandbox();
 assert.equal(run("state.settings.portalPix"),false);
 assert.match(run("settingsFields()"),/Pix do sinal no portal/);
 const html=run("pixAppointmentPanel({id:'a',price:100,status:'Pendente',portalSignalRequired:25})");
 assert.match(html,/Sinal obrigatório/);assert.match(html,/Aguardando sinal conferido/);
});

test("admin exibe resgate separado de reservas e fila de espera separada de mensagens",()=>{
 const {run}=sandbox(),html=run(`portalRows=[{kind:'cashback',id:'r',client:'Teste',service:'Unhas',date:'2099-01-01',time:'10:00',price:50,duration:60,amount:10}];portalWaitRows=[{id:'w',client:'<Cliente>',service:'Unhas',date:'2099-01-01',period:'morning',status:'Ofertada',offer_time:'10:00',expires_at:'2099-01-01T12:00:00Z'}];portalRequests()`);
 assert.match(html,/Desconto solicitado/);assert.match(html,/Lista de espera do portal/);assert.match(html,/&lt;Cliente&gt;/);assert.match(html,/waitRefresh/);
 assert.match(html,/o valor e a agenda são revalidados conforme a regra do serviço/);assert.match(html,/waitOffer:w/);
});
test("configurações mantêm novos módulos desligados e atendimento desconta cashback",()=>{
 const {run}=sandbox();
 assert.equal(run("state.settings.portalWait"),false);assert.equal(run("state.settings.portalCashback"),false);
 assert.match(run("settingsFields()"),/Lista de espera no portal/);
 assert.match(run("settingsFields()"),/Resgate de cashback no portal/);
 const html=run("pixAppointmentPanel({id:'a',price:50,cashbackDiscount:50,status:'Confirmado'})");
 assert.match(html,/Desconto de cashback/);assert.doesNotMatch(html,/pixReceive:a|pixCode:a/);
});

test("relatório mensal separa caixa e margem estimada, filtra o mês e escapa nomes",()=>{
 const {run}=sandbox();
 const html=run(`tab='monthly';reportMonth='2026-12';
 state.settings.studio='<Studio>';
 state.clients=[{id:'c',name:'<Cliente particular>'}];state.services=[{id:'s',name:'<Serviço>'}];
 state.appointments=[{id:'a',status:'Concluído',service:'s',client:'c',completedAt:'2026-12-01',price:100,cashbackDiscount:20,cost:30}];
 state.ledger=[{id:'l',date:'2026-12-01',type:'Entrada',status:'Pago',amount:80,cat:'Serviço'}];finance()`);
 assert.match(html,/Relatório mensal/);assert.match(html,/reportCSV/);assert.match(html,/reportPrint/);assert.match(html,/value="2026-12"/);
 assert.match(html,/Receita líquida de serviços/);assert.match(html,/&lt;Studio&gt;/);assert.match(html,/&lt;Serviço&gt;/);
 assert.doesNotMatch(html,/<Serviço>|Cliente particular|NaN/);
 const margin=run("tab='margin';finance()");
 assert.match(margin,/&lt;Cliente particular&gt;/);assert.match(margin,/62%|63%/);assert.doesNotMatch(margin,/NaN/);
 assert.match(run("reportMonth='2026-11';finance()"),/Nenhum registro encontrado/);
});

test("inventário profissional mostra unidade, lote, vencimento e histórico protegido",()=>{
 const {run}=sandbox();
 const html=run(`state.stock=[{id:'p',name:'Gel <teste>',pack:10,cost:20,sealed:1,open:0,usage:1,min:1,measure:'g',trackPackages:true}];
 state.stockPackages=[{id:'pack-1',product:'p',lot:'<A>',acquiredOn:'2025-01-01',expiry:'2025-02-01',remaining:10,cost:20,pack:10,status:'sealed'}];
 tab='packages';inventory()`);
 assert.match(html,/Embalagens e lotes/);assert.match(html,/Vencida/);assert.match(html,/Gel &lt;teste&gt;/);assert.match(html,/&lt;A&gt;/);assert.match(html,/discardPack:pack-1/);
 assert.equal(run("stockVisits(state.stock[0])"),0);
 assert.match(run("tab='shopping';inventory()"),/Gel &lt;teste&gt;/);
});
test("tipografia local está incluída no painel e portal, sem relaxar política de fontes",()=>{
 for(const page of ["index.html","cliente.html"]){
   const html=load(page);assert.match(html,/href="\.\/fonts\.css"/);assert.match(html,/font-src 'self'/);
 }
 const fonts=load("fonts.css");
 for(const name of ["Playfair Display","Ballet","Lato"])assert.ok(fonts.includes(name));
 for(const asset of fonts.matchAll(/url\("\.\/(fonts\/[^"]+)"\)/g)){
   const file=fs.readFileSync(path.join(__dirname,"../../client/public/studio",asset[1]));assert.ok(file.length>10000);assert.equal(file.readUInt32BE(0),0x00010000);
 }
});

test("agenda inteligente mostra ocupação, retenção e preferência opt-in",()=>{
 const {run}=sandbox();
 assert.equal(run("state.settings.portalPriority"),false);
 assert.equal(run("state.settings.priorityReleaseDays"),2);
 assert.match(run("settingsFields('agenda')"),/Preferência no portal/);
 const html=run("tab='occupancy';agenda()");
 assert.match(html,/Ocupação da semana/);assert.match(html,/Retenção de clientes/);
 assert.match(html,/Semana anterior/);assert.doesNotMatch(html,/NaN/);
});
test("painel agrupa fila do portal pela classificação do servidor",()=>{
 const {run}=sandbox();
 const html=run("portalWaitRows=[{client:'<Nova>',segment:'new',date:'2099-01-01',service:'Gel',period:'any',status:'Aguardando'},{client:'Recorrente',segment:'recurring',date:'2099-01-01',service:'Gel',period:'any',status:'Aguardando'}];portalWaitPanel()");
 assert.match(html,/Clientes recorrentes \(1\)/);assert.match(html,/Novas clientes \(1\)/);
 assert.match(html,/&lt;Nova&gt;/);assert.doesNotMatch(html,/Sem classificação/);
 assert.ok(html.indexOf("Recorrente")<html.indexOf("&lt;Nova&gt;"));
});

test("controle financeiro mostra fechamento apenas após consultar o banco e escapa histórico",()=>{
 const {run}=sandbox();
 const open=run("tab='close';reportMonth='2000-01';finance()");
 assert.match(open,/Consultar fechamento/);assert.doesNotMatch(open,/data-act="financeClose"/);
 const closed=run("financeHistory={month:reportMonth,events:[{id:'1',action:'close',reason:'<motivo>',at:'2026-12-01T12:00:00Z',version:2,snapshot:{received:100,paid:50}}]};finance()");
 assert.match(closed,/Reabrir mês/);assert.match(closed,/&lt;motivo&gt;/);assert.match(closed,/Fechado/);
});
test("relatório inclui centro de custo, taxas, ajustes e exportação Excel",()=>{
 const {run}=sandbox(),html=run("tab='monthly';finance()");
 assert.match(html,/Centros de custo/);assert.match(html,/Taxas vinculadas/);assert.match(html,/reportXLSX/);
});

test("fiscal: áreas privadas renderizam sem dados fictícios e escapam referências",()=>{
 const {run}=sandbox();
 for(const t of ["taxCalendar","taxSimulation","taxInvoices"]){
  const html=run("tab="+JSON.stringify(t)+";tax()");
  assert.doesNotMatch(html,/NaN|undefined/);
 }
 const html=run(`taxYear=today.slice(0,4);state.clients=[{id:"c",name:"<script>cliente</script>"}];state.services=[{id:"s",name:"Manicure"}];state.appointments=[{id:"appt",status:"Concluído",completedAt:today,client:"c",service:"s",price:100,cashbackDiscount:5}];state.fiscalInvoices=[{id:"appt",status:"Emitida externamente",reference:"<b>001</b>"}];tab="taxInvoices";tax()`);
 assert.match(html,/&lt;script&gt;cliente/);assert.match(html,/&lt;b&gt;001/);assert.match(html,/95,00/);
 assert.match(html,/taxInvoice:appt/);assert.match(html,/taxInvoicePrepare:appt/);assert.match(html,/www.nfse.gov.br\/EmissorNacional/);assert.match(html,/gov.br\/nfse/);
});

test("diretório profissional mostra contatos escapados, cotação e comparação",()=>{
 const {run}=sandbox();
 const html=run(`state.suppliers=[{id:"s",name:"<b>Fornecedor</b>",cat:"Materiais",phone:"+5547999999999",active:true}];state.stock=[{id:"p",name:"Gel",pack:10,measure:"g",supplier:"s",cost:10,sealed:1,open:0,usage:1,min:1}];state.supplierQuotes=[{id:"q",supplier:"s",product:"p",date:today,validUntil:"",qty:2,price:10,freight:4,packSize:10,measure:"g"}];suppliers()`);
 assert.match(html,/&lt;b&gt;Fornecedor/);assert.match(html,/wa\.me\/5547999999999/);
 const comp=run('tab="compare";suppliers()');assert.match(comp,/12,00/);assert.match(comp,/preferSupplier:q/);
 const quotes=run('tab="quotes";suppliers()');assert.match(quotes,/24,00/);assert.match(quotes,/supplierQuote:q/);
 assert.doesNotMatch(run('tab="purchaseHistory";suppliers()'),/NaN/);
});

test("preparação exibe estado real sem inventar contas liberadas",()=>{const {run}=sandbox();assert.match(run("launch()"),/Nenhum cadastro com telefone e nascimento completos/);assert.match(run("launch()"),/Atualize as verificações/);assert.match(run("state.clients=[{id:'c',name:'<script>x</script>',email:'c@example.invalid'}];launchInfo={integrity:true,clients:[{id:'c',status:'Conta confirmada',can_bind:true,can_revoke:false,revision:0}]};launch()"),/&lt;script&gt;.*launchBind:c/);});

test("Relacionamento agrupa todas as páginas de edição do site e apresenta a marca oficial",()=>{
 const {run}=sandbox();const nav=run("JSON.stringify(navs.find(x=>x[0]==='RELACIONAMENTO'))");
 for(const item of ["portalEditor","gallery","courses","notices","store"])assert.ok(nav.includes(item));
 assert.ok(!nav.includes("automations"));assert.match(run("portalEditor()"),/logo-pintart\.webp/);
});
test("dias, horários e porcentagens são seleções que preservam configurações existentes",()=>{
 const {run,nodes}=sandbox();
 assert.equal(run("selectedWeekdays('Segunda,quarta e quinta').join(', ')"),"Segunda, Quarta, Quinta");
 const markup=run("weekdayFields('Segunda, quarta e quinta')");
 assert.equal((markup.match(/type="checkbox"/g)||[]).length,7);assert.equal((markup.match(/checked/g)||[]).length,3);
 assert.match(run("timeChoices('start','Início','09:07')"),/value="09:07" selected/);
 assert.match(run("numericChoices('priority','Meta',[0,50,100],73,'%')"),/value="73" selected/);
 run("settingsForm('agendaSettings')");const html=nodes.get("modal").innerHTML;
 assert.match(html,/data-workday="1"/);assert.match(html,/data-workday="0"/);assert.match(html,/data-hour-start/);assert.match(html,/data-hour-end/);assert.match(html,/<select name="priority"/);assert.match(html,/<select name="waitMinutes"/);
});
test("Fiscal oferece aba de recibos",()=>{
 const {run}=sandbox();assert.match(run("tax()"),/data-tab="taxReceipts"[^>]*>Recibos/);
 assert.match(run("tab='taxReceipts';tax()"),/Novo recibo/);
});
test("agenda administrativa tem ferramenta de recorrência e estado vazio consistente",()=>{
 const {run}=sandbox(),html=run("tab='recurring';agenda()");
 assert.match(html,/Agendamento recorrente/);assert.match(html,/Nova recorrência/);assert.match(html,/exclusivo da profissional/);
});

test("vitrine e inspirações permitem categorias persistentes sem duplicar por acentos",()=>{
 const {run}=sandbox();
 assert.match(run("store()"),/mediaCats:products/);assert.match(run("gallery()"),/mediaCats:gallery/);
 assert.equal(run("addMediaCategory(state,'products','   Nail  Art  ');mediaCategories('products').at(-1)"),"Nail Art");
 assert.throws(()=>run("addMediaCategory(state,'products','náil art')"),/já existe/);
 assert.equal(run("mediaCategories('gallery').includes('Nail Art')"),false);
 assert.equal(run("addMediaCategory(state,'gallery','Casamentos');mediaCategories('gallery').at(-1)"),"Casamentos");
 assert.ok(run("JSON.stringify(state.mediaCategories)").includes("Casamentos"));
});
test("menu mantém scrollTop quando o painel é renderizado novamente",()=>{
 const {run,ctx}=sandbox();let count=0;
 const oldNode={scrollTop:345},newNode={scrollTop:0};
 ctx.document.querySelector=(selector)=>selector===".navwrap"?count++===0?oldNode:newNode:null;
 run("page='store';render()");assert.equal(newNode.scrollTop,345);
});
test("envio de recibo compartilha arquivo PDF sem iniciar download",async()=>{
 const {run,ctx,nodes}=sandbox();ctx.TextEncoder=TextEncoder;vm.runInContext(load("receipt.js"),ctx);
 const file={name:"recibo-PT-000001.pdf",type:"application/pdf"};let shared=null;
 ctx.navigator={canShare:x=>x.files[0]===file,share:async x=>{shared=x}};
 ctx.testFile=file;
 run("receiptCurrent={receipt:{receipt_no:1},contact:{phone:'+5547999990000',consent:true}};receiptPrepared=testFile;");
 await run("receiptSharePdf()");
 assert.equal(shared.files[0],file);assert.match(shared.title,/Recibo PT-000001/);
 ctx.navigator.canShare=()=>false;shared=null;
 await run("receiptSharePdf()");
 assert.equal(shared,null);assert.match(nodes.get("modalError").textContent,/link protegido/);
});

test("perfil administrativo exibe a chave Pix cadastrada e os dias de funcionamento, sem expor a chave na prévia pública",()=>{
 const {run}=sandbox();
 const html=run("state.settings.pix='teste@example.invalid';state.settings.days='Segunda, Quinta';profile()");
 assert.match(html,/teste@example\.invalid/);
 assert.match(html,/Horários por dia/);assert.match(html,/Segunda: 09:00 – 18:00/);assert.match(html,/Terça: Fechado/);
 assert.match(html,/data-act="businessHours"/);
 assert.doesNotMatch(run("portal()"),/teste@example\.invalid/);
 assert.match(run("state.settings.pix='';profile()"),/Não configurada/);
 assert.match(run("state.settings.pix='<script>';profile()"),/&lt;script&gt;/);
});
test("perfil e edição rápida de horário compartilham campos de configuração da agenda",()=>{
 const {run,nodes}=sandbox();
 for(const type of ["profile","businessHours","agendaSettings"]){
   run("settingsForm("+JSON.stringify(type)+")");
   const html=nodes.get("modal").innerHTML;
   assert.match(html,/cada dia/);assert.match(html,/data-workday="1"/);assert.match(html,/data-workday="0"/);assert.match(html,/data-hour-start/);assert.match(html,/data-hour-end/);
 }
 assert.doesNotMatch(nodes.get("modal").innerHTML,/name="pix"/);
 run("settingsForm('businessHours')");
 assert.doesNotMatch(nodes.get("modal").innerHTML,/name="pix"/);
});
test("horários independentes validam intervalos, permitem fechar todos os dias e preservam registros",async()=>{
 const {run,nodes}=sandbox();
 run("state.settings.pix='teste@example.invalid';state.appointments=[{id:'preservar'}];settingsForm('businessHours');masterCommit=async draft=>{state=draft;}");
 const setRows=(rows)=>{
   const days=Array.from({length:7},(_,i)=>{
     const cfg=rows[i]||{enabled:false,periods:[{start:'09:00',end:'18:00'}]};
     return {dataset:{originalPeriods:JSON.stringify([{start:'09:00',end:'18:00'}])},
       querySelector(sel){assert.equal(sel,'[data-hours-enabled]');return {checked:cfg.enabled}},
       querySelectorAll(sel){assert.equal(sel,'[data-work-period]');return cfg.periods.map(p=>({querySelector(s){return {value:s==='[data-hour-start]'?p.start:p.end}}}))}};
   });
   nodes.get('modalForm').querySelector=sel=>days[Number(sel.match(/data-workday="(\d)"/)[1])];
 };
 setRows({1:{enabled:true,periods:[{start:'18:00',end:'09:00'}]}});
 await assert.rejects(run("handler({})"),/encerramento|Horário inválido/i);
 setRows({1:{enabled:true,periods:[{start:'99:00',end:'18:00'}]}});
 await assert.rejects(run("handler({})"),/Horário inválido/i);
 setRows({1:{enabled:true,periods:[{start:'10:00',end:'15:00'},{start:'14:30',end:'19:00'}]}});
 await assert.rejects(run("handler({})"),/sobrepõem/i);
 assert.equal(run("state.appointments[0].id"),"preservar");
 setRows({1:{enabled:true,periods:[{start:'10:00',end:'12:00'},{start:'13:30',end:'19:00'}]},5:{enabled:true,periods:[{start:'13:00',end:'17:00'}]}});
 await run("handler({})");
 assert.equal(run("state.settings.start"),"10:00");assert.equal(run("state.settings.end"),"19:00");assert.equal(run("state.settings.days"),"Segunda, Sexta");
 assert.equal(run("state.settings.pix"),"teste@example.invalid");assert.equal(run("state.appointments[0].id"),"preservar");
 assert.deepEqual(JSON.parse(run("JSON.stringify(state.settings.weeklyHours[1].periods)")),[{start:'10:00',end:'12:00'},{start:'13:30',end:'19:00'}]);
 assert.equal(run("state.settings.weeklyHours[5].start"),"13:00");assert.equal(run("state.settings.weeklyHours[5].end"),"17:00");assert.equal(run("'weekday1' in state.settings"),false);
 setRows({});await run("handler({})");assert.equal(run("state.settings.days"),"");assert.equal(run("Object.values(state.settings.weeklyHours).some(x=>x.enabled)"),false);
});
test("financeiro oferece gastos de relacionamento e contas fixas; agenda exibe bloqueio privado",()=>{
 const {run}=sandbox();
 assert.match(run("finance()"),/Gasto com clientes/);assert.match(run("tab='fixed';finance()"),/Nova despesa fixa/);
 const html=run("tab='';date='2026-12-21';state.settings.agendaBlocks=[{id:'b',date,start:'10:00',end:'11:00',title:'<Pessoal>',notes:'privado'}];agenda()");
 assert.match(html,/Bloquear horário/);assert.match(html,/&lt;Pessoal&gt;/);assert.match(html,/Horário bloqueado/);assert.doesNotMatch(html,/data-act="booking:10:30"/);
 assert.match(run("tab='blocks';agenda()"),/Remover/);
});
test("admin mostra exceções, termos versionados e métricas sem fabricar resultados",()=>{
 const {run}=sandbox();
 const hours=run("state.settings.agendaExceptions=[{date:'2027-01-04',enabled:false,start:'09:00',end:'18:00'}];agendaExceptionsPage()");
 assert.match(hours,/04\/01\/2027/);
 assert.match(run("state.settings.portalTermTopics=['<script>'];portalEditor()"),/&lt;script&gt;/);
 assert.match(run("productMetricsMarkup()"),/Consulte um período/);
});

test("ficha técnica mostra dez dedos e histórico privado, sem publicar imagens",()=>{
 const {run,nodes}=sandbox();run("state.clients=[{id:'c',name:'Cliente',noshow:0}];state.services=[{id:'s',name:'Procedimento'}];state.appointments=[{id:'a',client:'c',service:'s',date:'2026-12-01',time:'10:00',status:'Confirmado',price:100}];state.exam=[{id:'e',appointment:'a',notes:'<script>privado</script>',nails:'Mapa antigo'}];careExam('a')");
 const html=nodes.get("modal").innerHTML;assert.match(html,/Mão esquerda/);assert.match(html,/Mão direita/);assert.equal((html.match(/name="[LR][1-5]_status"/g)||[]).length,10);assert.match(html,/Mapa antigo/);assert.match(html,/&lt;script&gt;privado&lt;\/script&gt;/);assert.match(html,/autorização da cliente/);
});
test("fila não simula envio nem abre link de cliente sem ação",()=>{
 const {run}=sandbox();const html=run("careRows=[{id:'x',label:'<script>',kind:'retention',status:'ready',record_status:'open',outcomes:[]}];carePanel()");
 assert.match(html,/Preparar mensagem/);assert.match(html,/WhatsApp fica manual/);assert.match(html,/&lt;script&gt;/);assert.doesNotMatch(html,/wa\.me/);
 const history=run("careRowsMarkup([{id:'x',label:'Cliente',kind:'post_application',status:'done',manual_sent:true,record_status:'done',outcomes:[{outcome:'needs_return',note:'observação'}]}])");assert.match(history,/Envio manual confirmado/);assert.match(history,/Precisa de retorno/);
});

test("área de membros mantém vitrine independente e dados escapados",()=>{
 const {run}=sandbox();
 assert.match(run("courses()"),/Catálogo e divulgação/);
 const html=run(`tab='members';academyRows=[{id:'c',title:'<Privado>',hours:5,students:1,active:false}];courses()`);
 assert.match(html,/&lt;Privado&gt;/);assert.match(html,/academyOpen:c/);
 const detail=run(`academyCurrent={id:'c',title:'Curso',description:'<restrito>',active:true,hours:5,threshold:100,modules:[{id:'m',position:1,title:'Módulo',active:true,lessons:[{id:'l',position:1,title:'<Aula>',required:true,active:true}]}],enrollments:[{id:'e',name:'<Aluna>',client_id:'x',progress:{percent:50},active:true,certificate:false}]};courses()`);
 assert.match(detail,/&lt;Aula&gt;/);assert.match(detail,/&lt;Aluna&gt;/);assert.match(detail,/academyEnrollToggle:e/);assert.match(detail,/academyLessonOpen:l/);
});

test("financeiro de cursos mostra recebimento, saldo, recibo e bloqueia edição genérica",()=>{
 const {run}=sandbox();
 const html=run(`tab='courseSales';salesRows=[{id:'s',course_id:'c',course_name:'<Curso>',client_name:'<Aluna>',sale_date:today,total:90,paid:40,remaining:50,fees:2,status:'Parcial'}];finance()`);
 assert.match(html,/Vendas de cursos/);assert.match(html,/&lt;Curso&gt;/);assert.match(html,/&lt;Aluna&gt;/);assert.match(html,/courseSaleOpen:s/);
 const detail=run(`salesCurrent={id:'s',course_name:'Curso',client_name:'Aluna',sale_date:today,total:90,gross:100,discount:10,paid:40,remaining:50,fees:2,status:'Parcial',release_on_paid:true,installments:[{id:'i',installment_no:1,due_date:today,paid:40,remaining:50,amount:90,payments:[{id:'p',payment_date:today,amount:40,method:'Pix',fee:2}]}]};courseSalesPage()`);
 assert.match(detail,/courseSalePay:i/);assert.match(detail,/courseSaleReceipt:p/);
 assert.match(run("financeLedgerActions({id:'p',courseSaleId:'s',type:'Entrada',amount:40,status:'Pago'})"),/courseSaleFromLedger:s/);
 assert.doesNotMatch(run("financeLedgerActions({id:'p',courseSaleId:'s',type:'Entrada',amount:40,status:'Pago'})"),/financeFee|financeRefund|ledger:p/);
});
test("filtro de origem e forma inclui recebimento misto da venda e exclui serviço",()=>{
 const {run}=sandbox();
 const result=run(`state.ledger=[{id:'course',date:today,courseSaleId:'s',type:'Entrada',amount:30,status:'Pago',method:'Misto',payments:[{method:'Pix',amount:20},{method:'Dinheiro',amount:10}]},{id:'service',date:today,appointmentId:'a',type:'Entrada',amount:50,status:'Pago',method:'Pix'}];period='all';ledgerOrigin='courses';ledgerMethod='Pix';visibleLedger().map(x=>x.id).join(',')`);
 assert.equal(result,"course");
 assert.match(run("tab='';finance()"),/id="ledgerOrigin"/);
});

test("histórico de pagamentos de cursos mantém recibo cancelado e respeita saldo ajustável",()=>{
 const {run}=sandbox();
 const html=run(`courseSalePaymentMarkup({status:'Parcial'},{id:'p',payment_date:today,amount:100,method:'Pix',fee:4,net:70,adjusted:true,receipt_history_id:'r',adjustments:[{kind:'refund',adjustment_date:today,amount:30,fee_recovered:1,reason:'<interno>'}]})`);
 assert.match(html,/Recibo cancelado/);assert.match(html,/courseSaleAdjust:p:refund/);assert.match(html,/&lt;interno&gt;/);assert.doesNotMatch(html,/courseSaleReceipt|:correct|:annul/);
 const corrected=run(`courseSalePaymentMarkup({status:'Pendente'},{id:'p',payment_date:today,amount:100,method:'Pix',fee:0,net:0,adjusted:true,corrected:true,adjustments:[]})`);
 assert.doesNotMatch(corrected,/courseSaleAdjust|courseSaleReceipt/);
});
test("filtro personalizado inclui apenas o intervalo selecionado",()=>{
 const {run}=sandbox();
 const result=run(`period='custom';ledgerFrom='2026-12-02';ledgerTo='2026-12-04';state.ledger=[{id:'a',date:'2026-12-01'},{id:'b',date:'2026-12-02'},{id:'c',date:'2026-12-04'},{id:'d',date:'2026-12-05'}];visibleLedger().map(x=>x.id).join(',')`);
 assert.equal(result,'b,c');
});

test("documentos e auditoria têm controles privados, vínculo histórico e escape de conteúdo",()=>{
 const {run}=sandbox();assert.match(run("tab='documents';finance()"),/Documentos e auditoria/);
 assert.match(run("financeLedgerActions({id:'l1',type:'Entrada',status:'Pendente'})"),/financeDocOpen:l1/);
 const html=run(`financeDocsData={month:reportMonth,rows:[{id:'d1',file_name:'<Arquivo>',file_size:50,category:'Comprovante',status:'ready',sha256:'a'.repeat(64),ledger_snapshot:{desc:'<Registro>',amount:50},ledger_date:today,current_status:'alterado',object_present:true}],used_bytes:50,used_files:1,max_files:80,max_bytes:20971520};finance()`);
 assert.match(html,/&lt;Arquivo&gt;/);assert.match(html,/&lt;Registro&gt;/);assert.match(html,/financeDocDownload:d1/);assert.match(html,/financeDocVoid:d1/);assert.match(html,/Lançamento alterado/);
});


 test("resumo de atendimentos apresenta dados escapados e resultado, sem recuperar ZIP na ação rotineira",()=>{
 const {run}=sandbox();
 const html=run(`attendancePreviewMarkup({format:'attendance_pdf',from:'2026-12-01',to:'2026-12-31',payload:{ledger:[{date:'2026-12-01',type:'Saída',status:'Pago',amount:20}],appointments:[{id:'a',date:'2026-12-01',completedAt:'2026-12-01',time:'10:00',price:50,client_name:'<script>cliente</script>',service_name:'<serviço>',payments:[{id:'l',date:'2026-12-01',amount:50,status:'Pago',type:'Entrada',method:'Pix'}]}]}})`);
 assert.match(html,/&lt;script&gt;cliente/);assert.match(html,/&lt;serviço&gt;/);assert.match(html,/Pix/);assert.match(html,/class="negative"/);
 assert.match(run("tab='documents';finance()"),/Consultar e baixar PDF/);
 assert.match(run("tab='documents';finance()"),/Exportação completa \(opcional\)/);
 });

test("fila de relacionamento filtra por tipo e situação e só prepara contato autorizado",()=>{
 const {run}=sandbox();
 const html=run(`relationshipRows=[{id:'a',label:'Cliente A',title:'Confirmação',kind:'confirmation',active:true,whatsapp_allowed:true},{id:'b',label:'Cliente B',title:'Confirmação',kind:'confirmation',active:true,whatsapp_allowed:false},{id:'c',label:'Cliente C',title:'Manutenção',kind:'maintenance',active:true,whatsapp_allowed:true},{id:'d',label:'Cliente D',title:'Confirmação',kind:'confirmation',active:true,whatsapp_allowed:true,manual_sent_at:'now'}];relationshipFilter='pending';relationshipKind='confirmation';relationshipPanel()`);
 assert.match(html,/Preparar próximo contato/);
 assert.match(html,/relationshipPreview:a/);
 assert.doesNotMatch(html,/Cliente [BCD]/);
 assert.match(html,/1 aviso nesta seleção · 1 contato a enviar/);
 assert.equal(run("filteredRelationships().length"),1);
 assert.match(run("relationshipFilter='sent';relationshipPanel()"),/Cliente D/);
 assert.doesNotMatch(run("relationshipPanel()"),/Preparar próximo contato/);
});

test("projeções, cartão e fila manual possuem ações e não misturam previsões com caixa",()=>{
 const {run}=sandbox();assert.match(run("tab='projection';finance()"),/Saldo final projetado/);assert.match(run("tab='installments';finance()"),/Compra parcelada/);
 const html=run("portalWaitRows=[{id:'w2',client:'Teste',service:'Unhas',date:'2099-01-01',desired_times:['09:00','14:00'],status:'Aguardando',segment:'unexpected'}];portalRequests()");assert.match(html,/09:00, 14:00/);assert.match(html,/waitOffer:w2/);
});
test("Agenda e Solicitações mostram a mesma fila online e preservam inscrições internas",()=>{
 const {run}=sandbox();const html=run("portalWaitRows=[{id:'w',client:'Cliente Portal',service:'Manicure',date:'2099-01-01',desired_times:['09:00','14:00'],status:'Aguardando'}];tab='wait';agenda()");
 assert.match(html,/Cliente Portal/);assert.match(html,/Inscrições manuais da profissional/);assert.match(html,/waitOffer:w/);assert.match(run("portalRequests()"),/Cliente Portal/);
});
test("identifica operação oficial somente no domínio definitivo e verifica regras na preparação",()=>{
 const {ctx,nodes,run}=sandbox();
 ctx.location.hostname="pintart-esmalteria.netlify.app";run("render()");
 assert.match(nodes.get("app").innerHTML,/Operação oficial/);
 ctx.location.hostname="pintart-preview.vercel.app";run("render()");
 assert.match(nodes.get("app").innerHTML,/Ambiente de testes/);
 const html=run("launch()");assert.match(html,/Regras do estúdio/);assert.match(html,/Criar perfil/);
});
test("domínio principal e atalhos antigos apontam para os dois portais oficiais",()=>{
 const v=JSON.parse(fs.readFileSync(path.join(__dirname,"../../vercel.json"),"utf8"));
 const routes=Object.fromEntries(v.redirects.map(x=>[x.source,x]));
 assert.equal(routes["/"].destination,"/studio/cliente.html");
 assert.equal(routes["/admin"].destination,"/studio/index.html");
 assert.equal(routes["/agendar"].destination,"/studio/cliente.html");
 assert.ok(v.redirects.every(x=>x.permanent===false&&x.source!==x.destination));
});

test("NFS-e distingue emissão oficial, ambiente restrito e integração não habilitada",()=>{
 const {run}=sandbox(),html=run("taxInvoices()");
 assert.match(html,/Blumenau \(SC\)/);
 assert.match(html,/producaorestrita\.nfse\.gov\.br/);
 assert.match(html,/sem validade fiscal/);
 assert.match(html,/certificado digital válido/);
 assert.match(html,/não está habilitada/);
 assert.match(html,/noopener noreferrer/);
});

test("resumo diário informa saúde, limite e falhas das rotinas sem confundir aceite com entrega",()=>{
 const {run}=sandbox(),html=run(`dailyReportData={enabled:true,email_enabled:true,today_pending:0,today_completed:0,rows:[],health:{
  transport_enabled:true,global_email_enabled:true,provider_configured:true,last_checked_at:new Date().toISOString(),attempted_24h:240,daily_cap:240,
  jobs:{'pintart-relationship-daily-report':{active:true,last_status:'failed',last_run_at:new Date().toISOString(),succeeded_24h:140,failed_24h:1},'pintart-email-notifications':{active:true,last_status:'succeeded',last_run_at:new Date().toISOString(),succeeded_24h:144,failed_24h:0}}
 }};dailyReportPanel()`);
 assert.match(html,/Nenhum atendimento concluído hoje/);
 assert.match(html,/Acompanhamento do envio/);assert.match(html,/Limite preventivo/);assert.match(html,/240 \/ 240/);
 assert.match(html,/Geração dos resumos: 1 falha/);assert.match(html,/Verificado recentemente/);assert.match(html,/não comprova recebimento/);
 assert.match(run(`dailyReportData.health.provider_configured=false;dailyReportData.health.jobs={};dailyReportPanel()`),/Provedor de e-mail não configurado/);
 assert.match(run(`dailyReportPanel()`),/rotina inativa/);
 assert.doesNotMatch(run(`dailyReportData.health=null;dailyReportPanel()`),/Acompanhamento do envio/);
});

test("histórico de resumos pesquisa períodos antigos e pagina sem substituir o último resumo",()=>{
 const {run}=sandbox(),html=run(`dailyHistoryFrom='2026-01-01';dailyHistoryTo='2026-02-28';dailyReportData={enabled:true,email_enabled:true,history_total:65,history_offset:30,history_limit:30,rows:[{id:'old-one',report_date:'2026-02-01',automatic:false,pdf_available:true,summary:{}}],latest:{id:'latest-one',report_date:'2026-12-21',summary:{}}};dailyReportPanel()`);
 assert.match(html,/Pesquisar resumos anteriores/);assert.match(html,/id="daily-history-from" type="date"/);assert.match(html,/value="2026-01-01"/);
 assert.match(html,/value="2026-02-28"/);assert.match(html,/dailyHistoryPrev/);assert.match(html,/dailyHistoryNext/);assert.match(html,/dailyDetail:old-one/);
 assert.match(html,/PDF disponível/);assert.match(html,/Último resumo · 21\/12\/2026/);assert.match(html,/dailyDetail:latest-one/);
});

test("preparação considera fechamento, exceção e bloqueios sobrepostos",()=>{
 const {run}=sandbox();
 run("state=hydrate({});state.settings.weeklyHours=Array.from({length:7},()=>({enabled:false,start:'09:00',end:'18:00'}))");
 assert.match(run("launch()"),/reservas — 0 min/);
 run("state.settings.agendaExceptions=[{date:day(2),enabled:true,start:'10:00',end:'13:00'}];state.settings.agendaBlocks=[{date:day(2),start:'11:00',end:'12:00'},{date:day(2),start:'11:30',end:'12:45'}]");
 assert.match(run("launch()"),/reservas — 60 min/);
 run("state.settings.agendaBlocks.push({date:day(2),start:'09:00',end:'14:00'})");
 assert.match(run("launch()"),/reservas — 0 min/);
 assert.match(run("launch()"),/Guia da Raquel/);
});

test("controle de custos fica no painel administrativo, fora das políticas e do portal",()=>{
 const {run,nodes}=sandbox();
 const html=run("costControl()");
 assert.match(html,/Consumo e custos/);assert.match(html,/Registrar consumo/);assert.match(html,/não alteram estoque físico, pagamentos, agenda ou o caixa/);
 assert.match(run("JSON.stringify(navs)"),/costControl/);
 run("settingsForm('policy')");
 assert.doesNotMatch(nodes.get("modal").innerHTML,/name="(?:stockWeeks|stockVisits|weekly)"/);
 assert.doesNotMatch(run("settingsFields()"),/Autonomia mínima/);
 assert.doesNotMatch(load("cliente.js"),/costControl|costVisitForm|costLotForm/);
});
test("controle privado renderiza o rendimento real de um gel e escapa o nome cadastrado",()=>{
 const {run}=sandbox();
 const html=run("state.costControl={lots:[{id:'gel',name:'<img> Gel',brand:'Nails 21',category:'Produto profissional',qty:34,cost:79.9,unit:'g',acquiredOn:today,closedOn:today,totalVisits:20}],visits:[]};costControl()");
 assert.match(html,/&lt;img&gt;/);assert.match(html,/2,35/);assert.match(html,/4,00/);assert.match(html,/1,7/);
});
test("cadastro de produto começa vazio; lote, marca, cor, validade e fornecedor são opcionais",()=>{
 const {run,nodes}=sandbox();run("costLotForm()");
 const html=nodes.get("modal").innerHTML;
 for(const field of ["brand","color","batch","supplier","expiry","qty","cost"])assert.match(html,new RegExp('name="'+field+'"[^>]*value=""'));
 assert.match(html,/Número do lote \(opcional\)/);assert.doesNotMatch(html,/Nails 21|value="34"|value="79.9"/);
});
test("ficha técnica exibe etapas selecionáveis, lotes cadastrados e cortesias privadas",()=>{
 const {run,nodes}=sandbox();run("state.clients=[{id:'c',name:'Ana'}];state.services=[{id:'s',name:'Manutenção'}];state.appointments=[{id:'a',client:'c',service:'s',date:'2026-12-01',time:'10:00',status:'Concluído',price:100}];state.costControl.lots=[{id:'l',name:'<Gel>',brand:'Minha marca',batch:'L01'}];careExam('a')");
 let html=nodes.get("modal").innerHTML;
 for(const label of ["Preparação e procedimento","Desidratador","Preparador","Adesivador","Capa base","Removeu a goma","Tipo de gel","Descolamento observado","Cortesia / café / lanche","Brinde / lembrancinha","&lt;Gel&gt;","Lote L01"])assert.ok(html.includes(label),label);
 assert.match(html,/name="protocol_removal"/);assert.match(html,/name="tech_lot_0"/);assert.match(html,/name="tech_qty_0"/);
 html=run("state.exam=[{appointment:'a',protocol:{items:[{lotId:'l',qty:null,stage:'Gel'}]}}];tab='costVisits';costControl()");
 assert.match(html,/Ficha técnica/);assert.match(html,/exam:a/);assert.match(html,/a apurar/);assert.doesNotMatch(html,/NaN/);
});

test("fila única prepara apenas contatos elegíveis, ordenados por vencimento, sem duplicar pós-venda",()=>{
 const {run}=sandbox();
 run(`careRows=[
 {id:'care-a',label:'Pós-venda',status:'ready',record_status:'open',kind:'retention',due_at:'2026-12-25T14:00:00Z'},
 {id:'care-a',status:'ready',record_status:'open',kind:'retention',due_at:'2026-12-25T14:00:00Z'},
 {id:'sent',status:'ready',record_status:'open',manual_sent:true},
 {id:'closed',status:'ready',record_status:'done'},
 {id:'paused',status:'paused',record_status:'open'},
 {id:'no-consent',status:'no_consent',record_status:'open'}];
 relationshipRows=[
 {id:'r-first',kind:'reminder_24h',active:true,whatsapp_allowed:true,created_at:'2026-12-25T12:00:00Z'},
 {id:'r-care',kind:'retention',active:true,whatsapp_allowed:false},
 {id:'r-closed',kind:'confirmation',active:false,whatsapp_allowed:true},
 {id:'r-sent',kind:'confirmation',active:true,whatsapp_allowed:true,manual_sent_at:'now'},
 {id:'r-denied',kind:'confirmation',active:true,whatsapp_allowed:false},
 {id:'r-dismissed',kind:'confirmation',active:true,whatsapp_allowed:true,manual_dismissed_at:'now'}]`);
 assert.deepEqual(JSON.parse(run("JSON.stringify(pendingWhatsApp().map(r=>[r.kind,r.id]))")),[['relationship','r-first'],['care','care-a']]);
 assert.match(run("freeWhatsAppPanel()"),/2 contato\(s\) pronto\(s\)/);
 assert.match(run("relationshipPanel()"),/WhatsApp: fila de pós-venda/);
 assert.doesNotMatch(run("relationshipPanel()"),/relationshipPreview:r-care/);
});
test("preparar e abrir WhatsApp não registram envio; confirmação é explícita e consentimento é revalidado",async()=>{
 const {ctx,run,nodes}=sandbox();const calls=[],target={location:{href:'about:blank'},close(){this.closed=true}};
 let allowed=true;
 ctx.StudioCloud.careTask=async(action,args)=>{
  calls.push({action,id:args?.id});
  if(action==='preview'){if(!allowed)throw Error('Consentimento retirado');return {label:'Teste',phone:'+5547999990000',message:'Olá, {{link_agendamento}}'};}
  if(action==='list')return [];
  if(action==='sent'){assert.equal(args.confirmed,true);return {ok:true}}
  return {ok:true};
 };
 ctx.open=()=>target;ctx.setTimeout=()=>0;ctx.clearTimeout=()=>{};
 await run("carePreview('a')");
 assert.match(nodes.get('modal').innerHTML,/https:\/\/example.invalid\/studio\/cliente.html/);
 assert.deepEqual(calls.map(c=>c.action),['preview']);
 nodes.set('care-message',{isConnected:true,value:'Mensagem de teste'});
 await run("careWhats('a')");
 assert.match(target.location.href,/^https:\/\/wa.me\/5547999990000\?text=Mensagem%20de%20teste$/);
 assert.deepEqual(calls.map(c=>c.action),['preview','preview']);
 allowed=false;await run("careWhats('a')");assert.equal(target.closed,true);
 await assert.rejects(run("handler({confirmed:false})"),/Confirme/);
 assert.equal(calls.some(c=>c.action==='sent'),false);
 allowed=true;await run("handler({confirmed:true})");
 assert.equal(calls.filter(c=>c.action==='sent').length,1);
});
test("fila não prepara contato se atualização falhar",async()=>{
 const {ctx,run}=sandbox();let preview=0;ctx.setTimeout=()=>0;ctx.clearTimeout=()=>{};
 run("careRows=[];relationshipRows=[{id:'old',kind:'confirmation',active:true,whatsapp_allowed:true}];");
 ctx.StudioCloud.relationship=async(action)=>{if(action==='preview')preview++;throw Error('Falha de conexão')};
 await run("nextWhatsApp()");assert.equal(preview,0);
});
test("grupos de ações e filtros de pós-venda têm afastamento, cantos arredondados e versão compartilhada",()=>{
 const {run}=sandbox(),html=run("carePanel()");
 assert.match(html,/<div class="control-stack care-controls"><div class="actions">/);
 assert.match(html,/<\/div><div class="tabs care-filter">/);
 const css=load("design-system.css");
 assert.match(css,/\.control-stack\{[^}]*gap:14px/);
 assert.match(css,/column-gap:12px;row-gap:12px/);assert.match(css,/\.tabs,\.care-filter\{display:grid;grid-template-columns:repeat\(2,minmax\(0,1fr\)\);gap:12px/);
 for(const page of ['index.html','cliente.html'])assert.match(load(page),/design-system\.css\?v=20261225-responsive-r1/);
});

test("NFS-e: preparo e importação exigem conferência, sem emissão externa ou CPF no resumo",()=>{
 const {run,nodes}=sandbox();
 run('taxYear=today.slice(0,4);state.clients=[{id:"c",name:"Cliente fictícia"}];state.services=[{id:"s",name:"Manicure"}];state.appointments=[{id:"a",client:"c",service:"s",price:150,status:"Concluído",completedAt:today}];');
 assert.match(run('taxInvoices()'),/taxInvoiceImport:a/);
 run('taxInvoicePrepare("a")');
 assert.match(nodes.get("modal").innerHTML,/Copiar resumo/);
 assert.match(nodes.get("modal").innerHTML,/150,00/);
 run('taxInvoiceImport("a")');
 assert.match(nodes.get("modal").innerHTML,/type="file"/);
 run('taxInvoiceReview("a",{key:"1".repeat(50),number:"1",competence:today,gross:150,issuerId:"00000000000000",issuerName:"<b>Empresa fictícia</b>",customerId:"",customerName:""})');
 assert.match(nodes.get("modal").innerHTML,/&lt;b&gt;Empresa fictícia/);
 assert.match(nodes.get("modal").innerHTML,/name="confirmed" value="yes" required/);
 assert.throws(()=>run('handler({})'),/confirme/i);
 assert.equal(run("state.fiscalInvoices.length"),0);
 assert.equal(run("state.appointments[0].price"),150);
});
