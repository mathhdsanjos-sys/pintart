import { Wordmark } from "@/components/Brand";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { trpc } from "@/lib/trpc";
import { brDate, brl } from "@/lib/format";
import { uploadFile } from "@/lib/upload";
import { cn } from "@/lib/utils";
import { CheckCircle2, Loader2, Timer } from "lucide-react";
import { useEffect, useState } from "react";
import { toast } from "sonner";
import { Link, Redirect, useParams } from "wouter";

function Shell({ children }: { children: React.ReactNode }) {
  return (
    <div className="min-h-dvh bg-background grain">
      <header className="mx-auto flex h-14 max-w-lg items-center px-5"><Link href="/"><Wordmark /></Link></header>
      <main className="mx-auto max-w-lg px-5 pb-16">{children}</main>
    </div>
  );
}

function useContagem(d: Date | string | null | undefined) {
  const [agora, setAgora] = useState(Date.now());
  useEffect(() => {
    const t = setInterval(() => setAgora(Date.now()), 15_000);
    return () => clearInterval(t);
  }, []);
  if (!d) return null;
  const ms = new Date(d).getTime() - agora;
  if (ms <= 0) return "expirado";
  const m = Math.floor(ms / 60000);
  return `${Math.floor(m / 60)}h${String(m % 60).padStart(2, "0")}`;
}

export function RedirecionarLembrete() {
  const { token } = useParams<{ token: string }>();
  return <Redirect to={`/lembrete/${token}`} replace />;
}

export function Confirmar() {
  const { token } = useParams<{ token: string }>();
  const q = trpc.portal.vaga.useQuery({ token }, { refetchInterval: 30_000 });
  const conf = trpc.portal.confirmarVaga.useMutation({ onSuccess: () => q.refetch(), onError: e => toast.error(e.message) });
  const restante = useContagem(q.data?.expiraEm);

  return (
    <Shell>
      <div className="pt-8 space-y-5 fade-up">
        {q.isLoading && <p className="text-sm text-muted-foreground">Verificando vaga…</p>}
        {q.data === null && <p className="text-sm">Link inválido. <Link href="/agendar" className="text-ametista">Ver a agenda</Link></p>}
        {q.data && (
          <>
            <p className="text-[11px] uppercase tracking-[0.28em] text-brass font-semibold">Lista de espera</p>
            <h1 className="font-display text-[2rem] leading-tight sm:text-4xl">{q.data.cliente}, abriu vaga!</h1>
            <p className="text-muted-foreground">
              {q.data.servico} · <strong className="text-foreground">{brDate(q.data.data)} às {q.data.hora}</strong>
            </p>
            {q.data.status === "confirmada" || conf.data?.ok ? (
              <div className="rounded-3xl border border-sage/40 bg-sage/10 p-6 space-y-2">
                <CheckCircle2 className="h-7 w-7 text-sage" />
                <p className="font-display text-2xl">Confirmado!</p>
                <p className="text-sm text-muted-foreground">Seu horário está reservado. Lembretes seguem no WhatsApp.</p>
                {q.data.status !== "confirmada" && q.data.status === "notificada" && <p className="text-xs text-muted-foreground">Se você tinha outro horário reservado, ele foi trocado por este.</p>}
                <Button asChild variant="outline" className="rounded-full mt-2"><Link href="/conta">Ver meus agendamentos</Link></Button>
              </div>
            ) : q.data.expirada || restante === "expirado" ? (
              <div className="rounded-3xl border border-border bg-paper p-6 space-y-2">
                <Timer className="h-6 w-6 text-muted-foreground" />
                <p className="font-semibold">O prazo desta vaga expirou.</p>
                <p className="text-sm text-muted-foreground">A vaga foi liberada para as próximas da lista. Quer agendar outro horário?</p>
                <Button asChild className="rounded-full"><Link href="/agendar">Ver agenda</Link></Button>
              </div>
            ) : (
              <div className="rounded-3xl border border-border bg-paper p-6 space-y-3">
                <p className="text-sm flex items-center gap-2"><Timer className="h-4 w-4 text-ametista" /> Confirme em até {restante ?? "45 min"}.</p>
                <p className="text-xs text-muted-foreground">Troca inteligente: se você já tinha um horário de garantia, ele é liberado automaticamente e você fica com a vaga nova.</p>
                <Button className="w-full rounded-full" size="lg" disabled={conf.isPending} onClick={() => conf.mutate({ token })}>
                  {conf.isPending && <Loader2 className="h-4 w-4 animate-spin" />} Quero este horário
                </Button>
                {conf.data && !conf.data.ok && <p className="text-sm text-destructive">{conf.data.motivo}</p>}
                <Link href="/agendar" className="block text-center text-sm text-muted-foreground">Prefiro outro horário</Link>
              </div>
            )}
          </>
        )}
      </div>
    </Shell>
  );
}

