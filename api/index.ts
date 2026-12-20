import type { VercelRequest, VercelResponse } from "@vercel/node";
import { createApp } from "../dist-server/index.js";

let appPromise: ReturnType<typeof createApp> | undefined;

export default async function handler(req: VercelRequest, res: VercelResponse) {
  appPromise ??= createApp();
  const app = await appPromise;
  return app(req, res);
}
