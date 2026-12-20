"use strict";
const {test}=require("node:test"),assert=require("node:assert/strict");
const fs=require("node:fs"),vm=require("node:vm"),path=require("node:path");
const source=fs.readFileSync(path.join(__dirname,"../../client/public/studio/cliente.js"),"utf8");
// Isolate the actual view helpers, neither publishing test globals nor needing a DOM/browser.
const final='if(inviteTokens)invitePage(inviteTokens);else loginPage(fragment.has("error")?"Link inválido ou expirado. Solicite outro ao estúdio.":"");';
assert.ok(source.includes(final));
const ctx={document:{getElementById:()=>({})},window:{PintartPortal:{}},location:{hash:""},URLSearchParams,Intl,Number};
vm.createContext(ctx);vm.runInContext(source.replace(final,'globalThis.views={record,changeRecord};'),ctx);
const {record,changeRecord}=ctx.views;
const a={id:"a1",service:"<script>teste</script>",date:"2099-01-01",time:"10:00",price:100,status:"Pendente"};
test("cliente vê Pix somente quando permitido pelo servidor; texto não afirma crédito",()=>{
 const html=record({...a,can_pix:true,can_change:true,signal_required:25,signal_received:0});
 assert.match(html,/&lt;script&gt;/);assert.match(html,/data-pay="a1"/);assert.match(html,/data-reschedule/);
 assert.match(html,/Aguardando conferência/);assert.match(html,/Solicitar cancelamento/);
 const paid=record({...a,can_pix:false,can_change:false,signal_required:25,signal_received:25});
 assert.doesNotMatch(paid,/data-pay|data-ask-cancel|data-reschedule|Aguardando conferência/);
});
test("alteração solicitada exibe horário anterior, destino e retirada somente enquanto pendente",()=>{
 const row={id:"r1",kind:"reschedule",service:"Unhas",old_date:"2099-01-01",old_time:"09:00",date:"2099-01-02",time:"10:00",status:"Solicitado"};
 assert.match(changeRecord(row),/Reagendamento/);assert.match(changeRecord(row),/01\/01\/2099/);assert.match(changeRecord(row),/02\/01\/2099/);assert.match(changeRecord(row),/data-withdraw/);
 assert.doesNotMatch(changeRecord({...row,status:"Aprovado"}),/data-withdraw/);
});
