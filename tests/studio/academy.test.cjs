"use strict";
const {test}=require("node:test"),assert=require("node:assert/strict"),fs=require("node:fs"),path=require("node:path"),vm=require("node:vm");
const load=name=>fs.readFileSync(path.join(__dirname,"../../client/public/studio",name),"utf8");
const context={window:{},URL,TextEncoder,Uint8Array,btoa,atob};
vm.runInNewContext(load("academy.js"),context);
const academy=context.window.StudioAcademy;
test("links de vídeo são normalizados para domínios autorizados, inclusive Vimeo privado",()=>{
 assert.equal(academy.video("https://youtu.be/abcdefghijk?t=23"),"https://www.youtube-nocookie.com/embed/abcdefghijk");
 assert.equal(academy.video("https://www.youtube.com/watch?v=abcdefghijk"),"https://www.youtube-nocookie.com/embed/abcdefghijk");
 assert.equal(academy.video("https://vimeo.com/1234567/abc123"),"https://player.vimeo.com/video/1234567?h=abc123");
 for(const url of ["javascript:alert(1)","https://youtube.com.evil.example/watch?v=abcdefghijk","https://evil.example/abcdefghijk","https://user:pass@youtube.com/watch?v=abcdefghijk","http://youtu.be/abcdefghijk"])assert.throws(()=>academy.video(url));
 assert.throws(()=>academy.group("https://chat.whatsapp.com.evil.example/abc"));assert.equal(academy.group("https://chat.whatsapp.com/abc123"),"https://chat.whatsapp.com/abc123");
});
test("progresso conta somente aulas obrigatórias e não certifica curso vazio",()=>{
 assert.equal(academy.percent([]),0);
 assert.equal(academy.percent([{required:false,completed:true}]),0);
 assert.equal(academy.percent([{required:true,completed:true},{required:true,completed:false},{required:false,completed:true}]),50);
});
test("certificado é um PDF com xref consistente e texto em WinAnsi",()=>{
 const c={student:"Aluna Fictícia (Teste)",course:"Manutenção em gel",hours:4,instructor:"Raquel Milene Prust",certificate_text:"Parabéns!",issued_on:"2026-12-21",code:"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"};
 const pdf=Buffer.from(academy.certificate(c)).toString("ascii");
 assert.match(pdf,/^%PDF-1\.4/);assert.match(pdf,/Aluna Fict\\355cia \\\(Teste\\\)/);
 const start=Number(pdf.match(/startxref\n(\d+)/)[1]);assert.equal(pdf.slice(start,start+4),"xref");
 const entries=pdf.slice(start).match(/\d{10} 00000 n/g);entries.forEach((entry,i)=>assert.equal(pdf.slice(Number(entry.slice(0,10)),Number(entry.slice(0,10))+7),(i+1)+" 0 obj"));
 assert.throws(()=>academy.certificate({...c,student:""}));
});
test("arquivos PDF são limitados e conferidos",async()=>{
 const file=(value,size)=>({size:size??value.length,arrayBuffer:async()=>new TextEncoder().encode(value).buffer});
 const b64=await academy.upload(file("%PDF-1.4"));assert.equal(Buffer.from(b64,"base64").toString(),"%PDF-1.4");
 await assert.rejects(academy.upload(file("<html>evil</html>")),/precisa ser um PDF/);
 await assert.rejects(academy.upload(file("%PDF-1.4",1000001)),/até 1 MB/);
});
test("portal prevê navegação, progresso, comentários, CSP de vídeo e validação",()=>{
 const js=load("cliente.js"),html=load("cliente.html"),portal=load("portal-cloud.js");
 for(const x of ["Meus cursos","Marcar como concluída","Retomar última aula","Validar certificado","Dúvida enviada para moderação","Grupo de suporte"])assert.ok(js.includes(x));
 assert.match(html,/frame-src https:\/\/www\.youtube-nocookie\.com https:\/\/player\.vimeo\.com/);
 assert.match(portal,/action!=="verify"&&!phoneToken/);
 assert.match(portal,/\["verify","student_access","list","detail","lesson","complete","comment","download"\]/);
});

test("prévia das parcelas distribui centavos, ajusta dia 31 e permite cortesia",()=>{
 const p=academy.salePlan("100.01","0",3,"2026-12-31");
 assert.equal(p.total,100.01);
 assert.deepEqual(JSON.parse(JSON.stringify(p.installments)),[{date:"2026-12-31",amount:33.34},{date:"2027-01-31",amount:33.34},{date:"2027-02-28",amount:33.33}]);
 assert.equal(academy.salePlan("100","100",1,"2026-12-21").installments.length,0);
 for(const args of [["10","11",1,"2026-12-21"],["0.01","0",2,"2026-12-21"],["1.001","0",1,"2026-12-21"],["100","0",13,"2026-12-21"],["100","0",1,"2026-02-30"]])assert.throws(()=>academy.salePlan(...args));
});


