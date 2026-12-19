# Pintart — Requisitos

Fonte: briefing "Ideias Pintart plataforma" (Google Docs) + pedido "crie uma nova plataforma usando essas ideias".

## Atores
- **Raquel (administradora)** — entra pelo login Manus; role `admin`.
- **Cliente** — entra no portal com WhatsApp + código OTP; sessão própria.
- **Visitante** — navega álbum/vitrine e pode agendar (cadastro obrigatório ao finalizar).

## 1. Arquitetura e estrutura visual
- Painel admin: barra lateral fixa, logo clicável → Perfil da Empresa, rodapé com versão, cards, botões de ação rápida no topo.
- Portal público: mobile-first, barra inferior fixa, navegação por abas.

## 2. Cadastro obrigatório e bloqueio de duplicatas
- Campos: nome completo, nascimento, WhatsApp (normalizado E.164 `+55DDNÚMERO`) validado por OTP, e-mail (formato).
- WhatsApp e e-mail únicos; se já existir → fluxo de acesso por OTP.
- Termo de compromisso com checklist individual por tópico (configurável); finalizar bloqueado até marcar todos; registra data/hora, versão e confirmação por tópico.
- Duração personalizada por serviço no perfil da cliente; o agendamento usa essa duração no lugar da padrão.
- Consentimentos separados: lembretes e mensagens promocionais.
- No show: contador e histórico (no show, cancelamento tardio, falta justificada, atraso); admin marca com observação.
- Regra automática: limite de ocorrências em período configurável → sinal obrigatório, bloqueio do agendamento online (direciona para WhatsApp) ou alerta interno.
- Aviso preventivo ao atingir o penúltimo limite (mensagem + alerta no perfil).
- Perdão/isenção manual com log de auditoria.

## 3. Lembretes e aniversários
- Card "aniversariantes do dia e próximos 7 dias" na Visão Geral.
- Mensagem de aniversário diária com cupom configurável; log evita duplicidade no ano; respeita consentimento promocional.

## 4. Prazo de manutenção e régua
- `prazoManutencaoDias` por serviço; ao concluir define `proximaManutencaoEm = data + prazo`.
- Régua: D-5 lembrete, D0 aviso de agenda, D+3 follow-up. Sinal via Pix com expiração.
- `prazoMaximoDias` por serviço + serviço substituto sugerido com preço próprio; bloqueio com aviso ao exceder.
- Contagem exclusiva pela última "Manutenção" (flag `ehManutencao`); serviços com `isentoReinicio` (troca de cor/esmaltação) não reiniciam a contagem; limite próprio `prazoMaximoSecundarioDias` (ex.: D+14).
- Painel "Manutenções próximas / atrasadas".

## 5. Automação bidirecional WhatsApp
- Lembretes 24h e 2h antes com opções Confirmar / Reagendar / Cancelar / Unha quebrou (página de resposta rápida por token).
- Fluxo unha quebrada: quantidade, dor/descolamento, foto; cálculo +10 min/unha e custo extra; valida se cabe; oferece remarcação; atualiza valor do agendamento.
- Divulgação automática de horários vagos para grupo/lista: rotina programada, mínimo de horários livres para disparar, template, ativação; provedor compatível com grupos (Evolution/Z-API) ou lista — selecionável, padrão outbox.

## 6. Álbum de inspirações
- Galeria mobile-first, filtros técnica/formato/cor/tags; subpastas "Unhas feitas por mim" e "Inspirações da internet".
- "Quero essa inspiração" inicia o agendamento com a referência; após confirmar, envia link do álbum para escolher/anexar referência.

## 7. Otimização de agenda
- Dias de atendimento configuráveis (seg/qua/qui por padrão).
- Horários que formam blocos contínuos são recomendados (selo "Horário recomendado").
- Liberação progressiva de datas futuras (datas mais distantes só destacam/abrem após preenchimento mínimo dos dias próximos).
- Exceção: atendimento manual via WhatsApp.

## 8. Lista de espera
- Por data, com serviço e período (manhã/tarde/qualquer).
- Pode ter "horário de garantia" (agendamento existente intacto).
- Ao cancelar/liberar vaga → notifica próximas da fila com link para confirmar dentro de janela configurável (30–60 min).
- Confirmar → troca inteligente: cancela o agendamento de garantia e libera a vaga anterior (aciona fila).
- Admin: visão por data, status, indicador de garantia, regras.

## 9. Reajuste de preços e aviso prévio
- Programar nova tabela com data/hora de vigência; virada automática; histórico preservado.
- Aviso nas confirmações/lembretes antes da virada; ciência obrigatória ("Li e estou ciente da nova tabela a partir de…") registrada.
- Admin: editar/cancelar antes da virada; status das ciências.

