import { TRPCError } from "@trpc/server";
import { and, asc, between, desc, eq, gte, inArray, lte, sql } from "drizzle-orm";
import { z } from "zod";
import {
  agendamentos,
  arquivos,
  aulaComentarios,
  aulaProgresso,
  automacaoDisparos,
  clientes,
  cursoAulas,
  cursoModulos,
  cursos,
  estoqueCompras,
  estoqueItens,
  estoqueLotes,
  estoqueConsumos,
  fornecedores,
  fichasProcedimento,
  financeiroLancamentos,
  listaEspera,
  matriculas,
  servicos,
  settings,
  whatsappMensagens,
} from "../../drizzle/schema";
import { requireDb } from "../db";
import { adminOuClienteProcedure, adminProcedure, router } from "../_core/trpc";
import { zDate, zPagamento } from "../lib/portal";
import { getConfig, saveConfig, type StudioConfig } from "../config/studioConfig";
import { addDays, brDate, todaySP, WEEKDAY_NAMES } from "../lib/time";
import { labelPagamento, processarFila, rodarRotinasDiarias, enviarRecibosDoDia, enviarRelatorioDiario, relatorioDiario, contarFila, horariosVagos } from "../services/automacoes";
import { buildTemplate, enviarWhatsapp, render, links, money } from "../services/whatsapp";
import { getArquivo, urlDeArquivo } from "../services/arquivos";
import { brShort } from "../lib/time";