test("a aba de cursos inicia oculta e só é exibida após consulta de matrículas",()=>{
 const js=load("cliente.js"),admin=load("app.js");
 const login=js.slice(js.indexOf("function loginPage("),js.indexOf("function openStudentLogin("));
 assert.doesNotMatch(login,/validate-certificate|Meus cursos/);
 assert.match(js,/key==='academy'\?' hidden'/);
 assert.match(js,/academyTab\.hidden=!\(Array\.isArray\(rows\)&&rows\.length>0\)/);
 assert.match(js,/if\(!Array\.isArray\(rows\)\|\|!rows\.length\)/);
 assert.match(js,/get\("certificado"\)==="1"\)academyVerifyPage\(\)/);
 assert.match(admin,/admin_invite_email/);
 assert.match(admin,/StudioAcademy.inviteWhatsApp\(v.phone,v.message\)/);
 assert.match(admin,/Confira a destinatária e toque em enviar no WhatsApp/);
});

test("convite WhatsApp: número brasileiro, texto codificado e nenhum envio automático",()=>{
 const message="Pintart: código PTA-FICTÍCIO\nhttps://pintart-seven.vercel.app/cliente";
 const u=new URL(academy.inviteWhatsApp("+55 (47) 99999-9999",message));
 assert.equal(u.origin,"https://wa.me");assert.equal(u.pathname,"/5547999999999");assert.equal(u.searchParams.get("text"),message);
 for(const x of ["","047999999999","javascript:5547999999999","+5547","https://wa.me/5547999999999"])assert.equal(academy.inviteWhatsApp(x,message),"");
 const admin=load("app.js");
 assert.match(admin,/admin_invite_test_status/);
 assert.match(admin,/admin_invite_test/);
 assert.match(admin,/Enviar teste por e-mail/);
 assert.match(admin,/StudioAcademy.inviteWhatsApp\(state.settings.phone,v.message\)/);
 assert.match(admin,/Nenhuma aluna, matrícula, agendamento ou lançamento será criado/);
});

test("área da aluna tem acesso dedicado e preserva a autenticação do cadastro",()=>{
 const js=load("cliente.js"),portal=load("portal-cloud.js"),admin=load("app.js");
 const login=js.slice(js.indexOf("function loginPage("),js.indexOf("function openStudentLogin("));
 const student=js.slice(js.indexOf("function studentLoginPage("),js.indexOf("const acceptanceItems"));
 assert.match(login,/id="student-entry"/);
 assert.doesNotMatch(login,/Validar certificado/);
 assert.match(student,/name="code"/);assert.match(student,/cpfField\(\)\+birthFields\(\)\+pinField\(\)/);
 assert.match(student,/api.loginStudent\(f.get\("cpf"\),birthValue\(f\),code,f.get\("pin"\)\)/);
 assert.match(js,/if\(studentMode\)return showStudentWorkspace\(\)/);
 assert.match(portal,/const result=await loginPhone\(cpf,birth,pin\)/);
 assert.match(portal,/academy\("student_access",\{code:String/);
 assert.match(portal,/if\(access\?\.ok!==true\)throw Error\(generic\)/);
 assert.match(js,/Este é um código de aluna, não um código de certificado/);
 assert.match(admin,/Copiar código/);assert.match(admin,/Copiar convite completo/);
 assert.equal((admin.match(/'Ordem de exibição'/g)||[]).length,3);
});

test("certificado e código de validação somente após conclusão integral; administração acompanha o envio",()=>{
 const js=load("cliente.js"),admin=load("app.js");
 assert.match(js,/Certificado e código de validação liberados somente após concluir 100% das aulas obrigatórias/);
 assert.match(admin,/name="threshold" value="100"/);
 assert.doesNotMatch(admin,/Percentual mínimo para certificado/);
 assert.match(admin,/admin_certificate_email/);
 assert.match(admin,/Copiar código de validação/);
 assert.match(admin,/x\.certificate_status/);
});

test("curso sem aulas obrigatórias orienta a aluna e a instrutora",()=>{
 const src=load("cliente.js");
 const markup=vm.runInNewContext("("+src.slice(src.indexOf("function academyCertMarkup("),src.indexOf("function academyBindCert(")).trim()+")",{e:String});
 assert.match(markup({progress:{total:0}}),/ainda não tem aulas obrigatórias/);
 assert.match(markup({progress:{total:2}}),/100%/);
 assert.match(markup({progress:{total:0},certificate:{code:"emitido"}}),/Baixar certificado PDF/);
 assert.match(load("app.js"),/pelo menos uma aula obrigatória visível em um módulo ativo/);
});
