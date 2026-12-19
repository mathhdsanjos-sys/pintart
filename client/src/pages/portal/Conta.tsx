import PortalLayout from "@/components/portal/PortalLayout";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Switch } from "@/components/ui/switch";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { trpc } from "@/lib/trpc";
import { brl, brDate, dateTime, PAGAMENTO_LABEL, phoneMask, relativeDay, STATUS_LABEL, todayLocal } from "@/lib/format";
import { cn } from "@/lib/utils";
import { CalendarClock, Gift, Heart, Loader2, LogOut, Sparkles, Star } from "lucide-react";
import { useState } from "react";
import { toast } from "sonner";
import { Link, useSearch } from "wouter";

export function Conta() {
  const search = useSearch();
  const utils = trpc.useUtils();
  const eu = trpc.portal.eu.useQuery();
  const me = trpc.cliente.me.useQuery(undefined, { retry: false, enabled: !!eu.data });
  const ags = trpc.cliente.agendamentos.useQuery(undefined, { retry: false, enabled: !!eu.data });
  const fid = trpc.cliente.fidelidade.useQuery(undefined, { retry: false, enabled: !!eu.data });
  const ind = trpc.cliente.indicacao.useQuery(undefined, { retry: false, enabled: !!eu.data });
  const cancelar = trpc.cliente.cancelar.useMutation({ onSuccess: r => { toast.success("Agendamento cancelado."); if ("ocorrencia" in r && r.ocorrencia) toast.info("Como o cancelamento foi com menos de 24h, registramos uma ocorrência."); utils.cliente.agendamentos.invalidate(); }, onError: e => toast.error(e.message) });
  const sairLista = trpc.cliente.sairListaEspera.useMutation({ onSuccess: () => utils.cliente.agendamentos.invalidate() });
  const sair = trpc.portal.sair.useMutation({ onSuccess: () => { utils.portal.eu.invalidate(); utils.cliente.invalidate(); } });
  const salvar = trpc.cliente.atualizar.useMutation({ onSuccess: () => { toast.success("Dados atualizados."); utils.cliente.me.invalidate(); } });

  const [entrar, setEntrar] = useState(search.includes("entrar=1"));
  const [whatsapp, setWhatsapp] = useState("");
  const [enviado, setEnviado] = useState(false);
  const [codigo, setCodigo] = useState("");
  const pedir = trpc.portal.pedirCodigo.useMutation({
    onSuccess: r => {
      if (!r.ok) return toast.error(r.error);
      setEnviado(true);
      if (r.demoCodigo) { setCodigo(r.demoCodigo); toast.info(`Modo demonstração: seu código é ${r.demoCodigo}`); } else toast.success("Enviamos o código no WhatsApp.");
    },
    onError: e => toast.error(e.message),
  });
  const entrarM = trpc.portal.entrar.useMutation({ onSuccess: () => { setEntrar(false); utils.portal.eu.invalidate(); utils.cliente.invalidate(); }, onError: e => toast.error(e.message) });

  if (!eu.data) {
    return (
      <PortalLayout>
        <div className="mx-auto max-w-md px-5 pt-10 sm:pt-14 space-y-6 fade-up">
          <div className="space-y-2 text-center">
            <Sparkles className="mx-auto h-6 w-6 text-ametista" />
            <h1 className="font-display text-3xl">Sua conta Pintart</h1>
            <p className="text-sm text-muted-foreground">Entre com o código que enviamos no seu WhatsApp. Sem senha.</p>
          </div>
          <div className="rounded-3xl border border-border bg-paper p-6 space-y-4">
            <div className="space-y-1.5">
              <Label>WhatsApp</Label>
              <Input inputMode="tel" placeholder="(47) 99999-9999" value={whatsapp} onChange={e => setWhatsapp(phoneMask(e.target.value))} />
            </div>
            {!enviado ? (
              <Button className="w-full rounded-full" disabled={whatsapp.replace(/\D/g, "").length < 10 || pedir.isPending} onClick={() => pedir.mutate({ whatsapp, finalidade: "login" })}>
                {pedir.isPending && <Loader2 className="h-4 w-4 animate-spin" />} Receber código
              </Button>
            ) : (
              <>
                <div className="space-y-1.5">
                  <Label>Código</Label>
                  <Input inputMode="numeric" maxLength={6} value={codigo} onChange={e => setCodigo(e.target.value.replace(/\D/g, ""))} className="h-14 text-center text-xl tracking-[0.5em] sm:h-9 sm:text-lg" />
                </div>
                <Button className="w-full rounded-full" disabled={codigo.length < 6 || entrarM.isPending} onClick={() => entrarM.mutate({ whatsapp, codigo })}>
                  {entrarM.isPending && <Loader2 className="h-4 w-4 animate-spin" />} Entrar
                </Button>
              </>
            )}
          </div>
          <p className="text-center text-sm text-muted-foreground">
            Primeira vez? <Link href="/agendar" className="text-ametista font-semibold">Faça o cadastro ao agendar</Link>.
          </p>
        </div>
      </PortalLayout>
    );
  }

  const hoje = todayLocal();
  const proximos = (ags.data ?? []).filter(a => ["pendente", "confirmado"].includes(a.status) && a.data >= hoje).sort((a, b) => a.data.localeCompare(b.data));
  const historico = (ags.data ?? []).filter(a => !proximos.includes(a));

  return (
    <PortalLayout>
      <div className="mx-auto max-w-3xl px-5 pt-6 sm:pt-8 space-y-6">
        <div className="flex items-start justify-between gap-4">
          <div>
            <p className="text-[11px] uppercase tracking-[0.28em] text-brass font-semibold">Olá</p>
            <h1 className="font-display text-3xl">{me.data?.nome.split(" ")[0] ?? eu.data.nome.split(" ")[0]}</h1>
          </div>
          <Button variant="ghost" size="sm" onClick={() => sair.mutate()} className="text-muted-foreground"><LogOut className="h-4 w-4" /> Sair</Button>
        </div>

        <div className="grid gap-3 grid-cols-2 sm:grid-cols-3">
          <div className="rounded-2xl border border-border bg-paper p-4">
            <p className="text-[11px] text-muted-foreground uppercase tracking-wider">Saldo</p>
            <p className="font-display text-2xl text-ametista">{fid.data ? (fid.data.cfg.modelo === "cashback" ? brl(fid.data.saldo) : `${fid.data.saldo} pts`) : "—"}</p>
          </div>
          <div className="rounded-2xl border border-border bg-paper p-4">
            <p className="text-[11px] text-muted-foreground uppercase tracking-wider">Próxima manutenção</p>
            <p className="font-display text-2xl">{me.data?.proximaManutencaoEm ? brDate(me.data.proximaManutencaoEm) : "—"}</p>
          </div>
          <div className="rounded-2xl border border-border bg-paper p-4 col-span-2 sm:col-span-1">
            <p className="text-[11px] text-muted-foreground uppercase tracking-wider">Atendimentos</p>
            <p className="font-display text-2xl">{me.data?.totalAtendimentos ?? 0}</p>
          </div>
        </div>

        <Tabs defaultValue="agenda">
          <TabsList className="grid w-full grid-cols-4 p-1">
            <TabsTrigger value="agenda">Agenda</TabsTrigger>
            <TabsTrigger value="historico">Histórico</TabsTrigger>
            <TabsTrigger value="fidelidade">Saldo</TabsTrigger>
            <TabsTrigger value="dados">Dados</TabsTrigger>
          </TabsList>
          <TabsContent value="agenda" className="space-y-3 pt-4">
            {proximos.length === 0 && (
              <div className="rounded-2xl border border-dashed border-border p-6 text-center text-sm text-muted-foreground">
                Nenhum horário reservado. <Link href="/agendar" className="text-ametista font-semibold">Agendar agora</Link>
              </div>
            )}
            {proximos.map(a => (
              <div key={a.id} className="rounded-2xl border border-border bg-paper p-4 space-y-2">
                <div className="flex justify-between gap-3">
                  <div>
                    <p className="font-semibold">{a.servico}</p>
                    <p className="text-sm text-muted-foreground">{relativeDay(a.data, hoje)}, {brDate(a.data)} às {a.horaInicio}</p>
                  </div>
                  <div className="text-right">
                    <span className={cn("text-[11px] font-semibold rounded-full px-2 py-0.5", a.status === "confirmado" ? "bg-sage/15 text-sage" : "bg-brass/15 text-brass")}>{STATUS_LABEL[a.status]}</span>
                    {a.sinalStatus === "pendente" && <p className="text-[11px] text-destructive mt-1">Sinal {brl(a.sinalCentavos)} pendente</p>}
                  </div>
                </div>
                <div className="flex flex-wrap gap-2 pt-1">
                  <Button asChild size="sm" variant="outline" className="rounded-full"><Link href="/inspiracoes">Ver álbum</Link></Button>
                  <Button size="sm" variant="ghost" className="rounded-full text-destructive" onClick={() => confirm("Cancelar este agendamento? Cancelamentos com menos de 24h registram uma ocorrência.") && cancelar.mutate({ id: a.id, motivo: "Cancelado pelo portal" })}>Cancelar</Button>
                </div>
              </div>
            ))}
            {(ags.data ?? []).filter(a => ["aguardando", "notificada"].includes(a.status)).map(() => null)}
          </TabsContent>
          <TabsContent value="historico" className="space-y-2 pt-4">
            {historico.map(a => (
              <div key={a.id} className="flex items-center justify-between rounded-xl border border-border bg-paper px-4 py-3 text-sm">
                <div>
                  <p className="font-medium">{a.servico}</p>
                  <p className="text-xs text-muted-foreground">{brDate(a.data)} · {a.status === "concluido" && a.formaPagamento !== "nao_informado" ? PAGAMENTO_LABEL[a.formaPagamento] : STATUS_LABEL[a.status]}</p>
                </div>
                <span className="tabular-nums">{a.status === "concluido" ? brl(a.valorFinalCentavos) : ""}</span>
              </div>
            ))}
          </TabsContent>
          <TabsContent value="fidelidade" className="space-y-3 pt-4">
            <div className="rounded-2xl bg-espresso text-ivory p-5 flex items-center gap-4">
              <Gift className="h-8 w-8 text-brass" />
              <div>
                <p className="font-display text-3xl">{fid.data ? (fid.data.cfg.modelo === "cashback" ? brl(fid.data.saldo) : `${fid.data.saldo} pts`) : "—"}</p>
                <p className="text-xs text-ivory/70">
                  {fid.data?.cfg.modelo === "cashback" ? `${fid.data.cfg.cashbackPercentual}% de cada atendimento vira saldo` : `${fid.data?.cfg.pontosPorReal ?? 1} ponto por real`}. Usa a partir de {fid.data ? (fid.data.cfg.modelo === "cashback" ? brl(fid.data.cfg.saldoMinimoResgate) : `${fid.data.cfg.saldoMinimoResgate} pts`) : "—"}.
                </p>
              </div>
            </div>
            {fid.data?.movimentos.map(m => (
              <div key={m.id} className="flex justify-between text-sm border-b border-border/60 py-2">
                <div>
                  <p>{m.motivo}</p>
                  <p className="text-[11px] text-muted-foreground">{dateTime(m.criadoEm)}{m.expiraEm ? ` · expira ${brDate(m.expiraEm)}` : ""}</p>
                </div>
                <span className={cn("tabular-nums font-semibold", m.tipo === "resgate" ? "text-destructive" : "text-sage")}>
                  {m.tipo === "resgate" ? "−" : "+"}{fid.data.cfg.modelo === "cashback" ? brl(Math.abs(m.valor)) : `${Math.abs(m.valor)} pts`}
                </span>
              </div>
            ))}
          </TabsContent>
          <TabsContent value="dados" className="pt-4 space-y-4">
            {me.data && (
              <DadosForm
                inicial={{ nome: me.data.nome, email: me.data.email ?? "", nascimento: me.data.nascimento ?? "", canalPreferido: me.data.canalPreferido, consentLembretes: me.data.consentLembretes, consentPromo: me.data.consentPromo }}
                onSalvar={v => salvar.mutate(v)}
                pendente={salvar.isPending}
              />
            )}
            {ind.data && (
              <div className="rounded-2xl border border-border bg-paper p-4 space-y-2">
                <p className="font-semibold flex items-center gap-2"><Heart className="h-4 w-4 text-ametista" /> Indique uma amiga</p>
                <p className="text-sm text-muted-foreground">
                  Ao agendar, ela coloca seu primeiro nome como indicação e você ganha {ind.data.modelo === "cashback" ? brl(ind.data.bonus) : `${ind.data.bonus} pts`}.
                </p>
                <div className="flex items-center gap-2 text-sm">
                  <Star className="h-4 w-4 text-brass" /> Já indicou: {ind.data.indicadas.length}
                </div>
              </div>
            )}
          </TabsContent>
        </Tabs>

        <Dialog open={entrar} onOpenChange={setEntrar}>
          <DialogContent><DialogHeader><DialogTitle>Entrar</DialogTitle></DialogHeader></DialogContent>
        </Dialog>
        <p className="text-center text-xs text-muted-foreground flex items-center justify-center gap-1"><CalendarClock className="h-3 w-3" /> {sairLista.isPending ? "Atualizando…" : ""}</p>
      </div>
    </PortalLayout>
  );
}