export const financeiroRouter = router({
  resumo: adminProcedure.input(z.object({ from: zDate, to: zDate })).query(async ({ input }) => {
    const db = await requireDb();
    const lanc = await db.select().from(financeiroLancamentos).where(between(financeiroLancamentos.data, input.from, input.to)).orderBy(desc(financeiroLancamentos.data), desc(financeiroLancamentos.id));
    const pago = lanc.filter(l => l.status === "pago");
    const entradas = pago.filter(l => l.tipo === "entrada");
    const saidas = pago.filter(l => l.tipo === "saida");
    const soma = (ls: typeof lanc) => ls.reduce((s, l) => s + l.valorLiquidoCentavos, 0);
    const porForma: Record<string, number> = {};
    entradas.forEach(l => (porForma[labelPagamento(l.formaPagamento)] = (porForma[labelPagamento(l.formaPagamento)] ?? 0) + l.valorLiquidoCentavos));
    const porOrigem: Record<string, number> = {};
    entradas.forEach(l => (porOrigem[l.origem] = (porOrigem[l.origem] ?? 0) + l.valorLiquidoCentavos));
    const porCategoria: Record<string, number> = {};
    saidas.forEach(l => (porCategoria[l.categoria ?? "Outros"] = (porCategoria[l.categoria ?? "Outros"] ?? 0) + l.valorLiquidoCentavos));
    const porDia: Record<string, { entradas: number; saidas: number }> = {};
    for (let d = input.from; d <= input.to; d = addDays(d, 1)) porDia[d] = { entradas: 0, saidas: 0 };
    pago.forEach(l => { porDia[l.data] ||= { entradas: 0, saidas: 0 }; porDia[l.data][l.tipo === "entrada" ? "entradas" : "saidas"] += l.valorLiquidoCentavos; });
    const servicosRank = await db
      .select({ servicoId: agendamentos.servicoId, n: sql<number>`count(*)`, total: sql<number>`coalesce(sum(${agendamentos.valorFinalCentavos}),0)` })
      .from(agendamentos)
      .where(and(eq(agendamentos.status, "concluido"), between(agendamentos.data, input.from, input.to)))
      .groupBy(agendamentos.servicoId)
      .orderBy(desc(sql`sum(${agendamentos.valorFinalCentavos})`));
    const servs = await db.select({ id: servicos.id, nome: servicos.nome }).from(servicos);
    const atendimentos = servicosRank.reduce((s, r) => s + Number(r.n), 0);
    const nomes = Object.fromEntries(servs.map(s => [s.id, s.nome]));
    return {
      lancamentos: lanc.map(l => ({ ...l, clienteNome: null })),
      entradas: soma(entradas),
      saidas: soma(saidas),
      saldo: soma(entradas) - soma(saidas),
      pendentes: lanc.filter(l => l.status === "pendente").reduce((s, l) => s + l.valorLiquidoCentavos, 0),
      ticketMedio: atendimentos ? Math.round(soma(entradas.filter(l => l.origem === "servico")) / atendimentos) : 0,
      porForma,
      porOrigem,
      porCategoria,
      porDia: Object.entries(porDia).map(([data, v]) => ({ data, ...v })),
      servicosRank: servicosRank.map(r => ({ nome: nomes[r.servicoId] ?? "—", n: Number(r.n), total: Number(r.total) })),
      atendimentos,
    };
  }),
  salvar: adminProcedure
    .input(z.object({ id: z.number().int().optional(), tipo: z.enum(["entrada", "saida"]), origem: z.enum(["servico", "curso", "despesa_fixa", "despesa_variavel", "compra_material", "outros"]), descricao: z.string().min(2).max(240), categoria: z.string().max(120).optional().nullable(), valorCentavos: z.number().int().min(0), descontoCentavos: z.number().int().min(0).default(0), formaPagamento: zPagamento, status: z.enum(["pago", "pendente"]), data: zDate, vencimento: zDate.optional().nullable(), recorrente: z.boolean().default(false), clienteId: z.number().int().optional().nullable(), comprovanteKey: z.string().max(400).optional().nullable() }))
    .mutation(async ({ input }) => {
      const db = await requireDb();
      const { id, valorCentavos, ...rest } = input;
      const dados = { ...rest, valorBrutoCentavos: valorCentavos, valorLiquidoCentavos: valorCentavos - input.descontoCentavos };
      if (id) await db.update(financeiroLancamentos).set(dados).where(eq(financeiroLancamentos.id, id));
      else await db.insert(financeiroLancamentos).values(dados);
      return { ok: true };
    }),
  marcarPago: adminProcedure.input(z.object({ id: z.number().int(), pago: z.boolean() })).mutation(async ({ input }) => {
    const db = await requireDb();
    await db.update(financeiroLancamentos).set({ status: input.pago ? "pago" : "pendente" }).where(eq(financeiroLancamentos.id, input.id));
    return { ok: true };
  }),
  excluir: adminProcedure.input(z.object({ id: z.number().int() })).mutation(async ({ input }) => {
    const db = await requireDb();
    await db.delete(financeiroLancamentos).where(eq(financeiroLancamentos.id, input.id));
    return { ok: true };
  }),
  exportCsv: adminProcedure.input(z.object({ from: zDate, to: zDate })).query(async ({ input }) => {
    const db = await requireDb();
    const lanc = await db.select().from(financeiroLancamentos).where(between(financeiroLancamentos.data, input.from, input.to)).orderBy(financeiroLancamentos.data);
    const linhas = ["Data;Tipo;Origem;Categoria;Descrição;Bruto;Desconto;Líquido;Forma;Status"].concat(
      lanc.map(l => [l.data, l.tipo, l.origem, l.categoria, `"${l.descricao.replace(/"/g, '""')}"`, (l.valorBrutoCentavos / 100).toFixed(2).replace(".", ","), (l.descontoCentavos / 100).toFixed(2).replace(".", ","), (l.valorLiquidoCentavos / 100).toFixed(2).replace(".", ","), labelPagamento(l.formaPagamento), l.status].join(";")),
    );
    return { csv: "\uFEFF" + linhas.join("\n"), nome: `financeiro-${input.from}-a-${input.to}.csv` };
  }),
});

