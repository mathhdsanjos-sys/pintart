import { describe, expect, it } from "vitest";
import { DEFAULT_CONFIG, type StudioConfig } from "../config/studioConfig";
import { creditoDoAtendimento, descontoPossivel, labelFidelidade, saldoAtual } from "./fidelidade";
import { avaliarRestricao } from "./ocorrencias";
import { checkServiceForDate, computeAppointmentValue, effectiveDuration, nextMaintenanceAfter, reajustePrice, upcomingReajusteFor } from "./pricing";
import { capacityMinutes, computeDaySlots, progressiveRelease, toBusyByDate, windowEnd, workWindows } from "./slots";

const clone = (): StudioConfig => JSON.parse(JSON.stringify(DEFAULT_CONFIG));
const cfg = (patch: (c: StudioConfig) => void = () => {}) => {
  const c = clone();
  patch(c);
  return c;
};
// Quinta-feira 05/03/2026, 08:00 em Brasília.
const NOW = new Date("2026-03-05T11:00:00Z");
const QUI = "2026-03-05";
const SEX = "2026-03-06";

describe("slots", () => {
  it("calcula janelas úteis sem o almoço", () => {
    const c = clone();
    expect(workWindows(c.funcionamento)).toEqual([
      { inicio: 540, fim: 720 },
      { inicio: 780, fim: 1140 },
    ]);
    expect(capacityMinutes(c)).toBe(540);
  });

  it("fecha dias fora do funcionamento", () => {
    const c = clone();
    const r = computeDaySlots({ cfg: c, busyByDate: {}, now: NOW }, "2026-03-03", 60); // terça
    expect(r.aberto).toBe(false);
    expect(r.slots).toHaveLength(0);
  });

  it("respeita bloqueios e dias extras", () => {
    const c = cfg(x => {
      x.agenda.bloqueios = { [QUI]: "bloqueado", "2026-03-03": "extra" };
    });
    expect(computeDaySlots({ cfg: c, busyByDate: {}, now: NOW }, QUI, 60).aberto).toBe(false);
    expect(computeDaySlots({ cfg: c, busyByDate: {}, now: NOW }, "2026-03-03", 60).aberto).toBe(true);
    expect(computeDaySlots({ cfg: c, busyByDate: {}, now: NOW }, "2026-03-02", 60).aberto).toBe(true); // segunda normal
  });

  it("remove horários ocupados e marca os que colam em atendimentos", () => {
    const c = clone();
    c.agenda.bloqueios = { [SEX]: "extra" };
    const busy = toBusyByDate([{ data: SEX, horaInicio: "11:00", duracaoMin: 60, status: "confirmado" }, { data: SEX, horaInicio: "13:00", duracaoMin: 60, status: "confirmado" }]);
    const r = computeDaySlots({ cfg: c, busyByDate: busy, now: NOW }, SEX, 60);
    expect(r.slots.find(s => s.hora === "11:00")).toBeUndefined();
    expect(r.slots.find(s => s.hora === "10:00")?.recomendado).toBe(true); // termina onde o atendimento começa
    expect(r.slots.find(s => s.hora === "13:00")).toBeUndefined();
    expect(r.slots.find(s => s.hora === "14:00")?.recomendado).toBe(true); // começa onde o atendimento termina
    expect(r.slots.find(s => s.hora === "15:00")?.recomendado).toBe(false);
    expect(r.slots.some(s => s.hora === "11:30")).toBe(false); // atravessa o almoço
  });

  it("ignora agendamentos cancelados", () => {
    const busy = toBusyByDate([{ data: SEX, horaInicio: "13:00", duracaoMin: 60, status: "cancelado" }]);
    expect(busy[SEX]).toBeUndefined();
  });

  it("aplica antecedência mínima no dia de hoje", () => {
    const c = cfg(x => (x.agenda.antecedenciaMinimaHoras = 3));
    const r = computeDaySlots({ cfg: c, busyByDate: {}, now: NOW }, QUI, 60);
    // 08:00 + 3h = 11:00; primeiro slot válido às 11:00
    expect(r.slots[0].hora).toBe("11:00");
  });

  it("calcula o fim da janela de agendamento", () => {
    expect(windowEnd(clone(), NOW)).toBe("2026-06-05");
  });

  it("liberação progressiva só abre a próxima semana com preenchimento mínimo", () => {
    const c = clone();
    const dates = [QUI, "2026-03-12", "2026-03-19"];
    const vazio = progressiveRelease(c, { cfg: c, busyByDate: {}, now: NOW }, dates);
    expect(vazio[QUI]).toBe(true);
    expect(vazio["2026-03-12"]).toBe(false);

    const busyByDate: Record<string, { inicio: number; fim: number }[]> = {
      [QUI]: [{ inicio: 540, fim: 1140 }],
      "2026-03-09": [{ inicio: 540, fim: 1140 }],
    };
    const cheio = progressiveRelease(c, { cfg: c, busyByDate, now: NOW }, dates);
    expect(cheio["2026-03-12"]).toBe(true);
    expect(cheio["2026-03-19"]).toBe(false);
  });
});

