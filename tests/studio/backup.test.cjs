"use strict";
const {test}=require("node:test");
const assert=require("node:assert/strict");
const fs=require("node:fs"),vm=require("node:vm"),path=require("node:path");
const {webcrypto}=require("node:crypto");
const ctx={window:{},crypto:webcrypto,TextEncoder,TextDecoder,Uint8Array,btoa,atob,Date,JSON,Error,Number,Array};
vm.runInNewContext(fs.readFileSync(path.join(__dirname,"../../client/public/studio/backup.js"),"utf8"),ctx);
const backup=ctx.window.StudioBackup;
const snapshot={source:"cloud",version:13,payload:{clients:[{name:"Cliente fictícia"}],appointments:[],services:[],stock:[],ledger:[],settings:{studio:"Teste"}}};
const pass="senha-exclusiva-apenas-para-teste";
test("backup criptografado faz round trip e mantém os dados fora do texto do arquivo",async()=>{
 const envelope=await backup.encrypt(snapshot,pass);
 assert.ok(!envelope.includes("Cliente fictícia"));
 assert.ok(!envelope.includes(pass));
 const parsed=JSON.parse(envelope);
 assert.equal(parsed.cipher,"AES-256-GCM");
 assert.equal(parsed.iterations,600000);
 const record=await backup.decrypt(envelope,pass);
 assert.deepEqual(JSON.parse(JSON.stringify(record.payload)),snapshot.payload);
 assert.equal(record.version,13);
 const second=JSON.parse(await backup.encrypt(snapshot,pass));
 assert.notEqual(parsed.salt,second.salt);
 assert.notEqual(parsed.iv,second.iv);
 assert.notEqual(parsed.ciphertext,second.ciphertext);
});
test("senha errada ou adulteração não permitem ler backup",async()=>{
 const envelope=await backup.encrypt(snapshot,pass);
 await assert.rejects(backup.decrypt(envelope,"senha-incorreta-nao-real"),/Senha incorreta ou arquivo corrompido/);
 const edited=JSON.parse(envelope),bytes=Buffer.from(edited.ciphertext,"base64");
 bytes[0]^=1;edited.ciphertext=bytes.toString("base64");
 await assert.rejects(backup.decrypt(JSON.stringify(edited),pass),/Senha incorreta ou arquivo corrompido/);
 edited.iterations=1;
 await assert.rejects(backup.decrypt(JSON.stringify(edited),pass),/Formato de backup não reconhecido/);
});
test("senhas curtas e conteúdo sem coleções são rejeitados",async()=>{
 await assert.rejects(backup.encrypt(snapshot,"curta"),/pelo menos 16/);
 await assert.rejects(backup.encrypt({...snapshot,payload:{}},pass),/não corresponde/);
});
test("cópias de alterações não sincronizadas não se apresentam como backup do servidor",async()=>{
 const local={...snapshot,source:"unsynced",version:null};
 const record=await backup.decrypt(await backup.encrypt(local,pass),pass);
 assert.equal(record.source,"unsynced");
 assert.equal(record.version,null);
 await assert.rejects(backup.encrypt({...local,version:13},pass),/não corresponde/);
});
