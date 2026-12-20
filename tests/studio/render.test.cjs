"use strict";
const {test}=require("node:test");
const assert=require("node:assert/strict");
const fs=require("node:fs"),vm=require("node:vm"),path=require("node:path");
const load=name=>fs.readFileSync(path.join(__dirname,"../../client/public/studio",name),"utf8");
function sandbox(){
  const nodes=new Map(),node=()=>({innerHTML:"",textContent:"",classList:{add(){},remove(){}},querySelector(){return null},querySelectorAll(){return []}});
  const ctx={document:{getElementById(k){if(!nodes.has(k))nodes.set(k,node());return nodes.get(k)},addEventListener(){},querySelector(){return null}},location:{hash:"",pathname:"/studio/index.html",search:""},history:{replaceState(){}},StudioCloud:{configured:true,subscribe(){},isBlocked:()=>false,hasSession:()=>true,hasPending:()=>false},Date,Intl,Math,JSON,Set,Map,URL,console};
  ctx.window=ctx;ctx.addEventListener=()=>{};vm.createContext(ctx);
  vm.runInContext(load("rules.js"),ctx);vm.runInContext(load("app.js"),ctx);
  vm.runInContext("state=hydrate({});",ctx);
  return {ctx,nodes,run:code=>vm.runInContext(code,ctx)};
}
test("cada tela administrativa abre com estado inicial sem depender de dados fictícios",()=>{
  const {run}=sandbox();
  for(const view of ["dashboard","agenda","clients","services","finance","inventory","suppliers","tax","gallery","store","courses","automations","notices","settings","profile"]) {
    const html=run(view+"()");
    assert.equal(typeof html,"string");assert.ok(html.includes("<"),view);assert.ok(!html.includes("NaN"),view);
  }
});
test("planejamento tributário sem limite não quebra o HTML",()=>{
  const {run}=sandbox();
  const html=run("tax()");
  assert.ok(html.includes("Limite ainda não configurado"));assert.ok(html.includes("width:0%"));assert.ok(!html.includes("NaN"));
  assert.ok(run("state.settings.limit=1000;tax()").includes("Margem até o limite"));
});
test("capacidade de agenda acompanha horários configurados",()=>{
  const {run}=sandbox();
  assert.match(run("state.settings.start='10:00';state.settings.end='15:00';dashboard()"),/ocupadas de 5h/);
});
test("homologação com cadastros fechados não exibe primeiro acesso",()=>{
  const {run,nodes}=sandbox();run("authPage()");
  assert.ok(!nodes.get("app").innerHTML.includes("Primeiro acesso"));
});

test("configurações oferece exportação protegida e verificação sem restauração automática",()=>{
 const {run}=sandbox(),html=run("settings()");
 assert.match(html,/Gerar backup protegido/);
 assert.match(html,/Verificar arquivo/);
 assert.match(html,/restauração ainda é administrativa/);
});
test("configurações exibe a opção gratuita de autenticação em dois fatores",()=>{
 const {run}=sandbox(),html=run("settings()");
 assert.match(html,/Segurança da conta/);
 assert.match(html,/Gerenciar autenticação em dois fatores/);
 assert.match(html,/banco exige o segundo fator/);
});
