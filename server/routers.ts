import { COOKIE_NAME } from "@shared/const";
import { getSessionCookieOptions } from "./_core/cookies";
import { systemRouter } from "./_core/systemRouter";
import { publicProcedure, router } from "./_core/trpc";
import { publicRouter } from "./routers/public";
import { clienteRouter } from "./routers/cliente";
import { agendaRouter, clientesAdminRouter, overviewRouter } from "./routers/adminAgenda";
import { albumRouter, comunicadosRouter, cursosRouter, servicosRouter, vitrineRouter } from "./routers/adminConteudo";
import { arquivosRouter, automacoesRouter, configRouter, estoqueRouter, financeiroRouter, fornecedoresRouter } from "./routers/adminOperacao";

export const appRouter = router({
  system: systemRouter,
  auth: router({
    me: publicProcedure.query(opts => opts.ctx.user),
    logout: publicProcedure.mutation(({ ctx }) => {
      const cookieOptions = getSessionCookieOptions(ctx.req);
      ctx.res.clearCookie(COOKIE_NAME, { ...cookieOptions, maxAge: -1 });
      return { success: true } as const;
    }),
  }),
  portal: publicRouter,
  cliente: clienteRouter,
  admin: router({
    overview: overviewRouter,
    agenda: agendaRouter,
    clientes: clientesAdminRouter,
    servicos: servicosRouter,
    album: albumRouter,
    vitrine: vitrineRouter,
    cursos: cursosRouter,
    comunicados: comunicadosRouter,
    financeiro: financeiroRouter,
    estoque: estoqueRouter,
    fornecedores: fornecedoresRouter,
    automacoes: automacoesRouter,
    config: configRouter,
    arquivos: arquivosRouter,
  }),
});

export type AppRouter = typeof appRouter;
