import crypto from "node:crypto";
import { and, between, desc, eq, gte, inArray, lte } from "drizzle-orm";
import {
  agendamentos,
  reajusteAceites,
  auditoria,
  clientes,
  fidelidadeMovimentos,
  financeiroLancamentos,
  listaEspera,
  ocorrencias,
  precosReajustes,
  reparos,
  servicos,
  timelineEventos,
  type Agendamento,
  type Cliente,
} from "../../drizzle/schema";
import { requireDb } from "../db";
import { getConfig, type StudioConfig } from "../config/studioConfig";
import { cfgFor } from "../lib/portal";
import type { Request } from "express";
import { addDays, brDate, diffDays, hhmmToMin, minToHhmm, spInstant, todaySP } from "../lib/time";
import { computeDaySlots, progressiveRelease, toBusyByDate, windowEnd, type Slot } from "../domain/slots";
import { checkServiceForDate, effectiveDuration, nextMaintenanceAfter, upcomingReajusteFor } from "../domain/pricing";
import { avaliarRestricao } from "../domain/ocorrencias";
import { creditoDoAtendimento, descontoPossivel, saldoAtual } from "../domain/fidelidade";
import { agendarAutomacoesDoAgendamento, agendarReguaManutencao, cancelarDisparosDoAgendamento, enfileirar, processarFila } from "./automacoes";
import { buildTemplate, enviarWhatsapp, links, money } from "./whatsapp";

export const uid = (n = 24) => crypto.randomBytes(n).toString("base64url");

export type Db = Awaited<ReturnType<typeof requireDb>>;

export async function getServico(id: number) {
  const db = await requireDb();
  return (await db.select().from(servicos).where(eq(servicos.id, id)).limit(1))[0] ?? null;
}

export async function getCliente(id: number) {
  const db = await requireDb();
  return (await db.select().from(clientes).where(eq(clientes.id, id)).limit(1))[0] ?? null;
}

export async function addTimeline(
  clienteId: number,
  tipo: (typeof timelineEventos.$inferInsert)["tipo"],
  titulo: string,
  extra: Partial<typeof timelineEventos.$inferInsert> = {},
) {
  const db = await requireDb();
  await db.insert(timelineEventos).values({ clienteId, tipo, titulo, ...extra });
}

export async function logAudit(entidade: string, entidadeId: number | null, acao: string, detalhe: unknown, responsavel: string | null) {
  const db = await requireDb();
  await db.insert(auditoria).values({ entidade, entidadeId, acao, detalhe, responsavel });
}

async function activeAppointmentsBetween(from: string, to: string) {
  const db = await requireDb();
  return db
    .select({ id: agendamentos.id, data: agendamentos.data, horaInicio: agendamentos.horaInicio, duracaoMin: agendamentos.duracaoMin, status: agendamentos.status })
    .from(agendamentos)
    .where(and(between(agendamentos.data, from, to), inArray(agendamentos.status, ["pendente", "confirmado", "concluido"])));
}

export type DiaDisponivel = {
  data: string;
  aberto: boolean;
  motivo: string | null;
  liberado: boolean;
  ocupacao: number;
  slots: Slot[];
};

export async function disponibilidade(args: { servicoId: number; from: string; to: string; clienteId?: number | null; now?: Date }) {
  const cfg = await getConfig();
  const now = args.now ?? new Date();
  const servico = await getServico(args.servicoId);
  if (!servico) throw new Error("Serviço não encontrado");
  const cliente = args.clienteId ? await getCliente(args.clienteId) : null;
  const dur = effectiveDuration(servico, cliente);
  const hoje = todaySP(now);
  const from = args.from > hoje ? args.from : hoje;
  const fimJanela = windowEnd(cfg, now);
  const to = args.to < fimJanela ? args.to : fimJanela;
  const busy = toBusyByDate(await activeAppointmentsBetween(from, to));
  const datas: string[] = [];
  for (let d = from; d <= to; d = addDays(d, 1)) datas.push(d);
  const liberacao = progressiveRelease(cfg, { cfg, busyByDate: busy, now }, datas);
  const dias: DiaDisponivel[] = datas.map(d => {
    const day = computeDaySlots({ cfg, busyByDate: busy, now }, d, dur);
    const liberado = liberacao[d] ?? true;
    return { ...day, liberado, slots: liberado ? day.slots : day.slots.filter(s => s.recomendado) };
  });
  return {
    duracaoMin: dur,
    janelaFim: fimJanela,
    dias,
    reajustes: (await dbPrecosProgramados()).map(r => ({ id: r.id, nome: r.nome, vigenciaEm: r.vigenciaEm.toISOString(), tabela: r.tabela })),
  };
}

