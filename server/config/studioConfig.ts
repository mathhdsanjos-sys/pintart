import { eq } from "drizzle-orm";
import { settings } from "../../drizzle/schema";
import { getDb } from "../db";

export type TemplateKey =
  | "lembrete24h"
  | "lembrete2h"
  | "aniversario"
  | "manutencaoD5"
  | "manutencaoD0"
  | "manutencaoD3"
  | "posVenda"
  | "retencao"
  | "listaEspera"
  | "divulgacaoVagas"
  | "saldoExpirando"
  | "aberturaAgenda"
  | "recibo"
  | "avisoFaltas"
  | "linkInspiracoes"
  | "sinal"
  | "otp";

export type StudioConfig = {
  marca: {
    nome: string;
    slogan: string;
    profissional: string;
    whatsapp: string;
    instagram: string;
    endereco: string;
    chavePix: string;
    portalUrl: string;
    versao: string;
  };
  funcionamento: {
    dias: number[];
    abertura: string;
    fechamento: string;
    almocoInicio: string | null;
    almocoFim: string | null;
    intervaloMin: number;
    profissional: string;
  };
  agenda: {
    janelaMeses: number;
    dataInicial: string | null;
    bloqueios: Record<string, "bloqueado" | "extra">;
    otimizacaoAtiva: boolean;
    preenchimentoMinimo: number; // 0–1 (ex.: 0.5 = 50% dos blocos sequenciais preenchidos)
    liberacaoProgressiva: boolean;
    antecedenciaMinimaHoras: number;
  };
  faltas: {
    periodoDias: number;
    limite: number;
    acao: "sinal" | "bloqueio" | "alerta";
    sinalPercentual: number;
    sinalValidadeHoras: number;
    toleranciaAtrasoMin: number;
    multaCentavos: number;
    limiteAtrasos: number;
    avisoPreventivo: boolean;
  };
  manutencao: { diasLembrete: number; diasFollowup: number };
  fidelidade: {
    ativo: boolean;
    modelo: "pontos" | "cashback";
    pontosPorReal: number;
    cashbackPercentual: number;
    saldoMinimoResgate: number; // em pontos ou centavos de cashback
    descontoMaximoPct: number;
    validadeDias: number;
    bonusManutencaoPontos: number;
    bonusIndicacaoPontos: number;
    permitirEmPromocoes: boolean;
    lembreteExpiracaoDias: number;
  };
  whatsapp: {
    provedor: "outbox" | "evolution" | "zapi" | "meta";
    grupoNome: string;
    grupoDestino: string;
    janelaInicio: string;
    janelaFim: string;
    ativos: Record<string, boolean>;
    posVendaHoras: number;
    retencaoHoras: number;
    templates: Record<TemplateKey, string>;
  };
  divulgacaoVagas: {
    ativo: boolean;
    frequencia: "diaria" | "semanal";
    hora: string;
    minimoHorasLivres: number;
    diasAntecedencia: number;
  };
  aberturaAgenda: { ativo: boolean; publico: "todas" | "recorrentes" | "lista_espera"; confirmarAntes: boolean };
  fechamento: {
    horario: string;
    reciboWhatsapp: boolean;
    relatorioWhatsapp: boolean;
    emailAdmin: string;
    ativo: boolean;
  };
  reajuste: { antecedenciaDias: number };
  listaEspera: { ativo: boolean; expiracaoMin: number; limitePorDia: number };
  termo: { versao: string; itens: string[] };
  aniversario: { ativo: boolean; cupom: string };
  reparo: { minutosPorUnha: number; custoPorUnhaCentavos: number };
  vitrine: { visivel: boolean };
};

const BASE_URL_PLACEHOLDER = "{{link_agendamento}}";

