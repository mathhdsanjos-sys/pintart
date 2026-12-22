"use strict";
// Offline recovery only: this file intentionally contains no network or Supabase code.
const fs=require("node:fs"),{createHash}=require("node:crypto");

const FORMAT="pintart-local-recovery-v1";
// A stable JSON hash checks an exact reconstruction, including ordering of arrays.
function canonical(value){
 if(value===null||typeof value!=="object")return JSON.stringify(value);
 if(Array.isArray(value))return "["+value.map(canonical).join(",")+"]";
 return "{"+Object.keys(value).sort().map(k=>JSON.stringify(k)+":"+canonical(value[k])).join(",")+"}";
}
const digest=record=>createHash("sha256").update(canonical(record),"utf8").digest("hex");
function sqlite(){
 try{return require("node:sqlite").DatabaseSync}
 catch{throw Error("A recuperação SQLite requer Node.js 22.13 ou mais recente. O modo JSON continua disponível.")}
}
function integrityCheck(db){
 const rows=db.prepare("PRAGMA integrity_check").all();
 if(rows.length!==1||Object.values(rows[0])[0]!=="ok"||db.prepare("PRAGMA foreign_key_check").all().length)
  throw Error("A cópia SQLite não passou na verificação de integridade.");
}
function readRecoveryRecord(filename){
 const DatabaseSync=sqlite(),db=new DatabaseSync(filename,{readOnly:true});
 try{
  db.exec("PRAGMA query_only=ON; PRAGMA foreign_keys=ON;");
  integrityCheck(db);
  const meta=Object.fromEntries(db.prepare("SELECT key,value FROM recovery_meta").all().map(r=>[r.key,r.value]));
  if(meta.format!==FORMAT||!/^([a-f0-9]{64})$/.test(meta.sha256||""))throw Error("Formato da cópia SQLite não reconhecido.");
  const header=JSON.parse(meta.header),payload=Object.fromEntries(db.prepare("SELECT name,value_json FROM recovery_payload ORDER BY name").all().map(r=>[r.name,JSON.parse(r.value_json)]));
  const record={...header,payload};
  const collections=db.prepare("SELECT name,expected_count FROM recovery_groups ORDER BY name").all();
  if(header.scope==="operational"){
   const select=db.prepare("SELECT seq,value_json FROM recovery_rows WHERE group_name=? ORDER BY seq");
   const groupEntries=[],countEntries=[];
   for(const group of collections){
    const rows=select.all(group.name);
    if(rows.length!==group.expected_count||rows.some((r,i)=>r.seq!==i))throw Error("Inventário de recuperação incompleto.");
    groupEntries.push([group.name,rows.map(r=>JSON.parse(r.value_json))]);
    countEntries.push([group.name,group.expected_count]);
   }
   record.records=Object.fromEntries(groupEntries);record.counts=Object.fromEntries(countEntries);
  }else if(collections.length)throw Error("Coleções inesperadas na cópia de gestão.");
  if(digest(record)!==meta.sha256)throw Error("Conteúdo recuperado difere do manifesto local.");
  return record;
 }finally{db.close()}
}
function createRecoveryDatabase(record,filename){
 const DatabaseSync=sqlite(),expected=digest(record),isOperational=record.scope==="operational";
 const header={...record};delete header.payload;
 if(isOperational){delete header.records;delete header.counts}
 // Reserve exclusively, never overwrite an existing file, and keep plaintext private.
 const fd=fs.openSync(filename,"wx",0o600);fs.closeSync(fd);
 let db;
 try{
  db=new DatabaseSync(filename);
  db.exec("PRAGMA journal_mode=DELETE; PRAGMA foreign_keys=ON; BEGIN IMMEDIATE;");
  db.exec(`
   CREATE TABLE recovery_meta(key TEXT PRIMARY KEY,value TEXT NOT NULL);
   CREATE TABLE recovery_payload(name TEXT PRIMARY KEY,value_json TEXT NOT NULL CHECK(json_valid(value_json)));
   CREATE TABLE recovery_groups(name TEXT PRIMARY KEY,expected_count INTEGER NOT NULL CHECK(expected_count>=0));
   CREATE TABLE recovery_rows(group_name TEXT NOT NULL REFERENCES recovery_groups(name),seq INTEGER NOT NULL CHECK(seq>=0),value_json TEXT NOT NULL CHECK(json_valid(value_json)),PRIMARY KEY(group_name,seq));
  `);
  const meta=db.prepare("INSERT INTO recovery_meta(key,value) VALUES(?,?)");
  meta.run("format",FORMAT);meta.run("header",JSON.stringify(header));meta.run("sha256",expected);
  const p=db.prepare("INSERT INTO recovery_payload(name,value_json) VALUES(?,?)");
  for(const [name,val] of Object.entries(record.payload))p.run(name,JSON.stringify(val));
  if(isOperational){
   const g=db.prepare("INSERT INTO recovery_groups(name,expected_count) VALUES(?,?)");
   const r=db.prepare("INSERT INTO recovery_rows(group_name,seq,value_json) VALUES(?,?,?)");
   for(const [name,rows] of Object.entries(record.records)){
    if(!Array.isArray(rows)||record.counts[name]!==rows.length)throw Error("Inventário de recuperação incompleto.");
    g.run(name,rows.length);rows.forEach((row,i)=>r.run(name,i,JSON.stringify(row)));
   }
  }
  db.exec("COMMIT");db.close();db=undefined;
  const restored=readRecoveryRecord(filename);
  if(digest(restored)!==expected)throw Error("Falha no confronto com o backup original.");
  return {groups:Object.keys(restored.records||{}).length,records:Object.values(restored.records||{}).reduce((n,rows)=>n+rows.length,0)};
 }catch(err){
  if(db)try{db.close()}catch{}
  // Only the output reserved by this invocation may be removed.
  try{fs.unlinkSync(filename)}catch{}
  throw err;
 }
}
module.exports={createRecoveryDatabase,readRecoveryRecord};
