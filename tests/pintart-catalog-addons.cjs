const assert=require('node:assert/strict');
const R=require('../client/public/studio/rules.js');
const state={clients:[{id:'c',name:'Cliente',notes:''}],services:[
{id:'m',name:'Manutenção',cat:'Alongamento',subcat:'Manutenção',price:100,duration:60,active:true,allowedAddons:['r','k']},
{id:'a',name:'Aplicação',cat:'Alongamento',subcat:'Aplicação',price:200,duration:100,active:true},
{id:'r',name:'Reposição',price:15,duration:10,active:true,addonOnly:true,addonMax:10},
{id:'k',name:'Cantos',price:5,duration:5,active:true,addonOnly:true,addonMax:3},
{id:'x',name:'Outro',price:30,duration:30,active:true,addonOnly:true,addonMax:1}
],revisions:[{service:'r',date:'2026-12-25',price:18}]};
let q=R.bookingQuote(state,'c','m','2026-12-26',0,[{id:'r',qty:3},{id:'k',qty:2}]);
assert.equal(q.price,164); assert.equal(q.duration,100); assert.deepEqual(q.addons.map(z=>z.id),['k','r']);
assert.deepEqual(R.bookingQuote(state,'c','m','2026-12-24',0),{price:100,duration:60});
for(const [sid,selection] of [['m',[{id:'r',qty:11}]],['m',[{id:'r',qty:1.5}]],['m',[{id:'a',qty:1}]],['m',[{id:'r',qty:1},{id:'r',qty:1}]],['m',[{id:'x',qty:1}]],['r',[]]])assert.throws(()=>R.bookingQuote(state,'c',sid,'2026-12-26',0,selection));
assert.equal(R.bookingQuote(state,'c','a','2026-12-26',0,[{id:'r',qty:1}]).price,218);
state.services[2].active=false;assert.throws(()=>R.bookingQuote(state,'c','m','2026-12-26',0,[{id:'r',qty:1}]));
console.log('PASS: totals, date price, canonical order, compatibility, quantity, duplicates, inactive, historical base.');
