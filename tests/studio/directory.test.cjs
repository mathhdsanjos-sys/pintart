"use strict";
const {test}=require("node:test"),assert=require("node:assert/strict"),fs=require("node:fs"),path=require("node:path");
const load=name=>fs.readFileSync(path.join(__dirname,"../../client/public/studio",name),"utf8");
const {StudioDirectory:D,StudioRules:R}=new Function(load("rules.js")+"\n"+load("directory.js")+"\nreturn {StudioDirectory,StudioRules};")();
const today="2026-12-20",state=()=>({suppliers:[{id:"a",name:"A"},{id:"b",name:"B"},{id:"c",name:"C",active:false}],stock:[{id:"p",name:"Gel",pack:10,measure:"g",supplier:"a",cost:10,sealed:0,open:0,usage:1,trackPackages:true}],ledger:[],movements:[],stockPackages:[],shopping:{},supplierQuotes:[]});
test("cotações incluem frete rateado, mesma embalagem e validade; não alteram estoques",()=>{
 const s=state(),make=(supplier,id,extra={})=>D.quote(s,{supplier,product:"p",date:today,qty:2,price:10,freight:0,...extra},id,today);
 s.supplierQuotes=[make("a","a",{freight:10}),make("b","b",{price:12})];
 assert.deepEqual(D.comparison(s,"p",today).map(x=>x.supplier),["b","a"]);
 assert.equal(D.perPack(s.supplierQuotes[0]),15);
 assert.equal(s.stock[0].sealed,0);assert.equal(s.ledger.length,0);
 assert.throws(()=>make("a","dup"),/Já existe/);
 assert.throws(()=>make("c","c"),/ativo/);
 s.supplierQuotes[0].validUntil="2026-12-19";assert.equal(D.comparison(s,"p",today).length,1);
 s.stock[0].pack=20;assert.equal(D.comparison(s,"p",today).length,0);
});
test("compra atribui fornecedor real, preserva preferencial e integra lote/caixa",()=>{
 const s=state();let n=0;
 const r=R.registerPurchase(s,{product:"p",supplier:"b",qty:2,total:40,date:today},{id:()=>String(++n),method:"Pix",today});
 assert.equal(r.stock[0].supplier,"a");assert.equal(r.movements[0].supplierId,"b");
 assert.equal(r.stockPackages[0].supplier,"b");assert.equal(r.ledger[0].amount,40);
 assert.equal(D.purchases(r)[0].supplier.id,"b");
 assert.throws(()=>R.registerPurchase(s,{product:"p",supplier:"c",qty:2,total:40,date:today},{id:()=>String(++n),method:"Pix",today}),/ativo/);
});
test("WhatsApp somente para número válido; site exige HTTPS",()=>{
 assert.equal(D.whatsapp({phone:"+55 47 99999-9999"}),"https://wa.me/5547999999999");
 assert.equal(D.whatsapp({phone:"javascript:alert(1)"}),"");
 assert.throws(()=>D.supplier({name:"Fornecedor",cat:"Materiais",website:"javascript:alert(1)",active:"Ativo"}),/HTTPS/);
});
