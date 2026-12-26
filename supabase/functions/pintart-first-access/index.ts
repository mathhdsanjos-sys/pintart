const allowedOrigins=new Set(["https://pintart-esmalteria.netlify.app","https://pintart-esmalteria.pintartesmalteriaa.workers.dev"]);
const baseHeaders={"Access-Control-Allow-Headers":"apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS","Cache-Control":"no-store","Vary":"Origin"};
Deno.serve(async req=>{
 const origin=req.headers.get("origin");
 const headers:Record<string,string>={...baseHeaders};
 if(origin&&allowedOrigins.has(origin))headers["Access-Control-Allow-Origin"]=origin;
 if(req.method==="OPTIONS")return new Response(null,{headers});
 const reply=(v:unknown)=>Response.json(v,{headers});
 try{
 if(req.method!=="POST"||req.headers.get("apikey")!=="sb_publishable_a04Ifz7XA1DEihgkjIM1Ew_Rxm-6dC2"||!origin||!allowedOrigins.has(origin)||Number(req.headers.get("content-length"))>16000)return reply({ok:false});
 const a=await req.json();
 if(typeof a?.cpf!=="string"||typeof a.birth!=="string"||JSON.stringify(a).length>12000)return reply({ok:false});
 const ip=req.headers.get("cf-connecting-ip")||req.headers.get("x-forwarded-for")?.split(",")[0]?.trim();
 if(!ip||!/^[a-f0-9:.]{3,48}$/i.test(ip))return reply({error:true});
 a.origin_ip=ip;
 const key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
 const res=await fetch(Deno.env.get("SUPABASE_URL")+"/rest/v1/rpc/pintart_first_access",{method:"POST",headers:{apikey:key,Authorization:"Bearer "+key,"Content-Type":"application/json"},body:JSON.stringify({a})});
 if(!res.ok)return reply({error:true});
 const r=await res.json();
 if(r.token)return reply({ok:true,token:r.token});
 if(r.pin&&r.recipient){
 const sent=await fetch("https://api.brevo.com/v3/smtp/email",{method:"POST",headers:{"api-key":Deno.env.get("PINTART_BREVO_API_KEY")!,"Content-Type":"application/json"},body:JSON.stringify({sender:{name:"Pintart Esmalteria",email:"pintartesmalteriaa@gmail.com"},to:[{email:r.recipient}],subject:r.status==="recovery_required"?"Pintart | Valide seu acesso":"Pintart | Confirme seu primeiro acesso",textContent:"Seu código de confirmação é "+r.pin+". Ele vale por 10 minutos. Não compartilhe. Se não fez a solicitação, ignore esta mensagem."}),signal:AbortSignal.timeout(8000)});
 if(!sent.ok)return reply({error:true});
 }
 if((r.pin&&r.recipient)||r.waiting===true)return reply({waiting:true,status:r.status==="recovery_required"?"recovery_required":"first_access_required"});
 const allowed=new Set(["invalid_data","invalid_credentials","not_registered","already_registered","rate_limited","contact_studio","invalid_code","recovery_invalid_code","recovery_invalid_data"]);
 return reply({ok:false,status:allowed.has(r.status)?r.status:"invalid_data"});
 }catch{return reply({error:true})}
});