## 10. Vitrine de afiliados
- Aba pública de loja mobile-first com cards (foto, nome, descrição/dica, botão para link externo).
- Categorias manuais (criar, editar, reordenar, ativar, excluir).
- Produtos: nome, categoria, link, imagem, comentário, preço referencial, status ativo/rascunho, destaque "Indicação da Raquel".
- Categorias vazias ou vitrine sem itens ficam ocultas automaticamente; chave geral de exibição.

## 11. Métricas da vitrine
- Visualizações e cliques (produto, categoria, data/hora, origem whatsapp/instagram/direto), deduplicação básica por sessão.
- Redirecionamento rastreável `/r/:id`.
- Painel: visualizações, cliques, CTR; ranking de produtos e categorias; filtros hoje/7/30 dias/personalizado; exportação CSV.

## 12. Área de membros (cursos)
- Cursos → módulos → aulas em vídeo (YouTube/Vimeo/hospedagem).
- "Marcar como concluída", progresso por módulo e curso, retomada da última aula.
- Certificado automático (PDF) ao atingir percentual configurado, com código único de validação.
- Comentários por aula com resposta destacada da instrutora e moderação.
- Materiais para download (privados) e botão fixo para o grupo de suporte.
- Admin: cadastro/ordenação, materiais, carga horária, liberação de acesso, moderação.

## 13. Financeiro, fluxo de caixa e estoque
- Entrada automática ao concluir agendamento (e ao confirmar venda de curso), com data/hora, origem, cliente, valor bruto, desconto, líquido, forma de pagamento, taxas, status pago/pendente. Exportação CSV.
- Despesas avulsas/recorrentes com categoria, descrição, valor, vencimento, forma de pagamento, status e comprovante.
- Estoque: nome, categoria, quantidade, unidade, mínimo (alerta), último custo. Compra de material → entrada no estoque + saída no financeiro (sem lançamento duplo).
- Painel: entradas, saídas, lucro, ticket médio, saldo; filtros por período, tipo, origem, forma de pagamento; CSV.
- Recibo individual (fim do dia) e relatório diário consolidado para a administradora, com log de entregas e reenvio.

## 14. Ficha de procedimento e anamnese
- Vinculada ao cliente/atendimento; técnica Mão Livre ou Molde F1, produtos, formato, comprimento.
- Numeração por dedo (mão esquerda/direita).
- Mapa das 10 unhas com status (íntegra, extensor, reparada, quebrada, recuperação) e registro de reparos (tipo, motivo, data, foto privada).
- Alertas de unhas com reparo recorrente.

## 15. Controle e abertura de agenda
- Janela de abertura (2 meses, 3, 6, 1 ano, 2 anos, a partir de data inicial).
- Liberar/bloquear dias e horários manualmente por mês (exceções, folgas).
- Ao publicar novos períodos/datas → disparo automático (pré-visualizar/confirmar), filtro de público (todas, recorrentes, lista de espera), log sem duplicidade.

## 16. Recuperação de senha via WhatsApp
- "Esqueci meu acesso" → OTP via WhatsApp, expira em 10–15 min, limite de tentativas, intervalo mínimo entre reenvios; log de solicitação.

## 17. Comunicado de férias
- Admin cria comunicado com título, mensagem, início/fim e ativo.
- Pop-up obrigatório no agendamento ("Li e estou ciente"), registra aceite; suprime após aceite na mesma versão.

## 18. Serviços e categorias
- Categorias ilimitadas e manuais.
- Serviço: nome, categoria, valor, duração, descrição, prazo de manutenção, status, ordem.
- Galeria antes/depois por serviço (capa, legenda, visibilidade).
- Vídeos por categoria e por serviço (YouTube/Vimeo/Instagram/upload), lazy loading.

## 19. Linha do tempo e histórico
- Cronológico por cliente: atendimento (data, procedimento, cor/produto, profissional, observações), faltas/cancelamentos destacados e auditáveis, mensagens.
- Acesso rápido na agenda antes do atendimento; filtros; observações internas só no admin.

## 20. Fidelidade (pontos ou cashback)
- Modelo configurável, bônus por manutenção no prazo e indicação.
- Crédito só em concluído e pago.
- Resgate como desconto no agendamento ou mimos; mínimo, teto, restrição em promoções.
- Validade configurável; lembrete de saldo/expiração.
- Card da cliente com saldo, progresso e extrato; ajuste manual auditável.

## 21. Pós-venda
- Serviços com tag "Aplicação" concluídos → mensagem de satisfação após X horas (padrão 48h); template com `{{nome_cliente}}`, `{{procedimento}}`; fila com chave única; janela comercial; status na linha do tempo.

## 22. Retenção e agendamento preventivo
- 2h após conclusão, verifica se a cliente tem novo agendamento futuro; se não tiver → mensagem com `{{link_agendamento}}`; se tiver → cancela; fora da janela → adia.

## Próximos passos do MVP (dados iniciais)
- Catálogo, políticas, provedor WhatsApp, identidade visual e horários ficam editáveis no painel (Configurações). Seed inicial usa valores de exemplo.
