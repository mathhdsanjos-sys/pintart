# Pintart — homologação Supabase

Novo painel isolado acessível em **/studio/index.html** na implantação de Preview da branch. O aplicativo original, as rotas e o deploy de produção não foram substituídos.

## Configuração

1. Use um projeto Supabase exclusivo para Pintart (não utilize o projeto da Mahda Motos).
2. Aplique a migração SQL em supabase/migrations/20261219235900_pintart_admin_preview.sql apenas nesse projeto.
3. Autorize uma conta em pintart_private.admins por e-mail normalizado e confirmado. A inserção deve ser feita por administrador do banco, fora do cliente.
4. Preencha somente a URL e a chave **publishable** em client/public/studio/config.js. A chave é pública por projeto; jamais inclua chave secreta/service role ou senha.
5. Confirme que a autenticação Supabase exige confirmação do e-mail. Configure URL do site e destinos de redirecionamento para a URL de homologação na Vercel. Crie a conta pelo primeiro acesso, confirme o e-mail e faça login.
6. Teste mudança de cadastro e reentrada para confirmar persistência entre sessões. Teste acesso com conta não autorizada e confirme bloqueio. Não use dados reais até validar o deploy.

## Segurança e limitações

- A versão começa com os cadastros vazios. Não importa a massa fictícia do protótipo.
- Sessão na memória, não há registros salvos no navegador. RLS, e-mail confirmado e autorização explícita no banco. Nenhuma chave privilegiada no frontend.
- A versão inicial persiste o estado administrativo em um documento JSON versionado no PostgreSQL, com bloqueio otimista contra sobrescrita e trilha de versões. Isso NÃO é ainda o modelo relacional completo do briefing; antes do uso comercial, normalizar dados de clientes/estoque/agenda e efetivar as regras críticas no servidor.
- Portal público: apenas prévia interna sem acesso público a clientes. OTP WhatsApp, automações, Pix, anexos, emissão fiscal, recuperação de senha e cursos completos ainda precisam de implementação. Nenhum disparo real.
- Cadastro de clientes e fechamento de atendimentos são fluxos administrativos de homologação. Não há migração automática de dados da antiga aplicação MySQL.
- Testes do adaptador de persistência: node --test tests/studio/cloud.test.cjs. A prova de integração real depende do projeto Supabase e do deploy Vercel.

## Etapa 2 — integridade operacional (20/12/2026)

- Migração aplicada ao projeto exclusivo da Pintart: `20261220034051_pintart_operational_integrity.sql`. A conta administrativa confirmada foi vinculada ao UUID de Auth, além do e-mail.
- Validação de coleções, IDs, clientes duplicados, estoque, agenda sem conflitos, recebimentos vinculados, movimentações e histórico imutável no PostgreSQL. A versão anterior fica em uma cópia privada, não acessível ao cliente. A migração preservou a versão 1 e o serviço de teste cadastrado. Essa cópia é somente a última versão anterior, não um backup histórico ou externo.
- Para concluir um atendimento, informe a forma real de pagamento; o recebimento, consumo, cashback e custo estimado são gravados em uma única atualização versionada. Fichas técnicas agregam IDs repetidos. Configure o insumo adicional e a quantidade por reparo antes de concluir atendimentos com reparos.
- Preços de agendamento respeitam a vigência programada; o preço registrado no agendamento é preservado. Registros vinculados não podem ser editados diretamente; estornos e ajustes financeiros formais ainda precisam ser implementados.
- As compras têm lançamento de caixa e movimentação de estoque vinculados. O custo continua estimado pelo último preço de embalagem; não é controle contábil por lote.
- Rode `node --test tests/studio/*.test.cjs` para as regras e o adaptador de persistência. Ainda é necessário testar a interface end-to-end de atendimento/compra em homologação.
- A modelagem ainda usa um estado JSON validado por regras do servidor; não equivale ao modelo relacional definitivo. Portal público, WhatsApp/OTP, confirmação de pagamento Pix, recuperação de senha e emissão fiscal ainda não estão implementados; não use dados reais até concluir revisão e testes.
- Para um projeto novo, crie/confirme primeiro o usuário antes de conceder administração: a tabela privada agora exige `user_id` da conta de Auth e e-mail confirmado.

- Cadastros públicos desativados no Supabase durante a homologação (a conta administrativa já foi confirmada). O botão de primeiro acesso só aparece se `registrationOpen: true` for configurado explicitamente, e exige reativação deliberada do cadastro no servidor. Alteração segura de senha foi habilitada. A prevenção de senhas vazadas depende de plano Pro; não houve contratação.


## Etapa 3 — cópia independente no plano gratuito

- Em **Configurações → Cópia de segurança**, gere um arquivo `.pintart` usando uma senha exclusiva com pelo menos 16 caracteres. A cópia lê diretamente a versão gravada no Supabase; se houver gravação pendente, aguarde. O arquivo é criptografado localmente com AES-256-GCM e PBKDF2-SHA256 (600.000 iterações, salt e IV aleatórios). Nenhuma senha ou chave de criptografia é enviada ao servidor, armazenada no navegador ou incluída no arquivo.
- Guarde cópias em um local privado separado do banco de dados (por exemplo, dispositivo ou armazenamento privado de sua escolha). Faça uma cópia após dias de atendimento e antes de alterações importantes. Guarde a senha em um gerenciador de senhas: não é possível recuperá-la pelo sistema.
- Use **Verificar arquivo** para confirmar senha e integridade, identificar a versão e visualizar a contagem de registros. A operação não restaura nem grava dados. Uma cópia de alterações locais em conflito é identificada como não sincronizada: deve ser revisada separadamente.
- Em uma indisponibilidade da plataforma, um operador autorizado pode recuperar o conteúdo offline com Node.js 20+ a partir de uma cópia deste repositório: `node scripts/pintart-backup-recover.cjs arquivo.pintart copia-recuperada.json`. A senha é digitada no terminal sem ser exibida. O JSON de saída é sensível, deve ficar em dispositivo privado e não deve ser publicado/commitado. O utilitário não sobrescreve um arquivo existente nem se conecta ao Supabase.
- Restauração é uma operação administrativa, planejada e validada em ambiente separado; jamais aplique o JSON diretamente por PATCH sobre os dados atuais ou desative as regras de integridade para restaurar. Confirme origem, versão, período e registros vinculados; faça uma cópia do banco atual antes de qualquer recuperação.
- Este é um backup manual do documento operacional, não um dump completo de PostgreSQL/Auth/Storage. Não contém contas de acesso, auditoria privada, arquivos externos ou esquema do banco; as migrações estão versionadas no GitHub. Ainda não há agendamento automático de cópias externas nem restauração completa testada. O plano do Supabase não foi alterado; a limitação de senhas vazadas permanece.
