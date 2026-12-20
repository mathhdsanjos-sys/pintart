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

## Etapa 4 — autenticador em dois fatores (TOTP, gratuito)

- Em **Configurações → Segurança da conta → Gerenciar autenticação em dois fatores**, escolha adicionar um aplicativo. Leia o QR code com um autenticador TOTP ou use a chave manual (conta baseada em tempo); confirme o código de seis dígitos para finalizar. Não compartilhe a chave, QR code ou códigos temporários.
- A habilitação é voluntária durante a homologação: uma ativação pendente não bloqueia o acesso. Voltar sem confirmar deixa uma ativação pendente, que pode ser removida na lista para reiniciar.
- Depois que qualquer fator for verificado pelo Supabase, a função privada de autorização exige o claim JWT assinado `aal2` no banco. A RLS e o gatilho que protegem `pintart_state` continuam exigindo a conta administrativa vinculada a UUID e e-mail confirmado. A sessão só carrega dados após o segundo fator; o adaptador troca os tokens pelos fornecidos pela verificação. Nenhum token, senha ou segredo fica persistido no navegador.
- É possível cadastrar mais de um aplicativo TOTP. Recomenda-se um segundo dispositivo ou a recuperação privada do próprio aplicativo autenticador. A remoção de fator verificado requer a sessão elevada e encerra a sessão local, exigindo novo login; remover o último fator desativa a exigência de MFA. Se perder todos os dispositivos, solicite procedimento administrativo de recuperação de identidade (não há recuperação autônoma nesta etapa). Outros tipos de segundo fator não são suportados neste painel.
- Migração remota registrada como `20261220040335_pintart_admin_totp_mfa.sql`. Testes SQL com reivindicações simuladas verificaram que a conta atual (sem fator confirmado na hora do teste) mantém o acesso e outro usuário não consegue ler o painel. A validação real de bloqueio AAL1 após ativação depende da configuração pessoal do autenticador. Os testes locais simulam o fluxo de Auth e checam que senha inicial não carrega dados antes de MFA, código inválido falha, verificação eleva a sessão, cadastro pendente não bloqueia e cancelamento/remoção encerram a sessão conforme o caso.
- O TOTP não exige plano Pro, SMS ou WhatsApp (https://supabase.com/docs/guides/auth/auth-mfa/totp). Não houve mudança de plano. O aviso de proteção contra senhas vazadas continua por ser recurso pago.

### Validação da ativação MFA

Após o titular ativar o autenticador, a consulta administrativa confirmou 1 fator TOTP verificado e 0 pendentes. O teste RLS no banco, com o UUID administrativo e claims simulados, confirmou zero linhas com `aal1` e uma linha autorizada com `aal2`. Nenhum segredo de MFA foi consultado.

## Etapa 5 — núcleo relacional privado (transição)

Migração remota `20261220041114_pintart_relational_core_projection.sql`, aplicada e validada no projeto exclusivo de homologação.

- Criadas oito tabelas operacionais tipadas no esquema privado `pintart_core`: clientes, fornecedores, estoque, serviços, reajustes de preços, agenda, movimentações de estoque e lançamentos financeiros, além da tabela de controle da versão sincronizada.
- IDs atuais preservados; oito chaves estrangeiras conectam agenda, clientes, serviços, revisão de preços, fornecedores, estoque, movimentos e financeiro. Datas, horários, quantidades, valores decimais e status têm tipos/constraints; o intervalo da agenda impede sobreposição no próprio PostgreSQL. Índices atendem aos relacionamentos e às consultas por data.
- A carga inicial preservou todos os dados existentes: versão 1, um serviço, zero registros nas outras sete coleções. A versão original e a versão relacional coincidem. Nenhuma atualização foi aplicada ao documento original durante o backfill.
- O documento JSON continua sendo a fonte canônica do painel nesta fase. Cada gravação autorizada passa pelas validações existentes e atualiza as tabelas na mesma transação. Apenas registros alterados são atualizados, e uma falha relacional aborta toda a gravação. O painel atual continua usando a mesma API e o bloqueio otimista. As tabelas estruturadas não podem receber gravações diretas do navegador.
- RLS ativada em todas as nove tabelas, sem políticas de acesso externo; privilégios de esquema, tabelas e funções revogados de `anon` e `authenticated`. O gatilho privado verifica a autorização MFA antes de sincronizar. Não foi criada API pública, nem acesso a clientes externas.
- A migração contém um teste transacional que simula uma gravação autenticada AAL2 com dados fictícios, confirma relações de atendimento/recebimento e compra/despesa, e testa rejeição de conflito de agenda, FK inválida, cliente duplicada e estoque negativo. O teste desfaz todos os registros fictícios e confirma a versão original. A verificação posterior confirmou 8 FKs, 1 restrição de exclusão, RLS sem grants externos e nenhum registro fictício persistido.
- A projeção cobre o núcleo operacional e deixa os demais atributos e módulos no JSON (ficha técnica, kits, configurações, conteúdo, cursos etc.). Não é ainda o corte definitivo para uma API relacional nativa. A duplicação dessa fase consome espaço adicional; acompanhar o limite de 500 MB do plano Free. A próxima etapa será consolidar as regras e operações relacionais no servidor, testar concorrência e preparar o portal isolado, antes de remover a fonte JSON. Nenhum plano pago foi contratado.
