"use strict";
const StudioFiscal=(()=>{
 const regimes=["MEI","Simples Nacional","Outro"];
 const yearOK=y=>typeof y==="string"&&/^(19\d{2}|20\d{2}|21\d{2})$/.test(y);
 const monthKey=(year,m)=>year+"-"+String(m).padStart(2,"0");
 const amount=(v,label="Valor",max=1e9)=>{
   if(v===""||v===null||v===undefined)return null;
   const n=Number(v);
   if(!Number.isFinite(n)||n<0||n>max||Math.abs(n*100-Math.round(n*100))>0.0001)throw Error(label+" inválido.");
   return Math.round(n*100)/100;
 };
 const limitFor=p=>!p?null:p.id==="2026"&&p.regime==="MEI"?6750*(13-p.startMonth):p.limit??null;
 function profile(year,v){
   if(!yearOK(year)||!regimes.includes(v.regime)||!Number.isInteger(+v.startMonth)||+v.startMonth<1||+v.startMonth>12)throw Error("Selecione o regime e o primeiro mês de atividade no ano.");
   const limit=year==="2026"&&v.regime==="MEI"?null:amount(v.limit,"Limite");
   if(limit===0)throw Error("Informe um limite positivo ou deixe em branco.");
   return {id:year,regime:v.regime,startMonth:+v.startMonth,limit};
 }
 function overview(state,year,today,monthlyFinance){
   if(!yearOK(year))throw Error("Ano inválido.");
   const p=(state.fiscalYears||[]).find(x=>x.id===year),limit=limitFor(p);
   const recorded=new Map((state.fiscalMonths||[]).map(x=>[x.id,x]));
   const months=Array.from({length:12},(_,i)=>{
     const key=monthKey(year,i+1),eligible=i+1>=(p?.startMonth||1)&&key<=today.slice(0,7),r=recorded.get(key);
     const managed=monthlyFinance(state,key);
     return {key,eligible,record:r,gross:r?.gross??null,cash:managed.cash.received/100,services:managed.performance.net/100};
   });
   const applicable=months.filter(x=>x.eligible),known=applicable.filter(x=>x.gross!==null);
   const gross=known.length?known.reduce((s,x)=>s+Math.round(x.gross*100),0)/100:null;
   return {profile:p,limit,months,gross,known:known.length,expected:applicable.length,complete:applicable.length>0&&known.length===applicable.length,percent:limit&&gross!==null?gross/limit*100:null};
 }
 function suggestions(p){
   if(!p||p.id!=="2026"||!["MEI","Simples Nacional"].includes(p.regime))return [];
   const y=p.id,mei=p.regime==="MEI",out=[];
   for(let m=p.startMonth;m<=12;m++){
     const c=monthKey(y,m),due=monthKey(m===12?String(+y+1):y,m===12?1:m+1)+"-20";
     out.push({id:"DAS-"+c,year:y,title:"DAS",competence:c,due});
     if(!mei)out.push({id:"PGDAS-"+c,year:y,title:"PGDAS-D",competence:c,due});
   }
   out.push({id:(mei?"DASN-":"DEFIS-")+y,year:y,title:mei?"DASN-SIMEI":"DEFIS",competence:y,due:String(+y+1)+(mei?"-05-31":"-03-31")});
   return out;
 }
 function simulate(v){
   const base=amount(v.base,"Base mensal"),rbt=amount(v.rbt,"RBT12"),fs=amount(v.fs,"FS12"),fixed=amount(v.fixed,"DAS fixo"),other=amount(v.other,"Percentual de outro cenário",100);
   const scenario=(key)=>{
     const rate=amount(v["rate"+key],"Alíquota nominal",100),deduct=amount(v["deduct"+key],"Parcela a deduzir");
     if(rbt===null||rbt<=0||rate===null||deduct===null)return {rate:null,tax:null,invalid:false};
     const effective=(rbt*rate/100-deduct)/rbt*100;
     if(effective<0||effective>100)return {rate:null,tax:null,invalid:true};
     return {rate:effective,tax:base===null?null:Math.round(base*effective)/100,invalid:false};
   };
   return {factor:rbt>0&&fs!==null?fs/rbt*100:null,fixed,a:scenario("A"),b:scenario("B"),other:base!==null&&other!==null?Math.round(base*other)/100:null};
 }
 // Extract a reference from an official national XML locally. This is deliberately
 // NOT an XSD, signature or current fiscal-status validator; verify on the official portal.
 const nfseNamespace="http://www.sped.fazenda.gov.br/nfse",maxXmlBytes=2*1024*1024;
 function parseInvoiceXml(xml,Parser=globalThis.DOMParser){
   if(typeof xml!=="string"||!xml.trim()||xml.length>maxXmlBytes||/<!\s*(?:DOCTYPE|ENTITY)\b/i.test(xml))throw Error("XML vazio, excessivo ou com declaração não permitida.");
   if(typeof Parser!=="function")throw Error("Este navegador não consegue ler XML.");
   const doc=new Parser().parseFromString(xml,"application/xml"),root=doc.documentElement;
   if(!root||doc.getElementsByTagName("parsererror").length||root.localName!=="NFSe"||root.namespaceURI!==nfseNamespace)throw Error("Selecione o XML da NFS-e do Emissor Nacional, não uma DPS, PDF ou evento.");
   const child=(n,name,required=true)=>{
     if(!n){if(required)throw Error("XML incompleto.");return null}
     const found=Array.from(n.children).filter(x=>x.localName===name&&x.namespaceURI===nfseNamespace);
     if(found.length>1||required&&found.length!==1)throw Error("Campo XML ausente ou ambíguo: "+name+".");
     return found[0]||null;
   };
   const val=(n,name,required=true)=>{
     const el=child(n,name,required);
     if(!el)return "";
     const value=el.textContent.trim();
     if(el.children.length||required&&!value||value.length>500)throw Error("Campo XML inválido: "+name+".");
     return value;
   };
   const info=child(root,"infNFSe"),dps=child(child(info,"DPS"),"infDPS");
   const key=String(info.getAttribute("Id")||"").match(/^NFS(\d{50})$/)?.[1];
   const number=val(info,"nNFSe"),competence=val(dps,"dCompet");
   const date=new Date(competence+"T00:00:00Z");
   if(!key||!/^\d{1,13}$/.test(number)||!/^\d{4}-\d{2}-\d{2}$/.test(competence)||!Number.isFinite(+date)||date.toISOString().slice(0,10)!==competence)throw Error("Chave, número ou data de competência inválidos.");
   if(val(dps,"tpAmb")!=="1")throw Error("O XML não é de produção. Notas de teste não podem ser registradas como emitidas.");
   const issuer=child(info,"emit"),issuerId=val(issuer,"CNPJ",false);
   if(!/^\d{14}$/.test(issuerId))throw Error("O XML precisa identificar o prestador pelo CNPJ.");
   const customer=child(dps,"toma",false);
   const customerId=val(customer,"CPF",false)||val(customer,"CNPJ",false);
   if(customerId&&!/^(\d{11}|\d{14})$/.test(customerId))throw Error("Identificação do tomador inválida.");
   const raw=val(child(child(dps,"valores"),"vServPrest"),"vServ");
   if(!/^\d{1,13}(\.\d{1,2})?$/.test(raw))throw Error("Valor do serviço inválido.");
   const gross=amount(raw,"Valor do serviço",1e13);
   return {key,number,competence,gross,issuerId,issuerName:val(issuer,"xNome",false),customerId,customerName:val(customer,"xNome",false)};
 }
 const referenceKey=value=>String(value||"").match(/(?:^|\D)(\d{50})(?!\d)/)?.[1]||"";
 function assertUniqueInvoice(rows,id,reference){
   const key=referenceKey(reference);
   if(key&&(rows||[]).some(x=>x.id!==id&&referenceKey(x.reference)===key))throw Error("Esta chave já está vinculada a outro atendimento. Confira o registro existente.");
 }
 function invoiceImportRecord(rows,id,invoice,today){
   const old=(rows||[]).find(x=>x.id===id);
   assertUniqueInvoice(rows,id,invoice.key);
   if(old?.status==="Emitida externamente"&&old.reference!==invoice.key)throw Error("Já existe uma nota registrada para este atendimento. Confira a referência anterior antes de alterá-la.");
   const summary="XML nacional · NFS-e nº "+invoice.number+" · Competência "+invoice.competence+" · Valor do serviço R$ "+invoice.gross.toFixed(2).replace(".",",")+" · Referência conferida pela profissional no emissor oficial.";
   const note=summary+(old?.note&&!old.note.startsWith("XML nacional ·")?" · Registro anterior: "+old.note:"");
   if(note.length>500)throw Error("A observação anterior é extensa. Revise o registro manualmente antes de importar.");
   return {id,status:"Emitida externamente",reference:invoice.key,note,recordedAt:today};
 }
 return {regimes,yearOK,monthKey,amount,limitFor,profile,overview,suggestions,simulate,parseInvoiceXml,maxXmlBytes,referenceKey,assertUniqueInvoice,invoiceImportRecord};
})();
