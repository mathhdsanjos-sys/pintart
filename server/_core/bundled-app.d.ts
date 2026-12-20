// Type contract for the compiled Express request listener used by Vercel.
// This declaration is copied to dist-server/index.d.ts during build.
import type { IncomingMessage, ServerResponse } from "node:http";
export type BundledApp = (req: IncomingMessage, res: ServerResponse) => void;
export declare function createApp(): Promise<BundledApp>;
