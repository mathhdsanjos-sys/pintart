"use strict";
(() => {
  let deferredPrompt=null, installed=false, prompting=false, lastButton=null;
  const standalone=window.matchMedia("(display-mode: standalone)");
  const inApp=()=>installed||standalone.matches||navigator.standalone===true;
  function update(){
    document.documentElement.classList.toggle("pintart-installed",inApp());
  }
  // Retain the prompt as soon as the browser makes it available. Never launch it
  // during page load, nor assume a shortcut was created without confirmation.
  window.addEventListener("beforeinstallprompt",event=>{
    event.preventDefault();
    if(!inApp())deferredPrompt=event;
  });
  window.addEventListener("appinstalled",()=>{
    installed=true;deferredPrompt=null;update();
    const dialog=document.getElementById("pintart-install-dialog");
    if(dialog?.open)dialog.close();
  });
  if(standalone.addEventListener)standalone.addEventListener("change",update);
  else if(standalone.addListener)standalone.addListener(update);
  update();
  function platform(){
    const ua=navigator.userAgent||"";
    if(/iPhone|iPad|iPod/i.test(ua)||(navigator.platform==="MacIntel"&&navigator.maxTouchPoints>1))return "ios";
    return /Android/i.test(ua)?"android":"desktop";
  }
  function instructions(){
    const device=platform();
    if(device==="ios")return {
      intro:"No iPhone ou iPad, abra o portal no Safari.",
      steps:[
        ["page-menu","Abra o menu da página","Toque nas três barrinhas ao lado do endereço do Safari. Se o ícone Compartilhar já estiver visível, pule esta etapa."],
        ["share","Compartilhar","No menu, toque em Compartilhar (quadrado com seta para cima)."],
        ["plus","Adicionar à Tela de Início","Role o menu até encontrar essa opção. Se aparecer, ative Abrir como App da Web."],
        ["check","Toque em Adicionar","O ícone da Pintart aparecerá na sua tela de início."]
      ]
    };
    if(device==="android")return {
      intro:"No Android, abra o portal no Chrome.",
      steps:[
        ["menu","Abra o menu ⋮","Toque nos três pontinhos do navegador, normalmente no canto superior direito."],
        ["plus","Instalar aplicativo","Escolha Instalar aplicativo ou Adicionar à tela inicial."],
        ["check","Confirme a instalação","Toque em Instalar ou Adicionar. O ícone da Pintart aparecerá no celular."]
      ]
    };
    return {
      intro:"No computador, abra o portal no Chrome ou Edge.",
      steps:[
        ["menu","Abra o menu do navegador","Procure a opção Instalar aplicativo na barra de endereço ou no menu."],
        ["plus","Instalar Pintart","No Safari do Mac, procure Arquivo → Adicionar ao Dock."],
        ["check","Confirme a instalação","Abra a Pintart pelo ícone criado."]
      ]
    };
  }
  function showInstructions(){
    const dialog=document.getElementById("pintart-install-dialog"),list=document.getElementById("pintart-install-steps"),guide=instructions();
    const plain=[guide.intro,...guide.steps.map((step,i)=>(i+1)+". "+step[1]+": "+step[2])].join("\n");
    if(!dialog||!list||typeof dialog.showModal!=="function"){window.alert(plain);return;}
    const intro=document.getElementById("pintart-install-intro");
    if(intro)intro.textContent=guide.intro+" Se estiver no WhatsApp ou Instagram, abra no navegador indicado.";
    list.replaceChildren(...guide.steps.map(([kind,title,description],i)=>{
      const item=document.createElement("li");item.className="pintart-install-step";
      const icon=document.createElement("span");icon.className="install-step-icon install-step-icon--"+kind;icon.setAttribute("aria-hidden","true");
      icon.textContent={"page-menu":"",share:"↑",menu:"⋮",plus:"+",check:"✓"}[kind];
      const content=document.createElement("span");content.className="install-step-content";
      const heading=document.createElement("strong");heading.textContent=(i+1)+". "+title;
      const detail=document.createElement("span");detail.textContent=description;
      content.append(heading,detail);item.append(icon,content);return item;
    }));
    if(!dialog.open){try{dialog.showModal()}catch{window.alert(plain)}}
  }
  async function requestInstall(button){
    if(inApp()||prompting)return;
    lastButton=button;
    if(platform()==="ios"){showInstructions();return;}
    // Prefer a browser's native install API when supported; installation still requires consent.
    if(typeof navigator.install==="function"){
      prompting=true;button.disabled=true;
      try{await navigator.install();installed=true;update();}
      catch(err){if(err?.name!=="AbortError"&&!inApp())showInstructions();}
      finally{prompting=false;button.disabled=false;}
      return;
    }
    if(!deferredPrompt){showInstructions();return;}
    const event=deferredPrompt;deferredPrompt=null;prompting=true;
    button.disabled=true;
    try{
      // prompt() must be called directly from the click's user activation.
      await event.prompt();
      const result=await event.userChoice;
      if(result?.outcome==="accepted"){installed=true;update();}
    }catch{
      if(!inApp())showInstructions();
    }finally{
      prompting=false;button.disabled=false;
    }
  }
  // Delegation survives the portal's normal render/login/logout cycle.
  document.addEventListener("click",event=>{
    const button=event.target.closest?.("[data-pintart-install]");
    if(button){event.preventDefault();void requestInstall(button);return;}
    if(event.target.closest?.("[data-install-close]"))document.getElementById("pintart-install-dialog")?.close();
  });
  document.addEventListener("DOMContentLoaded",()=>{
    const dialog=document.getElementById("pintart-install-dialog");
    dialog?.addEventListener("close",()=>{if(lastButton?.isConnected&&!inApp())lastButton.focus();});
  });
})();