async function dbPrecosProgramados() {
  const db = await requireDb();
  return db.select().from(precosReajustes).where(eq(precosReajustes.status, "programado"));
}

export type CriarAgendamentoInput = {
  clienteId: number;
  servicoId: number;
  data: string;
  hora: string;
  origem?: Agendamento["origem"];
  inspiracaoId?: number | null;
  referenciaUrl?: string | null;
  usarFidelidade?: boolean;
  aceiteReajusteId?: number | null;
  aceiteAvisoReajuste?: boolean;
  observacoes?: string | null;
  now?: Date;
  req?: Request;
};

export async function criarAgendamento(input: CriarAgendamentoInput) {
  const db = await requireDb();
  const cfg = await cfgFor(input.req);
  const now = input.now ?? new Date();
  const cliente = await getCliente(input.clienteId);
  const servico = await getServico(input.servicoId);
  if (!cliente || !servico) throw new Error("Cliente ou serviço inválido");

  const servicosAll = await db.select().from(servicos);
  const check = checkServiceForDate({ servico, cliente, data: input.data, byId: id => servicosAll.find(s => s.id === id) });
  if (!check.ok) {
    return {
      ok: false as const,
      tipo: "prazo" as const,
      motivo: check.motivo,
      substituto: check.substituto ? { id: check.substituto.id, nome: check.substituto.nome, precoCentavos: check.substituto.precoCentavos } : null,
    };
  }

  const ocs = await db.select().from(ocorrencias).where(eq(ocorrencias.clienteId, cliente.id));
  const restricao = avaliarRestricao(cfg.faltas, ocs, cliente.bloqueioManual, now);
  if (restricao.bloqueadoOnline && input.origem !== "manual") {
    return { ok: false as const, tipo: "bloqueio" as const, motivo: restricao.motivo ?? "Agendamento online indisponível.", whatsapp: cfg.marca.whatsapp };
  }

  const dur = effectiveDuration(servico, cliente);
  const disp = await disponibilidade({ servicoId: servico.id, from: input.data, to: input.data, clienteId: cliente.id, now });
  const slot = disp.dias[0]?.slots.find(s => s.hora === input.hora);
  if (!slot) return { ok: false as const, tipo: "ocupado" as const, motivo: "Este horário acabou de ser ocupado. Escolha outro." };

  // Reajuste programado que afeta este atendimento exige ciência.
  const reaj = upcomingReajusteFor(await dbPrecosProgramados(), input.data, now);
  if (reaj && !input.aceiteAvisoReajuste) {
    const novo = reaj.tabela[String(servico.id)];
    return {
      ok: false as const,
      tipo: "reajuste" as const,
      motivo: `A partir de ${brDate(reaj.vigenciaEm.toISOString().slice(0, 10))} passa a valer a nova tabela de preços${novo ? ` (${servico.nome}: ${money(novo)})` : ""}. Confirme sua ciência para seguir.`,
      reajusteId: reaj.id,
      precoNovoCentavos: novo ?? null,
    };
  }

  const precoBase = reaj?.tabela[String(servico.id)] ?? servico.precoCentavos;
  let desconto = 0;
  if (input.usarFidelidade) {
    const movs = await db.select().from(fidelidadeMovimentos).where(eq(fidelidadeMovimentos.clienteId, cliente.id));
    desconto = descontoPossivel(cfg.fidelidade, saldoAtual(movs, now), precoBase, false);
  }
  const valorFinal = Math.max(0, precoBase - desconto);
  const exigeSinal = restricao.exigeSinal || cfg.faltas.acao === "sinal" && restricao.total >= cfg.faltas.limite;
  const sinal = exigeSinal ? Math.round((precoBase * cfg.faltas.sinalPercentual) / 100) : 0;
  const token = uid();

  const [res] = await db.insert(agendamentos).values({
    clienteId: cliente.id,
    servicoId: servico.id,
    data: input.data,
    horaInicio: input.hora,
    duracaoMin: dur,
    precoBaseCentavos: precoBase,
    descontoCentavos: desconto,
    custoExtraCentavos: 0,
    valorFinalCentavos: valorFinal,
    status: "pendente",
    origem: input.origem ?? "online",
    inspiracaoId: input.inspiracaoId ?? null,
    referenciaUrl: input.referenciaUrl ?? null,
    sinalStatus: exigeSinal ? "pendente" : "nao_exigido",
    sinalCentavos: sinal,
    sinalExpiraEm: exigeSinal ? new Date(spInstant(input.data, input.hora).getTime()) : null,
    observacoes: input.observacoes ?? null,
    aceiteReajusteId: reaj ? reaj.id : null,
    profissional: cfg.funcionamento.profissional,
    token,
  });
  const agendamentoId = Number(res.insertId);

  if (reaj) await db.insert(reajusteAceites).values({ reajusteId: reaj.id, clienteId: cliente.id }).catch(() => undefined);
  if (desconto > 0) {
    await db.insert(fidelidadeMovimentos).values({ clienteId: cliente.id, agendamentoId, tipo: "resgate", valor: desconto, motivo: `Resgate no agendamento #${agendamentoId}` });
  }

  await agendarAutomacoesDoAgendamento(cfg, { id: agendamentoId, clienteId: cliente.id, data: input.data, horaInicio: input.hora });

  if (exigeSinal) {
    await enviarWhatsapp(cfg, {
      clienteId: cliente.id,
      destinatario: cliente.whatsapp,
      tipo: "sinal",
      conteudo: buildTemplate(cfg, "sinal", cliente, {
        data: brDate(input.data),
        hora: input.hora,
        valor: money(sinal),
        expira: brDate(input.data),
        chave_pix: cfg.marca.chavePix,
      }),
    });
  } else {
    await enviarWhatsapp(cfg, {
      clienteId: cliente.id,
      destinatario: cliente.whatsapp,
      tipo: "link_inspiracoes",
      conteudo: buildTemplate(cfg, "linkInspiracoes", cliente, { procedimento: servico.nome, data: brDate(input.data), hora: input.hora }),
    });
  }

  await addTimeline(cliente.id, "lista_espera" === (input.origem ?? "online") ? "lista_espera" : "atendimento", `Novo agendamento: ${servico.nome}`, {
    agendamentoId,
    descricao: `${brDate(input.data)} às ${input.hora} · ${money(valorFinal)}${exigeSinal ? ` · sinal pendente ${money(sinal)}` : ""}`,
    profissional: cfg.funcionamento.profissional,
  });
  return {
    ok: true as const,
    id: agendamentoId,
    token,
    valorFinalCentavos: valorFinal,
    descontoCentavos: desconto,
    sinalCentavos: sinal,
    exigeSinal,
    reajusteAviso: reaj ? `Nova tabela a partir de ${brDate(reaj.vigenciaEm.toISOString().slice(0, 10))}` : null,
  };
}

