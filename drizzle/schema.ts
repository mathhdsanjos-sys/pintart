import {
  boolean,
  int,
  json,
  mysqlEnum,
  mysqlTable,
  text,
  timestamp,
  uniqueIndex,
  index,
  varchar,
  date,
} from "drizzle-orm/mysql-core";

/** Tabela de usuários da autenticação (administradora). */
export const users = mysqlTable("users", {
  id: int("id").autoincrement().primaryKey(),
  openId: varchar("openId", { length: 64 }).notNull().unique(),
  name: text("name"),
  email: varchar("email", { length: 320 }),
  loginMethod: varchar("loginMethod", { length: 64 }),
  teamRole: varchar("teamRole", { length: 64 }),
  role: mysqlEnum("role", ["user", "admin"]).default("user").notNull(),
  createdAt: timestamp("createdAt").defaultNow().notNull(),
  updatedAt: timestamp("updatedAt").defaultNow().onUpdateNow().notNull(),
  lastSignedIn: timestamp("lastSignedIn").defaultNow().notNull(),
});
export type User = typeof users.$inferSelect;
export type InsertUser = typeof users.$inferInsert;

/** Configurações chave/valor (JSON). */
export const settings = mysqlTable("settings", {
  key: varchar("key", { length: 64 }).primaryKey(),
  value: json("value").notNull(),
  updatedAt: timestamp("updatedAt").defaultNow().onUpdateNow().notNull(),
});

/** Clientes do estúdio. Dinheiro em centavos. */
export const clientes = mysqlTable("clientes", {
  id: int("id").autoincrement().primaryKey(),
  nome: varchar("nome", { length: 160 }).notNull(),
  email: varchar("email", { length: 320 }),
  whatsapp: varchar("whatsapp", { length: 20 }).notNull(),
  nascimento: date("nascimento", { mode: "string" }),
  duracaoPersonalizada: json("duracaoPersonalizada").$type<Record<string, number>>(),
  consentLembretes: boolean("consentLembretes").default(true).notNull(),
  consentPromo: boolean("consentPromo").default(true).notNull(),
  canalPreferido: mysqlEnum("canalPreferido", ["whatsapp", "email", "ambos"]).default("whatsapp").notNull(),
  bloqueioManual: boolean("bloqueioManual").default(false).notNull(),
  ultimaManutencaoEm: date("ultimaManutencaoEm", { mode: "string" }),
  proximaManutencaoEm: date("proximaManutencaoEm", { mode: "string" }),
  ultimoAtendimentoEm: timestamp("ultimoAtendimentoEm"),
  totalAtendimentos: int("totalAtendimentos").default(0).notNull(),
  indicadaPor: varchar("indicadaPor", { length: 160 }),
  observacoesInternas: text("observacoesInternas"),
  termoAceitoEm: timestamp("termoAceitoEm"),
  termoVersao: varchar("termoVersao", { length: 32 }),
  criadoEm: timestamp("criadoEm").defaultNow().notNull(),
}, t => ({
  whatsappUq: uniqueIndex("clientes_whatsapp_uq").on(t.whatsapp),
  emailUq: uniqueIndex("clientes_email_uq").on(t.email),
}));
export type Cliente = typeof clientes.$inferSelect;

/** Aceites do termo de compromisso (auditoria). */
export const termoAceites = mysqlTable("termo_aceites", {
  id: int("id").autoincrement().primaryKey(),
  clienteId: int("clienteId").notNull(),
  versao: varchar("versao", { length: 32 }).notNull(),
  respostas: json("respostas").$type<{ item: string; aceito: boolean }[]>().notNull(),
  aceitoEm: timestamp("aceitoEm").defaultNow().notNull(),
});

/** Faltas, cancelamentos tardios, atrasos. */
export const ocorrencias = mysqlTable("ocorrencias", {
  id: int("id").autoincrement().primaryKey(),
  clienteId: int("clienteId").notNull(),
  agendamentoId: int("agendamentoId"),
  tipo: mysqlEnum("tipo", ["no_show", "cancelamento_tardio", "atraso", "falta_justificada"]).notNull(),
  ocorridoEm: timestamp("ocorridoEm").defaultNow().notNull(),
  observacao: text("observacao"),
  multaCentavos: int("multaCentavos").default(0).notNull(),
  statusMulta: mysqlEnum("statusMulta", ["nao_aplicavel", "pendente", "paga", "isentada"]).default("nao_aplicavel").notNull(),
  perdoada: boolean("perdoada").default(false).notNull(),
  responsavel: varchar("responsavel", { length: 160 }),
}, t => ({ byCliente: index("ocorrencias_cliente_idx").on(t.clienteId) }));

