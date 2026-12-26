# Inspirações com ficha técnica
Implementação isolada. Não aplicar a migração nem publicar o portal antes de testar em ambiente exclusivo de homologação.

## Cadastro
Em Álbum de inspirações, escolha/crie o álbum (Blindagem, Alongamento, Esmaltação em gel etc.), informe título/foto e marque os procedimentos que reproduzem o resultado. Para cada procedimento, selecione as quantidades já inclusas dos adicionais compatíveis. Marque como reparo somente os adicionais que representam reposições/reparos reais. Não marque um adicional como fixo e reparo ao mesmo tempo. Os preços são os do cadastro de serviços e reajustes, nunca um valor livre na descrição.
A mesma decoração pode ser vinculada a diferentes procedimentos, com preço e duração do procedimento principal correspondente. Não se alteram preços/durações de serviços já cadastrados.
Fotos antigas e agendamentos são preservados. Antes de liberar reservas pelas fotos antigas, Raquel deve configurar a ficha de cada foto: não é possível inferir adicionais ou quantidades de uma descrição livre. Fotos sem ficha permanecem visíveis e salváveis, sem botão de reserva ativo.

## Homologação e publicação
1. Verificar a versão mais recente da branch principal e os hashes das funções de banco.
2. Aplicar `supabase/patches/pintart-inspiration-technical-sheet.sql` somente ao ambiente de testes. A transação deve falhar integralmente se alguma função mudou.
3. Testar publicação de uma inspiração sintética com aplicação e manutenção, uma decoração fixa comum e uma reposição parametrizada. Verificar o retorno `variants` do RPC de inspirações. Confirmar consultas e solicitações válidas e rejeição da tentativa de remover decoração, alterar sua quantidade ou acrescentar opcional não previsto, além de disponibilidade com o tempo total. Testar reajustes por data, lista de espera/aceitação, bloqueio de sobreposição, histórico e recibos.
4. Executar `node --test tests/pintart-booking-flow.cjs tests/pintart-inspiration-sheet.cjs`. Testar ambos os portais reais em 320/390/768/1440 px com dados fictícios e verificar o fluxo de cadastro e edição via interface.
5. Apenas após aprovação e backup, aplicar a migração SQL autorizada ao banco Pintart, integrar a branch na main e validar o deploy Cloudflare Pages. Não criar cobrança/serviços pagos.

Por segurança, a migração é guardada pelos hashes das definições lidas do Supabase de produção; nenhuma foi editada remotamente nesta etapa. O novo helper privado mantém as verificações de acesso e o cálculo canônico existentes. Preços e durações oficiais vêm da consulta de horários; estimativa do cartão segue catálogo vigente, antes de reparos e personalizações por cliente. Em ofertas existentes, se a ficha for alterada e houver incompatibilidade, uma nova consulta se torna necessária.
