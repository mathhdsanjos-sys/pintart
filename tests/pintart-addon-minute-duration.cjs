const {test}=require('node:test'),assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm'),path=require('node:path');
const dir=path.resolve(__dirname,'../client/public/studio');
const R=require(path.join(dir,'rules.js')),source=fs.readFileSync(path.join(dir,'app.js'),'utf8');
const primary={id:'m',name:'Manutenção',cat:'Alongamento',duration:60,price:100,active:true,allowedAddons:['r']};
const addon={id:'r',name:'Reparo',cat:'Adicionais',duration:5,price:5,active:true,addonOnly:true,secondary:true,addonMax:10};
test('one, two and ten minutes are valid, whole positive minutes only',()=>{
 for(const n of [1,2,3,4,5,10,1440])assert.equal(R.serviceDuration(n,true),n);
 for(const n of [0,-1,1.5,1441,'',null])assert.throws(()=>R.serviceDuration(n,true));
 for(const n of [1,2,4])assert.throws(()=>R.serviceDuration(n,false));
 assert.equal(R.serviceDuration(5,false),5);
});
test('real booking totals preserve exact duration for multiple repairs',()=>{
 const state={clients:[{id:'c',notes:''}],services:[{...primary},{...addon}],revisions:[],settings:{days:'Segunda, Terça, Quarta, Quinta, Sexta',start:'07:00',end:'21:00'},appointments:[{id:'existing',date:'2027-01-22',time:'11:03',duration:60,status:'Confirmado'}]};
 for(const minutes of [1,2,10]){state.services[1].duration=minutes;const q=R.bookingQuote(state,'c','m','2027-01-22',0,[{id:'r',qty:3}]);assert.equal(q.duration,60+3*minutes);assert.equal(q.price,115);assert.equal(q.addons[0].unitDuration,minutes);}
 state.services[1].duration=1;
 const q=R.bookingQuote(state,'c','m','2027-01-22',0,[{id:'r',qty:3}]);
 assert.doesNotThrow(()=>R.checkSlot(state,{date:'2027-01-22',time:'10:00',duration:q.duration}));
 assert.throws(()=>R.checkSlot(state,{date:'2027-01-22',time:'10:01',duration:q.duration}),/Conflito/);
 assert.equal(R.bookingQuote(state,'c','m','2027-01-22',0,[]).duration,60);
});
test('admin form adjusts minimum on type switch and saves exact 1, 2, 10 minutes',async()=>{
 let handler,html,listener,saved;
 const picker={value:'secondary',addEventListener:(event,fn)=>{listener=fn}},input={min:'5',step:'5'};
 const context={state:{services:[primary,addon],appointments:[],gallery:[]},StudioRules:R,structuredClone,
  archiveRows:()=>[],isArchived:()=>false,activeRows:k=>k==='services'?[primary,addon]:[],serviceCategoryNames:()=>['Adicionais'],publicHttps:()=>null,
  e:String,money:String,portalApprovalOptions:[['automatic','Automática']],serviceReviewMode:()=> 'automatic',
  field:(name,label,value,type,attrs)=>'<input name="'+name+'" '+attrs+'>',select:()=>'',check:()=>'',area:()=>'',id:()=> 'new',notify:()=>{},
  form:(title,body,fn)=>{html=body;handler=fn},masterCommit:async draft=>{saved=draft},
  document:{getElementById:id=>id==='f_serviceType'?picker:id==='f_duration'?input:null,querySelectorAll:()=>[]}};
 vm.createContext(context);const start=source.indexOf('function serviceForm('),end=source.indexOf('const packageState=',start);vm.runInContext(source.slice(start,end),context);vm.runInContext('serviceForm("r")',context);
 assert.match(html,/name="duration" min="1" max="1440" step="1"/);assert.equal(input.min,'1');assert.equal(input.step,'1');
 picker.value='primary';listener();assert.equal(input.min,'5');picker.value='secondary';listener();assert.equal(input.min,'1');
 const v={name:'Reparo',cat:'Adicionais',price:5,serviceType:'secondary',description:'',approvalMode:'automatic',recipe:'',repairConsumption:0,repairStock:'',kit:'',maintenance:0,max:0,replace:'',active:true,addonMax:10,allowedPrimary0:true};
 for(const duration of [1,2,10]){await handler({...v,duration});assert.equal(saved.services.find(x=>x.id==='r').duration,duration);assert.equal(saved.services.find(x=>x.id==='m').duration,60);assert.deepEqual(saved.services.find(x=>x.id==='m').allowedAddons,['r']);}
 for(const duration of [0,1.5])await assert.rejects(()=>handler({...v,duration}));
});
