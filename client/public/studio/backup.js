"use strict";
(() => {
  // Independent, encrypted export of the application state, not a database dump.
  const FORMAT = "pintart-encrypted-backup", ITERATIONS = 600000;
  const MAX_BYTES = 128 * 1024 * 1024;
  const encoder = new TextEncoder(), decoder = new TextDecoder("utf-8", {fatal:true});
  const aad = version => encoder.encode(FORMAT + ":" + version);
  const operationalKeys = Object.freeze({audit:"version",automation_alerts:"id",cashback_requests:"id",customer_access:"client_id",customer_access_events:"id",financial_month_events:"id",portal_changes:"id",portal_requests:"id",portal_waitlist:"id"});
  const labels = Object.freeze({audit:"Auditoria de versões",automation_alerts:"Alertas",cashback_requests:"Resgates de cashback",customer_access:"Vínculos de acesso",customer_access_events:"Auditoria de acessos",financial_month_events:"Fechamentos financeiros",portal_changes:"Alterações de agendamento",portal_requests:"Solicitações de agendamento",portal_waitlist:"Lista de espera",receipts:"Recibos",phone_identities:"Acessos por telefone",recurring_moves:"Histórico de alterações de recorrência",customer_details:"Dados pessoais e alterações solicitadas",customer_balance_events:"Ajustes de saldo individual",customer_inspiration_uploads:"Fotos privadas das clientes",customer_inspiration_favorites:"Referências salvas",portal_acknowledgments:"Aceites de termos e reajustes",portal_product_events:"Métricas da vitrine",academy_courses:"Cursos privados",academy_modules:"Módulos",academy_lessons:"Aulas",academy_enrollments:"Matrículas",academy_progress:"Progresso das alunas",academy_comments:"Comentários moderados",academy_materials:"Apostilas privadas",academy_certificates:"Certificados",academy_sales:"Vendas de cursos",academy_installments:"Parcelas dos cursos",academy_payments:"Recebimentos dos cursos",academy_payment_adjustments:"Ajustes dos recebimentos dos cursos",finance_evidence:"Comprovantes financeiros privados",finance_export_events:"Auditoria das exportações financeiras",relationship_notices:"Notificações individuais e contatos",relationship_daily_reports:"Relatórios financeiros diários",relationship_daily_pdf:"Cópias históricas dos resumos PDF",relationship_daily_config:"Configuração do resumo diário",email_outbox:"Histórico de avisos por e-mail",email_test_outbox:"Histórico de testes e resumos por e-mail"});
  const b64 = bytes => {
    let binary = "";
    for (let i = 0; i < bytes.length; i += 16384) binary += String.fromCharCode(...bytes.subarray(i, i + 16384));
    return btoa(binary);
  };
  const unb64 = (text, size) => {
    if (typeof text !== "string" || !/^[A-Za-z0-9+/]*={0,2}$/.test(text) || text.length % 4) throw Error("Arquivo de backup inválido.");
    const bytes = Uint8Array.from(atob(text), c => c.charCodeAt(0));
    if (size !== undefined && bytes.length !== size) throw Error("Arquivo de backup inválido.");
    return bytes;
  };
  function cryptoProvider() {
    if (!globalThis.crypto?.subtle) throw Error("Use um navegador atualizado com conexão HTTPS para proteger o backup.");
    return globalThis.crypto;
  }
  async function key(password, salt, usage) {
    const crypto = cryptoProvider();
    const material = await crypto.subtle.importKey("raw", encoder.encode(password), "PBKDF2", false, ["deriveKey"]);
    return crypto.subtle.deriveKey({name:"PBKDF2",hash:"SHA-256",salt,iterations:ITERATIONS}, material, {name:"AES-GCM",length:256}, false, [usage]);
  }
  function validate(record) {
    if (!record || typeof record !== "object" || !["cloud","unsynced"].includes(record.source) ||
        !record.payload || typeof record.payload !== "object" || Array.isArray(record.payload) ||
        typeof record.createdAt !== "string" || !Number.isFinite(Date.parse(record.createdAt)) ||
        (record.source === "cloud" ? !Number.isSafeInteger(record.version) || record.version < 0 : record.version !== null) ||
        !["clients","services","appointments","stock","ledger"].every(k => Array.isArray(record.payload[k]))) {
      throw Error("O conteúdo do arquivo não corresponde a um backup Pintart válido.");
    }
    return record;
  }
  const advancedKeys={...operationalKeys,receipts:"id",phone_identities:"client_id",recurring_moves:"id"};
  const keysFor=record=>record.schemaVersion===11?{...keysFor({schemaVersion:10}),relationship_daily_pdf:"report_id"}:record.schemaVersion===10?{...keysFor({schemaVersion:9}),relationship_notices:"id",relationship_daily_reports:"id",relationship_daily_config:"id",email_outbox:"id",email_test_outbox:"id"}:record.schemaVersion===9?{...keysFor({schemaVersion:8}),finance_evidence:"id",finance_export_events:"id"}:record.schemaVersion===8?{...keysFor({schemaVersion:7}),academy_payment_adjustments:"id"}:record.schemaVersion===7?{...keysFor({schemaVersion:6}),academy_sales:"id",academy_installments:"id",academy_payments:"id"}:record.schemaVersion===6?{...keysFor({schemaVersion:5}),academy_courses:"id",academy_modules:"id",academy_lessons:"id",academy_enrollments:"id",academy_progress:"id",academy_comments:"id",academy_materials:"id",academy_certificates:"id"}:record.schemaVersion===5?{...advancedKeys,customer_details:"client_id",customer_balance_events:"id",customer_inspiration_uploads:"id",customer_inspiration_favorites:"id",portal_acknowledgments:"id",portal_product_events:"id"}:record.schemaVersion===4?{...advancedKeys,customer_details:"client_id",customer_balance_events:"id",customer_inspiration_uploads:"id",customer_inspiration_favorites:"id"}:record.schemaVersion===3?advancedKeys:record.schemaVersion===2?{...operationalKeys,receipts:"id"}:operationalKeys;
  function operational(record) {
    const keys=keysFor(record);
    if(record.scope!=="operational"||record.source!=="cloud"||![1,2,3,4,5,6,7,8,9,10,11].includes(record.schemaVersion)||
       typeof record.capturedAt!=="string"||!Number.isFinite(Date.parse(record.capturedAt))||
       !record.records||!record.counts||Array.isArray(record.records)||Array.isArray(record.counts)||
       Object.keys(record.records).length!==Object.keys(keys).length||Object.keys(record.counts).length!==Object.keys(keys).length)
      throw Error("Inventário operacional inválido.");
    for(const [name,key] of Object.entries(keys)){
      const rows=record.records[name],count=record.counts[name],found=new Set();
      if(!Array.isArray(rows)||!Number.isSafeInteger(count)||rows.length!==count)throw Error("Inventário de registros incompleto: "+labels[name]+".");
      for(const row of rows){
        if(!row||typeof row!=="object"||Array.isArray(row))throw Error("Registro operacional inválido.");
        const id=row[key];
        if((key==="version"?!Number.isSafeInteger(id)||id<0:typeof id!=="string"||!id.trim())||found.has(id))throw Error("Identificador inválido ou duplicado: "+labels[name]+".");
        found.add(id);
      }
    }
    const unique=(name)=>{const rows=record.payload[name];const ids=new Set();
      for(const row of rows){if(typeof row?.id!=="string"||!row.id.trim()||ids.has(row.id))throw Error("Cadastro inválido ou duplicado: "+name+".");ids.add(row.id)}
      return ids;
    };
    const clients=unique("clients"),appointments=unique("appointments"),services=unique("services");unique("stock");unique("ledger");
    const requests=new Set(record.records.portal_requests.map(x=>x.id));
    const warnings=[];
    const missing=(rows,predicate,label)=>{const count=rows.filter(predicate).length;if(count)warnings.push(label+": "+count+" registro(s) para revisão.");};
    missing(record.records.customer_access,x=>!clients.has(x.client_id),"Vínculos sem cliente no backup");
    missing(record.records.portal_requests,x=>!clients.has(x.client_id)||!services.has(x.service_id)||(x.appointment_id&&!appointments.has(x.appointment_id)),"Solicitações com referência histórica ausente");
    missing(record.records.portal_waitlist,x=>!clients.has(x.client_id)||!services.has(x.service_id)||(x.request_id&&!requests.has(x.request_id)),"Lista de espera com referência histórica ausente");
    missing(record.records.portal_changes,x=>!appointments.has(x.appointment_id)||!clients.has(x.client_id),"Alterações com referência histórica ausente");
    missing(record.records.cashback_requests,x=>!appointments.has(x.appointment_id)||!clients.has(x.client_id),"Resgates com referência histórica ausente");
    if(record.schemaVersion>=11){
      const reports=new Map(record.records.relationship_daily_reports.map(row=>[row.id,row]));
      for(const row of record.records.relationship_daily_pdf){
        const report=reports.get(row.report_id),snapshot=row.snapshot;
        if(!report||!snapshot||snapshot.format!=="attendance_pdf"||
           snapshot.from!==report.report_date||snapshot.to!==report.report_date||
           !Number.isSafeInteger(snapshot.version)||snapshot.version<0||snapshot.version!==report.source_version||
           typeof row.created_at!=="string"||!Number.isFinite(Date.parse(row.created_at))||
           !["appointments","ledger","receipts"].every(k=>Array.isArray(snapshot.payload?.[k])))
          throw Error("Cópia do resumo diário inexistente ou incompatível com o relatório.");
      }
    }else if(record.schemaVersion===10&&record.records.relationship_daily_reports.length){
      warnings.push("Formato anterior: não inclui a projeção histórica dos PDFs diários.");
    }
    if(record.schemaVersion>=9){
      for(const row of record.records.finance_evidence){
        if(!["pending","ready","void","abandoned"].includes(row.status)||!Number.isInteger(row.file_size)||row.file_size<1||row.file_size>2097152||!/^[a-f0-9]{64}$/.test(row.sha256||""))throw Error("Metadados de comprovante inválidos.");
        const include=["ready","void"].includes(row.status)||(row.status==="pending"&&row.object_present===true);
        if(include){if(row.object_present!==true)throw Error("Comprovante ausente no backup.");unb64(row.content_base64,row.file_size)}
        else if(row.content_base64!==undefined)throw Error("Comprovante descartado contém conteúdo inesperado.");
      }
      missing(record.records.finance_evidence,x=>x.status==="pending","Envios de comprovantes ainda pendentes");
      missing(record.records.finance_evidence,x=>x.status==="abandoned"&&x.object_present,"Reservas descartadas com arquivo não aceito (somente metadados)");
    }
    return {scope:"operational",groups:Object.keys(keys).map(name=>({name:labels[name],count:record.counts[name]})),warnings};
  }
  function inspect(record){
    validate(record);
    return record.scope==="operational"?operational(record):{scope:"management",groups:[],warnings:["Cópia anterior ou local: não inclui registros privados do portal nem auditorias."]};
  }
  // Comparison is local: neither archive contents nor password are uploaded.
  const stable=value=>value===null||typeof value!=="object"?JSON.stringify(value):Array.isArray(value)?"["+value.map(stable).join(",")+"]":"{"+Object.keys(value).sort().map(k=>JSON.stringify(k)+":"+stable(value[k])).join(",")+"}";
  function compare(record,current){
    if(inspect(record).scope!=="operational"||inspect({...current,createdAt:current.capturedAt}).scope!=="operational")throw Error("Compare somente backups operacionais.");
    const groups=[{name:"Dados de gestão",archived:null,current:null,changed:stable(record.payload)!==stable(current.payload)},...Object.keys({...keysFor(record),...keysFor(current)}).map(key=>({name:labels[key],archived:record.counts[key]??null,current:current.counts[key]??null,changed:stable(record.records[key])!==stable(current.records[key])}))];
    return {archivedVersion:record.version,currentVersion:current.version,groups,identical:record.version===current.version&&groups.every(x=>!x.changed)};
  }
  async function verifyFinanceFiles(record){
    if(record.schemaVersion<9)return;
    for(const row of record.records.finance_evidence){
      if(row.content_base64===undefined)continue;
      const raw=unb64(row.content_base64,row.file_size);
      const hash=Array.from(new Uint8Array(await cryptoProvider().subtle.digest("SHA-256",raw)),b=>b.toString(16).padStart(2,"0")).join("");
      if(hash!==row.sha256)throw Error("Comprovante financeiro com integridade divergente.");
    }
  }
  async function encrypt(snapshot, password) {
    if (typeof password !== "string" || [...password].length < 16 || password.length > 1024) throw Error("Use uma senha exclusiva de backup com pelo menos 16 caracteres.");
    const record = validate({...snapshot,createdAt:new Date().toISOString()});
    const version=record.scope==="operational"?2:1;
    if(version===2){operational(record);await verifyFinanceFiles(record)}
    else if(record.scope!==undefined)throw Error("Escopo de backup desconhecido.");
    const plain = encoder.encode(JSON.stringify(record));
    if (plain.length > MAX_BYTES / 2) throw Error("O backup excede o limite deste exportador; solicite uma cópia administrativa do banco.");
    const crypto = cryptoProvider(), salt = crypto.getRandomValues(new Uint8Array(16)), iv = crypto.getRandomValues(new Uint8Array(12));
    const ciphertext = new Uint8Array(await crypto.subtle.encrypt({name:"AES-GCM",iv,additionalData:aad(version),tagLength:128},await key(password,salt,"encrypt"),plain));
    return JSON.stringify({format:FORMAT,version,kdf:"PBKDF2-SHA256",iterations:ITERATIONS,cipher:"AES-256-GCM",salt:b64(salt),iv:b64(iv),ciphertext:b64(ciphertext)});
  }
  async function decrypt(file, password) {
    if (typeof file !== "string" || file.length > MAX_BYTES || typeof password !== "string" || password.length > 1024) throw Error("Arquivo ou senha inválidos.");
    let envelope;
    try { envelope = JSON.parse(file); } catch { throw Error("Arquivo de backup inválido."); }
    if (!envelope || envelope.format !== FORMAT || ![1,2].includes(envelope.version) || envelope.kdf !== "PBKDF2-SHA256" || envelope.iterations !== ITERATIONS || envelope.cipher !== "AES-256-GCM") throw Error("Formato de backup não reconhecido.");
    const salt=unb64(envelope.salt,16), iv=unb64(envelope.iv,12), ciphertext=unb64(envelope.ciphertext);
    let decrypted;
    try {
      decrypted = await cryptoProvider().subtle.decrypt({name:"AES-GCM",iv,additionalData:aad(envelope.version),tagLength:128},await key(password,salt,"decrypt"),ciphertext);
    } catch { throw Error("Senha incorreta ou arquivo corrompido. Nenhum dado foi alterado."); }
    let record;
    try { record=JSON.parse(decoder.decode(decrypted)); } catch { throw Error("Conteúdo do backup inválido."); }
    validate(record);
    if(envelope.version===2){operational(record);await verifyFinanceFiles(record)}
    else if(record.scope!==undefined)throw Error("Escopo de arquivo inválido.");
    return record;
  }
  window.StudioBackup = Object.freeze({encrypt,decrypt,inspect,compare,maxFileBytes:MAX_BYTES});
})();

