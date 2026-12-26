const {test}=require('node:test'),assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm'),path=require('node:path');
const src=path.resolve(__dirname,'../client/public/studio');
const client=fs.readFileSync(path.join(src,'cliente.js'),'utf8'),admin=fs.readFileSync(path.join(src,'app.js'),'utf8');
const cut=(s,a,b)=>s.slice(s.indexOf(a),s.indexOf(b,s.indexOf(a)+a.length));
const services=[
 {id:'a',name:'Alongamento',category:'Alongamento',price:230,duration:90,addons:[{id:'chrome',name:'Pó cromado',price:30,duration:15,max_qty:1},{id:'repair',name:'Reposição de unha',price:10,duration:10,max_qty:10},{id:'other',name:'Decoração diferente',price:50,duration:20,max_qty:1}]},
 {id:'m',name:'Manutenção até 28 dias',category:'Alongamento',price:160,duration:70,maximum_days:28,addons:[{id:'chrome',name:'Pó cromado',price:30,duration:15,max_qty:1},{id:'repair',name:'Reposição de unha',price:10,duration:10,max_qty:10}]}
];
const variants=[{serviceId:'a',fixed:[{id:'chrome',qty:1}],repairs:['repair']},{serviceId:'m',fixed:[{id:'chrome',qty:1}],repairs:['repair']}];
const photo={id:'i',kind:'studio',title:'Cromado',category:'Alongamento',caption:'Foto exemplo\nValor total = R$ 230,00',service_id:'a',variants};
const copy=x=>JSON.parse(JSON.stringify(x));
function ctx(){
 const target={innerHTML:'',querySelector:()=>null},total={innerHTML:''},form={elements:{service:{value:'a'}},querySelectorAll:()=>[{disabled:false,dataset:{customerAddon:'chrome'},value:'1'},{disabled:false,dataset:{customerAddon:'repair'},value:'3'}]};
 const c=vm.createContext({catalog:{services,open:true,content:{}},publicServices:()=>services,root:{querySelector:s=>s==='#customer-booking'?form:s==='#booking-addons'?target:s==='#booking-addon-total'?total:null},selectedEditorial:{variants},safeHttps:()=>true,e:String,money:n=>'R$ '+Number(n).toFixed(2).replace('.',','),publicImage:()=>'<img alt="Foto">',msg:()=>{}});
 vm.runInContext(cut(client,' function inspirationVariants(',' function syncInspirationFields(')+cut(client,' function inspirationService(',' function startInspirationBooking(')+cut(client,' const favoriteKey=',' async function compactReference(')+cut(client,' function customerAddonSelection(',' function renderServiceExamples('),c);
 return {c,form,target,total,run:(s)=>vm.runInContext(s,c)};
}
test('ficha permite o mesmo adicional em aplicação e manutenção, com preço e tempo específicos',()=>{
 const x=ctx();x.c.photo=photo;
 assert.equal(x.run('inspirationVariants(photo).length'),2);
 assert.equal(x.run('inspirationEstimate(photo.variants[0]).price'),260);
 assert.equal(x.run('inspirationEstimate(photo.variants[0]).duration'),105);
 assert.equal(x.run('inspirationEstimate(photo.variants[1]).price'),190);
 assert.equal(x.run('inspirationEstimate(photo.variants[1]).duration'),85);
});
test('álbum mostra total sem reparos e não repete preço manual obsoleto',()=>{
 const x=ctx();x.c.photo=photo;
 const html=x.run('inspirationMarkup({studio:[photo]})');
 assert.match(html,/R\$ 260,00/);assert.match(html,/105 min/);assert.match(html,/R\$ 190,00/);assert.doesNotMatch(html,/R\$ 230,00/);assert.match(html,/Repor|Reposição e reparos não inclusos/);
 assert.match(html,/inspiration-album/);
});
test('decoração fica fixa e somente reparo está disponível para escolha',()=>{
 const x=ctx();x.run('renderBookingAddons()');
 assert.match(x.target.innerHTML,/type="hidden" data-customer-addon="chrome" value="1"/);
 assert.match(x.target.innerHTML,/data-customer-addon="repair"/);
 assert.doesNotMatch(x.target.innerHTML,/data-customer-addon="other"/);
 assert.deepEqual(copy(x.run('customerAddonSelection(root.querySelector("#customer-booking"))')),[{id:'chrome',qty:1},{id:'repair',qty:3}]);
 assert.match(x.total.innerHTML,/R\$ 290,00/);assert.match(x.total.innerHTML,/135 min/);
});
test('fichas incompatíveis, adicionais removidos e fotos legadas não são reserváveis pelo álbum',()=>{
 const x=ctx();x.c.photo={...photo,variants:[{serviceId:'a',fixed:[{id:'missing',qty:1}],repairs:[]},{serviceId:'m',fixed:[{id:'chrome',qty:1}],repairs:['chrome']}]};
 assert.equal(x.run('inspirationVariants(photo).length'),0);
 assert.match(x.run('inspirationMarkup({studio:[photo]})'),/data-book-inspiration="i" data-book-kind="studio" disabled/);
 x.c.photo={...photo,variants:undefined};
 assert.match(x.run('inspirationMarkup({studio:[photo]})'),/Ficha técnica ainda não disponível/);
});
test('admin grava IDs e quantidades por variante e rejeita decoração simultaneamente fixa e reparo',()=>{
 const state={services:services.map(s=>({...s,active:true,allowedAddons:s.addons.map(a=>a.id)})).concat([{id:'chrome',name:'Pó cromado',active:true,addonOnly:true,price:30,duration:15,addonMax:1},{id:'repair',name:'Reposição de unha',active:true,addonOnly:true,price:10,duration:10,addonMax:10},{id:'other',name:'Outra',active:true,addonOnly:true,price:50,duration:20,addonMax:1}]),revisions:[]};
 const c=vm.createContext({state,activeRows:()=>state.services,today:'2026-12-25'});
 c.window=c;vm.runInContext(fs.readFileSync(path.join(src,'rules.js'),'utf8'),c);
 vm.runInContext(cut(admin,'function readInspirationSheet(','function bindInspirationSheet('),c);
 c.val={'iv_0':'on','iv_fixed_0_0':'1','iv_repair_0_1':'on','iv_1':'on','iv_fixed_1_0':'1','iv_repair_1_1':'on'};
 assert.deepEqual(copy(vm.runInContext('readInspirationSheet(val,state)',c)),variants);
 c.val.iv_repair_0_0='on';
 assert.throws(()=>vm.runInContext('readInspirationSheet(val,state)',c),/não pode ser incluso/);
});