export async function concluirAgendamento(id: number, input: { formaPagamento: Agendamento["formaPagamento"]; corProduto?: string | null; observacoes?: string | null; profissional?: string | null; responsavel?: string | null }) {
  const db = await requireDb();
  const cfg = await getConfig();
  const a = (await db.select().from(agendamentos).where(eq(agendamentos.id, id)).limit(1))[0];
  if (!a) throw new Error("Agendamento não encontrado");
  if (a.status === "concluido") return { jaConcluido: true as const };
  const cliente = await getCliente(a.clienteId);
  const servico = await getServico(a.servicoId);
  if (!cliente || !servico) throw new Error("Cliente ou serviço inválido");
  const now = new Date();
  const hoje = todaySP(now);

  await db
    .update(agendamentos)
    .set({ status: "concluido", concluidoEm: now, formaPagamento: input.formaPagamento, corProduto: input.corProduto ?? a.corProduto, observacoes: input.observacoes ?? a.observacoes, sinalStatus: a.sinalStatus === "pendente" ? "pago" : a.sinalStatus, profissional: input.profissional || a.profissional })
    .where(eq(agendamentos.id, id));

  // Financeiro (entrada automática).
  await db.insert(financeiroLancamentos).values({
    tipo: "entrada",
    origem: "servico",
    descricao: `${servico.nome} — ${cliente.nome}`,
    categoria: "Serviço",
    clienteId: cliente.id,
    agendamentoId: a.id,
    valorBrutoCentavos: a.precoBaseCentavos + a.custoExtraCentavos,
    descontoCentavos: a.descontoCentavos,
    valorLiquidoCentavos: a.valorFinalCentavos,
    formaPagamento: input.formaPagamento,
    status: "pago",
    data: a.data,
  });

  // Fidelidade.
  const dentroDoPrazo = !cliente.proximaManutencaoEm || a.data <= cliente.proximaManutencaoEm;
  const credito = creditoDoAtendimento(cfg.fidelidade, a.valorFinalCentavos);
  const expiraEm = cfg.fidelidade.validadeDias ? addDays(hoje, cfg.fidelidade.validadeDias) : null;
  if (credito > 0) {
    await db.insert(fidelidadeMovimentos).values({ clienteId: cliente.id, agendamentoId: a.id, tipo: "credito", valor: credito, motivo: `Crédito do atendimento #${a.id}`, expiraEm });
  }
  if (cfg.fidelidade.ativo && servico.ehManutencao && dentroDoPrazo && cfg.fidelidade.bonusManutencaoPontos > 0) {
    await db.insert(fidelidadeMovimentos).values({ clienteId: cliente.id, agendamentoId: a.id, tipo: "bonus_manutencao", valor: cfg.fidelidade.bonusManutencaoPontos, motivo: "Manutenção no prazo", expiraEm });
  }

  // Prazo de manutenção.
  const prox = nextMaintenanceAfter({ servico, dataAtendimento: a.data, ultimaManutencaoEm: cliente.ultimaManutencaoEm, proximaAtual: cliente.proximaManutencaoEm });
  await db
    .update(clientes)
    .set({ ultimaManutencaoEm: prox.ultimaManutencaoEm, proximaManutencaoEm: prox.proximaManutencaoEm, ultimoAtendimentoEm: now, totalAtendimentos: cliente.totalAtendimentos + 1 })
    .where(eq(clientes.id, cliente.id));
  if (prox.proximaManutencaoEm !== cliente.proximaManutencaoEm) await agendarReguaManutencao(cfg, cliente.id, prox.proximaManutencaoEm);

  await cancelarDisparosDoAgendamento(a.id, "Atendimento concluído", ["lembrete_24h", "lembrete_2h"]);
  await addTimeline(cliente.id, "atendimento", servico.nome, {
    agendamentoId: a.id,
    descricao: `${brDate(a.data)} às ${a.horaInicio} · ${money(a.valorFinalCentavos)} · ${input.formaPagamento}`,
    corProduto: input.corProduto ?? null,
    profissional: input.profissional || a.profissional,
    interno: true,
  });
  if (credito > 0) {
    await addTimeline(cliente.id, "fidelidade", `+${cfg.fidelidade.modelo === "cashback" ? money(credito) : `${credito} pts`} de ${cfg.fidelidade.modelo}`, {
      agendamentoId: a.id,
      descricao: dentroDoPrazo && servico.ehManutencao ? "Inclui bônus por manutenção no prazo." : null,
    });
  }
  return { jaConcluido: false as const, credito };
}

