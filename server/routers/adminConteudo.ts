import { TRPCError } from "@trpc/server";
import { and, asc, desc, eq, gte, inArray, sql } from "drizzle-orm";
import { z } from "zod";
import {
  agendamentos,
  albumInspiracoes,
  aulaComentarios,
  aulaProgresso,
  categoriasServico,
  clientes,
  comunicadoAceites,
  comunicados,
  cursos,
  cursoAulas,
  cursoModulos,
  financeiroLancamentos,
  matriculas,
  precosReajustes,
  reajusteAceites,
  servicoFotos,
  servicoVideos,
  servicos,
  visitantes,
  vitrineCategorias,
  vitrineEventos,
  vitrineProdutos,
} from "../../drizzle/schema";
import { requireDb } from "../db";
import { adminProcedure, router } from "../_core/trpc";
import { zPagamento } from "../lib/portal";
import { getConfig } from "../config/studioConfig";
import { addDays, brDate, todaySP } from "../lib/time";
import { logAudit } from "../services/booking";
import { adminName } from "../_core/trpc";

const zServico = z.object({
  categoriaId: z.number().int(),
  nome: z.string().min(2).max(160),
  descricao: z.string().max(2000).optional().nullable(),
  precoCentavos: z.number().int().min(0),
  duracaoMin: z.number().int().min(10).max(600),
  prazoManutencaoDias: z.number().int().min(0).max(365).optional().nullable(),
  prazoMaximoDias: z.number().int().min(0).max(365).optional().nullable(),
  servicoSubstitutoId: z.number().int().optional().nullable(),
  ehManutencao: z.boolean(),
  isentoReinicio: z.boolean(),
  prazoMaximoSecundarioDias: z.number().int().min(0).max(365).optional().nullable(),
  tagAplicacao: z.boolean(),
  ordem: z.number().int().default(0),
  status: z.enum(["ativo", "rascunho", "oculto"]),
});

