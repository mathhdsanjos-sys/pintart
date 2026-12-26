const {test}=require('node:test'),assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm'),path=require('node:path');
const studio=path.resolve(__dirname,'../client/public/studio');
const admin=fs.readFileSync(path.join(studio,'app.js'),'utf8'),client=fs.readFileSync(path.join(studio,'cliente.js'),'utf8'),sql=fs.readFileSync(path.resolve(__dirname,'../supabase/patches/pintart-personalized-quotes.sql'),'utf8');
const section=(s,a,b)=>s.slice(s.indexOf(a),s.indexOf(b,s.indexOf(a)+a.length));const copy=x=>JSON.parse(JSON.stringify(x));
const q={id:'48fe1ad2-deb0-442f-b98f-b17cf05d710d',title:'Francesa cromada',service_id:'s',service_name:'Manutenção de blindagem',base_price:100,extra_price:25,extra_minutes:20,total_price:155,duration_minutes:95,valid_until:'2027-01-05',status:'offered',addons:[{id:'d',qty:1,name:'Pó cromado',unitPrice:30,unitDuration:15}],note:'Versão adaptada da inspiração.'};
test('WhatsApp contém composição, valor, tempo e link individual; sem e-mail',()=>{
 const ctx=vm.createContext({money:v=>'R$ '+Number(v).toFixed(2),fmt:String,normalizePhone:x=>x,state:{settings:{studio:'Pintart'}},officialCustomerPortal:'https://pintart.invalid/studio/cliente.html',q});
 vm.runInContext(section(admin,'function inspirationBudgetMessage(','function inspirationBudgetSummary('),ctx);
 const url=vm.runInContext('inspirationBudgetLink(q,{name:"Cliente Teste",phone:"+5547999999999",consent:true})',ctx);
 const u=new URL(url),msg=u.searchParams.get('text');
 assert.equal(u.pathname,'/5547999999999');assert.match(msg,/R\$ 155\.00/);assert.match(msg,/95 min/);assert.match(msg,/Pó cromado/);assert.match(msg,/2027-01-05/);assert.match(msg,new RegExp(q.id));assert.doesNotMatch(msg,/mailto|@/);
 assert.equal(vm.runInContext('inspirationBudgetLink(q,{name:"Cliente",phone:"+5547999999999",consent:false})',ctx),'');
});
test('orçamento apresenta preço fixo, acréscimo e prazo',()=>{
 const ctx=vm.createContext({e:String,money:v=>'R$ '+Number(v).toFixed(2),date:String,q});
 vm.runInContext(section(client,' function personalQuoteMarkup(',' async function personalQuotePage('),ctx);
 const html=vm.runInContext('personalQuoteMarkup(q)',ctx);
 assert.match(html,/R\$ 155\.00/);assert.match(html,/95 min/);assert.match(html,/Complexidade adicional/);assert.match(html,/Pó cromado/);
});
function fixture(initial='offered'){
 let pending,stored={...q,status:initial},calls=[],nodes=new Map(),errors=[];
 const mk=(extra={})=>({innerHTML:'',onclick:null,querySelectorAll:()=>[],querySelector:()=>null,...extra});
 const accept=mk({dataset:{decision:'accepted'}}),decline=mk({dataset:{decision:'declined'}}),decisions=mk({querySelectorAll:()=>[accept,decline]});
 const search=mk({values:{date:'2027-01-02',reminder_ack:'true'}}),book=mk({values:{time:'08:00'}}),slots=mk({querySelector:()=>book}),leave=mk();
 const root=mk({querySelector:s=>s==='#quote-leave'?leave:s==='#quote-decision'&&stored.status==='offered'?decisions:s==='#quote-search'&&stored.status==='accepted'?search:s==='#quote-slots'&&stored.status==='accepted'?slots:null});
 const api={workspace:async(a,args)=>{calls.push([a,copy(args)]);if(a==='quote_decide')stored={...stored,status:args.decision};return copy(stored)},rpc:async(a,args)=>{calls.push([a,copy(args)]);if(a==='slots')return {price:155,duration:95,slots:['08:00']};if(a==='request'){stored={...stored,request_status:'Aprovado'};return{id:'request-1',confirmed:true}}}};
 const ctx=vm.createContext({root,api,personalQuoteKey:q.id,catalog:{today:'2026-12-25',services:[{id:'s',reminder:'Lembrete'}]},e:String,money:v=>String(v),date:String,busy:false,msg:s=>errors.push(s),confirm:()=>true,history:{replaceState(){}},location:{pathname:'/studio/cliente.html'},showPage:async()=>{},FormData:class{constructor(f){this.f=f}get(k){return this.f.values?.[k]||null}},lock:(f,fn)=>{pending=fn()}});
 vm.runInContext(section(client,' function personalQuoteMarkup(',' async function showPage('),ctx);
 return {ctx,root,accept,decline,search,book,slots,calls,errors,open:()=>vm.runInContext('personalQuotePage()',ctx),async click(b){b.onclick();await pending},async submit(f){f.onsubmit({preventDefault(){}});await pending}};
}
test('aceite seguido de consulta e confirmação transmite somente o preço e tempo da proposta',async()=>{
 const x=fixture();await x.open();assert.match(x.root.innerHTML,/Aceitar orçamento/);await x.click(x.accept);
 assert.match(x.root.innerHTML,/Ver horários disponíveis/);await x.submit(x.search);assert.match(x.slots.innerHTML,/155/);await x.submit(x.book);
 const req=x.calls.find(([a])=>a==='request')[1];assert.equal(req.quote_id,q.id);assert.equal(req.service_id,'s');assert.equal(req.price,155);assert.equal(req.duration,95);assert.equal(req.time,'08:00');assert.match(x.root.innerHTML,/Atendimento aprovado/);
});
test('recusa não consulta horários nem cria reserva',async()=>{
 const x=fixture();await x.open();await x.click(x.decline);
 assert.equal(x.calls.some(([a])=>a==='slots'||a==='request'),false);assert.match(x.root.innerHTML,/Recusado/);
});
test('guardas de banco: titularidade, validade, exclusividade, estado canônico e addons',()=>{
 assert.match(sql,/where id::text=args->>'id' and client_id=cid/);
 assert.match(sql,/q.valid_until<\(now\(\) at time zone 'America\/Sao_Paulo'\)::date/);
 assert.match(sql,/create unique index if not exists inspiration_quote_one_request/);
 assert.match(sql,/checked is distinct from q.addons/);
 assert.match(sql,/for update/);
 assert.match(sql,/inspiration_booking_quote\(prior,cid,r.service_id,r.appointment_date,r.inspiration_quote_id,r.id\)/);
 assert.match(sql,/revoke all on pintart_private.inspiration_quotes from public,anon,authenticated/);
 assert.match(sql,/and allow_publish/);
});
