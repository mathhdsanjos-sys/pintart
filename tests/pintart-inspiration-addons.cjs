const {test}=require('node:test'),assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm'),path=require('node:path');
const dir=path.resolve(__dirname,'../client/public/studio'),R=require(path.join(dir,'rules.js')),admin=fs.readFileSync(path.join(dir,'app.js'),'utf8'),client=fs.readFileSync(path.join(dir,'cliente.js'),'utf8');
const take=(src,a,b)=>src.slice(src.indexOf(a),src.indexOf(b,src.indexOf(a)+a.length));
const state={clients:[{id:'c',notes:''}],services:[
 {id:'along',name:'Alongamento de Unhas',price:230,duration:100,active:true,allowedAddons:['gel','repair']},
 {id:'natural',name:'Esmaltação em gel na unha natural',price:80,duration:45,active:true,allowedAddons:['art']},
 {id:'gel',name:'Esmaltação lisa',price:30,duration:20,active:true,addonOnly:true,addonMax:1},
 {id:'repair',name:'Reparo',price:5,duration:2,active:true,addonOnly:true,addonMax:10},
 {id:'art',name:'Decoração',price:10,duration:5,active:true,addonOnly:true,addonMax:5}
],revisions:[{service:'gel',date:'2027-02-01',price:40}]};
const publicService={id:'along',name:'Alongamento de Unhas',price:230,duration:100,addons:[{id:'gel',name:'Esmaltação lisa',price:30,duration:20,max_qty:1},{id:'repair',name:'Reparo',price:5,duration:2,max_qty:10}]};
const photo={kind:'studio',id:'photo',title:'Alongamento com esmaltação',service_id:'along',inspiration_addons:[{id:'gel',qty:1}]};
test('real admin price and duration, compatibility, quantity and future date revisions',()=>{
 const q=R.inspirationQuote(state,'along','2027-01-22',photo.inspiration_addons);
 assert.equal(q.price,260);assert.equal(q.duration,120);
 assert.equal(R.bookingQuote(state,'c','along','2027-01-22',0,photo.inspiration_addons).duration,120);
 assert.equal(R.inspirationQuote(state,'along','2027-02-01',photo.inspiration_addons).price,270);
 assert.throws(()=>R.inspirationQuote(state,'natural','2027-01-22',photo.inspiration_addons),/compatível/);
 assert.throws(()=>R.inspirationQuote(state,'along','2027-01-22',[{id:'gel',qty:2}]));
 const many=R.inspirationQuote(state,'along','2027-01-22',[{id:'gel',qty:1},{id:'repair',qty:3}]);assert.equal(many.duration,126);assert.equal(many.price,275);
});
test('admin editor filters add-ons after changing primary and preserves prior quantity',()=>{
 const ctx={state,StudioRules:R,e:String,money:String,today:'2027-01-22'};
 vm.createContext(ctx);vm.runInContext(take(admin,'function inspirationAddonSelection(','function contentForm('),ctx);
 const along=vm.runInContext('inspirationAddonMarkup("along",[{id:"gel",qty:1}])',ctx);
 assert.match(along,/data-inspiration-addon="gel"/);assert.match(along,/value="1" selected/);assert.doesNotMatch(along,/data-inspiration-addon="repair"/);assert.doesNotMatch(along,/data-inspiration-addon="art"/);
 const natural=vm.runInContext('inspirationAddonMarkup("natural")',ctx);assert.match(natural,/data-inspiration-addon="art"/);assert.doesNotMatch(natural,/data-inspiration-addon="gel"|data-inspiration-addon="repair"/);
 assert.match(vm.runInContext('inspirationAddonMarkup("natural",[{id:"gel",qty:1}])',ctx),/adicionais antigos indisponíveis/);
});
test('album package uses exact configured price and duration and blocks stale combinations',()=>{
 const ctx={photo,publicService};vm.createContext(ctx);vm.runInContext(take(client,' function inspirationPackage(',' function startInspirationBooking('),ctx);
 const q=vm.runInContext('inspirationPackage(photo,publicService)',ctx);assert.equal(q.price,260);assert.equal(q.duration,120);assert.equal(q.items[0].name,'Esmaltação lisa');
 assert.equal(vm.runInContext('inspirationPackage(photo,{...publicService,addons:[]})',ctx),null);
 assert.equal(vm.runInContext('inspirationPackage({...photo,inspiration_addons:[null]},publicService)',ctx),null);
 assert.equal(vm.runInContext('inspirationPackage({...photo,inspiration_addons:[{id:"gel",qty:2}]},publicService)',ctx),null);
});
test('agendar com inspiração preselects exact combination; other extras remain optional',()=>{
 const target={innerHTML:'',querySelector:()=>null},form={elements:{service:{value:'along'}}};let opened;
 const ctx={photo,publicService,busy:false,catalog:{open:true,content:{}},publicServices:()=>[publicService],selectedEditorial:{serviceId:'along',addons:photo.inspiration_addons,locked:true},openBooking:(...a)=>opened=a,msg:()=>{},e:String,money:String,root:{querySelector:s=>s==='#customer-booking'?form:target},updateBookingAddonTotal:()=>{},isMaintenanceService:()=>false,isRepairAddon:x=>x.id==='repair'};
 vm.createContext(ctx);vm.runInContext(take(client,' function inspirationServices(',' function renderServices()')+take(client,' function renderBookingAddons(',' function updateBookingAddonTotal('),ctx);
 vm.runInContext('startInspirationBooking(photo);renderBookingAddons()',ctx);
 assert.equal(opened[0],'along');assert.deepEqual(JSON.parse(JSON.stringify(opened[1].addons)),photo.inspiration_addons);
 assert.match(target.innerHTML,/<input type="hidden" data-customer-addon="gel" value="1"/);
 assert.match(target.innerHTML,/<select id="qty-repair"[^>]*><option value="0">0<\/option>/);
 assert.match(target.innerHTML,/Incluído nesta inspiração/);
 ctx.selectedEditorial=null;vm.runInContext('renderBookingAddons()',ctx);assert.match(target.innerHTML,/<select id="qty-gel"[^>]*><option value="0">0<\/option>/);
 assert.match(client,/bookingMonthClosed\(catalog,args.date\)/);
 assert.match(client,/\.\.\.\(selectedInspiration\?\{inspiration_id:selectedInspiration\}:\{\}\)/);
});