export const servicosRouter = router({
  lista: adminProcedure.query(async () => {
    const db = await requireDb();
    const [cats, servs, fotos, videos, reajustes] = await Promise.all([
      db.select().from(categoriasServico).orderBy(categoriasServico.ordem),
      db.select().from(servicos).orderBy(servicos.ordem),
      db.select().from(servicoFotos).orderBy(desc(servicoFotos.capa), servicoFotos.id),
      db.select().from(servicoVideos).orderBy(servicoVideos.ordem),
      db.select().from(precosReajustes).orderBy(desc(precosReajustes.vigenciaEm)),
    ]);
    const vendas = await db
      .select({ servicoId: agendamentos.servicoId, n: sql<number>`count(*)`, total: sql<number>`coalesce(sum(${agendamentos.valorFinalCentavos}),0)` })
      .from(agendamentos)
      .where(and(eq(agendamentos.status, "concluido"), gte(agendamentos.data, addDays(todaySP(), -180))))
      .groupBy(agendamentos.servicoId);
    return {
      categorias: cats,
      servicos: servs.map(s => ({ ...s, fotos: fotos.filter(f => f.servicoId === s.id), videos: videos.filter(v => v.servicoId === s.id), vendas: vendas.find(v => v.servicoId === s.id) ?? { n: 0, total: 0 } })),
      videosCategoria: videos.filter(v => v.categoriaId && !v.servicoId),
      reajustes,
    };
  }),
  salvarCategoria: adminProcedure.input(z.object({ id: z.number().int().optional(), nome: z.string().min(2).max(120), ordem: z.number().int().default(0), ativo: z.boolean().default(true) })).mutation(async ({ input }) => {
    const db = await requireDb();
    if (input.id) await db.update(categoriasServico).set({ nome: input.nome, ordem: input.ordem, ativo: input.ativo }).where(eq(categoriasServico.id, input.id));
    else await db.insert(categoriasServico).values({ nome: input.nome, ordem: input.ordem, ativo: input.ativo });
    return { ok: true };
  }),
  salvar: adminProcedure.input(zServico.extend({ id: z.number().int().optional() })).mutation(async ({ ctx, input }) => {
    const db = await requireDb();
    const { id, ...dados } = input;
    if (id) {
      const antes = (await db.select().from(servicos).where(eq(servicos.id, id)).limit(1))[0];
      await db.update(servicos).set(dados).where(eq(servicos.id, id));
      if (antes && antes.precoCentavos !== dados.precoCentavos) await logAudit("servico", id, "preco_alterado", { de: antes.precoCentavos, para: dados.precoCentavos }, adminName(ctx));
      return { id };
    }
    const [res] = await db.insert(servicos).values(dados);
    return { id: Number(res.insertId) };
  }),
  excluir: adminProcedure.input(z.object({ id: z.number().int() })).mutation(async ({ input }) => {
    const db = await requireDb();
    const usados = await db.select({ n: sql<number>`count(*)` }).from(agendamentos).where(eq(agendamentos.servicoId, input.id));
    if (Number(usados[0]?.n ?? 0) > 0) {
      await db.update(servicos).set({ status: "oculto" }).where(eq(servicos.id, input.id));
      return { arquivado: true };
    }
    await db.delete(servicoFotos).where(eq(servicoFotos.servicoId, input.id));
    await db.delete(servicoVideos).where(eq(servicoVideos.servicoId, input.id));
    await db.delete(servicos).where(eq(servicos.id, input.id));
    return { arquivado: false };
  }),
  salvarFoto: adminProcedure
    .input(z.object({ id: z.number().int().optional(), servicoId: z.number().int(), urlAntes: z.string().min(1).max(600), urlDepois: z.string().min(1).max(600), legenda: z.string().max(240).optional().nullable(), capa: z.boolean().default(false), visivel: z.boolean().default(true) }))
    .mutation(async ({ input }) => {
      const db = await requireDb();
      const { id, ...dados } = input;
      if (id) await db.update(servicoFotos).set(dados).where(eq(servicoFotos.id, id));
      else await db.insert(servicoFotos).values(dados);
      return { ok: true };
    }),
  excluirFoto: adminProcedure.input(z.object({ id: z.number().int() })).mutation(async ({ input }) => {
    const db = await requireDb();
    await db.delete(servicoFotos).where(eq(servicoFotos.id, input.id));
    return { ok: true };
  }),
  salvarVideo: adminProcedure
    .input(z.object({ id: z.number().int().optional(), categoriaId: z.number().int().optional().nullable(), servicoId: z.number().int().optional().nullable(), titulo: z.string().min(2).max(160), url: z.string().min(5).max(600), capaUrl: z.string().max(600).optional().nullable(), descricao: z.string().max(400).optional().nullable(), ordem: z.number().int().default(0), ativo: z.boolean().default(true) }))
    .mutation(async ({ input }) => {
      const db = await requireDb();
      const { id, ...dados } = input;
      if (id) await db.update(servicoVideos).set(dados).where(eq(servicoVideos.id, id));
      else await db.insert(servicoVideos).values(dados);
      return { ok: true };
    }),
  excluirVideo: adminProcedure.input(z.object({ id: z.number().int() })).mutation(async ({ input }) => {
    const db = await requireDb();
    await db.delete(servicoVideos).where(eq(servicoVideos.id, input.id));
    return { ok: true };
  }),

  /** Programa reajuste por percentual (ou tabela manual) para uma data. */
  programarReajuste: adminProcedure
    .input(z.object({ nome: z.string().min(2).max(160), vigencia: z.string().regex(/^\d{4}-\d{2}-\d{2}$/), percentual: z.number().min(-50).max(200).optional(), tabela: z.record(z.string(), z.number().int().min(0)).optional() }))
    .mutation(async ({ ctx, input }) => {
      const db = await requireDb();
      const servs = await db.select().from(servicos);
      const tabela: Record<string, number> = {};
      for (const s of servs) {
        const manual = input.tabela?.[String(s.id)];
        tabela[String(s.id)] = manual ?? Math.round(s.precoCentavos * (1 + (input.percentual ?? 0) / 100) / 100) * 100;
      }
      const [res] = await db.insert(precosReajustes).values({ nome: input.nome, vigenciaEm: new Date(`${input.vigencia}T00:00:00-03:00`), tabela });
      await logAudit("reajuste", Number(res.insertId), "programado", { nome: input.nome, vigencia: input.vigencia }, adminName(ctx));
      return { id: Number(res.insertId), tabela };
    }),
  aplicarReajuste: adminProcedure.input(z.object({ id: z.number().int() })).mutation(async ({ ctx, input }) => {
    const db = await requireDb();
    const r = (await db.select().from(precosReajustes).where(eq(precosReajustes.id, input.id)).limit(1))[0];
    if (!r || r.status !== "programado") throw new TRPCError({ code: "BAD_REQUEST", message: "Reajuste não encontrado ou já aplicado." });
    for (const [sid, preco] of Object.entries(r.tabela)) await db.update(servicos).set({ precoCentavos: preco }).where(eq(servicos.id, Number(sid)));
    await db.update(precosReajustes).set({ status: "aplicado", aplicadoEm: new Date() }).where(eq(precosReajustes.id, input.id));
    await logAudit("reajuste", input.id, "aplicado", r.tabela, adminName(ctx));
    return { ok: true };
  }),
  cancelarReajuste: adminProcedure.input(z.object({ id: z.number().int() })).mutation(async ({ input }) => {
    const db = await requireDb();
    await db.update(precosReajustes).set({ status: "cancelado" }).where(eq(precosReajustes.id, input.id));
    return { ok: true };
  }),
  aceitesReajuste: adminProcedure.input(z.object({ id: z.number().int() })).query(async ({ input }) => {
    const db = await requireDb();
    return db.select({ a: reajusteAceites, nome: clientes.nome, whatsapp: clientes.whatsapp }).from(reajusteAceites).innerJoin(clientes, eq(clientes.id, reajusteAceites.clienteId)).where(eq(reajusteAceites.reajusteId, input.id));
  }),
});

