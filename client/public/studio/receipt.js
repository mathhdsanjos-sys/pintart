/* Receipt documents contain only the immutable issuance snapshot, never client notes. */
(function(root,factory){const api=factory();if(typeof module==='object'&&module.exports)module.exports=api;else root.StudioReceipts=api})(globalThis,function(){
 "use strict";
 const methods=Object.freeze(['Pix','Cartão','Cartão de crédito','Cartão de débito','Dinheiro','Transferência','Misto','Outro']);
 const number=r=>'PT-'+String(r.receipt_no).padStart(6,'0');
 const date=v=>/^\d{4}-\d{2}-\d{2}$/.test(v||'')?v.split('-').reverse().join('/'):'—';
 const money=v=>Number(v).toLocaleString('pt-BR',{style:'currency',currency:'BRL'}).replace(/\u00a0/g,' ');
 const clean=v=>String(v??'').replace(/[\u0000-\u001f\u007f]/g,' ').replace(/\s+/g,' ').trim();
 const documentDisplay=v=>{const formatter=globalThis.PintartPhone||(typeof module==='object'&&module.exports?require('./phone.js'):null);return formatter?formatter.displayDocument(v):v;};
 const summary=r=>[
   'RECIBO DE PAGAMENTO '+number(r),
   r.voided_at?'CANCELADO — sem validade.':'Recebemos de '+clean(r.client_name)+' o valor de '+money(r.amount)+'.',
   'Procedimento: '+clean(r.service_name),
   'Data do pagamento: '+date(r.payment_date),
   ...(r.service_date?['Data do procedimento: '+date(r.service_date)]:[]),
   'Forma de pagamento: '+clean(r.payment_method),
   'Emitente: '+clean(r.issuer_name),
   ...(r.issuer_professional?['Responsável: '+clean(r.issuer_professional)]:[]),
   ...(r.issuer_document?['CPF/CNPJ do emitente: '+clean(documentDisplay(r.issuer_document))]:[]),
   ...(r.note?['Informações: '+clean(r.note)]:[]),
   'Este recibo não substitui a nota fiscal.'
 ].join('\n');
 function contact(c){
   const email=String(c?.email||'').trim(),p=String(c?.phone||'').replace(/\D/g,'');
   const phone=/^55\d{10,11}$/.test(p)?p:/^\d{10,11}$/.test(p)?'55'+p:'';
   return {email:!email.toLowerCase().endsWith('.invalid')&&/^[^\s@,;?&#%]+@[^\s@,;?&#%]+\.[^\s@,;?&#%]+$/.test(email)?email:'',phone,consent:c?.consent===true};
 }
 function draft(r,c,channel){
   if(r.voided_at)throw Error('Recibo cancelado não pode ser enviado.');
   const to=contact(c);
   if(!to.consent)throw Error('Confirme a autorização de contato no cadastro da cliente.');
   const body=encodeURIComponent(summary(r));
   if(channel==='email'&&to.email)return 'mailto:'+encodeURIComponent(to.email)+'?subject='+encodeURIComponent('Pintart | Recibo '+number(r))+'&body='+body;
   if(channel==='whatsapp'&&to.phone)return 'https://wa.me/'+to.phone+'?text='+body;
   throw Error('Canal não disponível. Confira o cadastro da cliente.');
 }
 const encoder=new TextEncoder(),bytes=s=>encoder.encode(s);
 const special={'€':128,'‘':145,'’':146,'“':147,'”':148,'–':150,'—':151,'…':133,'™':153};
 const hex=s=>Array.from(String(s),c=>(special[c]??(c.charCodeAt(0)>=32&&c.charCodeAt(0)<=255?c.charCodeAt(0):63)).toString(16).padStart(2,'0')).join('');
 function wrap(value,n=72){
   let words=clean(value).split(' '),lines=[],line='';
   for(let w of words){while(w.length>n){if(line){lines.push(line);line=''}lines.push(w.slice(0,n));w=w.slice(n)}if(!w)continue;if(line&&line.length+1+w.length>n){lines.push(line);line=w}else line+=(line?' ':'')+w}
   if(line)lines.push(line);return lines;
 }
 function buildPdf(r,logo){
   const img=logo instanceof Uint8Array&&logo.length>100&&logo[0]===255&&logo[1]===216;
   let content='',y=645;const pages=[];
   const text=(s,x,y,size=11,bold=false)=>{content+='BT /'+(bold?'F2':'F1')+' '+size+' Tf 0.078 0.157 0.239 rg 1 0 0 1 '+x+' '+y+' Tm <'+hex(s)+'> Tj ET\n'};
   const line=yy=>{content+='0.70 0.54 0.40 RG 0.6 w 46 '+yy+' m 549 '+yy+' l S\n'};
   if(img)content+='q 168 0 0 126 213.5 686 cm /Im1 Do Q\n';
   else text('PINTART ESMALTERIA',170,750,21,true);
   text('RECIBO DE PAGAMENTO',46,670,20,true);text(number(r),440,670,12,true);line(658);
   if(r.voided_at){text('CANCELADO — SEM VALIDADE',46,y,14,true);y-=22;}
   const pageBreak=()=>{pages.push(content);content='';text('RECIBO DE PAGAMENTO — continuação',46,790,15,true);text(number(r),440,790,10,true);line(776);y=754;if(r.voided_at){text('CANCELADO — SEM VALIDADE',46,y,12,true);y-=22}};
   const ensure=h=>{if(y-h<58)pageBreak()};
   const add=(label,value)=>{if(!clean(value))return;for(const l of wrap(label+value,76)){ensure(15);text(l,46,y,10.5);y-=15}y-=3};
   // Names are stored in the database; long names wrap up to an additional page if needed.
   add('Cliente: ',r.client_name);add('Procedimento: ',r.service_name);
   add('Data do pagamento: ',date(r.payment_date));if(r.service_date)add('Data do procedimento: ',date(r.service_date));
   add('Forma de pagamento: ',r.payment_method);
   ensure(60);y-=5;content+='0.96 0.93 0.89 rg 46 '+(y-28)+' 503 42 re f\n';text('VALOR RECEBIDO',58,y,10,true);text(money(r.amount),325,y-7,18,true);y-=47;
   add('Emitente: ',r.issuer_name);add('Responsável: ',r.issuer_professional);add('CPF/CNPJ do emitente: ',documentDisplay(r.issuer_document));
   if(r.note)add('Informações adicionais: ',r.note);
   if(r.voided_at)add('Motivo do cancelamento: ',r.void_reason);
   ensure(48);
   line(y-8);text('Este recibo não substitui a nota fiscal.',46,y-24,10);
   text('Emitido eletronicamente em '+new Intl.DateTimeFormat('pt-BR',{timeZone:'America/Sao_Paulo'}).format(new Date(r.issued_at)),46,y-39,9);
   pages.push(content);
   // Reserve catalog, page tree and shared fonts; compute page object numbers
   // after the optional shared JPEG so every content stream is addressable.
   const first=img?6:5;
   const objects=[
     bytes('<< /Type /Catalog /Pages 2 0 R >>'),
     bytes('<< /Type /Pages /Kids ['+pages.map((_,i)=>(first+2*i)+' 0 R').join(' ')+'] /Count '+pages.length+' >>'),
     bytes('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>'),
     bytes('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>'),
     ...(img?[stream(logo,'/Type /XObject /Subtype /Image /Width 720 /Height 540 /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode')]:[])
   ];
   pages.forEach((page,i)=>{
     objects.push(bytes('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 3 0 R /F2 4 0 R >> '+(img?'/XObject << /Im1 5 0 R >>':'')+' >> /Contents '+(first+2*i+1)+' 0 R >>'),stream(bytes(page)));
   });
   const parts=[bytes('%PDF-1.4\n')],offsets=[0];let len=parts[0].length;
   function append(p){parts.push(p);len+=p.length;}
   objects.forEach((o,i)=>{offsets.push(len);append(bytes((i+1)+' 0 obj\n'));append(o);append(bytes('\nendobj\n'))});
   const xref=len;append(bytes('xref\n0 '+offsets.length+'\n0000000000 65535 f \n'+offsets.slice(1).map(x=>String(x).padStart(10,'0')+' 00000 n \n').join('')+'trailer\n<< /Size '+offsets.length+' /Root 1 0 R >>\nstartxref\n'+xref+'\n%%EOF\n'));
   return concatenate(parts);
 }
 function concatenate(parts){const all=new Uint8Array(parts.reduce((sum,p)=>sum+p.length,0));let offset=0;for(const p of parts){all.set(p,offset);offset+=p.length}return all;}
 function stream(body,dict=''){return concatenate([bytes('<< '+dict+' /Length '+body.length+' >>\nstream\n'),body,bytes('\nendstream')])}
 return Object.freeze({methods,number,date,money,summary,contact,draft,buildPdf});
});
