import type { Request, Response } from "express";
import { parse as parseCookie } from "cookie";
import { and, eq, gt } from "drizzle-orm";
import { clientes, sessoesCliente, whatsappMensagens, type Cliente } from "../../drizzle/schema";
import { requireDb } from "../db";
import type { StudioConfig, TemplateKey } from "../config/studioConfig";
import { brDate, spParts } from "../lib/time";

export const CLIENT_COOKIE = "pintart_cliente";
const SESSION_DAYS = 30;

export function cookieOptions(req: Request) {
  const secure = req.protocol === "https" || (req.headers["x-forwarded-proto"] ?? "").toString().includes("https") || !!req.headers.origin?.startsWith("https");
  return { httpOnly: true, sameSite: "none" as const, secure: secure || true, path: "/", maxAge: SESSION_DAYS * 86400 * 1000 };
}

export async function createClientSession(req: Request, res: Response, clienteId: number) {
  const token = crypto.randomUUID().replace(/-/g, "") + crypto.randomUUID().replace(/-/g, "");
  const db = await requireDb();
  const expiraEm = new Date(Date.now() + SESSION_DAYS * 86400_000);
  await db.insert(sessoesCliente).values({ token, clienteId, expiraEm });
  res.cookie(CLIENT_COOKIE, token, cookieOptions(req));
}

export async function clearClientSession(req: Request, res: Response) {
  const raw = req.headers.cookie;
  if (raw) {
    const token = parseCookie(raw)[CLIENT_COOKIE];
    if (token) {
      const db = await requireDb();
      await db.delete(sessoesCliente).where(eq(sessoesCliente.token, token));
    }
  }
  res.clearCookie(CLIENT_COOKIE, { path: "/" });
}

/** Resolve a cliente autenticada a partir do cookie. */
export async function getClienteFromRequest(req: Request): Promise<Cliente | null> {
  const raw = req.headers.cookie;
  if (!raw) return null;
  const token = parseCookie(raw)[CLIENT_COOKIE];
  if (!token) return null;
  const db = await requireDb();
  const rows = await db
    .select({ cliente: clientes })
    .from(sessoesCliente)
    .innerJoin(clientes, eq(clientes.id, sessoesCliente.clienteId))
    .where(and(eq(sessoesCliente.token, token), gt(sessoesCliente.expiraEm, new Date())))
    .limit(1);
  return rows[0]?.cliente ?? null;
}

export function portalBase(cfg: StudioConfig) {
  const u = (cfg.marca.portalUrl || "").replace(/\/+$/, "");
  return u || "";
}

export function links(cfg: StudioConfig) {
  const base = portalBase(cfg);
  return {
    agendamento: `${base}/agendar`,
    album: `${base}/inspiracoes`,
    vitrine: `${base}/loja`,
    conta: `${base}/conta`,
    confirmacao: (token: string) => `${base}/confirmar/${token}`,
    pix: (pix?: string) => pix ?? cfg.marca.chavePix,
  };
}

/** Substitui {{variaveis}} no template. */
export function render(tpl: string, vars: Record<string, string | number | undefined | null>) {
  return tpl.replace(/\{\{\s*([a-z_]+)\s*\}\}/g, (_m, k: string) => {
    const v = vars[k];
    return v === undefined || v === null ? "" : String(v);
  });
}

export function money(cents: number) {
  return `R$ ${(cents / 100).toFixed(2).replace(".", ",")}`;
}

export function primeiroNome(nome: string) {
  return nome.trim().split(/\s+/)[0] ?? nome;
}

type EnvioInput = {
  clienteId?: number | null;
  destinatario: string;
  destinoTipo?: "cliente" | "grupo" | "administradora";
  tipo: (typeof whatsappMensagens.$inferInsert)["tipo"];
  conteudo: string;
  status?: "agendado" | "enviado" | "falhou" | "cancelado";
  agendadoPara?: Date | null;
};

/**
 * Envia (ou registra) uma mensagem. Provedor "outbox" registra como enviada e a
 * mensagem fica visível na Central de WhatsApp do painel.
 */
export async function enviarWhatsapp(cfg: StudioConfig, input: EnvioInput) {
  const db = await requireDb();
  const provedor = cfg.whatsapp.provedor;
  const status = input.status ?? (input.agendadoPara && input.agendadoPara.getTime() > Date.now() ? "agendado" : "enviado");
  let erro: string | null = null;
  if (provedor !== "outbox" && status === "enviado") {
    // Integração real (Evolution / Z-API / Meta) é configurada por segredos; sem
    // credencial o envio é registrado como falho, sem perder a mensagem.
    const ok = await tryProviderSend(cfg, input.destinatario, input.conteudo);
    if (!ok) erro = "Provedor de WhatsApp não configurado";
  }
  await db.insert(whatsappMensagens).values({
    clienteId: input.clienteId ?? null,
    destinatario: input.destinatario,
    destinoTipo: input.destinoTipo ?? "cliente",
    tipo: input.tipo,
    conteudo: input.conteudo,
    status: erro ? "falhou" : status,
    provedor,
    erro,
    agendadoPara: input.agendadoPara ?? null,
    enviadoEm: !erro && status === "enviado" ? new Date() : null,
  });
}

async function tryProviderSend(cfg: StudioConfig, to: string, texto: string): Promise<boolean> {
  try {
    if (cfg.whatsapp.provedor === "evolution" && process.env.EVOLUTION_API_URL && process.env.EVOLUTION_API_KEY) {
      const r = await fetch(`${process.env.EVOLUTION_API_URL.replace(/\/+$/, "")}/message/sendText/${process.env.EVOLUTION_INSTANCE ?? "pintart"}`, {
        method: "POST",
        headers: { "Content-Type": "application/json", apikey: process.env.EVOLUTION_API_KEY },
        body: JSON.stringify({ number: to.replace("+", ""), text: texto }),
      });
      return r.ok;
    }
    if (cfg.whatsapp.provedor === "zapi" && process.env.ZAPI_INSTANCE_ID && process.env.ZAPI_TOKEN) {
      const r = await fetch(`https://api.z-api.io/instances/${process.env.ZAPI_INSTANCE_ID}/token/${process.env.ZAPI_TOKEN}/send-text`, {
        method: "POST",
        headers: { "Content-Type": "application/json", "Client-Token": process.env.ZAPI_CLIENT_TOKEN ?? "" },
        body: JSON.stringify({ phone: to.replace("+", ""), message: texto }),
      });
      return r.ok;
    }
    return false;
  } catch {
    return false;
  }
}

export type TemplateVars = Record<string, string | number | undefined | null>;

export function buildTemplate(cfg: StudioConfig, key: TemplateKey, cliente: Pick<Cliente, "nome"> | null, vars: TemplateVars = {}) {
  const tpl = cfg.whatsapp.templates[key] ?? "";
  const L = links(cfg);
  return render(tpl, {
    nome_cliente: cliente ? primeiroNome(cliente.nome) : "cliente",
    link_agendamento: L.agendamento,
    link_album: L.album,
    nome_studio: cfg.marca.nome,
    ...vars,
  }).trim();
}

export function dentroJanela(cfg: StudioConfig, now = new Date()) {
  const p = spParts(now);
  const min = p.hour * 60 + p.minute;
  const [a, f] = cfg.whatsapp.janelaInicio.split(":").map(Number);
  const [b, g] = cfg.whatsapp.janelaFim.split(":").map(Number);
  return min >= a * 60 + f && min < b * 60 + g;
}

export function formatDataHora(data: string, hora?: string | null) {
  return hora ? `${brDate(data)} às ${hora}` : brDate(data);
}
