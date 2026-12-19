# Progress notes (agent)

Source doc: https://docs.google.com/document/d/14fM17PGQge-9U_SZrSoKirW60Fni9nMuTx6f3Rdfr4c/edit (full text copy: /home/ubuntu/Downloads/Ideias Pintart plataforma.txt)
User request: "baseado nessa plataforma, crie uma nova plataforma usando essas ideias" → build new platform "Pintart" (nail designer, professional Raquel).

Project: /home/ubuntu/pintart (webdev, wdp_53ec763d724d2ffe9db1f427), template web-db-user (React/Express/tRPC/Drizzle MySQL). Dev command "web" (pnpm dev) declared; start via webdev.config POST runtime/dev-commands {"name":"web","action":"start"}.

Images (managed storage URLs, use as-is):
- hero: /manus-storage/public/async-images/FK4OI1jTMQejYc13tVx2AZ/image-1.webp
- album1..4: /manus-storage/public/async-images/FK4OI1jTMQejYc13tVx2AZ/image-2.webp ... image-5.webp
- curso cover: /manus-storage/public/async-images/AEKGkc1uOPes445Fy1bXHP/image-1.webp
- produto gel: /manus-storage/public/async-images/AEKGkc1uOPes445Fy1bXHP/image-2.webp
- produto drill: /manus-storage/public/async-images/AEKGkc1uOPes445Fy1bXHP/image-3.webp

Done:
- architecture.md, requirements.md (22 modules)
- drizzle/schema.ts (all tables; agendamentos.token, lista_espera.token, arquivos table)
- server/lib/time.ts, server/config/studioConfig.ts (marca.portalUrl), server/db.ts requireDb
- server/domain/slots.ts, pricing.ts, ocorrencias.ts, fidelidade.ts
- server/services/whatsapp.ts (CLIENT_COOKIE pintart_cliente, sessions, render, enviarWhatsapp outbox/evolution/zapi), otp.ts, automacoes.ts
- server/_core/context.ts (ctx.cliente), trpc.ts (clienteProcedure, adminOuClienteProcedure, adminName)

TODO:
- migrations: pnpm db:push ; seed (server/seed.ts) catálogo exemplo + inspirações + produtos + curso; run via script once (settings key "seed_v1").
- routers: public.ts, cliente.ts, admin/* (overview, agenda, clientes, servicos, financeiro, vitrine, cursos, automacoes, comunicados, config, album, arquivos); routers.ts combine.
- /api/upload (base64 JSON {data,nome,mime,categoria,privado}) route; arquivos.download tRPC signed url.
- /api/scheduled/automacoes (cron JWT verify MANUS_JWT_SECRET, GetUserInfoWithJwt) -> processarFila + rodarRotinasDiarias.
- client: design tokens (Fraunces+Manrope, Ametista Rosé #7E3F55, marfim bg), PortalLayout bottom nav, AdminLayout sidebar, pages portal (Home, Agendar, Inspiracoes, Loja, Conta, Curso, Confirmar, /r/:id), admin pages (VisaoGeral, Agenda, Clientes, ClienteDetalhe, Servicos, Inspiracoes, Loja/Vitrine+Métricas, Cursos, Financeiro, Automacoes, Comunicados, Configuracoes, PerfilEmpresa).
- public/manus-routes.json, app.config.ts logoUrl (need PNG asset), index.html fonts/pt-BR.
- tests for domain rules (slots, pricing, ocorrencias, fidelidade), seed.
- start dev server, verify, checkpoint (commit+push origin/main).

## Update (18:54)
DONE server: routers (public, cliente, adminAgenda, adminConteudo, adminOperacao), routers.ts, _core/pintartRoutes.ts (upload/file/scheduled), seed run (settings seed_v1), migrations applied (40 tables).
DONE client: index.css theme, index.html fonts pt-BR, app.config.ts + assets/images/icon.png, Brand, PortalLayout (useSessaoId), lib/format, lib/upload, pages portal: Home, Agendar, Inspiracoes, Loja, Curso (Cursos, CursoDetalhe, Certificado jsPDF), Conta, Confirmar (RedirecionarLembrete, Confirmar, Lembrete); AdminLayout, Kit, admin: VisaoGeral, Agenda (Detalhe, Novo, Ficha), Clientes (Clientes, ClienteDetalhe).
TODO: admin pages Servicos, InspiracoesAdmin, LojaAdmin(vitrine+métricas), CursosAdmin, Financeiro(+estoque), Automacoes, Comunicados, Configuracoes, PerfilEmpresa; App.tsx routes lazy; manus-routes.json; favicon link; tests (domain); start dev server; heartbeat (manus-heartbeat create) for /api/scheduled/automacoes; checkpoint commit+push.
Notes: estoque quantidade = unidades inteiras.

## Update (19:03)
DONE: all admin pages (Servicos, Conteudo=Album/LojaAdmin/CursosAdmin/Comunicados, Financeiro+Estoque, Automacoes, Configuracoes, PerfilEmpresa), App.tsx lazy routes, manus-routes.json, favicon link, tests server/domain/domain.test.ts (27 tests; full suite 150 pass), ocorrencias preventivo fix (severas === limite-1).
Dev server running (web). /manus-storage is platform-served (broken on direct dev port, fine in Preview).
TODO: heartbeat via manus-heartbeat create after publish -> POST /api/scheduled/automacoes (daily, UTC, e.g. "0 0 10 * * *" = 07:00 BRT).
