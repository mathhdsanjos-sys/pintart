"use strict";
const {test}=require("node:test"),assert=require("node:assert/strict"),fs=require("node:fs"),vm=require("node:vm"),path=require("node:path");
const dir=path.join(__dirname,"../../client/public/studio");
const source=fs.readFileSync(path.join(dir,"cliente.js"),"utf8");
const final='if(inviteTokens)invitePage(inviteTokens);else loginPage(fragment.has("error")?"Link inválido ou expirado. Solicite outro ao estúdio.":"");';
assert.ok(source.includes(final));
const ctx={document:{getElementById:()=>({})},window:{PintartPortal:{}},location:{hash:""},URLSearchParams,URL,Intl,Number};
vm.createContext(ctx);vm.runInContext(source.replace(final,'catalog={today:"2026-12-20"};globalThis.views={overviewMarkup,profileMarkup,inspirationMarkup,studioContent,portalEditorial,waitRecord};'),ctx);
const {overviewMarkup,profileMarkup,inspirationMarkup,studioContent,portalEditorial,waitRecord}=ctx.views;
test("visão geral mostra crédito, atrasos, cashback e próximos atendimentos sem observações",()=>{
 const html=overviewMarkup({overdue:75,credit:30,cashback:10,appointments:[{service:"<script>unha",date:"2026-12-29",time:"14:00",price:80,status:"Confirmado",notes:"privado"}]});
 assert.match(html,/Valores em atraso/);assert.match(html,/75,00/);assert.match(html,/30,00/);assert.match(html,/29\/12\/2026/);assert.match(html,/&lt;script&gt;/);assert.doesNotMatch(html,/privado/);
});
test("perfil possui todos os campos, CPF mascarado e aviso de aprovação",()=>{
 const html=profileMarkup({name:"Cliente",phone:"+5547999999999",birth:"1990-01-02",cpf:"***.***.***-25",pending:{name:"Cliente",phone:"+5547999999998",birth:"1990-01-02",email:"a@example.com"}});
 for(const name of ["name","cpf","birth","email","phone","emergency_name","emergency_phone"])assert.match(html,new RegExp('name="'+name+'"'));
 assert.match(html,/CPF fica mascarado/);assert.match(html,/aguardando aprovação/);assert.match(html,/\+5547999999998/);
});
test("inspirações em aba apartada, favoritas e envios privados com autorização opcional",()=>{
 const input={studio:[{kind:"studio",id:"g1",title:"<Teste>",image:"javascript:alert(1)",caption:"Referência"}],shared:[],uploads:[{kind:"upload",id:"u1",title:"minha foto",allow_publish:false}],favorites:[{kind:"studio",id:"g1"}]};
 const html=inspirationMarkup(input);
 assert.match(html,/Minhas referências salvas/);assert.match(html,/Remover dos salvos/);assert.match(html,/Privada · somente você e Raquel/);assert.match(html,/name="allow_publish"/);assert.doesNotMatch(html,/javascript:|<Teste>|name="allow_publish" checked/);
 assert.doesNotMatch(studioContent({media:[{type:"gallery",title:"Somente álbum"}]}),/Somente álbum/);
 assert.match(portalEditorial({}),/data-customer-tab="inspirations"/);
});
test("fila específica informa o horário pretendido e não oferece confirmação automática",()=>{
 const html=waitRecord({id:"w",service:"Unhas",date:"2026-12-29",period:"any",desired_time:"14:00",status:"Aguardando"});
 assert.match(html,/Horário específico: 14:00/);assert.doesNotMatch(html,/data-wait-accept/);
});
test("API de área da cliente usa sessão existente; regras administrativas e imagens permanecem no servidor",()=>{
 const portal=fs.readFileSync(path.join(dir,"portal-cloud.js"),"utf8"),admin=fs.readFileSync(path.join(dir,"cloud.js"),"utf8"),app=fs.readFileSync(path.join(dir,"app.js"),"utf8");
 assert.match(portal,/pintart_customer_workspace",\{token:phoneToken,action,args\}/);
 assert.match(admin,/async function customerWorkspace[\s\S]*?aal\(\)!=="aal2"/);
 assert.match(app,/\['billing','Cobrança'\]/);assert.match(app,/expected_balance:data.balance,event_id:eventId/);
 assert.match(app,/Foto.*?publicada/);assert.match(app,/workspaceProfileApprove/);
});
