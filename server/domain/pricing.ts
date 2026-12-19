import type { Cliente, Servico } from "../../drizzle/schema";
import { addDays, diffDays, brDate } from "../lib/time";

export type ServiceCheck =
  | { ok: true; servico: Servico; trocadoAutomaticamente: boolean; aviso: string | null }
  | {
      ok: false;
      motivo: string;
      substituto: Servico | null;
    };

/**
 * Valida o prazo máximo do procedimento em relação à última manutenção.
 * - Manutenção: intervalo > prazoMaximoDias → bloqueia e sugere substituto.
 * - Secundário isento (troca de cor/esmaltação): intervalo > prazoMaximoSecundarioDias → bloqueia.
 */
export function checkServiceForDate(args: {
  servico: Servico;
  cliente: Pick<Cliente, "ultimaManutencaoEm">;
  data: string;
  byId: (id: number) => Servico | undefined;
}): ServiceCheck {
  const { servico, cliente, data, byId } = args;
  if (!cliente.ultimaManutencaoEm) return { ok: true, servico, trocadoAutomaticamente: false, aviso: null };
  const intervalo = diffDays(cliente.ultimaManutencaoEm, data);
  if (intervalo < 0) return { ok: true, servico, trocadoAutomaticamente: false, aviso: null };

  const limite = servico.ehManutencao
    ? servico.prazoMaximoDias
    : servico.isentoReinicio
      ? servico.prazoMaximoSecundarioDias
      : null;
  if (limite && intervalo > limite) {
    const substituto = servico.servicoSubstitutoId ? byId(servico.servicoSubstitutoId) ?? null : null;
    const motivo = servico.ehManutencao
      ? `Seu último atendimento foi em ${brDate(cliente.ultimaManutencaoEm)} (${intervalo} dias atrás). A ${servico.nome} é indicada até ${limite} dias.`
      : `${servico.nome} é permitido até ${limite} dias após a última manutenção (você está com ${intervalo} dias).`;
    return { ok: false, motivo, substituto };
  }
  return { ok: true, servico, trocadoAutomaticamente: false, aviso: null };
}

/** Duração efetiva: prioriza a duração personalizada da cliente. */
export function effectiveDuration(servico: Pick<Servico, "id" | "duracaoMin">, cliente?: Pick<Cliente, "duracaoPersonalizada"> | null) {
  const custom = cliente?.duracaoPersonalizada?.[String(servico.id)];
  return custom && custom > 0 ? custom : servico.duracaoMin;
}

/** Calcula a próxima manutenção após concluir um serviço. */
export function nextMaintenanceAfter(args: {
  servico: Pick<Servico, "ehManutencao" | "isentoReinicio" | "prazoManutencaoDias">;
  dataAtendimento: string;
  ultimaManutencaoEm: string | null;
  proximaAtual: string | null;
}): { ultimaManutencaoEm: string | null; proximaManutencaoEm: string | null } {
  const { servico } = args;
  if (servico.ehManutencao) {
    const proxima = servico.prazoManutencaoDias ? addDays(args.dataAtendimento, servico.prazoManutencaoDias) : null;
    return { ultimaManutencaoEm: args.dataAtendimento, proximaManutencaoEm: proxima };
  }
  // Serviços secundários isentos (e demais) preservam a contagem.
  return { ultimaManutencaoEm: args.ultimaManutencaoEm, proximaManutencaoEm: args.proximaAtual };
}

export type Reajuste = { id: number; nome: string; vigenciaEm: Date; tabela: Record<string, number> };

/** Reajuste programado ativo que afeta uma data de atendimento. */
export function upcomingReajusteFor(reajustes: Reajuste[], data: string, now = new Date()): Reajuste | null {
  return (
    reajustes
      .filter(r => r.vigenciaEm.getTime() > now.getTime())
      .filter(r => r.vigenciaEm.toISOString().slice(0, 10) <= data)
      .sort((a, b) => a.vigenciaEm.getTime() - b.vigenciaEm.getTime())[0] ?? null
  );
}

export function reajustePrice(reajuste: Reajuste | null, servicoId: number, atual: number) {
  const v = reajuste?.tabela?.[String(servicoId)];
  return typeof v === "number" && v > 0 ? v : atual;
}

/** Valor final do agendamento (sem desconto de fidelidade). */
export function computeAppointmentValue(base: number, reparoExtra: number) {
  return Math.max(0, base + reparoExtra);
}
