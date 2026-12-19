import { Wordmark } from "@/components/Brand";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { trpc } from "@/lib/trpc";
import { cn } from "@/lib/utils";
import { BookOpen, CalendarHeart, Images, ShoppingBag, Sparkles, UserRound } from "lucide-react";
import { useEffect, useMemo, useState } from "react";
import { Link, useLocation } from "wouter";

const NAV = [
  { href: "/", label: "Início", icon: Sparkles },
  { href: "/agendar", label: "Agendar", icon: CalendarHeart },
  { href: "/inspiracoes", label: "Álbum", icon: Images },
  { href: "/loja", label: "Loja", icon: ShoppingBag },
  { href: "/curso", label: "Curso", icon: BookOpen },
  { href: "/conta", label: "Conta", icon: UserRound },
];

export function useSessaoId() {
  const [id] = useState(() => {
    try {
      let v = localStorage.getItem("pintart_sessao");
      if (!v) {
        v = Math.random().toString(36).slice(2) + Date.now().toString(36);
        localStorage.setItem("pintart_sessao", v);
      }
      return v;
    } catch {
      return undefined;
    }
  });
  return id;
}

export default function PortalLayout({ children, hideNav }: { children: React.ReactNode; hideNav?: boolean }) {
  const [loc] = useLocation();
  const cfg = trpc.portal.config.useQuery();
  const sessaoId = useSessaoId();
  const [aviso, setAviso] = useState<{ id: number; titulo: string; mensagem: string } | null>(null);
  const comunicado = trpc.portal.comunicadoAtivo.useQuery({ sessaoId }, { enabled: !!sessaoId, staleTime: 60_000 });
  const aceitar = trpc.portal.aceitarComunicado.useMutation({ onSuccess: () => setAviso(null) });

  useEffect(() => {
    if (comunicado.data) setAviso(comunicado.data);
  }, [comunicado.data]);

  const marca = cfg.data?.marca;
  const nav = useMemo(() => (cfg.data?.vitrine.visivel === false ? NAV.filter(n => n.href !== "/loja") : NAV), [cfg.data?.vitrine.visivel]);

  return (
    <div className="min-h-dvh bg-background text-foreground flex flex-col">
      <header className="sticky top-0 z-30 border-b border-border/70 bg-background/85 backdrop-blur-md">
        <div className="mx-auto flex max-w-5xl items-center justify-between px-5 h-14">
          <Link href="/">
            <Wordmark className="text-[17px]" />
          </Link>
          <nav className="hidden md:flex items-center gap-6 text-sm">
            {nav.map(n => (
              <Link key={n.href} href={n.href} className={cn("transition-colors hover:text-ametista", loc === n.href ? "text-ametista font-semibold" : "text-muted-foreground")}>
                {n.label}
              </Link>
            ))}
          </nav>
          <Link href="/agendar" className="md:hidden inline-flex h-10 items-center rounded-full bg-ametista/10 px-4 text-sm font-semibold text-ametista active:bg-ametista/20">
            Agendar
          </Link>
        </div>
      </header>

      <main className={cn("flex-1 w-full", !hideNav && "pb-[calc(80px+env(safe-area-inset-bottom))] md:pb-10")}>{children}</main>

      {marca && (
        <footer className={cn("border-t border-border/70 text-xs text-muted-foreground", !hideNav ? "pb-[calc(80px+env(safe-area-inset-bottom))] md:pb-6" : "pb-[calc(1.5rem+env(safe-area-inset-bottom))]")}>
          <div className="mx-auto max-w-5xl px-5 py-6 flex flex-col gap-2 md:flex-row md:justify-between">
            <span>
              {marca.nome} · {marca.endereco}
            </span>
            <span>
              {marca.instagram} · v{marca.versao}
            </span>
          </div>
        </footer>
      )}

      {!hideNav && (
        <nav className="fixed inset-x-0 bottom-0 z-40 border-t border-border bg-paper/95 backdrop-blur-md md:hidden pb-safe" aria-label="Navegação principal">
          <div className="mx-auto grid max-w-lg" style={{ gridTemplateColumns: `repeat(${nav.length}, minmax(0, 1fr))` }}>
            {nav.map(n => {
              const active = n.href === "/" ? loc === "/" : loc.startsWith(n.href);
              const Icon = n.icon;
              return (
                <Link
                  key={n.href}
                  href={n.href}
                  aria-current={active ? "page" : undefined}
                  className={cn(
                    "relative flex min-h-[60px] flex-col items-center justify-center gap-1 px-0.5 pt-1.5 text-[11px] font-medium leading-none transition-colors active:bg-muted/70",
                    active ? "text-ametista" : "text-muted-foreground",
                  )}
                >
                  <span className={cn("absolute top-0 h-[3px] w-8 rounded-b-full transition-opacity", active ? "bg-ametista opacity-100" : "opacity-0")} />
                  <Icon className="h-[22px] w-[22px]" strokeWidth={active ? 2 : 1.6} />
                  <span className="max-w-full truncate">{n.label}</span>
                </Link>
              );
            })}
          </div>
        </nav>
      )}

      <Dialog open={!!aviso} onOpenChange={o => !o && setAviso(null)}>
        <DialogContent className="max-w-md">
          <DialogHeader>
            <p className="text-[11px] uppercase tracking-[0.28em] text-brass font-semibold">Comunicado</p>
            <DialogTitle className="font-display text-2xl font-normal">{aviso?.titulo}</DialogTitle>
          </DialogHeader>
          <p className="whitespace-pre-line text-sm leading-relaxed text-muted-foreground">{aviso?.mensagem}</p>
          <Button
            className="mt-2 w-full"
            disabled={aceitar.isPending}
            onClick={() => aviso && sessaoId && aceitar.mutate({ comunicadoId: aviso.id, sessaoId })}
          >
            Ciente, entendi
          </Button>
        </DialogContent>
      </Dialog>
    </div>
  );
}
