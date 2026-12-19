import { TRPCError } from "@trpc/server";
import { and, asc, between, desc, eq, gte, inArray, like, lte, or, sql } from "drizzle-orm";
import { z } from "zod";
import {
  agendamentos,
  clientes,
  estoqueItens,
  fichasProcedimento,
  fidelidadeMovimentos,
  listaEspera,
  ocorrencias,
  precosReajustes,
  reajusteAceites,
  reparos,
  servicos,
  termoAceites,
  timelineEventos,
  whatsappMensagens,
} from "../../drizzle/schema";
import { requireDb } from "../db";
import { adminName, adminProcedure, router } from "../_core/trpc";
import { zDate, zHora, zPagamento } from "../lib/portal";
import { getConfig, saveConfig } from "../config/studioConfig";
import { addDays, brDate, todaySP } from "../lib/time";
import { capacityMinutes, computeDaySlots, toBusyByDate } from "../domain/slots";
import { avaliarRestricao } from "../domain/ocorrencias";
import { saldoAtual } from "../domain/fidelidade";
import {
  addTimeline,
  cancelarAgendamento,
  concluirAgendamento,
  criarAgendamento,
  disponibilidade,
  getCliente,
  getServico,
  logAudit,
  marcarFalta,
  notificarListaEspera,
  registrarOcorrencia,
} from "../services/booking";
import { buildTemplate, enviarWhatsapp, money } from "../services/whatsapp";
import { contarFila, dispararAberturaAgenda } from "../services/automacoes";

const ACTIVE = ["pendente", "confirmado", "concluido"] as const;

async function agendamentosComNomes(where: ReturnType<typeof and> | undefined) {
  const db = await requireDb();
  const q = db
    .select({
      a: agendamentos,
      clienteNome: clientes.nome,
      clienteWhatsapp: clientes.whatsapp,
      servicoNome: servicos.nome,
    })
    .from(agendamentos)
    .innerJoin(clientes, eq(clientes.id, agendamentos.clienteId))
    .innerJoin(servicos, eq(servicos.id, agendamentos.servicoId));
  const rows = where ? await q.where(where).orderBy(agendamentos.data, agendamentos.horaInicio) : await q.orderBy(agendamentos.data, agendamentos.horaInicio);
  return rows.map(r => ({ ...r.a, clienteNome: r.clienteNome, clienteWhatsapp: r.clienteWhatsapp, servicoNome: r.servicoNome }));
}