describe("pricing", () => {
  const servico = (p: Partial<Record<string, unknown>>) => ({ id: 1, nome: "Manutenção", ehManutencao: true, isentoReinicio: false, prazoMaximoDias: 30, prazoMaximoSecundarioDias: null, prazoManutencaoDias: 21, servicoSubstitutoId: null, duracaoMin: 90, ...p }) as never;

  it("bloqueia manutenção fora do prazo e sugere substituto", () => {
    const sub = servico({ id: 2, nome: "Alongamento", ehManutencao: true });
    const r = checkServiceForDate({ servico: servico({ servicoSubstitutoId: 2 }), cliente: { ultimaManutencaoEm: "2026-01-01" }, data: "2026-03-05", byId: id => (id === 2 ? sub : undefined) });
    expect(r.ok).toBe(false);
    if (!r.ok) expect(r.substituto?.nome).toBe("Alongamento");
  });

  it("permite manutenção dentro do prazo", () => {
    const r = checkServiceForDate({ servico: servico({}), cliente: { ultimaManutencaoEm: "2026-02-20" }, data: QUI, byId: () => undefined });
    expect(r.ok).toBe(true);
  });

  it("aplica prazo secundário para esmaltação isenta", () => {
    const s = servico({ nome: "Esmaltação", ehManutencao: false, isentoReinicio: true, prazoMaximoSecundarioDias: 7 });
    expect(checkServiceForDate({ servico: s, cliente: { ultimaManutencaoEm: "2026-02-20" }, data: QUI, byId: () => undefined }).ok).toBe(false);
    expect(checkServiceForDate({ servico: s, cliente: { ultimaManutencaoEm: "2026-03-01" }, data: QUI, byId: () => undefined }).ok).toBe(true);
  });

  it("primeira cliente sem histórico nunca é bloqueada", () => {
    const r = checkServiceForDate({ servico: servico({}), cliente: { ultimaManutencaoEm: null }, data: QUI, byId: () => undefined });
    expect(r.ok).toBe(true);
  });

  it("duração personalizada da cliente tem prioridade", () => {
    expect(effectiveDuration({ id: 7, duracaoMin: 90 }, { duracaoPersonalizada: { "7": 120 } })).toBe(120);
    expect(effectiveDuration({ id: 7, duracaoMin: 90 }, null)).toBe(90);
  });

  it("manutenção reinicia a contagem e esmaltação não", () => {
    const r = nextMaintenanceAfter({ servico: servico({}), dataAtendimento: QUI, ultimaManutencaoEm: "2026-02-01", proximaAtual: "2026-02-22" });
    expect(r).toEqual({ ultimaManutencaoEm: QUI, proximaManutencaoEm: "2026-03-26" });
    const e = nextMaintenanceAfter({ servico: servico({ ehManutencao: false, isentoReinicio: true }), dataAtendimento: QUI, ultimaManutencaoEm: "2026-02-01", proximaAtual: "2026-02-22" });
    expect(e).toEqual({ ultimaManutencaoEm: "2026-02-01", proximaManutencaoEm: "2026-02-22" });
  });

  it("reajuste futuro vale só a partir da vigência", () => {
    const reaj = [{ id: 1, nome: "2026", vigenciaEm: new Date("2026-04-01T03:00:00Z"), tabela: { "1": 13000 } }];
    expect(upcomingReajusteFor(reaj, QUI, NOW)).toBeNull();
    const r = upcomingReajusteFor(reaj, "2026-04-10", NOW);
    expect(r?.id).toBe(1);
    expect(reajustePrice(r, 1, 12000)).toBe(13000);
    expect(reajustePrice(r, 9, 12000)).toBe(12000);
  });

  it("valor do agendamento soma reparo extra", () => {
    expect(computeAppointmentValue(15000, 4500)).toBe(19500);
    expect(computeAppointmentValue(0, -100)).toBe(0);
  });
});

