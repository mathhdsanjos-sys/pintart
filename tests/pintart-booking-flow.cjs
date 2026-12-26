const {test}=require('node:test'),assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm');
const source=fs.readFileSync(require('node:path').join(__dirname,'../client/public/studio/cliente.js'),'utf8');
const from=(a,b)=>source.slice(source.indexOf(a),source.indexOf(b,source.indexOf(a)+a.length));
function setup({months=['2027-01'],result={slots:['07:00','08:30'],price:120,duration:60},fresh=months,wait=true,fail=false}={}){
 const calls=[],state={time:'08:30'},status={textContent:''},waitPanel={hidden:true,disabled:true},form={
   elements:{service:{value:'m'},date:{value:'2027-01-22'},category:{value:'c'}},
   querySelector:()=>null,querySelectorAll:()=>[],checkValidity:()=>true,reportValidity:()=>true,isConnected:true,addEventListener:()=>{}
 };
 const request={querySelector:()=>null,querySelectorAll:()=>[],isConnected:true};
 const slots={innerHTML:'',querySelector:()=>null};
 const root={querySelector(s){return ({'#customer-booking':form,'#wait-alternative':waitPanel,'#booking-status':status,'#customer-slots':slots,'#customer-request':slots.innerHTML.includes('id="customer-request"')?request:null})[s]||null},querySelectorAll:()=>[]};
 let pending;
 const ctx={root,catalog:{open_months:[...months],wait_open:wait},busy:false,quote:null,selectedInspiration:null,
   api:{hasSession:()=>true,rpc:async(action,args)=>{calls.push([action,args]);if(action==='catalog')return {open_months:fresh};if(action==='slots'){if(fail)throw Error('Falha na consulta');return result}if(action==='request')return {confirmed:true}}},
   FormData:class{constructor(f){this.f=f}get(k){return this.f===form?(form.elements[k]?.value||null):k==='time'?state.time:null}},
   lock:(f,fn)=>{pending=fn()},msg:()=>{},e:String,date:v=>String(v).split('-').reverse().join('/'),money:v=>String(v),
   setInterval:()=>1,clearInterval:()=>{},setTimeout:()=>1,clearTimeout:()=>{},document:{hidden:false},refreshCustomerHistory:async()=>{}};
 vm.createContext(ctx);vm.runInContext(from(' function bookingMonthClosed(',' const normalizedServiceText=')+from(' function bookingRepairUnconfigured(',' function renderBookingAddons()'),ctx);
 const start=source.lastIndexOf('   const f=root.querySelector("#customer-booking");');
 const end=source.indexOf('\n   try{await loadOverview()}',start);
 vm.runInContext(source.slice(start,end),ctx);
 return {form,request,slots,status,waitPanel,calls,ctx,async submit(){form.onsubmit({preventDefault(){}});await pending},async confirm(){request.onsubmit({preventDefault(){}});await pending}};
}
test('22/01/2027: no inspiration or addon required; available slot can be confirmed',async()=>{
 const x=setup();await x.submit();assert.match(x.slots.innerHTML,/08:30/);assert.match(x.status.textContent,/2 horários disponíveis/);assert.equal(x.waitPanel.hidden,true);
 assert.deepEqual(JSON.parse(JSON.stringify(x.calls[0])),['slots',{service_id:'m',date:'2027-01-22',addons:[],reminder_ack:false}]);
 await x.confirm();assert.equal(x.calls.at(-1)[0],'request');assert.equal(x.calls.at(-1)[1].time,'08:30');assert.equal(x.calls.at(-1)[1].inspiration_id,null);assert.match(x.status.textContent,/Agendamento confirmado/);
});
test('zero availability shows waitlist; one slot hides it',async()=>{
 const a=setup({result:{slots:[],price:120,duration:60}});await a.submit();assert.equal(a.waitPanel.hidden,false);assert.equal(a.waitPanel.disabled,false);
 const b=setup({result:{slots:['07:00'],price:120,duration:60}});await b.submit();assert.equal(b.waitPanel.hidden,true);assert.equal(b.waitPanel.disabled,true);
});
test('closed month, priority restriction, malformed or failed lookup never show waitlist',async()=>{
 for(const config of [{months:['2026-12'],fresh:['2026-12']},{result:{slots:[],priority_limited:true,release_date:'2027-01-20'}},{result:{}},{fail:true}]){
  const a=setup(config);await a.submit();assert.equal(a.waitPanel.hidden,true);assert.notEqual(a.status.textContent,'');assert.doesNotMatch(a.slots.innerHTML,/customer-request/);
 }
});
test('refresh catalog at lookup when administrator has released month after login',async()=>{
 const a=setup({months:['2026-12'],fresh:['2026-12','2027-01']});await a.submit();assert.equal(a.calls[0][0],'catalog');assert.equal(a.calls[1][0],'slots');assert.match(a.slots.innerHTML,/08:30/);
});
test('photos are illustrative; optional repair selection; empty queue history is hidden',()=>{
 const examples=from(' function renderServiceExamples()',' async function showPage()');
 assert.match(examples,/<details/);assert.match(examples,/<figure/);assert.doesNotMatch(examples,/data-example\]\/|aria-pressed|data-example="/);
 assert.match(source,/name="repair_needed" value="no" checked/);assert.doesNotMatch(source,/name="repair_needed"[^>]*required/);
 assert.match(source,/\(\(data\.waitlist\|\|\[\]\)\.length\?customerTopic\('wait-history'/);
});
