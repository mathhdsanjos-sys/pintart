import crypto from "node:crypto";
import { and, asc, between, desc, eq, gte, inArray, isNull, lte, or, sql } from "drizzle-orm";
import {
  agendamentos,
  automacaoDisparos,
  clientes,
  cursos,
  fidelidadeMovimentos,
  financeiroLancamentos,
  matriculas,
  listaEspera,
  precosReajustes,
  servicos,
  whatsappMensagens,
  settings,
  type Agendamento,
} from "../../drizzle/schema";
import { requireDb } from "../db";
import { getConfig, type StudioConfig } from "../config/studioConfig";
import { addDays, brDate, brShort, hhmmToMin, minutesNowSP, minToHhmm, spInstant, spParts, todaySP, WEEKDAY_NAMES } from "../lib/time";
import { computeDaySlots, toBusyByDate, windowEnd } from "../domain/slots";
import { saldoAtual } from "../domain/fidelidade";
import { buildTemplate, enviarWhatsapp, links, money, render } from "./whatsapp";
import type { TemplateKey } from "../config/studioConfig";
import { notifyOwner } from "../_core/notification";

export type TipoDisparo =
  | "lembrete_24h"
  | "lembrete_2h"
  | "aniversario"
  | "manutencao_d5"
  | "manutencao_d0"
  | "manutencao_d3"
  | "pos_venda"
  | "retencao"
  | "saldo_expirando"
  | "abertura_agenda"
  | "aviso_faltas";

/** Cria (uma única vez por tipo + referência) um disparo na fila. */
export async function enfileirar(args: {
  tipo: TipoDisparo;
  refTipo: string;
  refId: number;
  clienteId: number | null;
  quando: Date;
}) {
  const db = await requireDb();
  await db
    .insert(automacaoDisparos)
    .ignore()
    .values({ tipo: args.tipo, refTipo: args.refTipo, refId: args.refId, clienteId: args.clienteId, agendadoPara: args.quando });
}

/** Cancela disparos pendentes de um agendamento (ex.: cliente reagendou). */
export async function cancelarDisparosDoAgendamento(agendamentoId: number, motivo: string, tipos?: TipoDisparo[]) {
  const db = await requireDb();
  const conds = [eq(automacaoDisparos.refTipo, "agendamento"), eq(automacaoDisparos.refId, agendamentoId), eq(automacaoDisparos.status, "agendado")];
  if (tipos?.length) conds.push(inArray(automacaoDisparos.tipo, tipos));
  await db.update(automacaoDisparos).set({ status: "cancelado", motivo, processadoEm: new Date() }).where(and(...conds));
}

/** Agenda lembretes 24h/2h, pós-venda e retenção para um agendamento. */
export async function agendarAutomacoesDoAgendamento(cfg: StudioConfig, a: Pick<Agendamento, "id" | "clienteId" | "data" | "horaInicio">) {
  const start = spInstant(a.data, a.horaInicio);
  await enfileirar({ tipo: "lembrete_24h", refTipo: "agendamento", refId: a.id, clienteId: a.clienteId, quando: new Date(start.getTime() - 24 * 3600_000) });
  await enfileirar({ tipo: "lembrete_2h", refTipo: "agendamento", refId: a.id, clienteId: a.clienteId, quando: new Date(start.getTime() - 2 * 3600_000) });
  const end = new Date(start.getTime() + 90 * 60_000);
  await enfileirar({ tipo: "pos_venda", refTipo: "agendamento", refId: a.id, clienteId: a.clienteId, quando: new Date(end.getTime() + cfg.whatsapp.posVendaHoras * 3600_000) });
  await enfileirar({ tipo: "retencao", refTipo: "agendamento", refId: a.id, clienteId: a.clienteId, quando: new Date(end.getTime() + cfg.whatsapp.retencaoHoras * 3600_000) });
}

/** Agenda a régua de manutenção (D-5, D0, D+3). */
export async function agendarReguaManutencao(cfg: StudioConfig, clienteId: number, proxima: string | null) {
  if (!proxima) return;
  await enfileirar({ tipo: "manutencao_d5", refTipo: "cliente", refId: clienteId, clienteId, quando: spInstant(addDays(proxima, -cfg.manutencao.diasLembrete), "09:00") });
  await enfileirar({ tipo: "manutencao_d0", refTipo: "cliente", refId: clienteId, clienteId, quando: spInstant(proxima, "09:00") });
  await enfileirar({ tipo: "manutencao_d3", refTipo: "cliente", refId: clienteId, clienteId, quando: spInstant(addDays(proxima, cfg.manutencao.diasFollowup), "09:00") });
}