export const overviewRouter = router({
  painel: adminProcedure.query(async () => {
    const db = await requireDb();
    const cfg = await getConfig();
    const hoje = todaySP();
    const fim = addDays(hoje, 6);
    const semana = await agendamentosComNomes(and(between(agendamentos.data, hoje, fim), inArray(agendamentos.status, [...ACTIVE])));
    const hojeLista = semana.filter(a => a.data === hoje);
    const mesInicio = `${hoje.slice(0, 7)}-01`;
    const concluidosMes = await db
      .select({ n: sql<number>`count(*)`, total: sql<number>`coalesce(sum(${agendamentos.valorFinalCentavos}),0)` })
      .from(agendamentos)
      .where(and(eq(agendamentos.status, "concluido"), gte(agendamentos.data, mesInicio), lte(agendamentos.data, hoje)));
    const faltasMes = await db
      .select({ n: sql<number>`count(*)` })
      .from(agendamentos)
      .where(and(eq(agendamentos.status, "faltou"), gte(agendamentos.data, mesInicio)));
    const previsto = semana.reduce((s, a) => s + a.valorFinalCentavos, 0);
    let capacidade = 0;
    let usado = 0;
    const busy = toBusyByDate(semana);
    for (let d = hoje; d <= fim; d = addDays(d, 1)) {
      const day = computeDaySlots({ cfg, busyByDate: busy }, d, 30);
      if (day.aberto) {
        capacidade += capacityMinutes(cfg);
        usado += (busy[d] ?? []).reduce((s, b) => s + b.fim - b.inicio, 0);
      }
    }
    const [estoqueBaixo, sinaisPend, reparosPend, novosClientes, fila, reajustes] = await Promise.all([
      db.select().from(estoqueItens).where(lte(estoqueItens.quantidade, estoqueItens.estoqueMinimo)).limit(20),
      db.select({ n: sql<number>`count(*)` }).from(agendamentos).where(eq(agendamentos.sinalStatus, "pendente")),
      db.select({ id: reparos.id, clienteId: reparos.clienteId, quantidadeUnhas: reparos.quantidadeUnhas, status: reparos.status, criadoEm: reparos.criadoEm, agendamentoId: reparos.agendamentoId }).from(reparos).where(eq(reparos.status, "pendente")).orderBy(desc(reparos.criadoEm)).limit(10),
      db.select({ n: sql<number>`count(*)` }).from(clientes).where(gte(clientes.criadoEm, new Date(`${mesInicio}T00:00:00-03:00`))),
      contarFila(),
      db.select().from(precosReajustes).where(eq(precosReajustes.status, "programado")),
    ]);
    const manutAtraso = await db
      .select({ id: clientes.id, nome: clientes.nome, proximaManutencaoEm: clientes.proximaManutencaoEm })
      .from(clientes)
      .where(and(lte(clientes.proximaManutencaoEm, hoje), gte(clientes.proximaManutencaoEm, addDays(hoje, -60))))
      .limit(20);
    const reaj = reajustes[0];
    const alertas: { tipo: string; titulo: string; texto: string; rota: string }[] = [];
    if (reaj && reaj.vigenciaEm.getTime() - Date.now() < cfg.reajuste.antecedenciaDias * 86400_000) {
      alertas.push({ tipo: "reajuste", titulo: "Reajuste programado", texto: `${reaj.nome} entra em vigor em ${brDate(reaj.vigenciaEm.toISOString().slice(0, 10))}.`, rota: "/admin/servicos" });
    }
    if (Number(sinaisPend[0]?.n ?? 0) > 0) alertas.push({ tipo: "sinal", titulo: "Sinais pendentes", texto: `${sinaisPend[0].n} agendamento(s) aguardando sinal Pix.`, rota: "/admin/agenda" });
    if (estoqueBaixo.length) alertas.push({ tipo: "estoque", titulo: "Estoque baixo", texto: estoqueBaixo.map(e => e.nome).slice(0, 4).join(", "), rota: "/admin/financeiro" });
    if (reparosPend.length) alertas.push({ tipo: "reparo", titulo: "Solicitações de reparo", texto: `${reparosPend.length} cliente(s) pediram reparo por unha quebrada.`, rota: "/admin/agenda?aba=reparos" });
    if (fila > 50) alertas.push({ tipo: "fila", titulo: "Fila de automações", texto: `${fila} mensagens agendadas na fila.`, rota: "/admin/automacoes" });
    return {
      hoje: hojeLista,
      semana,
      kpis: {
        hojeAgendamentos: hojeLista.length,
        hojePrevisto: hojeLista.reduce((s, a) => s + a.valorFinalCentavos, 0),
        mesConcluidos: Number(concluidosMes[0]?.n ?? 0),
        mesFaturamento: Number(concluidosMes[0]?.total ?? 0),
        faltasMes: Number(faltasMes[0]?.n ?? 0),
        novosClientes: Number(novosClientes[0]?.n ?? 0),
        ocupacaoSemana: capacidade ? usado / capacidade : 0,
        sinaisPendentes: Number(sinaisPend[0]?.n ?? 0),
      },
      alertas,
      estoqueBaixo,
      reparosPend,
      manutencoesAtrasadas: manutAtraso,
      filaAutomacoes: fila,
    };
  }),
});

