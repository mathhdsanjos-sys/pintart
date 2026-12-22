"use strict";
const {test}=require("node:test"),assert=require("node:assert/strict");
const fs=require("node:fs"),vm=require("node:vm"),path=require("node:path");
const source=fs.readFileSync(path.join(__dirname,"../../client/public/studio/cliente.js"),"utf8");
// Isolate the actual view helpers, neither publishing test globals nor needing a DOM/browser.
const final='if(inviteTokens)invitePage(inviteTokens);else if(new URLSearchParams(location.search).get("certificado")==="1")academyVerifyPage();else if(!receiptKey&&new URLSearchParams(location.search).get("aluna")==="1")studentLoginPage();else loginPage(fragment.has("error")?"Link inválido ou expirado. Solicite outro ao estúdio.":"");';
assert.ok(source.includes(final));
const ctx={document:{getElementById:()=>({})},window:{PintartPortal:{}},location:{hash:""},URLSearchParams,URL,Intl,Number};
vm.createContext(ctx);vm.runInContext(source.replace(final,'globalThis.views={record,changeRecord,waitRecord,cashbackRecord,studioContent,portalEditorial};'),ctx);
const {record,changeRecord,waitRecord,cashbackRecord,studioContent,portalEditorial}=ctx.views;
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

test("cliente vê desconto e ação de cashback apenas quando tem valor elegível",()=>{
 const html=record({...a,cashback_discount:10,cashback_max:0,signal_received:15});
 assert.match(html,/Desconto de cashback/);assert.match(html,/Saldo a pagar/);assert.doesNotMatch(html,/data-cashback=/);
 assert.match(record({...a,cashback_max:20}),/data-cashback="a1"/);
});
test("oferta temporária e resgate pendente têm controles próprios",()=>{
 const w={id:"w",service:"<Teste>",date:"2099-01-01",period:"morning",status:"Ofertada",offer_time:"10:00",offer_price:50,expires_at:"2099-01-01T12:00:00Z"};
 assert.match(waitRecord(w),/data-wait-accept/);assert.match(waitRecord(w),/ainda precisa aprovar/);assert.match(waitRecord(w),/&lt;Teste&gt;/);
 assert.doesNotMatch(waitRecord({...w,status:"Expirada"}),/data-wait-accept|data-wait-withdraw/);
 const c={id:"r",service:"Unhas",date:"2099-01-01",amount:10,status:"Solicitado"};
 assert.match(cashbackRecord(c),/data-cashback-withdraw/);
 assert.doesNotMatch(cashbackRecord({...c,status:"Resgatado"}),/data-cashback-withdraw/);
});

test("conteúdo editorial é escapado e não publica campos internos ou URLs perigosos",()=>{
 const c={about:"<script>x</script>",notes:"INFORMAÇÃO PRIVADA",media:[{type:"gallery",title:"<img onerror=foo>",image:"javascript:alert(1)",description:"Álbum"}],notices:[{name:"Férias",text:"Aviso <script>"}]};
 const about=studioContent(c),notice=portalEditorial(c);
 assert.match(about,/&lt;script&gt;/);assert.doesNotMatch(about,/INFORMAÇÃO PRIVADA|javascript:|<img onerror/);
 assert.match(notice,/Férias/);assert.match(notice,/Aviso &lt;script&gt;/);assert.match(notice,/Regras do estúdio/);
});

