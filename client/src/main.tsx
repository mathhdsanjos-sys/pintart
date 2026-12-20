import { trpc } from "@/lib/trpc";
import { COOKIE_NAME, UNAUTHED_ERR_MSG } from '@shared/const';
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { httpBatchLink, TRPCClientError } from "@trpc/client";
import { createRoot } from "react-dom/client";
import superjson from "superjson";
import App from "./App";
import { loginError, startLogin } from "./const";
import "./index.css";

const queryClient = new QueryClient();

/**
 * A função serverless pode responder texto puro quando ocorre uma exceção
 * antes do middleware tRPC. O cliente tRPC tenta fazer JSON.parse nesse caso
 * e acaba exibindo apenas "Unexpected token...". Normalizamos a resposta
 * para preservar uma mensagem útil no toast e no console.
 */
const fetchWithReadableServerErrors: typeof fetch = async (input, init) => {
  const response = await globalThis.fetch(input, init);
  const contentType = response.headers.get("content-type") ?? "";

  if (response.ok || contentType.includes("application/json")) {
    return response;
  }

  const rawMessage = (await response.clone().text()).trim();
  const message = rawMessage || `Falha na comunicação com o servidor (HTTP ${response.status}).`;
  const body = JSON.stringify([
    {
      error: {
        json: {
          message,
          code: "INTERNAL_SERVER_ERROR",
          data: { code: "INTERNAL_SERVER_ERROR", httpStatus: response.status },
        },
      },
    },
  ]);

  return new Response(body, {
    status: response.status,
    statusText: response.statusText,
    headers: { "content-type": "application/json" },
  });
};

const redirectToLoginIfUnauthorized = (error: unknown) => {
  if (!(error instanceof TRPCClientError)) return;
  if (typeof window === "undefined") return;

  const isUnauthorized = error.message === UNAUTHED_ERR_MSG;

  if (!isUnauthorized) return;
  if (loginError()) return;

  startLogin();
};

queryClient.getQueryCache().subscribe(event => {
  if (event.type === "updated" && event.action.type === "error") {
    const error = event.query.state.error;
    redirectToLoginIfUnauthorized(error);
    console.error("[API Query Error]", error);
  }
});

queryClient.getMutationCache().subscribe(event => {
  if (event.type === "updated" && event.action.type === "error") {
    const error = event.mutation.state.error;
    redirectToLoginIfUnauthorized(error);
    console.error("[API Mutation Error]", error);
  }
});

const trpcClient = trpc.createClient({
  links: [
    httpBatchLink({
      url: "/api/trpc",
      transformer: superjson,
      headers() {
        // Preview auto-login fallback: when the browser blocks iframe cookies
        // (Safari ITP / private browsing / WebView), the runtime mirrors the
        // session into sessionStorage so we can forward it as a Bearer token.
        // The regular OAuth cookie flow keeps working and takes priority server-side.
        try {
          const raw = sessionStorage.getItem("manus-cookie");
          if (raw) {
            const prefix = `${COOKIE_NAME}=`;
            const pair = raw.split(";").find(s => s.trim().startsWith(prefix));
            const token = pair?.trim().slice(prefix.length);
            if (token) {
              return { Authorization: `Bearer ${token}` };
            }
          }
        } catch {
          // sessionStorage unavailable
        }
        return {};
      },
      fetch(input, init) {
        return fetchWithReadableServerErrors(input, {
          ...(init ?? {}),
          credentials: "include",
        });
      },
    }),
  ],
});

createRoot(document.getElementById("root")!).render(
  <trpc.Provider client={trpcClient} queryClient={queryClient}>
    <QueryClientProvider client={queryClient}>
      <App />
    </QueryClientProvider>
  </trpc.Provider>
);
