/* Brazilian telephone normalization shared by the two portals. */
(function(root){const normalize=(value,required=false)=>{
 const text=String(value??'').trim();if(!text||text==='+55'){if(required)throw Error('Informe o telefone com +55 e o DDD da região.');return ''}
 if(!/^[+0-9 ()-]+$/.test(text)||text.length>30||text.slice(1).includes('+'))throw Error('Informe um telefone brasileiro com +55, DDD e número.');
 let digits=text.replace(/\D/g,'');if(text.startsWith('+')&&!digits.startsWith('55'))throw Error('Use o código do Brasil (+55).');
 if(!text.startsWith('+')&&(digits.length===10||digits.length===11))digits='55'+digits;
 if(!/^55[1-9][0-9][0-9]{8,9}$/.test(digits))throw Error('Informe +55, DDD de 2 dígitos e telefone de 8 ou 9 dígitos.');
 return '+'+digits;
};const actualEmail=v=>{const address=String(v||'').trim();return address.toLowerCase().endsWith('.invalid')?'':address};const api=Object.freeze({normalize,actualEmail});if(typeof module==='object'&&module.exports)module.exports=api;else root.PintartPhone=api})(globalThis);