export async function registrarOcorrencia(args: {
  agendamentoId?: number | null;
  clienteId: number;
  tipo: "no_show" | "cancelamento_tardio" | "atraso" | "falta_justificada";
  observacao?: string | null;
  responsavel?: string | null;
}) {
  const db = await requireDb();
  const cfg = await getConfig();
  const cliente = await getCliente(args.clienteId);
  if (!cliente) throw new Error("Cliente não encontrado");
  const multa = args.tipo === "no_show" ? cfg.faltas.multaCentavos : 0;
  await db.insert(ocorrencias).values({
    clienteId: args.clienteId,
    agendamentoId: args.agendamentoId ?? null,
    tipo: args.tipo,
    observacao: args.observacao ?? null,
    multaCentavos: multa,
    statusMulta: multa > 0 ? "pendente" : "nao_aplicavel",
    responsavel: args.responsavel ?? null,
  });
  const label = { no_show: "Falta sem aviso (no show)", cancelamento_tardio: "Cancelamento fora do prazo", atraso: "Atraso", falta_justificada: "Falta justificada" }[args.tipo];
  await addTimeline(cliente.id, "falta", label, { agendamentoId: args.agendamentoId ?? null, descricao: args.observacao ?? null, interno: true });
  const ocs = await db.select().from(ocorrencias).where(eq(ocorrencias.clienteId, cliente.id));
  const r = avaliarRestricao(cfg.faltas, ocs, cliente.bloqueioManual);
  if (r.avisoPreventivo) {
    await enfileirar({ tipo: "aviso_faltas", refTipo: "aviso", refId: args.agendamentoId ?? Date.now() % 2_000_000_000, clienteId: cliente.id, quando: new Date() });
    await addTimeline(cliente.id, "alerta", "Aviso preventivo de faltas", { descricao: "Penúltimo limite atingido: a próxima ocorrência aciona a restrição configurada.", interno: true });
  }
  return r;
}