function nextWindowStart(cfg: StudioConfig, now: Date) {
  const p = spParts(now);
  const [h, m] = cfg.whatsapp.janelaInicio.split(":").map(Number);
  if (p.hour * 60 + p.minute < h * 60 + m) return spInstant(todaySP(now), cfg.whatsapp.janelaInicio);
  return spInstant(addDays(todaySP(now), 1), cfg.whatsapp.janelaInicio);
}

async function clienteAtivo(db: Awaited<ReturnType<typeof requireDb>>, id: number | null) {
  if (!id) return null;
  const r = await db.select().from(clientes).where(eq(clientes.id, id)).limit(1);
  return r[0] ?? null;
}

async function temAgendamentoFuturo(db: Awaited<ReturnType<typeof requireDb>>, clienteId: number, hoje: string, exceto?: number) {
  const rows = await db
    .select({ id: agendamentos.id, data: agendamentos.data, horaInicio: agendamentos.horaInicio })
    .from(agendamentos)
    .where(and(eq(agendamentos.clienteId, clienteId), inArray(agendamentos.status, ["pendente", "confirmado"]), gte(agendamentos.data, hoje)));
  return rows.find(r => r.id !== exceto) ?? null;
}

export type ResultadoProcessamento = { enviados: number; cancelados: number; falhas: number; adiados: number };