export const DEFAULT_CONFIG: StudioConfig = {
  marca: {
    nome: "Pintart",
    slogan: "Unhas impecáveis, agenda sem buracos.",
    profissional: "Raquel",
    whatsapp: "+5547999999999",
    instagram: "@pintart.unhas",
    endereco: "Rua das Flores, 120 — Centro",
    chavePix: "raquel@pix.exemplo",
    portalUrl: "",
    versao: "1.0.0",
  },
  funcionamento: {
    dias: [1, 3, 4],
    abertura: "09:00",
    fechamento: "19:00",
    almocoInicio: "12:00",
    almocoFim: "13:00",
    intervaloMin: 15,
    profissional: "Raquel",
  },
  agenda: {
    janelaMeses: 3,
    dataInicial: null,
    bloqueios: {},
    otimizacaoAtiva: true,
    preenchimentoMinimo: 0.5,
    liberacaoProgressiva: true,
    antecedenciaMinimaHoras: 3,
  },
  faltas: {
    periodoDias: 90,
    limite: 2,
    acao: "sinal",
    sinalPercentual: 30,
    sinalValidadeHoras: 24,
    toleranciaAtrasoMin: 15,
    multaCentavos: 3000,
    limiteAtrasos: 3,
    avisoPreventivo: true,
  },
  manutencao: { diasLembrete: 5, diasFollowup: 3 },
  fidelidade: {
    ativo: true,
    modelo: "cashback",
    pontosPorReal: 1,
    cashbackPercentual: 5,
    saldoMinimoResgate: 2000,
    descontoMaximoPct: 30,
    validadeDias: 180,
    bonusManutencaoPontos: 100,
    bonusIndicacaoPontos: 200,
    permitirEmPromocoes: false,
    lembreteExpiracaoDias: 15,
  },
  whatsapp: {
    provedor: "outbox",
    grupoNome: "Clientes Pintart",
    grupoDestino: "",
    janelaInicio: "09:00",
    janelaFim: "20:00",
    ativos: {
      lembrete24h: true,
      lembrete2h: true,
      aniversario: true,
      manutencao: true,
      posVenda: true,
      retencao: true,
      listaEspera: true,
      saldoExpirando: true,
    },
    posVendaHoras: 48,
    retencaoHoras: 2,
    templates: {
      lembrete24h:
        "Oi, {{nome_cliente}}! Lembrete do seu horário de {{procedimento}} amanhã ({{data}} às {{hora}}). Responda: 1 para confirmar, 2 para reagendar, 3 para cancelar ou 4 se alguma unha quebrou. {{aviso_reajuste}}",
      lembrete2h:
        "{{nome_cliente}}, faltam 2 horas para a sua {{procedimento}} ({{hora}}). Te esperamos! Se precisar remarcar, é só responder por aqui.",
      aniversario:
        "Feliz aniversário, {{nome_cliente}}! 🎉 Para comemorar, você ganhou {{cupom}} no seu próximo horário. Quer reservar? {{link_agendamento}}",
      manutencaoD5:
        "Oi, {{nome_cliente}}! Sua manutenção está chegando (prevista para {{data_manutencao}}). Quer garantir seu horário? {{link_agendamento}}",
      manutencaoD0:
        "{{nome_cliente}}, chegou o dia da manutenção! Já tem horário reservado? Se não, corre aqui: {{link_agendamento}}",
      manutencaoD3:
        "Oi, {{nome_cliente}}! Vimos que sua manutenção passou do prazo. Quer reagendar? {{link_agendamento}}",
      posVenda:
        "Olá, {{nome_cliente}}! Tudo bem? Já se passaram algumas horas desde a sua {{procedimento}} e queremos saber: você está satisfeita com o resultado? Se tiver qualquer dúvida ou sentir algum incômodo, é só responder por aqui!",
      retencao:
        "Oi, {{nome_cliente}}! Esperamos que você tenha amado sua {{procedimento}}! Notei que você ainda não garantiu seu próximo horário. Que tal já reservar agora para assegurar sua preferência na agenda? Acesse: {{link_agendamento}}",
      listaEspera:
        "{{nome_cliente}}, abriu uma vaga em {{data}} às {{hora}}! Confirme pelo link até {{expira}}: {{link_confirmacao}}",
      divulgacaoVagas:
        "Oi, meninas! ✨ Abrimos novos horários na agenda:\n{{lista_vagas}}\nAgende pelo link: {{link_agendamento}}",
      saldoExpirando:
        "{{nome_cliente}}, você tem {{saldo}} de {{modelo_fidelidade}} que expira em {{data_expira}}. Quer usar no seu próximo atendimento? {{link_agendamento}}",
      aberturaAgenda:
        "{{nome_cliente}}, a agenda está aberta! Liberamos novos horários para {{periodo}}. Garanta o seu: {{link_agendamento}}",
      recibo:
        "Recibo {{nome_studio}}\nCliente: {{nome_cliente}}\nData: {{data}} às {{hora}}\nProcedimento: {{procedimento}}\nValor bruto: {{valor_bruto}}\nDescontos: {{desconto}}\nValor pago: {{valor_liquido}}\nPagamento: {{forma_pagamento}}\nObrigada pela confiança!",
      avisoFaltas:
        "Oi, {{nome_cliente}}. Notamos {{ocorrencias}} ocorrência(s) sem aviso no seu histórico. Atenção: a próxima poderá acionar {{acao}}. Se aconteceu algo, é só me contar por aqui.",
      linkInspiracoes:
        "Prontinho, {{nome_cliente}}! Seu horário de {{procedimento}} em {{data}} às {{hora}} está confirmado. Já escolheu sua referência? Veja o álbum e envie sua foto: {{link_album}}",
      sinal:
        "{{nome_cliente}}, para travar seu horário em {{data}} às {{hora}}, envie o sinal de {{valor}} via Pix até {{expira}}.\nChave Pix: {{chave_pix}}",
      otp: "Seu código Pintart é {{codigo}}. Ele vale por 15 minutos. Não compartilhe com ninguém.",
    },
  },
  divulgacaoVagas: { ativo: true, frequencia: "diaria", hora: "09:00", minimoHorasLivres: 2, diasAntecedencia: 7 },
  aberturaAgenda: { ativo: true, publico: "todas", confirmarAntes: true },
  fechamento: { horario: "20:00", reciboWhatsapp: true, relatorioWhatsapp: true, emailAdmin: "", ativo: true },
  reajuste: { antecedenciaDias: 30 },
  listaEspera: { ativo: true, expiracaoMin: 45, limitePorDia: 10 },
  termo: {
    versao: "v1",
    itens: [
      "Concordo com a política de cancelamento e remarcação (mínimo de 24h de antecedência).",
      "Estou ciente da tolerância de atraso de 15 minutos; após isso, o atendimento pode ser reduzido ou remarcado.",
      "Aceito a regra de sinal via Pix para clientes com ocorrências de faltas.",
      "Comprometo-me com os cuidados pós-procedimento (hidratação, proteção e manutenção no prazo).",
      "Entendo que faltas sem aviso (no show) podem resultar em cobrança de taxa ou bloqueio do agendamento online.",
    ],
  },
  aniversario: { ativo: true, cupom: "15% de desconto" },
  reparo: { minutosPorUnha: 10, custoPorUnhaCentavos: 1500 },
  vitrine: { visivel: true },
};

