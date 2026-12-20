CREATE TABLE `estoque_lotes` (
  `id` int AUTO_INCREMENT NOT NULL,
  `itemId` int NOT NULL,
  `fornecedorId` int,
  `codigoLote` varchar(80),
  `validadeEm` date,
  `quantidadeInicial` int NOT NULL,
  `quantidadeRestante` int NOT NULL,
  `unidade` varchar(20) NOT NULL,
  `custoTotalCentavos` int NOT NULL DEFAULT 0,
  `status` enum('lacrado','aberto','esgotado','descartado') NOT NULL DEFAULT 'lacrado',
  `recebidoEm` date NOT NULL,
  `abertoEm` timestamp,
  `descartadoEm` timestamp,
  `observacoes` text,
  `criadoEm` timestamp NOT NULL DEFAULT (now()),
  CONSTRAINT `estoque_lotes_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `estoque_consumos` (
  `id` int AUTO_INCREMENT NOT NULL,
  `loteId` int NOT NULL,
  `itemId` int NOT NULL,
  `agendamentoId` int,
  `quantidade` int NOT NULL,
  `motivo` varchar(200) NOT NULL,
  `custoCentavos` int NOT NULL DEFAULT 0,
  `criadoEm` timestamp NOT NULL DEFAULT (now()),
  CONSTRAINT `estoque_consumos_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE INDEX `estoque_lotes_item_idx` ON `estoque_lotes` (`itemId`);
--> statement-breakpoint
CREATE INDEX `estoque_lotes_validade_idx` ON `estoque_lotes` (`validadeEm`);
--> statement-breakpoint
CREATE INDEX `estoque_consumos_lote_idx` ON `estoque_consumos` (`loteId`);
--> statement-breakpoint
CREATE INDEX `estoque_consumos_agendamento_idx` ON `estoque_consumos` (`agendamentoId`);
