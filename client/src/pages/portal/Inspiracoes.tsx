import PortalLayout from "@/components/portal/PortalLayout";
import { Dialog, DialogContent } from "@/components/ui/dialog";
import { trpc } from "@/lib/trpc";
import { cn } from "@/lib/utils";
import { useMemo, useState } from "react";
import { Link } from "wouter";

export default function Inspiracoes() {
  const album = trpc.portal.inspiracoes.useQuery();
  const [pasta, setPasta] = useState<"todas" | "meu_trabalho" | "internet">("todas");
  const [tag, setTag] = useState<string | null>(null);
  const [aberta, setAberta] = useState<number | null>(null);
  const lista = useMemo(
    () => (album.data ?? []).filter(i => (pasta === "todas" || i.pasta === pasta) && (!tag || i.tags?.includes(tag))),
    [album.data, pasta, tag],
  );
  const tags = useMemo(() => Array.from(new Set((album.data ?? []).flatMap(i => i.tags ?? []))).slice(0, 12), [album.data]);
  const sel = lista.find(i => i.id === aberta);

  return (
    <PortalLayout>
      <div className="mx-auto max-w-5xl px-5 pt-6 sm:pt-8 space-y-6">
        <div className="space-y-2">
          <p className="text-[11px] uppercase tracking-[0.28em] text-brass font-semibold">Álbum</p>
          <h1 className="font-display text-[2.1rem] leading-tight sm:text-4xl">Inspirações</h1>
          <p className="text-sm text-muted-foreground max-w-prose">Escolha uma referência e ela vai junto com o seu agendamento. Prefere outra? Envie o link da sua foto ao reservar.</p>
        </div>
        <div className="-mx-5 flex gap-2 overflow-x-auto px-5 py-1 sm:mx-0 sm:flex-wrap sm:overflow-visible sm:px-0">
          {(["todas", "meu_trabalho", "internet"] as const).map(p => (
            <button key={p} onClick={() => setPasta(p)} className={cn("h-10 rounded-full border px-4 text-sm font-semibold", pasta === p ? "bg-ametista text-white border-ametista" : "border-border")}>
              {p === "todas" ? "Tudo" : p === "meu_trabalho" ? "Trabalhos Pintart" : "Referências da internet"}
            </button>
          ))}
          {tags.map(t => (
            <button key={t} onClick={() => setTag(tag === t ? null : t)} className={cn("h-10 rounded-full border px-3.5 text-sm", tag === t ? "border-brass text-brass" : "border-border text-muted-foreground")}>
              #{t}
            </button>
          ))}
        </div>
        <div className="columns-2 md:columns-3 gap-3 sm:gap-4 [&>*]:mb-4">
          {lista.map(i => (
            <button key={i.id} onClick={() => setAberta(i.id)} className="block w-full break-inside-avoid text-left group active:opacity-80">
              <img src={i.url} alt={i.titulo} className="w-full rounded-2xl object-cover transition-transform group-hover:scale-[1.01]" />
              <p className="mt-2 text-sm font-medium">{i.titulo}</p>
              <p className="text-[11px] text-muted-foreground">{[i.tecnica, i.formato, i.cor].filter(Boolean).join(" · ")}</p>
            </button>
          ))}
        </div>
        {lista.length === 0 && !album.isLoading && <p className="text-sm text-muted-foreground">Nada por aqui ainda.</p>}
      </div>
      <Dialog open={!!sel} onOpenChange={o => !o && setAberta(null)}>
        <DialogContent className="max-w-2xl p-3 sm:p-4">
          {sel && (
            <div className="space-y-3">
              <img src={sel.url} alt={sel.titulo} className="w-full rounded-xl object-cover max-h-[70vh]" />
              <div className="px-1 pb-1">
                <p className="font-display text-xl">{sel.titulo}</p>
                <p className="text-xs text-muted-foreground">{[sel.tecnica, sel.formato, sel.cor, sel.fonte].filter(Boolean).join(" · ")}</p>
                <Link href="/agendar" className="mt-3 inline-block text-sm font-semibold text-ametista">Agendar com esta referência →</Link>
              </div>
            </div>
          )}
        </DialogContent>
      </Dialog>
    </PortalLayout>
  );
}
