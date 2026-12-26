const {test}=require('node:test'),assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm'),path=require('node:path');
const dir=path.resolve(__dirname,'../client/public/studio'),source=fs.readFileSync(path.join(dir,'cliente.js'),'utf8'),css=fs.readFileSync(path.join(dir,'cliente.css'),'utf8'),adminCSS=fs.readFileSync(path.join(dir,'design-system.css'),'utf8');
const take=(a,b)=>source.slice(source.indexOf(a),source.indexOf(b,source.indexOf(a)+a.length));
const ctx={e:s=>String(s??''),catalog:{services:[{id:'s1',name:'Alongamento',photos:[]}],open:true,today:'2026-12-25'},favoriteKey:x=>x.kind+':'+x.id,publicImage:()=>'<img alt="Foto">',publicServices:()=>[1],inspirationCategory:'Alongamento',categoryOf:()=> 'Alongamento',inspirationServices:x=>x.kind==='studio'?[{id:'s1',name:'Alongamento'}]:[],inspirationService:()=>({name:'Alongamento'}),inspirationPackage:()=>({items:[],price:230,duration:90}),money:n=>'R$ '+n,safeHttps:x=>x};
ctx.window={PintartPhone:require(path.join(dir,"phone.js"))};
vm.createContext(ctx);
vm.runInContext(take(' function customerTopic(',' function customerRequestsSection(')+take(' function inspirationMarkup(data)',' async function compactReference(')+take(' function profileMarkup(',' async function loadProfile(')+take(' function studioContent(',' function productContent('),ctx);
const sections=html=>[...html.matchAll(/<section class="customer-topic(?: customer-topic-primary)?" aria-labelledby="(topic-[^"]+)">[\s\S]*?<\/section>/g)].map(m=>({id:m[1],html:m[0]}));
test('album, favorites, private photos and attachment are distinct labelled topics with existing actions',()=>{
 ctx.data={studio:[{id:'a',kind:'studio',title:'Foto de alongamento'}],favorites:[{id:'a',kind:'studio'}],uploads:[{id:'b',kind:'upload',title:'Minha foto'}]};
 const markup=vm.runInContext('inspirationMarkup(data)',ctx),blocks=sections(markup);
 assert.deepEqual(blocks.map(x=>x.id),['topic-inspiration-album','topic-saved-references','topic-private-photos','topic-attach-reference']);
 for(const b of blocks)assert.ok(b.html.includes('id="'+b.id+'"'));
 assert.match(blocks[0].html,/data-inspiration-refresh/);assert.match(blocks[0].html,/data-book-inspiration="a"/);
 assert.match(blocks[1].html,/Minhas referências salvas/);assert.match(blocks[1].html,/data-favorite-id="a"/);
 assert.match(blocks[2].html,/Minhas fotos/);assert.match(blocks[2].html,/data-delete-upload="b"/);
 assert.match(blocks[3].html,/id="inspiration-upload"/);assert.match(blocks[3].html,/name="allow_publish"/);
 assert.equal((markup.match(/id="inspiration-upload"/g)||[]).length,1);
});
test('empty states remain in separate sections and profile fields stay in their original form',()=>{
 ctx.data={};const blocks=sections(vm.runInContext('inspirationMarkup(data)',ctx));
 assert.match(blocks[0].html,/Selecione a modalidade/);assert.match(blocks[1].html,/Salve as inspirações/);assert.match(blocks[2].html,/Nenhuma foto anexada/);
 const profile=vm.runInContext('profileMarkup({})',ctx);
 assert.match(profile,/<form id="personal-profile">[\s\S]*topic-emergency-contact[\s\S]*name="emergency_phone"[\s\S]*Salvar meu perfil<\/button><\/form>/);
 const about=vm.runInContext('studioContent({additional:"Informação",media:[{type:"courses",title:"Curso"}]})',ctx);
 assert.match(about,/topic-studio-additional/);assert.match(about,/topic-studio-courses/);
});
test('history remains conditional and topic styling covers mobile and admin',()=>{
 assert.match(source,/\(\(data\.waitlist\|\|\[\]\)\.length\?customerTopic\('wait-history'/);
 for(const id of ['appointments','changes','cashback-history','special-history'])assert.ok(source.includes("customerTopic('"+id+"'"));
 assert.match(css,/\.customer-topic\{[^}]*margin:26px/);
 assert.match(css,/\.customer-topic-heading\{[^}]*background:#f5eee8/);
 assert.match(css,/@media\(max-width:540px\)\{\s*#customer-app \.customer-topic\{/);
 assert.match(css,/minmax\(min\(100%,180px\),1fr\)/);
 assert.match(adminCSS,/#app \.content \.panel > \.panel-head\{[^}]*border-bottom/);
});