/** Categorias de serviço (manuais). */
export const categoriasServico = mysqlTable("categorias_servico", {
  id: int("id").autoincrement().primaryKey(),
  nome: varchar("nome", { length: 120 }).notNull(),
  ordem: int("ordem").default(0).notNull(),
  ativo: boolean("ativo").default(true).notNull(),
});

/** Serviços / procedimentos. */
export const servicos = mysqlTable("servicos", {
  id: int("id").autoincrement().primaryKey(),
  categoriaId: int("categoriaId").notNull(),
  nome: varchar("nome", { length: 160 }).notNull(),
  descricao: text("descricao"),
  precoCentavos: int("precoCentavos").notNull(),
  duracaoMin: int("duracaoMin").notNull(),
  prazoManutencaoDias: int("prazoManutencaoDias"),
  prazoMaximoDias: int("prazoMaximoDias"),
  servicoSubstitutoId: int("servicoSubstitutoId"),
  ehManutencao: boolean("ehManutencao").default(false).notNull(),
  isentoReinicio: boolean("isentoReinicio").default(false).notNull(),
  prazoMaximoSecundarioDias: int("prazoMaximoSecundarioDias"),
  tagAplicacao: boolean("tagAplicacao").default(false).notNull(),
  ordem: int("ordem").default(0).notNull(),
  status: mysqlEnum("status", ["ativo", "rascunho", "oculto"]).default("ativo").notNull(),
});
export type Servico = typeof servicos.$inferSelect;

/** Galeria antes/depois por serviço. */
export const servicoFotos = mysqlTable("servico_fotos", {
  id: int("id").autoincrement().primaryKey(),
  servicoId: int("servicoId").notNull(),
  urlAntes: varchar("urlAntes", { length: 600 }).notNull(),
  urlDepois: varchar("urlDepois", { length: 600 }).notNull(),
  legenda: varchar("legenda", { length: 240 }),
  capa: boolean("capa").default(false).notNull(),
  visivel: boolean("visivel").default(true).notNull(),
  criadoEm: timestamp("criadoEm").defaultNow().notNull(),
});

/** Vídeos explicativos (categoria ou serviço). */
export const servicoVideos = mysqlTable("servico_videos", {
  id: int("id").autoincrement().primaryKey(),
  categoriaId: int("categoriaId"),
  servicoId: int("servicoId"),
  titulo: varchar("titulo", { length: 160 }).notNull(),
  url: varchar("url", { length: 600 }).notNull(),
  capaUrl: varchar("capaUrl", { length: 600 }),
  descricao: varchar("descricao", { length: 400 }),
  ordem: int("ordem").default(0).notNull(),
  ativo: boolean("ativo").default(true).notNull(),
});

/** Reajustes programados de preços. */
export const precosReajustes = mysqlTable("precos_reajustes", {
  id: int("id").autoincrement().primaryKey(),
  nome: varchar("nome", { length: 160 }).notNull(),
  vigenciaEm: timestamp("vigenciaEm").notNull(),
  tabela: json("tabela").$type<Record<string, number>>().notNull(),
  status: mysqlEnum("status", ["programado", "aplicado", "cancelado"]).default("programado").notNull(),
  aplicadoEm: timestamp("aplicadoEm"),
  criadoEm: timestamp("criadoEm").defaultNow().notNull(),
});

export const reajusteAceites = mysqlTable("reajuste_aceites", {
  id: int("id").autoincrement().primaryKey(),
  reajusteId: int("reajusteId").notNull(),
  clienteId: int("clienteId").notNull(),
  aceitoEm: timestamp("aceitoEm").defaultNow().notNull(),
}, t => ({ uq: uniqueIndex("reajuste_aceites_uq").on(t.reajusteId, t.clienteId) }));