describe("ocorrências", () => {
  const base = () => ({ ...DEFAULT_CONFIG.faltas, limite: 2, acao: "sinal" as const, periodoDias: 90, limiteAtrasos: 3, avisoPreventivo: true });
  const ocor = (tipo: string, diasAtras: number, perdoada = false) => ({ tipo, ocorridoEm: new Date(Date.UTC(2026, 2, 5) - diasAtras * 86_400_000 + 12 * 3_600_000), perdoada });

  it("exige sinal após o limite de faltas", () => {
    const r = avaliarRestricao(base(), [ocor("no_show", 10), ocor("cancelamento_tardio", 20)], false, NOW);
    expect(r.exigeSinal).toBe(true);
    expect(r.bloqueadoOnline).toBe(false);
  });

  it("bloqueia quando a regra é bloqueio", () => {
    const r = avaliarRestricao({ ...base(), acao: "bloqueio" }, [ocor("no_show", 1), ocor("no_show", 2)], false, NOW);
    expect(r.bloqueadoOnline).toBe(true);
  });

  it("ignora perdoadas e ocorrências fora do período", () => {
    const r = avaliarRestricao(base(), [ocor("no_show", 5, true), ocor("no_show", 200)], false, NOW);
    expect(r.exigeSinal).toBe(false);
  });

  it("avisa preventivamente antes de chegar ao limite", () => {
    const r = avaliarRestricao(base(), [ocor("no_show", 3)], false, NOW);
    expect(r.total).toBe(1);
    expect(r.avisoPreventivo).toBe(true);
    expect(r.exigeSinal).toBe(false);
  });

  it("respeita bloqueio manual", () => {
    expect(avaliarRestricao(base(), [], true, NOW).bloqueadoOnline).toBe(true);
  });
});

describe("fidelidade", () => {
  const cfgCash = () => ({ ...DEFAULT_CONFIG.fidelidade, modelo: "cashback" as const, cashbackPercentual: 5, descontoMaximoPct: 30, saldoMinimoResgate: 2000, ativo: true });

  it("credita cashback percentual do valor pago", () => {
    expect(creditoDoAtendimento(cfgCash(), 15000)).toBe(750);
  });

  it("credita pontos por real no modelo pontos", () => {
    expect(creditoDoAtendimento({ ...cfgCash(), modelo: "pontos", pontosPorReal: 2 }, 15000)).toBe(300);
  });

  it("não credita com programa desativado", () => {
    expect(creditoDoAtendimento({ ...cfgCash(), ativo: false }, 15000)).toBe(0);
  });

  it("limita desconto pelo teto do atendimento e pelo resgate mínimo", () => {
    expect(descontoPossivel(cfgCash(), 5000, 15000, false)).toBe(4500);
    expect(descontoPossivel(cfgCash(), 1000, 15000, false)).toBe(0);
    expect(descontoPossivel(cfgCash(), 5000, 15000, true)).toBe(0);
  });

  it("saldo ignora créditos vencidos e desconta resgates", () => {
    const movs = [
      { tipo: "credito" as const, valor: 750, expiraEm: "2026-06-01", criadoEm: NOW },
      { tipo: "credito" as const, valor: 500, expiraEm: "2026-01-01", criadoEm: NOW },
      { tipo: "resgate" as const, valor: 300, expiraEm: null, criadoEm: NOW },
    ];
    expect(saldoAtual(movs, NOW)).toBe(450);
  });

  it("formata rótulos", () => {
    expect(labelFidelidade(cfgCash(), 1250)).toBe("R$ 12,50");
    expect(labelFidelidade({ ...cfgCash(), modelo: "pontos" }, 120)).toBe("120 pts");
  });
});