export const estoqueRouter = router({
  lista: adminProcedure.query(async () => {
    const db = await requireDb();
    const [itens, compras, lotes] = await Promise.all([db.select().from(estoqueItens).orderBy(estoqueItens.nome), db.select().from(estoqueCompras).orderBy(desc(estoqueCompras.data), desc(estoqueCompras.id)).limit(100), db.select().from(estoqueLotes).orderBy(asc(estoqueLotes.validadeEm), desc(estoqueLotes.id)).limit(200)]);
    const nomes = Object.fromEntries(itens.map(i => [i.id, i.nome]));
    const itensComStatus = itens.map(i => ({ ...i, baixo: i.quantidade <= i.estoqueMinimo }));
    const sugestoesCompra = itensComStatus.filter(i => i.baixo).map(i => ({
      itemId: i.id,
      itemNome: i.nome,
      unidade: i.unidade,
      quantidadeAtual: i.quantidade,
      estoqueMinimo: i.estoqueMinimo,
      quantidadeSugerida: Math.max(1, i.estoqueMinimo - i.quantidade),
      custoEstimadoCentavos: Math.max(1, i.estoqueMinimo - i.quantidade) * i.ultimoCustoCentavos,
      motivo: i.quantidade === 0 ? "Última reserva consumida" : "Abaixo do estoque mínimo",
    }));
    const hoje = new Date().toISOString().slice(0, 10);
    const limiteValidade = new Date(Date.now() + 30 * 86400_000).toISOString().slice(0, 10);
    const lotesComStatus = lotes.map(l => ({ ...l, itemNome: nomes[l.itemId] ?? "—", vencido: !!l.validadeEm && l.validadeEm < hoje, venceEmBreve: !!l.validadeEm && l.validadeEm >= hoje && l.validadeEm <= limiteValidade }));
    return { itens: itensComStatus, compras: compras.map(c => ({ ...c, itemNome: nomes[c.itemId] ?? "—" })), lotes: lotesComStatus, sugestoesCompra };
  }),
  salvarItem: adminProcedure.input(z.object({ id: z.number().int().optional(), nome: z.string().min(2).max(160), categoria: z.string().max(120).optional().nullable(), unidade: z.string().min(1).max(20), quantidade: z.number().int().min(0).default(0), estoqueMinimo: z.number().int().min(0).default(0), ultimoCustoCentavos: z.number().int().min(0).default(0) })).mutation(async ({ input }) => {
    const db = await requireDb();
    const { id, ...dados } = input;
    if (id) await db.update(estoqueItens).set(dados).where(eq(estoqueItens.id, id));
    else await db.insert(estoqueItens).values(dados);
    return { ok: true };
  }),
  ajustar: adminProcedure.input(z.object({ id: z.number().int(), delta: z.number().int(), motivo: z.string().max(200).optional() })).mutation(async ({ input }) => {
    const db = await requireDb();
    const i = (await db.select().from(estoqueItens).where(eq(estoqueItens.id, input.id)).limit(1))[0];
    if (!i) throw new TRPCError({ code: "NOT_FOUND", message: "Item não encontrado" });
    await db.update(estoqueItens).set({ quantidade: Math.max(0, i.quantidade + input.delta) }).where(eq(estoqueItens.id, input.id));
    return { ok: true, quantidade: Math.max(0, i.quantidade + input.delta) };
  }),
  compra: adminProcedure.input(z.object({ itemId: z.number().int(), quantidade: z.number().int().min(1), custoTotalCentavos: z.number().int().min(0), fornecedor: z.string().max(160).optional(), formaPagamento: zPagamento, status: z.enum(["pago", "pendente"]), data: zDate })).mutation(async ({ input }) => {
    const db = await requireDb();
    const item = (await db.select().from(estoqueItens).where(eq(estoqueItens.id, input.itemId)).limit(1))[0];
    if (!item) throw new TRPCError({ code: "NOT_FOUND", message: "Item não encontrado" });
    const [res] = await db.insert(estoqueCompras).values(input);
    await db.update(estoqueItens).set({ quantidade: item.quantidade + input.quantidade, ultimoCustoCentavos: Math.round(input.custoTotalCentavos / input.quantidade) }).where(eq(estoqueItens.id, item.id));
    const [lanc] = await db.insert(financeiroLancamentos).values({ tipo: "saida", origem: "compra_material", descricao: `Compra: ${item.nome} (${input.quantidade} ${item.unidade})${input.fornecedor ? ` — ${input.fornecedor}` : ""}`, categoria: item.categoria ?? "Materiais", compraId: Number(res.insertId), valorBrutoCentavos: input.custoTotalCentavos, valorLiquidoCentavos: input.custoTotalCentavos, formaPagamento: input.formaPagamento, status: input.status, data: input.data });
    await db.update(estoqueCompras).set({ lancamentoId: Number(lanc.insertId) }).where(eq(estoqueCompras.id, Number(res.insertId)));
    return { ok: true };
  }),
  salvarLote: adminProcedure.input(z.object({ id: z.number().int().optional(), itemId: z.number().int(), fornecedorId: z.number().int().optional().nullable(), codigoLote: z.string().max(80).optional().nullable(), validadeEm: zDate.optional().nullable(), quantidadeInicial: z.number().int().min(1), quantidadeRestante: z.number().int().min(0), unidade: z.string().min(1).max(20), custoTotalCentavos: z.number().int().min(0), status: z.enum(["lacrado", "aberto", "esgotado", "descartado"]), recebidoEm: zDate, observacoes: z.string().max(2000).optional().nullable() })).mutation(async ({ input }) => {
    const db = await requireDb();
    const { id, ...rest } = input;
    const dados = { ...rest, abertoEm: input.status === "aberto" ? new Date() : undefined };
    if (id) await db.update(estoqueLotes).set(dados).where(eq(estoqueLotes.id, id));
    else await db.insert(estoqueLotes).values(dados);
    return { ok: true };
  }),
  alterarStatusLote: adminProcedure.input(z.object({ id: z.number().int(), status: z.enum(["lacrado", "aberto", "esgotado", "descartado"]) })).mutation(async ({ input }) => {
    const db = await requireDb();
    await db.update(estoqueLotes).set({ status: input.status, abertoEm: input.status === "aberto" ? new Date() : undefined, descartadoEm: input.status === "descartado" ? new Date() : undefined }).where(eq(estoqueLotes.id, input.id));
    return { ok: true };
  }),
  consumirLote: adminProcedure.input(z.object({ loteId: z.number().int(), quantidade: z.number().int().min(1), motivo: z.string().min(2).max(200), agendamentoId: z.number().int().optional().nullable() })).mutation(async ({ input }) => {
    const db = await requireDb();
    const lote = (await db.select().from(estoqueLotes).where(eq(estoqueLotes.id, input.loteId)).limit(1))[0];
    if (!lote) throw new TRPCError({ code: "NOT_FOUND", message: "Lote não encontrado" });
    if (["esgotado", "descartado"].includes(lote.status) || lote.quantidadeRestante < input.quantidade) throw new TRPCError({ code: "BAD_REQUEST", message: "Saldo insuficiente ou lote indisponível" });
    const custoUnit = lote.quantidadeInicial ? Math.round(lote.custoTotalCentavos / lote.quantidadeInicial) : 0;
    const restante = lote.quantidadeRestante - input.quantidade;
    await db.insert(estoqueConsumos).values({ loteId: lote.id, itemId: lote.itemId, agendamentoId: input.agendamentoId, quantidade: input.quantidade, motivo: input.motivo, custoCentavos: custoUnit * input.quantidade });
    await db.update(estoqueLotes).set({ quantidadeRestante: restante, status: restante === 0 ? "esgotado" : "aberto", abertoEm: lote.abertoEm ?? new Date() }).where(eq(estoqueLotes.id, lote.id));
    return { ok: true, quantidadeRestante: restante, custoCentavos: custoUnit * input.quantidade };
  }),
});

