# Recuperação integral do Supabase da Pintart (plano gratuito)
 
Projeto de origem: Pintart (`wjxsjhylpnxxvrtbzkij`). Nunca execute uma importação ou reset nessa instância em operação. Este plano não autoriza apagar a origem, rotacionar chaves, contratar planos ou enviar dados de clientes.
 
## Preparação
- Gere o backup protegido v10 no administrativo e valide sua integridade com `scripts/pintart-backup-recover.cjs`, incluindo a recuperação local SQLite. Guarde o arquivo e a senha separadamente.
- A instância Free não disponibiliza backups gerenciados diários. Use a [orientação oficial de backup e restauração pela CLI](https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore) para obter os dumps privados de papéis, esquema e dados, mantendo a versão da CLI e a referência do projeto registradas. Use um diretório privado fora do repositório; não grave URL de conexão, senha ou dumps no Git.
- Exporte separadamente os objetos do Storage privado, com inventário de bucket, chave, tamanho e SHA-256. O dump SQL não contém os bytes do Storage; confira todos os objetos e respectivos metadados. Registre políticas, funções, triggers, grants, extensões, configuração Auth, SMTP, cron, Edge Functions e segredos a reinstalar via gerenciador autorizado, sem exportar credenciais em texto puro.
- Use a consulta `scripts/pintart-recovery-preflight.sql` imediatamente antes do backup e depois da restauração para comparar estrutura e inventário. A consulta não lê valores de clientes.
 
## Ensaio de recuperação
- O alvo deve ser uma instância **isolada**, sem DNS apontando para ela, com conta/free slot confirmado pelo titular ou stack Supabase local equivalente. Verifique referência de origem e destino; se forem iguais, aborte. Mantenha notificações, SMTP e cron de envio inativos nesse alvo; nenhum segredo de transporte real no ambiente de ensaio.
- Siga a ordem do guia oficial: papéis, esquema, dados, extensões/objetos gerenciados compatíveis; confira privilégios padrão, políticas RLS, funções SECURITY DEFINER, Auth, Storage e metadados específicos que o dump e o restore não incluem automaticamente. Não importe sessões antigas como acesso reutilizável; revise chaves/credenciais, MFA e redirecionamentos para o destino.
- Compare o inventário de esquema, as contagens da origem e destino obtidas em janela consistente e os hashes dos arquivos. Execute a recuperação offline SQLite como conferência independente e testes isolados de admin AAL1/AAL2, cliente X versus Y, agenda/conflitos, estoque, caixa, recibos e Storage.
- Reconfigure funções e segredos por procedimento oficial; valide por testes fictícios. Só habilite os automatismos e altere o domínio após homologação, confirmação do responsável e revisão de consentimentos. Preserve a origem até aceite formal; não migre clientes para um alvo ainda não validado.
 
## Limite
Validação de recuperação do backup de aplicação em SQLite já realizada com fixture sintética. Em 22/12/2026 UTC a origem está ACTIVE_HEALTHY, com 15 tabelas em pintart_core e 48 em pintart_private, todas com RLS; isso não substitui teste de restore. A recuperação integral em Supabase isolado ainda depende dos dumps privados, cópia integral do Storage quando houver objetos, configuração Auth e validação operacional de ponta a ponta. Foi criado ambiente gratuito autorizado e reconstruído o esquema, conforme registro abaixo.

## Comparação estrutural automatizada
Execute `scripts/pintart-recovery-manifest.sql` no SQL Editor da origem e no destino isolado, exportando o objeto JSON da coluna `inventory` (não a tabela inteira). Guarde os dois arquivos privadamente. Com Node.js:

```sh
node scripts/pintart-recovery-compare.cjs origem.json destino.json REF_ORIGEM REF_DESTINO
```

Use a referência de cada projeto conferida diretamente no painel; nunca use duas vezes a produção. O inventário v2 compara assinaturas de metadados de tabelas, colunas, constraints, índices, triggers, funções, permissões, políticas, extensões e views, incluindo hashes das definições SQL e expressões, além de contagens de Auth/Storage e cron. Nenhuma definição bruta sai da consulta. Compare dois inventários da mesma versão. O código 2 significa divergência ou cron ativo no alvo; código 1, entrada inválida. O resultado verde **não certifica recuperação integral**, pois não inclui registros, arquivos, senhas ou configuração de serviços, e os hashes não demonstram funcionamento. Mantenha cron inativo durante o ensaio e confira conteúdo e comportamento de forma independente.

