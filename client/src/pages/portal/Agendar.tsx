import PortalLayout from "@/components/portal/PortalLayout";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { trpc } from "@/lib/trpc";
import { addDaysLocal, brl, brDate, monthShort, phoneMask, relativeDay, todayLocal, weekdayOf } from "@/lib/format";
import { cn } from "@/lib/utils";
import { AlertCircle, ArrowLeft, CalendarCheck2, CheckCircle2, Clock, Loader2, Sparkles } from "lucide-react";
import { useEffect, useMemo, useState } from "react";
import { toast } from "sonner";
import { Link, useLocation, useSearch } from "wouter";

type Passo = 1 | 2 | 3 | 4 | 5;

export default function Agendar() {
  const search = useSearch();
  const [, navigate] = useLocation();
  const params = new URLSearchParams(search);
  const utils = trpc.useUtils();
  const cfg = trpc.portal.config.useQuery();
  const catalogo = trpc.portal.catalogo.useQuery();
  const eu = trpc.portal.eu.useQuery();
  const inspiracoes = trpc.portal.inspiracoes.useQuery();
  const hoje = todayLocal();

  const [passo, setPasso] = useState<Passo>(1);
  const [servicoId, setServicoId] = useState<number | null>(params.get("servico") ? Number(params.get("servico")) : null);
  const [data, setData] = useState<string | null>(null);
  const [hora, setHora] = useState<string | null>(null);
  const [semana, setSemana] = useState(0);
  const [inspiracaoId, setInspiracaoId] = useState<number | null>(null);
  const [referenciaUrl, setReferenciaUrl] = useState("");
  const [observacoes, setObservacoes] = useState("");
  const [usarFidelidade, setUsarFidelidade] = useState(false);
  const [aceiteReajuste, setAceiteReajuste] = useState(false);
  const [aviso, setAviso] = useState<{ tipo: string; motivo: string; reajuste?: boolean; substituto?: { id: number; nome: string; precoCentavos: number } | null } | null>(null);
  const [resultado, setResultado] = useState<{ valorFinalCentavos: number; exigeSinal: boolean; sinalCentavos: number; descontoCentavos: number; reajusteAviso: string | null; token: string } | null>(null);

  const from = hoje;
  const to = addDaysLocal(hoje, 27 * (semana + 1));
  const disp = trpc.portal.disponibilidade.useQuery({ servicoId: servicoId ?? 0, from, to }, { enabled: !!servicoId });
  const fidelidade = trpc.portal.fidelidadePrevia.useQuery(
    { valorCentavos: servicoAtual(catalogo.data, servicoId)?.precoCentavos ?? 0 },
    { enabled: !!servicoId && !!eu.data },
  );

  const servico = servicoAtual(catalogo.data, servicoId);
  const dias = useMemo(() => (disp.data?.dias ?? []).filter(d => d.aberto), [disp.data]);
  const semanas = useMemo(() => {
    const grupos: { label: string; dias: typeof dias }[] = [];
    let atual: { label: string; dias: typeof dias } | null = null;
    for (const d of dias) {
      const domingo = addDaysLocal(d.data, -weekdayOf(d.data));
      const label = `Semana de ${Number(domingo.slice(8, 10))} ${monthShort(Number(domingo.slice(5, 7)))}`;
      if (!atual || atual.label !== label) {
        atual = { label, dias: [] };
        grupos.push(atual);
      }
      atual.dias.push(d);
    }
    return grupos;
  }, [dias]);
  const semanaAtual = semanas[Math.min(semana, Math.max(0, semanas.length - 1))];
  const diaSel = dias.find(d => d.data === data);

  const pedirCodigo = trpc.portal.pedirCodigo.useMutation({
    onSuccess: r => {
      if (!r.ok) return toast.error(r.error);
      setCodigo(""); 
      if (r.demoCodigo) {
        setDemoCodigo(r.demoCodigo);
        setCodigo(r.demoCodigo);
        toast.info(`Modo demonstração: seu código é ${r.demoCodigo}`);
      } else {
        setDemoCodigo(null);
        toast.success("Enviamos um código no seu WhatsApp.");
      }
      setEnviado(true);
    },
    onError: e => toast.error(e.message),
  });
  const agendar = trpc.portal.agendar.useMutation();
  const lista = trpc.portal.listaEspera.useMutation({ onSuccess: () => setPasso(5), onError: e => toast.error(e.message) });
  const cadastrar = trpc.portal.cadastrar.useMutation();

  // Cadastro / OTP
  const [nome, setNome] = useState("");
  const [whatsapp, setWhatsapp] = useState("");
  const [email, setEmail] = useState("");
  const [nascimento, setNascimento] = useState("");
  const [indicadaPor, setIndicadaPor] = useState("");
  const [enviado, setEnviado] = useState(false);
  const [codigo, setCodigo] = useState("");
  const [demoCodigo, setDemoCodigo] = useState<string | null>(null);
  const [aceites, setAceites] = useState<boolean[]>(() => (cfg.data?.termo.itens ?? []).map(() => false));
  const [modoLista, setModoLista] = useState(false);
  const [periodo, setPeriodo] = useState<"manha" | "tarde" | "qualquer">("qualquer");

  useEffect(() => {
    if (cfg.data) setAceites(cfg.data.termo.itens.map(() => false));
  }, [cfg.data?.termo.versao]);

  async function confirmar() {
    if (!servicoId || !data || !hora) return;
    const cadastro =
      !eu.data && enviado
        ? {
            nome,
            whatsapp,
            email,
            nascimento,
            canalPreferido: "whatsapp" as const,
            indicadaPor: indicadaPor || undefined,
            consentLembretes: true,
            consentPromo: true,
            termo: { versao: cfg.data!.termo.versao, itens: cfg.data!.termo.itens.map((item, i) => ({ item, aceito: !!aceites[i] })) },
            codigo,
          }
        : undefined;
    try {
      const r = await agendar.mutateAsync({
        servicoId,
        data,
        hora,
        inspiracaoId: inspiracaoId ?? undefined,
        referenciaUrl: referenciaUrl || "",
        usarFidelidade,
        aceiteAvisoReajuste: aceiteReajuste,
        observacoes: observacoes || undefined,
        cadastro,
      });
      if (!r.ok) {
        const t = r as { tipo: string; motivo: string; reajusteId?: number; substituto?: { id: number; nome: string; precoCentavos: number } | null };
        setAviso({ tipo: t.tipo, motivo: t.motivo, reajuste: t.tipo === "reajuste", substituto: t.substituto ?? null });
        if (t.tipo !== "reajuste") setPasso(2);
        return;
      }
      setResultado(r);
      setPasso(5);
      utils.portal.eu.invalidate();
    } catch (e) {
      toast.error((e as Error).message);
    }
  }

  const todosAceites = aceites.length > 0 && aceites.every(Boolean);

  return (
    <PortalLayout>
      <div className="mx-auto max-w-3xl px-5 pt-6 sm:pt-8">
        <ol className="flex items-center gap-2 text-[11px] uppercase tracking-[0.2em] font-semibold">
          {[
            [1, "Procedimento"],
            [2, "Dia e hora"],
            [3, "Referência"],
            [4, eu.data ? "Confirmar" : "Seus dados"],
          ].map(([n, l]) => (
            <li key={String(n)} className="flex items-center gap-2">
              <span className={cn("grid h-6 w-6 place-items-center rounded-full border text-[11px]", passo >= Number(n) ? "bg-ametista text-white border-ametista" : "border-border text-muted-foreground")}>{n}</span>
              <span className={cn("hidden sm:inline", passo >= Number(n) ? "text-foreground" : "text-muted-foreground")}>{l}</span>
              {Number(n) < 4 && <span className="h-px w-4 bg-border" />}
            </li>
          ))}
        </ol>
        <h1 className="font-display text-[1.85rem] leading-tight sm:text-3xl md:text-4xl mt-5 sm:mt-6">
          {passo === 1 && "O que vamos fazer hoje?"}
          {passo === 2 && "Quando fica melhor para você?"}
          {passo === 3 && "Já tem uma referência?"}
          {passo === 4 && (eu.data ? "Tudo certo?" : "Só falta seu contato")}
          {passo === 5 && "Prontinho."}
        </h1>
        {passo < 5 && passo > 1 && (
          <button onClick={() => setPasso(p => (p > 1 ? ((p - 1) as Passo) : p))} className="-ml-2 mt-1 inline-flex h-11 items-center gap-1 px-2 text-sm text-muted-foreground hover:text-foreground">
            <ArrowLeft className="h-4 w-4" /> Voltar
          </button>
        )}
      </div>

      <div className="mx-auto max-w-3xl px-5 py-6 sm:py-8 space-y-6">
        {passo === 1 && (
          <div className="space-y-8 fade-up">
            {catalogo.data?.map(cat => (
              <div key={cat.id} className="space-y-3">
                <h2 className="font-display text-xl">{cat.nome}</h2>
                <div className="grid gap-3 sm:grid-cols-2">
                  {cat.servicos.map(s => (
                    <button
                      key={s.id}
                      onClick={() => {
                        setServicoId(s.id);
                        setData(null);
                        setHora(null);
                        setAviso(null);
                        setPasso(2);
                      }}
                      className={cn("text-left rounded-2xl border bg-paper p-4 min-h-11 transition-all active:bg-muted/60 hover:border-ametista hover:shadow-sm", servicoId === s.id ? "border-ametista ring-1 ring-ametista/30" : "border-border")}
                    >
                      <div className="flex justify-between gap-3">
                        <span className="font-semibold">{s.nome}</span>
                        <span className="tabular-nums text-sm">{brl(s.precoCentavos)}</span>
                      </div>
                      <p className="text-xs text-muted-foreground mt-1 line-clamp-2">{s.descricao}</p>
                      <p className="mt-2 flex items-center gap-1 whitespace-nowrap text-[11px] text-muted-foreground"><Clock className="h-3 w-3 shrink-0" /> {s.duracaoMin} min</p>
                    </button>
                  ))}
                </div>
              </div>
            ))}
          </div>
        )}

        {passo === 2 && servico && (
          <div className="space-y-5 fade-up">
            {aviso && aviso.tipo !== "reajuste" && (
              <div className="rounded-2xl border border-destructive/30 bg-destructive/5 p-4 text-sm flex gap-3">
                <AlertCircle className="h-4 w-4 text-destructive shrink-0 mt-0.5" />
                <div>
                  <p className="font-semibold">{aviso.tipo === "prazo" ? "Precisamos ajustar o procedimento" : aviso.tipo === "bloqueio" ? "Agendamento online indisponível" : "Horário indisponível"}</p>
                  <p className="text-muted-foreground mt-1">{aviso.motivo}</p>
                  {aviso.substituto && (
                    <Button size="sm" className="mt-3 rounded-full" onClick={() => { setServicoId(aviso.substituto!.id); setAviso(null); }}>
                      Trocar para {aviso.substituto.nome} ({brl(aviso.substituto.precoCentavos)})
                    </Button>
                  )}
                  {aviso.tipo === "bloqueio" && cfg.data && (
                    <a className="mt-3 inline-block text-ametista font-semibold" href={`https://wa.me/${cfg.data.marca.whatsapp.replace(/\D/g, "")}`} target="_blank" rel="noreferrer">Falar no WhatsApp</a>
                  )}
                </div>
              </div>
            )}
            <div className="-mx-5 flex gap-2 overflow-x-auto px-5 pb-1">
              {semanas.slice(0, 4).map((s, i) => (
                <button key={s.label} onClick={() => setSemana(i)} className={cn("h-10 shrink-0 rounded-full border px-4 text-sm font-semibold", semana === i ? "bg-espresso text-ivory border-espresso" : "border-border")}>
                  {s.label}
                </button>
              ))}
            </div>
            {disp.isLoading && <div className="flex items-center gap-2 text-sm text-muted-foreground"><Loader2 className="h-4 w-4 animate-spin" /> Consultando agenda…</div>}
            {disp.data && dias.length === 0 && <p className="text-sm text-muted-foreground">Nenhum dia disponível no momento.</p>}
            <div className="grid gap-2">
              {semanaAtual?.dias.map(d => {
                const aberto = d.liberado && d.slots.length > 0;
                return (
                  <div key={d.data} className={cn("rounded-2xl border bg-paper", data === d.data ? "border-ametista" : "border-border")}>
                    <button
                      disabled={!aberto}
                      onClick={() => { setData(d.data); setHora(null); }}
                      className="flex min-h-14 w-full items-center justify-between px-4 py-3 disabled:opacity-50"
                    >
                      <div className="text-left">
                        <p className="font-semibold">{relativeDay(d.data, hoje)}</p>
                        <p className="text-xs text-muted-foreground">{brDate(d.data)}</p>
                      </div>
                      <span className={cn("text-xs font-semibold", aberto ? "text-sage" : "text-muted-foreground")}>
                        {aberto ? `${d.slots.length} horários` : !d.liberado ? "Libera em breve" : "Lotado"}
                      </span>
                    </button>
                    {data === d.data && aberto && (
                      <div className="px-4 pb-4 grid grid-cols-4 sm:grid-cols-6 gap-2">
                        {d.slots.map(s => (
                          <button
                            key={s.hora}
                            onClick={() => { setHora(s.hora); setPasso(3); }}
                            title={s.motivo ?? undefined}
                            className={cn("h-11 rounded-xl border text-[15px] tabular-nums transition-colors active:bg-blush/60", hora === s.hora ? "bg-ametista text-white border-ametista" : s.recomendado ? "border-sage/50 bg-sage/5" : "border-border hover:border-ametista")}
                          >
                            {s.hora}
                          </button>
                        ))}
                        <p className="col-span-full text-[11px] text-muted-foreground mt-1">
                          Horários em verde encaixam sem deixar janela vazia. {disp.data?.duracaoMin} min reservados.
                        </p>
                      </div>
                    )}
                  </div>
                );
              })}
            </div>
            {cfg.data?.listaEspera.ativo && (
              <div className="rounded-2xl border border-dashed border-brass/60 p-4 space-y-3">
                <p className="text-sm font-semibold">Não achou o horário? Entre na lista de espera.</p>
                <p className="text-xs text-muted-foreground">Você é avisada por WhatsApp assim que alguém cancelar, e tem {cfg.data.listaEspera.expiracaoMin} minutos para confirmar.</p>
                <div className="flex flex-col gap-2 sm:flex-row sm:flex-wrap sm:items-center">
                  <Input type="date" min={hoje} value={data ?? ""} onChange={e => setData(e.target.value)} className="w-full sm:w-auto" />
                  <select value={periodo} onChange={e => setPeriodo(e.target.value as never)} className="h-9 rounded-md border border-input bg-transparent px-3 text-sm">
                    <option value="qualquer">Qualquer horário</option>
                    <option value="manha">Manhã</option>
                    <option value="tarde">Tarde</option>
                  </select>
                  <Button
                    variant="outline"
                    className="rounded-full"
                    disabled={!data || lista.isPending}
                    onClick={() => {
                      if (eu.data) lista.mutate({ dataDesejada: data!, servicoId: servico.id, periodo });
                      else { setModoLista(true); setPasso(4); }
                    }}
                  >
                    {lista.isPending && <Loader2 className="h-4 w-4 animate-spin" />} Entrar na lista
                  </Button>
                </div>
                {!eu.data && <p className="text-[11px] text-muted-foreground">Você fará um cadastro rápido antes de confirmar.</p>}
              </div>
            )}
          </div>
        )}

        {passo === 3 && servico && data && hora && (
          <div className="space-y-6 fade-up">
            <div className="rounded-2xl border border-border bg-paper p-4 flex items-center gap-3">
              <CalendarCheck2 className="h-5 w-5 text-ametista" />
              <div className="text-sm">
                <p className="font-semibold">{servico.nome}</p>
                <p className="text-muted-foreground">{relativeDay(data, hoje)}, {brDate(data)} às {hora}</p>
              </div>
            </div>
            <div className="space-y-2">
              <Label>Escolha uma inspiração do álbum (opcional)</Label>
              <div className="-mx-5 flex gap-3 overflow-x-auto px-5 pb-2">
                {inspiracoes.data?.map(i => (
                  <button key={i.id} onClick={() => setInspiracaoId(inspiracaoId === i.id ? null : i.id)} className={cn("w-32 shrink-0 rounded-xl border-2 overflow-hidden", inspiracaoId === i.id ? "border-ametista" : "border-transparent")}>
                    <img src={i.url} alt={i.titulo} className="aspect-[3/4] w-full object-cover" />
                  </button>
                ))}
              </div>
            </div>
            <div className="space-y-2">
              <Label htmlFor="ref">Link da foto de referência (Instagram, Pinterest…)</Label>
              <Input id="ref" placeholder="https://…" value={referenciaUrl} onChange={e => setReferenciaUrl(e.target.value)} />
            </div>
            <div className="space-y-2">
              <Label htmlFor="obs">Observações (cor, formato, se pode cortar unha…)</Label>
              <Textarea id="obs" rows={3} value={observacoes} onChange={e => setObservacoes(e.target.value)} />
            </div>
            {eu.data && fidelidade.data && fidelidade.data.saldo >= (cfg.data?.fidelidade.saldoMinimoResgate ?? Infinity) && (
              <label className="flex items-start gap-3 rounded-2xl border border-border bg-paper p-4">
                <Checkbox checked={usarFidelidade} onCheckedChange={v => setUsarFidelidade(!!v)} className="mt-0.5" />
                <span className="text-sm">
                  Usar meu saldo ({cfg.data?.fidelidade.modelo === "cashback" ? brl(fidelidade.data.saldo) : `${fidelidade.data.saldo} pts`})
                  {fidelidade.data.desconto ? ` — desconto de ${brl(fidelidade.data.desconto)} neste horário` : ""}
                </span>
              </label>
            )}
            <Button size="lg" className="w-full rounded-full" onClick={() => setPasso(4)}>
              Continuar
            </Button>
          </div>
        )}

        {passo === 4 && servico && (
          <div className="space-y-6 fade-up">
            {aviso?.reajuste && (
              <label className="flex items-start gap-3 rounded-2xl border border-brass/60 bg-brass/10 p-4">
                <Checkbox checked={aceiteReajuste} onCheckedChange={v => setAceiteReajuste(!!v)} className="mt-0.5" />
                <span className="text-sm">{aviso.motivo}</span>
              </label>
            )}
            {!eu.data && !modoLista && (
              <div className="grid gap-4 sm:grid-cols-2">
                <div className="space-y-1.5 sm:col-span-2">
                  <Label>Nome completo</Label>
                  <Input value={nome} onChange={e => setNome(e.target.value)} autoComplete="name" />
                </div>
                <div className="space-y-1.5">
                  <Label>WhatsApp</Label>
                  <Input inputMode="tel" placeholder="(47) 99999-9999" value={whatsapp} onChange={e => setWhatsapp(phoneMask(e.target.value))} />
                </div>
                <div className="space-y-1.5">
                  <Label>E-mail (opcional)</Label>
                  <Input type="email" value={email} onChange={e => setEmail(e.target.value)} />
                </div>
                <div className="space-y-1.5">
                  <Label>Aniversário (ganha cupom)</Label>
                  <Input type="date" value={nascimento} onChange={e => setNascimento(e.target.value)} />
                </div>
                <div className="space-y-1.5">
                  <Label>Quem te indicou? (opcional)</Label>
                  <Input value={indicadaPor} onChange={e => setIndicadaPor(e.target.value)} />
                </div>
              </div>
            )}
            {!eu.data && !modoLista && !enviado && (
              <Button className="w-full rounded-full" disabled={nome.trim().length < 2 || whatsapp.replace(/\D/g, "").length < 10 || pedirCodigo.isPending} onClick={() => pedirCodigo.mutate({ whatsapp, finalidade: "cadastro" })}>
                {pedirCodigo.isPending && <Loader2 className="h-4 w-4 animate-spin" />} Receber código no WhatsApp
              </Button>
            )}
            {!eu.data && !modoLista && enviado && (
              <div className="space-y-4">
                <div className="space-y-1.5">
                  <Label>Código recebido</Label>
                  <Input inputMode="numeric" maxLength={6} value={codigo} onChange={e => setCodigo(e.target.value.replace(/\D/g, "").slice(0, 6))} className="h-14 text-center text-xl tracking-[0.5em] sm:h-9 sm:text-lg" />
                  <button className="inline-flex min-h-10 items-center text-sm text-ametista" onClick={() => pedirCodigo.mutate({ whatsapp, finalidade: "cadastro" })}>Reenviar código</button>
                </div>
                <div className="rounded-2xl border border-border bg-paper p-4 space-y-3">
                  <p className="text-[11px] uppercase tracking-[0.22em] text-brass font-semibold">Termo de compromisso · {cfg.data?.termo.versao}</p>
                  {cfg.data?.termo.itens.map((item, i) => (
                    <label key={i} className="flex items-start gap-3 py-1 text-sm leading-relaxed">
                      <Checkbox checked={aceites[i] ?? false} onCheckedChange={v => setAceites(a => a.map((x, j) => (j === i ? !!v : x)))} className="mt-0.5" />
                      <span>{item}</span>
                    </label>
                  ))}
                </div>
              </div>
            )}
            {eu.data && (
              <div className="rounded-2xl border border-border bg-paper p-4 text-sm">
                Reservando como <strong>{eu.data.nome}</strong>. A confirmação chega no seu WhatsApp.
              </div>
            )}
            <div className="rounded-2xl border border-border bg-paper p-4 text-sm flex justify-between">
              <span>{servico.nome}</span>
              <span className="tabular-nums font-semibold">{brl(servico.precoCentavos)}</span>
            </div>
            {modoLista ? (
              <Button
                className="w-full rounded-full"
                disabled={lista.isPending || cadastrar.isPending || (!eu.data && (!enviado || codigo.length < 6 || !todosAceites))}
                onClick={async () => {
                  if (!data || !servicoId) return;
                  try {
                    if (!eu.data) {
                      await cadastrar.mutateAsync({
                        nome, whatsapp, email, nascimento, canalPreferido: "whatsapp", indicadaPor: indicadaPor || undefined, consentLembretes: true, consentPromo: true,
                        termo: { versao: cfg.data!.termo.versao, itens: cfg.data!.termo.itens.map((item, i) => ({ item, aceito: !!aceites[i] })) },
                        codigo,
                      });
                      utils.portal.eu.invalidate();
                    }
                    await lista.mutateAsync({ dataDesejada: data, servicoId, periodo });
                  } catch (e) {
                    toast.error((e as Error).message);
                  }
                }}
              >
                Entrar na lista de espera
              </Button>
            ) : (
              <Button
                size="lg"
                className="w-full rounded-full"
                disabled={agendar.isPending || (!eu.data && (!enviado || codigo.length < 6 || !todosAceites))}
                onClick={confirmar}
              >
                {agendar.isPending && <Loader2 className="h-4 w-4 animate-spin" />}
                {eu.data ? "Confirmar agendamento" : "Concluir cadastro e agendar"}
              </Button>
            )}
            {!eu.data && (
              <p className="text-center text-xs text-muted-foreground">
                Já é cliente? <Link href="/conta?entrar=1" className="text-ametista font-semibold">Entrar pelo WhatsApp</Link>
              </p>
            )}
          </div>
        )}

        {passo === 5 && (
          <div className="fade-up space-y-5">
            <div className="rounded-[2rem] border border-border bg-paper p-6 sm:p-8 text-center space-y-3">
              <CheckCircle2 className="mx-auto h-10 w-10 text-sage" />
              <p className="font-display text-2xl">{resultado ? "Seu horário está reservado." : "Você entrou na lista de espera."}</p>
              {resultado && servico && data && hora ? (
                <p className="text-muted-foreground text-sm">
                  {servico.nome} · {brDate(data)} às {hora}. Total {brl(resultado.valorFinalCentavos)}
                  {resultado.descontoCentavos > 0 ? ` (desconto de ${brl(resultado.descontoCentavos)} do seu saldo)` : ""}.
                </p>
              ) : (
                <p className="text-muted-foreground text-sm">Avisamos pelo WhatsApp quando abrir uma vaga.</p>
              )}
              {resultado?.reajusteAviso && <p className="text-xs text-brass font-semibold">{resultado.reajusteAviso}</p>}
              {resultado?.exigeSinal && (
                <div className="rounded-2xl bg-blush/50 p-4 text-sm text-left">
                  <p className="font-semibold">Envie o sinal de {brl(resultado.sinalCentavos)} via Pix</p>
                  <p className="text-muted-foreground mt-1">Chave: <strong>{cfg.data?.marca.chavePix}</strong>. Seu horário é confirmado após o pagamento.</p>
                </div>
              )}
              <p className="text-xs text-muted-foreground">Vamos te mandar o link do álbum e os lembretes automáticos.</p>
            </div>
            <div className="grid gap-3 sm:grid-cols-2">
              <Button asChild variant="outline" className="rounded-full"><Link href="/conta">Ver meus agendamentos</Link></Button>
              <Button asChild className="rounded-full"><Link href="/inspiracoes">Escolher inspiração</Link></Button>
            </div>
            <button className="w-full text-sm text-muted-foreground" onClick={() => navigate("/")}><Sparkles className="inline h-3 w-3" /> Voltar ao início</button>
          </div>
        )}
      </div>
    </PortalLayout>
  );
}

type AnyService = { id: number; precoCentavos: number; nome?: string };
function servicoAtual(catalogo: { servicos: AnyService[] }[] | undefined, id: number | null) {
  if (!catalogo || !id) return null;
  for (const c of catalogo) for (const s of c.servicos) if (s.id === id) return s;
  return null;
}

