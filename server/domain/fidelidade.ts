import type { StudioConfig } from "../config/studioConfig";
import { todaySP } from "../lib/time";

export type Movimento = {
  tipo: "credito" | "resgate" | "ajuste" | "expiracao" | "bonus_manutencao" | "bonus_indicacao";
  valor: number;
  expiraEm: string | null;
  criadoEm: Date;
};

const POSITIVOS = new Set(["credito", "ajuste", "bonus_manutencao", "bonus_indicacao"]);

/** Saldo válido (ignora créditos vencidos que não foram explicitamente expirados). */
export function saldoAtual(movs: Movimento[], now = new Date()): number {
  const hoje = todaySP(now);
  return movs.reduce((s, m) => {
    if (POSITIVOS.has(m.tipo)) {
      if (m.expiraEm && m.expiraEm < hoje) return s;
      return s + Math.abs(m.valor);
    }
    if (m.tipo === "resgate" || m.tipo === "expiracao") return s - Math.abs(m.valor);
    return s;
  }, 0);
}

/** Valor a creditar em um atendimento concluído e pago. */
export function creditoDoAtendimento(cfg: StudioConfig["fidelidade"], valorLiquidoCentavos: number) {
  if (!cfg.ativo) return 0;
  if (cfg.modelo === "cashback") return Math.floor((valorLiquidoCentavos * cfg.cashbackPercentual) / 100);
  return Math.floor((valorLiquidoCentavos / 100) * cfg.pontosPorReal);
}

/** Converte saldo em desconto (cashback: 1:1 em centavos; pontos: 1 ponto = 1 centavo até o teto). */
export function descontoPossivel(
  cfg: StudioConfig["fidelidade"],
  saldo: number,
  valorCentavos: number,
  emPromocao: boolean,
): number {
  if (!cfg.ativo || emPromocao) return 0;
  if (saldo < cfg.saldoMinimoResgate) return 0;
  const teto = Math.floor((valorCentavos * cfg.descontoMaximoPct) / 100);
  return Math.max(0, Math.min(saldo, teto));
}

export function labelFidelidade(cfg: StudioConfig["fidelidade"], valor: number) {
  return cfg.modelo === "cashback"
    ? `R$ ${(valor / 100).toFixed(2).replace(".", ",")}`
    : `${valor} pts`;
}
