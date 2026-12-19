import crypto from "node:crypto";
import { eq } from "drizzle-orm";
import { arquivos } from "../../drizzle/schema";
import { requireDb } from "../db";
import { storageGetSignedUrl, storagePutPrivate, storagePutPublic } from "../storage";

export const MAX_BYTES = 8 * 1024 * 1024;

/** Categorias privadas (só a dona ou a profissional acessa). */
export const PRIVADAS = new Set(["ficha_foto", "reparo_foto", "comprovante", "material_curso", "documento_cliente"]);
export const PUBLICAS = new Set(["album", "servico_antes", "servico_depois", "produto", "curso_capa", "reparo_foto_publica", "logo"]);
export const CATEGORIAS = [...Array.from(PRIVADAS), ...Array.from(PUBLICAS)];

const MIME_OK = /^(image\/(png|jpe?g|webp|gif|heic|heif)|application\/pdf|video\/(mp4|webm|quicktime)|text\/csv)$/;

function safeName(n: string) {
  return n.normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/[^a-zA-Z0-9._-]+/g, "-").slice(-80) || "arquivo";
}

export async function salvarArquivo(input: { base64: string; nome: string; mime: string; categoria: string; donoClienteId?: number | null }) {
  if (!CATEGORIAS.includes(input.categoria)) throw new Error("Categoria de arquivo inválida.");
  if (!MIME_OK.test(input.mime)) throw new Error("Tipo de arquivo não permitido.");
  const buf = Buffer.from(input.base64.replace(/^data:[^;]+;base64,/, ""), "base64");
  if (!buf.length) throw new Error("Arquivo vazio.");
  if (buf.length > MAX_BYTES) throw new Error("Arquivo maior que 8 MB.");
  const rel = `${input.categoria}/${new Date().toISOString().slice(0, 7)}/${crypto.randomBytes(6).toString("hex")}-${safeName(input.nome)}`;
  const privado = PRIVADAS.has(input.categoria);
  let chave = "";
  let url: string | null = null;
  if (privado) chave = (await storagePutPrivate(rel, buf, input.mime)).key;
  else {
    const r = await storagePutPublic(rel, buf, input.mime);
    chave = r.key;
    url = r.url;
  }
  const db = await requireDb();
  const [res] = await db.insert(arquivos).values({ chave, url, nome: input.nome.slice(0, 240), mime: input.mime, tamanho: buf.length, donoClienteId: input.donoClienteId ?? null, categoria: input.categoria, privado });
  return { id: Number(res.insertId), chave, url };
}

export async function getArquivo(id: number) {
  const db = await requireDb();
  return (await db.select().from(arquivos).where(eq(arquivos.id, id)).limit(1))[0] ?? null;
}

export async function urlDeArquivo(a: { chave: string; url: string | null; privado: boolean }) {
  if (!a.privado && a.url) return a.url;
  return storageGetSignedUrl(a.chave, 900);
}
