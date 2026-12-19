import type { StudioConfig } from "../config/studioConfig";
import { diffDays, todaySP } from "../lib/time";

export type OcorrenciaLite = { tipo: string; ocorridoEm: Date; perdoada: boolean };

export type Restricao = {
  bloqueadoOnline: boolean;
  exigeSinal: boolean;
  total: number;
  limite: number;
  avisoPreventivo: boolean;
  motivo: string | null;
};

const SEVERAS = new Set(["no_show", "cancelamento_tardio"]);

/** Avalia a situação de faltas/atrasos da cliente dentro do período configurado. */
export function avaliarRestricao(
  cfg: StudioConfig["faltas"],
  ocorrencias: OcorrenciaLite[],
  bloqueioManual: boolean,
  now = new Date(),
): Restricao {
  const hoje = todaySP(now);
  const noPeriodo = ocorrencias.filter(o => !o.perdoada && diffDays(todaySP(o.ocorridoEm), hoje) <= cfg.periodoDias);
  const severas = noPeriodo.filter(o => SEVERAS.has(o.tipo)).length;
  const atrasos = noPeriodo.filter(o => o.tipo === "atraso").length;

  let bloqueadoOnline = bloqueioManual;
  let exigeSinal = false;
  let motivo: string | null = null;

  if (severas >= cfg.limite) {
    if (cfg.acao === "bloqueio") {
      bloqueadoOnline = true;
      motivo = "Agendamento online bloqueado por faltas. Fale com a profissional no WhatsApp.";
    } else if (cfg.acao === "sinal") {
      exigeSinal = true;
      motivo = "Este horário exige sinal via Pix para ser confirmado.";
    } else {
      motivo = "Atenção: histórico de faltas.";
    }
  }
  if (atrasos >= cfg.limiteAtrasos) exigeSinal = exigeSinal || cfg.acao === "sinal";

  // Aviso preventivo: uma falta sem aviso antes de atingir o limite (ainda sem punição).
  const avisoPreventivo = cfg.avisoPreventivo && !bloqueadoOnline && !exigeSinal && cfg.limite > 1 && severas === cfg.limite - 1;

  return { bloqueadoOnline, exigeSinal, total: severas, limite: cfg.limite, avisoPreventivo, motivo };
}