export const albumRouter = router({
  lista: adminProcedure.query(async () => {
    const db = await requireDb();
    return db.select().from(albumInspiracoes).orderBy(albumInspiracoes.ordem, desc(albumInspiracoes.id));
  }),
  salvar: adminProcedure
    .input(z.object({ id: z.number().int().optional(), titulo: z.string().min(2).max(160), pasta: z.enum(["meu_trabalho", "internet"]), tecnica: z.string().max(80).optional().nullable(), formato: z.string().max(80).optional().nullable(), cor: z.string().max(80).optional().nullable(), tags: z.array(z.string().max(40)).default([]), url: z.string().min(1).max(600), fonte: z.string().max(240).optional().nullable(), visivel: z.boolean().default(true), ordem: z.number().int().default(0) }))
    .mutation(async ({ input }) => {
      const db = await requireDb();
      const { id, ...dados } = input;
      if (id) await db.update(albumInspiracoes).set(dados).where(eq(albumInspiracoes.id, id));
      else await db.insert(albumInspiracoes).values(dados);
      return { ok: true };
    }),
  excluir: adminProcedure.input(z.object({ id: z.number().int() })).mutation(async ({ input }) => {
    const db = await requireDb();
    await db.delete(albumInspiracoes).where(eq(albumInspiracoes.id, input.id));
    return { ok: true };
  }),
});

