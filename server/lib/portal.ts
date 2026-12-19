import type { Request } from "express";
import { z } from "zod";
import { getConfig, type StudioConfig } from "../config/studioConfig";

/** Origem pública da requisição (respeita proxies). */
export function originOf(req: Request): string {
  const proto = String(req.headers["x-forwarded-proto"] ?? req.protocol ?? "https").split(",")[0].trim();
  const host = String(req.headers["x-forwarded-host"] ?? req.headers.host ?? "").split(",")[0].trim();
  return host ? `${proto}://${host}` : "";
}

/** Configuração com o portal resolvido para gerar links absolutos no WhatsApp. */
export async function cfgFor(req?: Request): Promise<StudioConfig> {
  const cfg = await getConfig();
  const base = cfg.marca.portalUrl || (req ? originOf(req) : "");
  if (!base || base === cfg.marca.portalUrl) return cfg;
  return { ...cfg, marca: { ...cfg.marca, portalUrl: base } };
}

export const zDate = z.string().regex(/^\d{4}-\d{2}-\d{2}$/, "Data inválida");
export const zHora = z.string().regex(/^\d{2}:\d{2}$/, "Hora inválida");
export const zPhone = z.string().min(10, "Informe DDD + número").max(20);
export const zToken = z.string().min(8).max(64);

export const zPagamento = z.enum(["pix", "dinheiro", "credito", "debito", "transferencia", "nao_informado"]);

export const zCadastro = z.object({
  nome: z.string().min(2, "Informe seu nome").max(160),
  whatsapp: zPhone,
  email: z.string().email("E-mail inválido").optional().or(z.literal("")),
  nascimento: zDate.optional().or(z.literal("")),
  canalPreferido: z.enum(["whatsapp", "email", "ambos"]).default("whatsapp"),
  indicadaPor: z.string().max(160).optional(),
  consentLembretes: z.boolean().default(true),
  consentPromo: z.boolean().default(true),
  termo: z.object({ versao: z.string(), itens: z.array(z.object({ item: z.string(), aceito: z.boolean() })) }),
});

export function brl(cents: number) {
  return (cents / 100).toLocaleString("pt-BR", { style: "currency", currency: "BRL" });
}
