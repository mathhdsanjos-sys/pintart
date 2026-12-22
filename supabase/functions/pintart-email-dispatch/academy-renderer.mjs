"use strict";
((root)=>{
  const video=(input)=>{
    const raw=String(input||"").trim();if(!raw)return "";
    let u;try{u=new URL(raw)}catch{throw Error("Informe um link válido do YouTube ou Vimeo.")}
    if(u.protocol!=="https:"||u.username||u.password||u.port)throw Error("Use um link HTTPS de vídeo.");
    let id="";
    if(["www.youtube.com","youtube.com","m.youtube.com","www.youtube-nocookie.com"].includes(u.hostname)){
      id=u.pathname==="/watch"?u.searchParams.get("v"):u.pathname.match(/^\/(?:embed|shorts)\/([A-Za-z0-9_-]{11})\/?$/)?.[1];
    }else if(u.hostname==="youtu.be")id=u.pathname.match(/^\/([A-Za-z0-9_-]{11})\/?$/)?.[1];
    if(id&&/^[A-Za-z0-9_-]{11}$/.test(id))return "https://www.youtube-nocookie.com/embed/"+id;
    if(["vimeo.com","www.vimeo.com","player.vimeo.com"].includes(u.hostname)){
      const m=u.pathname.match(/^\/(?:video\/)?(\d{1,15})(?:\/([A-Za-z0-9]{1,64}))?\/?$/);
      const h=m?.[2]||u.searchParams.get("h");
      if(m&&(!h||/^[A-Za-z0-9]{1,64}$/.test(h)))return "https://player.vimeo.com/video/"+m[1]+(h?"?h="+h:"");
    }
    throw Error("Use um link de vídeo do YouTube ou Vimeo.");
  };
  const group=input=>{const v=String(input||"").trim();if(v&&!/^https:\/\/(chat\.whatsapp\.com|t\.me)\/[A-Za-z0-9_+/-]+$/.test(v))throw Error("Use um link HTTPS de convite do WhatsApp ou Telegram.");return v};
  const percent=(lessons)=>{const required=lessons.filter(l=>l.required);return required.length?Math.floor(100*required.filter(l=>l.completed).length/required.length):0};
  const ascii=value=>Array.from(String(value??"").normalize("NFC")).map(c=>{const n=c.charCodeAt(0);return n>=32&&n<=126?("[\\()]".includes(c)&&c!=="["&&c!=="]"?"\\"+c:c):n>=160&&n<=255?"\\"+n.toString(8).padStart(3,"0"):"?"}).join("");
  function certificate(c){
    if(!c||!c.student||!c.course||!c.instructor||!c.code||!/^\d{4}-\d{2}-\d{2}$/.test(c.issued_on)||!(Number(c.hours)>0))throw Error("Certificado indisponível.");
    const lines=[],navy="0.08 0.16 0.24",gold="0.69 0.49 0.29";
    const centered=(value,y,max,size,font="F1",color=navy)=>{
      const text=String(value),width=text.length*size*.52;size=Math.min(size,max/(Math.max(1,text.length)*.52));const x=(842-text.length*size*.52)/2;
      lines.push("BT /"+font+" "+size.toFixed(2)+" Tf "+color+" rg "+x.toFixed(2)+" "+y+" Td ("+ascii(text)+") Tj ET");
    };
    const wrap=(value,len)=>{const words=String(value||"").split(/\s+/),result=[];let line="";for(const w of words){if(line&&line.length+w.length+1>len){result.push(line);line=""}line+=(line?" ":"")+w}if(line)result.push(line);return result};
    lines.push("0.99 0.97 0.94 rg 0 0 842 595 re f",gold+" RG 2 w 28 28 786 539 re S",navy+" RG .5 w 36 36 770 523 re S");
    centered("PINTART ESMALTERIA",510,700,26,"F2",gold);
    centered("CERTIFICADO DE CONCLUSÃO",444,700,31,"F2");
    centered("Certificamos que",397,700,17);
    centered(c.student,350,710,38,"F2");
    centered("concluiu o curso / workshop",311,700,17);
    centered(c.course,270,710,28,"F2");
    centered("Carga horária: "+Number(c.hours).toLocaleString("pt-BR")+" h   |   Conclusão: "+c.issued_on.split("-").reverse().join("/"),230,700,16);
    wrap(c.certificate_text,88).slice(0,4).forEach((line,i)=>centered(line,200-i*17,700,13));
    centered(c.instructor,106,700,18,"F2");
    centered("Instrutora",87,700,12);
    centered("Código de validação: "+c.code,54,720,11);
    centered("Valide em: pintart-esmalteria.netlify.app/studio/cliente.html?certificado=1",40,720,9);
    const stream=lines.join("\n"),objects=["<< /Type /Catalog /Pages 2 0 R >>","<< /Type /Pages /Count 1 /Kids [3 0 R] >>","<< /Type /Page /Parent 2 0 R /MediaBox [0 0 842 595] /Resources << /Font << /F1 4 0 R /F2 5 0 R >> >> /Contents 6 0 R >>","<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>","<< /Type /Font /Subtype /Type1 /BaseFont /Times-Bold /Encoding /WinAnsiEncoding >>","<< /Length "+stream.length+" >>\nstream\n"+stream+"\nendstream"];
    let pdf="%PDF-1.4\n",offsets=[0];objects.forEach((obj,i)=>{offsets.push(pdf.length);pdf+=(i+1)+" 0 obj\n"+obj+"\nendobj\n"});const xref=pdf.length;
    pdf+="xref\n0 "+offsets.length+"\n0000000000 65535 f \n"+offsets.slice(1).map(x=>String(x).padStart(10,"0")+" 00000 n \n").join("")+"trailer\n<< /Size "+offsets.length+" /Root 1 0 R >>\nstartxref\n"+xref+"\n%%EOF\n";
    return new TextEncoder().encode(pdf);
  }
  function download(bytes,title){
    const blob=new Blob([bytes],{type:"application/pdf"}),url=URL.createObjectURL(blob),a=document.createElement("a");
    a.href=url;a.download=String(title||"Documento").replace(/[^\p{L}\p{N} _-]/gu,"_").slice(0,100)+".pdf";document.body.appendChild(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),30000);
  }
  const pdfBytes=base64=>Uint8Array.from(atob(base64),c=>c.charCodeAt(0));
  async function upload(file){
    if(!file||file.size<5||file.size>1000000)throw Error("Selecione um PDF de até 1 MB.");
    const bytes=new Uint8Array(await file.arrayBuffer());if(String.fromCharCode(...bytes.subarray(0,5))!=="%PDF-")throw Error("O arquivo precisa ser um PDF.");
    let binary="";for(let i=0;i<bytes.length;i+=16384)binary+=String.fromCharCode(...bytes.subarray(i,i+16384));return btoa(binary);
  }
  function salePlan(gross,discount,count,firstDue){
    const cents=v=>{if(!/^[0-9]{1,7}(?:[.][0-9]{1,2})?$/.test(String(v)))throw Error("Informe um valor válido com até dois decimais.");const n=Math.round(Number(v)*100);if(n>100000000)throw Error("Valor acima do limite.");return n};
    const g=cents(gross),d=cents(discount),n=Number(count),total=g-d;
    if(g<=0||d>g||!Number.isInteger(n)||n<1||n>12||total>0&&total<n)throw Error("Confira valor, desconto e número de parcelas.");
    const dt=new Date(firstDue+"T00:00:00Z");
    if(!/^\d{4}-\d{2}-\d{2}$/.test(firstDue)||!Number.isFinite(dt.valueOf())||dt.toISOString().slice(0,10)!==firstDue)throw Error("Informe um vencimento válido.");
    const installments=total===0?[]:Array.from({length:n},(_,i)=>{
      const month=new Date(Date.UTC(dt.getUTCFullYear(),dt.getUTCMonth()+i,1)),last=new Date(Date.UTC(month.getUTCFullYear(),month.getUTCMonth()+1,0)).getUTCDate();
      month.setUTCDate(Math.min(dt.getUTCDate(),last));
      return {date:month.toISOString().slice(0,10),amount:(Math.floor(total/n)+(i<total%n?1:0))/100};
    });
    return {total:total/100,installments};
  }
  function inviteWhatsApp(phone,message){
    const raw=String(phone||"");if(!/^\+?[\d ().-]+$/.test(raw)||typeof message!=="string"||!message.trim())return "";
    const digits=raw.replace(/\D/g,"");
    return /^55[1-9][0-9]\d{8,9}$/.test(digits)?"https://wa.me/"+digits+"?text="+encodeURIComponent(message):"";
  }
  const api=Object.freeze({video,group,percent,certificate,download,pdfBytes,upload,salePlan,inviteWhatsApp});if(typeof module!=="undefined"&&module.exports)module.exports=api;else root.StudioAcademy=api;
})(typeof window!=="undefined"?window:globalThis);


export default globalThis.StudioAcademy;
