import type { StudioConfig } from "../config/studioConfig";
import { addDays, diffDays, hhmmToMin, minToHhmm, minutesNowSP, spInstant, todaySP, weekday } from "../lib/time";

export type Busy = { inicio: number; fim: number };

export type Slot = {
  hora: string;
  fim: string;
  recomendado: boolean;
  motivo: string | null;
};

export type DayAvailability = {
  data: string;
  aberto: boolean;
  motivo: string | null;
  ocupacao: number;
  slots: Slot[];
};

const ACTIVE_STATUSES = ["pendente", "confirmado", "concluido"] as const;

/** Janelas úteis do dia (sem almoço), em minutos. */
export function workWindows(cfg: StudioConfig["funcionamento"]): Busy[] {
  const a = hhmmToMin(cfg.abertura);
  const f = hhmmToMin(cfg.fechamento);
  if (!cfg.almocoInicio || !cfg.almocoFim) return [{ inicio: a, fim: f }];
  const ai = hhmmToMin(cfg.almocoInicio);
  const af = hhmmToMin(cfg.almocoFim);
  return [
    { inicio: a, fim: ai },
    { inicio: af, fim: f },
  ];
}

export function capacityMinutes(cfg: StudioConfig): number {
  return workWindows(cfg.funcionamento).reduce((s, w) => s + (w.fim - w.inicio), 0);
}

function overlaps(a: Busy, b: Busy) {
  return a.inicio < b.fim && b.inicio < a.fim;
}

export type AgendaInput = {
  cfg: StudioConfig;
  /** agendamentos ativos por data ('YYYY-MM-DD') -> intervalos em minutos */
  busyByDate: Record<string, Busy[]>;
  now?: Date;
};

/** Última data liberada pela janela de abertura. */
export function windowEnd(cfg: StudioConfig, now: Date = new Date()): string {
  const start = cfg.agenda.dataInicial && cfg.agenda.dataInicial > todaySP(now) ? cfg.agenda.dataInicial : todaySP(now);
  const d = new Date(`${start}T12:00:00Z`);
  d.setUTCMonth(d.getUTCMonth() + cfg.agenda.janelaMeses);
  return d.toISOString().slice(0, 10);
}

function isWorkday(cfg: StudioConfig, date: string): { aberto: boolean; motivo: string | null } {
  const bl = cfg.agenda.bloqueios?.[date];
  if (bl === "bloqueado") return { aberto: false, motivo: "Dia bloqueado pela profissional" };
  if (bl === "extra") return { aberto: true, motivo: null };
  if (cfg.agenda.dataInicial && date < cfg.agenda.dataInicial) return { aberto: false, motivo: "Agenda ainda não aberta" };
  if (!cfg.funcionamento.dias.includes(weekday(date))) return { aberto: false, motivo: "Sem atendimento neste dia" };
  return { aberto: true, motivo: null };
}

/** Candidatos de início (grade) dentro das janelas úteis. */
function candidateStarts(cfg: StudioConfig, durMin: number): number[] {
  const step = Math.max(5, cfg.funcionamento.intervaloMin);
  const out: number[] = [];
  for (const w of workWindows(cfg.funcionamento)) {
    for (let s = w.inicio; s + durMin <= w.fim; s += step) out.push(s);
  }
  return out;
}

export function computeDaySlots(input: AgendaInput, date: string, durMin: number): DayAvailability {
  const { cfg } = input;
  const now = input.now ?? new Date();
  const state = isWorkday(cfg, date);
  const busy = input.busyByDate[date] ?? [];
  const ocupacao = Math.min(1, busy.reduce((s, b) => s + (b.fim - b.inicio), 0) / Math.max(1, capacityMinutes(cfg)));
  if (!state.aberto) return { data: date, aberto: false, motivo: state.motivo, ocupacao, slots: [] };

  const minStart = date === todaySP(now) ? minutesNowSP(now) + cfg.agenda.antecedenciaMinimaHoras * 60 : 0;
  const slots: Slot[] = [];
  for (const s of candidateStarts(cfg, durMin)) {
    if (s < minStart) continue;
    const cand = { inicio: s, fim: s + durMin };
    if (busy.some(b => overlaps(cand, b))) continue;
    let motivo: string | null = null;
    if (cfg.agenda.otimizacaoAtiva && busy.length > 0) {
      if (busy.some(b => b.fim === s)) motivo = "Fecha bloco antes de um atendimento";
      else if (busy.some(b => b.inicio === cand.fim)) motivo = "Continua um bloco de atendimento";
    }
    slots.push({ hora: minToHhmm(s), fim: minToHhmm(cand.fim), recomendado: !!motivo, motivo });
  }
  return { data: date, aberto: true, motivo: null, ocupacao, slots };
}

/**
 * Liberação progressiva: uma semana futura só é liberada se a semana anterior
 * atingiu o preenchimento mínimo (ou se não houver dias de atendimento antes).
 */
export function progressiveRelease(cfg: StudioConfig, input: AgendaInput, dates: string[]): Record<string, boolean> {
  const out: Record<string, boolean> = {};
  if (!cfg.agenda.liberacaoProgressiva) {
    dates.forEach(d => (out[d] = true));
    return out;
  }
  const cap = capacityMinutes(cfg);
  const occ = (from: string, to: string) => {
    let work = 0;
    let used = 0;
    for (let d = from; d <= to; d = addDays(d, 1)) {
      if (!isWorkday(cfg, d).aberto) continue;
      work += cap;
      used += (input.busyByDate[d] ?? []).reduce((s, b) => s + (b.fim - b.inicio), 0);
    }
    return work === 0 ? 1 : Math.min(1, used / work);
  };
  const today = todaySP(input.now ?? new Date());
  const result: Record<string, boolean> = {};
  for (const d of dates) {
    const w = Math.floor(diffDays(today, d) / 7);
    let ok = true;
    for (let k = 0; k < w; k++) {
      const from = addDays(today, k * 7);
      const to = addDays(today, k * 7 + 6);
      const o = occ(from, to);
      // Semana sem dias de atendimento conta como liberada.
      const hasWork = Array.from({ length: 7 }, (_, i) => addDays(from, i)).some(x => isWorkday(cfg, x).aberto);
      if (hasWork && o < cfg.agenda.preenchimentoMinimo) {
        ok = false;
        break;
      }
    }
    result[d] = ok;
  }
  dates.forEach(d => (out[d] = result[d] ?? true));
  return out;
}

export { ACTIVE_STATUSES };

/** Converte agendamentos em intervalos por data. */
export function toBusyByDate(
  rows: { data: string; horaInicio: string; duracaoMin: number; status: string }[],
): Record<string, Busy[]> {
  const out: Record<string, Busy[]> = {};
  for (const r of rows) {
    if (!(ACTIVE_STATUSES as readonly string[]).includes(r.status)) continue;
    const inicio = hhmmToMin(r.horaInicio);
    (out[r.data] ||= []).push({ inicio, fim: inicio + r.duracaoMin });
  }
  return out;
}

export function slotInstant(date: string, hora: string) {
  return spInstant(date, hora);
}