/** Processa a fila de automações vencidas. Idempotente. */
export async function processarFila(now: Date = new Date()): Promise<ResultadoProcessamento> {
  const db = await requireDb();
  const cfg = await getConfig();
  const out: ResultadoProcessamento = { enviados: 0, cancelados: 0, falhas: 0, adiados: 0 };
  const hoje = todaySP(now);
  const due = await db
    .select()
    .from(automacaoDisparos)
    .where(and(eq(automacaoDisparos.status, "agendado"), lte(automacaoDisparos.agendadoPara, now)))
    .orderBy(asc(automacaoDisparos.agendadoPara))
    .limit(300);

  for (const item of due) {
    const finalizar = (status: "enviado" | "cancelado" | "falhou", motivo?: string) =>
      db.update(automacaoDisparos).set({ status, motivo: motivo ?? null, processadoEm: new Date() }).where(eq(automacaoDisparos.id, item.id));
    const cliente = await clienteAtivo(db, item.clienteId);
    if (!cliente) {
      await finalizar("cancelado", "Cliente inexistente");
      out.cancelados++;
      continue;
    }

    // Janela comercial para mensagens a clientes.
    if (item.tipo !== "aviso_faltas" && (spParts(now).hour * 60 + spParts(now).minute < hhmmToMin(cfg.whatsapp.janelaInicio) || spParts(now).hour * 60 + spParts(now).minute >= hhmmToMin(cfg.whatsapp.janelaFim))) {
      await db.update(automacaoDisparos).set({ agendadoPara: nextWindowStart(cfg, now) }).where(eq(automacaoDisparos.id, item.id));
      out.adiados++;
      continue;
    }

    let texto: string | null = null;
    let motivoCancel: string | null = null;
    type MsgTipo = (typeof whatsappMensagens.$inferInsert)["tipo"];
    let tipoMsg: MsgTipo = "manual";

    if (item.refTipo === "agendamento") {
      const r = await db.select().from(agendamentos).where(eq(agendamentos.id, item.refId)).limit(1);
      const a = r[0];
      if (!a) motivoCancel = "Agendamento inexistente";
      else {
        const s = (await db.select().from(servicos).where(eq(servicos.id, a.servicoId)).limit(1))[0];
        const proc = s?.nome ?? "procedimento";
        if (item.tipo === "lembrete_24h" || item.tipo === "lembrete_2h") {
          if (!["pendente", "confirmado"].includes(a.status)) motivoCancel = `Agendamento ${a.status}`;
          else if (!cliente.consentLembretes) motivoCancel = "Sem consentimento de lembretes";
          else {
            const reaj = await avisoReajusteTexto(cfg, a);
            const vars = { procedimento: proc, data: brDate(a.data), hora: a.horaInicio, aviso_reajuste: reaj ?? "" };
            texto = buildTemplate(cfg, item.tipo === "lembrete_24h" ? "lembrete24h" : "lembrete2h", cliente, vars);
            tipoMsg = item.tipo;
          }
        } else if (item.tipo === "pos_venda") {
          if (a.status !== "concluido") motivoCancel = "Não concluído";
          else if (!s?.tagAplicacao) motivoCancel = "Serviço sem tag Aplicação";
          else {
            texto = buildTemplate(cfg, "posVenda", cliente, { procedimento: proc });
            tipoMsg = "pos_venda";
          }
        } else if (item.tipo === "retencao") {
          if (a.status !== "concluido") motivoCancel = "Não concluído";
          else {
            const futuro = await temAgendamentoFuturo(db, cliente.id, hoje, a.id);
            if (futuro) motivoCancel = "Cliente já reagendou";
            else {
              texto = buildTemplate(cfg, "retencao", cliente, { procedimento: proc });
              tipoMsg = "retencao";
            }
          }
        }
      }
    } else if (item.tipo === "aniversario") {
      if (!cliente.consentPromo) motivoCancel = "Sem consentimento promocional";
      else if (item.refTipo !== `ano_${now.getFullYear()}`) motivoCancel = "Ano anterior";
      else {
        texto = buildTemplate(cfg, "aniversario", cliente, { cupom: cfg.aniversario.cupom });
        tipoMsg = "aniversario";
      }
    } else if (item.tipo.startsWith("manutencao_")) {
      if (!cfg.whatsapp.ativos.manutencao || !cliente.consentLembretes) motivoCancel = "Automação desativada";
      else if (!cliente.proximaManutencaoEm) motivoCancel = "Sem próxima manutenção";
      else {
        const futuro = await temAgendamentoFuturo(db, cliente.id, hoje);
        if (futuro) motivoCancel = "Cliente já tem horário";
        else {
          const key: TemplateKey = item.tipo === "manutencao_d5" ? "manutencaoD5" : item.tipo === "manutencao_d0" ? "manutencaoD0" : "manutencaoD3";
          texto = buildTemplate(cfg, key, cliente, { data_manutencao: brDate(cliente.proximaManutencaoEm) });
          tipoMsg = item.tipo as MsgTipo;
        }
      }
    } else if (item.tipo === "saldo_expirando") {
      const movs = await db.select().from(fidelidadeMovimentos).where(eq(fidelidadeMovimentos.clienteId, cliente.id));
      const saldo = saldoAtual(movs, now);
      if (saldo <= 0) motivoCancel = "Sem saldo";
      else {
        texto = buildTemplate(cfg, "saldoExpirando", cliente, {
          saldo: cfg.fidelidade.modelo === "cashback" ? money(saldo) : `${saldo} pts`,
          modelo_fidelidade: cfg.fidelidade.modelo === "cashback" ? "cashback" : "pontos",
          data_expira: item.motivo ? brDate(item.motivo) : "",
        });
        tipoMsg = "saldo_expirando";
      }
    } else if (item.tipo === "abertura_agenda") {
      texto = buildTemplate(cfg, "aberturaAgenda", cliente, { periodo: item.motivo ?? "as próximas datas" });
      tipoMsg = "abertura_agenda";
    } else if (item.tipo === "aviso_faltas") {
      texto = buildTemplate(cfg, "avisoFaltas", cliente, { ocorrencias: item.motivo ?? "2", acao: "cobrança de sinal ou restrição" });
      tipoMsg = "aviso_faltas";
    }

    if (motivoCancel) {
      await finalizar("cancelado", motivoCancel);
      out.cancelados++;
    } else if (texto) {
      await enviarWhatsapp(cfg, { clienteId: cliente.id, destinatario: cliente.whatsapp, tipo: tipoMsg, conteudo: texto });
      await finalizar("enviado");
      out.enviados++;
    } else {
      await finalizar("falhou", "Tipo sem regra");
      out.falhas++;
    }
  }
  return out;
}