/** Agendamentos. */
export const agendamentos = mysqlTable("agendamentos", {
  id: int("id").autoincrement().primaryKey(),
  clienteId: int("clienteId").notNull(),
  servicoId: int("servicoId").notNull(),
  data: date("data", { mode: "string" }).notNull(),
  horaInicio: varchar("horaInicio", { length: 5 }).notNull(),
  duracaoMin: int("duracaoMin").notNull(),
  precoBaseCentavos: int("precoBaseCentavos").notNull(),
  descontoCentavos: int("descontoCentavos").default(0).notNull(),
  custoExtraCentavos: int("custoExtraCentavos").default(0).notNull(),
  valorFinalCentavos: int("valorFinalCentavos").notNull(),
  formaPagamento: mysqlEnum("formaPagamento", ["pix", "dinheiro", "credito", "debito", "transferencia", "nao_informado"]).default("nao_informado").notNull(),
  status: mysqlEnum("status", ["pendente", "confirmado", "concluido", "cancelado", "faltou", "reagendado"]).default("pendente").notNull(),
  origem: mysqlEnum("origem", ["online", "manual", "lista_espera", "reparo"]).default("online").notNull(),
  inspiracaoId: int("inspiracaoId"),
  referenciaUrl: varchar("referenciaUrl", { length: 600 }),
  sinalStatus: mysqlEnum("sinalStatus", ["nao_exigido", "pendente", "pago"]).default("nao_exigido").notNull(),
  sinalCentavos: int("sinalCentavos").default(0).notNull(),
  sinalExpiraEm: timestamp("sinalExpiraEm"),
  profissional: varchar("profissional", { length: 120 }),
  corProduto: varchar("corProduto", { length: 240 }),
  observacoes: text("observacoes"),
  aceiteReajusteId: int("aceiteReajusteId"),
  cancelamentoMotivo: varchar("cancelamentoMotivo", { length: 240 }),
  token: varchar("token", { length: 48 }).notNull().unique(),
  confirmadoEm: timestamp("confirmadoEm"),
  concluidoEm: timestamp("concluidoEm"),
  criadoEm: timestamp("criadoEm").defaultNow().notNull(),
}, t => ({
  byData: index("agendamentos_data_idx").on(t.data),
  byCliente: index("agendamentos_cliente_idx").on(t.clienteId),
}));
export type Agendamento = typeof agendamentos.$inferSelect;

/** Lista de espera. */
export const listaEspera = mysqlTable("lista_espera", {
  id: int("id").autoincrement().primaryKey(),
  clienteId: int("clienteId").notNull(),
  dataDesejada: date("dataDesejada", { mode: "string" }).notNull(),
  servicoId: int("servicoId").notNull(),
  periodo: mysqlEnum("periodo", ["manha", "tarde", "qualquer"]).default("qualquer").notNull(),
  status: mysqlEnum("status", ["aguardando", "notificada", "confirmada", "expirada", "cancelada"]).default("aguardando").notNull(),
  agendamentoGarantiaId: int("agendamentoGarantiaId"),
  vagaHora: varchar("vagaHora", { length: 5 }),
  token: varchar("token", { length: 48 }).notNull().unique(),
  notificadaEm: timestamp("notificadaEm"),
  expiraEm: timestamp("expiraEm"),
  criadoEm: timestamp("criadoEm").defaultNow().notNull(),
});
export type ListaEspera = typeof listaEspera.$inferSelect;

/** Pedidos de reparo (unha quebrada). */
export const reparos = mysqlTable("reparos", {
  id: int("id").autoincrement().primaryKey(),
  agendamentoId: int("agendamentoId").notNull(),
  clienteId: int("clienteId").notNull(),
  quantidadeUnhas: int("quantidadeUnhas").notNull(),
  dor: boolean("dor").default(false).notNull(),
  descolamento: boolean("descolamento").default(false).notNull(),
  fotoKey: varchar("fotoKey", { length: 400 }),
  minutosExtra: int("minutosExtra").notNull(),
  custoExtraCentavos: int("custoExtraCentavos").notNull(),
  status: mysqlEnum("status", ["pendente", "encaixado", "remarcado", "recusado"]).default("pendente").notNull(),
  observacao: text("observacao"),
  criadoEm: timestamp("criadoEm").defaultNow().notNull(),
});

export type UnhaFicha = {
  mao: "esquerda" | "direita";
  dedo: "polegar" | "indicador" | "medio" | "anelar" | "minimo";
  status: "integra" | "extensor" | "reparada" | "quebrada" | "recuperacao";
  intervencao?: string;
  motivo?: string;
  data?: string;
  fotoKey?: string;
};

