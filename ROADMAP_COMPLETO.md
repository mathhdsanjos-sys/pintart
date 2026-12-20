# Pintart — Plano completo de evolução

Este documento organiza a implementação integral do briefing da plataforma.

## Status atual

- Portal público e painel administrativo: implementados.
- Cadastro, OTP, termo, consentimentos e duplicidade: implementados.
- Agenda, manutenção, reajustes, lista de espera e automações: implementados no MVP.
- Vitrine, métricas, cursos, ficha, fidelidade e financeiro básico: implementados.
- Rota de clique rastreável da vitrine: implementada.
- Lista de espera sequencial por compatibilidade de duração: implementada.
- TypeScript: aprovado.
- Testes: 150 aprovados.
- Build de produção: aprovado.

## Fases de implementação

### Fase 1 — Operação e integrações

- [ ] Configurar provedor real de WhatsApp.
- [ ] Validar OTP e templates reais.
- [ ] Validar confirmação, cancelamento e reagendamento.
- [ ] Completar cascata da lista de espera e recusa explícita.
- [ ] Validar upload privado e fotos de reparo.
- [ ] Validar certificado com nome real da aluna.

### Fase 2 — Estoque profissional e custos

- [x] Lotes e unidades físicas. (Prévia Supabase: controle individual.)
- [x] Status lacrado, aberto, esgotado e descartado. (Prévia Supabase.)
- [x] Validade e fornecedor. (Prévia Supabase: alerta e bloqueio de consumo vencido.)
- [x] Ficha técnica de consumo por serviço. (Prévia Supabase.)
- [x] Baixa automática por atendimento. (Prévia Supabase: unidade rastreada quando controle ativo.)
- [x] Consumo adicional de reparos. (Prévia Supabase.)
- [x] Custo por atendimento e cliente. (Prévia Supabase: custo de aquisição por embalagem rastreada.)
- [x] Margem gerencial por serviço. (Após desconto e material; despesas fixas e tributos à parte.)
- [x] Autonomia projetada. (Prévia Supabase: exclui materiais vencidos.)
- [x] Lista sugerida de compras. (Prévia Supabase: sem pedido automático a fornecedor.)
- [x] Kit de descartáveis. (Prévia Supabase.)

### Fase 3 — Clientes novas e prioridade

- [ ] Link público para novas clientes.
- [x] Fila separada de novas clientes. (Prévia Supabase: contas convidadas.)
- [x] Prioridade de recorrentes. (Prévia: baseada em conclusão; não restringe a tipo de manutenção.)
- [x] Meta de ocupação. (Prévia: capacidade diária e indicadores semanais.)
- [x] Liberação automática ou manual. (Meta/prazo ou desativar preferência.)
- [ ] Notificações por lote e ordem de inscrição.

### Fase 4 — Financeiro profissional

- [ ] Regime de caixa e competência. (Prévia: caixa por data registrada e visão gerencial de serviços pela conclusão; competência contábil completa pendente.)
- [x] Centros de custo. (Prévia: opções predefinidas e classificação das origens vinculadas.)
- [x] Taxas, reembolsos e descontos. (Prévia: ajustes pagos vinculados e cashback; reversão de ajuste pendente.)
- [x] Custos reais de materiais. (Prévia: custo por embalagem rastreada.)
- [x] Fechamento mensal. (Prévia: passado, com bloqueio no banco e reabertura auditada; gerencial.)
- [x] PDF, CSV e XLSX. (Prévia: impressão/salvar como PDF pelo navegador, CSV agregado e XLSX em seis abas.)
- [ ] Pacote de comprovantes. (Prévia: referência textual em lançamentos manuais e ajustes; anexos pendentes.)
- [ ] Envio ao contador. (Exportação manual disponível; envio automático pendente.)

### Fase 5 — Fiscal e tributário

- [x] Configuração tributária. (controle gerencial, parâmetros confirmados manualmente; etapa 15)
- [x] Monitoramento do limite do MEI. (controle gerencial, parâmetros confirmados manualmente; etapa 15)
- [x] DAS e calendário fiscal. (controle gerencial, parâmetros confirmados manualmente; etapa 15)
- [x] Simulador de regimes. (controle gerencial, parâmetros confirmados manualmente; etapa 15)
- [x] Fator R. (controle gerencial, parâmetros confirmados manualmente; etapa 15)
- [x] Prévia de impostos. (controle gerencial, parâmetros confirmados manualmente; etapa 15)
- [ ] Integração com emissor fiscal.
- [ ] NFS-e para cursos e serviços conforme configuração. (checklist manual de serviços implementado; emissão pendente)
- [ ] XML, PDF e auditoria fiscal.

### Fase 6 — Diretório interno

- [x] Cotações comparáveis com frete, por insumo e fornecedor. (etapa 16)
- [x] Vínculo da compra realizada ao fornecedor efetivo e histórico. (etapa 16)

- [x] Fornecedores. (etapa 16)
- [x] Manutenção predial. (etapa 16)
- [x] Equipamentos. (etapa 16)
- [x] Descartáveis. (etapa 16)
- [x] WhatsApp direto. (etapa 16)
- [x] Busca e filtros. (etapa 16)
- [x] Controle restrito ao painel. (etapa 16)

## Decisões técnicas

O projeto continuará inicialmente na arquitetura atual para preservar o que já está funcionando. Uma eventual migração para Supabase, Vercel e GitHub será feita somente depois do fechamento funcional do produto e com plano separado de migração de banco, autenticação, storage, cron e testes.

## Dados reais necessários para ativação

- catálogo, preços e duração;
- política de sinal e cancelamento;
- identidade visual;
- provedor e credenciais do WhatsApp;
- dados empresariais e fiscais;
- provedor de emissão fiscal;
- fornecedores e custos de materiais.

### Fase 7 — Preparação da operação (homologação Supabase)

- [x] Checklist de perfil, horário, serviços e estado da abertura.
- [x] Liberação explícita de conta por cliente, revogação e auditoria no banco.
- [x] Testes automatizados de segregação e regressão dos módulos.
- [ ] Validar redirecionamento, envio e recepção de convite externo e recuperação de senha.
- [ ] Conferir catálogo, preços, horários, políticas e dados de contato reais.
- [ ] Testar fluxo autenticado real: Raquel com MFA lembrado, cliente piloto, reserva e aprovação, alterações e cancelamento.
- [ ] Confirmar procedimentos de backup e restauração, incluindo vínculos e eventos privados.
- [ ] Abrir agenda somente após piloto e validação da administradora; avaliar publicação definitiva separadamente.

### Fase 8 — Continuidade operacional

- [x] Exportação criptografada dos dados de gestão e nove coleções privadas (etapa 18).
- [x] Verificação local de arquivo, inventário e comparação com banco sem escrita.
- [x] Procedimento documentado de contingência e separação das credenciais Auth.
- [ ] Gerar e verificar a primeira cópia real em armazenamento privado da administradora.
- [ ] Testar restauração real em projeto separado e documentar migração/revinculação Auth.
- [ ] Configurar remetente e SMTP personalizado gratuito; validar convite e recuperação com conta piloto.