/** Texto de aviso prévio de reajuste para agendamentos dentro da janela. */
async function avisoReajusteTexto(cfg: StudioConfig, a: Pick<Agendamento, "data" | "servicoId">) {
  if (!cfg.reajuste.antecedenciaDias) return null;
  const db = await requireDb();
  const hoje = todaySP(new Date());
  const limite = addDays(hoje, cfg.reajuste.antecedenciaDias);
  const r = await db
    .select()
    .from(precosReajustes)
    .where(and(eq(precosReajustes.status, "programado"), gte(precosReajustes.vigenciaEm, new Date()), lte(precosReajustes.vigenciaEm, spInstant(limite, "23:59"))));
  const vig = r.sort((x, y) => x.vigenciaEm.getTime() - y.vigenciaEm.getTime())[0];
  if (!vig) return null;
  const novo = vig.tabela[String(a.servicoId)];
  const quando = vig.vigenciaEm.toISOString().slice(0, 10);
  return `Aviso: a partir de ${brDate(quando)}${novo ? ` o valor passa a ${money(novo)}` : " entra em vigor a nova tabela de preços"}.`;
}

/* ------------------------------------------------------------------ */
/* Rotinas diárias                                                     */
/* ------------------------------------------------------------------ */

async function flagDiaria(key: string, now: Date) {
  const db = await requireDb();
  const hoje = todaySP(now);
  const r = await db.select().from(settings).where(eq(settings.key, key)).limit(1);
  if (r[0] && (r[0].value as { dia: string }).dia === hoje) return false;
  const value = { dia: hoje };
  await db.insert(settings).values({ key, value }).onDuplicateKeyUpdate({ set: { value } });
  return true;
}

export async function rodarRotinasDiarias(now: Date = new Date()) {
  const db = await requireDb();
  const cfg = await getConfig();
  const hoje = todaySP(now);
  const minutos = spParts(now).hour * 60 + spParts(now).minute;
  const resumo = { aniversarios: 0, saldo: 0, divulgacao: false, recibos: 0, relatorio: false };

  // Aniversários (uma vez por ano).
  if (cfg.aniversario.ativo && cfg.whatsapp.ativos.aniversario && minutos >= 9 * 60 && (await flagDiaria("rotina_aniversario", now))) {
    const mmdd = hoje.slice(5);
    const todos = await db.select().from(clientes);
    for (const c of todos) {
      if (c.nascimento && c.nascimento.slice(5) === mmdd) {
        await enfileirar({ tipo: "aniversario", refTipo: `ano_${now.getFullYear()}`, refId: c.id, clienteId: c.id, quando: now });
        resumo.aniversarios++;
      }
    }
  }

  // Saldo expirando.
  if (cfg.fidelidade.ativo && cfg.whatsapp.ativos.saldoExpirando && (await flagDiaria("rotina_saldo", now))) {
    const limite = addDays(hoje, cfg.fidelidade.lembreteExpiracaoDias);
    const creditos = await db
      .select()
      .from(fidelidadeMovimentos)
      .where(and(inArray(fidelidadeMovimentos.tipo, ["credito", "bonus_manutencao", "bonus_indicacao"]), gte(fidelidadeMovimentos.expiraEm, hoje), lte(fidelidadeMovimentos.expiraEm, limite)));
    for (const m of creditos) {
      await enfileirar({ tipo: "saldo_expirando", refTipo: "saldo", refId: m.id, clienteId: m.clienteId, quando: now });
      await db.update(automacaoDisparos).set({ motivo: m.expiraEm }).where(and(eq(automacaoDisparos.tipo, "saldo_expirando"), eq(automacaoDisparos.refId, m.id)));
      resumo.saldo++;
    }
  }

  // Divulgação de horários vagos.
  if (cfg.divulgacaoVagas.ativo && (await flagDiaria("rotina_divulgacao", now))) {
    const [h, m] = cfg.divulgacaoVagas.hora.split(":").map(Number);
    const diaSemana = new Date(`${hoje}T12:00:00Z`).getUTCDay();
    const quando = cfg.divulgacaoVagas.frequencia === "semanal" ? diaSemana === 1 : true;
    if (quando && minutos >= h * 60 + m) resumo.divulgacao = await divulgarVagas(cfg, now);
  }

  // Fechamento diário: recibos + relatório consolidado.
  if (cfg.fechamento.ativo && (await flagDiaria("rotina_fechamento", now))) {
    const [h, m] = cfg.fechamento.horario.split(":").map(Number);
    if (minutos >= h * 60 + m) {
      resumo.recibos = await enviarRecibosDoDia(cfg, hoje);
      resumo.relatorio = await enviarRelatorioDiario(cfg, hoje, now);
    }
  }

  return resumo;
}