function deepMerge<T>(base: T, patch: unknown): T {
  if (patch === null || patch === undefined) return base;
  if (Array.isArray(base) || typeof base !== "object" || base === null) return patch as T;
  if (typeof patch !== "object" || Array.isArray(patch)) return patch as T;
  const out: Record<string, unknown> = { ...(base as Record<string, unknown>) };
  for (const [k, v] of Object.entries(patch as Record<string, unknown>)) {
    out[k] = k in out ? deepMerge((base as Record<string, unknown>)[k], v) : v;
  }
  return out as T;
}

let cache: { at: number; cfg: StudioConfig } | null = null;
const CACHE_MS = 15_000;

export async function getConfig(): Promise<StudioConfig> {
  if (cache && Date.now() - cache.at < CACHE_MS) return cache.cfg;
  const db = await getDb();
  if (!db) return DEFAULT_CONFIG;
  const row = await db.select().from(settings).where(eq(settings.key, "studio")).limit(1);
  const cfg = row[0] ? deepMerge(DEFAULT_CONFIG, row[0].value) : DEFAULT_CONFIG;
  cache = { at: Date.now(), cfg };
  return cfg;
}

export async function saveConfig(patch: Partial<StudioConfig>): Promise<StudioConfig> {
  const db = await getDb();
  if (!db) throw new Error("Banco indisponível");
  const current = await getConfig();
  const next = deepMerge(current, patch);
  await db.insert(settings).values({ key: "studio", value: next }).onDuplicateKeyUpdate({ set: { value: next } });
  cache = { at: Date.now(), cfg: next };
  return next;
}

export function invalidateConfigCache() {
  cache = null;
}

export { BASE_URL_PLACEHOLDER };
