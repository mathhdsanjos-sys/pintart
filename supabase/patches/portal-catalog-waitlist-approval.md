# Catálogo, fila de espera e aprovação por serviço
Mudanças aditivas; nenhum cadastro existente é apagado. Serviços sem `approvalMode` continuam em aprovação manual. Raquel decide a regra, a descrição e os exemplos de cada procedimento; o preço vem do serviço e é revalidado para a data da reserva.

## Implantação coordenada (não publicar a interface isoladamente)
1. Conferir definições do banco Pintart alvo, salvar o estado/versionamento e confirmar que a restauração está disponível. Aplicar a migração transacional exclusivamente na homologação autorizada.
2. Testar as funções com usuários de teste: acesso de cliente por CPF e data de nascimento (validação de e-mail somente no primeiro acesso); catálogo; vínculo/valor/inspiração; cadastro impedindo vínculos inválidos; fila com múltiplas datas; oferta em data alternativa; rejeição de oferta vencida ou alterada; confirmação automática apenas no modo permitido, com revalidação de sinal, no-show e concorrência. Verificar a integridade e a versão das tabelas, solicitações, notificações e agenda.
3. Rodar a prova de interface com Chromium e Playwright: `PINTART_SOURCE=client/public/studio node tests/pintart-portal-ui.cjs`.
4. Somente com os testes aprovados e autorização de produção, aplicar o SQL na Pintart oficial, publicar a versão correspondente no Netlify e testar ambos os portais. Não mexer em Mahda ou Lord Team.
5. Para reverter, suspender o tráfego da versão nova, resolver ofertas ativas em data alternativa, aplicar a restauração de funções e republicar o frontend anterior. As colunas aditivas e os agendamentos já confirmados permanecem. Não apagar histórico.

O teste de navegador usa apenas dados fictícios e RPCs simuladas; não substitui testes reais no banco de homologação.

## Registro de homologação
Em 24/12/2026: migração inicial aplicada em ambiente isolado; corrigida a tentativa de chamar o subsistema Pix, reservado à administração. SQL de regressão com fixtures fictícios e rollback executado com sucesso (ver `tests/pintart-portal-homologation.sql`); confirmou integridade, catálogo, vínculo, regras de faltas, aprovação de cliente nova e retornante, concorrência e prazo, data e valor da oferta. `node --check` e os testes `pintart-portal-logic.cjs` e `pintart-portal-events.cjs` com `PINTART_SOURCE=client/public/studio` passaram. O Chromium local não está disponível, portanto o smoke test Playwright ainda não foi executado. Não publicar a interface sem o SQL atualizado em produção.
