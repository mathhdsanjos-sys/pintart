import type { CreateExpressContextOptions } from "@trpc/server/adapters/express";
import type { Cliente } from "../../drizzle/schema";
import { sdk, type AuthenticatedUser } from "./sdk";
import { getClienteFromRequest } from "../services/whatsapp";

export type TrpcContext = {
  req: CreateExpressContextOptions["req"];
  res: CreateExpressContextOptions["res"];
  user: AuthenticatedUser | null;
  /** Cliente autenticada no portal público (sessão própria por OTP). */
  cliente: Cliente | null;
};

export async function createContext(opts: CreateExpressContextOptions): Promise<TrpcContext> {
  let user: AuthenticatedUser | null = null;
  try {
    user = await sdk.authenticateRequest(opts.req);
  } catch {
    user = null;
  }
  let cliente: Cliente | null = null;
  try {
    cliente = await getClienteFromRequest(opts.req);
  } catch {
    cliente = null;
  }
  return { req: opts.req, res: opts.res, user, cliente };
}
