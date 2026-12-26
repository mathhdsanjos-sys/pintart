"use strict";
// Real Chromium rendering of production templates using only synthetic fixtures.
// No Supabase credentials, real client data or external network requests.
const fs=require("node:fs"),path=require("node:path"),vm=require("node:vm"),assert=require("node:assert/strict");
const dir=path.resolve(__dirname,"../client/public/studio");
const read=n=>fs.readFileSync(path.join(dir,n),"utf8");
const widths=[390,1280];
const modules=["rules.js","finance-planning.js","fiscal.js","directory.js","phone.js","recurring.js","care.js","accounting.js","finance-period.js","attendance-report.js","academy.js","receipt.js","pix.js"];
function adminFixtures(){
 const nodes=new Map(),node=()=>({innerHTML:"",textContent:"",classList:{add(){},remove(){}},querySelector(){return null},querySelectorAll(){return []},addEventListener(){}});
 const ctx={document:{getElementById(k){if(!nodes.has(k))nodes.set(k,node());return nodes.get(k)},addEventListener(){},querySelector(){return null},querySelectorAll(){return []}},location:{hash:"",pathname:"/studio/index.html",href:"https://pintart.invalid/studio/index.html",hostname:"pintart.invalid",search:""},history:{replaceState(){}},StudioCloud:{configured:true,subscribe(){},isBlocked:()=>false,hasSession:()=>true,hasPending:()=>false},Date,Intl,Math,JSON,Set,Map,URL,TextEncoder,Uint8Array,structuredClone,console};
 ctx.window=ctx;ctx.addEventListener=()=>{};vm.createContext(ctx);
 for(const m of [...modules,"app.js"])vm.runInContext(read(m),ctx);
 const run=s=>vm.runInContext(s,ctx);
 run(`state=hydrate({settings:{studio:"Pintart · Homologação visual",professional:"Profissional de teste",portalWait:true,portalPix:true,portalCashback:true},clients:[{id:"c",name:"Cliente fictícia com nome comprido para testar responsividade",phone:"+5500000000000",email:"teste@example.invalid",birth:"2000-01-01",cashback:10,notes:"",consent:true}],services:[{id:"s",name:"Manutenção básica de alongamento até 28 dias",cat:"Alongamento",subcat:"Manutenções",price:150,duration:60,maintenance:28,active:true,photos:[]},{id:"r",name:"Reposição de canto descolado",cat:"Adicionais",price:10,duration:15,secondary:true,active:true}],appointments:[{id:"a",client:"c",service:"s",date:today,time:"10:00",duration:60,price:150,status:"Confirmado"},{id:"fiscal",client:"c",service:"s",date:today,time:"08:00",duration:60,price:150,status:"Concluído",completedAt:today}],stock:[{id:"p",name:"Gel estrutural de teste",pack:34,cost:79.9,sealed:1,open:0,usage:1,min:1,measure:"g"}],ledger:[{id:"l",date:today,type:"Entrada",status:"Pago",amount:150,cat:"Serviço",desc:"Manutenção de teste",method:"Pix"}]});
 cloudStatus="online"; launchInfo={integrity:true,clients:[{id:"c",status:"Confirmação pendente",can_bind:true}]};
 portalRows=[{id:"q",client:"Cliente de teste",service:"Manutenção básica",date:today,time:"13:30",duration:60,price:150,requires_review:true}];
 portalWaitRows=[{id:"w",client:"Cliente fictícia",service:"Manutenção decorada",date:today,desired_dates:[today,day(1)],note:"Posso comparecer depois das 14h",period:"morning",status:"Aguardando"}];
 relationshipRows=[{id:"n",label:"Cliente fictícia",title:"Confirmação de agenda",message:"Mensagem de teste, sem envio real",kind:"confirmation",active:true,whatsapp_allowed:true}];
 careRows=[];`);
 const out=[];
 for(const screen of JSON.parse(run("JSON.stringify(Object.keys(views))"))){
   run(`page=${JSON.stringify(screen)};tab="";menu=false;render()`);
   const base=nodes.get("app").innerHTML;out.push({name:screen,html:base});
   const tabs=[...new Set([...base.matchAll(/data-tab="([^"]+)"/g)].map(x=>x[1]))];
   for(const t of tabs){run(`tab=${JSON.stringify(t)};render()`);out.push({name:screen+"-"+t,html:nodes.get("app").innerHTML})}
 }
 run('page="services";tab="";menu=false;serviceOpenCategories.add("Alongamento");serviceOpenCategories.add("Adicionais");render()');out.push({name:"services-expanded",html:nodes.get("app").innerHTML});
 run('page="dashboard";tab="";menu=true;render()');out.push({name:"menu",html:nodes.get("app").innerHTML,menu:true});
 run('page="tax";tab="taxInvoices";taxYear=today.slice(0,4);menu=false;render()');
 for(const [label,code] of [["expediente",'form("Editar expediente",businessHoursFields(state.settings),()=>{})'],["cliente",'clientForm("c")'],["servico",'serviceForm("s")'],["aprovacao","serviceApprovalForm()"],["insumo",'stockForm("p")'],["nfse-preparar",'taxInvoicePrepare("fiscal")'],["nfse-importar",'taxInvoiceImport("fiscal")'],["nfse-conferir",'taxInvoiceReview("fiscal",{key:"1".repeat(50),number:"1",competence:today,gross:150,issuerId:"00000000000000",issuerName:"Empresa fictícia",customerId:"",customerName:"Cliente fictícia"})']]){
  run(code);out.push({name:"modal-"+label,html:nodes.get("app").innerHTML,modal:nodes.get("modal").innerHTML});
 }
 run("authPage()");out.push({name:"login",html:nodes.get("app").innerHTML});
 return out;
}
const photo="https://pintart.invalid/studio/logo-pintart.webp";
const service={id:"s",name:"Manutenção básica de alongamento até 28 dias",category:"Alongamento",subcategory:"Manutenções",price:150,duration:60,maximum_days:28,description:"Exemplo de manutenção para o teste visual. Fotos completas, sem recorte.",photos:[{id:"p",image:photo,title:"Exemplo de manutenção básica"}],addons:[{id:"r",name:"Reposição de unha quebrada",price:15,duration:15,max_qty:10},{id:"c",name:"Reposição de cantinho descolado ou roído",price:10,duration:10,max_qty:10}]};
const catalog={name:"Cliente fictícia com nome comprido",today:"2026-12-25",open:true,wait_open:true,services:[service,{id:"b",name:"Aplicação de blindagem",category:"Blindagem",price:120,duration:45},{id:"d",name:"Manutenção decorada de alongamento",category:"Alongamento",price:180,duration:90,photos:[{id:"p2",image:photo,title:"Exemplo de foto longa"}]}],content:{studio:"Pintart Esmalteria",professional:"Profissional de teste",phone:"+5547999999999",address:"Rua Teste, 123",pix:"12345678000199",pix_bank:"Banco Itaú Unibanco S.A.",special_hours:[{date:"2027-01-02",enabled:true,periods:[{start:"09:00",end:"15:00"}]}],email:"teste@example.invalid",about:"Sobre o estúdio. Conteúdo fictício de validação.",rules:"Agendamentos por categoria e serviço. Regras de teste.",weekly_hours:{1:{enabled:true,periods:[{start:"07:00",end:"12:00"},{start:"13:30",end:"21:00"}]}},media:[{id:"product",type:"products",title:"Produto fictício para cuidado das unhas",image:photo,category:"Cuidado",description:"Descrição de teste",url:"https://example.invalid/"},{id:"course",type:"courses",title:"Curso fictício",image:photo,description:"Curso de teste"}]}};
const response={appointments:[{id:"a",service:"Manutenção de alongamento",date:"2027-01-08",time:"08:00",status:"Confirmado",price:150,duration:60}],requests:[],cashback:10,waitlist:[{id:"w",service:"Manutenção decorada",date:"2027-01-08",period:"morning",desired_dates:["2027-01-08","2027-01-09"],status:"Aguardando",note:"Também posso no próximo dia"}]};
async function customerSetup(page){
 await page.goto("https://pintart.invalid/studio/customer-fixture");
 await page.addScriptTag({content:read("phone.js")});await page.addScriptTag({content:read("pix.js")});
 await page.addScriptTag({content:`window.fixture=${JSON.stringify(catalog)};window.fakeMine=${JSON.stringify(response)};window.PintartPortal={hasSession:()=>true,academy:async()=>[{id:"course",title:"Curso fictício de unhas",description:"Detalhes do curso para validar layout.",hours:20,student_code:"PTA-TESTE",progress:{percent:35,done:2,total:6}}],relationship:async()=>({unread:1,rows:[{id:"n",title:"Horário disponível",message:"Notificação fictícia da lista de espera.",tab:"booking",kind:"wait_offer",expires_at:"2027-01-08T21:00:00Z"}]}),workspace:async a=>a==="inspirations"?{studio:[{id:"i",kind:"studio",image:"${photo}",title:"Inspiração de decoração",service_id:"s"}],favorites:[],uploads:[],shared:[]}:a==="profile"?{name:"Cliente fictícia",birth:"2000-01-01",email:"teste@example.invalid",phone:"+5500000000000"}:window.fakeMine,rpc:async (a,args)=>{if(a==="catalog")return window.fixture;if(a==="accept_requirements"){window.acceptedItems=args.accepted;window.fixture.content.requirements=[];return {ok:true}}if(a==="requirements")return window.fixture.content.requirements||[];if(a==="mine")return window.fakeMine;if(a==="slots")return {price:150+15*(args.addons?.[0]?.qty||0),duration:60+15*(args.addons?.[0]?.qty||0),slots:window.noSlots?[]:["08:00","09:30","10:00","13:30","15:00","17:30"]};throw Error("Ação externa não permitida em teste: "+a)}};`});
 const src=read("cliente.js"),start=src.lastIndexOf(' if(inviteTokens)invitePage(inviteTokens);');assert.ok(start>0);
 await page.addScriptTag({content:src.slice(0,start)+'window.openFixture=async()=>{catalog=window.fixture;await showPage()};window.loginFixture=loginPage;})();'});
 await page.evaluate(()=>window.openFixture());
}
async function measure(page,kind){
 return page.evaluate(kind=>{
  const scope=kind==="modal"?document.querySelector("#modal"):kind==="menu"?document.querySelector(".sidebar"):document;
  const viewport=document.documentElement.clientWidth,visible=e=>{const s=getComputedStyle(e),r=e.getBoundingClientRect();return r.width>0&&r.height>0&&s.visibility==="visible"&&s.display!=="none"&&!e.closest("[hidden],.hidden")};
  const clip=e=>{const raw=e.getBoundingClientRect();let r={left:raw.left,right:raw.right,top:raw.top,bottom:raw.bottom};for(let p=e.parentElement;p&&p!==document.body;p=p.parentElement){const s=getComputedStyle(p),b=p.getBoundingClientRect();if(/auto|scroll|hidden|clip/.test(s.overflowX)){r.left=Math.max(r.left,b.left);r.right=Math.min(r.right,b.right)}if(/auto|scroll|hidden|clip/.test(s.overflowY)){r.top=Math.max(r.top,b.top);r.bottom=Math.min(r.bottom,b.bottom)}}return r};
  const list=[...scope.querySelectorAll("button,a.btn,input:not([type=hidden]),select,textarea,summary")].filter(e=>visible(e)&&!(kind!=="menu"&&e.closest(".sidebar")&&getComputedStyle(e.closest(".sidebar")).position==="fixed")).map(e=>({e,r:clip(e),label:(e.innerText||e.getAttribute("aria-label")||e.placeholder||e.name||e.tagName).trim().slice(0,60)})).filter(({r})=>r.right>r.left+2&&r.bottom>r.top+2);
  const overlaps=[],overflow=[],square=[];
  for(let i=0;i<list.length;i++){const {e,r,label}=list[i];if(r.left<-2||r.right>viewport+2)overflow.push(label);
   if(e.matches(".btn,.tab,select,textarea,input:not([type=checkbox]):not([type=radio]):not([type=range]):not([type=color])")&&!e.closest(".search")&&parseFloat(getComputedStyle(e).borderTopLeftRadius)<5)square.push(label);
   for(let j=i+1;j<list.length;j++){const {e:f,r:s,label:l}=list[j];if(e.contains(f)||f.contains(e)||e.closest("label")&&e.closest("label")===f.closest("label"))continue;if(Math.min(r.right,s.right)-Math.max(r.left,s.left)>3&&Math.min(r.bottom,s.bottom)-Math.max(r.top,s.top)>3)overlaps.push(label+" / "+l)}
  }
  // Document horizontal scrolling is never intended; individual scrollable tables/calendars are.
  const offenders=document.documentElement.scrollWidth>viewport+2?[...document.querySelectorAll("body *")].filter(e=>visible(e)&&!e.closest(".sidebar,.tablewrap")&&e.getBoundingClientRect().right>viewport+2).map(e=>({tag:e.tagName,class:String(e.className?.baseVal||e.className||"").slice(0,80),right:Math.round(e.getBoundingClientRect().right),width:Math.round(e.getBoundingClientRect().width)})).slice(0,16):[];
  return {viewport,body:document.documentElement.scrollWidth,offenders,overlap:[...new Set(overlaps)],overflow:[...new Set(overflow)],square:[...new Set(square)]};
 },kind);
}
function wrapper(body,customer=false){return '<!DOCTYPE html><html lang="pt-BR"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><link rel="stylesheet" href="fonts.css"><link rel="stylesheet" href="style.css">'+(customer?'<link rel="stylesheet" href="cliente.css">':'')+'<link rel="stylesheet" href="design-system.css"></head><body>'+body+'</body></html>'}
async function serviceInteractions(page){
 await page.goto("https://pintart.invalid/studio/admin-fixture");
 await page.addScriptTag({content:'window.savedDraft=null;window.StudioCloud={configured:true,subscribe(){},hasSession:()=>true,hasPending:()=>false,isBlocked:()=>false,hasRemembered:()=>false,save:async draft=>{window.savedDraft=structuredClone(draft)}};'});
 for(const m of [...modules,"app.js"])await page.addScriptTag({content:read(m)});
 await page.evaluate(()=>{
  state=hydrate({settings:{studio:"Pintart · teste de layout",portalCategoryConfig:[{name:"Esmaltação em gel",order:1,visible:true},{name:"Alongamento",order:2,visible:true}]},services:[
   {id:"s",name:"Manutenção básica de alongamento com nome comprido para telas estreitas",cat:"Alongamento",subcat:"Manutenções",price:150,duration:60,maintenance:28,active:true},
   {id:"r",name:"Reposição de canto descolado",cat:"Adicionais",price:10,duration:15,secondary:true,active:false},
   {id:"x",name:"Serviço arquivado de teste",cat:"Alongamento",price:80,duration:30,archivedAt:today,active:false}
  ],revisions:[{id:"p",service:"s",date:day(3),price:180}]});
  cloudStatus="online";page="services";tab="";filter="";render();
 });
 await page.setViewportSize({width:390,height:844});
 const nav=page.locator(".svc-nav");
 assert.equal(await nav.locator("button").count(),5);
 assert.equal(await page.locator(".svc-category").count(),3);
 await page.locator('.svc-category[data-service-category="Alongamento"] summary').click();
 const card=page.locator('.svc-category[data-service-category="Alongamento"] .svc-card');
 await card.waitFor({state:"visible"});assert.match(await card.innerText(),/150,00/);
 assert.match(await card.innerText(),/28 dias/);
 await page.locator("#search").fill("reposicao");assert.equal(await page.locator(".svc-category").count(),1);
 assert.match(await page.locator(".svc-category").innerText(),/Reposição/);
 await page.locator("#search").fill("");assert.equal(await page.locator(".svc-category").count(),3);
 await nav.locator('[data-tab="all"]').click();assert.equal(await page.locator(".svc-card").count(),2);
 await nav.locator('[data-tab="archived"]').click();assert.match(await page.locator(".svc-archive-list").innerText(),/Serviço arquivado de teste/);
 await page.locator('[data-act="restore:services:x"]').click();assert.match(await page.locator("#modal-title").innerText(),/Restaurar/);
 await page.locator('#modal [aria-label="Fechar"]').click();
 await nav.locator('[data-tab="prices"]').click();assert.match(await page.locator(".svc-page").innerText(),/180,00/);
 await nav.locator('[data-tab="servicePhotos"]').click();assert.match(await page.locator(".svc-page").innerText(),/Fotos dos serviços/);
 await nav.locator('[data-tab=""]').click();
 await page.locator('[data-act="categoryCreate"]').click();await page.locator("#f_name").fill("Blindagem");
 await page.locator('#modal button[type=submit]').click();await page.locator('.svc-category[data-service-category="Blindagem"]').waitFor();
 assert.equal(await page.evaluate(()=>savedDraft.services.length),3);
 assert.equal(await page.evaluate(()=>savedDraft.settings.portalCategoryConfig.some(x=>x.name==="Blindagem")),true);
 await page.locator('.svc-category[data-service-category="Blindagem"] [data-act^="serviceForCategory:"]').click();assert.equal(await page.locator("#f_cat").inputValue(),"Blindagem");
 await page.locator('#modal [aria-label="Fechar"]').click();
 await page.locator('[data-act="categoryCreate"]').click();await page.locator("#f_name").fill("blindagem");
 await page.locator('#modal button[type=submit]').click();assert.match(await page.locator("#modalError").innerText(),/distinto/);
 await page.locator('#modal [aria-label="Fechar"]').click();
 for(const width of widths){
  await page.setViewportSize({width,height:width<600?844:900});
  await page.locator(".svc-category").evaluateAll(nodes=>nodes.forEach(n=>n.open=true));
  const result=await measure(page,"normal");
  assert.equal(result.body<=result.viewport+2,true,JSON.stringify({width,result}));
  assert.deepEqual(result.overlap,[],JSON.stringify({width,result}));
  assert.deepEqual(result.overflow,[],JSON.stringify({width,result}));
 }
 console.log("Serviços: navegação, busca, categorias, criação, duplicidade, formulário, arquivo, reajustes, catálogo e 19 larguras validados com dados fictícios.");
}
async function studioRulesInteractions(page){
 await page.setViewportSize({width:390,height:667});
 const item={kind:"term",id:"studio-rules",version:"a".repeat(64),title:"Regras do estúdio",text:"# Acompanhantes\nRegra fictícia sobre acompanhantes.\n# Pagamentos\nRegra fictícia sobre pagamento."};
 await page.evaluate(async item=>{window.fixture.content.rules=item.text;window.fixture.content.requirements=[item];window.acceptedItems=null;await window.openFixture()},item);
 const form=page.locator("#requirements-form");
 await form.waitFor({state:"visible"});
 assert.match(await page.locator("#customer-app h1").innerText(),/Ciência das regras/);
 assert.equal(await form.locator(".rules-ack-copy details[open]").count(),2);
 assert.equal(await form.locator('input[type="checkbox"]').isChecked(),false);
 assert.equal(await page.locator('[data-customer-tab="booking"]').count(),0);
 await form.locator('button[type="submit"]').click();
 assert.equal(await page.evaluate(()=>window.acceptedItems),null);
 await form.locator('input[type="checkbox"]').check();
 await form.locator('button[type="submit"]').click();
 await page.locator('[data-customer-tab="booking"]').waitFor({state:"visible"});
 assert.deepEqual(await page.evaluate(()=>window.acceptedItems),[{kind:"term",id:"studio-rules",version:"a".repeat(64)}]);
 await page.locator('[data-customer-tab="rules"]').click();
 assert.match(await page.locator("#customer-rules").innerText(),/confirmou a ciência/);
 await page.evaluate(()=>window.openFixture());
 assert.equal(await page.locator("#requirements-form").count(),0);
 await page.evaluate(async item=>{window.fixture.content.requirements=[{...item,version:"b".repeat(64),text:item.text+" Atualizada."}];await window.openFixture()},item);
 await form.waitFor({state:"visible"});
 assert.equal(await form.locator('input[type="checkbox"]').isChecked(),false);
 await form.locator('input[type="checkbox"]').check();
 await form.locator('button[type="submit"]').click();
 await page.locator('[data-customer-tab="booking"]').waitFor({state:"visible"});
 assert.equal((await page.evaluate(()=>window.acceptedItems))[0].version,"b".repeat(64));
 console.log("Regras do estúdio: ciência obrigatória, categorias, nova versão e sem repetição após confirmação.");
}
async function profileInteractions(page){
 await page.goto("https://pintart.invalid/studio/admin-fixture");
 await page.addScriptTag({content:'window.StudioCloud={configured:true,subscribe(){},hasSession:()=>true,hasPending:()=>false,isBlocked:()=>false,hasRemembered:()=>false,customerWorkspace:async (action,args)=>{if(action!=="admin_profile")throw Error("Unexpected action");window.emergencyReads.push(args.client_id);if(args.client_id==="c1")return {emergency_name:"Contato fictício",emergency_phone:"+5547999991234"};return {emergency_name:"",emergency_phone:""};}};window.emergencyReads=[];'});
 for(const m of [...modules,"app.js"])await page.addScriptTag({content:read(m)});
 await page.evaluate(()=>{state=hydrate({clients:[{id:"c1",name:"Cliente fictícia",phone:"+5547999994321",notes:"Observação fictícia"},{id:"c2",name:"Outra cliente",phone:"+5547999994322"}]});cloudStatus="online";page="clients";render();clientProfile("c1")});
 const contact=page.locator("#client-emergency-contact");
 await contact.getByText("Contato fictício").waitFor({state:"visible"});
 assert.equal(await contact.locator('a[href="tel:+5547999991234"]').count(),1);
 assert.equal(await contact.locator('a[href="https://wa.me/5547999991234"]').count(),1);
 assert.match(await contact.innerText(),/\+55 \(47\) 9 9999-1234/);
 assert.equal(await page.locator(".client-profile-actions button").count(),10);
 assert.equal(await page.locator(".client-profile-metric").count(),6);
 assert.equal(await page.locator(".client-emergency-card [data-act='workspaceProfile:c1']").count(),1);
 for(const width of [320,390,1280]){
  await page.setViewportSize({width,height:width<600?667:900});
  const result=await measure(page,"modal");
  assert.ok(!result.overlap.length&&!result.overflow.length&&result.body<=result.viewport+2,JSON.stringify(result));
  const top=await page.locator(".client-emergency-card").evaluate(el=>{const r=el.getBoundingClientRect();return {top:r.top,bottom:r.bottom,height:innerHeight}});
  assert.ok(top.top>=0&&top.bottom<top.height,"Contato de emergência deve aparecer ao abrir o perfil");
  await page.screenshot({path:path.join("responsive-results","admin-perfil-emergencia-"+width+".png"),fullPage:false});
  console.log("Perfil de cliente: contato prioritário, ações e layout",width);
 }
 await page.evaluate(()=>clientProfile("c2"));
 await page.locator("#client-emergency-contact").getByText("Telefone não cadastrado").waitFor({state:"visible"});
 assert.equal(await page.locator("#client-emergency-contact a").count(),0);
 assert.doesNotMatch(await page.locator("#client-emergency-contact").innerText(),/Contato fictício/);
 assert.deepEqual(await page.evaluate(()=>window.emergencyReads),["c1","c2"]);
 console.log("Contato de emergência: ausência sem links incorretos, dados isolados por cliente");
}
async function main(){
 const onlyServices=process.argv.includes('--services-only');const fixtures=adminFixtures().filter(f=>!onlyServices||f.name.startsWith('services'));
 if(process.argv.includes("--fixtures-only")){console.log("Admin fixtures:",fixtures.map(x=>x.name).join(", "));return}
 const {chromium}=require("playwright"),browser=await chromium.launch({headless:true,...(process.env.CHROMIUM_PATH?{executablePath:process.env.CHROMIUM_PATH}:{})});
 const issues=[],captures=path.resolve("responsive-results");fs.mkdirSync(captures,{recursive:true});let count=0;
 try {
  const page=await browser.newPage();await page.route("**/*",async route=>{const u=new URL(route.request().url());if(u.hostname!=="pintart.invalid")return route.abort();const name=u.pathname.split("/studio/")[1];if(name==="customer-fixture")return route.fulfill({contentType:"text/html",body:wrapper('<main id="customer-app"></main>',true)});if(name==="admin-fixture")return route.fulfill({contentType:"text/html",body:wrapper('<div id="app"></div><div id="modal" class="modal hidden"></div><div id="toast"></div>')});const file=path.resolve(dir,name||"");if(!file.startsWith(dir+path.sep)||!fs.existsSync(file)||!fs.statSync(file).isFile())return route.abort();return route.fulfill({path:file})});
  const report=async (id,width,kind)=>{await page.evaluate(()=>document.fonts.ready);const result=await measure(page,kind);const bad=result.body>result.viewport+2||result.overlap.length||result.overflow.length||result.square.length;count++;if(bad){issues.push({screen:id,width,...result});console.log("ISSUE",JSON.stringify(issues.at(-1)));if(issues.length<=12)await page.screenshot({path:path.join(captures,id+"-"+width+".png"),fullPage:true})}if([320,390,768,1440,1920].includes(width)&&["admin-dashboard","admin-services","admin-modal-expediente","admin-automations","client-overview","client-services","client-booking","client-inspirations"].includes(id))await page.screenshot({path:path.join(captures,id+"-"+width+".png"),fullPage:true})};
  await serviceInteractions(page);
  await profileInteractions(page);
  await page.goto("https://pintart.invalid/studio/admin-fixture");
  await page.addScriptTag({content:read("fiscal.js")+"\nwindow.FiscalFixture=StudioFiscal;"});
  const xmlCases=await page.evaluate(()=>{
    const F=window.FiscalFixture,key="1".repeat(50),xml='<NFSe xmlns="http://www.sped.fazenda.gov.br/nfse"><infNFSe Id="NFS'+key+'"><nNFSe>42</nNFSe><emit><CNPJ>00000000000000</CNPJ><xNome>Empresa fictícia</xNome></emit><DPS><infDPS><tpAmb>1</tpAmb><dCompet>2026-12-25</dCompet><toma><CPF>00000000000</CPF><xNome>Cliente fictícia</xNome></toma><valores><vServPrest><vServ>150.00</vServ></vServPrest></valores></infDPS></DPS></infNFSe></NFSe>';
    const ok=F.parseInvoiceXml(xml);
    const invalid=[xml.replace("<tpAmb>1","<tpAmb>2"),xml.replace("2026-12-25","2026-02-30"),xml.replace("150.00","150.001"),xml.replace("<nNFSe>42</nNFSe>","<nNFSe>42</nNFSe><nNFSe>43</nNFSe>"),xml.replace("http://www.sped.fazenda.gov.br/nfse","https://example.invalid"),"<DPS/>","<!DOCTYPE NFSe []>"+xml,xml.slice(0,-6),xml.replace("NFS"+key,"NFS123"),xml.replace("<CNPJ>00000000000000</CNPJ>","<CPF>00000000000</CPF>")];
    return {ok,rejected:invalid.map(x=>{try{F.parseInvoiceXml(x);return false}catch{return true}})};
  });
  assert.equal(xmlCases.ok.number,"42");assert.equal(xmlCases.ok.gross,150);assert.equal(xmlCases.ok.key,"1".repeat(50));assert.ok(xmlCases.rejected.every(Boolean));console.log("NFS-e XML: 1 fixture válida, "+xmlCases.rejected.length+" rejeições previstas.");
  for(const width of widths){
   await page.setViewportSize({width,height:width===740?390:width<600?667:900});
   for(const f of fixtures){
    if(f.menu&&width>900)continue;
    await page.evaluate(f=>{document.querySelector("#app").innerHTML=f.html;const m=document.querySelector("#modal");m.innerHTML=f.modal||"";m.className="modal"+(f.modal?"":" hidden");window.scrollTo(0,0)},f);
    await report("admin-"+f.name,width,f.modal?"modal":f.menu?"menu":"normal");
   }
   console.log("ADMIN concluído",width);
  }
  if(!onlyServices){await customerSetup(page);
  await studioRulesInteractions(page);
  for(const width of widths){
   await page.setViewportSize({width,height:width===740?390:width<600?667:900});
   for(const key of ["overview","notifications","services","booking","inspirations","academy","products","profile","rules","about"]){
    if(key==="booking")await page.evaluate(()=>window.scrollTo(0,0));
    await page.locator('[data-customer-tab="'+key+'"]').click();
    if(key==="booking"){
      const paths=page.locator(".booking-paths");
      await paths.waitFor({state:"visible"});
      const layout=await paths.evaluate(el=>{const rect=el.getBoundingClientRect(),last=el.lastElementChild.getBoundingClientRect();return {top:rect.top,bottom:last.bottom,viewport:innerHeight,scrollY:window.scrollY}});
      if(width<=720){assert.ok(layout.scrollY>0,"Agenda deve rolar no celular");assert.ok(layout.top>=-1&&layout.top<=24,"Os atalhos devem começar no topo");assert.ok(layout.bottom<=layout.viewport,"Os dois atalhos devem estar visíveis");}
      else assert.equal(layout.scrollY,0,"A Agenda não deve rolar automaticamente no computador");
      console.log("Agenda: rolagem automática apenas no celular",width,JSON.stringify(layout));
      await page.screenshot({path:path.join(captures,"agenda-rolagem-"+width+".png"),fullPage:false});
      // Abertura programática (serviços/inspirações) não deve roubar o foco ou a posição.
      await page.evaluate(()=>{window.scrollTo(0,0);document.querySelector('[data-customer-tab="booking"]').click()});
      assert.equal(await page.evaluate(()=>window.scrollY),0);
    }
    await page.evaluate(()=>window.scrollTo(0,0));
    if(key==="inspirations"){await page.locator("#inspiration-category").selectOption({label:"Alongamento"});}
    if(key==="services"){await page.locator("#customer-services summary").evaluateAll(nodes=>nodes.forEach(n=>n.parentElement.open=true))}
    if(key==="booking"){await page.locator("#booking-category").selectOption({label:"Alongamento"});await page.locator("#service").selectOption("s");await page.locator("#qty-r").selectOption("2");await page.locator("#date").fill("2027-01-08");await page.locator("#customer-request").waitFor({state:"visible"});assert.match(await page.locator("#customer-slots").innerText(),/180,00/);}
    await report("client-"+key,width,"normal");
    if(key==="booking"){
      await page.evaluate(()=>{window.noSlots=true});
      await page.locator("#customer-booking button[type=submit]").click();
      await page.locator("#wait-alternative").waitFor({state:"visible"});
      if(await page.locator("#wait-date-list input").count()===0)await page.locator("#wait-add-date").click();
      await page.locator("#wait-period").selectOption("exact");
      if(await page.locator("#wait-time-list input").count()===1)await page.locator("#wait-add-time").click();
      await report("client-waitlist",width,"normal");
      await page.evaluate(()=>{window.noSlots=false});
      await page.locator("#customer-booking button[type=submit]").click();
      await page.locator("#customer-request").waitFor({state:"visible"});
    }
   }
   console.log("CLIENTE concluído",width);
  }
  await page.evaluate(()=>window.loginFixture());
  for(const width of widths){await page.setViewportSize({width,height:width===740?390:844});await report("client-login",width,"normal")}}
 }finally{await browser.close();fs.writeFileSync(path.join(captures,"results.json"),JSON.stringify({checks:count,issues},null,2))}
 console.log(JSON.stringify({checks:count,issues:issues.length}));assert.equal(issues.length,0,"Falhas de layout; consulte os resultados do teste.");
}
main().catch(e=>{console.error(e);process.exitCode=1});
