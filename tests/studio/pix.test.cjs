"use strict";
const {test}=require("node:test"),assert=require("node:assert/strict");
const fs=require("node:fs"),path=require("node:path"),vm=require("node:vm");
const src=name=>fs.readFileSync(path.join(__dirname,"../../client/public/studio",name),"utf8");
const ctx={};vm.createContext(ctx);vm.runInContext(src("pix.js"),ctx);vm.runInContext(src("vendor/qrcode-generator-1.4.4.js"),ctx);
const P=ctx.StudioPix;
const sample={pixKey:"example@bank.invalid",name:"Estúdio Teste",city:"São Paulo",amount:25.10,txid:"SAMPLE123"};
const parse=(str)=>{const fields={};while(str.length){const tag=str.slice(0,2),len=Number(str.slice(2,4));assert.ok(str.length>=4+len);fields[tag]=str.slice(4,4+len);str=str.slice(4+len);}return fields;};
test("CRC-16/CCITT-FALSE coincide com vetor padrão e com exemplo de BR Code",()=>{
 assert.equal(P.crc16("123456789"),"29B1");
 assert.equal(P.crc16("00020126580014br.gov.bcb.pix0136123e4567-e12b-12d1-a456-4266554400005204000053039865802BR5913Fulano de Tal6008BRASILIA62070503***6304"),"1D3D");
});
test("BR Code estático contém os campos, valor exato, chave e identificador, com QR local",()=>{
 const out=P.build(sample),f=parse(out);
 assert.equal(f["00"],"01");assert.equal(f["53"],"986");assert.equal(f["54"],"25.10");assert.equal(f["58"],"BR");
 assert.equal(f["59"],"ESTUDIO TESTE");assert.equal(f["60"],"SAO PAULO");
 assert.equal(parse(f["26"])["01"],sample.pixKey);assert.equal(parse(f["62"])["05"],sample.txid);
 assert.equal(f["63"],P.crc16(out.slice(0,-4)));
 const qr=ctx.qrcode(0,"M");qr.addData(out);qr.make();assert.ok(qr.getModuleCount()>20);assert.match(qr.createDataURL(4,16),/^data:image\/gif;base64,/);
});
test("Pix rejeita campos e valores inválidos, aceita tipos válidos e arredonda o sinal",()=>{
 for(const pixKey of ["","malformed","123","11111111111","a@@example.com"])assert.throws(()=>P.build({...sample,pixKey}),/Chave Pix/);
 for(const amount of [0,-1,NaN,0.001])assert.throws(()=>P.build({...sample,amount}),/Valor Pix/);
 assert.throws(()=>P.build({...sample,txid:"a b"}),/Identificador/);
 assert.equal(P.key("+5547999999999"),"+5547999999999");
 assert.equal(P.key("123e4567-e12b-12d1-a456-426655440000"),"123e4567-e12b-12d1-a456-426655440000");
 assert.equal(P.signalAmount(99.99,25),25);assert.equal(P.txid("a-b-c","signal"),"SABC");
});
