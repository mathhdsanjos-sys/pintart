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
Validação de recuperação do backup de aplicação em SQLite já realizada com fixture sintética. Em 22/12/2026 UTC a origem está ACTIVE_HEALTHY, com 15 tabelas em pintart_core e 48 em pintart_private, todas com RLS; isso não substitui teste de restore. A recuperação integral em Supabase isolado está pendente de ambiente autorizado, dumps e cópia privada integral do Storage.

## Comparação estrutural automatizada
Execute `scripts/pintart-recovery-manifest.sql` no SQL Editor da origem e no destino isolado, exportando o objeto JSON da coluna `inventory` (não a tabela inteira). Guarde os dois arquivos privadamente. Com Node.js:

```sh
node scripts/pintart-recovery-compare.cjs origem.json destino.json REF_ORIGEM REF_DESTINO
```

Use a referência de cada projeto conferida diretamente no painel; nunca use duas vezes a produção. O inventário compara assinaturas de metadados de tabelas, colunas, constraints, índices, triggers, funções, permissões, políticas e extensões, além de contagens de Auth/Storage e cron. O código 2 significa divergência ou cron ativo no alvo; código 1, entrada inválida. O resultado verde **não certifica recuperação integral**, pois não inclui corpos/expressões SQL, registros, arquivos, senhas ou configuração de serviços. Mantenha cron inativo durante o ensaio e confira conteúdo e comportamento de forma independente.
