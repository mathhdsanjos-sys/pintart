import { TRPCError } from "@trpc/server";
import { and, asc, desc, eq, inArray } from "drizzle-orm";
import { z } from "zod";
import {
  agendamentos,
  aulaComentarios,
  aulaProgresso,
  clientes,
  cursos,
  cursoAulas,
  cursoModulos,
  fichasProcedimento,
  listaEspera,
  matriculas,
  servicos,
  termoAceites,
  timelineEventos,
} from "../../drizzle/schema";
import { requireDb } from "../db";
import { clienteProcedure, router } from "../_core/trpc";
import { zDate, zHora } from "../lib/portal";
import { getConfig } from "../config/studioConfig";
import { cancelarAgendamento, saldoCliente } from "../services/booking";
import { creditoDoAtendimento } from "../domain/fidelidade";
import { storageGetSignedUrl } from "../storage";

function gerarCodigo() {
  return `PT${Date.now().toString(36).toUpperCase()}${Math.random().toString(36).slice(2, 6).toUpperCase()}`;
}

export const clienteRouter = router({
  me: clienteProcedure.query(async ({ ctx }) => {
    const db = await requireDb();
    const f = await saldoCliente(ctx.cliente.id);
    return {
      id: ctx.cliente.id,
      nome: ctx.cliente.nome,
      whatsapp: ctx.cliente.whatsapp,
      email: ctx.cliente.email,
      nascimento: ctx.cliente.nascimento,
      canalPreferido: ctx.cliente.canalPreferido,
      consentLembretes: ctx.cliente.consentLembretes,
      consentPromo: ctx.cliente.consentPromo,
      ultimaManutencaoEm: ctx.cliente.ultimaManutencaoEm,
      proximaManutencaoEm: ctx.cliente.proximaManutencaoEm,
      totalAtendimentos: ctx.cliente.totalAtendimentos,
      saldoFidelidade: f.saldo,
    };
  }),

  atualizar: clienteProcedure
    .input(z.object({ nome: z.string().min(2).max(160), email: z.string().email().optional().or(z.literal("")), nascimento: zDate.optional().or(z.literal("")), canalPreferido: z.enum(["whatsapp", "email", "ambos"]), consentLembretes: z.boolean(), consentPromo: z.boolean() }))
    .mutation(async ({ ctx, input }) => {
      const db = await requireDb();
      await db.update(clientes).set({ nome: input.nome.trim(), email: input.email || null, nascimento: input.nascimento || null, canalPreferido: input.canalPreferido, consentLembretes: input.consentLembretes, consentPromo: input.consentPromo }).where(eq(clientes.id, ctx.cliente.id));
      return { ok: true };
    }),

  agendamentos: clienteProcedure.query(async ({ ctx }) => {
    const db = await requireDb();
    const rows = await db.select().from(agendamentos).where(eq(agendamentos.clienteId, ctx.cliente.id)).orderBy(desc(agendamentos.data), desc(agendamentos.horaInicio));
    const servs = await db.select({ id: servicos.id, nome: servicos.nome, categoriaId: servicos.categoriaId }).from(servicos);
    const lista = await db.select().from(listaEspera).where(and(eq(listaEspera.clienteId, ctx.cliente.id), inArray(listaEspera.status, ["aguardando", "notificada"])));
    const fichas = await db.select({ id: fichasProcedimento.id, agendamentoId: fichasProcedimento.agendamentoId }).from(fichasProcedimento).where(eq(fichasProcedimento.clienteId, ctx.cliente.id));
    return rows.map(a => ({
      ...a,
      servico: servs.find(s => s.id === a.servicoId)?.nome ?? "Procedimento",
      temFicha: fichas.some(f => f.agendamentoId === a.id),
    }));
  }),

  listaEspera: clienteProcedure.query(async ({ ctx }) => {
    const db = await requireDb();
    const rows = await db.select().from(listaEspera).where(eq(listaEspera.clienteId, ctx.cliente.id)).orderBy(desc(listaEspera.dataDesejada));
    return rows;
  }),

  sairListaEspera: clienteProcedure.input(z.object({ id: z.number().int() })).mutation(async ({ ctx, input }) => {
    const db = await requireDb();
    await db.update(listaEspera).set({ status: "cancelada" }).where(and(eq(listaEspera.id, input.id), eq(listaEspera.clienteId, ctx.cliente.id)));
    return { ok: true };
  }),

  cancelar: clienteProcedure.input(z.object({ id: z.number().int(), motivo: z.string().max(240).optional() })).mutation(async ({ ctx, input }) => {
    const db = await requireDb();
    const a = (await db.select().from(agendamentos).where(eq(agendamentos.id, input.id)).limit(1))[0];
    if (!a || a.clienteId !== ctx.cliente.id) throw new TRPCError({ code: "NOT_FOUND", message: "Agendamento não encontrado." });
    return cancelarAgendamento(input.id, { por: "cliente", motivo: input.motivo ?? "Cancelado pela cliente no portal" });
  }),

  reagendar: clienteProcedure.input(z.object({ id: z.number().int(), data: zDate, hora: zHora })).mutation(async ({ ctx, input }) => {
    const db = await requireDb();
    const a = (await db.select().from(agendamentos).where(eq(agendamentos.id, input.id)).limit(1))[0];
    if (!a || a.clienteId !== ctx.cliente.id) throw new TRPCError({ code: "NOT_FOUND", message: "Agendamento não encontrado." });
    if (!["pendente", "confirmado"].includes(a.status)) throw new TRPCError({ code: "BAD_REQUEST", message: "Este agendamento não pode mais ser alterado." });
    await cancelarAgendamento(input.id, { por: "cliente", motivo: "Reagendou pelo portal" });
    const { criarAgendamento } = await import("../services/booking");
    return criarAgendamento({ clienteId: ctx.cliente.id, servicoId: a.servicoId, data: input.data, hora: input.hora, req: ctx.req, aceiteAvisoReajuste: false });
  }),

  fidelidade: clienteProcedure.query(async ({ ctx }) => {
    const cfg = await getConfig();
    const f = await saldoCliente(ctx.cliente.id);
    return { saldo: f.saldo, movimentos: f.movimentos, cfg: cfg.fidelidade };
  }),

  ficha: clienteProcedure.input(z.object({ id: z.number().int() })).query(async ({ ctx, input }) => {
    const db = await requireDb();
    const f = (await db.select().from(fichasProcedimento).where(and(eq(fichasProcedimento.id, input.id), eq(fichasProcedimento.clienteId, ctx.cliente.id))).limit(1))[0];
    if (!f) return null;
    const urls: Record<string, string> = {};
    for (const u of f.unhas ?? []) {
      if (u.fotoKey) urls[u.fotoKey] = await storageGetSignedUrl(u.fotoKey, 600).catch(() => "");
    }
    return { ...f, fotoUrls: urls };
  }),

  timeline: clienteProcedure.query(async ({ ctx }) => {
    const db = await requireDb();
    return db
      .select({ id: timelineEventos.id, tipo: timelineEventos.tipo, titulo: timelineEventos.titulo, descricao: timelineEventos.descricao, ocorridoEm: timelineEventos.ocorridoEm })
      .from(timelineEventos)
      .where(and(eq(timelineEventos.clienteId, ctx.cliente.id), eq(timelineEventos.interno, false)))
      .orderBy(desc(timelineEventos.ocorridoEm))
      .limit(50);
  }),

  termo: clienteProcedure.query(async ({ ctx }) => {
    const db = await requireDb();
    const rows = await db.select().from(termoAceites).where(eq(termoAceites.clienteId, ctx.cliente.id)).orderBy(desc(termoAceites.aceitoEm));
    return rows;
  }),

  /** Cursos publicados + situação da cliente. */
  cursos: clienteProcedure.query(async ({ ctx }) => {
    const db = await requireDb();
    const [cs, ms] = await Promise.all([
      db.select().from(cursos).where(eq(cursos.status, "publicado")).orderBy(cursos.ordem),
      db.select().from(matriculas).where(eq(matriculas.clienteId, ctx.cliente.id)),
    ]);
    return cs.map(c => {
      const m = ms.find(x => x.cursoId === c.id) ?? null;
      return { ...c, matricula: m ? { id: m.id, status: m.status, concluidoEm: m.concluidoEm, certificadoCodigo: m.certificadoCodigo, ultimaAulaId: m.ultimaAulaId } : null };
    });
  }),

  curso: clienteProcedure.input(z.object({ id: z.number().int() })).query(async ({ ctx, input }) => {
    const db = await requireDb();
    const m = (await db.select().from(matriculas).where(and(eq(matriculas.cursoId, input.id), eq(matriculas.clienteId, ctx.cliente.id))).limit(1))[0];
    const curso = (await db.select().from(cursos).where(eq(cursos.id, input.id)).limit(1))[0];
    if (!curso) return null;
    const ativa = m?.status === "ativa";
    const mods = await db.select().from(cursoModulos).where(eq(cursoModulos.cursoId, curso.id)).orderBy(cursoModulos.ordem);
    const aulas = mods.length ? await db.select().from(cursoAulas).where(inArray(cursoAulas.moduloId, mods.map(x => x.id))).orderBy(cursoAulas.ordem) : [];
    const prog = m ? await db.select().from(aulaProgresso).where(eq(aulaProgresso.matriculaId, m.id)) : [];
    const comentarios = ativa && aulas.length ? await db.select().from(aulaComentarios).where(and(inArray(aulaComentarios.aulaId, aulas.map(a => a.id)), eq(aulaComentarios.status, "aprovado"))).orderBy(aulaComentarios.criadoEm) : [];
    const total = aulas.length;
    const feitas = prog.length;
    return {
      curso: { ...curso, grupoLink: ativa ? curso.grupoLink : null },
      matricula: m ?? null,
      ativa,
      modulos: mods.map(mod => ({
        ...mod,
        aulas: aulas.filter(a => a.moduloId === mod.id).map(a => ({
          ...a,
          videoUrl: ativa ? a.videoUrl : null,
          descricao: ativa ? a.descricao : null,
          materialKey: ativa ? a.materialKey : null,
          materialNome: ativa ? a.materialNome : null,
          concluida: prog.some(p => p.aulaId === a.id),
          comentarios: comentarios.filter(c => c.aulaId === a.id).map(c => ({ id: c.id, texto: c.texto, criadoEm: c.criadoEm, respostaAdmin: c.respostaAdmin, nome: "Colega" })),
        })),
      })),
      progresso: { total, feitas, pct: total ? Math.round((feitas / total) * 100) : 0, percentualCertificado: curso.percentualCertificado },
    };
  }),

  concluirAula: clienteProcedure.input(z.object({ cursoId: z.number().int(), aulaId: z.number().int(), concluida: z.boolean() })).mutation(async ({ ctx, input }) => {
    const db = await requireDb();
    const m = (await db.select().from(matriculas).where(and(eq(matriculas.cursoId, input.cursoId), eq(matriculas.clienteId, ctx.cliente.id))).limit(1))[0];
    if (!m || m.status !== "ativa") throw new TRPCError({ code: "FORBIDDEN", message: "Matrícula ativa necessária." });
    if (input.concluida) {
      await db.insert(aulaProgresso).values({ matriculaId: m.id, aulaId: input.aulaId }).onDuplicateKeyUpdate({ set: { aulaId: input.aulaId } });
    } else {
      await db.delete(aulaProgresso).where(and(eq(aulaProgresso.matriculaId, m.id), eq(aulaProgresso.aulaId, input.aulaId)));
    }
    await db.update(matriculas).set({ ultimaAulaId: input.aulaId }).where(eq(matriculas.id, m.id));
    // Certificado automático ao atingir o percentual.
    const mods = await db.select().from(cursoModulos).where(eq(cursoModulos.cursoId, input.cursoId));
    const aulas = mods.length ? await db.select().from(cursoAulas).where(inArray(cursoAulas.moduloId, mods.map(x => x.id))) : [];
    const prog = await db.select().from(aulaProgresso).where(eq(aulaProgresso.matriculaId, m.id));
    const curso = (await db.select().from(cursos).where(eq(cursos.id, input.cursoId)).limit(1))[0]!;
    const obrigatorias = aulas.filter(a => a.obrigatoria);
    const okPct = aulas.length > 0 && (prog.length / aulas.length) * 100 >= curso.percentualCertificado;
    const okObrig = obrigatorias.every(a => prog.some(p => p.aulaId === a.id));
    let certificado: string | null = m.certificadoCodigo;
    if (okPct && okObrig && !m.certificadoCodigo) {
      certificado = gerarCodigo();
      await db.update(matriculas).set({ certificadoCodigo: certificado, concluidoEm: new Date() }).where(eq(matriculas.id, m.id));
    }
    return { progresso: { total: aulas.length, feitas: prog.length }, certificado };
  }),

  comentar: clienteProcedure.input(z.object({ aulaId: z.number().int(), texto: z.string().min(2).max(800) })).mutation(async ({ ctx, input }) => {
    const db = await requireDb();
    await db.insert(aulaComentarios).values({ aulaId: input.aulaId, clienteId: ctx.cliente.id, texto: input.texto.trim() });
    return { ok: true };
  }),

  /** Código/link de indicação e o que ela ganha. */
  indicacao: clienteProcedure.query(async ({ ctx }) => {
    const cfg = await getConfig();
    const db = await requireDb();
    const indicadas = await db.select({ id: clientes.id, nome: clientes.nome, criadoEm: clientes.criadoEm }).from(clientes).where(eq(clientes.indicadaPor, ctx.cliente.nome));
    return {
      codigo: ctx.cliente.nome.split(" ")[0],
      bonus: cfg.fidelidade.bonusIndicacaoPontos,
      modelo: cfg.fidelidade.modelo,
      creditoPorAtendimento: creditoDoAtendimento(cfg.fidelidade, 15000),
      indicadas,
    };
  }),
});
