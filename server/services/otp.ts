import crypto from "node:crypto";
import { and, desc, eq, gte } from "drizzle-orm";
import { otpCodigos } from "../../drizzle/schema";
import { requireDb } from "../db";
import { getConfig } from "../config/studioConfig";
import { buildTemplate, enviarWhatsapp, portalBase } from "./whatsapp";

export type Finalidade = "cadastro" | "login" | "recuperacao" | "confirmacao";

/** Normaliza para E.164 (+55 DD NÚMERO). */
export function normalizePhone(input: string): string | null {
  const digits = String(input || "").replace(/\D/g, "");
  let d = digits;
  if (d.startsWith("0055")) d = d.slice(2);
  if (!d.startsWith("55")) d = `55${d}`;
  // 55 + DDD(2) + 8 ou 9 dígitos
  if (!/^55\d{10,11}$/.test(d)) return null;
  return `+${d}`;
}

export function maskPhone(p: string) {
  return p.replace(/^(\+55\d{2})(\d+)(\d{4})$/, "$1 *****-$3");
}

function hash(code: string, whatsapp: string) {
  return crypto.createHash("sha256").update(`${code}:${whatsapp}:pintart`).digest("hex");
}

const RESEND_SECONDS = 60;
const MAX_PER_HOUR = 5;
const EXPIRES_MIN = 15;

export async function requestOtp(whatsappRaw: string, finalidade: Finalidade) {
  const whatsapp = normalizePhone(whatsappRaw);
  if (!whatsapp) throw new Error("WhatsApp inválido. Use DDD + número.");
  const db = await requireDb();
  const cfg = await getConfig();
  const ultimos = await db
    .select()
    .from(otpCodigos)
    .where(and(eq(otpCodigos.whatsapp, whatsapp), gte(otpCodigos.criadoEm, new Date(Date.now() - 3600_000))))
    .orderBy(desc(otpCodigos.criadoEm));
  if (ultimos[0] && Date.now() - ultimos[0].criadoEm.getTime() < RESEND_SECONDS * 1000) {
    const wait = Math.ceil((RESEND_SECONDS * 1000 - (Date.now() - ultimos[0].criadoEm.getTime())) / 1000);
    return { ok: false as const, error: `Aguarde ${wait}s para pedir um novo código.` };
  }
  if (ultimos.length >= MAX_PER_HOUR) return { ok: false as const, error: "Muitas solicitações. Tente novamente mais tarde." };

  const codigo = String(crypto.randomInt(100000, 1000000));
  const expiraEm = new Date(Date.now() + EXPIRES_MIN * 60_000);
  await db.insert(otpCodigos).values({ whatsapp, codigoHash: hash(codigo, whatsapp), finalidade, expiraEm });
  await enviarWhatsapp(cfg, {
    destinatario: whatsapp,
    tipo: "otp",
    conteudo: buildTemplate(cfg, "otp", null, { codigo }),
  });
  // Modo demonstração (provedor outbox): mostra o código na tela para testes.
  const demo = cfg.whatsapp.provedor === "outbox" ? codigo : undefined;
  return { ok: true as const, whatsapp, demoCodigo: demo, expiraEm };
}

export async function verifyOtp(whatsappRaw: string, codigo: string, finalidade: Finalidade) {
  const whatsapp = normalizePhone(whatsappRaw);
  if (!whatsapp) return { ok: false as const, error: "WhatsApp inválido." };
  const db = await requireDb();
  const rows = await db
    .select()
    .from(otpCodigos)
    .where(and(eq(otpCodigos.whatsapp, whatsapp), eq(otpCodigos.finalidade, finalidade), eq(otpCodigos.usado, false)))
    .orderBy(desc(otpCodigos.criadoEm))
    .limit(1);
  const otp = rows[0];
  if (!otp) return { ok: false as const, error: "Solicite um novo código." };
  if (otp.expiraEm.getTime() < Date.now()) return { ok: false as const, error: "Código expirado. Solicite outro." };
  if (otp.tentativas >= 5) return { ok: false as const, error: "Muitas tentativas. Solicite outro código." };
  if (otp.codigoHash !== hash(String(codigo).trim(), whatsapp)) {
    await db.update(otpCodigos).set({ tentativas: otp.tentativas + 1 }).where(eq(otpCodigos.id, otp.id));
    return { ok: false as const, error: "Código incorreto." };
  }
  await db.update(otpCodigos).set({ usado: true }).where(eq(otpCodigos.id, otp.id));
  return { ok: true as const, whatsapp };
}