function DadosForm({
  inicial,
  onSalvar,
  pendente,
}: {
  inicial: { nome: string; email: string; nascimento: string; canalPreferido: "whatsapp" | "email" | "ambos"; consentLembretes: boolean; consentPromo: boolean };
  onSalvar: (v: typeof inicial) => void;
  pendente: boolean;
}) {
  const [v, setV] = useState(inicial);
  return (
    <div className="rounded-2xl border border-border bg-paper p-4 space-y-3">
      <div className="grid gap-3 sm:grid-cols-2">
        <div className="space-y-1.5"><Label>Nome</Label><Input value={v.nome} onChange={e => setV({ ...v, nome: e.target.value })} /></div>
        <div className="space-y-1.5"><Label>E-mail</Label><Input type="email" value={v.email} onChange={e => setV({ ...v, email: e.target.value })} /></div>
        <div className="space-y-1.5"><Label>Nascimento</Label><Input type="date" value={v.nascimento} onChange={e => setV({ ...v, nascimento: e.target.value })} /></div>
        <div className="space-y-1.5">
          <Label>Prefiro receber por</Label>
          <select value={v.canalPreferido} onChange={e => setV({ ...v, canalPreferido: e.target.value as never })} className="h-11 sm:h-9 w-full rounded-md border border-input bg-transparent px-3 text-sm">
            <option value="whatsapp">WhatsApp</option>
            <option value="email">E-mail</option>
            <option value="ambos">Ambos</option>
          </select>
        </div>
      </div>
      <label className="flex items-center justify-between text-sm"><span>Lembretes e confirmações</span><Switch checked={v.consentLembretes} onCheckedChange={c => setV({ ...v, consentLembretes: c })} /></label>
      <label className="flex items-center justify-between text-sm"><span>Novidades, vagas e promoções</span><Switch checked={v.consentPromo} onCheckedChange={c => setV({ ...v, consentPromo: c })} /></label>
      <Button size="sm" className="rounded-full" disabled={pendente} onClick={() => onSalvar(v)}>Salvar</Button>
    </div>
  );
}
