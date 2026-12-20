"use strict";
(() => {
  // Independent, encrypted export of the application state, not a database dump.
  const FORMAT = "pintart-encrypted-backup", VERSION = 1, ITERATIONS = 600000;
  const MAX_BYTES = 128 * 1024 * 1024;
  const encoder = new TextEncoder(), decoder = new TextDecoder("utf-8", {fatal:true});
  const aad = encoder.encode(FORMAT + ":" + VERSION);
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
  async function encrypt(snapshot, password) {
    if (typeof password !== "string" || [...password].length < 16 || password.length > 1024) throw Error("Use uma senha exclusiva de backup com pelo menos 16 caracteres.");
    const record = validate({...snapshot,createdAt:new Date().toISOString()});
    const plain = encoder.encode(JSON.stringify(record));
    if (plain.length > MAX_BYTES / 2) throw Error("O backup excede o limite deste exportador; solicite uma cópia administrativa do banco.");
    const crypto = cryptoProvider(), salt = crypto.getRandomValues(new Uint8Array(16)), iv = crypto.getRandomValues(new Uint8Array(12));
    const ciphertext = new Uint8Array(await crypto.subtle.encrypt({name:"AES-GCM",iv,additionalData:aad,tagLength:128},await key(password,salt,"encrypt"),plain));
    return JSON.stringify({format:FORMAT,version:VERSION,kdf:"PBKDF2-SHA256",iterations:ITERATIONS,cipher:"AES-256-GCM",salt:b64(salt),iv:b64(iv),ciphertext:b64(ciphertext)});
  }
  async function decrypt(file, password) {
    if (typeof file !== "string" || file.length > MAX_BYTES || typeof password !== "string" || password.length > 1024) throw Error("Arquivo ou senha inválidos.");
    let envelope;
    try { envelope = JSON.parse(file); } catch { throw Error("Arquivo de backup inválido."); }
    if (!envelope || envelope.format !== FORMAT || envelope.version !== VERSION || envelope.kdf !== "PBKDF2-SHA256" || envelope.iterations !== ITERATIONS || envelope.cipher !== "AES-256-GCM") throw Error("Formato de backup não reconhecido.");
    const salt=unb64(envelope.salt,16), iv=unb64(envelope.iv,12), ciphertext=unb64(envelope.ciphertext);
    let decrypted;
    try {
      decrypted = await cryptoProvider().subtle.decrypt({name:"AES-GCM",iv,additionalData:aad,tagLength:128},await key(password,salt,"decrypt"),ciphertext);
    } catch { throw Error("Senha incorreta ou arquivo corrompido. Nenhum dado foi alterado."); }
    let record;
    try { record=JSON.parse(decoder.decode(decrypted)); } catch { throw Error("Conteúdo do backup inválido."); }
    return validate(record);
  }
  window.StudioBackup = Object.freeze({encrypt,decrypt,maxFileBytes:MAX_BYTES});
})();
