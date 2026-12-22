# Fila de espera manual e projeções financeiras (22/12/2026)
 
## Fila de espera
- Agenda > Lista de espera e Solicitações do portal consultam a mesma fila online de Supabase. Inscrições internas antigas permanecem separadas e preservadas.
- A cliente seleciona até 12 intenções na mesma data (ou um período), sem reserva automática. A profissional seleciona as opções disponíveis, com preço e duração revalidados no servidor. Ofertas anteriores continuam válidas até expirar.
- A cliente escolhe um único horário dentre os oferecidos. É criada a solicitação convencional, que Raquel confirma na agenda. Essa última aprovação mantém o escritor relacional administrativo protegido por AAL2 e as regras de sinal. As ofertas não são bloqueios definitivos e a disponibilidade é verificada novamente.
- As ofertas expiram no prazo configurado; a inscrição retorna para tratativa enquanto a data estiver válida. O worker não cria novas ofertas sem ação da profissional.
- Sem mudança de plano ou contratação. Não foram realizadas reservas ou compras fictícias no ambiente real.

## Financeiro
- Cartão e parcelas: apelido do cartão (nenhum dado do cartão), valor total, data da compra, primeiro vencimento, 1–48 parcelas. Distribuição exata de centavos e último dia do mês quando necessário. Uma saída a pagar por parcela; não há débito extra na data da compra. Baixa individual com data efetiva e comprovante opcional.
- Projeções: 3, 6, 12 ou 24 meses, saldo inicial, caixa efetivo, compromissos não pagos, despesas fixas, parcelas, despesas eventuais e valor estimado dos atendimentos confirmados. Não repete contas fixas com lançamento nem sinais recebidos. Pendências anteriores ao intervalo não compõem o resultado projetado; aparecem na lista de vencidos.
- Não é conciliação automática da fatura bancária; entradas e pagamentos são registrados manualmente.
- O teste SQL isolado testa todo o percurso da fila e persistência das parcelas no armazenamento relacional. Realiza rollback e exige ausência de dados de cliente e transportes ativos.
