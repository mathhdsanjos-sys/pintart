const {chromium}=require('playwright');
const assert=require('node:assert/strict');
const fs=require('node:fs'),path=require('node:path');
const dir=process.env.PINTART_SOURCE||__dirname;
(async()=>{
const browser=await chromium.launch({executablePath:process.env.CHROMIUM_PATH||'/usr/bin/chromium',headless:true,args:['--no-sandbox']});
try{
 const page=await browser.newPage(); const errors=[];page.on('pageerror',e=>errors.push(e.message));page.on('dialog',d=>d.accept());
 await page.setContent('<main id="customer-app"></main>');
 await page.evaluate(()=>{
   const basic={id:'basic',name:'Manutenção básica',price:100,duration:60,description:'Gel branco com brilho',photos:[{id:'pic1',title:'Branco com brilho',image:'https://example.invalid/white.jpg'}]};
   const decorated={id:'decorated',name:'Manutenção decorada',price:150,duration:90,description:'Glitter e francesinha',photos:[{id:'pic2',title:'Francesinha',image:'https://example.invalid/glitter.jpg'}]};
   window.fixture={open:true,wait_open:true,today:'2026-12-24',name:'Cliente de teste',services:[basic,decorated],content:{}};
   window.calls=[];window.offer=false;
   window.PintartPortal={hasSession:()=>true,academy:async()=>[],relationship:async()=>({rows:[],unread:0}),
     workspace:async a=>a==='inspirations'?{studio:[{...decorated.photos[0],kind:'studio',service_id:'decorated'}],favorites:[],uploads:[],shared:[]}: {appointments:[]},
     rpc:async(a,args)=>{calls.push({a,args});if(a==='slots')return {price:150,duration:90,slots:['09:00']};if(a==='request')return {confirmed:true};if(a==='wait_join'){window.offer=true;return {status:'Aguardando'}};if(a==='wait_accept'){window.offer=false;return {confirmed:true}};if(a==='mine')return {appointments:[],requests:[],cashback:0,waitlist:window.offer?[{id:'wait1',service:'Manutenção decorada',date:'2026-12-28',desired_dates:['2026-12-28','2026-12-30'],period:'any',status:'Ofertada',offer_date:'2026-12-29',offer_times:['10:00'],offer_price:150,expires_at:'2026-12-29T00:00:00Z',note:'Também consigo dia 30'}]:[]};throw Error('Unsupported '+a)}};
 });
 const source=fs.readFileSync(path.join(dir,'cliente.js'),'utf8').replace(/\}\)\(\);\s*$/,'window.__testOpen=async c=>{catalog=c;await showPage()};})();');
 await page.addScriptTag({content:source});await page.evaluate(()=>window.__testOpen(window.fixture));
 await page.locator('[data-customer-tab="inspirations"]').click();await page.locator('[data-book-inspiration="pic2"]').waitFor();assert.match(await page.locator('#customer-inspirations').innerText(),/150,00/);
 await page.locator('[data-book-inspiration="pic2"]').click();assert.equal(await page.locator('#service').inputValue(),'decorated');assert.match(await page.locator('#service-examples').innerText(),/Referência escolhida: Francesinha/);
 await page.locator('#date').fill('2026-12-28');await page.locator('#customer-booking button[type=submit]').click();await page.locator('#customer-request input[name=time]').check();await page.locator('#customer-request button[type=submit]').click();await page.getByText('Horário confirmado na agenda!').waitFor();
 let entries=await page.evaluate(()=>calls);assert.deepEqual(entries.find(x=>x.a==='request').args,{service_id:'decorated',date:'2026-12-28',price:150,duration:90,time:'09:00',price_ack:null,inspiration_id:'pic2'});
 await page.locator('#wait-add-date').click();await page.locator('input[name=extra_date]').fill('2026-12-30');await page.locator('#wait-note').fill('Também consigo dia 30');await page.locator('#wait-join').click();await page.locator('[data-wait-accept="wait1"]').waitFor();
 entries=await page.evaluate(()=>calls);assert.deepEqual(entries.find(x=>x.a==='wait_join').args.desired_dates,['2026-12-28','2026-12-30']);assert.equal(entries.find(x=>x.a==='wait_join').args.note,'Também consigo dia 30');assert.match(await page.locator('#customer-history').innerText(),/29\/12\/2026/);
 await page.locator('[data-wait-accept="wait1"]').click();await page.getByText('Horário confirmado na agenda!').waitFor();entries=await page.evaluate(()=>calls);assert.equal(entries.find(x=>x.a==='wait_accept').args.offer_date,'2026-12-29');assert.equal(entries.find(x=>x.a==='wait_accept').args.confirmed_price,'150.00');
 assert.deepEqual(errors,[]);console.log('PASS customer: album price, correct service + inspiration booking, multiple dates, note, exact alternative offer date and price');
 const admin=await browser.newPage();await admin.setContent('<div id="modal"></div>');
 const app=fs.readFileSync(path.join(dir,'app.js'),'utf8'),offer=app.slice(app.indexOf('async function waitOfferForm('),app.indexOf('async function waitDecline(')),approval=app.slice(app.indexOf('const portalApprovalOptions='),app.indexOf('async function compressPublicExample('));
 await admin.addScriptTag({content:`
 const today='2026-12-24', portalLoading=false, portalWaitRows=[{id:'wait1',client:'Teste',service:'Manutenção decorada',date:'2026-12-28',desired_dates:['2026-12-28','2026-12-30'],note:'Dia 30 também'}], state={services:[{id:'basic',name:'Manutenção básica'},{id:'decorated',name:'Manutenção decorada'}]};
 const e=String, fmt=String, money=String, num=String;
 window.calls=[];const StudioCloud={hasPending:()=>false,portalWaitAction:async(...a)=>{calls.push(a);return {price:150,duration:90,times:['09:00','10:00']}}};
 const field=(n,l,v,t,attr)=>'<label>'+l+'<input name="'+n+'" id="f_'+n+'" type="'+t+'" value="'+v+'" '+attr+'></label>';
 const select=(n,l,opts,v)=>'<label>'+l+'<select name="'+n+'">'+opts.map(([k,z])=>'<option value="'+k+'"'+(k===v?' selected':'')+'>'+z+'</option>').join('')+'</select></label>';
 function form(title,fields,handler,action='Salvar'){const m=document.querySelector('#modal');m.innerHTML='<h1>'+title+'</h1><form>'+fields+'<button type="submit">'+action+'</button></form>';m.querySelector('form').onsubmit=async ev=>{ev.preventDefault();await handler(Object.fromEntries(new FormData(ev.target)));};}
 const close=()=>document.querySelector('#modal').innerHTML='',notify=()=>{},refreshPortal=async()=>{},masterCommit=async d=>{window.saved=d;close()};
 `+offer+'\n'+approval+'\nwindow.offerForm=waitOfferForm;window.ruleForm=serviceApprovalForm;'});
 await admin.evaluate(()=>offerForm('wait1'));await admin.locator('#f_offerDate').fill('2026-12-29');await admin.locator('input[name=offer1]').check();await admin.locator('button[type=submit]').click();await admin.locator('#modal').waitFor();
 await admin.waitForFunction(()=>calls.some(c=>c[0]==='offer'));assert.deepEqual((await admin.evaluate(()=>calls)).find(c=>c[0]==='offer'),['offer','wait1',['10:00'],'2026-12-29']);
 await admin.evaluate(()=>ruleForm());assert.equal(await admin.locator('select[name=approval0]').inputValue(),'always');await admin.locator('select[name=approval0]').selectOption('automatic');await admin.locator('select[name=approval1]').selectOption('new');await admin.locator('button[type=submit]').click();await admin.waitForFunction(()=>window.saved);assert.deepEqual((await admin.evaluate(()=>saved)).services.map(s=>s.approvalMode),['automatic','new']);
 console.log('PASS admin: different date for offered slot; default manual and configurable approval rules');
}finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