/** Ficha de procedimento / anamnese. */
export const fichasProcedimento = mysqlTable("fichas_procedimento", {
  id: int("id").autoincrement().primaryKey(),
  agendamentoId: int("agendamentoId"),
  clienteId: int("clienteId").notNull(),
  tecnica: mysqlEnum("tecnica", ["mao_livre", "molde_f1"]).default("mao_livre").notNull(),
  modelo: varchar("modelo", { length: 160 }),
  produtos: text("produtos"),
  formato: varchar("formato", { length: 80 }),
  comprimento: varchar("comprimento", { length: 80 }),
  numeracaoEsq: json("numeracaoEsq").$type<Record<string, string>>(),
  numeracaoDir: json("numeracaoDir").$type<Record<string, string>>(),
  unhas: json("unhas").$type<UnhaFicha[]>(),
  observacoes: text("observacoes"),
  criadoEm: timestamp("criadoEm").defaultNow().notNull(),
});

/** Linha do tempo por cliente. */
export const timelineEventos = mysqlTable("timeline_eventos", {
  id: int("id").autoincrement().primaryKey(),
  clienteId: int("clienteId").notNull(),
  agendamentoId: int("agendamentoId"),
  tipo: mysqlEnum("tipo", ["atendimento", "falta", "cancelamento", "mensagem", "fidelidade", "cadastro", "ficha", "reparo", "alerta", "lista_espera"]).notNull(),
  titulo: varchar("titulo", { length: 200 }).notNull(),
  descricao: text("descricao"),
  corProduto: varchar("corProduto", { length: 240 }),
  profissional: varchar("profissional", { length: 120 }),
  interno: boolean("interno").default(false).notNull(),
  ocorridoEm: timestamp("ocorridoEm").defaultNow().notNull(),
}, t => ({ byCliente: index("timeline_cliente_idx").on(t.clienteId) }));

/** Livro-razão da fidelidade. */
export const fidelidadeMovimentos = mysqlTable("fidelidade_movimentos", {
  id: int("id").autoincrement().primaryKey(),
  clienteId: int("clienteId").notNull(),
  agendamentoId: int("agendamentoId"),
  tipo: mysqlEnum("tipo", ["credito", "resgate", "ajuste", "expiracao", "bonus_manutencao", "bonus_indicacao"]).notNull(),
  valor: int("valor").notNull(),
  motivo: varchar("motivo", { length: 240 }),
  responsavel: varchar("responsavel", { length: 160 }),
  expiraEm: date("expiraEm", { mode: "string" }),
  criadoEm: timestamp("criadoEm").defaultNow().notNull(),
}, t => ({ byCliente: index("fidelidade_cliente_idx").on(t.clienteId) }));

/** Fluxo de caixa. */
export const financeiroLancamentos = mysqlTable("financeiro_lancamentos", {
  id: int("id").autoincrement().primaryKey(),
  tipo: mysqlEnum("tipo", ["entrada", "saida"]).notNull(),
  origem: mysqlEnum("origem", ["servico", "curso", "despesa_fixa", "despesa_variavel", "compra_material", "outros"]).notNull(),
  descricao: varchar("descricao", { length: 240 }).notNull(),
  categoria: varchar("categoria", { length: 120 }),
  clienteId: int("clienteId"),
  agendamentoId: int("agendamentoId"),
  compraId: int("compraId"),
  matriculaId: int("matriculaId"),
  valorBrutoCentavos: int("valorBrutoCentavos").notNull(),
  descontoCentavos: int("descontoCentavos").default(0).notNull(),
  valorLiquidoCentavos: int("valorLiquidoCentavos").notNull(),
  formaPagamento: mysqlEnum("formaPagamento", ["pix", "dinheiro", "credito", "debito", "transferencia", "nao_informado"]).default("nao_informado").notNull(),
  taxasCentavos: int("taxasCentavos").default(0).notNull(),
  status: mysqlEnum("status", ["pago", "pendente"]).default("pago").notNull(),
  data: date("data", { mode: "string" }).notNull(),
  vencimento: date("vencimento", { mode: "string" }),
  recorrente: boolean("recorrente").default(false).notNull(),
  comprovanteKey: varchar("comprovanteKey", { length: 400 }),
  criadoEm: timestamp("criadoEm").defaultNow().notNull(),
}, t => ({ byData: index("financeiro_data_idx").on(t.data) }));