export const vitrineRouter = router({
  lista: adminProcedure.query(async () => {
    const db = await requireDb();
    const [cats, prods] = await Promise.all([db.select().from(vitrineCategorias).orderBy(vitrineCategorias.ordem), db.select().from(vitrineProdutos).orderBy(desc(vitrineProdutos.destaque), vitrineProdutos.ordem)]);
    return { categorias: cats, produtos: prods };
  }),
  salvarCategoria: adminProcedure.input(z.object({ id: z.number().int().optional(), nome: z.string().min(2).max(120), ordem: z.number().int().default(0), ativo: z.boolean().default(true) })).mutation(async ({ input }) => {
    const db = await requireDb();
    if (input.id) await db.update(vitrineCategorias).set({ nome: input.nome, ordem: input.ordem, ativo: input.ativo }).where(eq(vitrineCategorias.id, input.id));
    else await db.insert(vitrineCategorias).values({ nome: input.nome, ordem: input.ordem, ativo: input.ativo });
    return { ok: true };
  }),
  salvar: adminProcedure
    .input(z.object({ id: z.number().int().optional(), categoriaId: z.number().int(), nome: z.string().min(2).max(160), descricao: z.string().max(400).optional().nullable(), comentario: z.string().max(400).optional().nullable(), link: z.string().url().max(800), imagemUrl: z.string().max(600).optional().nullable(), precoCentavos: z.number().int().min(0).optional().nullable(), destaque: z.boolean().default(false), status: z.enum(["ativo", "rascunho"]), ordem: z.number().int().default(0) }))
    .mutation(async ({ input }) => {
      const db = await requireDb();
      const { id, ...dados } = input;
      if (id) await db.update(vitrineProdutos).set(dados).where(eq(vitrineProdutos.id, id));
      else await db.insert(vitrineProdutos).values(dados);
      return { ok: true };
    }),
  excluir: adminProcedure.input(z.object({ id: z.number().int() })).mutation(async ({ input }) => {
    const db = await requireDb();
    await db.delete(vitrineProdutos).where(eq(vitrineProdutos.id, input.id));
    return { ok: true };
  }),
  metricas: adminProcedure.input(z.object({ dias: z.number().int().min(1).max(365).default(30) })).query(async ({ input }) => {
    const db = await requireDb();
    const desde = new Date(Date.now() - input.dias * 86400_000);
    const eventos = await db.select().from(vitrineEventos).where(gte(vitrineEventos.criadoEm, desde));
    const sess = await db.select().from(visitantes).where(gte(visitantes.criadoEm, desde));
    const prods = await db.select().from(vitrineProdutos);
    const porDia: Record<string, { views: number; clicks: number }> = {};
    for (const e of eventos) {
      const d = todaySP(e.criadoEm);
      porDia[d] ||= { views: 0, clicks: 0 };
      if (e.tipo === "view_vitrine") porDia[d].views++;
      else porDia[d].clicks++;
    }
    const totalViews = eventos.filter(e => e.tipo === "view_vitrine").length;
    const clicks = eventos.filter(e => e.tipo === "click");
    const porProduto = prods.map(p => {
      const c = clicks.filter(e => e.produtoId === p.id).length;
      const v = eventos.filter(e => e.tipo === "view_produto" && e.produtoId === p.id).length;
      return { id: p.id, nome: p.nome, visualizacoes: v, cliques: c, ctr: v ? c / v : 0 };
    }).sort((a, b) => b.cliques - a.cliques);
    const origens: Record<string, number> = {};
    clicks.forEach(e => (origens[e.origem] = (origens[e.origem] ?? 0) + 1));
    return {
      visitantesUnicos: sess.length,
      totalViews,
      cliques: clicks.length,
      ctr: totalViews ? clicks.length / totalViews : 0,
      porDia: Object.entries(porDia).sort(([a], [b]) => a.localeCompare(b)).map(([data, v]) => ({ data, ...v })),
      porProduto,
      origens,
    };
  }),
  exportCsv: adminProcedure.query(async () => {
    const db = await requireDb();
    const eventos = await db.select().from(vitrineEventos).orderBy(desc(vitrineEventos.criadoEm)).limit(5000);
    const prods = await db.select().from(vitrineProdutos);
    const linhas = ["Data;Tipo;Produto;Origem"].concat(eventos.map(e => [e.criadoEm.toISOString(), e.tipo, prods.find(p => p.id === e.produtoId)?.nome ?? "", e.origem].join(";")));
    return { csv: "\uFEFF" + linhas.join("\n"), nome: `vitrine-${todaySP()}.csv` };
  }),
});