export async function marcarFalta(id: number, obs: string | null, justificada: boolean, responsavel: string | null) {
  const db = await requireDb();
  const a = (await db.select().from(agendamentos).where(eq(agendamentos.id, id)).limit(1))[0];
  if (!a) throw new Error("Agendamento não encontrado");
  await db.update(agendamentos).set({ status: "faltou", observacoes: obs ?? a.observacoes }).where(eq(agendamentos.id, id));
  await cancelarDisparosDoAgendamento(id, "Cliente faltou", ["lembrete_24h", "lembrete_2h", "pos_venda", "retencao"]);
  return registrarOcorrencia({ agendamentoId: id, clienteId: a.clienteId, tipo: justificada ? "falta_justificada" : "no_show", observacao: obs, responsavel });
}

/** Cancela e devolve desconto de fidelidade; dispara lista de espera. */
export async function cancelarAgendamento(id: number, opts: { motivo?: string | null; por: "cliente" | "admin"; responsavel?: string | null; registrarOcorrencia?: boolean }) {
  const db = await requireDb();
  const a = (await db.select().from(agendamentos).where(eq(agendamentos.id, id)).limit(1))[0];
  if (!a) throw new Error("Agendamento não encontrado");
  if (["cancelado", "concluido", "faltou"].includes(a.status)) return { jaFinalizado: true as const };
  const status = opts.por === "cliente" ? "cancelado" : "cancelado";
  await db.update(agendamentos).set({ status, cancelamentoMotivo: opts.motivo ?? null }).where(eq(agendamentos.id, id));
  await cancelarDisparosDoAgendamento(id, `Cancelado (${opts.por})`, ["lembrete_24h", "lembrete_2h", "pos_venda", "retencao"]);
  if (a.descontoCentavos > 0) {
    await db.insert(fidelidadeMovimentos).values({ clienteId: a.clienteId, agendamentoId: id, tipo: "ajuste", valor: a.descontoCentavos, motivo: "Devolução do resgate (agendamento cancelado)" });
  }
  const cliente = await getCliente(a.clienteId);
  const servico = await getServico(a.servicoId);
  let ocorrencia = false;
  if (opts.por === "cliente" && cliente) {
    const horas = (spInstant(a.data, a.horaInicio).getTime() - Date.now()) / 3600_000;
    if (horas < 24) {
      await registrarOcorrencia({ agendamentoId: id, clienteId: cliente.id, tipo: "cancelamento_tardio", observacao: opts.motivo ?? "Cancelado com menos de 24h" });
      ocorrencia = true;
    }
  }
  if (cliente && servico) {
    await addTimeline(cliente.id, "cancelamento", `Cancelou ${servico.nome}`, {
      agendamentoId: id,
      descricao: `${brDate(a.data)} às ${a.horaInicio}${opts.motivo ? ` · ${opts.motivo}` : ""}`,
      interno: true,
    });
  }
  await notificarListaEspera(a.data, a.servicoId, a.horaInicio);
  return { jaFinalizado: false as const, ocorrencia };
}

