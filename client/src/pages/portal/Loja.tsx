import PortalLayout, { useSessaoId } from "@/components/portal/PortalLayout";
import { trpc } from "@/lib/trpc";
import { brl } from "@/lib/format";
import { ExternalLink, Star } from "lucide-react";
import { useEffect } from "react";

export default function Loja() {
  const vitrine = trpc.portal.vitrine.useQuery();
  const sessaoId = useSessaoId();
  const evento = trpc.portal.eventoVitrine.useMutation();

  useEffect(() => {
    if (sessaoId) evento.mutate({ tipo: "view_vitrine", sessaoId, origem: "portal" });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [sessaoId]);

  return (
    <PortalLayout>
      <div className="mx-auto max-w-5xl px-5 pt-6 sm:pt-8 space-y-8">
        <div className="space-y-2">
          <p className="text-[11px] uppercase tracking-[0.28em] text-brass font-semibold">Loja</p>
          <h1 className="font-display text-[2.1rem] leading-tight sm:text-4xl">Coisas que eu indico</h1>
          <p className="text-sm text-muted-foreground max-w-prose">Produtos que uso na bancada e que recomendo para cuidar das suas unhas em casa. Os links levam para a loja do vendedor.</p>
        </div>
        {vitrine.data?.map(cat => (
          <section key={cat.id} className="space-y-4">
            <h2 className="font-display text-2xl">{cat.nome}</h2>
            <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
              {cat.produtos.map(p => (
                <article key={p.id} className="rounded-3xl border border-border bg-paper overflow-hidden flex flex-col">
                  {p.imagemUrl ? (
                    <img src={p.imagemUrl} alt={p.nome} className="aspect-[16/10] w-full object-cover sm:aspect-[4/3]" />
                  ) : (
                    <div className="aspect-[16/10] w-full bg-blush/40 sm:aspect-[4/3]" />
                  )}
                  <div className="p-4 flex flex-col gap-2 flex-1">
                    <div className="flex items-start justify-between gap-2">
                      <h3 className="font-semibold leading-snug">{p.nome}</h3>
                      {p.destaque && <Star className="h-4 w-4 text-brass fill-brass shrink-0" />}
                    </div>
                    {p.descricao && <p className="text-xs text-muted-foreground">{p.descricao}</p>}
                    {p.comentario && <p className="text-xs italic text-ametista-deep">“{p.comentario}”</p>}
                    <div className="mt-auto flex items-center justify-between pt-2">
                      <span className="text-sm font-semibold tabular-nums">{p.precoCentavos ? brl(p.precoCentavos) : ""}</span>
                      <a
                        href={`/r/produto/${p.id}?sessao=${encodeURIComponent(sessaoId ?? "")}&origem=portal`}
                        target="_blank"
                        rel="noreferrer nofollow"
                        className="inline-flex h-10 items-center gap-1 rounded-full bg-espresso px-4 text-sm font-semibold text-ivory"
                      >
                        Ver oferta <ExternalLink className="h-3 w-3" />
                      </a>
                    </div>
                  </div>
                </article>
              ))}
            </div>
          </section>
        ))}
      </div>
    </PortalLayout>
  );
}
