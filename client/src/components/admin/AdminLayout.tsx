import { Wordmark } from "@/components/Brand";
import { Button } from "@/components/ui/button";
import { Sheet, SheetContent, SheetTrigger } from "@/components/ui/sheet";
import { useAuth } from "@/_core/hooks/useAuth";
import { startLogin } from "@/const";
import { trpc } from "@/lib/trpc";
import { cn } from "@/lib/utils";
import {
  BarChart3,
  CalendarDays,
  ContactRound,
  GraduationCap,
  Images,
  LogOut,
  Megaphone,
  Menu,
  MessageSquareText,
  Palette,
  Settings2,
  ShoppingBag,
  UserCog,
  Users,
  Wallet,
} from "lucide-react";
import { Link, useLocation } from "wouter";

const NAV: { href: string; label: string; icon: typeof BarChart3 }[] = [
  { href: "/admin", label: "Visão geral", icon: BarChart3 },
  { href: "/admin/agenda", label: "Agenda", icon: CalendarDays },
  { href: "/admin/clientes", label: "Clientes", icon: Users },
  { href: "/admin/servicos", label: "Serviços e preços", icon: Palette },
  { href: "/admin/financeiro", label: "Financeiro e estoque", icon: Wallet },
  { href: "/admin/fornecedores", label: "Fornecedores e manutenção", icon: ContactRound },
  { href: "/admin/inspiracoes", label: "Álbum", icon: Images },
  { href: "/admin/loja", label: "Vitrine e métricas", icon: ShoppingBag },
  { href: "/admin/cursos", label: "Cursos", icon: GraduationCap },
  { href: "/admin/automacoes", label: "WhatsApp e automações", icon: MessageSquareText },
  { href: "/admin/comunicados", label: "Comunicados", icon: Megaphone },
  { href: "/admin/configuracoes", label: "Configurações", icon: Settings2 },
  { href: "/admin/perfil", label: "Perfil da empresa", icon: UserCog },
];

function NavList({ onNavigate }: { onNavigate?: () => void }) {
  const [loc] = useLocation();
  return (
    <nav className="flex flex-col gap-0.5">
      {NAV.map(n => {
        const active = n.href === "/admin" ? loc === "/admin" : loc.startsWith(n.href);
        const Icon = n.icon;
        return (
          <Link
            key={n.href}
            href={n.href}
            onClick={onNavigate}
            className={cn("flex min-h-11 items-center gap-3 rounded-xl px-3 py-2 text-[15px] sm:text-sm transition-colors", active ? "bg-sidebar-accent text-sidebar-accent-foreground font-semibold" : "text-sidebar-foreground/75 hover:bg-muted")}
          >
            <Icon className="h-5 w-5 sm:h-4 sm:w-4" />
            {n.label}
          </Link>
        );
      })}
    </nav>
  );
}

export default function AdminLayout({ title, subtitle, actions, children }: { title: string; subtitle?: string; actions?: React.ReactNode; children: React.ReactNode }) {
  const { user, loading, logout } = useAuth();
  const [loc] = useLocation();
  const cfg = trpc.portal.config.useQuery();

  if (loading) return <div className="min-h-dvh grid place-items-center text-sm text-muted-foreground">Carregando painel…</div>;
  if (!user || user.role !== "admin") {
    return (
      <div className="min-h-dvh grid place-items-center bg-background grain px-5">
        <div className="max-w-sm text-center space-y-4">
          <Wordmark className="text-2xl" />
          <h1 className="font-display text-3xl">Painel da profissional</h1>
          <p className="text-sm text-muted-foreground">Entre para gerenciar agenda, clientes, automações e finanças do estúdio.</p>
          {user && user.role !== "admin" ? (
            <p className="text-sm text-destructive">Esta conta não tem acesso ao painel.</p>
          ) : (
            <Button className="rounded-full px-6" onClick={() => startLogin()}>Entrar no painel</Button>
          )}
          <Link href="/" className="block text-sm text-ametista">← Voltar ao portal</Link>
        </div>
      </div>
    );
  }

  const versao = cfg.data?.marca.versao ?? "1.0.0";
  const sidebar = (
    <div className="flex h-full flex-col gap-6 p-4">
      <Link href="/admin/perfil" className="flex items-center gap-3 px-2" onClick={() => undefined}>
        <div className="grid h-10 w-10 place-items-center rounded-full bg-ametista text-[#fbf6ef] font-display text-lg">{(cfg.data?.marca.profissional ?? "R")[0]}</div>
        <div className="min-w-0">
          <Wordmark className="text-[13px]" />
          <p className="text-xs text-muted-foreground truncate">{cfg.data?.marca.profissional ?? user.name}</p>
        </div>
      </Link>
      <div className="flex-1 overflow-y-auto -mx-1 px-1">
        <NavList />
      </div>
      <div className="space-y-2 border-t border-sidebar-border pt-3">
        <a href="/" className="flex min-h-11 items-center px-3 text-sm text-muted-foreground hover:text-foreground">Ver portal da cliente</a>
        <Button variant="ghost" className="h-11 w-full justify-start text-muted-foreground sm:h-9" onClick={() => logout()}>
          <LogOut className="h-4 w-4" /> Sair
        </Button>
        <p className="px-3 text-[11px] uppercase tracking-[0.2em] text-muted-foreground">Pintart v{versao}</p>
      </div>
    </div>
  );

  return (
    <div className="min-h-dvh bg-background">
      <aside className="fixed inset-y-0 left-0 hidden w-64 border-r border-sidebar-border bg-sidebar md:block">{sidebar}</aside>
      <div className="md:pl-64">
        <header className="sticky top-0 z-30 border-b border-border bg-background/95 backdrop-blur-md">
          <div className="flex h-14 items-center gap-2 px-4 md:px-8">
            <Sheet>
              <SheetTrigger asChild>
                <Button variant="ghost" size="icon" className="-ml-2 md:hidden" aria-label="Abrir menu"><Menu className="h-5 w-5" /></Button>
              </SheetTrigger>
              <SheetContent side="left" className="w-72 p-0 bg-sidebar">{sidebar}</SheetContent>
            </Sheet>
            <div className="min-w-0 flex-1">
              <h1 className="truncate font-display text-lg leading-tight sm:text-xl">{title}</h1>
              {subtitle && <p className="mt-0.5 truncate text-xs text-muted-foreground">{subtitle}</p>}
            </div>
            {actions && <div className="hidden shrink-0 items-center gap-2 md:flex">{actions}</div>}
          </div>
          {actions && <div className="flex flex-wrap items-center gap-2 px-4 pb-3 md:hidden">{actions}</div>}
          <div key={loc} className="flex gap-2 overflow-x-auto px-4 pb-3 md:hidden">
            {[
              { href: "/admin/agenda?novo=1", label: "Novo agendamento" },
              { href: "/admin/agenda", label: "Hoje" },
              { href: "/admin/automacoes", label: "Mensagens" },
              { href: "/admin/clientes", label: "Clientes" },
            ].map(a => (
              <Link key={a.href + a.label} href={a.href} className="inline-flex h-10 shrink-0 items-center rounded-full border border-border bg-paper px-4 text-sm font-semibold active:bg-muted">{a.label}</Link>
            ))}
          </div>
        </header>
        <main className="max-w-[1400px] px-4 py-5 md:px-8 md:py-6 pb-[calc(1.5rem+env(safe-area-inset-bottom))]">{children}</main>
      </div>
    </div>
  );
}