/** Notifica as próximas da lista de espera sobre uma vaga liberada. */
export async function notificarListaEspera(data: string, servicoId: number, hora: string) {
  const cfg = await getConfig();
  if (!cfg.listaEspera.ativo) return 0;
  const db = await requireDb();
  const dia = computeDaySlots({ cfg, busyByDate: toBusyByDate(await activeAppointmentsBetween(data, data)) }, data, 30);
  if (!dia.aberto || !dia.slots.some(s => s.hora === hora)) return 0; // vaga já preenchida
  const fila = await db
    .select()
    .from(listaEspera)
    .where(and(eq(listaEspera.dataDesejada, data), inArray(listaEspera.status, ["aguardando", "notificada"])))
    .orderBy(listaEspera.criadoEm)
    .limit(cfg.listaEspera.limitePorDia);
  const min = hhmmToMin(hora);
  let n = 0;
  for (const item of fila) {
    if (item.servicoId !== servicoId) continue;
    if (item.periodo === "manha" && min >= 12 * 60) continue;
    if (item.periodo === "tarde" && min < 12 * 60) continue;
    const cliente = await getCliente(item.clienteId);
    if (!cliente) continue;
    const servico = await getServico(servicoId);
    if (!servico) continue;
    // A oferta só é enviada à primeira cliente cuja duração personalizada
    // realmente cabe no horário liberado.
    const duracao = effectiveDuration(servico, cliente);
    const cabe = computeDaySlots({ cfg, busyByDate: toBusyByDate(await activeAppointmentsBetween(data, data)) }, data, duracao).slots.some(s => s.hora === hora);
    if (!cabe) continue;
    if (item.status === "notificada" && item.expiraEm && item.expiraEm > new Date()) return n;
    if (item.status === "notificada" && item.expiraEm && item.expiraEm <= new Date()) {
      await db.update(listaEspera).set({ status: "expirada" }).where(eq(listaEspera.id, item.id));
    }
    const expira = new Date(Date.now() + cfg.listaEspera.expiracaoMin * 60_000);
    await db.update(listaEspera).set({ status: "notificada", vagaHora: hora, notificadaEm: new Date(), expiraEm: expira }).where(eq(listaEspera.id, item.id));
    await enviarWhatsapp(cfg, {
      clienteId: cliente.id,
      destinatario: cliente.whatsapp,
      tipo: "lista_espera",
      conteudo: buildTemplate(cfg, "listaEspera", cliente, {
        data: brDate(data),
        hora,
        expira: `${String(expira.getHours()).padStart(2, "0")}h${String(expira.getMinutes()).padStart(2, "0")}`,
        link_confirmacao: links(cfg).confirmacao(item.token),
        procedimento: servico.nome,
      }),
    });
    await addTimeline(cliente.id, "lista_espera", `Vaga liberada: ${brDate(data)} às ${hora}`, { descricao: "Notificação enviada (lista de espera).", interno: true });
    n++;
    return n;
  }
  return n;
}

export async function entrarListaEspera(args: {
  clienteId: number;
  dataDesejada: string;
  servicoId: number;
  periodo: "manha" | "tarde" | "qualquer";
}) {
  const db = await requireDb();
  const hoje = todaySP();
  if (args.dataDesejada < hoje) throw new Error("Data já passou.");
  const existente = await db
    .select()
    .from(listaEspera)
    .where(and(eq(listaEspera.clienteId, args.clienteId), eq(listaEspera.dataDesejada, args.dataDesejada), inArray(listaEspera.status, ["aguardando", "notificada"])))
    .limit(1);
  if (existente[0]) return { id: existente[0].id, jaInscrita: true };
  const garantia = await db
    .select({ id: agendamentos.id })
    .from(agendamentos)
    .where(and(eq(agendamentos.clienteId, args.clienteId), inArray(agendamentos.status, ["pendente", "confirmado"]), gte(agendamentos.data, hoje)))
    .limit(1);
  const [res] = await db.insert(listaEspera).values({ ...args, agendamentoGarantiaId: garantia[0]?.id ?? null, token: uid() });
  await addTimeline(args.clienteId, "lista_espera", `Entrou na lista de espera (${brDate(args.dataDesejada)})`, {
    descricao: garantia[0] ? "Horário de garantia mantido intacto." : null,
    interno: true,
  });
  // Se já houver vaga livre nessa data, notifica imediatamente.
  const cfg = await getConfig();
  const busy = toBusyByDate(await activeAppointmentsBetween(args.dataDesejada, args.dataDesejada));
  const s = await getServico(args.servicoId);
  const cliente = await getCliente(args.clienteId);
  if (s && cliente) {
    const day = computeDaySlots({ cfg, busyByDate: busy }, args.dataDesejada, effectiveDuration(s, cliente));
    const livre = day.slots.find(sl => (args.periodo === "manha" ? hhmmToMin(sl.hora) < 720 : args.periodo === "tarde" ? hhmmToMin(sl.hora) >= 720 : true));
    if (livre) await notificarListaEspera(args.dataDesejada, args.servicoId, livre.hora);
  }
  return { id: Number(res.insertId), jaInscrita: false };
}