const zFornecedor = z.object({
  id: z.number().int().optional(),
  nome: z.string().trim().min(2).max(180),
  categoria: z.enum(["materiais", "manutencao_predial", "equipamentos", "descartaveis", "outros"]),
  telefone: z.string().trim().max(30).optional().nullable(),
  whatsapp: z.string().trim().max(30).optional().nullable(),
  observacoes: z.string().max(4000).optional().nullable(),
  ativo: z.boolean().default(true),
});

export const fornecedoresRouter = router({
  lista: adminProcedure
    .input(z.object({ busca: z.string().trim().max(120).optional(), categoria: z.string().optional() }).optional())
    .query(async ({ input }) => {
      const db = await requireDb();
      const filtros = [eq(fornecedores.ativo, true)];
      if (input?.categoria && input.categoria !== "todas") filtros.push(eq(fornecedores.categoria, input.categoria as typeof fornecedores.categoria.enumValues[number]));
      const rows = await db.select().from(fornecedores).where(and(...filtros)).orderBy(asc(fornecedores.nome));
      const busca = input?.busca?.toLocaleLowerCase("pt-BR");
      return busca ? rows.filter(r => `${r.nome} ${r.telefone ?? ""} ${r.whatsapp ?? ""} ${r.observacoes ?? ""}`.toLocaleLowerCase("pt-BR").includes(busca)) : rows;
    }),
  salvar: adminProcedure.input(zFornecedor).mutation(async ({ input }) => {
    const db = await requireDb();
    const { id, ...dados } = input;
    if (id) await db.update(fornecedores).set(dados).where(eq(fornecedores.id, id));
    else await db.insert(fornecedores).values(dados);
    return { ok: true };
  }),
  arquivar: adminProcedure.input(z.object({ id: z.number().int() })).mutation(async ({ input }) => {
    const db = await requireDb();
    await db.update(fornecedores).set({ ativo: false }).where(eq(fornecedores.id, input.id));
    return { ok: true };
  }),
});

