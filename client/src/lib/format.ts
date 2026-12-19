/** Formatação pt-BR compartilhada pelo portal e pelo painel. */

export const WEEKDAYS = ["dom", "seg", "ter", "qua", "qui", "sex", "sáb"];
export const WEEKDAYS_LONG = ["Domingo", "Segunda", "Terça", "Quarta", "Quinta", "Sexta", "Sábado"];
const MONTHS = ["jan", "fev", "mar", "abr", "mai", "jun", "jul", "ago", "set", "out", "nov", "dez"];

export function brl(cents: number | null | undefined) {
  return ((cents ?? 0) / 100).toLocaleString("pt-BR", { style: "currency", currency: "BRL" });
}

/** '2026-03-12' -> '12/03' */
export const brShort = (d: string) => `${d.slice(8, 10)}/${d.slice(5, 7)}`;
/** '2026-03-12' -> '12/03/2026' */
export const brDate = (d: string) => `${d.slice(8, 10)}/${d.slice(5, 7)}/${d.slice(0, 4)}`;
export const monthShort = (m: number) => MONTHS[m - 1] ?? "";

export function weekdayOf(d: string) {
  return new Date(`${d}T12:00:00Z`).getUTCDay();
}

/** 'Hoje', 'Amanhã' ou 'qua, 12 mar' */
export function relativeDay(d: string, today: string) {
  if (d === today) return "Hoje";
  const t = new Date(`${today}T12:00:00Z`);
  t.setUTCDate(t.getUTCDate() + 1);
  if (d === t.toISOString().slice(0, 10)) return "Amanhã";
  return `${WEEKDAYS[weekdayOf(d)]}, ${Number(d.slice(8, 10))} ${monthShort(Number(d.slice(5, 7)))}`;
}

export function todayLocal() {
  const n = new Date();
  const p = (x: number) => String(x).padStart(2, "0");
  return `${n.getFullYear()}-${p(n.getMonth() + 1)}-${p(n.getDate())}`;
}

export function addDaysLocal(d: string, n: number) {
  const x = new Date(`${d}T12:00:00Z`);
  x.setUTCDate(x.getUTCDate() + n);
  return x.toISOString().slice(0, 10);
}

export function dateTime(date: Date | string | null | undefined) {
  if (!date) return "—";
  const d = typeof date === "string" ? new Date(date) : date;
  return d.toLocaleString("pt-BR", { day: "2-digit", month: "2-digit", year: "2-digit", hour: "2-digit", minute: "2-digit", timeZone: "America/Sao_Paulo" });
}

export function dateOnly(date: Date | string | null | undefined) {
  if (!date) return "—";
  const d = typeof date === "string" ? new Date(date) : date;
  return d.toLocaleDateString("pt-BR", { timeZone: "America/Sao_Paulo" });
}

export function phoneMask(v: string) {
  const d = v.replace(/\D/g, "").replace(/^55/, "").slice(0, 11);
  if (d.length <= 2) return d;
  if (d.length <= 6) return `(${d.slice(0, 2)}) ${d.slice(2)}`;
  if (d.length <= 10) return `(${d.slice(0, 2)}) ${d.slice(2, 6)}-${d.slice(6)}`;
  return `(${d.slice(0, 2)}) ${d.slice(2, 7)}-${d.slice(7)}`;
}

export const STATUS_LABEL: Record<string, string> = {
  pendente: "Pendente",
  confirmado: "Confirmado",
  concluido: "Concluído",
  cancelado: "Cancelado",
  faltou: "Faltou",
  reagendado: "Reagendado",
  aguardando: "Aguardando",
  notificada: "Notificada",
  confirmada: "Confirmada",
  expirada: "Expirada",
  cancelada: "Cancelada",
  pago: "Pago",
  nao_exigido: "Não exigido",
  ativa: "Ativa",
};

export const PAGAMENTO_LABEL: Record<string, string> = {
  pix: "Pix",
  dinheiro: "Dinheiro",
  credito: "Crédito",
  debito: "Débito",
  transferencia: "Transferência",
  nao_informado: "Não informado",
};

export const DISPARO_LABEL: Record<string, string> = {
  lembrete_24h: "Lembrete 24h",
  lembrete_2h: "Lembrete 2h",
  aniversario: "Aniversário",
  manutencao_d5: "Manutenção (D-5)",
  manutencao_d0: "Manutenção (dia)",
  manutencao_d3: "Manutenção atrasada (D+3)",
  pos_venda: "Pós-venda",
  retencao: "Retenção",
  saldo_expirando: "Saldo expirando",
  abertura_agenda: "Abertura de agenda",
  aviso_faltas: "Aviso de faltas",
  lista_espera: "Lista de espera",
  divulgacao_vagas: "Divulgação de vagas",
  recibo: "Recibo",
  relatorio_diario: "Relatório diário",
  otp: "Código de acesso",
  confirmacao: "Confirmação",
  manual: "Manual",
  link_inspiracoes: "Link de inspirações",
  sinal: "Sinal Pix",
};

export const UNHA_STATUS_LABEL: Record<string, string> = {
  integra: "Íntegra",
  extensor: "Extensor",
  reparada: "Reparada",
  quebrada: "Quebrada",
  recuperacao: "Em recuperação",
};

export const DEDOS = ["polegar", "indicador", "medio", "anelar", "minimo"] as const;
export const DEDOS_LABEL = ["Polegar", "Indicador", "Médio", "Anelar", "Mínimo"];