export async function vagaPorToken(token: string) {
  const db = await requireDb();
  const item = (await db.select().from(listaEspera).where(eq(listaEspera.token, token)).limit(1))[0];
  if (!item) return null;
  const cliente = await getCliente(item.clienteId);
  const servico = await getServico(item.servicoId);
  return { item, cliente, servico };
}

/** Confirma a vaga da lista de espera (troca inteligente). */
export async function confirmarVaga(token: string) {
  const db = await requireDb();
  const v = await vagaPorToken(token);
  if (!v || !v.item.vagaHora) return { ok: false as const, motivo: "Vaga não encontrada." };
  const { item } = v;
  if (item.status === "confirmada") return { ok: true as const, jaConfirmada: true, agendamentoId: item.agendamentoGarantiaId };
  if (item.status !== "notificada" || !item.expiraEm || item.expiraEm < new Date()) {
    await db.update(listaEspera).set({ status: "expirada" }).where(eq(listaEspera.id, item.id));
    if (item.vagaHora) await notificarListaEspera(item.dataDesejada, item.servicoId, item.vagaHora);
    return { ok: false as const, motivo: "O prazo para confirmar esta vaga expirou." };
  }
  const r = await criarAgendamento({ clienteId: item.clienteId, servicoId: item.servicoId, data: item.dataDesejada, hora: item.vagaHora!, origem: "lista_espera", aceiteAvisoReajuste: false });
  if (!r.ok) {
    if (r.tipo === "reajuste") return { ok: false as const, motivo: r.motivo, precisaCienciaReajuste: true };
    return { ok: false as const, motivo: r.motivo };
  }
  await db.update(listaEspera).set({ status: "confirmada", agendamentoGarantiaId: r.id }).where(eq(listaEspera.id, item.id));
  if (item.agendamentoGarantiaId && item.agendamentoGarantiaId !== r.id) {
    const antigo = (await db.select().from(agendamentos).where(eq(agendamentos.id, item.agendamentoGarantiaId)).limit(1))[0];
    if (antigo && ["pendente", "confirmado"].includes(antigo.status)) {
      await db.update(agendamentos).set({ status: "reagendado", cancelamentoMotivo: "Trocado pela lista de espera" }).where(eq(agendamentos.id, antigo.id));
      await cancelarDisparosDoAgendamento(antigo.id, "Reagendado via lista de espera", ["lembrete_24h", "lembrete_2h"]);
      await addTimeline(item.clienteId, "lista_espera", "Troca inteligente: horário de garantia liberado", {
        agendamentoId: r.id,
        descricao: `${brDate(antigo.data)} às ${antigo.horaInicio} foi liberado e agora entra na lista de espera/divulgação.`,
        interno: true,
      });
      await notificarListaEspera(antigo.data, antigo.servicoId, antigo.horaInicio);
    }
  }
  return { ok: true as const, jaConfirmada: false, agendamentoId: r.id };
}

export async function agendamentoPorToken(token: string) {
  const db = await requireDb();
  const a = (await db.select().from(agendamentos).where(eq(agendamentos.token, token)).limit(1))[0];
  if (!a) return null;
  const cliente = await getCliente(a.clienteId);
  const servico = await getServico(a.servicoId);
  return { a, cliente, servico };
}

