"use strict";
(function(root,factory){
  const api=factory();
  if(typeof module==="object"&&module.exports)module.exports=api;
  else root.StudioPix=Object.freeze(api);
})(typeof window!=="undefined"?window:globalThis,function(){
  // Static Pix BR Code, according to BCB Manual de Padrões para Iniciação do Pix,
  // section 2.6. No DICT lookup, dynamic charge, webhook or payment verification.
  function key(value){
    const raw=String(value??"").trim();
    if(/^\+[1-9]\d{7,14}$/.test(raw))return raw;
    if(/^\+55[0-9 ()-]+$/.test(raw)){
      const n=raw.replace(/\D/g,"");
      if(/^55[1-9][0-9][0-9]{8,9}$/.test(n))return "+"+n;
    }
    if(/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(raw))return raw.toLowerCase();
    if(raw.length<=77&&/^[\x21-\x7e]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$/.test(raw)&&raw.split("@").length===2)
      return raw.toLowerCase();
    if(/^[0-9.\/-]+$/.test(raw)){
      const n=raw.replace(/\D/g,"");
      if(/^(\d{11}|\d{14})$/.test(n)&&!/^([0-9])\1+$/.test(n))return n;
    }
    throw Error("Chave Pix inválida. Utilize CPF, CNPJ, e-mail, telefone com +55 ou chave aleatória cadastrada no banco.");
  }
  function merchant(value,max,label){
    const text=String(value??"").normalize("NFD").replace(/[\u0300-\u036f]/g,"").toUpperCase().replace(/[^A-Z0-9 .'-]/g," ").replace(/\s+/g," ").trim().slice(0,max).trim();
    if(!text)throw Error("Informe "+label+".");
    return text;
  }
  function tlv(id,value){
    value=String(value);
    if(!/^\d{2}$/.test(id)||!/^[\x20-\x7e]*$/.test(value)||value.length>99)throw Error("Campo Pix inválido.");
    return id+String(value.length).padStart(2,"0")+value;
  }
  function crc16(text){
    let crc=0xffff;
    for(let i=0;i<text.length;i++){
      crc^=text.charCodeAt(i)<<8;
      for(let j=0;j<8;j++)crc=crc&0x8000?((crc<<1)^0x1021)&0xffff:(crc<<1)&0xffff;
    }
    return crc.toString(16).toUpperCase().padStart(4,"0");
  }
  function cents(amount){
    const n=Number(amount),c=Math.round((n+Number.EPSILON)*100);
    if(!Number.isFinite(n)||!Number.isSafeInteger(c)||c<1||c>999999999999||Math.abs(n-c/100)>1e-8)
      throw Error("Valor Pix inválido (mínimo R$ 0,01, até dois decimais).");
    return c;
  }
  function build({pixKey,name,city,amount,txid}){
    const k=key(pixKey),receiver=merchant(name,25,"o nome do recebedor"),place=merchant(city,15,"a cidade do recebedor");
    const tx=String(txid??"").toUpperCase();
    if(!/^[A-Z0-9]{1,25}$/.test(tx))throw Error("Identificador Pix inválido.");
    const total=(cents(amount)/100).toFixed(2);
    const body=tlv("00","01")+tlv("26",tlv("00","br.gov.bcb.pix")+tlv("01",k))+
      tlv("52","0000")+tlv("53","986")+tlv("54",total)+tlv("58","BR")+
      tlv("59",receiver)+tlv("60",place)+tlv("62",tlv("05",tx))+"6304";
    return body+crc16(body);
  }
  function txid(appointmentId,kind){
    const clean=String(appointmentId??"").replace(/[^A-Za-z0-9]/g,"").toUpperCase();
    if(!clean)throw Error("Agendamento inválido.");
    return (kind==="signal"?"S":"P")+clean.slice(0,24);
  }
  function signalAmount(price,percent){
    const p=Number(price),pct=Number(percent);
    if(!Number.isFinite(p)||p<=0||!Number.isFinite(pct)||pct<=0||pct>100)throw Error("Configure um percentual de sinal entre 0 e 100%.");
    const amount=Math.round((p*pct/100+Number.EPSILON)*100)/100;
    cents(amount);return amount;
  }
  return {key,merchant,tlv,crc16,cents,build,txid,signalAmount};
});
