"use strict";
// Real Chromium rendering of production templates using only synthetic fixtures.
// No Supabase credentials, real client data or external network requests.
const fs=require("node:fs"),path=require("node:path"),vm=require("node:vm"),assert=require("node:assert/strict");
const dir=path.resolve(__dirname,"../client/public/studio");
const read=n=>fs.readFileSync(path.join(dir,n),"utf8");
const widths=[320,360,375,390,430,580,581,600,601,740,768,900,901,1024,1250,1280,1440,1920,2560];
const modules=["rules.js","finance-planning.js","fiscal.js","directory.js","phone.js","recurring.js","care.js","accounting.js","finance-period.js","attendance-report.js","academy.js","receipt.js","pix.js"];
const photo="https://pintart.invalid/studio/logo-pintart.webp";
const service={id:"s",name:"Manutenção básica de alongamento até 28 dias",category:"Alongamento",subcategory:"Manutenções",price:150,duration:60,maximum_days:28,description:"Exemplo de manutenção para o teste visual. Fotos completas, sem recorte.",photos:[{id:"p",image:photo,title:"Exemplo de manutenção básica"}],addons:[{id:"r",name:"Reposição de unha quebrada",price:15,duration:15,max_qty:10},{id:"c",name:"Reposição de cantinho descolado ou roído",price:10,duration:10,max_qty:10}]};
const catalog={name:"Cliente fictícia com nome comprido",today:"2026-12-25",open:true,wait_open:true,services:[service,{id:"b",name:"Aplicação de blindagem",category:"Blindagem",price:120,duration:45},{id:"d",name:"Manutenção decorada de alongamento",category:"Alongamento",price:180,duration:90,photos:[{id:"p2",image:photo,title:"Exemplo de foto longa"}]}],content:{studio:"Pintart Esmalteria",professional:"Profissional de teste",email:"teste@example.invalid",about:"Sobre o estúdio. Conteúdo fictício de validação.",rules:"Agendamentos por categoria e serviço. Regras de teste.",weekly_hours:{1:{enabled:true,periods:[{start:"07:00",end:"12:00"},{start:"13:30",end:"21:00"}]}},media:[{id:"product",type:"products",title:"Produto fictício para cuidado das unhas",image:photo,category:"Cuidado",description:"Descrição de teste",url:"https://example.invalid/"},{id:"course",type:"courses",title:"Curso fictício",image:photo,description:"Curso de teste"}]}};
const response={appointments:[{id:"a",service:"Manutenção de alongamento",date:"2027-01-08",time:"08:00",status:"Confirmado",price:150,duration:60}],requests:[],cashback:10,waitlist:[{id:"w",service:"Manutenção decorada",date:"2027-01-08",period:"morning",desired_dates:["2027-01-08","2027-01-09"],status:"Aguardando",note:"Também posso no próximo dia"}]};
async function customerSetup(page){
 await page.goto("https://pintart.invalid/studio/customer-fixture");
 await page.addScriptTag({content:`window.fixture=${JSON.stringify(catalog)};window.fakeMine=${JSON.stringify(response)};window.PintartPortal={hasSession:()=>true,academy:async()=>[{id:"course",title:"Curso fictício de unhas",description:"Detalhes do curso para validar layout.",hours:20,student_code:"PTA-TESTE",progress:{percent:35,done:2,total:6}}],relationship:async()=>({unread:1,rows:[{id:"n",title:"Horário disponível",message:"Notificação fictícia da lista de espera.",tab:"booking",kind:"wait_offer",expires_at:"2027-01-08T21:00:00Z"}]}),workspace:async a=>a==="inspirations"?{studio:[{id:"i",kind:"studio",image:"${photo}",title:"Inspiração de decoração",service_id:"s"}],favorites:[],uploads:[],shared:[]}:a==="profile"?{name:"Cliente fictícia",birth:"2000-01-01",email:"teste@example.invalid",phone:"+5500000000000"}:window.fakeMine,rpc:async (a,args)=>{if(a==="mine")return window.fakeMine;if(a==="slots")return {price:150+15*(args.addons?.[0]?.qty||0),duration:60+15*(args.addons?.[0]?.qty||0),slots:window.noSlots?[]:["08:00","09:30","10:00","13:30","15:00","17:30"]};throw Error("Ação externa não permitida em teste: "+a)}};`});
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

(async()=>{
 const {chromium}=require("playwright"),browser=await chromium.launch({headless:true,...(process.env.CHROMIUM_PATH?{executablePath:process.env.CHROMIUM_PATH}:{})});
 try{
 const page=await browser.newPage();
 await page.route("**/*",async route=>{const u=new URL(route.request().url());if(u.hostname!=="pintart.invalid")return route.abort();const name=u.pathname.split("/studio/")[1];if(name==="customer-fixture")return route.fulfill({contentType:"text/html",body:wrapper('<main id="customer-app"></main>',true)});const file=path.resolve(dir,name||"");if(!file.startsWith(dir+path.sep)||!fs.existsSync(file)||!fs.statSync(file).isFile())return route.abort();return route.fulfill({path:file})});
 await customerSetup(page);
 for(const width of widths){
   await page.setViewportSize({width,height:900});
   await page.locator('[data-customer-tab="overview"]').click();
   await page.locator(".overview-appointment").waitFor();
   const r=await measure(page,"normal");
   assert.ok(r.body<=r.viewport+2,JSON.stringify({width,r}));
   assert.deepEqual(r.overlap,[],JSON.stringify({width,r}));
   assert.deepEqual(r.overflow,[],JSON.stringify({width,r}));
   assert.deepEqual(r.square,[],JSON.stringify({width,r}));
   if([320,390,1440].includes(width)){await page.evaluate(()=>document.fonts.ready);await page.screenshot({path:"/tmp/pintart-overview-"+width+".png",fullPage:true});}
   for(const key of ["booking","services","inspirations","notifications"]){
     await page.locator('.overview-shortcut[data-overview-tab="'+key+'"]').click();
     assert.equal(await page.locator('[data-customer-tab="'+key+'"]').getAttribute("aria-current"),"page");
     await page.locator('[data-customer-tab="overview"]').click();
     await page.locator(".overview-appointment").waitFor();
   }
   await page.locator("[data-overview-history]").click();
   assert.equal(await page.locator('[data-customer-tab="booking"]').getAttribute("aria-current"),"page");
   await page.locator('[data-customer-tab="overview"]').click();
   console.log("PASS overview/shortcuts "+width+"px");
 }
 await page.evaluate(()=>{window.fakeMine.appointments=[]});
 await page.locator("[data-overview-refresh]").click();
 await page.getByText("Nenhum atendimento futuro",{exact:true}).waitFor();
 await page.evaluate(()=>{window.PintartPortal.workspace=async()=>{throw Error("Falha simulada")}});
 await page.locator("[data-overview-refresh]").click();
 await page.getByText("Tentar novamente",{exact:true}).waitFor();
 assert.equal(await page.locator(".overview-shortcut:visible").count(),4);
 console.log("PASS zero appointments and offline recovery safeguards");
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1})
