const {test}=require("node:test"),assert=require("node:assert/strict"),fs=require("node:fs"),vm=require("node:vm"),path=require("node:path");
const dir=path.resolve(__dirname,"../client/public/studio"),Phone=require(path.join(dir,"phone.js")),Pix=require(path.join(dir,"pix.js"));
test("Brazilian phones, documents and postal codes show appropriate masks and preserve canonical values",()=>{
 assert.equal(Phone.displayPhone("+5547999999999"),"+55 (47) 9 9999-9999");
 assert.equal(Phone.displayPhone("+554733334444"),"+55 (47) 3333-4444");
 assert.equal(Phone.normalize(Phone.displayPhone("+5547999999999")),"+5547999999999");
 assert.equal(Phone.displayDocument("12345678901"),"123.456.789-01");
 assert.equal(Phone.displayDocument("12345678000199"),"12.345.678/0001-99");
 assert.equal(Phone.displayCep("89035490"),"89035-490");
 assert.equal(Phone.displayDocument("***.***.***-01"),"***.***.***-01");
 assert.equal(Phone.displayField("id","12345678901"),"12345678901");
 assert.equal(Phone.whatsappUrl("+55 (47) 9 9999-9999"),"https://wa.me/5547999999999");
});
test("formatted Pix keys round-trip to exact raw payment data; random key and e-mail unchanged",()=>{
 for(const raw of ["12345678901","12345678000199","+5547999999999","fixture@example.com","12345678-abcd-abcd-abcd-123456789012"]){assert.equal(Pix.key(Phone.displayPix(raw)),raw)}
});
test("customer About renders WhatsApp deep link, formatted Pix, special dates and bank with no private info",()=>{
 const src=fs.readFileSync(path.join(dir,"cliente.js"),"utf8"),last=src.slice(src.lastIndexOf(" if(inviteTokens)invitePage(inviteTokens);"),src.lastIndexOf("})();")).trim();
 const ctx={document:{getElementById:()=>({})},window:{PintartPortal:{},PintartPhone:Phone},location:{hash:""},URLSearchParams,URL,Intl,Number,encodeURIComponent};vm.createContext(ctx);
 vm.runInContext(src.replace(last,"globalThis.views={studioContent,customerInstallButton};"),ctx);
 const html=ctx.views.studioContent({phone:"+5547999999999",address:"Rua Teste <123>",pix:"12345678000199",pix_bank:"Banco Itaú Unibanco S.A.",weekly_hours:{1:{enabled:true,periods:[{start:"09:00",end:"17:00"}]}},special_hours:[{date:"2027-01-02",enabled:true,periods:[{start:"10:00",end:"14:00"}]}]});
 assert.match(html,/https:\/\/wa.me\/5547999999999/);assert.match(html,/\+55 \(47\) 9 9999-9999/);assert.match(html,/12\.345\.678\/0001-99/);assert.match(html,/Banco Itaú Unibanco S\.A\./);assert.match(html,/02\/01\/2027/);assert.match(html,/10:00 – 14:00/);assert.match(html,/Rua Teste &lt;123&gt;/);
 assert.match(ctx.views.studioContent({}),/Nenhum horário especial liberado/);
 const install=ctx.views.customerInstallButton();assert.equal((install.match(/data-pintart-install/g)||[]).length,1);assert.doesNotMatch(install,/<details/);
});
test("desktop album has a dedicated responsive grid with a width cap for a single card and complete image framing",()=>{
 const css=fs.readFileSync(path.join(dir,"cliente.css"),"utf8"),src=fs.readFileSync(path.join(dir,"cliente.js"),"utf8");
 assert.match(css,/@media\(min-width:760px\)[\s\S]*?inspiration-grid:has\(>\.editorial-item:only-child\)\{grid-template-columns:minmax\(0,340px\)/);assert.match(css,/inspiration-zoom \.editorial-image\{[^}]*object-fit:contain/);
 assert.equal((src.match(/editorial-grid inspiration-grid/g)||[]).length,3);
});
