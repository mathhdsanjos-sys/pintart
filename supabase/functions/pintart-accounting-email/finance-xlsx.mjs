"use strict";
// Small dependency-free OOXML writer. Strings are always inline text, never
// formulas; money is a real number cell, not a locale-dependent string.
(function(root,factory){
 const x=factory();if(typeof module==="object"&&module.exports)module.exports=x;else root.StudioFinanceXlsx=Object.freeze(x);
})(typeof window!=="undefined"?window:globalThis,function(){
 const enc=new TextEncoder(),xmlHeader='<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
 const ns="http://schemas.openxmlformats.org/spreadsheetml/2006/main";
 const rel="http://schemas.openxmlformats.org/officeDocument/2006/relationships";
 const pr="http://schemas.openxmlformats.org/package/2006/relationships";
 const x=v=>String(v??"").replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\uFFFE\uFFFF]/g,"").slice(0,32767).replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&apos;"})[c]);
 const crcTable=Uint32Array.from({length:256},(_,i)=>{let c=i;for(let k=0;k<8;k++)c=c&1?0xedb88320^(c>>>1):c>>>1;return c>>>0});
 const crc32=b=>{let c=0xffffffff;for(const n of b)c=crcTable[(c^n)&255]^(c>>>8);return (c^0xffffffff)>>>0};
 function zip(files){
  const parts=[],central=[];let offset=0,clen=0;
  for(const [name,content] of files){
   const n=enc.encode(name),b=content instanceof Uint8Array?content:enc.encode(content),crc=crc32(b),h=new Uint8Array(30+n.length),c=new Uint8Array(46+n.length),hv=new DataView(h.buffer),cv=new DataView(c.buffer);
   hv.setUint32(0,0x04034b50,true);hv.setUint16(4,20,true);hv.setUint16(6,0x800,true);hv.setUint16(12,0x21,true);hv.setUint32(14,crc,true);hv.setUint32(18,b.length,true);hv.setUint32(22,b.length,true);hv.setUint16(26,n.length,true);h.set(n,30);
   cv.setUint32(0,0x02014b50,true);cv.setUint16(4,20,true);cv.setUint16(6,20,true);cv.setUint16(8,0x800,true);cv.setUint16(14,0x21,true);cv.setUint32(16,crc,true);cv.setUint32(20,b.length,true);cv.setUint32(24,b.length,true);cv.setUint16(28,n.length,true);cv.setUint32(42,offset,true);c.set(n,46);
   parts.push(h,b);central.push(c);offset+=h.length+b.length;clen+=c.length;
  }
  const end=new Uint8Array(22),ev=new DataView(end.buffer);ev.setUint32(0,0x06054b50,true);ev.setUint16(8,files.length,true);ev.setUint16(10,files.length,true);ev.setUint32(12,clen,true);ev.setUint32(16,offset,true);
  const out=new Uint8Array(offset+clen+22);let pos=0;for(const b of [...parts,...central,end]){out.set(b,pos);pos+=b.length}return out;
 }
 function column(i){let s="";for(i++;i>0;i=Math.floor((i-1)/26))s=String.fromCharCode(65+(i-1)%26)+s;return s}
 function sheet(rows,moneyColumns){
  const data=rows.map((row,ri)=>'<row r="'+(ri+1)+'">'+row.map((value,ci)=>{
   const addr=column(ci)+(ri+1),style=ri===0?' s="1"':moneyColumns.includes(ci)?' s="2"':'';
   return typeof value==="number"&&Number.isFinite(value)?'<c r="'+addr+'"'+style+'><v>'+value+'</v></c>':'<c r="'+addr+'"'+style+' t="inlineStr"><is><t xml:space="preserve">'+x(value)+'</t></is></c>';
  }).join("")+'</row>').join("");
  const cols=rows[0].map((_,i)=>'<col min="'+(i+1)+'" max="'+(i+1)+'" width="'+(moneyColumns.includes(i)?18:i===0?23:29)+'" customWidth="1"/>').join("");
  return xmlHeader+'<worksheet xmlns="'+ns+'"><sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews><cols>'+cols+'</cols><sheetData>'+data+'</sheetData><autoFilter ref="A1:'+column(rows[0].length-1)+rows.length+'"/></worksheet>';
 }
 function workbook(sheets){
  if(!Array.isArray(sheets)||!sheets.length||sheets.length>20)throw Error("Planilha inválida.");
  const files=[
   ["[Content_Types].xml",xmlHeader+'<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'+sheets.map((_,i)=>'<Override PartName="/xl/worksheets/sheet'+(i+1)+'.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>').join("")+'</Types>'],
   ["_rels/.rels",xmlHeader+'<Relationships xmlns="'+pr+'"><Relationship Id="rId1" Type="'+rel+'/officeDocument" Target="xl/workbook.xml"/></Relationships>'],
   ["xl/workbook.xml",xmlHeader+'<workbook xmlns="'+ns+'" xmlns:r="'+rel+'"><bookViews><workbookView/></bookViews><sheets>'+sheets.map((s,i)=>'<sheet name="'+x(s.name)+'" sheetId="'+(i+1)+'" r:id="rId'+(i+1)+'"/>').join("")+'</sheets></workbook>'],
   ["xl/_rels/workbook.xml.rels",xmlHeader+'<Relationships xmlns="'+pr+'">'+sheets.map((_,i)=>'<Relationship Id="rId'+(i+1)+'" Type="'+rel+'/worksheet" Target="worksheets/sheet'+(i+1)+'.xml"/>').join("")+'<Relationship Id="rIdStyles" Type="'+rel+'/styles" Target="styles.xml"/></Relationships>'],
   ["xl/styles.xml",xmlHeader+'<styleSheet xmlns="'+ns+'"><numFmts count="1"><numFmt numFmtId="164" formatCode="&quot;R$&quot; #,##0.00"/></numFmts><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><color rgb="FFFFFFFF"/><sz val="11"/><name val="Calibri"/></font></fonts><fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FF14283D"/><bgColor indexed="64"/></patternFill></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="3"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFill="1" applyFont="1"/><xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>']
  ];
  sheets.forEach((s,i)=>files.push(["xl/worksheets/sheet"+(i+1)+".xml",sheet(s.rows,s.moneyColumns||[])]));
  return zip(files);
 }
 function report(state,r,center,events=[],metadata=null){
  const c=r.cash,p=r.performance,a=r.adjustments||{},v=n=>Number(n||0)/100;
  const aggregate=(name,rows)=>({name,rows:[["Descrição","Recebido","Pago","A receber","A pagar"],...rows.map(q=>[q.name,v(q.received),v(q.paid),v(q.receivable),v(q.payable)])],moneyColumns:[1,2,3,4]});
  return workbook([
   {name:"Resumo",rows:[["Indicador ("+r.month+")","Valor (R$)"],["Recebido",v(c.received)],["Pago",v(c.paid)],["Saldo",v(c.balance)],["A receber",v(c.receivable)],["A pagar",v(c.payable)],["Taxas vinculadas",v(a.fees)],["Reembolsos vinculados",v(a.refunds)],["Sinais Pix incluídos",v(c.advances)],["Estornos Pix incluídos",v(c.refunds)],["Receita bruta serviços",v(p.gross)],["Descontos cashback",v(p.discount)],["Receita líquida serviços",v(p.net)],["Materiais",v(p.cost)],["Margem estimada (sem despesas)",v(p.margin)]],moneyColumns:[1]},
   aggregate("Centros de custo",r.centers||[]),aggregate("Categorias",r.categories),aggregate("Formas de pagamento",r.paymentMethods||[]),
   {name:"Serviços",rows:[["Serviço","Concluídos","Receita bruta","Desconto","Receita líquida","Materiais","Margem"],...r.services.map(q=>[q.name,q.count,v(q.gross),v(q.discount),v(q.net),v(q.cost),v(q.margin)])],moneyColumns:[2,3,4,5,6]},
   {name:"Lançamentos",rows:[["Data","Tipo","Descrição","Categoria","Centro","Valor (R$)","Status","Forma","Comprovante (referência)","ID","ID relacionado","Pix (R$)","Cartão (R$)","Dinheiro (R$)","Transferência (R$)","Vencimento","Competência"],...(state.ledger||[]).filter(l=>l.date?.startsWith(r.month+"-")).sort((a,b)=>a.date.localeCompare(b.date)||a.id.localeCompare(b.id)).map(l=>[l.date,l.type,l.desc||"",l.cat||"",center(l),Number(l.amount),l.status,l.method||"",l.receiptRef||"",l.id,l.relatedEntryId||"",...["Pix","Cartão","Dinheiro","Transferência"].map(m=>l.method==="Misto"?Number(l.payments?.find(x=>x.method===m)?.amount||0):l.method===m?Number(l.amount):0),l.dueDate||"",l.fixedMonth||""])],moneyColumns:[5,11,12,13,14]},
   ...(metadata?[{name:"Auditoria da exportação",rows:[["Campo","Valor"],["Exportação",metadata.id],["Versão do banco",metadata.version],["Preparado em",metadata.prepared_at],["Situação do mês",metadata.month_state],["SHA-256 do snapshot",metadata.snapshot_hash]]}]:[]),
   {name:"Fechamentos",rows:[["Ação","Data","Justificativa","Versão","Recebido","Pago","A receber","A pagar","Autor (ID)"],...events.map(ev=>[ev.action==="close"?"Fechamento":"Reabertura",ev.at,ev.reason,ev.version,...["received","paid","receivable","payable"].map(k=>ev.snapshot?Number(ev.snapshot[k]):""),ev.actor||""])],moneyColumns:[4,5,6,7]}
  ]);
 }
 return {workbook,report,zip};
});


export default globalThis.StudioFinanceXlsx;