/** Estoque (quantidade em centésimos da unidade). */
export const estoqueItens = mysqlTable("estoque_itens", {
  id: int("id").autoincrement().primaryKey(),
  nome: varchar("nome", { length: 160 }).notNull(),
  categoria: varchar("categoria", { length: 120 }),
  quantidade: int("quantidade").default(0).notNull(),
  unidade: varchar("unidade", { length: 20 }).default("un").notNull(),
  estoqueMinimo: int("estoqueMinimo").default(0).notNull(),
  ultimoCustoCentavos: int("ultimoCustoCentavos").default(0).notNull(),
  criadoEm: timestamp("criadoEm").defaultNow().notNull(),
});

export const estoqueCompras = mysqlTable("estoque_compras", {
  id: int("id").autoincrement().primaryKey(),
  itemId: int("itemId").notNull(),
  quantidade: int("quantidade").notNull(),
  custoTotalCentavos: int("custoTotalCentavos").notNull(),
  fornecedor: varchar("fornecedor", { length: 160 }),
  formaPagamento: mysqlEnum("formaPagamento", ["pix", "dinheiro", "credito", "debito", "transferencia", "nao_informado"]).default("pix").notNull(),
  status: mysqlEnum("status", ["pago", "pendente"]).default("pago").notNull(),
  lancamentoId: int("lancamentoId"),
  data: date("data", { mode: "string" }).notNull(),
  criadoEm: timestamp("criadoEm").defaultNow().notNull(),
});

/** Lotes físicos para validade, custo real e rastreio de saldo. */
export const estoqueLotes = mysqlTable("estoque_lotes", {
  id: int("id").autoincrement().primaryKey(),
  itemId: int("itemId").notNull(),
  fornecedorId: int("fornecedorId"),
  codigoLote: varchar("codigoLote", { length: 80 }),
  validadeEm: date("validadeEm", { mode: "string" }),
  quantidadeInicial: int("quantidadeInicial").notNull(),
  quantidadeRestante: int("quantidadeRestante").notNull(),
  unidade: varchar("unidade", { length: 20 }).notNull(),
  custoTotalCentavos: int("custoTotalCentavos").default(0).notNull(),
  status: mysqlEnum("status", ["lacrado", "aberto", "esgotado", "descartado"]).default("lacrado").notNull(),
  recebidoEm: date("recebidoEm", { mode: "string" }).notNull(),
  abertoEm: timestamp("abertoEm"),
  descartadoEm: timestamp("descartadoEm"),
  observacoes: text("observacoes"),
  criadoEm: timestamp("criadoEm").defaultNow().notNull(),
}, t => ({ byItem: index("estoque_lotes_item_idx").on(t.itemId), byValidade: index("estoque_lotes_validade_idx").on(t.validadeEm) }));

export const estoqueConsumos = mysqlTable("estoque_consumos", {
  id: int("id").autoincrement().primaryKey(),
  loteId: int("loteId").notNull(),
  itemId: int("itemId").notNull(),
  agendamentoId: int("agendamentoId"),
  quantidade: int("quantidade").notNull(),
  motivo: varchar("motivo", { length: 200 }).notNull(),
  custoCentavos: int("custoCentavos").default(0).notNull(),
  criadoEm: timestamp("criadoEm").defaultNow().notNull(),
}, t => ({ byLote: index("estoque_consumos_lote_idx").on(t.loteId), byAgendamento: index("estoque_consumos_agendamento_idx").on(t.agendamentoId) }));

/** Álbum de inspirações. */
export const albumInspiracoes = mysqlTable("album_inspiracoes", {
  id: int("id").autoincrement().primaryKey(),
  titulo: varchar("titulo", { length: 160 }).notNull(),
  pasta: mysqlEnum("pasta", ["meu_trabalho", "internet"]).default("meu_trabalho").notNull(),
  tecnica: varchar("tecnica", { length: 80 }),
  formato: varchar("formato", { length: 80 }),
  cor: varchar("cor", { length: 80 }),
  tags: json("tags").$type<string[]>(),
  url: varchar("url", { length: 600 }).notNull(),
  fonte: varchar("fonte", { length: 240 }),
  visivel: boolean("visivel").default(true).notNull(),
  ordem: int("ordem").default(0).notNull(),
  criadoEm: timestamp("criadoEm").defaultNow().notNull(),
});
export type Inspiracao = typeof albumInspiracoes.$inferSelect;

