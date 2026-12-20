"use strict";
// Offline recovery utility for authorized operators. It does not connect to Supabase.
const fs=require("node:fs/promises"),path=require("node:path"),vm=require("node:vm");
const {webcrypto}=require("node:crypto"),{createInterface}=require("node:readline"),{Writable}=require("node:stream");
async function secret(){
 if(!process.stdin.isTTY||!process.stderr.isTTY)throw Error("Execute em um terminal interativo privado. A senha não deve ser passada como argumento.");
 process.stderr.write("Senha do backup (não será exibida): ");
 const silent=new Writable({write(_chunk,_encoding,callback){callback()}});
 const rl=createInterface({input:process.stdin,output:silent,terminal:true});
 try{return await new Promise((resolve,reject)=>{
  rl.once("SIGINT",()=>{rl.close();reject(Error("Operação cancelada."))});
  rl.question("",resolve);
 })}finally{rl.close();process.stderr.write("\n")}
}
async function main(){
 const [input,output,...extra]=process.argv.slice(2);
 if(!input||!output||extra.length)throw Error("Uso: node scripts/pintart-backup-recover.cjs arquivo.pintart copia-recuperada.json");
 const source=await fs.readFile(path.join(__dirname,"../client/public/studio/backup.js"),"utf8");
 const ctx={window:{},crypto:webcrypto,TextEncoder,TextDecoder,Uint8Array,btoa,atob,Date,JSON,Error,Number,Array};
 vm.runInNewContext(source,ctx);
 const backup=ctx.window.StudioBackup;
 const stat=await fs.stat(input);
 if(!stat.isFile()||stat.size>backup.maxFileBytes)throw Error("Arquivo inválido ou muito grande.");
 const record=await backup.decrypt(await fs.readFile(input,"utf8"),await secret());
 await fs.writeFile(output,JSON.stringify(record,null,2),{flag:"wx",mode:0o600});
 console.log("Cópia recuperada localmente. Nenhum dado foi enviado ou alterado no banco.");
 console.log("ATENÇÃO: o arquivo de saída contém dados sem criptografia. Mantenha-o privado e elimine-o após a recuperação.");
}
main().catch(err=>{console.error(err.message);process.exitCode=1});
