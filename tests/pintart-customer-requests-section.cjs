const {test}=require('node:test'),assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm'),path=require('node:path');
const dir=path.resolve(__dirname,'../client/public/studio'),source=fs.readFileSync(path.join(dir,'cliente.js'),'utf8'),css=fs.readFileSync(path.join(dir,'cliente.css'),'utf8');
const take=(a,b)=>source.slice(source.indexOf(a),source.indexOf(b,source.indexOf(a)+a.length));
const ctx={e:v=>String(v??''),money:n=>String(n),date:d=>String(d)};vm.createContext(ctx);
vm.runInContext(take(' function record(',' const waitPeriod=')+take(' function customerRequestsSection(',' async function refreshCustomerHistory()'),ctx);
test('requests have an independent semantic section with visible heading and status',()=>{
 ctx.rows=[{id:'r1',service:'Reparo',date:'2027-01-22',time:'10:00',price:20,status:'Solicitado'},{id:'r2',service:'Manutenção',date:'2027-01-22',time:'12:00',price:100,status:'Aprovado'}];
 const html=vm.runInContext('customerRequestsSection(rows)',ctx);
 assert.match(html,/<section class="customer-requests-section" aria-labelledby="customer-requests-title">/);
 assert.match(html,/<h2 id="customer-requests-title">Minhas solicitações<\/h2>/);
 assert.match(html,/data-cancel="r1"/);assert.match(html,/Aprovado/);assert.doesNotMatch(html,/data-pay|data-reschedule|data-detail/);
 assert.equal((html.match(/<article/g)||[]).length,2);
});
test('empty requests still have independent heading; appointment history stays separate',()=>{
 ctx.rows=[];const html=vm.runInContext('customerRequestsSection(rows)',ctx);
 assert.match(html,/Nenhuma solicitação registrada/);
 assert.match(source,/Meus atendimentos[\s\S]*?customerRequestsSection\(data\.requests\)/);
 assert.match(css,/\.customer-requests-section\{margin:28px/);
 assert.match(css,/\.customer-requests-heading\{[^}]*background:var\(--pt-navy/);
 assert.match(css,/@media\(max-width:540px\)\{\s*#customer-app \.customer-requests-section/);
});