test('linked repairs are optional independently of photo composition and other decorations stay locked',()=>{
 const target={innerHTML:'',querySelector:()=>null},form={elements:{service:{value:'along'}}};
 const addon={id:'extra-art',name:'Extra Art',price:20,duration:5,max_qty:1,application_kind:'decoration'};
 const service={...publicService,addons:[...publicService.addons,addon]};
 const ctx={service,selectedEditorial:{serviceId:'along',addons:photo.inspiration_addons,locked:true},catalog:{content:{}},publicServices:()=>[service],e:String,money:String,root:{querySelector:s=>s==='#customer-booking'?form:target},updateBookingAddonTotal:()=>{},isMaintenanceService:()=>true,isRepairAddon:x=>x.id==='repair'};
 vm.createContext(ctx);vm.runInContext(take(client,' function renderBookingAddons(',' function updateBookingAddonTotal('),ctx);
 vm.runInContext('renderBookingAddons()',ctx);
 assert.match(target.innerHTML,/Reposição e reparos \(opcional\)/);
 assert.match(target.innerHTML,/data-customer-addon="repair"><option value="0">0<\/option>/);
 assert.match(target.innerHTML,/data-customer-addon="gel" value="1"/);
 assert.doesNotMatch(target.innerHTML,/data-customer-addon="extra-art"|repair-unconfigured-note/);
 service.addons=service.addons.filter(x=>x.id!=='repair');
 vm.runInContext('renderBookingAddons()',ctx);
 assert.doesNotMatch(target.innerHTML,/data-customer-addon="repair"/);
 assert.match(target.innerHTML,/Nenhuma reposição ou reparo está vinculado/);
 ctx.selectedEditorial=null;vm.runInContext('renderBookingAddons()',ctx);
 assert.match(target.innerHTML,/data-customer-addon="extra-art"/);
});
test('the album editor lists inherited repairs but cannot include them in the photo',()=>{
 const ctx={state,StudioRules:R,e:String,money:String,today:'2027-01-22'};
 vm.createContext(ctx);vm.runInContext(take(admin,'function inspirationAddonSelection(','function contentForm('),ctx);
 const linked=vm.runInContext('inspirationAddonMarkup("along")',ctx);
 assert.match(linked,/A cliente poderá incluir, se precisar: Reparo/);
 assert.doesNotMatch(linked,/data-inspiration-addon="repair"/);
 const unlinked=vm.runInContext('inspirationAddonMarkup("natural")',ctx);
 assert.match(unlinked,/Nenhuma reposição ou reparo vinculado/);
});

 test('booking entry points are separate, accessible and point to existing sections',()=>{
 assert.match(client,/data-booking-jump="customer-booking-panel"><strong>Agendar um horário<\/strong>/);
 assert.match(client,/data-booking-jump="customer-special"><strong>Precisa de um horário fora da agenda disponível\?<\/strong>/);
 assert.match(client,/id="customer-booking-panel" aria-labelledby="customer-booking-title" tabindex="-1"/);
 assert.match(client,/id="customer-special" aria-labelledby="customer-special-title" tabindex="-1"/);
 assert.match(client,/panel\.focus\(\{preventScroll:true\}\);panel\.scrollIntoView\(\{block:"start"\}\)/);
 assert.doesNotMatch(client,/qty===0\?' — Não incluir'/);
 });