export function Lembrete() {
  const { token } = useParams<{ token: string }>();
  const q = trpc.portal.lembrete.useQuery({ token });
  const resp = trpc.portal.responderLembrete.useMutation({ onSuccess: r => { if (r.ok) setResposta(r.status); }, onError: e => toast.error(e.message) });
  const [resposta, setResposta] = useState<string | null>(null);
  const [reparo, setReparo] = useState(false);
  const [qtd, setQtd] = useState(1);
  const [dor, setDor] = useState(false);
  const [desc, setDesc] = useState(false);
  const [obs, setObs] = useState("");
  const cfg = trpc.portal.config.useQuery(undefined, { enabled: false });
  const [foto, setFoto] = useState<File | null>(null);
  const [enviando, setEnviando] = useState(false);
  const rep = trpc.portal.reparo.useMutation();

  if (!q.data) return <Shell><div className="pt-10 text-sm text-muted-foreground">{q.isLoading ? "Carregando…" : "Link não encontrado."}</div></Shell>;
  const a = q.data;

  async function enviarReparo() {
    setEnviando(true);
    try {
      let fotoKey: string | undefined;
      if (foto) fotoKey = (await uploadFile(foto, "reparo_foto", token)).chave;
      const r = await rep.mutateAsync({ token, quantidadeUnhas: qtd, dor, descolamento: desc, observacao: obs || undefined, fotoKey });
      setResposta(r.ok ? (r.cabe ? "reparo_encaixe" : "reparo_remarcar") : null);
      if (!r.ok) toast.error(r.motivo);
    } catch (e) {
      toast.error((e as Error).message);
    } finally {
      setEnviando(false);
    }
  }

  return (
    <Shell>
      <div className="pt-8 space-y-5 fade-up">
        <p className="text-[11px] uppercase tracking-[0.28em] text-brass font-semibold">Seu horário</p>
        <h1 className="font-display text-[2rem] leading-tight sm:text-4xl">{a.cliente}, {brDate(a.data)} às {a.hora}</h1>
        <p className="text-muted-foreground">{a.servico} · {a.duracaoMin} min · {brl(a.valor)}</p>
        <p className="text-xs text-muted-foreground">Tolerância de atraso: {cfg.data?.faltas.toleranciaAtrasoMin ?? 15} minutos. Precisa avisar algo? É por aqui.</p>

        {!a.podeAlterar && !resposta && (
          <div className="rounded-2xl border border-border bg-paper p-4 text-sm text-muted-foreground">
            {a.status === "concluido" ? "Atendimento já realizado. Obrigada!" : a.status === "cancelado" ? "Este agendamento foi cancelado." : a.status === "faltou" ? "Registramos sua falta." : `Status: ${a.status}`}
          </div>
        )}

        {a.podeAlterar && !resposta && !reparo && (
          <div className="grid gap-3">
            <Button size="lg" className="rounded-full" disabled={resp.isPending} onClick={() => resp.mutate({ token, acao: "confirmar" })}>1 · Confirmo meu horário</Button>
            <Button size="lg" variant="outline" className="rounded-full" onClick={() => resp.mutate({ token, acao: "reagendar", motivo: "Reagendar pelo link" })}>2 · Preciso reagendar</Button>
            <Button size="lg" variant="outline" className="rounded-full" onClick={() => resp.mutate({ token, acao: "cancelar", motivo: "Cancelado pelo link" })}>3 · Cancelar</Button>
            <Button size="lg" variant="secondary" className="rounded-full" onClick={() => setReparo(true)}>4 · Alguma unha quebrou</Button>
          </div>
        )}

        {reparo && !resposta && (
          <div className="rounded-3xl border border-border bg-paper p-5 space-y-4">
            <h2 className="font-display text-2xl">Reparo de unha</h2>
            <div className="space-y-2">
              <Label>Quantas unhas quebraram?</Label>
              <div className="flex gap-2">
                {[1, 2, 3, 4, 5].map(n => (
                  <button key={n} onClick={() => setQtd(n)} className={cn("h-12 w-12 rounded-full border text-base tabular-nums", qtd === n ? "bg-ametista text-white border-ametista" : "border-border")}>{n}</button>
                ))}
              </div>
              <p className="text-[11px] text-muted-foreground">Mais que 5? Considere uma manutenção.</p>
            </div>
            <label className="flex min-h-11 items-center gap-2 text-sm"><Checkbox checked={dor} onCheckedChange={v => setDor(!!v)} /> Estou sentindo dor</label>
            <label className="flex min-h-11 items-center gap-2 text-sm"><Checkbox checked={desc} onCheckedChange={v => setDesc(!!v)} /> Há descolamento</label>
            <div className="space-y-1.5">
              <Label>Foto (opcional)</Label>
              <Input type="file" accept="image/*" onChange={e => setFoto(e.target.files?.[0] ?? null)} />
            </div>
            <Textarea rows={2} placeholder="O que aconteceu?" value={obs} onChange={e => setObs(e.target.value)} />
            <p className="text-xs text-muted-foreground">Encaixe estimado: +{qtd * a.reparoMinutosPorUnha} min · {brl(qtd * a.reparoCustoPorUnhaCentavos)} por unha.</p>
            <div className="flex gap-2">
              <Button variant="ghost" className="rounded-full" onClick={() => setReparo(false)}>Voltar</Button>
              <Button className="rounded-full flex-1" disabled={enviando} onClick={enviarReparo}>{enviando && <Loader2 className="h-4 w-4 animate-spin" />} Enviar pedido</Button>
            </div>
          </div>
        )}

        {resposta && (
          <div className="rounded-3xl border border-sage/40 bg-sage/10 p-6 space-y-2">
            <CheckCircle2 className="h-7 w-7 text-sage" />
            {resposta === "confirmado" && <><p className="font-display text-2xl">Confirmado!</p><p className="text-sm text-muted-foreground">Te esperamos. Vai chegar outro lembrete 2 horas antes.</p></>}
            {resposta === "cancelado" && <><p className="font-display text-2xl">Cancelado.</p><p className="text-sm text-muted-foreground">O horário foi liberado para a lista de espera.</p></>}
            {resposta === "reagendar" && <><p className="font-display text-2xl">Vamos reagendar.</p><p className="text-sm text-muted-foreground">Seu horário foi liberado. Escolha o novo dia quando quiser.</p><Button asChild className="rounded-full mt-2"><Link href="/agendar">Escolher novo horário</Link></Button></>}
            {resposta === "reparo_encaixe" && <><p className="font-display text-2xl">Encaixamos o reparo!</p><p className="text-sm text-muted-foreground">Seu horário ganhou tempo extra e o valor foi ajustado. Você recebe a confirmação por WhatsApp.</p></>}
            {resposta === "reparo_remarcar" && <><p className="font-display text-2xl">Recebemos seu pedido.</p><p className="text-sm text-muted-foreground">Não cabe no mesmo horário — a profissional vai combinar o melhor encaixe com você.</p></>}
          </div>
        )}
      </div>
    </Shell>
  );
}
