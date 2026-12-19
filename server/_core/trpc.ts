import { NOT_ADMIN_ERR_MSG, UNAUTHED_ERR_MSG } from '@shared/const';
import { initTRPC, TRPCError } from "@trpc/server";
import superjson from "superjson";
import type { TrpcContext } from "./context";

const t = initTRPC.context<TrpcContext>().create({
  transformer: superjson,
});

export const router = t.router;
export const publicProcedure = t.procedure;

const requireUser = t.middleware(async opts => {
  const { ctx, next } = opts;

  if (!ctx.user) {
    throw new TRPCError({ code: "UNAUTHORIZED", message: UNAUTHED_ERR_MSG });
  }

  return next({
    ctx: {
      ...ctx,
      user: ctx.user,
    },
  });
});

export const protectedProcedure = t.procedure.use(requireUser);

export const adminProcedure = t.procedure.use(
  t.middleware(async opts => {
    const { ctx, next } = opts;

    if (!ctx.user || ctx.user.role !== 'admin') {
      throw new TRPCError({ code: "FORBIDDEN", message: NOT_ADMIN_ERR_MSG });
    }

    return next({
      ctx: {
        ...ctx,
        user: ctx.user,
      },
    });
  }),
);

/** Exige sessão de cliente (portal público). */
export const clienteProcedure = t.procedure.use(
  t.middleware(async ({ ctx, next }) => {
    if (!ctx.cliente) throw new TRPCError({ code: "UNAUTHORIZED", message: "Faça login no portal para continuar." });
    return next({ ctx: { ...ctx, cliente: ctx.cliente } });
  }),
);

/** Admin OU cliente autenticada. */
export const adminOuClienteProcedure = t.procedure.use(
  t.middleware(async ({ ctx, next }) => {
    if (!(ctx.user?.role === "admin") && !ctx.cliente) {
      throw new TRPCError({ code: "UNAUTHORIZED", message: "Acesso não autorizado." });
    }
    return next({ ctx });
  }),
);

export const adminName = (ctx: { user: { name?: string | null } | null }) => ctx.user?.name || "Raquel";
