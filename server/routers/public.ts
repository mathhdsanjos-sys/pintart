import { TRPCError } from "@trpc/server";
import { and, asc, desc, eq, gte, inArray, lte } from "drizzle-orm";
import { z } from "zod";
import {
  albumInspiracoes,
  categoriasServico,
  clientes,
  comunicadoAceites,
  comunicados,
  cursos,
  fidelidadeMovimentos,
  servicoFotos,
  servicoVideos,
  servicos,
  termoAceites,
  timelineEventos,
  visitantes,
  vitrineCategorias,
  vitrineEventos,
  vitrineProdutos,
} from "../../drizzle/schema";
import { requireDb } from "../db";
import { publicProcedure, router } from "../_core/trpc";
import { cfgFor, zCadastro, zDate, zHora, zPhone, zToken } from "../lib/portal";
import { normalizePhone, requestOtp, verifyOtp } from "../services/otp";
import { clearClientSession, createClientSession } from "../services/whatsapp";
import {
  addTimeline,
  agendamentoPorToken,
  confirmarVaga,
  criarAgendamento,
  disponibilidade,
  entrarListaEspera,
  logAudit,
  requisitarReparo,
  responderLembrete,
  vagaPorToken,
} from "../services/booking";
import { creditoDoAtendimento } from "../domain/fidelidade";
import { getConfig } from "../config/studioConfig";
import { addDays, brDate, todaySP } from "../lib/time";

const zSessao = z.string().min(8).max(64);

async function criarOuObterCliente(cadastro: z.infer<typeof zCadastro>) {
  const db = await requireDb();
  const whatsapp = normalizePhone(cadastro.whatsapp);
  if (!whatsapp) throw new TRPCError({ code: "BAD_REQUEST", message: "WhatsApp inválido." });
  const existente = (await db.select().from(clientes).where(eq(clientes.whatsapp, whatsapp)).limit(1))[0];
  if (existente) return { cliente: existente, novo: false };
  const cfg = await getConfig();
  const [res] = await db.insert(clientes).values({
    nome: cadastro.nome.trim(),
    whatsapp,
    email: cadastro.email || null,
    nascimento: cadastro.nascimento || null,
    canalPreferido: cadastro.canalPreferido,
    indicadaPor: cadastro.indicadaPor || null,
    consentLembretes: cadastro.consentLembretes,
    consentPromo: cadastro.consentPromo,
    termoAceitoEm: new Date(),
    termoVersao: cadastro.termo.versao,
  });
  const id = Number(res.insertId);
  await db.insert(termoAceites).values({ clienteId: id, versao: cadastro.termo.versao, respostas: cadastro.termo.itens });
  await addTimeline(id, "cadastro", "Cadastro no portal", { descricao: cadastro.indicadaPor ? `Indicada por ${cadastro.indicadaPor}` : null });
  // Bônus de indicação para quem indicou.
  if (cadastro.indicadaPor && cfg.fidelidade.ativo && cfg.fidelidade.bonusIndicacaoPontos > 0) {
    const todos = await db.select().from(clientes);
    const alvo = cadastro.indicadaPor.replace(/\D/g, "");
    const indicadora = todos.find(c =>
      c.id !== id &&
      (alvo.length >= 10 ? c.whatsapp.replace(/\D/g, "").endsWith(alvo.slice(-11)) : c.nome.trim().toLowerCase() === cadastro.indicadaPor!.trim().toLowerCase()),
    );
    if (indicadora) {
      const expiraEm = cfg.fidelidade.validadeDias ? addDays(todaySP(), cfg.fidelidade.validadeDias) : null;
      await db.insert(fidelidadeMovimentos).values({
        clienteId: indicadora.id,
        tipo: "bonus_indicacao",
        valor: cfg.fidelidade.bonusIndicacaoPontos,
        motivo: `Indicação de ${cadastro.nome}`,
        expiraEm,
      });
      await addTimeline(indicadora.id, "fidelidade", "Bônus por indicação", { descricao: `Você indicou ${cadastro.nome.split(" ")[0]}.` });
    }
  }
  const cliente = (await db.select().from(clientes).where(eq(clientes.id, id)).limit(1))[0]!;
  return { cliente, novo: true };
}

