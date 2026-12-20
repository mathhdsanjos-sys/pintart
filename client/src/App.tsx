import { Toaster } from "@/components/ui/sonner";
import { TooltipProvider } from "@/components/ui/tooltip";
import NotFound from "@/pages/NotFound";
import { Loader2 } from "lucide-react";
import { lazy, Suspense, useEffect } from "react";
import { toast } from "sonner";
import { Route, Switch } from "wouter";
import ErrorBoundary from "./components/ErrorBoundary";
import { loginErrorMessage } from "./const";
import { ThemeProvider } from "./contexts/ThemeContext";

const Home = lazy(() => import("./pages/portal/Home"));
const Agendar = lazy(() => import("./pages/portal/Agendar"));
const Inspiracoes = lazy(() => import("./pages/portal/Inspiracoes"));
const Loja = lazy(() => import("./pages/portal/Loja"));
const Cursos = lazy(() => import("./pages/portal/Curso").then(m => ({ default: m.Cursos })));
const CursoDetalhe = lazy(() => import("./pages/portal/Curso").then(m => ({ default: m.CursoDetalhe })));
const Conta = lazy(() => import("./pages/portal/Conta").then(m => ({ default: m.Conta })));
const RedirecionarLembrete = lazy(() => import("./pages/portal/Confirmar").then(m => ({ default: m.RedirecionarLembrete })));
const Confirmar = lazy(() => import("./pages/portal/Confirmar").then(m => ({ default: m.Confirmar })));
const Lembrete = lazy(() => import("./pages/portal/Confirmar").then(m => ({ default: m.Lembrete })));

const VisaoGeral = lazy(() => import("./pages/admin/VisaoGeral"));
const Agenda = lazy(() => import("./pages/admin/Agenda"));
const Clientes = lazy(() => import("./pages/admin/Clientes").then(m => ({ default: m.Clientes })));
const ClienteDetalhe = lazy(() => import("./pages/admin/Clientes").then(m => ({ default: m.ClienteDetalhe })));
const Servicos = lazy(() => import("./pages/admin/Servicos"));
const AlbumAdmin = lazy(() => import("./pages/admin/Conteudo").then(m => ({ default: m.AlbumAdmin })));
const LojaAdmin = lazy(() => import("./pages/admin/Conteudo").then(m => ({ default: m.LojaAdmin })));
const CursosAdmin = lazy(() => import("./pages/admin/Conteudo").then(m => ({ default: m.CursosAdmin })));
const ComunicadosAdmin = lazy(() => import("./pages/admin/Conteudo").then(m => ({ default: m.ComunicadosAdmin })));
const Financeiro = lazy(() => import("./pages/admin/Financeiro"));
const Fornecedores = lazy(() => import("./pages/admin/Fornecedores"));
const Automacoes = lazy(() => import("./pages/admin/Automacoes"));
const Configuracoes = lazy(() => import("./pages/admin/Configuracoes"));
const PerfilEmpresa = lazy(() => import("./pages/admin/PerfilEmpresa"));

function Carregando() {
  return (
    <div className="min-h-screen grid place-items-center">
      <Loader2 className="h-6 w-6 animate-spin text-ametista" />
    </div>
  );
}

function Router() {
  return (
    <Suspense fallback={<Carregando />}>
      <Switch>
        {/* Portal da cliente */}
        <Route path="/" component={Home} />
        <Route path="/agendar" component={Agendar} />
        <Route path="/inspiracoes" component={Inspiracoes} />
        <Route path="/loja" component={Loja} />
        <Route path="/curso" component={Cursos} />
        <Route path="/curso/:id" component={CursoDetalhe} />
        <Route path="/conta" component={Conta} />
        <Route path="/r/:token" component={RedirecionarLembrete} />
        <Route path="/confirmar/:token" component={Confirmar} />
        <Route path="/lembrete/:token" component={Lembrete} />

        {/* Painel da profissional */}
        <Route path="/admin" component={VisaoGeral} />
        <Route path="/admin/agenda" component={Agenda} />
        <Route path="/admin/clientes" component={Clientes} />
        <Route path="/admin/clientes/:id" component={ClienteDetalhe} />
        <Route path="/admin/servicos" component={Servicos} />
        <Route path="/admin/financeiro" component={Financeiro} />
        <Route path="/admin/fornecedores" component={Fornecedores} />
        <Route path="/admin/inspiracoes" component={AlbumAdmin} />
        <Route path="/admin/loja" component={LojaAdmin} />
        <Route path="/admin/cursos" component={CursosAdmin} />
        <Route path="/admin/automacoes" component={Automacoes} />
        <Route path="/admin/comunicados" component={ComunicadosAdmin} />
        <Route path="/admin/configuracoes" component={Configuracoes} />
        <Route path="/admin/perfil" component={PerfilEmpresa} />

        <Route path="/404" component={NotFound} />
        <Route component={NotFound} />
      </Switch>
    </Suspense>
  );
}

function App() {
  useEffect(() => {
    const message = loginErrorMessage();
    if (message) toast.error(message);
  }, []);

  return (
    <ErrorBoundary>
      <ThemeProvider defaultTheme="light">
        <TooltipProvider>
          <Toaster />
          <Router />
        </TooltipProvider>
      </ThemeProvider>
    </ErrorBoundary>
  );
}

export default App;
