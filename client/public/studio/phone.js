/* Brazilian telephone normalization shared by the two portals. */
(function(root){const normalize=(value,required=false)=>{
 const text=String(value??'').trim();if(!text||text==='+55'){if(required)throw Error('Informe o telefone com +55 e o DDD da região.');return ''}
 if(!/^[+0-9 ()-]+$/.test(text)||text.length>30||text.slice(1).includes('+'))throw Error('Informe um telefone brasileiro com +55, DDD e número.');
 let digits=text.replace(/\D/g,'');if(text.startsWith('+')&&!digits.startsWith('55'))throw Error('Use o código do Brasil (+55).');
 if(!text.startsWith('+')&&(digits.length===10||digits.length===11))digits='55'+digits;
 if(!/^55[1-9][0-9][0-9]{8,9}$/.test(digits))throw Error('Informe +55, DDD de 2 dígitos e telefone de 8 ou 9 dígitos.');
 return '+'+digits;
};const actualEmail=v=>{const address=String(v||'').trim();return address.toLowerCase().endsWith('.invalid')?'':address};// Presentation only: canonical telephone and Pix values are preserved for APIs.
const displayPhone=value=>{
 const raw=String(value??'').trim();
 try{const n=normalize(raw);if(!n)return raw;const d=n.slice(3),area=d.slice(0,2),local=d.slice(2);
 return '+55 ('+area+') '+(local.length===9?local[0]+' '+local.slice(1,5)+'-'+local.slice(5):local.slice(0,4)+'-'+local.slice(4));}catch{return raw;}
};
const displayDocument=value=>{
 const raw=String(value??'').trim();if(!/^[\d.\/-]+$/.test(raw))return raw;
 const n=raw.replace(/\D/g,'');
 if(n.length===11)return n.replace(/^(\d{3})(\d{3})(\d{3})(\d{2})$/,'$1.$2.$3-$4');
 if(n.length===14)return n.replace(/^(\d{2})(\d{3})(\d{3})(\d{4})(\d{2})$/,'$1.$2.$3/$4-$5');
 return raw;
};
const displayCep=value=>{const raw=String(value??'').trim();return /^\d{5}-?\d{3}$/.test(raw)?raw.replace(/^(\d{5})-?(\d{3})$/,'$1-$2'):raw};
const displayPix=value=>{const raw=String(value??'').trim();return raw.startsWith('+')?displayPhone(raw):displayDocument(raw)};
const displayField=(name,value,type='text')=>{
 if(type==='tel'||/^(phone|emergency_phone|whatsapp)$/i.test(name))return displayPhone(value);
 if(/^(cpf|cnpj|issuerDocument|issuer_document)$/i.test(name))return displayDocument(value);
 if(/^cep$/i.test(name))return displayCep(value);
 if(/^pix$/i.test(name))return displayPix(value);
 return value??'';
};
const whatsappUrl=value=>{try{const n=normalize(value);return n?'https://wa.me/'+n.slice(1):''}catch{return ''}};
const api=Object.freeze({normalize,actualEmail,displayPhone,displayDocument,displayCep,displayPix,displayField,whatsappUrl});
if(typeof document!=='undefined'&&typeof document.addEventListener==='function')document.addEventListener('focusout',event=>{
 const input=event.target;if(input?.tagName!=='INPUT'||input.readOnly)return;
 const formatted=displayField(input.name,input.value,input.type);
 if(formatted!==input.value)input.value=formatted;
});if(typeof module==='object'&&module.exports)module.exports=api;else root.PintartPhone=api})(globalThis);