export async function horariosVagos(cfg: StudioConfig, now = new Date(), dias = 7) {
  const db = await requireDb();
  const hoje = todaySP(now);
  const fim = windowEnd(cfg, now);
  const ate = addDays(hoje, dias) < fim ? addDays(hoje, dias) : fim;
  const rows = await db
    .select({ data: agendamentos.data, horaInicio: agendamentos.horaInicio, duracaoMin: agendamentos.duracaoMin, status: agendamentos.status })
    .from(agendamentos)
    .where(between(agendamentos.data, hoje, ate));
  const busy = toBusyByDate(rows);
  const out: { data: string; horas: string[] }[] = [];
  for (let d = hoje; d <= ate; d = addDays(d, 1)) {
    const day = computeDaySlots({ cfg, busyByDate: busy, now }, d, 120);
    if (day.aberto && day.slots.length) out.push({ data: d, horas: day.slots.map(s => s.hora) });
  }
  return out;
}

async function divulgarVagas(cfg: StudioConfig, now: Date) {
  const vagas = await horariosVagos(cfg, now, cfg.divulgacaoVagas.diasAntecedencia);
  const total = vagas.reduce((s, v) => s + v.horas.length, 0);
  if (total < cfg.divulgacaoVagas.minimoHorasLivres) return false;
  const lista = vagas.map(v => `• ${WEEKDAY_NAMES[new Date(`${v.data}T12:00:00Z`).getUTCDay()]} ${brShort(v.data)}: ${v.horas.join(", ")}`).join("\n");
  const hash = crypto.createHash("sha1").update(lista).digest("hex");
  const db = await requireDb();
  const prev = await db.select().from(settings).where(eq(settings.key, "ultima_divulgacao")).limit(1);
  const prevVal = prev[0]?.value as { hash: string; em: string } | undefined;
  if (prevVal && prevVal.hash === hash && Date.now() - new Date(prevVal.em).getTime() < 20 * 3600_000) return false;
  const destino = cfg.whatsapp.grupoDestino || cfg.whatsapp.grupoNome;
  await enviarWhatsapp(cfg, {
    destinatario: destino,
    destinoTipo: "grupo",
    tipo: "divulgacao_vagas",
    conteudo: render(cfg.whatsapp.templates.divulgacaoVagas, { lista_vagas: lista, link_agendamento: links(cfg).agendamento }),
  });
  const value = { hash, em: now.toISOString() };
  await db.insert(settings).values({ key: "ultima_divulgacao", value }).onDuplicateKeyUpdate({ set: { value } });
  return true;
}

/** Dispara abertura de agenda para o público escolhido. */
export async function dispararAberturaAgenda(periodo: string) {
  const cfg = await getConfig();
  const db = await requireDb();
  const todos = await db.select().from(clientes);
  let alvo = todos;
  if (cfg.aberturaAgenda.publico === "recorrentes") alvo = todos.filter(c => c.totalAtendimentos >= 2);
  if (cfg.aberturaAgenda.publico === "lista_espera") {
    const ids = new Set((await db.select({ id: listaEspera.clienteId }).from(listaEspera).where(inArray(listaEspera.status, ["aguardando", "notificada"]))).map(r => r.id));
    alvo = todos.filter(c => ids.has(c.id));
  }
  for (const c of alvo) {
    await enfileirar({ tipo: "abertura_agenda", refTipo: "abertura", refId: c.id, clienteId: c.id, quando: new Date() });
    await db.update(automacaoDisparos).set({ motivo: periodo }).where(and(eq(automacaoDisparos.tipo, "abertura_agenda"), eq(automacaoDisparos.refId, c.id)));
  }
  return alvo.length;
}

