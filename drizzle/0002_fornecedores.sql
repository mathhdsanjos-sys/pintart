CREATE TABLE `fornecedores` (
  `id` int AUTO_INCREMENT NOT NULL,
  `nome` varchar(180) NOT NULL,
  `categoria` enum('materiais','manutencao_predial','equipamentos','descartaveis','outros') NOT NULL DEFAULT 'materiais',
  `telefone` varchar(30),
  `whatsapp` varchar(30),
  `observacoes` text,
  `ativo` boolean NOT NULL DEFAULT true,
  `criadoEm` timestamp NOT NULL DEFAULT (now()),
  `atualizadoEm` timestamp NOT NULL DEFAULT (now()) ON UPDATE CURRENT_TIMESTAMP,
  CONSTRAINT `fornecedores_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE INDEX `fornecedores_categoria_idx` ON `fornecedores` (`categoria`);
--> statement-breakpoint
CREATE INDEX `fornecedores_nome_idx` ON `fornecedores` (`nome`);
