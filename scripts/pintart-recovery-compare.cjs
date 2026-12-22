"use strict";
const fs=require("node:fs");
const groups=["relations","columns","constraints","indexes","triggers","functions","policies","grants","extensions"];
const counters=["auth_users","auth_mfa_factors","storage_buckets","storage_objects","active_cron_jobs","cron_jobs"];
const integer=n=>Number.isSafeInteger(n)&&n>=0;
function validate(i){
 if(!i||!["pintart-recovery-inventory-v1","pintart-recovery-inventory-v2"].includes(i.format)||!Number.isFinite(Date.parse(i.captured_at))||!integer(i.postgres_major))throw Error("Inventário inválido.");
 for(const g of (i.format.endsWith("-v2")?[...groups,"views"]:groups)){const x=i.structure?.[g];if(!x||!integer(x.count)||!/^[a-f0-9]{64}$/.test(x.sha256))throw Error("Grupo ausente ou inválido: "+g);}
 for(const k of counters)if(!integer(i.operational?.[k]))throw Error("Contagem indisponível: "+k);
 for(const k of ["tables","tables_with_rls","views"])if(!integer(i.summary?.[k]))throw Error("Resumo inválido: "+k);
 if(i.operational.active_cron_jobs>i.operational.cron_jobs)throw Error("Contagem de rotinas inválida.");
 if(i.summary.tables_with_rls>i.summary.tables)throw Error("Resumo RLS inválido.");
 return i;
}
function compare(source,target,sourceRef,targetRef){
 if(!/^[a-z0-9]{20}$/.test(sourceRef)||!/^[a-z0-9]{20}$/.test(targetRef)||sourceRef===targetRef)throw Error("Informe referências diferentes da origem e do destino isolado.");
 validate(source);validate(target);
 if(source.format!==target.format)throw Error("Compare inventários do mesmo formato; gere ambos novamente.");
 const structural=(source.format.endsWith("-v2")?[...groups,"views"]:groups).map(group=>({group,source:source.structure[group].count,target:target.structure[group].count,match:source.structure[group].count===target.structure[group].count&&source.structure[group].sha256===target.structure[group].sha256}));
 const counts=counters.map(key=>({key,source:source.operational[key],target:target.operational[key],match:source.operational[key]===target.operational[key]}));
 const rls=target.summary.tables>0&&target.summary.tables===target.summary.tables_with_rls;
 const structuralMatch=structural.every(x=>x.match)&&source.postgres_major===target.postgres_major&&rls&&source.summary.tables===target.summary.tables&&source.summary.views===target.summary.views;
 const operationalCountsMatch=counts.filter(x=>x.key!=="active_cron_jobs").every(x=>x.match);
 return {structuralMatch,operationalCountsMatch,rls,isolatedCronInactive:target.operational.active_cron_jobs===0,structural,counts,
    fullRestoreVerified:false,limitations:(source.format.endsWith("-v2")?"Metadados, hashes de definições SQL e contagens.":"Somente metadados e contagens; não compara definições SQL.")+" Não compara registros, bytes do Storage, credenciais Auth ou funcionamento. Confirme as referências no painel Supabase; o SQL não identifica o projeto automaticamente. Cron deve permanecer inativo durante o ensaio."};
}
function comparisonExitCode(result){return result.structuralMatch&&result.operationalCountsMatch&&result.isolatedCronInactive?0:2;}
module.exports={validate,compare,comparisonExitCode};
if(require.main===module){
 try{
  const [sourceFile,targetFile,sourceRef,targetRef]=process.argv.slice(2);
  const read=file=>JSON.parse(fs.readFileSync(file,"utf8"));
  const result=compare(read(sourceFile),read(targetFile),sourceRef,targetRef);
  console.log(JSON.stringify(result,null,2));
  process.exitCode=comparisonExitCode(result);
 }catch(err){console.error(err.message);process.exitCode=1;}
}