## Homologação isolada — 22/12/2026
- Ambiente criado na organização exclusiva da Pintart após cotação de US$ 0/mês e autorização. Não houve alteração de domínio, conexão dos sites, envio externo ou cópia de dados reais. A referência do laboratório deve ser consultada no painel Supabase, não publicada neste repositório.
- Reconstrução a partir das 60 migrações disponíveis na revisão `503b8acc58ee4198819c322fcc5d7be620e855b1`, com bootstrap vazio e conta/fator **sintéticos sem senha nem segredo** para os testes de autorização SQL. O teste original de lembrete teve apenas o horário de amostra ajustado quando atravessava a meia-noite.
- As migrações de agendamento cron foram executadas sem os comandos de instalação dos jobs. A antiga proteção de transporte que acessa Vault/Brevo não foi reinstalada; o trabalhador antigo e o disparador Edge foram deixados inertes no laboratório. Não foram implantados Edge Functions ou chaves reais. Nunca habilite remetentes na homologação.
- Conferência com `pintart-recovery-manifest.sql`: 63 tabelas com RLS, 2 views, 550 colunas, 169 índices, 337 constraints, 10 triggers, 7 políticas e 167 funções em ambas as instâncias. Sete de nove grupos de metadados coincidiram; diferenças identificadas: volatilidade da função de e-mail desativada e extensão btree_gist adicional para o ensaio de migrações históricas. Nenhuma dessas verificações compara os corpos de funções, expressões de políticas ou conteúdo das tabelas.
- `tests/studio/recovery-postgres-fixture.sql`: TESTE APROVADO. Em transação revertida, valida negação de backup a não-admin e AAL1, cria cliente e atendimento fictícios, gera snapshot operacional, simula alteração de cadastro, recupera o payload original pelo fluxo relacional, e confirma a integridade sem manter os dados simulados. Não é restauração de dump PostgreSQL.
- No inventário do alvo: 0 registros de clientes, atendimentos, lançamentos e objetos do Storage, 0 cron ativos, transporte de e-mail desativado e provedor não configurado. A origem segue em operação. O ensaio **não constitui backup integral** nem valida as credenciais e o acesso de clientes reais. Antes de qualquer migração de produção, obter os dumps privados e ensaiar a recuperação em destino isolado com os procedimentos oficiais.


## Revalidação após lançamento oficial — 22/12/2026

- O inventário v2 foi executado em ambos os projetos. 63 tabelas (todas com RLS), 2 views, 553 colunas, 338 constraints, 169 índices, 10 triggers, 169 funções, 7 políticas. **8 de 10 grupos** coincidiram, agora incluindo as definições, não apenas contagens. A comparação individual de hashes confirmou diferença em apenas duas funções: `email_transport_tick` e `email_worker`, inertes por desenho no laboratório; a extensão adicional `btree_gist` é conhecida. Não copiar o transporte ativo nem habilitar cron no laboratório.
- `scripts/pintart-production-smoke.sql` passou na produção e homologação em transação somente leitura: consistência, RLS, ausência de grants de dados diretos e bloqueio a admin/backup sem autenticação. As métricas são agregadas; no laboratório não existem registros de clientes/atendimentos/financeiro.
- Fixtures de fila de espera, parcelas, recuperação de payload, projeção do relatório, solicitação de recibo e e-mail contábil passaram em homologação. As duas últimas simulam transportador pronto **dentro da transação revertida**, após guarda que exige ausência de clientes, cron e transporte ativo. Não são disparos reais.
- A origem permanece intocada (sem dados fictícios). A recuperação de um dump integral real continua exigindo cópias privadas, exportação de Auth/Storage e reconfiguração segura; não há prova de recuperação integral da empresa.

## Nova conferência após o relatório diário unificado — 22/12/2026

- Migração do PDF diário instalada na origem e na homologação isolada. Inventário v2: 64 tabelas/64 com RLS, 2 views, 557 colunas, 342 constraints, 170 índices, 10 triggers, 170 funções, 7 políticas e 1.386 grants verificados. Oito de dez grupos coincidem integralmente; diferenças mantidas exclusivamente nas funções `email_transport_tick` e `email_worker` (inertes no alvo) e na extensão btree_gist adicional do alvo.
- Na conferência, ambos os projetos tinham zero objetos no Storage. Homologação permanece vazia, cron inativo, remetentes desativados. A fixture do PDF utiliza rollback e não envia e-mails reais. A consulta de integridade em produção passou; dados do negócio preservados.
- Ainda não há dump privado da instância de origem restaurado: a comparação estrutural e recuperação do backup de aplicação não substituem o ensaio integral com Auth, metadados, configurações e arquivos. Não exportar senhas, segredos ou dados reais para o Git ou para o chat.
