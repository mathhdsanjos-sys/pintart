"use strict";
const {test}=require("node:test"),assert=require("node:assert/strict");
const {compare,validate,comparisonExitCode}=require("../../scripts/pintart-recovery-compare.cjs");
const groups=["relations","columns","constraints","indexes","triggers","functions","policies","grants","extensions"];
const fixture=()=>({format:"pintart-recovery-inventory-v1",captured_at:"2026-12-22T03:00:00Z",postgres_major:17,structure:Object.fromEntries(groups.map(g=>[g,{count:3,sha256:"a".repeat(64)}])),summary:{tables:2,tables_with_rls:2,views:1},operational:{auth_users:2,auth_mfa_factors:1,storage_buckets:1,storage_objects:3,active_cron_jobs:0,cron_jobs:1}});
const refs=["a".repeat(20),"b".repeat(20)];
test("inventários iguais não certificam restauração integral",()=>{const r=compare(fixture(),fixture(),...refs);assert.equal(r.structuralMatch,true);assert.equal(r.operationalCountsMatch,true);assert.equal(r.fullRestoreVerified,false);});
test("detecta divergência estrutural mesmo quando totais coincidem",()=>{const t=fixture();t.structure.columns.sha256="b".repeat(64);assert.equal(compare(fixture(),t,...refs).structuralMatch,false);});
test("recusa comparar origem com ela mesma e inventário incompleto",()=>{assert.throws(()=>compare(fixture(),fixture(),refs[0],refs[0]));const t=fixture();delete t.structure.functions;assert.throws(()=>validate(t));});
test("RLS desativado e jobs ativos impedem homologação",()=>{const t=fixture();t.summary.tables_with_rls=1;t.operational.active_cron_jobs=1;const r=compare(fixture(),t,...refs);assert.equal(r.structuralMatch,false);assert.equal(r.isolatedCronInactive,false);});
test("diferença de objetos e MFA sinalizada; cron inativo é esperado",()=>{const s=fixture(),t=fixture();s.operational.active_cron_jobs=1;t.operational.storage_objects=2;t.operational.auth_mfa_factors=0;const r=compare(s,t,...refs);assert.equal(r.operationalCountsMatch,false);assert.equal(r.isolatedCronInactive,true);});

test("v2 exige definições de views e rejeita inventários de formatos diferentes",()=>{
 const v=()=>{const x=fixture();x.format="pintart-recovery-inventory-v2";x.structure.views={count:1,sha256:"c".repeat(64)};return x;};
 assert.throws(()=>compare(fixture(),v(),...refs));
 const s=v(),t=v();assert.equal(compare(s,t,...refs).structuralMatch,true);
 t.structure.views.sha256="d".repeat(64);assert.equal(compare(s,t,...refs).structuralMatch,false);
 delete t.structure.views;assert.throws(()=>validate(t));
});

test("cron ativo sozinho impede sucesso na verificação de destino isolado",()=>{
 const s=fixture(),t=fixture();s.operational.active_cron_jobs=1;
 assert.equal(comparisonExitCode(compare(s,t,...refs)),0);
 t.operational.active_cron_jobs=1;
 assert.equal(comparisonExitCode(compare(s,t,...refs)),2);
 t.operational.active_cron_jobs=2;
 assert.throws(()=>validate(t),/rotinas/);
});