export const cursosRouter = router({
  lista: adminProcedure.query(async () => {
    const db = await requireDb();
    const [cs, mods, aulas, ms, clientesAll] = await Promise.all([
      db.select().from(cursos).orderBy(cursos.ordem),
      db.select().from(cursoModulos).orderBy(cursoModulos.ordem),
      db.select().from(cursoAulas).orderBy(cursoAulas.ordem),
      db.select({ m: matriculas, nome: clientes.nome }).from(matriculas).innerJoin(clientes, eq(clientes.id, matriculas.clienteId)).orderBy(desc(matriculas.criadoEm)),
      db.select({ id: clientes.id, nome: clientes.nome }).from(clientes).orderBy(clientes.nome),
    ]);
    const prog = await db.select({ matriculaId: aulaProgresso.matriculaId }).from(aulaProgresso);
    return {
      cursos: cs.map(c => {
        const mIds = ms.filter(x => x.m.cursoId === c.id);
        return { ...c, matriculas: mIds.length, receita: mIds.reduce((s, x) => s + x.m.precoPagoCentavos, 0), aulas: aulas.filter(a => mods.some(md => md.id === a.moduloId && md.cursoId === c.id)).length };
      }),
      modulos: mods,
      aulas,
      matriculas: ms.map(x => ({ ...x.m, clienteNome: x.nome, aulasFeitas: prog.filter(p => p.matriculaId === x.m.id).length })),
      clientes: clientesAll,
    };
  }),
  salvar: adminProcedure
    .input(z.object({ id: z.number().int().optional(), titulo: z.string().min(2).max(160), descricao: z.string().max(4000).optional().nullable(), cargaHorariaH: z.number().int().min(0).max(1000), precoCentavos: z.number().int().min(0), percentualCertificado: z.number().int().min(1).max(100), grupoLink: z.string().max(600).optional().nullable(), imagemUrl: z.string().max(600).optional().nullable(), instrutora: z.string().max(120).optional().nullable(), status: z.enum(["publicado", "rascunho"]), ordem: z.number().int().default(0) }))
    .mutation(async ({ input }) => {
      const db = await requireDb();
      const { id, ...dados } = input;
      if (id) {
        await db.update(cursos).set(dados).where(eq(cursos.id, id));
        return { id };
      }
      const [res] = await db.insert(cursos).values(dados);
      return { id: Number(res.insertId) };
    }),
  salvarModulo: adminProcedure.input(z.object({ id: z.number().int().optional(), cursoId: z.number().int(), titulo: z.string().min(2).max(160), ordem: z.number().int().default(0) })).mutation(async ({ input }) => {
    const db = await requireDb();
    const { id, ...dados } = input;
    if (id) await db.update(cursoModulos).set(dados).where(eq(cursoModulos.id, id));
    else await db.insert(cursoModulos).values(dados);
    return { ok: true };
  }),
  salvarAula: adminProcedure
    .input(z.object({ id: z.number().int().optional(), moduloId: z.number().int(), titulo: z.string().min(2).max(160), videoUrl: z.string().max(800).optional().nullable(), duracaoMin: z.number().int().min(0).max(600), descricao: z.string().max(4000).optional().nullable(), obrigatoria: z.boolean().default(true), materialKey: z.string().max(400).optional().nullable(), materialNome: z.string().max(200).optional().nullable(), ordem: z.number().int().default(0) }))
    .mutation(async ({ input }) => {
      const db = await requireDb();
      const { id, ...dados } = input;
      if (id) await db.update(cursoAulas).set(dados).where(eq(cursoAulas.id, id));
      else await db.insert(cursoAulas).values(dados);
      return { ok: true };
    }),
  excluirModulo: adminProcedure.input(z.object({ id: z.number().int() })).mutation(async ({ input }) => {
    const db = await requireDb();
    const aulas = await db.select().from(cursoAulas).where(eq(cursoAulas.moduloId, input.id));
    if (aulas.length) await db.delete(cursoAulas).where(inArray(cursoAulas.id, aulas.map(a => a.id)));
    await db.delete(cursoModulos).where(eq(cursoModulos.id, input.id));
    return { ok: true };
  }),
  excluirAula: adminProcedure.input(z.object({ id: z.number().int() })).mutation(async ({ input }) => {
    const db = await requireDb();
    await db.delete(aulaProgresso).where(eq(aulaProgresso.aulaId, input.id));
    await db.delete(cursoAulas).where(eq(cursoAulas.id, input.id));
    return { ok: true };
  }),
  matricular: adminProcedure.input(z.object({ cursoId: z.number().int(), clienteId: z.number().int(), precoPagoCentavos: z.number().int().min(0), formaPagamento: zPagamento, status: z.enum(["pendente", "ativa", "cancelada"]).default("ativa") })).mutation(async ({ input }) => {
    const db = await requireDb();
    const curso = (await db.select().from(cursos).where(eq(cursos.id, input.cursoId)).limit(1))[0];
    if (!curso) throw new TRPCError({ code: "NOT_FOUND", message: "Curso não encontrado" });
    const [res] = await db.insert(matriculas).values(input).onDuplicateKeyUpdate({ set: { status: input.status, precoPagoCentavos: input.precoPagoCentavos } });
    if (input.status === "ativa" && input.precoPagoCentavos > 0) {
      const cliente = (await db.select().from(clientes).where(eq(clientes.id, input.clienteId)).limit(1))[0];
      await db.insert(financeiroLancamentos).values({ tipo: "entrada", origem: "curso", descricao: `Curso ${curso.titulo} — ${cliente?.nome ?? ""}`, categoria: "Curso", clienteId: input.clienteId, matriculaId: Number(res.insertId), valorBrutoCentavos: input.precoPagoCentavos, valorLiquidoCentavos: input.precoPagoCentavos, formaPagamento: input.formaPagamento, status: "pago", data: todaySP() });
    }
    return { ok: true };
  }),
  mudarMatricula: adminProcedure.input(z.object({ id: z.number().int(), status: z.enum(["pendente", "ativa", "cancelada"]) })).mutation(async ({ input }) => {
    const db = await requireDb();
    await db.update(matriculas).set({ status: input.status }).where(eq(matriculas.id, input.id));
    return { ok: true };
  }),
  comentarios: adminProcedure.query(async () => {
    const db = await requireDb();
    return db
      .select({ c: aulaComentarios, nome: clientes.nome, aula: cursoAulas.titulo })
      .from(aulaComentarios)
      .innerJoin(clientes, eq(clientes.id, aulaComentarios.clienteId))
      .innerJoin(cursoAulas, eq(cursoAulas.id, aulaComentarios.aulaId))
      .orderBy(desc(aulaComentarios.criadoEm))
      .limit(200);
  }),
  moderarComentario: adminProcedure.input(z.object({ id: z.number().int(), status: z.enum(["pendente", "aprovado", "oculto"]).optional(), resposta: z.string().max(1000).optional() })).mutation(async ({ input }) => {
    const db = await requireDb();
    await db.update(aulaComentarios).set({ status: input.status, respostaAdmin: input.resposta ?? null, respostaEm: input.resposta ? new Date() : null }).where(eq(aulaComentarios.id, input.id));
    return { ok: true };
  }),
});