export async function enviarRecibosDoDia(cfg: StudioConfig, dia: string) {
  if (!cfg.fechamento.reciboWhatsapp) return 0;
  const db = await requireDb();
  const rows = await db.select().from(agendamentos).where(and(eq(agendamentos.data, dia), eq(agendamentos.status, "concluido")));
  let n = 0;
  for (const a of rows) {
    const c = await clienteAtivo(db, a.clienteId);
    const s = (await db.select().from(servicos).where(eq(servicos.id, a.servicoId)).limit(1))[0];
    if (!c || c.canalPreferido === "email") continue;
    const texto = buildTemplate(cfg, "recibo", c, {
      data: brDate(a.data),
      hora: a.horaInicio,
      procedimento: s?.nome ?? "Procedimento",
      valor_bruto: money(a.precoBaseCentavos + a.custoExtraCentavos),
      desconto: money(a.descontoCentavos),
      valor_liquido: money(a.valorFinalCentavos),
      forma_pagamento: labelPagamento(a.formaPagamento),
    });
    await enviarWhatsapp(cfg, { clienteId: c.id, destinatario: c.whatsapp, tipo: "recibo", conteudo: texto });
    n++;
  }
  return n;
}

export function labelPagamento(p: string) {
  return (
    { pix: "Pix", dinheiro: "Dinheiro", credito: "Cartão de crédito", debito: "Cartão de débito", transferencia: "Transferência", nao_informado: "Não informado" } as Record<string, string>
  )[p] ?? p;
}

export async function relatorioDiario(dia: string) {
  const db = await requireDb();
  const ags = await db.select().from(agendamentos).where(eq(agendamentos.data, dia));
  const concluidos = ags.filter(a => a.status === "concluido");
  const faltas = ags.filter(a => a.status === "faltou").length;
  const cancelados = ags.filter(a => a.status === "cancelado").length;
  const bruto = concluidos.reduce((s, a) => s + a.precoBaseCentavos + a.custoExtraCentavos, 0);
  const descontos = concluidos.reduce((s, a) => s + a.descontoCentavos, 0);
  const liquido = concluidos.reduce((s, a) => s + a.valorFinalCentavos, 0);
  const porForma: Record<string, number> = {};
  concluidos.forEach(a => (porForma[labelPagamento(a.formaPagamento)] = (porForma[labelPagamento(a.formaPagamento)] ?? 0) + a.valorFinalCentavos));
  const lanc = await db.select().from(financeiroLancamentos).where(eq(financeiroLancamentos.data, dia));
  const vendasCursos = lanc.filter(l => l.tipo === "entrada" && l.origem === "curso").reduce((s, l) => s + l.valorLiquidoCentavos, 0);
  const saidas = lanc.filter(l => l.tipo === "saida" && l.status === "pago").reduce((s, l) => s + l.valorLiquidoCentavos, 0);
  return { dia, concluidos: concluidos.length, faltas, cancelados, bruto, descontos, liquido, porForma, vendasCursos, saidas, saldo: liquido + vendasCursos - saidas };
}

export async function enviarRelatorioDiario(cfg: StudioConfig, dia: string, now: Date) {
  const r = await relatorioDiario(dia);
  const linhas = [
    `Resumo de ${brDate(dia)} — ${cfg.marca.nome}`,
    `Atendimentos concluídos: ${r.concluidos}`,
    `Faltas: ${r.faltas} · Cancelamentos: ${r.cancelados}`,
    `Faturamento bruto: ${money(r.bruto)}`,
    `Descontos: ${money(r.descontos)}`,
    `Faturamento líquido: ${money(r.liquido)}`,
    ...Object.entries(r.porForma).map(([k, v]) => `  ${k}: ${money(v)}`),
    `Vendas de cursos: ${money(r.vendasCursos)}`,
    `Saídas/despesas: ${money(r.saidas)}`,
    `Saldo líquido do dia: ${money(r.saldo)}`,
  ];
  const conteudo = linhas.join("\n");
  if (cfg.fechamento.relatorioWhatsapp) {
    await enviarWhatsapp(cfg, { destinatario: cfg.marca.whatsapp, destinoTipo: "administradora", tipo: "relatorio_diario", conteudo });
  }
  try {
    await notifyOwner({ title: `Fechamento ${brDate(dia)} — ${cfg.marca.nome}`, content: conteudo });
  } catch {
    /* notificação opcional */
  }
  return true;
}

export async function contarFila() {
  const db = await requireDb();
  const r = await db
    .select({ n: sql<number>`count(*)` })
    .from(automacaoDisparos)
    .where(eq(automacaoDisparos.status, "agendado"));
  return Number(r[0]?.n ?? 0);
}
