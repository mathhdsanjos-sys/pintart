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