/** Vitrine de afiliados. */
export const vitrineCategorias = mysqlTable("vitrine_categorias", {
  id: int("id").autoincrement().primaryKey(),
  nome: varchar("nome", { length: 120 }).notNull(),
  ordem: int("ordem").default(0).notNull(),
  ativo: boolean("ativo").default(true).notNull(),
});

export const vitrineProdutos = mysqlTable("vitrine_produtos", {
  id: int("id").autoincrement().primaryKey(),
  categoriaId: int("categoriaId").notNull(),
  nome: varchar("nome", { length: 160 }).notNull(),
  descricao: varchar("descricao", { length: 400 }),
  comentario: varchar("comentario", { length: 400 }),
  link: varchar("link", { length: 800 }).notNull(),
  imagemUrl: varchar("imagemUrl", { length: 600 }),
  precoCentavos: int("precoCentavos"),
  destaque: boolean("destaque").default(false).notNull(),
  status: mysqlEnum("status", ["ativo", "rascunho"]).default("ativo").notNull(),
  ordem: int("ordem").default(0).notNull(),
  criadoEm: timestamp("criadoEm").defaultNow().notNull(),
});
export type ProdutoVitrine = typeof vitrineProdutos.$inferSelect;

export const vitrineEventos = mysqlTable("vitrine_eventos", {
  id: int("id").autoincrement().primaryKey(),
  tipo: mysqlEnum("tipo", ["view_vitrine", "view_produto", "click"]).notNull(),
  produtoId: int("produtoId"),
  categoriaId: int("categoriaId"),
  origem: varchar("origem", { length: 40 }).default("direto").notNull(),
  sessaoId: varchar("sessaoId", { length: 64 }),
  criadoEm: timestamp("criadoEm").defaultNow().notNull(),
}, t => ({ byCriado: index("vitrine_eventos_data_idx").on(t.criadoEm) }));

/** Cursos (área de membros). */
export const cursos = mysqlTable("cursos", {
  id: int("id").autoincrement().primaryKey(),
  titulo: varchar("titulo", { length: 160 }).notNull(),
  descricao: text("descricao"),
  cargaHorariaH: int("cargaHorariaH").default(0).notNull(),
  precoCentavos: int("precoCentavos").default(0).notNull(),
  percentualCertificado: int("percentualCertificado").default(100).notNull(),
  grupoLink: varchar("grupoLink", { length: 600 }),
  imagemUrl: varchar("imagemUrl", { length: 600 }),
  instrutora: varchar("instrutora", { length: 120 }),
  status: mysqlEnum("status", ["publicado", "rascunho"]).default("rascunho").notNull(),
  ordem: int("ordem").default(0).notNull(),
  criadoEm: timestamp("criadoEm").defaultNow().notNull(),
});
export type Curso = typeof cursos.$inferSelect;

export const cursoModulos = mysqlTable("curso_modulos", {
  id: int("id").autoincrement().primaryKey(),
  cursoId: int("cursoId").notNull(),
  titulo: varchar("titulo", { length: 160 }).notNull(),
  ordem: int("ordem").default(0).notNull(),
});

export const cursoAulas = mysqlTable("curso_aulas", {
  id: int("id").autoincrement().primaryKey(),
  moduloId: int("moduloId").notNull(),
  titulo: varchar("titulo", { length: 160 }).notNull(),
  videoUrl: varchar("videoUrl", { length: 800 }),
  duracaoMin: int("duracaoMin").default(0).notNull(),
  descricao: text("descricao"),
  obrigatoria: boolean("obrigatoria").default(true).notNull(),
  materialKey: varchar("materialKey", { length: 400 }),
  materialNome: varchar("materialNome", { length: 200 }),
  ordem: int("ordem").default(0).notNull(),
});

export const matriculas = mysqlTable("matriculas", {
  id: int("id").autoincrement().primaryKey(),
  cursoId: int("cursoId").notNull(),
  clienteId: int("clienteId").notNull(),
  status: mysqlEnum("status", ["pendente", "ativa", "cancelada"]).default("pendente").notNull(),
  precoPagoCentavos: int("precoPagoCentavos").default(0).notNull(),
  formaPagamento: mysqlEnum("formaPagamento", ["pix", "dinheiro", "credito", "debito", "transferencia", "nao_informado"]).default("pix").notNull(),
  ultimaAulaId: int("ultimaAulaId"),
  concluidoEm: timestamp("concluidoEm"),
  certificadoCodigo: varchar("certificadoCodigo", { length: 24 }),
  criadoEm: timestamp("criadoEm").defaultNow().notNull(),
}, t => ({ uq: uniqueIndex("matriculas_uq").on(t.cursoId, t.clienteId) }));

