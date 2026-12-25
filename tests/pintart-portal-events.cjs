const assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm'),path=require('node:path');
const dir=process.env.PINTART_SOURCE||path.join(__dirname,"../client/public/studio");
const app=fs.readFileSync(path.join(dir,'app.js'),'utf8'),customer=fs.readFileSync(path.join(dir,'cliente.js'),'utf8');
const take=(src,a,b)=>src.slice(src.indexOf(a),src.indexOf(b,src.indexOf(a)+a.length));
(async()=>{
 let modalHandler;
 const input={value:'2026-12-28'},submit={disabled:false},choices={isConnected:true,innerHTML:'',closest:()=>({querySelector:()=>submit})},calls=[];
 const ctx={portalLoading:false,portalWaitRows:[{id:'w',client:'Teste',service:'Decorada',date:'2026-12-28',desired_dates:['2026-12-28','2026-12-30'],note:'Outro dia'}],today:'2026-12-24',
 StudioCloud:{hasPending:()=>false,portalWaitAction:async(...args)=>{calls.push(args);return {price:150,duration:90,times:['09:00','10:00']}}},
 form:(title,fields,handler)=>modalHandler=handler,field:()=>'',e:String,fmt:String,money:String,num:String,notify:()=>{},close:()=>{},refreshPortal:async()=>{},document:{getElementById:id=>id==='f_offerDate'?input:choices}};
 vm.createContext(ctx);vm.runInContext(take(app,'async function waitOfferForm(','async function waitDecline('),ctx);
 await vm.runInContext("waitOfferForm('w')",ctx);assert.equal(submit.disabled,false);input.value='2026-12-29';await input.onchange();
 assert.match(choices.innerHTML,/10:00/);await modalHandler({offerDate:'2026-12-29',offer1:'10:00'});assert.deepEqual(calls.at(-1),['offer','w',['10:00'],'2026-12-29']);
 const saved=[],uploads=[],file1={name:'one.jpg'},file2={name:'two.jpg'};let seq=0;
 const sc={state:{settings:{},services:[{id:'s',name:'Básica',cat:'Manutenção',subcat:'Histórico',price:100,duration:60,active:true,recipe:'',kit:'',secondary:false}],gallery:[{id:'g',name:'Exemplo existente',image:'https://example.invalid/x',active:true},{id:'other',name:'Outra',image:'https://example.invalid/y',active:true,serviceId:'other-service'}],stock:[],kits:[]},structuredClone,e:String,id:()=>('photo'+(++seq)),publicHttps:v=>v,field:()=>'',check:()=>'',area:()=>'',select:()=>'',StudioRules:{parseRecipe:()=>[],number:Number,roundMoney:Number},StudioCloud:{uploadPublicPhoto:async f=>{uploads.push(f.name);return 'https://example.invalid/'+f.name}},compressPublicExample:async f=>f,document:{getElementById:()=>({files:[file1,file2]})},form:(title,fields,handler)=>modalHandler=handler,masterCommit:async d=>saved.push(d),portalApprovalOptions:[['always','Manual'],['new','Novas'],['automatic','Automático']]};
 sc.archiveRows=k=>sc.state[k];sc.activeRows=k=>sc.state[k];sc.isArchived=()=>false;sc.serviceReviewMode=s=>s.reviewMode||s.approvalMode||"automatic";sc.money=String;vm.createContext(sc);vm.runInContext(take(app,'const serviceCategoryName=','const serviceSearchText='),sc);vm.runInContext(take(app,'function serviceForm(','const packageState='),sc);vm.runInContext("serviceForm('s')",sc);
 await modalHandler({serviceType:'primary',name:'Básica',cat:'Manutenção',description:'Gel branco',approvalMode:'automatic',price:'100',duration:'60',maintenance:'21',max:'0',replace:'',kit:'',repairStock:'',repairConsumption:'0',recipe:'',active:'on',example0:'on'});
 assert.equal(saved[0].services[0].description,'Gel branco');assert.equal(saved[0].services[0].approvalMode,'automatic');assert.deepEqual(uploads,['one.jpg','two.jpg']);assert.equal(saved[0].gallery.filter(g=>g.serviceId==='s').length,3);assert.equal(saved[0].gallery.find(g=>g.id==='other').serviceId,'other-service');
 assert.equal(saved[0].services[0].subcat,'Histórico');
 sc.state=saved[0];sc.document.getElementById=()=>({files:[]});
 vm.runInContext("serviceForm('', 'Adicionais')",sc);
 await modalHandler({serviceType:'secondary',name:'Reposição de unha',cat:'Adicionais',description:'',approvalMode:'automatic',price:'15',duration:'10',addonMax:'10',allowedPrimary0:'on',active:'on',recipe:'',repairConsumption:'0'});
 const linked=saved[1].services.find(x=>x.addonOnly);
 assert.equal(linked.addonMax,10);assert.equal(linked.secondary,true);assert.equal(saved[1].services[0].allowedAddons[0],linked.id);
 sc.state=saved[1];vm.runInContext("serviceForm('"+linked.id+"')",sc);
 await modalHandler({serviceType:'secondary',name:linked.name,cat:'Adicionais',description:'',approvalMode:'automatic',price:'15',duration:'10',addonMax:'10',active:'on',recipe:'',repairConsumption:'0'});
 assert.equal(saved[2].services[0].allowedAddons.length,0);
 vm.runInContext(take(app,'function receiptAppointmentDetail(','function receiptNew('),sc);
 assert.match(vm.runInContext("receiptAppointmentDetail({addons:[{name:'Reposição',qty:3,unitPrice:15}]})",sc),/Reposição × 3 \(45\)/);
 // Exercise the exact customer form callbacks using controlled DOM and RPC fixtures.
 const mainData={service:'s',date:'2026-12-28',period:'any',wait_note:'Outro dia',extra_date:['2026-12-30']},requestData={time:'09:00'}, booking={elements:{service:{value:'s'},period:{value:'any'}},reportValidity:()=>true,addEventListener(){}},request={},join={},slots={innerHTML:'',querySelector:()=>request},rpcCalls=[];
 const cc={root:{querySelector:s=>({'#customer-booking':booking,'#wait-join':join,'#wait-add-date':null,'#wait-date-list':null,'#wait-exact':{},'#wait-add-time':null,'#wait-time-list':null,'#customer-slots':slots,'#customer-request':request}[s])},catalog:{wait_open:true,today:'2026-12-24'},selectedInspiration:'g',quote:null,FormData:class{constructor(f){this.d=f===booking?mainData:requestData}get(k){return this.d[k]??null}getAll(k){return Array.isArray(this.d[k])?this.d[k]:this.d[k]?[this.d[k]]:[]}},api:{rpc:async(action,args)=>{rpcCalls.push({action,args});return action==='slots'?{price:100,duration:60,slots:['09:00']}:action==='request'?{confirmed:true}:{status:'Aguardando'}}},lock:(f,cb)=>cb(),refreshCustomerHistory:async()=>{},msg:()=>{},e:String,money:String,date:String,renderServiceExamples:()=>{},customerAddonSelection:()=>[],bookingRepairUnconfigured:()=>false};
 vm.createContext(cc);vm.runInContext(take(customer,'   const f=root.querySelector("#customer-booking");\n   if(f){','   try{await loadOverview()}'),cc);
 // Onsubmit is synchronous scheduling in the real code. Await mock promises by allowing queued microtasks.
 booking.onsubmit({preventDefault(){}});await new Promise(r=>setImmediate(r));request.onsubmit({preventDefault(){}});await new Promise(r=>setImmediate(r));
 assert.equal(rpcCalls.find(c=>c.action==='request').args.inspiration_id,'g');
 join.onclick();await new Promise(r=>setImmediate(r));const wait=rpcCalls.find(c=>c.action==='wait_join').args;assert.deepEqual(Array.from(wait.desired_dates),['2026-12-28','2026-12-30']);assert.equal(wait.note,'Outro dia');assert.equal(wait.inspiration_id,'g');
 console.log('PASS: admin offer date, attaching two photos + linked existing photo, service metadata, portal booking and waitlist RPC payloads');
})().catch(e=>{console.error(e);process.exitCode=1});
