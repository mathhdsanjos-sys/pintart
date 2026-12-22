import { prepareAttachmentTest } from "./attachment-test.mjs";
import { prepareEmailPayload } from "./receipt-attachment.mjs";
// Scheduled Brevo bridge. API credentials are Edge Function secrets, never
// embedded in the database-generated HTTP queue or returned to the caller.
const endpoint = Deno.env.get("SUPABASE_URL");
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
const providerKey = Deno.env.get("PINTART_BREVO_API_KEY");
const configured = typeof providerKey === "string" && providerKey.trim().length >= 20;
const json = (code: number, body: Record<string, unknown>) =>
  new Response(JSON.stringify(body), {status: code, headers: {"Content-Type":"application/json","Cache-Control":"no-store"}});
async function rpc(action: string, args: Record<string, unknown>) {
  if (!endpoint || !serviceKey) throw Error("worker unavailable");
  const res = await fetch(endpoint + "/rest/v1/rpc/pintart_email_transport", {
    method:"POST", headers:{"Content-Type":"application/json",apikey:serviceKey,Authorization:"Bearer "+serviceKey},
    body:JSON.stringify({action,args}), signal:AbortSignal.timeout(10000)
  });
  if (!res.ok) throw Error("worker rpc failed");
  return await res.json();
}
Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return json(405,{ok:false});
  try {
    // Body is capped before parsing; the only allowed argument is a single-use challenge.
    const reader=req.body?.getReader();
    if (!reader) return json(400,{ok:false});
    let count=0;const chunks:Uint8Array[]=[];
    while(true){const r=await reader.read();if(r.done)break;count+=r.value.length;if(count>256){await reader.cancel();return json(413,{ok:false});}chunks.push(r.value);}
    const raw=new Uint8Array(count);let pos=0;for(const chunk of chunks){raw.set(chunk,pos);pos+=chunk.length;}
    const body=JSON.parse(new TextDecoder().decode(raw));
    if (!body || Object.keys(body).length!==1 || !/^[a-f0-9]{64}$/.test(body.challenge||"")) return json(400,{ok:false});
    const claim=await rpc("claim",{challenge:body.challenge,configured,receipt_pdf:true,attachment_test:true,attachment_pdf:true,attachment_combined:true,daily_pdf:true,certificate_pdf:true});
    if (!claim.authorized) return json(403,{ok:false});
    if (!configured || !Array.isArray(claim.ids)) return json(200,{ok:true});
    for(const id of claim.ids.slice(0,10)){
      const item=await rpc("payload",{id});
      if(!item.ok||!item.payload)continue;
      let outcome="unknown",status_code:number|null=null;
      try{
        const res=await fetch("https://api.brevo.com/v3/smtp/email",{
          method:"POST",headers:{"Content-Type":"application/json","Accept":"application/json","api-key":providerKey!},
          body:JSON.stringify(item.attachment_test===true?await prepareAttachmentTest(item):prepareEmailPayload(item)),signal:AbortSignal.timeout(8000)
        });
        status_code=res.status;
        outcome=res.status>=200&&res.status<300?"accepted":res.status>=400&&res.status<500?"failed":"unknown";
        // Do not read or log provider bodies (may contain private addresses).
        await res.body?.cancel();
      }catch{/* unknown: never blindly retry */}
      await rpc("finish",{id,outcome,status_code});
    }
    return json(200,{ok:true});
  }catch{return json(500,{ok:false});}
});

