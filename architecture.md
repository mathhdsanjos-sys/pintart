# Pintart — Arquitetura

## Visão geral

Plataforma única (React + Express + tRPC + Drizzle/MySQL) que reúne:

1. **Portal público mobile-first** (`/`) — agendamento online, álbum de inspirações, vitrine de afiliados, área da cliente (login por OTP via WhatsApp), área de membros (cursos).
2. **Painel administrativo** (`/admin`) — agenda inteligente, clientes, serviços, financeiro/estoque, vitrine, cursos, automações, comunicados e configurações. Acesso por login Manus (role `admin`).
3. **Autenticação da cliente** — própria (OTP numérico de 6 dígitos enviado "via WhatsApp" pelo provedor configurado), sessão em cookie `pintart_cliente` (`HttpOnly; Secure; SameSite=None` no preview HTTPS), token opaco guardado em `sessoes_cliente`.

## Estrutura de pastas

```
client/src/
  components/portal/      # layout público (barra inferior, cabeçalho)
  components/admin/       # layout administrativo (barra lateral fixa, rodapé com versão)
  components/shared/      # Money, StatusBadge, EmptyState, Sheet de formulário...
  pages/portal/           # Home, Agendar, Album, Vitrine, MinhaConta, Curso, Confirmar
  pages/admin/            # VisaoGeral, Agenda, Clientes, ClienteDetalhe, Servicos,
                          # Inspiracoes, Vitrine(+Métricas), Cursos, Financeiro, Automacoes,
                          # Comunicados, Configuracoes, PerfilEmpresa
  lib/                    # trpc, format, imagens padrão
server/
  domain/                 # regras puras: slots/otimização, preços/manutenção, fidelidade, prazos
  services/               # whatsapp (provedor + outbox), automacoes (enfileirar/processar),
                          # otp, uploads
  routers/                # public.ts, cliente.ts, admin/*.ts
  routes/scheduled.ts     # POST /api/scheduled/automacoes (Heartbeat)
drizzle/schema.ts         # todas as tabelas
```

## Modelo de dados (resumo)

`settings` (chave/valor), `clientes`, `termo_aceites`, `ocorrencias`, `categorias_servico`, `servicos`, `servico_fotos`, `servico_videos`, `precos_reajustes`, `reajuste_aceites`, `agendamentos`, `lista_espera`, `reparos`, `fichas_procedimento`, `timeline_eventos`, `fidelidade_movimentos`, `financeiro_lancamentos`, `estoque_itens`, `estoque_compras`, `album_inspiracoes`, `vitrine_categorias`, `vitrine_produtos`, `vitrine_eventos`, `cursos`, `curso_modulos`, `curso_aulas`, `matriculas`, `aula_progresso`, `aula_comentarios`, `comunicados`, `comunicado_aceites`, `otp_codigos`, `sessoes_cliente`, `whatsapp_mensagens`, `automacao_disparos`, `auditoria`.

Dinheiro é armazenado em **centavos** (inteiro). Datas de agenda em `date` (`YYYY-MM-DD`) + hora `HH:MM` no fuso do estúdio (America/Sao_Paulo), para não depender do fuso do navegador.

## Regras centrais (onde ficam)

- **Disponibilidade/otimização** — `server/domain/slots.ts`: dias de atendimento e horários de funcionamento configuráveis, bloqueios por data, janela de abertura da agenda, encaixe contínuo (recomenda horários que fecham "buracos"), liberação progressiva de datas futuras, duração personalizada por cliente, tempo extra de reparo.
- **Preços e manutenção** — `server/domain/pricing.ts`: preço vigente (reajuste programado aplicado automaticamente na virada), prazo máximo por procedimento com serviço substituto sugerido, cálculo de próxima manutenção a partir da última manutenção (serviços isentos não reiniciam a contagem).
- **Faltas** — `server/domain/ocorrencias.ts`: limites por período, ação automática (sinal obrigatório / bloqueio online / alerta), aviso preventivo no penúltimo limite, perdão manual auditado.
- **Fidelidade** — `server/domain/fidelidade.ts`: pontos ou cashback, crédito só em atendimento concluído e pago, validade, resgate com mínimo e teto.
- **WhatsApp** — `server/services/whatsapp.ts`: provedor padrão `outbox` (registra e marca como enviado; exibido na Central de WhatsApp). Provedores `evolution`/`zapi`/`meta` ficam prontos para configuração via segredos, sem quebrar o MVP.
- **Automações** — `server/services/automacoes.ts`: fila `automacao_disparos` com chave única (tipo + referência) para evitar duplicidade; processamento idempotente chamado pelo botão "Processar fila agora" no painel e pelo endpoint agendado `/api/scheduled/automacoes` (autenticado pelo JWT de cron da plataforma).

## Design

Estilos considerados (amostrados das caudas):
1. Wabi-sabi editorial de salão de luxo — papel quente, serifa expressiva, espaços amplos (p=0.07) — **escolhido**.
2. Brutalismo suave com blocos rosa pastel e bordas grossas (p=0.05).
3. Neo-vintage art déco com dourado e arcos geométricos (p=0.04).

- **Movimento**: editorial de beleza escandinavo/japonês — "revista de salão".
- **Princípios**: (1) a unha (imagem) é a protagonista; (2) ar e tipografia grande em vez de muitas caixas; (3) cada automação é visível como estado ("Agendado → Enviado"); (4) ação rápida sempre a um toque no topo ou na barra inferior.
- **Filosofia de cor**: marfim quente de papel como base (calma, pele), espresso para texto (sofisticação), **Ametista Rosé** como cor própria da marca (feminino, adulto, não infantil), Latrão dourado só em detalhes (valor), Blush para estados selecionados. Verde sálvia apenas para sucesso/confirmado.
- **Layout**: portal com blocos assimétricos, títulos serifados saindo da grade à esquerda, listas verticais em vez de grids uniformes; painel admin com barra lateral fixa, topo com ações rápidas e conteúdo em "cards" leves.
- **Elementos assinatura**: (1) "fio de unha" — linha curva fina usada em divisores, seleção e no logo; (2) selo em forma de gota ("Recomendado", "Indicação da Raquel"); (3) etiquetas mono curtas para réguas ("D-5", "D0", "D+3", "24h", "2h").
- **Interação**: transições suaves de 180–240 ms, seleção com preenchimento blush e fio de unha; horários recomendados "puxam o olhar" com selo e leve elevação. Toque mínimo de 44 px.
- **Animação**: entradas fade+rise 8 px em 240 ms ease-out, stagger de 40 ms em listas; nenhuma animação infinita fora de carregamentos.
- **Tipografia**: Fraunces (display, 400–600, optical size alto) para títulos; Manrope (400–700) para UI e corpo; números monetários em Manrope tabular.
- **Essência da marca**: O estúdio de unhas que se organiza sozinho — agendamento, manutenção e pós-venda no piloto automático para nail designers que atendem com agenda apertada. Personalidade: sereno, preciso, acolhedor.
- **Voz**: frases curtas, confidentes, calorosas. Ex.: "Seu próximo horário já tem lugar." / "Unha quebrou? A gente ajeita."
- **Wordmark & logo**: "PINTART" em Fraunces com o "I" redesenhado como gota invertida (ponta de unha / conta-gotas), em Ametista Rosé.
- **Cor assinatura**: Ametista Rosé `#7E3F55`.