async function registrarVisitante(sessaoId?: string | null) {
  if (!sessaoId) return;
  const db = await requireDb();
  await db.insert(visitantes).values({ sessaoId }).onDuplicateKeyUpdate({ set: { sessaoId } });
}

export const publicRouter = router({
  /** Configuração pública exibida no portal. */
  config: publicProcedure.query(async () => {
    const cfg = await getConfig();
    return {
      marca: { nome: cfg.marca.nome, slogan: cfg.marca.slogan, profissional: cfg.marca.profissional, whatsapp: cfg.marca.whatsapp, instagram: cfg.marca.instagram, endereco: cfg.marca.endereco, versao: cfg.marca.versao, chavePix: cfg.marca.chavePix },
      funcionamento: cfg.funcionamento,
      agenda: { janelaMeses: cfg.agenda.janelaMeses, dataInicial: cfg.agenda.dataInicial, liberacaoProgressiva: cfg.agenda.liberacaoProgressiva, antecedenciaMinimaHoras: cfg.agenda.antecedenciaMinimaHoras, bloqueios: cfg.agenda.bloqueios },
      termo: cfg.termo,
      fidelidade: { ativo: cfg.fidelidade.ativo, modelo: cfg.fidelidade.modelo, cashbackPercentual: cfg.fidelidade.cashbackPercentual, pontosPorReal: cfg.fidelidade.pontosPorReal, saldoMinimoResgate: cfg.fidelidade.saldoMinimoResgate, descontoMaximoPct: cfg.fidelidade.descontoMaximoPct, validadeDias: cfg.fidelidade.validadeDias },
      faltas: { toleranciaAtrasoMin: cfg.faltas.toleranciaAtrasoMin },
      reparo: cfg.reparo,
      listaEspera: { ativo: cfg.listaEspera.ativo, expiracaoMin: cfg.listaEspera.expiracaoMin },
      vitrine: { visivel: cfg.vitrine.visivel },
    };
  }),

  eu: publicProcedure.query(({ ctx }) => (ctx.cliente ? { id: ctx.cliente.id, nome: ctx.cliente.nome, whatsapp: ctx.cliente.whatsapp } : null)),

  catalogo: publicProcedure.query(async () => {
    const db = await requireDb();
    const [cats, servs, fotos, videos] = await Promise.all([
      db.select().from(categoriasServico).where(eq(categoriasServico.ativo, true)).orderBy(categoriasServico.ordem),
      db.select().from(servicos).where(eq(servicos.status, "ativo")).orderBy(servicos.ordem),
      db.select().from(servicoFotos).where(eq(servicoFotos.visivel, true)).orderBy(desc(servicoFotos.capa), servicoFotos.id),
      db.select().from(servicoVideos).where(eq(servicoVideos.ativo, true)).orderBy(servicoVideos.ordem),
    ]);
    return cats.map(c => ({
      ...c,
      servicos: servs.filter(s => s.categoriaId === c.id).map(s => ({ ...s, fotos: fotos.filter(f => f.servicoId === s.id), videos: videos.filter(v => v.servicoId === s.id) })),
      videos: videos.filter(v => v.categoriaId === c.id && !v.servicoId),
    }));
  }),

  disponibilidade: publicProcedure
    .input(z.object({ servicoId: z.number().int(), from: zDate, to: zDate }))
    .query(async ({ ctx, input }) => disponibilidade({ servicoId: input.servicoId, from: input.from, to: input.to, clienteId: ctx.cliente?.id ?? null })),

  inspiracoes: publicProcedure.query(async () => {
    const db = await requireDb();
    return db.select().from(albumInspiracoes).where(eq(albumInspiracoes.visivel, true)).orderBy(albumInspiracoes.ordem, desc(albumInspiracoes.id));
  }),

  vitrine: publicProcedure.query(async () => {
    const db = await requireDb();
    const [cats, prods] = await Promise.all([
      db.select().from(vitrineCategorias).where(eq(vitrineCategorias.ativo, true)).orderBy(vitrineCategorias.ordem),
      db.select().from(vitrineProdutos).where(eq(vitrineProdutos.status, "ativo")).orderBy(desc(vitrineProdutos.destaque), vitrineProdutos.ordem),
    ]);
    return cats.map(c => ({ ...c, produtos: prods.filter(p => p.categoriaId === c.id) }));
  }),

  eventoVitrine: publicProcedure
    .input(z.object({ tipo: z.enum(["view_vitrine", "view_produto", "click"]), produtoId: z.number().optional(), categoriaId: z.number().optional(), sessaoId: zSessao.optional(), origem: z.string().max(40).optional() }))
    .mutation(async ({ input }) => {
      const db = await requireDb();
      await registrarVisitante(input.sessaoId);
      await db.insert(vitrineEventos).values({ tipo: input.tipo, produtoId: input.produtoId ?? null, categoriaId: input.categoriaId ?? null, sessaoId: input.sessaoId ?? null, origem: input.origem ?? "direto" });
      return { ok: true };
    }),

  comunicadoAtivo: publicProcedure.input(z.object({ sessaoId: zSessao.optional() }).optional()).query(async ({ input }) => {
    const db = await requireDb();
    const now = new Date();
    const lista = await db
      .select()
      .from(comunicados)
      .where(and(eq(comunicados.ativo, true), lte(comunicados.inicioEm, now), gte(comunicados.fimEm, now)))
      .orderBy(desc(comunicados.criadoEm));
    if (!lista.length) return null;
    const aceitos = input?.sessaoId
      ? (await db.select().from(comunicadoAceites).where(eq(comunicadoAceites.visitanteId, input.sessaoId))).map(a => a.comunicadoId)
      : [];
    return lista.find(c => !aceitos.includes(c.id)) ?? null;
  }),

  aceitarComunicado: publicProcedure
    .input(z.object({ comunicadoId: z.number().int(), sessaoId: zSessao }))
    .mutation(async ({ input }) => {
      const db = await requireDb();
      await registrarVisitante(input.sessaoId);
      await db.insert(comunicadoAceites).values({ comunicadoId: input.comunicadoId, visitanteId: input.sessaoId }).onDuplicateKeyUpdate({ set: { comunicadoId: input.comunicadoId } });
      return { ok: true };
    }),

  cursosPublicos: publicProcedure.query(async () => {
    const db = await requireDb();
    return db.select({ id: cursos.id, titulo: cursos.titulo, descricao: cursos.descricao, cargaHorariaH: cursos.cargaHorariaH, precoCentavos: cursos.precoCentavos, imagemUrl: cursos.imagemUrl, instrutora: cursos.instrutora }).from(cursos).where(eq(cursos.status, "publicado")).orderBy(cursos.ordem);
  }),

  pedirCodigo: publicProcedure
    .input(z.object({ whatsapp: zPhone, finalidade: z.enum(["cadastro", "login"]) }))
    .mutation(async ({ input }) => {
      if (input.finalidade === "login") {
        const db = await requireDb();
        const w = normalizePhone(input.whatsapp);
        const existe = w && (await db.select({ id: clientes.id }).from(clientes).where(eq(clientes.whatsapp, w)).limit(1))[0];
        if (!existe) return { ok: false as const, error: "Não encontramos seu cadastro. Faça o cadastro rápido primeiro.", precisaCadastro: true };
      }
      const r = await requestOtp(input.whatsapp, input.finalidade);
      if (!r.ok) return { ok: false as const, error: r.error, precisaCadastro: false };
      return { ok: true as const, whatsapp: r.whatsapp, demoCodigo: r.demoCodigo };
    }),

  cadastrar: publicProcedure.input(zCadastro.extend({ codigo: z.string().min(6).max(6) })).mutation(async ({ ctx, input }) => {
    const v = await verifyOtp(input.whatsapp, input.codigo, "cadastro");
    if (!v.ok) throw new TRPCError({ code: "BAD_REQUEST", message: v.error });
    const { cliente, novo } = await criarOuObterCliente(input);
    await createClientSession(ctx.req, ctx.res, cliente.id);
    return { cliente: { id: cliente.id, nome: cliente.nome, whatsapp: cliente.whatsapp }, novo };
  }),

  entrar: publicProcedure
    .input(z.object({ whatsapp: zPhone, codigo: z.string().min(6).max(6) }))
    .mutation(async ({ ctx, input }) => {
      const v = await verifyOtp(input.whatsapp, input.codigo, "login");
      if (!v.ok) throw new TRPCError({ code: "BAD_REQUEST", message: v.error });
      const db = await requireDb();
      const cliente = (await db.select().from(clientes).where(eq(clientes.whatsapp, v.whatsapp)).limit(1))[0];
      if (!cliente) throw new TRPCError({ code: "NOT_FOUND", message: "Cadastro não encontrado." });
      await createClientSession(ctx.req, ctx.res, cliente.id);
      return { cliente: { id: cliente.id, nome: cliente.nome, whatsapp: cliente.whatsapp } };
    }),

  sair: publicProcedure.mutation(async ({ ctx }) => {
    await clearClientSession(ctx.req, ctx.res);
    return { ok: true };
  }),

  agendar: publicProcedure
    .input(
      z.object({
        servicoId: z.number().int(),
        data: zDate,
        hora: zHora,
        inspiracaoId: z.number().int().optional(),
        referenciaUrl: z.string().url().max(600).optional().or(z.literal("")),
        usarFidelidade: z.boolean().default(false),
        aceiteAvisoReajuste: z.boolean().default(false),
        observacoes: z.string().max(600).optional(),
        cadastro: zCadastro.extend({ codigo: z.string().min(6).max(6) }).optional(),
      }),
    )
    .mutation(async ({ ctx, input }) => {
      let clienteId = ctx.cliente?.id ?? null;
      if (!clienteId) {
        if (!input.cadastro) throw new TRPCError({ code: "PRECONDITION_FAILED", message: "Faça o cadastro rápido para concluir o agendamento." });
        const v = await verifyOtp(input.cadastro.whatsapp, input.cadastro.codigo, "cadastro");
        if (!v.ok) throw new TRPCError({ code: "BAD_REQUEST", message: v.error });
        const { cliente } = await criarOuObterCliente(input.cadastro);
        clienteId = cliente.id;
        await createClientSession(ctx.req, ctx.res, cliente.id);
      }
      const r = await criarAgendamento({
        clienteId,
        servicoId: input.servicoId,
        data: input.data,
        hora: input.hora,
        inspiracaoId: input.inspiracaoId ?? null,
        referenciaUrl: input.referenciaUrl || null,
        usarFidelidade: input.usarFidelidade,
        aceiteAvisoReajuste: input.aceiteAvisoReajuste,
        observacoes: input.observacoes ?? null,
        req: ctx.req,
      });
      return r;
    }),

  listaEspera: publicProcedure
    .input(z.object({ dataDesejada: zDate, servicoId: z.number().int(), periodo: z.enum(["manha", "tarde", "qualquer"]).default("qualquer"), sessaoId: zSessao.optional() }))
    .mutation(async ({ ctx, input }) => {
      if (!ctx.cliente) throw new TRPCError({ code: "PRECONDITION_FAILED", message: "Entre no portal para entrar na lista de espera." });
      await registrarVisitante(input.sessaoId);
      return entrarListaEspera({ clienteId: ctx.cliente.id, dataDesejada: input.dataDesejada, servicoId: input.servicoId, periodo: input.periodo });
    }),

  vaga: publicProcedure.input(z.object({ token: zToken })).query(async ({ input }) => {
    const v = await vagaPorToken(input.token);
    if (!v || !v.cliente || !v.servico) return null;
    const expirada = v.item.status !== "notificada" || !v.item.expiraEm || v.item.expiraEm < new Date();
    return {
      status: v.item.status,
      expirada,
      data: v.item.dataDesejada,
      hora: v.item.vagaHora,
      expiraEm: v.item.expiraEm,
      periodo: v.item.periodo,
      cliente: v.cliente.nome.split(" ")[0],
      servico: v.servico.nome,
    };
  }),

  confirmarVaga: publicProcedure.input(z.object({ token: zToken })).mutation(async ({ ctx, input }) => {
    const r = await confirmarVaga(input.token);
    if (r.ok) {
      const v = await vagaPorToken(input.token);
      if (v?.cliente) await createClientSession(ctx.req, ctx.res, v.cliente.id);
    }
    return r;
  }),

  lembrete: publicProcedure.input(z.object({ token: zToken })).query(async ({ input }) => {
    const v = await agendamentoPorToken(input.token);
    if (!v || !v.cliente || !v.servico) return null;
    const cfg = await getConfig();
    return {
      id: v.a.id,
      status: v.a.status,
      data: v.a.data,
      hora: v.a.horaInicio,
      duracaoMin: v.a.duracaoMin,
      servico: v.servico.nome,
      valor: v.a.valorFinalCentavos,
      cliente: v.cliente.nome.split(" ")[0],
      reparoMinutosPorUnha: cfg.reparo.minutosPorUnha,
      reparoCustoPorUnhaCentavos: cfg.reparo.custoPorUnhaCentavos,
      podeAlterar: ["pendente", "confirmado"].includes(v.a.status),
      noPassado: v.a.data < todaySP(),
    };
  }),

  responderLembrete: publicProcedure
    .input(z.object({ token: zToken, acao: z.enum(["confirmar", "reagendar", "cancelar"]), motivo: z.string().max(240).optional() }))
    .mutation(async ({ input }) => responderLembrete(input.token, input.acao, input.motivo ?? null)),

  reparo: publicProcedure
    .input(
      z.object({
        token: zToken,
        quantidadeUnhas: z.number().int().min(1).max(10),
        dor: z.boolean().default(false),
        descolamento: z.boolean().default(false),
        fotoKey: z.string().max(400).optional(),
        observacao: z.string().max(400).optional(),
      }),
    )
    .mutation(async ({ input }) => requisitarReparo(input.token, { quantidadeUnhas: input.quantidadeUnhas, dor: input.dor, descolamento: input.descolamento, fotoKey: input.fotoKey ?? null, observacao: input.observacao ?? null })),

  /** Pré-visualização do bônus de fidelidade (quanto seria descontado). */
  fidelidadePrevia: publicProcedure.input(z.object({ valorCentavos: z.number().int() })).query(async ({ ctx, input }) => {
    const cfg = await getConfig();
    if (!ctx.cliente) return { saldo: 0, creditoProximoAtendimento: creditoDoAtendimento(cfg.fidelidade, input.valorCentavos) };
    const db = await requireDb();
    const movs = await db.select().from(fidelidadeMovimentos).where(eq(fidelidadeMovimentos.clienteId, ctx.cliente.id));
    const { saldoAtual, descontoPossivel } = await import("../domain/fidelidade");
    const saldo = saldoAtual(movs);
    return { saldo, desconto: descontoPossivel(cfg.fidelidade, saldo, input.valorCentavos, false), creditoProximoAtendimento: creditoDoAtendimento(cfg.fidelidade, input.valorCentavos), modelo: cfg.fidelidade.modelo };
  }),
});