export const automacoesRouter = router({
  painel: adminProcedure.query(async () => {
    const db = await requireDb();
    const cfg = await getConfig();
    const [fila, mensagens, ultimas, hojeConcl] = await Promise.all([
      db.select().from(automacaoDisparos).where(eq(automacaoDisparos.status, "agendado")).orderBy(asc(automacaoDisparos.agendadoPara)).limit(100),
      db.select({ m: whatsappMensagens, nome: clientes.nome }).from(whatsappMensagens).leftJoin(clientes, eq(clientes.id, whatsappMensagens.clienteId)).orderBy(desc(whatsappMensagens.criadoEm)).limit(150),
      db.select().from(automacaoDisparos).where(inArray(automacaoDisparos.status, ["enviado", "cancelado", "falhou"])).orderBy(desc(automacaoDisparos.processadoEm)).limit(60),
      db.select({ n: sql<number>`count(*)` }).from(whatsappMensagens).where(gte(whatsappMensagens.criadoEm, new Date(Date.now() - 86400_000))),
    ]);
    const clientesFila = await db.select({ id: clientes.id, nome: clientes.nome }).from(clientes);
    const nomes = Object.fromEntries(clientesFila.map(c => [c.id, c.nome]));
    return {
      config: cfg.whatsapp,
      marca: cfg.marca,
      fila: fila.map(f => ({ ...f, clienteNome: f.clienteId ? nomes[f.clienteId] ?? "—" : "—" })),
      historico: ultimas.map(h => ({ ...h, clienteNome: h.clienteId ? nomes[h.clienteId] : "—" })),
      mensagens: mensagens.map(x => ({ ...x.m, clienteNome: x.nome })),
      enviadas24h: Number(hojeConcl[0]?.n ?? 0),
    };
  }),
  cancelar: adminProcedure.input(z.object({ id: z.number().int() })).mutation(async ({ input }) => {
    const db = await requireDb();
    await db.update(automacaoDisparos).set({ status: "cancelado", motivo: "Cancelado manualmente", processadoEm: new Date() }).where(eq(automacaoDisparos.id, input.id));
    return { ok: true };
  }),
  antecipar: adminProcedure.input(z.object({ id: z.number().int() })).mutation(async ({ input }) => {
    const db = await requireDb();
    await db.update(automacaoDisparos).set({ agendadoPara: new Date(Date.now() - 1000) }).where(eq(automacaoDisparos.id, input.id));
    return processarFila();
  }),
  processar: adminProcedure.mutation(() => processarFila()),
  rodarRotinas: adminProcedure.mutation(() => rodarRotinasDiarias()),
  contarFila: adminProcedure.query(async () => ({ agendados: await contarFila() })),
  enviarManual: adminProcedure
    .input(z.object({ destino: z.enum(["cliente", "grupo"]), clienteId: z.number().int().optional(), texto: z.string().min(2).max(2000) }))
    .mutation(async ({ input }) => {
      const db = await requireDb();
      const cfg = await getConfig();
      if (input.destino === "cliente") {
        if (!input.clienteId) throw new TRPCError({ code: "BAD_REQUEST", message: "Selecione a cliente" });
        const c = (await db.select().from(clientes).where(eq(clientes.id, input.clienteId)).limit(1))[0];
        if (!c) throw new TRPCError({ code: "NOT_FOUND", message: "Cliente não encontrada" });
        if (!c.consentLembretes) throw new TRPCError({ code: "BAD_REQUEST", message: "Cliente optou por não receber mensagens" });
        await enviarWhatsapp(cfg, { clienteId: c.id, destinatario: c.whatsapp, tipo: "manual", conteudo: input.texto });
        return { ok: true };
      }
      await enviarWhatsapp(cfg, { destinatario: cfg.whatsapp.grupoDestino || cfg.whatsapp.grupoNome, destinoTipo: "grupo", tipo: "manual", conteudo: input.texto });
      return { ok: true };
    }),
  reciboDia: adminProcedure.input(z.object({ data: zDate.optional() })).mutation(async ({ input }) => {
    const cfg = await getConfig();
    return { enviados: await enviarRecibosDoDia(cfg, input.data ?? todaySP()) };
  }),
  relatorio: adminProcedure.input(z.object({ data: zDate.optional() })).query(({ input }) => relatorioDiario(input.data ?? todaySP())),
  enviarRelatorio: adminProcedure.input(z.object({ data: zDate.optional() })).mutation(async ({ input }) => {
    const cfg = await getConfig();
    await enviarRelatorioDiario(cfg, input.data ?? todaySP(), new Date());
    return { ok: true };
  }),
  vagas: adminProcedure.input(z.object({ dias: z.number().int().min(1).max(60).default(7) }).optional()).query(async ({ input }) => {
    const cfg = await getConfig();
    const vagas = await horariosVagos(cfg, new Date(), input?.dias ?? 7);
    return vagas.map(v => ({ ...v, diaSemana: WEEKDAY_NAMES[new Date(`${v.data}T12:00:00Z`).getUTCDay()], curta: brShort(v.data) }));
  }),
  divulgarVagas: adminProcedure.mutation(async () => {
    const cfg = await getConfig();
    const vagas = await horariosVagos(cfg, new Date(), cfg.divulgacaoVagas.diasAntecedencia);
    const total = vagas.reduce((s, v) => s + v.horas.length, 0);
    if (!total) throw new TRPCError({ code: "BAD_REQUEST", message: "Nenhum horário livre no período." });
    const lista = vagas.map(v => `• ${WEEKDAY_NAMES[new Date(`${v.data}T12:00:00Z`).getUTCDay()]} ${brShort(v.data)}: ${v.horas.join(", ")}`).join("\n");
    await enviarWhatsapp(cfg, { destinatario: cfg.whatsapp.grupoDestino || cfg.whatsapp.grupoNome, destinoTipo: "grupo", tipo: "divulgacao_vagas", conteudo: render(cfg.whatsapp.templates.divulgacaoVagas, { lista_vagas: lista, link_agendamento: links(cfg).agendamento }) });
    return { ok: true, vagas: total };
  }),
  testarTemplate: adminProcedure.input(z.object({ key: z.string() })).mutation(async ({ input }) => {
    const cfg = await getConfig();
    const key = input.key as keyof StudioConfig["whatsapp"]["templates"];
    const texto = buildTemplate(cfg, key, { nome: "Maria" }, {
      data: "12/03/2026", hora: "14:00", procedimento: "Alongamento", valor: "R$ 60,00", expira: "18h00", chave_pix: cfg.marca.chavePix, cupom: cfg.aniversario.cupom,
      data_manutencao: "20/03/2026", saldo: "R$ 15,00", modelo_fidelidade: cfg.fidelidade.modelo === "cashback" ? "cashback" : "pontos", data_expira: "30/06/2026",
      periodo: "abril", lista_vagas: "• Segunda 13/04: 09:00, 10:30", valor_bruto: "R$ 150,00", desconto: "R$ 0,00", valor_liquido: "R$ 150,00",
      forma_pagamento: "Pix", ocorrencias: 2, acao: "cobrança de sinal", link_confirmacao: links(cfg).confirmacao("exemplo"), codigo: "123456", aviso_reajuste: "Atenção: a partir de 01/05 vale a nova tabela.",
    });
    return { texto };
  }),
});

