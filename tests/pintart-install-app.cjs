const {test}=require('node:test'),assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm'),path=require('node:path');
const dir=path.resolve(__dirname,'../client/public/studio'),source=fs.readFileSync(path.join(dir,'install-cliente.js'),'utf8');
function fixture({ua='Android',platform='',touch=0,standalone=false,display=false,install}={}){
 const wh={},dh={},classes=new Set(),list={items:[],replaceChildren(...items){this.items=items}},dialog={open:false,showModal(){this.open=true},close(){this.open=false;this.onclose?.()},addEventListener(n,f){this['on'+n]=f}},media={matches:display,addEventListener(n,f){this['on'+n]=f}};
 const intro={textContent:""};
 const node=()=>({children:[],ownText:"",className:"",attrs:{},setAttribute(k,v){this.attrs[k]=v},append(...items){this.children.push(...items)},get textContent(){return this.ownText+this.children.map(c=>c.textContent).join(" ")},set textContent(v){this.ownText=v}});
 const document={documentElement:{classList:{toggle(n,on){if(on)classes.add(n);else classes.delete(n)}}},getElementById:id=>id==='pintart-install-dialog'?dialog:id==='pintart-install-intro'?intro:list,addEventListener:(n,h)=>dh[n]=h,createElement:node};
 const window={matchMedia:()=>media,addEventListener:(n,h)=>wh[n]=h,alert:()=>{}};
 const navigator={userAgent:ua,platform,maxTouchPoints:touch,standalone,...(install?{install}:{})};
 vm.runInNewContext(source,{window,document,navigator});dh.DOMContentLoaded();
 const button={disabled:false,isConnected:true,focused:false,focus(){this.focused=true},closest:s=>s==='[data-pintart-install]'?button:null};
 const click=()=>dh.click({target:button,preventDefault(){}});
 const prompt=outcome=>{let count=0;let stopped=false;wh.beforeinstallprompt({preventDefault(){stopped=true},prompt(){count++;return Promise.resolve()},userChoice:Promise.resolve({outcome})});return {get count(){return count},get stopped(){return stopped}}};
 return {wh,dh,classes,dialog,list,intro,media,button,click,prompt};
}
const flush=()=>new Promise(resolve=>setImmediate(resolve));
test('Android native prompt only starts on click and accepted hides the button',async()=>{
 const f=fixture(),p=f.prompt('accepted');assert.equal(p.count,0);assert.equal(p.stopped,true);
 f.click();assert.equal(p.count,1);await flush();assert.ok(f.classes.has('pintart-installed'));assert.equal(f.button.disabled,false);assert.equal(f.dialog.open,false);
});
test('dismissed installation can be retried or show Android instructions',async()=>{
 const f=fixture(),p=f.prompt('dismissed');f.click();await flush();assert.equal(p.count,1);assert.ok(!f.classes.has('pintart-installed'));
 f.click();assert.equal(f.dialog.open,true);assert.match(f.intro.textContent+' '+f.list.items.map(i=>i.textContent).join(' '),/Chrome.*Adicionar à tela inicial/);f.dialog.close();assert.equal(f.button.focused,true);
});
test('iPhone and iPad show Safari steps rather than claiming installation',()=>{
 for(const settings of [{ua:'iPhone'},{ua:'Macintosh',platform:'MacIntel',touch:5}]){
  const f=fixture(settings);f.click();assert.equal(f.dialog.open,true);assert.match(f.intro.textContent+' '+f.list.items.map(i=>i.textContent).join(' '),/Safari.*Compartilhar.*Adicionar à Tela/);assert.ok(!f.classes.has('pintart-installed'));
 }
});
test('standalone and browser appinstalled event suppress redundant installation',()=>{
 for(const settings of [{standalone:true},{display:true}]){const f=fixture(settings);assert.ok(f.classes.has('pintart-installed'));f.click();assert.equal(f.dialog.open,false);}
 const f=fixture();f.click();f.wh.appinstalled();assert.ok(f.classes.has('pintart-installed'));assert.equal(f.dialog.open,false);
});
test('existing manifest is preserved and install button is wired only to customer portal',()=>{
 const html=fs.readFileSync(path.join(dir,'cliente.html'),'utf8'),js=fs.readFileSync(path.join(dir,'cliente.js'),'utf8'),admin=fs.readFileSync(path.join(dir,'index.html'),'utf8'),manifest=JSON.parse(fs.readFileSync(path.join(dir,'manifest-cliente.webmanifest'),'utf8'));
 assert.equal(manifest.display,'standalone');assert.equal(manifest.start_url,'/studio/cliente.html');assert.equal(manifest.icons.length,2);
 for(const icon of manifest.icons)assert.ok(fs.existsSync(path.join(dir,icon.src)));
 assert.match(html,/install-cliente\.js\?v=/);assert.match(html,/dialog id="pintart-install-dialog"/);assert.match(js,/data-pintart-install/);assert.match(js,/customer-install-row">'\+customerInstallButton\(\)/);assert.doesNotMatch(admin,/install-cliente\.js/);
});

test('native install API is triggered only by a user click and cancellation does not pretend installation',async()=>{
 let calls=0;const f=fixture({install:async()=>{calls++}});assert.equal(calls,0);f.click();await flush();assert.equal(calls,1);assert.ok(f.classes.has('pintart-installed'));
 const g=fixture({install:async()=>{throw {name:"AbortError"}}});g.click();await flush();assert.ok(!g.classes.has('pintart-installed'));assert.equal(g.button.disabled,false);
});

test('iPhone displays four visual steps and Android preserves its three steps',()=>{
 for(const [ua,icons,titles] of [['iPhone',['page-menu','share','plus','check'],['Abra o menu da página','Compartilhar','Adicionar à Tela de Início','Toque em Adicionar']],['Android',['menu','plus','check'],['Abra o menu','Instalar aplicativo','Confirme a instalação']]]){
  const f=fixture({ua});f.click();assert.equal(f.dialog.open,true);assert.equal(f.list.items.length,icons.length);
  f.list.items.forEach((step,i)=>{assert.ok(step.children[0].className.endsWith('--'+icons[i]));assert.match(step.textContent,new RegExp(titles[i]));assert.equal(step.children[0].attrs['aria-hidden'],'true');assert.equal(step.children[1].children.length,2)});
  if(ua==='iPhone')assert.match(f.list.items[0].textContent,/três barrinhas ao lado do endereço do Safari/);
 }
});
test('iOS falls back to manual guide even if an experimental native install method exists',()=>{
 let calls=0;const f=fixture({ua:'iPhone',install:async()=>{calls++}});f.click();assert.equal(calls,0);assert.equal(f.dialog.open,true);
});