export async function requisitarReparo(token: string, args: { quantidadeUnhas: number; dor: boolean; descolamento: boolean; fotoKey?: string | null; observacao?: string | null }) {
  const db = await requireDb();
  const cfg = await getConfig();
  const v = await agendamentoPorToken(token);
  if (!v || !v.cliente) return { ok: false as const, motivo: "Agendamento não encontrado." };
  const { a, cliente, servico } = v;
  if (!["pendente", "confirmado"].includes(a.status)) return { ok: false as const, motivo: "Este agendamento já foi concluído ou cancelado." };
  const qtd = Math.max(1, Math.min(10, Math.round(args.quantidadeUnhas)));
  const minutosExtra = qtd * cfg.reparo.minutosPorUnha;
  const custoExtra = qtd * cfg.reparo.custoPorUnhaCentavos;
  const inicio = hhmmToMin(a.horaInicio);
  const novoFim = inicio + a.duracaoMin + minutosExtra;
  const doDia = toBusyByDate((await activeAppointmentsBetween(a.data, a.data)).filter(x => x.id !== a.id));
  const conflito = (doDia[a.data] ?? []).some(b => b.inicio < novoFim && inicio < b.fim);
  const cabe = !conflito && novoFim <= hhmmToMin(cfg.funcionamento.fechamento) + (cfg.funcionamento.almocoInicio && cfg.funcionamento.almocoFim ? hhmmToMin(cfg.funcionamento.almocoFim) - hhmmToMin(cfg.funcionamento.almocoInicio) : 0);
  const status = cabe ? "encaixado" : "remarcado";
  await db.insert(reparos).values({ agendamentoId: a.id, clienteId: cliente.id, quantidadeUnhas: qtd, dor: args.dor, descolamento: args.descolamento, fotoKey: args.fotoKey ?? null, minutosExtra, custoExtraCentavos: custoExtra, status, observacao: args.observacao ?? null });
  if (cabe) {
    await db
      .update(agendamentos)
      .set({ duracaoMin: a.duracaoMin + minutosExtra, custoExtraCentavos: a.custoExtraCentavos + custoExtra, valorFinalCentavos: Math.max(0, a.precoBaseCentavos + a.custoExtraCentavos + custoExtra - a.descontoCentavos) })
      .where(eq(agendamentos.id, a.id));
  }
  await addTimeline(cliente.id, "reparo", `Reparo solicitado: ${qtd} unha(s)`, {
    agendamentoId: a.id,
    descricao: `${cabe ? `Encaixe de +${minutosExtra} min (+${money(custoExtra)})` : "Não cabe no horário — oferecer reagendamento"}${args.dor ? " · dor" : ""}${args.descolamento ? " · descolamento" : ""}`,
    interno: true,
  });
  return {
    ok: true as const,
    cabe,
    minutosExtra,
    custoExtraCentavos: custoExtra,
    novoFim: minToHhmm(inicio + a.duracaoMin + minutosExtra),
    servico: servico?.nome,
    novaDuracao: a.duracaoMin + minutosExtra,
  };
}

/** Resposta rápida do lembrete (confirmar / reagendar / cancelar). */
export async function responderLembrete(token: string, acao: "confirmar" | "reagendar" | "cancelar", motivo?: string | null) {
  const db = await requireDb();
  const v = await agendamentoPorToken(token);
  if (!v) return { ok: false as const, motivo: "Agendamento não encontrado." };
  const { a } = v;
  if (acao === "confirmar") {
    if (a.status === "pendente") await db.update(agendamentos).set({ status: "confirmado", confirmadoEm: new Date() }).where(eq(agendamentos.id, a.id));
    return { ok: true as const, status: "confirmado" as const };
  }
  if (acao === "cancelar") {
    const r = await cancelarAgendamento(a.id, { por: "cliente", motivo: motivo ?? "Cancelado pelo link de lembrete" });
    return { ok: true as const, status: "cancelado" as const, ocorrencia: !r.jaFinalizado && r.ocorrencia };
  }
  // Reagendar: cancela e orienta a nova reserva (mantém histórico).
  const r = await cancelarAgendamento(a.id, { por: "cliente", motivo: motivo ?? "Solicitou reagendamento" });
  return { ok: true as const, status: "reagendar" as const, ocorrencia: !r.jaFinalizado && r.ocorrencia };
}

export async function saldoCliente(clienteId: number, now = new Date()) {
  const db = await requireDb();
  const movs = await db.select().from(fidelidadeMovimentos).where(eq(fidelidadeMovimentos.clienteId, clienteId)).orderBy(desc(fidelidadeMovimentos.criadoEm));
  return { saldo: saldoAtual(movs, now), movimentos: movs };
}
