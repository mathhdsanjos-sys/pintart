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
- [ ] Fila separada de novas clientes.
- [ ] Prioridade de manutenção.
- [ ] Meta de ocupação.
- [ ] Liberação automática ou manual.
- [ ] Notificações por lote e ordem de inscrição.

### Fase 4 — Financeiro profissional

- [ ] Regime de caixa e competência. (Prévia: caixa por data registrada e visão gerencial de serviços pela conclusão; competência contábil completa pendente.)
- [ ] Centros de custo.
- [ ] Taxas, reembolsos e descontos.
- [ ] Custos reais de materiais.
- [ ] Fechamento mensal. (Prévia: relatório mensal por mês com caixa, pendências e margem; bloqueio/auditoria de fechamento pendentes.)
- [ ] PDF, CSV e XLSX. (Prévia: CSV agregado e impressão/salvar como PDF pelo navegador; XLSX pendente.)
- [ ] Pacote de comprovantes.
- [ ] Envio ao contador.

### Fase 5 — Fiscal e tributário

- [ ] Configuração tributária.
- [ ] Monitoramento do limite do MEI.
- [ ] DAS e calendário fiscal.
- [ ] Simulador de regimes.
- [ ] Fator R.
- [ ] Prévia de impostos.
- [ ] Integração com emissor fiscal.
- [ ] NFS-e para cursos e serviços conforme configuração.
- [ ] XML, PDF e auditoria fiscal.

### Fase 6 — Diretório interno

- [ ] Fornecedores.
- [ ] Manutenção predial.
- [ ] Equipamentos.
- [ ] Descartáveis.
- [ ] WhatsApp direto.
- [ ] Busca e filtros.
- [ ] Controle restrito ao painel.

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