export const aulaProgresso = mysqlTable("aula_progresso", {
  id: int("id").autoincrement().primaryKey(),
  matriculaId: int("matriculaId").notNull(),
  aulaId: int("aulaId").notNull(),
  concluidoEm: timestamp("concluidoEm").defaultNow().notNull(),
}, t => ({ uq: uniqueIndex("progresso_uq").on(t.matriculaId, t.aulaId) }));

export const aulaComentarios = mysqlTable("aula_comentarios", {
  id: int("id").autoincrement().primaryKey(),
  aulaId: int("aulaId").notNull(),
  clienteId: int("clienteId").notNull(),
  texto: text("texto").notNull(),
  respostaAdmin: text("respostaAdmin"),
  status: mysqlEnum("status", ["pendente", "aprovado", "oculto"]).default("aprovado").notNull(),
  criadoEm: timestamp("criadoEm").defaultNow().notNull(),
  respostaEm: timestamp("respostaEm"),
});

/** Comunicados (férias etc.). */
export const comunicados = mysqlTable("comunicados", {
  id: int("id").autoincrement().primaryKey(),
  titulo: varchar("titulo", { length: 160 }).notNull(),
  mensagem: text("mensagem").notNull(),
  inicioEm: timestamp("inicioEm").notNull(),
  fimEm: timestamp("fimEm").notNull(),
  ativo: boolean("ativo").default(true).notNull(),
  versao: varchar("versao", { length: 32 }).notNull(),
  criadoEm: timestamp("criadoEm").defaultNow().notNull(),
});

export const comunicadoAceites = mysqlTable("comunicado_aceites", {
  id: int("id").autoincrement().primaryKey(),
  comunicadoId: int("comunicadoId").notNull(),
  clienteId: int("clienteId"),
  visitanteId: varchar("visitanteId", { length: 64 }),
  aceitoEm: timestamp("aceitoEm").defaultNow().notNull(),
}, t => ({ uq: uniqueIndex("comunicado_aceites_uq").on(t.comunicadoId, t.visitanteId) }));

/** OTP por WhatsApp. */
export const otpCodigos = mysqlTable("otp_codigos", {
  id: int("id").autoincrement().primaryKey(),
  whatsapp: varchar("whatsapp", { length: 20 }).notNull(),
  codigoHash: varchar("codigoHash", { length: 128 }).notNull(),
  finalidade: mysqlEnum("finalidade", ["cadastro", "login", "recuperacao", "confirmacao"]).notNull(),
  tentativas: int("tentativas").default(0).notNull(),
  expiraEm: timestamp("expiraEm").notNull(),
  ultimoEnvioEm: timestamp("ultimoEnvioEm").defaultNow().notNull(),
  usado: boolean("usado").default(false).notNull(),
  criadoEm: timestamp("criadoEm").defaultNow().notNull(),
}, t => ({ byWhats: index("otp_whats_idx").on(t.whatsapp) }));

/** Sessões da cliente no portal. */
export const sessoesCliente = mysqlTable("sessoes_cliente", {
  id: int("id").autoincrement().primaryKey(),
  token: varchar("token", { length: 80 }).notNull().unique(),
  clienteId: int("clienteId").notNull(),
  expiraEm: timestamp("expiraEm").notNull(),
  criadoEm: timestamp("criadoEm").defaultNow().notNull(),
});

