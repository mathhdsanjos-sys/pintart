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
 return {regimes,yearOK,monthKey,amount,limitFor,profile,overview,suggestions,simulate};
})();
