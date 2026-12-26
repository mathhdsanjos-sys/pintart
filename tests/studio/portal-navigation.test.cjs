"use strict";
const {test}=require("node:test");
const assert=require("node:assert/strict");
const fs=require("node:fs"),vm=require("node:vm"),path=require("node:path");
const dir=path.join(__dirname,"../../client/public/studio");
const source=fs.readFileSync(path.join(dir,"cliente.js"),"utf8");
const start=source.lastIndexOf(' if(inviteTokens)invitePage(inviteTokens);');
const end=source.lastIndexOf('})();');
assert.ok(start>=0&&end>start);
const tabs=["overview","notifications","services","booking","inspirations","academy","products","profile","rules","about"];
function fixture(){
 const nodes=new Map(),buttons=tabs.map(key=>{
  const classes=new Set(),attrs=new Map();
  return {dataset:{customerTab:key},classList:{toggle(c,on){if(on)classes.add(c);else classes.delete(c)}},classes,attrs,setAttribute(k,v){attrs.set(k,v)},removeAttribute(k){attrs.delete(k)}}
 });
 for(const key of tabs)nodes.set(key==="booking"?".customer-grid":"#customer-"+key,{hidden:true,innerHTML:"",isConnected:true,querySelector(){return null}});
 nodes.set("#customer-message",{textContent:""});
 const root={querySelector:s=>nodes.get(s)||null,querySelectorAll:s=>s==="[data-customer-tab]"?buttons:[]};
 const loads=[];
 const ctx={document:{getElementById:id=>id==="customer-app"?root:nodes.get("#"+id)},window:{PintartPortal:{hasSession:()=>true}},location:{hash:"",search:""},URLSearchParams,URL,Intl,Number,loads};
 vm.createContext(ctx);vm.runInContext(source.slice(0,start)+`
  catalog={today:"2026-12-25",open:true,services:[],content:{}};
  loadOverview=async()=>loads.push("overview");loadCustomerNotices=async()=>loads.push("notifications");loadProfile=async()=>loads.push("profile");
  loadServices=async()=>loads.push("services");loadInspirations=async()=>loads.push("inspirations");loadAcademy=async()=>loads.push("academy");refreshCustomerHistory=async()=>loads.push("booking");bindProducts=()=>loads.push("products");
  globalThis.views={setServices:services=>{catalog.services=services},bindEditorialTabs,portalEditorial,catalogServiceMarkup,bookingCategoryFields,productContent,renderBookingAddons,updateBookingAddonTotal,customerAddonSelection,bookingRepairUnconfigured,academyProgress};
 `+source.slice(end),ctx);
 return {ctx,nodes,buttons,loads,views:ctx.views};
}
test("cada uma das dez abas ativa somente seu conteúdo e mantém navegação acessível",()=>{
 const {views,nodes,buttons,loads}=fixture();
 views.bindEditorialTabs();
 for(const key of tabs){
  const btn=buttons.find(b=>b.dataset.customerTab===key);btn.onclick();
  for(const other of tabs)assert.equal(nodes.get(other==="booking"?".customer-grid":"#customer-"+other).hidden,other!==key,key+":"+other);
  assert.equal(buttons.filter(b=>b.attrs.get("aria-current")==="page").length,1);assert.equal(btn.attrs.get("aria-current"),"page");assert.ok(btn.classes.has("primary"));
  assert.equal(buttons.filter(b=>b.classes.has("primary")).length,1);
 }
 assert.deepEqual(loads,["overview","notifications","services","booking","inspirations","academy","products","profile"]);
});
test("vitrine e curso não ficam visíveis sem conteúdo autorizado",()=>{
 const {views}=fixture(),plain=views.portalEditorial({});
 assert.doesNotMatch(plain,/data-customer-tab="products"/);
 assert.match(plain,/data-customer-tab="academy" hidden/);
 const active=views.portalEditorial({media:[{type:"products",id:"p",title:"Produto fictício"}]});
 for(const key of tabs)assert.match(active,new RegExp('data-customer-tab="'+key+'"'));
 const html=views.productContent({media:[{id:"p",type:"products",title:"<Produto>",description:"<Descrição>",category:"Cuidado",url:"javascript:alert(1)"}]});
 assert.match(html,/&lt;Produto&gt;/);assert.doesNotMatch(html,/javascript:|data-product-click/);
 assert.match(views.academyProgress({percent:25,done:1,total:4}),/value="25"/);
});
test("catálogo separa categorias, fotos e adicionais; não transforma exemplo em inspiração agendável",()=>{
 const {views,ctx}=fixture();
 vm.runInContext(`views.setServices([{id:"m",name:"Manutenção básica",category:"Alongamento",subcategory:"Manutenções",price:100,duration:60,maximum_days:28,photos:[{id:"photo",image:"https://example.invalid/gel.jpg",title:"Gel branco"}]},{id:"b",name:"Blindagem",category:"Blindagem",price:90,duration:45},{id:"r",name:"Reposição",category:"Adicionais",addon_only:true,price:10}])`,ctx);
 const html=views.catalogServiceMarkup(),fields=views.bookingCategoryFields();
 assert.match(html,/Alongamento/);assert.doesNotMatch(html,/Manutenções/);assert.match(html,/Manutenção até 28 dias/);assert.match(html,/data-book-service="m"/);assert.match(html,/data-save-service-photo="photo"/);
 assert.doesNotMatch(html,/data-book-inspiration|data-book-service="r"|>Adicionais</);
 assert.match(fields,/Alongamento/);assert.match(fields,/Blindagem/);assert.doesNotMatch(fields,/Adicionais/);
});
test("reposição antes da busca de horários recalcula estimativa e bloqueia consulta sem adicional configurado",()=>{
 const {views,ctx,nodes}=fixture(),total={innerHTML:""},target={innerHTML:"",querySelector:()=>null},form={elements:{service:{value:"m"}},querySelectorAll:()=>[{dataset:{customerAddon:"r"},value:"3",disabled:false}],querySelector:()=>({value:"yes"})};
 nodes.set("#customer-booking",form);nodes.set("#booking-addons",target);nodes.set("#booking-addon-total",total);
 vm.runInContext(`views.setServices([{id:"m",name:"Manutenção básica",price:100,duration:60,addons:[{id:"r",name:"Reposição de unha",price:10,duration:15,max_qty:10}]}])`,ctx);
 views.renderBookingAddons();assert.match(target.innerHTML,/unha quebrada/);assert.match(target.innerHTML,/data-customer-addon="r"/);assert.match(total.innerHTML,/130,00/);assert.match(total.innerHTML,/105 min/);
 assert.deepEqual(JSON.parse(JSON.stringify(views.customerAddonSelection(form))),[{id:"r",qty:3}]);
 views.setServices([{id:"m",name:"Manutenção básica",price:100,duration:60,addons:[]}]);views.renderBookingAddons();
 assert.match(target.innerHTML,/name="repair_needed"/);assert.match(target.innerHTML,/Fale com o estúdio antes de agendar/);assert.equal(views.bookingRepairUnconfigured(form),true);
});
test("folha responsiva compartilhada prevê layout estreito em todas as abas",()=>{
 const css=fs.readFileSync(path.join(dir,"design-system.css"),"utf8"),customer=fs.readFileSync(path.join(dir,"cliente.css"),"utf8"),html=fs.readFileSync(path.join(dir,"cliente.html"),"utf8");
 assert.match(html,/name="viewport" content="width=device-width,initial-scale=1(?:,viewport-fit=cover)?"/);
 assert.match(css,/@media screen and \(max-width:580px\)/);
 for(const klass of ["customer-grid","customer-kpis","profile-grid","editorial-grid","service-catalog","service-photo-grid"])assert.match(css,new RegExp("#customer-app \\."+klass+"[^}]*grid-template-columns:minmax\\(0,1fr\\)"));
 assert.match(css,/#customer-app \.customer-tabs\{grid-template-columns:repeat\(2,minmax\(0,1fr\)\);gap:12px/);
 assert.match(css,/#customer-app \.customer-tabs > \.btn\{width:100%;min-height:44px/);
 assert.match(customer,/\.academy-study/);
 assert.match(customer,/#customer-app \[hidden\]\{display:none!important\}/);
});