/** Mensagens de WhatsApp (outbox / log). */
export const whatsappMensagens = mysqlTable("whatsapp_mensagens", {
  id: int("id").autoincrement().primaryKey(),
  clienteId: int("clienteId"),
  destinatario: varchar("destinatario", { length: 40 }).notNull(),
  destinoTipo: mysqlEnum("destinoTipo", ["cliente", "grupo", "administradora"]).default("cliente").notNull(),
  tipo: mysqlEnum("tipo", [
    "lembrete_24h", "lembrete_2h", "aniversario", "manutencao_d5", "manutencao_d0", "manutencao_d3",
    "pos_venda", "retencao", "lista_espera", "divulgacao_vagas", "saldo_expirando", "abertura_agenda",
    "recibo", "relatorio_diario", "aviso_faltas", "otp", "confirmacao", "manual", "link_inspiracoes", "sinal",
  ]).notNull(),
  conteudo: text("conteudo").notNull(),
  status: mysqlEnum("status", ["agendado", "enviado", "falhou", "cancelado"]).default("enviado").notNull(),
  provedor: varchar("provedor", { length: 40 }).default("outbox").notNull(),
  erro: varchar("erro", { length: 400 }),
  agendadoPara: timestamp("agendadoPara"),
  enviadoEm: timestamp("enviadoEm"),
  criadoEm: timestamp("criadoEm").defaultNow().notNull(),
}, t => ({ byCriado: index("whatsapp_data_idx").on(t.criadoEm) }));

/** Fila de automações (chave única por tipo + referência). */
export const automacaoDisparos = mysqlTable("automacao_disparos", {
  id: int("id").autoincrement().primaryKey(),
  tipo: varchar("tipo", { length: 40 }).notNull(),
  refTipo: varchar("refTipo", { length: 40 }).notNull(),
  refId: int("refId").notNull(),
  clienteId: int("clienteId"),
  agendadoPara: timestamp("agendadoPara").notNull(),
  status: mysqlEnum("status", ["agendado", "enviado", "cancelado", "falhou"]).default("agendado").notNull(),
  motivo: varchar("motivo", { length: 240 }),
  processadoEm: timestamp("processadoEm"),
  criadoEm: timestamp("criadoEm").defaultNow().notNull(),
}, t => ({ uq: uniqueIndex("automacao_uq").on(t.tipo, t.refTipo, t.refId) }));

/** Auditoria geral. */
export const auditoria = mysqlTable("auditoria", {
  id: int("id").autoincrement().primaryKey(),
  entidade: varchar("entidade", { length: 60 }).notNull(),
  entidadeId: int("entidadeId"),
  acao: varchar("acao", { length: 120 }).notNull(),
  detalhe: json("detalhe"),
  responsavel: varchar("responsavel", { length: 160 }),
  criadoEm: timestamp("criadoEm").defaultNow().notNull(),
});

/** Contador de sessões visitantes para deduplicação. */
export const visitantes = mysqlTable("visitantes", {
  id: int("id").autoincrement().primaryKey(),
  sessaoId: varchar("sessaoId", { length: 64 }).notNull().unique(),
  criadoEm: timestamp("criadoEm").defaultNow().notNull(),
});

/** Arquivos enviados (fotos, comprovantes, materiais). */
export const arquivos = mysqlTable("arquivos", {
  id: int("id").autoincrement().primaryKey(),
  chave: varchar("chave", { length: 400 }).notNull(),
  url: varchar("url", { length: 600 }),
  nome: varchar("nome", { length: 240 }).notNull(),
  mime: varchar("mime", { length: 120 }).notNull(),
  tamanho: int("tamanho").notNull(),
  donoClienteId: int("donoClienteId"),
  categoria: varchar("categoria", { length: 60 }).notNull(),
  privado: boolean("privado").notNull(),
  criadoEm: timestamp("criadoEm").defaultNow().notNull(),
});

/** Diretório interno de fornecedores, prestadores e assistência técnica. */
export const fornecedores = mysqlTable("fornecedores", {
  id: int("id").autoincrement().primaryKey(),
  nome: varchar("nome", { length: 180 }).notNull(),
  categoria: mysqlEnum("categoria", ["materiais", "manutencao_predial", "equipamentos", "descartaveis", "outros"]).default("materiais").notNull(),
  telefone: varchar("telefone", { length: 30 }),
  whatsapp: varchar("whatsapp", { length: 30 }),
  observacoes: text("observacoes"),
  ativo: boolean("ativo").default(true).notNull(),
  criadoEm: timestamp("criadoEm").defaultNow().notNull(),
  atualizadoEm: timestamp("atualizadoEm").defaultNow().onUpdateNow().notNull(),
}, t => ({ byCategoria: index("fornecedores_categoria_idx").on(t.categoria), byNome: index("fornecedores_nome_idx").on(t.nome) }));
export type Fornecedor = typeof fornecedores.$inferSelect;
