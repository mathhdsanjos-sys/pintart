/** Utilitários de data/hora no fuso do estúdio (America/Sao_Paulo). */
export const STUDIO_TZ = "America/Sao_Paulo";
const TZ_OFFSET = "-03:00"; // Brasil não usa horário de verão desde 2019.

const ymdFmt = new Intl.DateTimeFormat("en-CA", {
  timeZone: STUDIO_TZ,
  year: "numeric",
  month: "2-digit",
  day: "2-digit",
});

const partsFmt = new Intl.DateTimeFormat("en-CA", {
  timeZone: STUDIO_TZ,
  year: "numeric",
  month: "2-digit",
  day: "2-digit",
  hour: "2-digit",
  minute: "2-digit",
  second: "2-digit",
  hour12: false,
});

/** Data 'YYYY-MM-DD' atual no estúdio. */
export function todaySP(at: Date = new Date()): string {
  return ymdFmt.format(at);
}

export function spParts(at: Date = new Date()) {
  const p = Object.fromEntries(partsFmt.formatToParts(at).map(x => [x.type, x.value]));
  return {
    year: Number(p.year),
    month: Number(p.month),
    day: Number(p.day),
    hour: Number(p.hour === "24" ? "0" : p.hour),
    minute: Number(p.minute),
  };
}

/** Minutos desde 00:00 no estúdio. */
export function minutesNowSP(at: Date = new Date()): number {
  const p = spParts(at);
  return p.hour * 60 + p.minute;
}

export function hhmmToMin(hhmm: string): number {
  const [h, m] = hhmm.split(":").map(Number);
  return h * 60 + (m || 0);
}

export function minToHhmm(min: number): string {
  const h = Math.floor(min / 60);
  const m = min % 60;
  return `${String(h).padStart(2, "0")}:${String(m).padStart(2, "0")}`;
}

/** Converte data + hora do estúdio em instante UTC. */
export function spInstant(dateStr: string, hhmm = "00:00"): Date {
  return new Date(`${dateStr}T${hhmm.length === 5 ? hhmm : "00:00"}:00${TZ_OFFSET}`);
}

export function addDays(dateStr: string, days: number): string {
  const d = new Date(`${dateStr}T12:00:00Z`);
  d.setUTCDate(d.getUTCDate() + days);
  return d.toISOString().slice(0, 10);
}

/** Diferença em dias entre duas datas 'YYYY-MM-DD' (b - a). */
export function diffDays(a: string, b: string): number {
  const da = Date.UTC(Number(a.slice(0, 4)), Number(a.slice(5, 7)) - 1, Number(a.slice(8, 10)));
  const db = Date.UTC(Number(b.slice(0, 4)), Number(b.slice(5, 7)) - 1, Number(b.slice(8, 10)));
  return Math.round((db - da) / 86_400_000);
}

/** Dia da semana (0=domingo) de uma data 'YYYY-MM-DD'. */
export function weekday(dateStr: string): number {
  const d = new Date(`${dateStr}T12:00:00Z`);
  return d.getUTCDay();
}

export const WEEKDAY_NAMES = ["Domingo", "Segunda", "Terça", "Quarta", "Quinta", "Sexta", "Sábado"];

/** Formata data 'YYYY-MM-DD' para 'DD/MM'. */
export function brShort(dateStr: string): string {
  return `${dateStr.slice(8, 10)}/${dateStr.slice(5, 7)}`;
}

/** Formata data 'YYYY-MM-DD' para 'DD/MM/YYYY'. */
export function brDate(dateStr: string): string {
  return `${dateStr.slice(8, 10)}/${dateStr.slice(5, 7)}/${dateStr.slice(0, 4)}`;
}