export const comunicadosRouter = router({
  lista: adminProcedure.query(async () => {
    const db = await requireDb();
    const lista = await db.select().from(comunicados).orderBy(desc(comunicados.criadoEm));
    const aceites = await db.select({ comunicadoId: comunicadoAceites.comunicadoId, aceitoEm: comunicadoAceites.aceitoEm, nome: clientes.nome }).from(comunicadoAceites).leftJoin(clientes, eq(clientes.id, comunicadoAceites.clienteId));
    const totalClientes = await db.select({ n: sql<number>`count(*)` }).from(clientes);
    return lista.map(c => {
      const a = aceites.filter(x => x.comunicadoId === c.id);
      const porDia: Record<string, number> = {};
      a.forEach(x => { const d = todaySP(x.aceitoEm); porDia[d] = (porDia[d] ?? 0) + 1; });
      return { ...c, aceites: a.length, porDia: Object.entries(porDia).map(([data, n]) => ({ data, n })), totalClientes: Number(totalClientes[0]?.n ?? 0), lista: a };
    });
  }),
  salvar: adminProcedure.input(z.object({ id: z.number().int().optional(), titulo: z.string().min(2).max(160), mensagem: z.string().min(5).max(4000), inicioEm: z.string(), fimEm: z.string(), ativo: z.boolean().default(true) })).mutation(async ({ input }) => {
    const db = await requireDb();
    const { id, ...rest } = input;
    const dados = { ...rest, inicioEm: new Date(input.inicioEm), fimEm: new Date(input.fimEm), versao: `${todaySP()}-${Date.now().toString(36).slice(-4)}` };
    if (id) await db.update(comunicados).set(dados).where(eq(comunicados.id, id));
    else await db.insert(comunicados).values(dados);
    return { ok: true };
  }),
  desativar: adminProcedure.input(z.object({ id: z.number().int() })).mutation(async ({ input }) => {
    const db = await requireDb();
    await db.update(comunicados).set({ ativo: false }).where(eq(comunicados.id, input.id));
    return { ok: true };
  }),
});

