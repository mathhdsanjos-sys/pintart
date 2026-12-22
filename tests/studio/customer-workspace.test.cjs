"use strict";
const {test}=require("node:test"),assert=require("node:assert/strict"),fs=require("node:fs"),vm=require("node:vm"),path=require("node:path");
const dir=path.join(__dirname,"../../client/public/studio");
const source=fs.readFileSync(path.join(dir,"cliente.js"),"utf8");
const final='if(inviteTokens)invitePage(inviteTokens);else if(new URLSearchParams(location.search).get("certificado")==="1")academyVerifyPage();else if(!receiptKey&&new URLSearchParams(location.search).get("aluna")==="1")studentLoginPage();else loginPage(fragment.has("error")?"Link inválido ou expirado. Solicite outro ao estúdio.":"");';
assert.ok(source.includes(final));
const ctx={document:{getElementById:()=>({})},window:{PintartPortal:{}},location:{hash:""},URLSearchParams,URL,Intl,Number};
vm.createContext(ctx);vm.runInContext(source.replace(final,'catalog={today:"2026-12-20"};globalThis.views={overviewMarkup,profileMarkup,inspirationMarkup,studioContent,portalEditorial,waitRecord,relationshipMarkup};'),ctx);
const {overviewMarkup,profileMarkup,inspirationMarkup,studioContent,portalEditorial,waitRecord,relationshipMarkup}=ctx.views;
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
test("sobre o estúdio mostra os dados configurados, chave Pix copiável e texto seguro",()=>{
 const html=studioContent({professional:"Raquel",address:"Rua <Teste>, 123",additional:"Entrada\nEstacionamento",pix:"fixture@example.invalid",pix_name:"Studio Fixture",days:"segunda",start:"09:00",end:"18:00"});
 for(const content of ["Rua &lt;Teste&gt;, 123","Entrada\nEstacionamento","fixture@example.invalid","Titular: Studio Fixture","09:00 – 18:00","data-copy-studio-pix"])assert.ok(html.includes(content),content);
 assert.doesNotMatch(studioContent({pix:"",pix_name:"privado"}),/data-copy-studio-pix|privado/);
 const admin=fs.readFileSync(path.join(dir,"app.js"),"utf8");
 assert.match(admin,/portalDetailsForm/);assert.match(admin,/portalShowPix=v.portalShowPix==='true'/);
});

test("avisos da cliente escapam textos e não exibem controles administrativos",()=>{const html=relationshipMarkup({unread:1,rows:[{id:"fixture",title:"<script>x</script>",message:"<img src=x>",tab:"booking",kind:"wait_offer",expires_at:"2026-12-21T12:00:00Z"}]});assert.match(html,/&lt;script&gt;/);assert.match(html,/data-notice-read="fixture"/);assert.match(html,/data-notice-tab="booking"/);assert.doesNotMatch(html,/relationshipPreview|WhatsApp|<img src=x>/);});

test("cliente vê todas as intenções e só escolhe opções oferecidas",()=>{
 const html=waitRecord({id:"w",service:"Unhas",date:"2026-12-29",period:"any",desired_times:["09:00","12:00","14:00"],offer_times:["12:00","14:00"],offer_price:50,status:"Ofertada",manual:true,expires_at:"2026-12-28T15:00:00Z"});
 assert.match(html,/09:00, 12:00, 14:00/);assert.match(html,/data-wait-time="12:00"/);assert.match(html,/data-wait-time="14:00"/);assert.doesNotMatch(html,/data-wait-time="09:00"/);assert.match(html,/confirmação final/);
});