export const agendaRouter = router({
  dia: adminProcedure.input(z.object({ data: zDate })).query(async ({ input }) => {
    const cfg = await getConfig();
    const lista = await agendamentosComNomes(and(eq(agendamentos.data, input.data), inArray(agendamentos.status, [...ACTIVE, "faltou", "cancelado", "reagendado"])));
    const busy = toBusyByDate(lista);
    const grade = computeDaySlots({ cfg, busyByDate: busy }, input.data, cfg.funcionamento.intervaloMin);
    return { agendamentos: lista, grade, bloqueio: cfg.agenda.bloqueios[input.data] ?? null };
  }),

  periodo: adminProcedure.input(z.object({ from: zDate, to: zDate })).query(async ({ input }) => {
    return agendamentosComNomes(and(between(agendamentos.data, input.from, input.to), inArray(agendamentos.status, [...ACTIVE])));
  }),

  disponibilidade: adminProcedure
    .input(z.object({ servicoId: z.number().int(), from: zDate, to: zDate, clienteId: z.number().int().optional() }))
    .query(({ input }) => disponibilidade({ ...input, clienteId: input.clienteId ?? null })),

  criar: adminProcedure
    .input(z.object({ clienteId: z.number().int(), servicoId: z.number().int(), data: zDate, hora: zHora, observacoes: z.string().max(600).optional(), aceiteAvisoReajuste: z.boolean().default(false) }))
    .mutation(async ({ ctx, input }) => {
      const r = await criarAgendamento({ ...input, origem: "manual", req: ctx.req });
      if (r.ok) await logAudit("agendamento", r.id, "criado_manual", input, adminName(ctx));
      return r;
    }),

  concluir: adminProcedure
    .input(z.object({ id: z.number().int(), formaPagamento: zPagamento, corProduto: z.string().max(240).optional(), observacoes: z.string().max(1000).optional(), profissional: z.string().max(120).optional() }))
    .mutation(async ({ ctx, input }) => {
      const r = await concluirAgendamento(input.id, { formaPagamento: input.formaPagamento, corProduto: input.corProduto ?? null, observacoes: input.observacoes ?? null, profissional: input.profissional ?? null });
      await logAudit("agendamento", input.id, "concluido", input, adminName(ctx));
      return r;
    }),

  falta: adminProcedure
    .input(z.object({ id: z.number().int(), observacao: z.string().max(400).optional(), justificada: z.boolean().default(false) }))
    .mutation(async ({ ctx, input }) => marcarFalta(input.id, input.observacao ?? null, input.justificada, adminName(ctx))),

  cancelar: adminProcedure.input(z.object({ id: z.number().int(), motivo: z.string().max(240).optional() })).mutation(async ({ input }) => cancelarAgendamento(input.id, { por: "admin", motivo: input.motivo ?? null })),

  confirmar: adminProcedure.input(z.object({ id: z.number().int() })).mutation(async ({ ctx, input }) => {
    const db = await requireDb();
    await db.update(agendamentos).set({ status: "confirmado", confirmadoEm: new Date() }).where(eq(agendamentos.id, input.id));
    await logAudit("agendamento", input.id, "confirmado", null, adminName(ctx));
    return { ok: true };
  }),

  sinal: adminProcedure.input(z.object({ id: z.number().int(), pago: z.boolean() })).mutation(async ({ input }) => {
    const db = await requireDb();
    await db.update(agendamentos).set({ sinalStatus: input.pago ? "pago" : "pendente", status: input.pago ? "confirmado" : undefined, confirmadoEm: input.pago ? new Date() : undefined }).where(eq(agendamentos.id, input.id));
    return { ok: true };
  }),

  bloquear: adminProcedure.input(z.object({ data: zDate, tipo: z.enum(["bloqueado", "extra"]).nullable() })).mutation(async ({ input }) => {
    const cfg = await getConfig();
    const bloqueios = { ...cfg.agenda.bloqueios };
    if (input.tipo) bloqueios[input.data] = input.tipo;
    else delete bloqueios[input.data];
    await saveConfig({ agenda: { bloqueios } as never });
    return { ok: true };
  }),

  abrirAgenda: adminProcedure.input(z.object({ dataInicial: zDate, janelaMeses: z.number().int().min(1).max(12), disparar: z.boolean().default(true) })).mutation(async ({ input }) => {
    await saveConfig({ agenda: { dataInicial: input.dataInicial, janelaMeses: input.janelaMeses } as never });
    const avisadas = input.disparar ? await dispararAberturaAgenda(`a partir de ${brDate(input.dataInicial)}`) : 0;
    return { ok: true, avisadas };
  }),

  listaEspera: adminProcedure.query(async () => {
    const db = await requireDb();
    return db
      .select({ item: listaEspera, clienteNome: clientes.nome, clienteWhatsapp: clientes.whatsapp, servicoNome: servicos.nome })
      .from(listaEspera)
      .innerJoin(clientes, eq(clientes.id, listaEspera.clienteId))
      .innerJoin(servicos, eq(servicos.id, listaEspera.servicoId))
      .where(inArray(listaEspera.status, ["aguardando", "notificada"]))
      .orderBy(asc(listaEspera.dataDesejada));
  }),

  notificarVaga: adminProcedure.input(z.object({ data: zDate, servicoId: z.number().int(), hora: zHora })).mutation(async ({ input }) => ({ notificadas: await notificarListaEspera(input.data, input.servicoId, input.hora) })),

  reparos: adminProcedure.query(async () => {
    const db = await requireDb();
    return db
      .select({ r: reparos, clienteNome: clientes.nome, clienteWhatsapp: clientes.whatsapp, data: agendamentos.data, hora: agendamentos.horaInicio, servicoId: agendamentos.servicoId })
      .from(reparos)
      .innerJoin(clientes, eq(clientes.id, reparos.clienteId))
      .innerJoin(agendamentos, eq(agendamentos.id, reparos.agendamentoId))
      .orderBy(desc(reparos.criadoEm))
      .limit(100);
  }),

  resolverReparo: adminProcedure.input(z.object({ id: z.number().int(), status: z.enum(["pendente", "encaixado", "remarcado", "recusado"]) })).mutation(async ({ input }) => {
    const db = await requireDb();
    await db.update(reparos).set({ status: input.status }).where(eq(reparos.id, input.id));
    return { ok: true };
  }),

  ficha: adminProcedure.input(z.object({ agendamentoId: z.number().int() })).query(async ({ input }) => {
    const db = await requireDb();
    const a = (await db.select().from(agendamentos).where(eq(agendamentos.id, input.agendamentoId)).limit(1))[0];
    if (!a) return null;
    const f = (await db.select().from(fichasProcedimento).where(eq(fichasProcedimento.agendamentoId, a.id)).limit(1))[0] ?? null;
    const historico = await db.select().from(fichasProcedimento).where(eq(fichasProcedimento.clienteId, a.clienteId)).orderBy(desc(fichasProcedimento.criadoEm)).limit(10);
    const cliente = await getCliente(a.clienteId);
    const servico = await getServico(a.servicoId);
    return { agendamento: { ...a, servicoNome: servico?.nome }, ficha: f, historico, clienteNome: cliente?.nome };
  }),

  salvarFicha: adminProcedure
    .input(
      z.object({
        agendamentoId: z.number().int(),
        tecnica: z.enum(["mao_livre", "molde_f1"]),
        modelo: z.string().max(160).optional(),
        produtos: z.string().max(600).optional(),
        formato: z.string().max(80).optional(),
        comprimento: z.string().max(80).optional(),
        numeracaoEsq: z.record(z.string(), z.string()).optional(),
        numeracaoDir: z.record(z.string(), z.string()).optional(),
        unhas: z.array(z.object({ mao: z.enum(["esquerda", "direita"]), dedo: z.enum(["polegar", "indicador", "medio", "anelar", "minimo"]), status: z.enum(["integra", "extensor", "reparada", "quebrada", "recuperacao"]), intervencao: z.string().optional(), motivo: z.string().optional(), data: z.string().optional(), fotoKey: z.string().optional() })).optional(),
        observacoes: z.string().max(2000).optional(),
      }),
    )
    .mutation(async ({ input }) => {
      const db = await requireDb();
      const a = (await db.select().from(agendamentos).where(eq(agendamentos.id, input.agendamentoId)).limit(1))[0];
      if (!a) throw new TRPCError({ code: "NOT_FOUND", message: "Agendamento não encontrado" });
      const { agendamentoId, ...rest } = input;
      const existente = (await db.select().from(fichasProcedimento).where(eq(fichasProcedimento.agendamentoId, agendamentoId)).limit(1))[0];
      const dados = { ...rest, unhas: rest.unhas ?? [] };
      if (existente) await db.update(fichasProcedimento).set(dados).where(eq(fichasProcedimento.id, existente.id));
      else await db.insert(fichasProcedimento).values({ ...dados, agendamentoId, clienteId: a.clienteId });
      await addTimeline(a.clienteId, "ficha", "Ficha de procedimento atualizada", { agendamentoId, interno: true, descricao: `${input.tecnica === "mao_livre" ? "Mão livre" : "Molde F1"}${input.formato ? ` · ${input.formato}` : ""}${input.comprimento ? ` · ${input.comprimento}` : ""}` });
      return { ok: true };
    }),
});

