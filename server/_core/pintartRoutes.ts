import type { Express, Request, Response } from "express";
import { parse as parseCookie } from "cookie";
import { jwtVerify } from "jose";
import { arquivos, agendamentos, users, vitrineProdutos, vitrineEventos } from "../../drizzle/schema";
import { eq } from "drizzle-orm";
import { ENV } from "./env";
import { sdk } from "./sdk";
import { requireDb } from "../db";
import { CLIENT_COOKIE, getClienteFromRequest } from "../services/whatsapp";
import { PUBLICAS, salvarArquivo, urlDeArquivo, getArquivo } from "../services/arquivos";
import { processarFila, rodarRotinasDiarias } from "../services/automacoes";

async function isAdmin(req: Request) {
  try {
    const u = await sdk.authenticateRequest(req);
    return u?.role === "admin";
  } catch {
    return false;
  }
}

/** GET /api/file/:id — entrega arquivo privado para dona ou profissional. */
async function serveFile(req: Request, res: Response) {
  const id = Number(req.params.id);
  if (!Number.isInteger(id)) return res.status(400).send("Arquivo inválido");
  const a = await getArquivo(id);
  if (!a) return res.status(404).send("Arquivo não encontrado");
  if (!a.privado) return res.redirect(302, await urlDeArquivo(a));
  let permitido = await isAdmin(req);
  if (!permitido && a.donoClienteId) {
    const c = await getClienteFromRequest(req);
    permitido = c?.id === a.donoClienteId;
  }
  if (!permitido) {
    // Foto de reparo enviada por link (token): aceita sessão criada via confirmar/reparo.
    const c = await getClienteFromRequest(req);
    permitido = !!c && c.id === a.donoClienteId;
  }
  if (!permitido) return res.status(403).send("Sem permissão para este arquivo");
  res.redirect(302, await urlDeArquivo(a));
}

async function handleUpload(req: Request, res: Response) {
  const body = (req.body ?? {}) as { base64?: string; nome?: string; mime?: string; categoria?: string; token?: string };
  if (!body.base64 || !body.nome || !body.mime || !body.categoria) return res.status(400).json({ error: "Dados incompletos." });
  try {
    const admin = await isAdmin(req);
    const cliente = await getClienteFromRequest(req);
    if (admin) {
      const r = await salvarArquivo({ base64: body.base64, nome: body.nome, mime: body.mime, categoria: body.categoria });
      return res.json(r);
    }
    if (cliente && body.categoria === "ficha_foto") {
      const r = await salvarArquivo({ base64: body.base64, nome: body.nome, mime: body.mime, categoria: body.categoria, donoClienteId: cliente.id });
      return res.json(r);
    }
    if (body.categoria === "reparo_foto" && body.token) {
      const db = await requireDb();
      const a = (await db.select().from(agendamentos).where(eq(agendamentos.token, body.token)).limit(1))[0];
      if (!a) return res.status(404).json({ error: "Agendamento não encontrado." });
      const r = await salvarArquivo({ base64: body.base64, nome: body.nome, mime: body.mime, categoria: body.categoria, donoClienteId: a.clienteId });
      return res.json(r);
    }
    if (PUBLICAS.has(body.categoria)) return res.status(403).json({ error: "Upload não permitido." });
    return res.status(403).json({ error: "Upload não permitido." });
  } catch (e) {
    return res.status(400).json({ error: (e as Error).message });
  }
}

/** POST /api/scheduled/automacoes — chamado pelo agendador (heartbeat). */
async function handleScheduled(req: Request, res: Response) {
  const raw = req.headers.cookie ? parseCookie(req.headers.cookie).app_session_id : undefined;
  const auth = String(req.headers.authorization ?? "").replace(/^Bearer\s+/i, "") || raw;
  if (!auth) return res.status(401).json({ error: "Sem credencial" });
  try {
    const secret = new TextEncoder().encode(ENV.cookieSecret);
    const { payload } = await jwtVerify(auth, secret, { algorithms: ["HS256"] });
    if (payload.appId !== ENV.appId || typeof payload.openId !== "string" || !payload.openId.startsWith("cron_")) {
      return res.status(403).json({ error: "Credencial inválida" });
    }
  } catch {
    return res.status(401).json({ error: "Credencial inválida" });
  }
  // Persistência de identidade: apenas registra a execução (idempotência por rotinas com flag diária).
  const db = await requireDb();
  await db
    .insert(users)
    .values({ openId: `cron_automacoes`, name: "Agendador", loginMethod: "cron" })
    .onDuplicateKeyUpdate({ set: { lastSignedIn: new Date() } })
    .catch(() => undefined);
  try {
    const fila = await processarFila();
    const rotinas = await rodarRotinasDiarias();
    return res.json({ ok: true, fila, rotinas });
  } catch (e) {
    console.error("[scheduled] falha", e);
    return res.status(500).json({ error: (e as Error).message });
  }
}

/** GET /r/produto/:id — registra o clique e só então encaminha para a loja externa. */
async function redirectProduto(req: Request, res: Response) {
  const id = Number(req.params.id);
  if (!Number.isInteger(id)) return res.status(400).send("Produto inválido");
  const db = await requireDb();
  const produto = (await db.select().from(vitrineProdutos).where(eq(vitrineProdutos.id, id)).limit(1))[0];
  if (!produto || produto.status !== "ativo") return res.status(404).send("Produto não encontrado");
  try {
    const url = new URL(produto.link);
    const origem = typeof req.query.origem === "string" ? req.query.origem.slice(0, 40) : "direto";
    const sessaoId = typeof req.query.sessao === "string" ? req.query.sessao.slice(0, 64) : null;
    await db.insert(vitrineEventos).values({ tipo: "click", produtoId: produto.id, categoriaId: produto.categoriaId, origem, sessaoId });
    return res.redirect(302, url.toString());
  } catch {
    return res.status(400).send("Link do produto inválido");
  }
}

export function registerPintartRoutes(app: Express) {
  app.post("/api/upload", handleUpload);
  app.get("/api/file/:id", serveFile);
  app.get("/r/produto/:id", redirectProduto);
  app.post("/api/scheduled/automacoes", handleScheduled);
  void arquivos;
}