const zConfig = z.record(z.string(), z.unknown());

export const configRouter = router({
  obter: adminProcedure.query(async () => {
    const cfg = await getConfig();
    const db = await requireDb();
    const marcas = await db.select().from(servicos);
    return { config: cfg, servicos: marcas.map(s => ({ id: s.id, nome: s.nome, precoCentavos: s.precoCentavos })) };
  }),
  salvar: adminProcedure.input(zConfig).mutation(async ({ input }) => ({ config: await saveConfig(input as Partial<StudioConfig>) })),
  atualizarServicoPreco: adminProcedure.input(z.object({ id: z.number().int(), precoCentavos: z.number().int().min(0) })).mutation(async ({ input }) => {
    const db = await requireDb();
    await db.update(servicos).set({ precoCentavos: input.precoCentavos }).where(eq(servicos.id, input.id));
    return { ok: true };
  }),
  excluirTudo: adminProcedure.input(z.object({ confirmar: z.literal("APAGAR") })).mutation(async () => ({ ok: false, motivo: "Operação desativada por segurança." })),
});

export const arquivosRouter = router({
  /** URL temporária para arquivo privado (admin, dona ou aluno matriculado). */
  url: adminOuClienteProcedure.input(z.object({ id: z.number().int().optional(), chave: z.string().max(400).optional() })).mutation(async ({ ctx, input }) => {
    const db = await requireDb();
    let a = input.id ? await getArquivo(input.id) : null;
    if (!a && input.chave) a = (await db.select().from(arquivos).where(eq(arquivos.chave, input.chave)).limit(1))[0] ?? null;
    if (!a) throw new TRPCError({ code: "NOT_FOUND", message: "Arquivo não encontrado" });
    const admin = ctx.user?.role === "admin";
    let ok = admin || (a.donoClienteId != null && ctx.cliente?.id === a.donoClienteId);
    if (!ok && ctx.cliente && a.categoria === "material_curso") {
      const aula = (await db.select().from(cursoAulas).where(eq(cursoAulas.materialKey, a.chave)).limit(1))[0];
      if (aula) {
        const mod = (await db.select().from(cursoModulos).where(eq(cursoModulos.id, aula.moduloId)).limit(1))[0];
        if (mod) ok = !!(await db.select({ id: matriculas.id }).from(matriculas).where(and(eq(matriculas.cursoId, mod.cursoId), eq(matriculas.clienteId, ctx.cliente.id), eq(matriculas.status, "ativa"))).limit(1))[0];
      }
    }
    if (!ok) throw new TRPCError({ code: "FORBIDDEN", message: "Sem permissão" });
    return { url: await urlDeArquivo(a), nome: a.nome };
  }),
});