export const clientesAdminRouter = router({
  lista: adminProcedure
    .input(z.object({ busca: z.string().max(120).optional(), filtro: z.enum(["todos", "aniversario_mes", "bloqueadas", "inativas"]).default("todos") }).optional())
    .query(async ({ input }) => {
      const db = await requireDb();
      const cfg = await getConfig();
      const conds = input?.busca ? [or(like(clientes.nome, `%${input.busca}%`), like(clientes.whatsapp, `%${input.busca.replace(/\D/g, "")}%`), like(clientes.email, `%${input.busca}%`))] : [];
      let lista = await db.select().from(clientes).where(conds.length ? and(...conds) : undefined).orderBy(clientes.nome);
      const hoje = todaySP();
      const mes = hoje.slice(5, 7);
      if (input?.filtro === "aniversario_mes") lista = lista.filter(c => c.nascimento?.slice(5, 7) === mes);
      if (input?.filtro === "bloqueadas") lista = lista.filter(c => c.bloqueioManual);
      if (input?.filtro === "inativas") lista = lista.filter(c => !c.ultimoAtendimentoEm || Date.now() - c.ultimoAtendimentoEm.getTime() > 60 * 86400_000);
      const ocs = await db.select().from(ocorrencias);
      const movs = await db.select().from(fidelidadeMovimentos);
      return lista.map(c => {
        const minhas = ocs.filter(o => o.clienteId === c.id);
        const r = avaliarRestricao(cfg.faltas, minhas, c.bloqueioManual);
        return {
          ...c,
          ocorrenciasRecentes: minhas.filter(o => !o.perdoada && Date.now() - o.ocorridoEm.getTime() <= cfg.faltas.periodoDias * 86400_000).length,
          restricao: r,
          saldo: saldoAtual(movs.filter(m => m.clienteId === c.id)),
        };
      });
    }),

  criar: adminProcedure
    .input(z.object({ nome: z.string().min(2).max(160), whatsapp: z.string().min(10).max(20), email: z.string().email().optional().or(z.literal("")), nascimento: zDate.optional().or(z.literal("")), indicadaPor: z.string().max(160).optional(), observacoesInternas: z.string().max(2000).optional() }))
    .mutation(async ({ input }) => {
      const db = await requireDb();
      const { normalizePhone } = await import("../services/otp");
      const w = normalizePhone(input.whatsapp);
      if (!w) throw new TRPCError({ code: "BAD_REQUEST", message: "WhatsApp inválido" });
      const [res] = await db.insert(clientes).values({ nome: input.nome.trim(), whatsapp: w, email: input.email || null, nascimento: input.nascimento || null, indicadaPor: input.indicadaPor || null, observacoesInternas: input.observacoesInternas || null }).onDuplicateKeyUpdate({ set: { nome: input.nome.trim() } });
      await addTimeline(Number(res.insertId), "cadastro", "Cadastro feito pela profissional", { interno: true });
      return { id: Number(res.insertId) };
    }),

  detalhe: adminProcedure.input(z.object({ id: z.number().int() })).query(async ({ input }) => {
    const db = await requireDb();
    const cfg = await getConfig();
    const cliente = await getCliente(input.id);
    if (!cliente) throw new TRPCError({ code: "NOT_FOUND", message: "Cliente não encontrada" });
    const [ags, ocs, movs, tl, fichas, termos, reaj, msgs] = await Promise.all([
      db.select().from(agendamentos).where(eq(agendamentos.clienteId, cliente.id)).orderBy(desc(agendamentos.data)),
      db.select().from(ocorrencias).where(eq(ocorrencias.clienteId, cliente.id)).orderBy(desc(ocorrencias.ocorridoEm)),
      db.select().from(fidelidadeMovimentos).where(eq(fidelidadeMovimentos.clienteId, cliente.id)).orderBy(desc(fidelidadeMovimentos.criadoEm)),
      db.select().from(timelineEventos).where(eq(timelineEventos.clienteId, cliente.id)).orderBy(desc(timelineEventos.ocorridoEm)).limit(120),
      db.select().from(fichasProcedimento).where(eq(fichasProcedimento.clienteId, cliente.id)).orderBy(desc(fichasProcedimento.criadoEm)),
      db.select().from(termoAceites).where(eq(termoAceites.clienteId, cliente.id)).orderBy(desc(termoAceites.aceitoEm)),
      db.select().from(reajusteAceites).where(eq(reajusteAceites.clienteId, cliente.id)),
      db.select().from(whatsappMensagens).where(eq(whatsappMensagens.clienteId, cliente.id)).orderBy(desc(whatsappMensagens.criadoEm)).limit(50),
    ]);
    const servs = await db.select({ id: servicos.id, nome: servicos.nome }).from(servicos);
    const nome = (id: number) => servs.find(s => s.id === id)?.nome ?? "—";
    const totalGasto = ags.filter(a => a.status === "concluido").reduce((s, a) => s + a.valorFinalCentavos, 0);
    return {
      cliente,
      agendamentos: ags.map(a => ({ ...a, servicoNome: nome(a.servicoId) })),
      ocorrencias: ocs,
      restricao: avaliarRestricao(cfg.faltas, ocs, cliente.bloqueioManual),
      fidelidade: { saldo: saldoAtual(movs), movimentos: movs, cfg: cfg.fidelidade },
      timeline: tl,
      fichas: fichas.map(f => ({ ...f, servicoNome: ags.find(a => a.id === f.agendamentoId) ? nome(ags.find(a => a.id === f.agendamentoId)!.servicoId) : null })),
      termos,
      aceitesReajuste: reaj,
      mensagens: msgs,
      servicos: servs,
      totalGasto,
    };
  }),

  atualizar: adminProcedure
    .input(
      z.object({
        id: z.number().int(),
        nome: z.string().min(2).max(160),
        email: z.string().email().optional().or(z.literal("")),
        nascimento: zDate.optional().or(z.literal("")),
        indicadaPor: z.string().max(160).optional(),
        observacoesInternas: z.string().max(4000).optional(),
        bloqueioManual: z.boolean(),
        ultimaManutencaoEm: zDate.optional().or(z.literal("")),
        proximaManutencaoEm: zDate.optional().or(z.literal("")),
        duracaoPersonalizada: z.record(z.string(), z.number().int().min(0).max(600)).optional(),
        canalPreferido: z.enum(["whatsapp", "email", "ambos"]),
        consentLembretes: z.boolean(),
        consentPromo: z.boolean(),
      }),
    )
    .mutation(async ({ input }) => {
      const db = await requireDb();
      const { id, ...rest } = input;
      await db.update(clientes).set({ ...rest, email: rest.email || null, nascimento: rest.nascimento || null, ultimaManutencaoEm: rest.ultimaManutencaoEm || null, proximaManutencaoEm: rest.proximaManutencaoEm || null }).where(eq(clientes.id, id));
      return { ok: true };
    }),

  ocorrencia: adminProcedure
    .input(z.object({ clienteId: z.number().int(), tipo: z.enum(["no_show", "cancelamento_tardio", "atraso", "falta_justificada"]), observacao: z.string().max(400).optional(), agendamentoId: z.number().int().optional() }))
    .mutation(({ ctx, input }) => registrarOcorrencia({ clienteId: input.clienteId, tipo: input.tipo, observacao: input.observacao ?? null, agendamentoId: input.agendamentoId ?? null, responsavel: adminName(ctx) })),

  perdoar: adminProcedure.input(z.object({ id: z.number().int() })).mutation(async ({ ctx, input }) => {
    const db = await requireDb();
    const o = (await db.select().from(ocorrencias).where(eq(ocorrencias.id, input.id)).limit(1))[0];
    if (!o) return { ok: false };
    await db.update(ocorrencias).set({ perdoada: true, statusMulta: "isentada", responsavel: adminName(ctx) }).where(eq(ocorrencias.id, input.id));
    await addTimeline(o.clienteId, "alerta", "Ocorrência perdoada", { descricao: o.tipo, interno: true });
    return { ok: true };
  }),

  fidelidadeAjuste: adminProcedure.input(z.object({ clienteId: z.number().int(), valor: z.number().int().refine(v => v !== 0), motivo: z.string().min(2).max(240) })).mutation(async ({ ctx, input }) => {
    const db = await requireDb();
    const cfg = await getConfig();
    await db.insert(fidelidadeMovimentos).values({ clienteId: input.clienteId, tipo: "ajuste", valor: input.valor, motivo: input.motivo, responsavel: adminName(ctx) });
    await addTimeline(input.clienteId, "fidelidade", `Ajuste manual de fidelidade`, { descricao: `${input.valor > 0 ? "+" : ""}${input.valor} · ${input.motivo}`, interno: true });
    return { ok: true, modelo: cfg.fidelidade.modelo };
  }),

  enviarRecibo: adminProcedure.input(z.object({ agendamentoId: z.number().int() })).mutation(async ({ input }) => {
    const db = await requireDb();
    const cfg = await getConfig();
    const a = (await db.select().from(agendamentos).where(eq(agendamentos.id, input.agendamentoId)).limit(1))[0];
    if (!a) throw new TRPCError({ code: "NOT_FOUND", message: "Agendamento não encontrado" });
    const c = await getCliente(a.clienteId);
    const s = await getServico(a.servicoId);
    if (!c) throw new TRPCError({ code: "NOT_FOUND", message: "Cliente não encontrada" });
    const { labelPagamento } = await import("../services/automacoes");
    const conteudo = buildTemplate(cfg, "recibo", c, {
      data: brDate(a.data),
      hora: a.horaInicio,
      procedimento: s?.nome,
      valor_bruto: money(a.precoBaseCentavos + a.custoExtraCentavos),
      desconto: money(a.descontoCentavos),
      valor_liquido: money(a.valorFinalCentavos),
      forma_pagamento: labelPagamento(a.formaPagamento),
    });
    await enviarWhatsapp(cfg, { clienteId: c.id, destinatario: c.whatsapp, tipo: "recibo", conteudo });
    return { ok: true };
  }),

  exportCsv: adminProcedure.query(async () => {
    const db = await requireDb();
    const [cs, ags, ocs, movs] = await Promise.all([db.select().from(clientes), db.select().from(agendamentos), db.select().from(ocorrencias), db.select().from(fidelidadeMovimentos)]);
    const esc = (v: unknown) => `"${String(v ?? "").replace(/"/g, '""')}"`;
    const linhas = ["Nome;WhatsApp;E-mail;Nascimento;Cadastro;Atendimentos;Último atendimento;Próxima manutenção;Total gasto (R$);Faltas no período;Saldo fidelidade;Indicada por;Bloqueio manual"];
    for (const c of cs) {
      const gasto = ags.filter(a => a.clienteId === c.id && a.status === "concluido").reduce((t, a) => t + a.valorFinalCentavos, 0);
      const faltas = ocs.filter(o => o.clienteId === c.id && !o.perdoada).length;
      const saldo = saldoAtual(movs.filter(m => m.clienteId === c.id));
      const campos: (string | number | null | undefined)[] = [
        c.nome,
        c.whatsapp,
        c.email,
        c.nascimento,
        c.criadoEm.toISOString().slice(0, 10),
        c.totalAtendimentos,
        c.ultimoAtendimentoEm ? c.ultimoAtendimentoEm.toISOString().slice(0, 10) : "",
        c.proximaManutencaoEm,
        (gasto / 100).toFixed(2).replace(".", ","),
        faltas,
        (saldo / 100).toFixed(2).replace(".", ","),
        c.indicadaPor,
        c.bloqueioManual ? "sim" : "não",
      ];
      linhas.push(campos.map(esc).join(";"));
    }
    return { csv: "\uFEFF" + linhas.join("\n"), nome: "clientes-pintart-" + todaySP() + ".csv" };
  }),
});

