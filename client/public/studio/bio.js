"use strict";
(() => {
 const el=document.getElementById("bio"),config=window.PINTART_CONFIG;
 const make=(tag,value,cls)=>{const x=document.createElement(tag);if(cls)x.className=cls;if(value)x.textContent=value;return x};
 const action=(label,url,primary=false,external=false)=>{const x=make("a",label,"bio-action"+(primary?" primary":""));x.href=url;if(external){x.target="_blank";x.rel="noopener noreferrer"}return x};
 const safePhoto=value=>{try{const u=new URL(value);return u.protocol==="https:"&&!u.username&&!u.password?u.href:""}catch{return ""}};
 async function render(){
  try{
   const res=await fetch(config.url+"/rest/v1/pintart_public_bio?id=eq.1&published=eq.true&select=title,subtitle,about,photo,whatsapp,instagram,address,theme",{headers:{apikey:config.publishableKey},cache:"no-store",credentials:"omit"});
   if(!res.ok)throw Error("bio");
   const rows=await res.json(),bio=rows[0];
   if(!bio){document.getElementById("bio-status").textContent="A apresentação está indisponível no momento.";return;}
   el.dataset.theme=["nude","navy","rose"].includes(bio.theme)?bio.theme:"nude";
   const logo=make("img","","bio-logo");logo.src=safePhoto(bio.photo)||"./logo-pintart.webp";logo.alt="Foto do estúdio";logo.onerror=()=>{logo.onerror=null;logo.src="./logo-pintart.webp"};
   const links=make("div","","bio-actions");
   links.append(action("Agendar atendimento","./cliente.html",true));
   if(/^55\d{10,11}$/.test(bio.whatsapp))links.append(action("Conversar pelo WhatsApp","https://wa.me/"+bio.whatsapp,false,true));
   if(/^[A-Za-z0-9_.]{1,30}$/.test(bio.instagram))links.append(action("Instagram · @"+bio.instagram,"https://www.instagram.com/"+encodeURIComponent(bio.instagram)+"/",false,true));
   if(bio.address)links.append(action("Como chegar · "+bio.address,"https://www.google.com/maps/search/?api=1&query="+encodeURIComponent(bio.address),false,true));
   el.replaceChildren(logo,make("h1",bio.title),...(bio.subtitle?[make("p",bio.subtitle)]:[]),...(bio.about?[make("p",bio.about)]:[]),links);
   document.title=bio.title+" | Bio";
  }catch{document.getElementById("bio-status").textContent="Não foi possível carregar a apresentação. Você ainda pode acessar o portal."}
 }
 render();
})();
