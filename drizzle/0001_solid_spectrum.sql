CREATE TABLE `agendamentos` (
	`id` int AUTO_INCREMENT NOT NULL,
	`clienteId` int NOT NULL,
	`servicoId` int NOT NULL,
	`data` date NOT NULL,
	`horaInicio` varchar(5) NOT NULL,
	`duracaoMin` int NOT NULL,
	`precoBaseCentavos` int NOT NULL,
	`descontoCentavos` int NOT NULL DEFAULT 0,
	`custoExtraCentavos` int NOT NULL DEFAULT 0,
	`valorFinalCentavos` int NOT NULL,
	`formaPagamento` enum('pix','dinheiro','credito','debito','transferencia','nao_informado') NOT NULL DEFAULT 'nao_informado',
	`status` enum('pendente','confirmado','concluido','cancelado','faltou','reagendado') NOT NULL DEFAULT 'pendente',
	`origem` enum('online','manual','lista_espera','reparo') NOT NULL DEFAULT 'online',
	`inspiracaoId` int,
	`referenciaUrl` varchar(600),
	`sinalStatus` enum('nao_exigido','pendente','pago') NOT NULL DEFAULT 'nao_exigido',
	`sinalCentavos` int NOT NULL DEFAULT 0,
	`sinalExpiraEm` timestamp,
	`profissional` varchar(120),
	`corProduto` varchar(240),
	`observacoes` text,
	`aceiteReajusteId` int,
	`cancelamentoMotivo` varchar(240),
	`token` varchar(48) NOT NULL,
	`confirmadoEm` timestamp,
	`concluidoEm` timestamp,
	`criadoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `agendamentos_id` PRIMARY KEY(`id`),
	CONSTRAINT `agendamentos_token_unique` UNIQUE(`token`)
);
--> statement-breakpoint
CREATE TABLE `album_inspiracoes` (
	`id` int AUTO_INCREMENT NOT NULL,
	`titulo` varchar(160) NOT NULL,
	`pasta` enum('meu_trabalho','internet') NOT NULL DEFAULT 'meu_trabalho',
	`tecnica` varchar(80),
	`formato` varchar(80),
	`cor` varchar(80),
	`tags` json,
	`url` varchar(600) NOT NULL,
	`fonte` varchar(240),
	`visivel` boolean NOT NULL DEFAULT true,
	`ordem` int NOT NULL DEFAULT 0,
	`criadoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `album_inspiracoes_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `arquivos` (
	`id` int AUTO_INCREMENT NOT NULL,
	`chave` varchar(400) NOT NULL,
	`url` varchar(600),
	`nome` varchar(240) NOT NULL,
	`mime` varchar(120) NOT NULL,
	`tamanho` int NOT NULL,
	`donoClienteId` int,
	`categoria` varchar(60) NOT NULL,
	`privado` boolean NOT NULL,
	`criadoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `arquivos_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `auditoria` (
	`id` int AUTO_INCREMENT NOT NULL,
	`entidade` varchar(60) NOT NULL,
	`entidadeId` int,
	`acao` varchar(120) NOT NULL,
	`detalhe` json,
	`responsavel` varchar(160),
	`criadoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `auditoria_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `aula_comentarios` (
	`id` int AUTO_INCREMENT NOT NULL,
	`aulaId` int NOT NULL,
	`clienteId` int NOT NULL,
	`texto` text NOT NULL,
	`respostaAdmin` text,
	`status` enum('pendente','aprovado','oculto') NOT NULL DEFAULT 'aprovado',
	`criadoEm` timestamp NOT NULL DEFAULT (now()),
	`respostaEm` timestamp,
	CONSTRAINT `aula_comentarios_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `aula_progresso` (
	`id` int AUTO_INCREMENT NOT NULL,
	`matriculaId` int NOT NULL,
	`aulaId` int NOT NULL,
	`concluidoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `aula_progresso_id` PRIMARY KEY(`id`),
	CONSTRAINT `progresso_uq` UNIQUE(`matriculaId`,`aulaId`)
);
--> statement-breakpoint
CREATE TABLE `automacao_disparos` (
	`id` int AUTO_INCREMENT NOT NULL,
	`tipo` varchar(40) NOT NULL,
	`refTipo` varchar(40) NOT NULL,
	`refId` int NOT NULL,
	`clienteId` int,
	`agendadoPara` timestamp NOT NULL,
	`status` enum('agendado','enviado','cancelado','falhou') NOT NULL DEFAULT 'agendado',
	`motivo` varchar(240),
	`processadoEm` timestamp,
	`criadoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `automacao_disparos_id` PRIMARY KEY(`id`),
	CONSTRAINT `automacao_uq` UNIQUE(`tipo`,`refTipo`,`refId`)
);
--> statement-breakpoint
CREATE TABLE `categorias_servico` (
	`id` int AUTO_INCREMENT NOT NULL,
	`nome` varchar(120) NOT NULL,
	`ordem` int NOT NULL DEFAULT 0,
	`ativo` boolean NOT NULL DEFAULT true,
	CONSTRAINT `categorias_servico_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `clientes` (
	`id` int AUTO_INCREMENT NOT NULL,
	`nome` varchar(160) NOT NULL,
	`email` varchar(320),
	`whatsapp` varchar(20) NOT NULL,
	`nascimento` date,
	`duracaoPersonalizada` json,
	`consentLembretes` boolean NOT NULL DEFAULT true,
	`consentPromo` boolean NOT NULL DEFAULT true,
	`canalPreferido` enum('whatsapp','email','ambos') NOT NULL DEFAULT 'whatsapp',
	`bloqueioManual` boolean NOT NULL DEFAULT false,
	`ultimaManutencaoEm` date,
	`proximaManutencaoEm` date,
	`ultimoAtendimentoEm` timestamp,
	`totalAtendimentos` int NOT NULL DEFAULT 0,
	`indicadaPor` varchar(160),
	`observacoesInternas` text,
	`termoAceitoEm` timestamp,
	`termoVersao` varchar(32),
	`criadoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `clientes_id` PRIMARY KEY(`id`),
	CONSTRAINT `clientes_whatsapp_uq` UNIQUE(`whatsapp`),
	CONSTRAINT `clientes_email_uq` UNIQUE(`email`)
);
--> statement-breakpoint
CREATE TABLE `comunicado_aceites` (
	`id` int AUTO_INCREMENT NOT NULL,
	`comunicadoId` int NOT NULL,
	`clienteId` int,
	`visitanteId` varchar(64),
	`aceitoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `comunicado_aceites_id` PRIMARY KEY(`id`),
	CONSTRAINT `comunicado_aceites_uq` UNIQUE(`comunicadoId`,`visitanteId`)
);
--> statement-breakpoint
CREATE TABLE `comunicados` (
	`id` int AUTO_INCREMENT NOT NULL,
	`titulo` varchar(160) NOT NULL,
	`mensagem` text NOT NULL,
	`inicioEm` timestamp NOT NULL,
	`fimEm` timestamp NOT NULL,
	`ativo` boolean NOT NULL DEFAULT true,
	`versao` varchar(32) NOT NULL,
	`criadoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `comunicados_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `curso_aulas` (
	`id` int AUTO_INCREMENT NOT NULL,
	`moduloId` int NOT NULL,
	`titulo` varchar(160) NOT NULL,
	`videoUrl` varchar(800),
	`duracaoMin` int NOT NULL DEFAULT 0,
	`descricao` text,
	`obrigatoria` boolean NOT NULL DEFAULT true,
	`materialKey` varchar(400),
	`materialNome` varchar(200),
	`ordem` int NOT NULL DEFAULT 0,
	CONSTRAINT `curso_aulas_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `curso_modulos` (
	`id` int AUTO_INCREMENT NOT NULL,
	`cursoId` int NOT NULL,
	`titulo` varchar(160) NOT NULL,
	`ordem` int NOT NULL DEFAULT 0,
	CONSTRAINT `curso_modulos_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `cursos` (
	`id` int AUTO_INCREMENT NOT NULL,
	`titulo` varchar(160) NOT NULL,
	`descricao` text,
	`cargaHorariaH` int NOT NULL DEFAULT 0,
	`precoCentavos` int NOT NULL DEFAULT 0,
	`percentualCertificado` int NOT NULL DEFAULT 100,
	`grupoLink` varchar(600),
	`imagemUrl` varchar(600),
	`instrutora` varchar(120),
	`status` enum('publicado','rascunho') NOT NULL DEFAULT 'rascunho',
	`ordem` int NOT NULL DEFAULT 0,
	`criadoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `cursos_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `estoque_compras` (
	`id` int AUTO_INCREMENT NOT NULL,
	`itemId` int NOT NULL,
	`quantidade` int NOT NULL,
	`custoTotalCentavos` int NOT NULL,
	`fornecedor` varchar(160),
	`formaPagamento` enum('pix','dinheiro','credito','debito','transferencia','nao_informado') NOT NULL DEFAULT 'pix',
	`status` enum('pago','pendente') NOT NULL DEFAULT 'pago',
	`lancamentoId` int,
	`data` date NOT NULL,
	`criadoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `estoque_compras_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `estoque_itens` (
	`id` int AUTO_INCREMENT NOT NULL,
	`nome` varchar(160) NOT NULL,
	`categoria` varchar(120),
	`quantidade` int NOT NULL DEFAULT 0,
	`unidade` varchar(20) NOT NULL DEFAULT 'un',
	`estoqueMinimo` int NOT NULL DEFAULT 0,
	`ultimoCustoCentavos` int NOT NULL DEFAULT 0,
	`criadoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `estoque_itens_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `fichas_procedimento` (
	`id` int AUTO_INCREMENT NOT NULL,
	`agendamentoId` int,
	`clienteId` int NOT NULL,
	`tecnica` enum('mao_livre','molde_f1') NOT NULL DEFAULT 'mao_livre',
	`modelo` varchar(160),
	`produtos` text,
	`formato` varchar(80),
	`comprimento` varchar(80),
	`numeracaoEsq` json,
	`numeracaoDir` json,
	`unhas` json,
	`observacoes` text,
	`criadoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `fichas_procedimento_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `fidelidade_movimentos` (
	`id` int AUTO_INCREMENT NOT NULL,
	`clienteId` int NOT NULL,
	`agendamentoId` int,
	`tipo` enum('credito','resgate','ajuste','expiracao','bonus_manutencao','bonus_indicacao') NOT NULL,
	`valor` int NOT NULL,
	`motivo` varchar(240),
	`responsavel` varchar(160),
	`expiraEm` date,
	`criadoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `fidelidade_movimentos_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `financeiro_lancamentos` (
	`id` int AUTO_INCREMENT NOT NULL,
	`tipo` enum('entrada','saida') NOT NULL,
	`origem` enum('servico','curso','despesa_fixa','despesa_variavel','compra_material','outros') NOT NULL,
	`descricao` varchar(240) NOT NULL,
	`categoria` varchar(120),
	`clienteId` int,
	`agendamentoId` int,
	`compraId` int,
	`matriculaId` int,
	`valorBrutoCentavos` int NOT NULL,
	`descontoCentavos` int NOT NULL DEFAULT 0,
	`valorLiquidoCentavos` int NOT NULL,
	`formaPagamento` enum('pix','dinheiro','credito','debito','transferencia','nao_informado') NOT NULL DEFAULT 'nao_informado',
	`taxasCentavos` int NOT NULL DEFAULT 0,
	`status` enum('pago','pendente') NOT NULL DEFAULT 'pago',
	`data` date NOT NULL,
	`vencimento` date,
	`recorrente` boolean NOT NULL DEFAULT false,
	`comprovanteKey` varchar(400),
	`criadoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `financeiro_lancamentos_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `lista_espera` (
	`id` int AUTO_INCREMENT NOT NULL,
	`clienteId` int NOT NULL,
	`dataDesejada` date NOT NULL,
	`servicoId` int NOT NULL,
	`periodo` enum('manha','tarde','qualquer') NOT NULL DEFAULT 'qualquer',
	`status` enum('aguardando','notificada','confirmada','expirada','cancelada') NOT NULL DEFAULT 'aguardando',
	`agendamentoGarantiaId` int,
	`vagaHora` varchar(5),
	`token` varchar(48) NOT NULL,
	`notificadaEm` timestamp,
	`expiraEm` timestamp,
	`criadoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `lista_espera_id` PRIMARY KEY(`id`),
	CONSTRAINT `lista_espera_token_unique` UNIQUE(`token`)
);
--> statement-breakpoint
CREATE TABLE `matriculas` (
	`id` int AUTO_INCREMENT NOT NULL,
	`cursoId` int NOT NULL,
	`clienteId` int NOT NULL,
	`status` enum('pendente','ativa','cancelada') NOT NULL DEFAULT 'pendente',
	`precoPagoCentavos` int NOT NULL DEFAULT 0,
	`formaPagamento` enum('pix','dinheiro','credito','debito','transferencia','nao_informado') NOT NULL DEFAULT 'pix',
	`ultimaAulaId` int,
	`concluidoEm` timestamp,
	`certificadoCodigo` varchar(24),
	`criadoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `matriculas_id` PRIMARY KEY(`id`),
	CONSTRAINT `matriculas_uq` UNIQUE(`cursoId`,`clienteId`)
);
--> statement-breakpoint
CREATE TABLE `ocorrencias` (
	`id` int AUTO_INCREMENT NOT NULL,
	`clienteId` int NOT NULL,
	`agendamentoId` int,
	`tipo` enum('no_show','cancelamento_tardio','atraso','falta_justificada') NOT NULL,
	`ocorridoEm` timestamp NOT NULL DEFAULT (now()),
	`observacao` text,
	`multaCentavos` int NOT NULL DEFAULT 0,
	`statusMulta` enum('nao_aplicavel','pendente','paga','isentada') NOT NULL DEFAULT 'nao_aplicavel',
	`perdoada` boolean NOT NULL DEFAULT false,
	`responsavel` varchar(160),
	CONSTRAINT `ocorrencias_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `otp_codigos` (
	`id` int AUTO_INCREMENT NOT NULL,
	`whatsapp` varchar(20) NOT NULL,
	`codigoHash` varchar(128) NOT NULL,
	`finalidade` enum('cadastro','login','recuperacao','confirmacao') NOT NULL,
	`tentativas` int NOT NULL DEFAULT 0,
	`expiraEm` timestamp NOT NULL,
	`ultimoEnvioEm` timestamp NOT NULL DEFAULT (now()),
	`usado` boolean NOT NULL DEFAULT false,
	`criadoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `otp_codigos_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `precos_reajustes` (
	`id` int AUTO_INCREMENT NOT NULL,
	`nome` varchar(160) NOT NULL,
	`vigenciaEm` timestamp NOT NULL,
	`tabela` json NOT NULL,
	`status` enum('programado','aplicado','cancelado') NOT NULL DEFAULT 'programado',
	`aplicadoEm` timestamp,
	`criadoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `precos_reajustes_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `reajuste_aceites` (
	`id` int AUTO_INCREMENT NOT NULL,
	`reajusteId` int NOT NULL,
	`clienteId` int NOT NULL,
	`aceitoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `reajuste_aceites_id` PRIMARY KEY(`id`),
	CONSTRAINT `reajuste_aceites_uq` UNIQUE(`reajusteId`,`clienteId`)
);
--> statement-breakpoint
CREATE TABLE `reparos` (
	`id` int AUTO_INCREMENT NOT NULL,
	`agendamentoId` int NOT NULL,
	`clienteId` int NOT NULL,
	`quantidadeUnhas` int NOT NULL,
	`dor` boolean NOT NULL DEFAULT false,
	`descolamento` boolean NOT NULL DEFAULT false,
	`fotoKey` varchar(400),
	`minutosExtra` int NOT NULL,
	`custoExtraCentavos` int NOT NULL,
	`status` enum('pendente','encaixado','remarcado','recusado') NOT NULL DEFAULT 'pendente',
	`observacao` text,
	`criadoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `reparos_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `servico_fotos` (
	`id` int AUTO_INCREMENT NOT NULL,
	`servicoId` int NOT NULL,
	`urlAntes` varchar(600) NOT NULL,
	`urlDepois` varchar(600) NOT NULL,
	`legenda` varchar(240),
	`capa` boolean NOT NULL DEFAULT false,
	`visivel` boolean NOT NULL DEFAULT true,
	`criadoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `servico_fotos_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `servico_videos` (
	`id` int AUTO_INCREMENT NOT NULL,
	`categoriaId` int,
	`servicoId` int,
	`titulo` varchar(160) NOT NULL,
	`url` varchar(600) NOT NULL,
	`capaUrl` varchar(600),
	`descricao` varchar(400),
	`ordem` int NOT NULL DEFAULT 0,
	`ativo` boolean NOT NULL DEFAULT true,
	CONSTRAINT `servico_videos_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `servicos` (
	`id` int AUTO_INCREMENT NOT NULL,
	`categoriaId` int NOT NULL,
	`nome` varchar(160) NOT NULL,
	`descricao` text,
	`precoCentavos` int NOT NULL,
	`duracaoMin` int NOT NULL,
	`prazoManutencaoDias` int,
	`prazoMaximoDias` int,
	`servicoSubstitutoId` int,
	`ehManutencao` boolean NOT NULL DEFAULT false,
	`isentoReinicio` boolean NOT NULL DEFAULT false,
	`prazoMaximoSecundarioDias` int,
	`tagAplicacao` boolean NOT NULL DEFAULT false,
	`ordem` int NOT NULL DEFAULT 0,
	`status` enum('ativo','rascunho','oculto') NOT NULL DEFAULT 'ativo',
	CONSTRAINT `servicos_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `sessoes_cliente` (
	`id` int AUTO_INCREMENT NOT NULL,
	`token` varchar(80) NOT NULL,
	`clienteId` int NOT NULL,
	`expiraEm` timestamp NOT NULL,
	`criadoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `sessoes_cliente_id` PRIMARY KEY(`id`),
	CONSTRAINT `sessoes_cliente_token_unique` UNIQUE(`token`)
);
--> statement-breakpoint
CREATE TABLE `settings` (
	`key` varchar(64) NOT NULL,
	`value` json NOT NULL,
	`updatedAt` timestamp NOT NULL DEFAULT (now()) ON UPDATE CURRENT_TIMESTAMP,
	CONSTRAINT `settings_key` PRIMARY KEY(`key`)
);
--> statement-breakpoint
CREATE TABLE `termo_aceites` (
	`id` int AUTO_INCREMENT NOT NULL,
	`clienteId` int NOT NULL,
	`versao` varchar(32) NOT NULL,
	`respostas` json NOT NULL,
	`aceitoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `termo_aceites_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `timeline_eventos` (
	`id` int AUTO_INCREMENT NOT NULL,
	`clienteId` int NOT NULL,
	`agendamentoId` int,
	`tipo` enum('atendimento','falta','cancelamento','mensagem','fidelidade','cadastro','ficha','reparo','alerta','lista_espera') NOT NULL,
	`titulo` varchar(200) NOT NULL,
	`descricao` text,
	`corProduto` varchar(240),
	`profissional` varchar(120),
	`interno` boolean NOT NULL DEFAULT false,
	`ocorridoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `timeline_eventos_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `visitantes` (
	`id` int AUTO_INCREMENT NOT NULL,
	`sessaoId` varchar(64) NOT NULL,
	`criadoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `visitantes_id` PRIMARY KEY(`id`),
	CONSTRAINT `visitantes_sessaoId_unique` UNIQUE(`sessaoId`)
);
--> statement-breakpoint
CREATE TABLE `vitrine_categorias` (
	`id` int AUTO_INCREMENT NOT NULL,
	`nome` varchar(120) NOT NULL,
	`ordem` int NOT NULL DEFAULT 0,
	`ativo` boolean NOT NULL DEFAULT true,
	CONSTRAINT `vitrine_categorias_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `vitrine_eventos` (
	`id` int AUTO_INCREMENT NOT NULL,
	`tipo` enum('view_vitrine','view_produto','click') NOT NULL,
	`produtoId` int,
	`categoriaId` int,
	`origem` varchar(40) NOT NULL DEFAULT 'direto',
	`sessaoId` varchar(64),
	`criadoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `vitrine_eventos_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `vitrine_produtos` (
	`id` int AUTO_INCREMENT NOT NULL,
	`categoriaId` int NOT NULL,
	`nome` varchar(160) NOT NULL,
	`descricao` varchar(400),
	`comentario` varchar(400),
	`link` varchar(800) NOT NULL,
	`imagemUrl` varchar(600),
	`precoCentavos` int,
	`destaque` boolean NOT NULL DEFAULT false,
	`status` enum('ativo','rascunho') NOT NULL DEFAULT 'ativo',
	`ordem` int NOT NULL DEFAULT 0,
	`criadoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `vitrine_produtos_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `whatsapp_mensagens` (
	`id` int AUTO_INCREMENT NOT NULL,
	`clienteId` int,
	`destinatario` varchar(40) NOT NULL,
	`destinoTipo` enum('cliente','grupo','administradora') NOT NULL DEFAULT 'cliente',
	`tipo` enum('lembrete_24h','lembrete_2h','aniversario','manutencao_d5','manutencao_d0','manutencao_d3','pos_venda','retencao','lista_espera','divulgacao_vagas','saldo_expirando','abertura_agenda','recibo','relatorio_diario','aviso_faltas','otp','confirmacao','manual','link_inspiracoes','sinal') NOT NULL,
	`conteudo` text NOT NULL,
	`status` enum('agendado','enviado','falhou','cancelado') NOT NULL DEFAULT 'enviado',
	`provedor` varchar(40) NOT NULL DEFAULT 'outbox',
	`erro` varchar(400),
	`agendadoPara` timestamp,
	`enviadoEm` timestamp,
	`criadoEm` timestamp NOT NULL DEFAULT (now()),
	CONSTRAINT `whatsapp_mensagens_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE INDEX `agendamentos_data_idx` ON `agendamentos` (`data`);--> statement-breakpoint
CREATE INDEX `agendamentos_cliente_idx` ON `agendamentos` (`clienteId`);--> statement-breakpoint
CREATE INDEX `fidelidade_cliente_idx` ON `fidelidade_movimentos` (`clienteId`);--> statement-breakpoint
CREATE INDEX `financeiro_data_idx` ON `financeiro_lancamentos` (`data`);--> statement-breakpoint
CREATE INDEX `ocorrencias_cliente_idx` ON `ocorrencias` (`clienteId`);--> statement-breakpoint
CREATE INDEX `otp_whats_idx` ON `otp_codigos` (`whatsapp`);--> statement-breakpoint
CREATE INDEX `timeline_cliente_idx` ON `timeline_eventos` (`clienteId`);--> statement-breakpoint
CREATE INDEX `vitrine_eventos_data_idx` ON `vitrine_eventos` (`criadoEm`);--> statement-breakpoint
CREATE INDEX `whatsapp_data_idx` ON `whatsapp_mensagens` (`criadoEm`);