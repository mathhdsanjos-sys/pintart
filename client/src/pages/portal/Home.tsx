import PortalLayout from "@/components/portal/PortalLayout";
import { Button } from "@/components/ui/button";
import { trpc } from "@/lib/trpc";
import { brl, WEEKDAYS_LONG } from "@/lib/format";
import { ArrowRight, Clock, HeartHandshake, ListChecks, Sparkles } from "lucide-react";
import { Link } from "wouter";

const HERO = "/manus-storage/public/async-images/FK4OI1jTMQejYc13tVx2AZ/image-1.webp";

export default function Home() {
  const cfg = trpc.portal.config.useQuery();
  const catalogo = trpc.portal.catalogo.useQuery();
  const inspiracoes = trpc.portal.inspiracoes.useQuery();
  const f = cfg.data?.fidelidade;

  return (
    <PortalLayout>
      <section className="relative overflow-hidden">
        <div className="mx-auto grid max-w-5xl gap-10 px-5 pt-10 md:grid-cols-[1.05fr_0.95fr] md:items-center md:pt-16">
          <div className="fade-up space-y-6">
            <p className="text-[11px] uppercase tracking-[0.3em] text-brass font-semibold">Estúdio {cfg.data?.marca.profissional ?? "Pintart"}</p>
            <h1 className="font-display text-[2.35rem] leading-[1.04] sm:text-5xl md:text-6xl">
              Unhas impecáveis,
              <br />
              <em className="text-ametista">agenda sem buracos.</em>
            </h1>
            <p className="max-w-md text-muted-foreground leading-relaxed">
              Alongamento em fibra, molde F1 e esmaltação em gel com cuidado de ateliê. Escolha seu procedimento, veja só os horários que fazem sentido e reserve em menos de dois minutos.
            </p>
            <div className="grid grid-cols-1 gap-3 sm:flex sm:flex-wrap">
              <Button asChild size="lg" className="rounded-full px-7">
                <Link href="/agendar">
                  Escolher meu horário <ArrowRight className="ml-1 h-4 w-4" />
                </Link>
              </Button>
              <Button asChild variant="outline" size="lg" className="rounded-full px-6 border-brass/50">
                <Link href="/inspiracoes">Ver o álbum</Link>
              </Button>
            </div>
            {f?.ativo && (
              <p className="flex items-center gap-2 text-sm text-muted-foreground">
                <HeartHandshake className="h-4 w-4 text-ametista" />
                {f.modelo === "cashback" ? `${f.cashbackPercentual}% de cashback em todo atendimento.` : `${f.pontosPorReal} ponto por real gasto.`} Acumule e use no próximo.
              </p>
            )}
          </div>
          <div className="relative fade-up">
            <div className="absolute -inset-3 rounded-[2rem] bg-blush/60 blur-2xl" aria-hidden />
            <img src={HERO} alt="Mãos com unhas em alongamento nude rosado" className="relative aspect-[4/5] w-full rounded-[1.75rem] object-cover shadow-[0_30px_60px_-30px_rgba(42,29,24,0.45)]" />
            <div className="absolute -bottom-5 -left-4 hidden md:block rounded-2xl border border-border bg-paper/95 px-4 py-3 shadow-lg">
              <p className="text-[11px] uppercase tracking-[0.25em] text-brass font-semibold">Horários que combinam</p>
              <p className="text-sm mt-0.5">Sugerimos só os encaixes sem janela morta.</p>
            </div>
          </div>
        </div>
      </section>

      <section className="mx-auto max-w-5xl px-5 mt-14 md:mt-20 space-y-6">
        <div className="flex items-end justify-between gap-4">
          <div>
            <p className="text-[11px] uppercase tracking-[0.28em] text-brass font-semibold">Cardápio</p>
            <h2 className="font-display text-3xl">Procedimentos</h2>
          </div>
          <Link href="/agendar" className="-mr-2 inline-flex h-11 items-center px-2 text-sm text-ametista font-semibold">Agendar</Link>
        </div>
        <div className="grid gap-4 md:grid-cols-2">
          {catalogo.data?.map(cat => (
            <div key={cat.id} className="rounded-3xl border border-border bg-paper p-5 sm:p-6">
              <h3 className="font-display text-xl">{cat.nome}</h3>
              <ul className="mt-4 divide-y divide-border/70">
                {cat.servicos.map(s => (
                  <li key={s.id} className="py-3.5 flex gap-4">
                    {s.fotos[0] ? (
                      <img src={s.fotos[0].urlDepois} alt={s.nome} className="h-16 w-16 shrink-0 rounded-2xl object-cover" />
                    ) : (
                      <div className="h-16 w-16 shrink-0 rounded-2xl bg-blush/60 grid place-items-center"><Sparkles className="h-5 w-5 text-ametista" /></div>
                    )}
                    <div className="min-w-0 flex-1">
                      <div className="flex flex-wrap items-baseline justify-between gap-x-3 gap-y-0.5">
                        <span className="font-semibold leading-snug">{s.nome}</span>
                        <span className="tabular-nums whitespace-nowrap text-[15px]">{brl(s.precoCentavos)}</span>
                      </div>
                      {s.descricao && <p className="text-xs text-muted-foreground mt-0.5 line-clamp-2">{s.descricao}</p>}
                      <p className="mt-1 flex items-center gap-1 whitespace-nowrap text-[11px] text-muted-foreground">
                        <Clock className="h-3 w-3 shrink-0" /> {s.duracaoMin >= 60 ? `${Math.floor(s.duracaoMin / 60)}h${s.duracaoMin % 60 ? String(s.duracaoMin % 60).padStart(2, "0") : ""}` : `${s.duracaoMin} min`}
                        {s.prazoManutencaoDias ? ` · manutenção a cada ${s.prazoManutencaoDias} dias` : ""}
                      </p>
                    </div>
                  </li>
                ))}
              </ul>
            </div>
          ))}
        </div>
      </section>

      <section className="mx-auto max-w-5xl px-5 mt-14 md:mt-20">
        <div className="rounded-[2rem] bg-espresso text-[#f6f1e8] p-6 md:p-10 grid gap-8 md:grid-cols-[1fr_auto] md:items-center">
          <div className="space-y-3">
            <p className="text-[11px] uppercase tracking-[0.3em] text-brass font-semibold">Como funciona</p>
            <h2 className="font-display text-3xl">Três passos, nenhum telefone.</h2>
          </div>
          <ol className="grid gap-4 md:grid-cols-3 md:col-span-2">
            {[
              ["01", "Escolha a referência", "Veja o álbum e envie a sua foto preferida."],
              ["02", "Reserve pelo portal", "Confirmação por código no WhatsApp."],
              ["03", "Chegue e relaxe", "Lembretes automáticos antes e depois."],
            ].map(([n, t, d]) => (
              <li key={n} className="rounded-2xl border border-white/10 p-4">
                <span className="font-display text-brass text-lg">{n}</span>
                <p className="font-semibold mt-1">{t}</p>
                <p className="text-xs text-white/65 mt-1">{d}</p>
              </li>
            ))}
          </ol>
        </div>
      </section>

      {inspiracoes.data && inspiracoes.data.length > 0 && (
        <section className="mx-auto max-w-5xl px-5 mt-14 md:mt-20 space-y-6">
          <div className="flex items-end justify-between">
            <div>
              <p className="text-[11px] uppercase tracking-[0.28em] text-brass font-semibold">Álbum</p>
              <h2 className="font-display text-3xl">Inspirações recentes</h2>
            </div>
            <Link href="/inspiracoes" className="-mr-2 inline-flex h-11 items-center px-2 text-sm text-ametista font-semibold">Ver tudo</Link>
          </div>
          <div className="flex gap-4 overflow-x-auto pb-2 -mx-5 px-5 snap-x">
            {inspiracoes.data.slice(0, 8).map(i => (
              <figure key={i.id} className="snap-start w-44 shrink-0">
                <img src={i.url} alt={i.titulo} className="aspect-[3/4] w-full rounded-2xl object-cover" />
                <figcaption className="mt-2 text-xs text-muted-foreground">{i.titulo}</figcaption>
              </figure>
            ))}
          </div>
        </section>
      )}

      <section className="mx-auto max-w-5xl px-5 mt-14 md:mt-20 mb-10 grid gap-6 md:grid-cols-2">
        <div className="rounded-3xl border border-border bg-paper p-6">
          <ListChecks className="h-5 w-5 text-ametista" />
          <h3 className="font-display text-xl mt-3">Lista de espera inteligente</h3>
          <p className="text-sm text-muted-foreground mt-2">Quando abre uma vaga no dia que você queria, você é avisada primeiro pelo WhatsApp e confirma com um toque.</p>
        </div>
        <div className="rounded-3xl border border-border bg-paper p-6">
          <Clock className="h-5 w-5 text-ametista" />
          <h3 className="font-display text-xl mt-3">Atendemos em</h3>
          <p className="text-sm text-muted-foreground mt-2">
            {cfg.data?.funcionamento.dias.map(d => WEEKDAYS_LONG[d]).join(", ")} · {cfg.data?.funcionamento.abertura} às {cfg.data?.funcionamento.fechamento}
            {cfg.data?.funcionamento.almocoInicio ? ` (pausa ${cfg.data.funcionamento.almocoInicio}–${cfg.data.funcionamento.almocoFim})` : ""}
          </p>
        </div>
      </section>
    </PortalLayout>
  );
}
