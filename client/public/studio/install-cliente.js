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
  function instructions(){
    const ua=navigator.userAgent||"";
    const ios=/iPhone|iPad|iPod/i.test(ua)||(navigator.platform==="MacIntel"&&navigator.maxTouchPoints>1);
    const android=/Android/i.test(ua);
    if(ios)return ["Se estiver no WhatsApp ou Instagram, abra este portal no Safari.","No Safari, toque em Compartilhar.","Escolha Adicionar à Tela de Início (ou Adicionar à Tela Inicial).","Se a opção aparecer, ative Abrir como App da Web. Toque em Adicionar."];
    if(android)return ["Se estiver no WhatsApp ou Instagram, abra este portal no Chrome.","Toque no menu de três pontos do navegador.","Escolha Instalar aplicativo ou Adicionar à tela inicial e confirme."];
    return ["Abra o portal no Chrome ou Edge.","Procure Instalar aplicativo na barra de endereço ou no menu do navegador.","Confirme a instalação. No Safari do Mac, procure Arquivo → Adicionar ao Dock."];
  }
  function showInstructions(){
    const dialog=document.getElementById("pintart-install-dialog"),list=document.getElementById("pintart-install-steps"),steps=instructions();
    if(!dialog||!list){window.alert(steps.join("\n"));return;}
    list.replaceChildren(...steps.map(step=>{const item=document.createElement("li");item.textContent=step;return item;}));
    if(!dialog.open){try{if(typeof dialog.showModal!=="function")throw Error("modal unavailable");dialog.showModal();}catch{dialog.setAttribute("open","");dialog.classList.add("pintart-install-fallback");}}
  }
  async function requestInstall(button){
    if(inApp()||prompting)return;
    lastButton=button;
    if(!deferredPrompt){showInstructions();return;}
    const event=deferredPrompt;deferredPrompt=null;prompting=true;
    button.disabled=true;
    try{
      // prompt() must be called directly from the click's user activation.
      await event.prompt();
      const result=await event.userChoice;
      if(result?.outcome==="accepted"){installed=true;update();}else if(!inApp()){showInstructions();}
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
    if(event.target.closest?.("[data-install-close]")){const d=document.getElementById("pintart-install-dialog");if(d?.classList.contains("pintart-install-fallback")){d.removeAttribute("open");d.classList.remove("pintart-install-fallback");lastButton?.focus();}else d?.close();}
  },true);
  document.addEventListener("DOMContentLoaded",()=>{
    const dialog=document.getElementById("pintart-install-dialog");
    dialog?.addEventListener("close",()=>{if(lastButton?.isConnected&&!inApp())lastButton.focus();});
  });
})();
