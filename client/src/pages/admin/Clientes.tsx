import AdminLayout from "@/components/admin/AdminLayout";
import { baixarCsv, Empty, Panel, statusTone, Tag } from "@/components/admin/Kit";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Dialog, DialogContent, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Textarea } from "@/components/ui/textarea";
import { trpc } from "@/lib/trpc";
import { brDate, brl, dateTime, DISPARO_LABEL, phoneMask, STATUS_LABEL, todayLocal, UNHA_STATUS_LABEL, DEDOS_LABEL } from "@/lib/format";
import { Download, Plus, Search } from "lucide-react";
import { useState } from "react";
import { toast } from "sonner";
import { Link, useParams } from "wouter";

export function Clientes() {
  const [busca, setBusca] = useState("");
  const [filtro, setFiltro] = useState<"todos" | "aniversario_mes" | "bloqueadas" | "inativas">("todos");
  const q = trpc.admin.clientes.lista.useQuery({ busca: busca || undefined, filtro });
  const csv = trpc.admin.clientes.exportCsv.useQuery(undefined, { enabled: false });
  const [novo, setNovo] = useState(false);
  return (
    <AdminLayout
      title="Clientes"
      subtitle={`${q.data?.length ?? 0} cadastradas`}
      actions={
        <div className="flex gap-2">
          <Button size="sm" variant="outline" className="rounded-full" onClick={async () => { const r = await csv.refetch(); if (r.data) baixarCsv(r.data.nome, r.data.csv); }}>
            <Download className="h-4 w-4" /> <span className="hidden sm:inline">CSV</span>
          </Button>
          <Button size="sm" className="rounded-full" onClick={() => setNovo(true)}><Plus className="h-4 w-4" /> <span className="hidden sm:inline">Cliente</span></Button>
        </div>
      }
    >
      <div className="flex flex-wrap items-center gap-2 mb-4">
        <div className="relative w-full min-w-0 sm:flex-1 sm:min-w-56">
          <Search className="absolute left-3 top-1/2 -translate-y-1/2 h-4 w-4 text-muted-foreground" />
          <Input value={busca} onChange={e => setBusca(e.target.value)} placeholder="Nome, WhatsApp ou e-mail" className="pl-9" />
        </div>
        <select value={filtro} onChange={e => setFiltro(e.target.value as never)} className="h-11 w-full rounded-md border border-input bg-transparent px-3 text-base sm:h-9 sm:w-auto sm:text-sm">
          <option value="todos">Todas</option>
          <option value="aniversario_mes">Aniversariantes do mês</option>
          <option value="bloqueadas">Bloqueadas</option>
          <option value="inativas">Sem atendimento há 60 dias</option>
        </select>
      </div>
      <Panel>
        {q.data?.length === 0 && <Empty>Nenhuma cliente encontrada.</Empty>}
        <div className="divide-y divide-border/60">
          {q.data?.map(c => (
            <Link key={c.id} href={`/admin/clientes/${c.id}`} className="flex min-h-16 items-center gap-3 py-3 hover:bg-muted/40 active:bg-muted/60 -mx-2 px-2 rounded-lg sm:gap-4">
              <div className="grid h-9 w-9 shrink-0 place-items-center rounded-full bg-blush text-ametista-deep font-display">{c.nome[0]}</div>
              <div className="min-w-0 flex-1">
                <p className="font-semibold truncate">{c.nome}</p>
                <p className="line-clamp-2 text-xs text-muted-foreground sm:truncate">
                  {c.totalAtendimentos} atend. · {c.proximaManutencaoEm ? `manutenção ${brDate(c.proximaManutencaoEm)}` : "sem manutenção"} · {c.ultimoAtendimentoEm ? `último ${dateTime(c.ultimoAtendimentoEm).slice(0, 5)}` : "nova"}
                </p>
              </div>
              <div className="flex flex-wrap gap-1 justify-end">
                {c.bloqueioManual && <Tag tone="danger">Bloqueada</Tag>}
                {c.restricao.exigeSinal && <Tag tone="brass">Exige sinal</Tag>}
                {c.ocorrenciasRecentes > 0 && <Tag tone="danger">{c.ocorrenciasRecentes} ocorr.</Tag>}
                {c.saldo > 0 && <Tag tone="ametista">R$ {(c.saldo / 100).toFixed(2).replace(".", ",")}</Tag>}
              </div>
            </Link>
          ))}
        </div>
      </Panel>
      {novo && <NovaCliente onClose={() => setNovo(false)} />}
    </AdminLayout>
  );
}

function NovaCliente({ onClose }: { onClose: () => void }) {
  const utils = trpc.useUtils();
  const [nome, setNome] = useState("");
  const [whatsapp, setWhatsapp] = useState("");
  const [email, setEmail] = useState("");
  const [nasc, setNasc] = useState("");
  const [ind, setInd] = useState("");
  const [obs, setObs] = useState("");
  const criar = trpc.admin.clientes.criar.useMutation({ onSuccess: () => { utils.admin.clientes.lista.invalidate(); toast.success("Cliente cadastrada."); onClose(); }, onError: e => toast.error(e.message) });
  return (
    <Dialog open onOpenChange={o => !o && onClose()}>
      <DialogContent>
        <DialogHeader><DialogTitle className="font-display text-2xl font-normal">Nova cliente</DialogTitle></DialogHeader>
        <div className="grid gap-3 sm:grid-cols-2">
          <div className="space-y-1 sm:col-span-2"><Label className="text-xs">Nome</Label><Input value={nome} onChange={e => setNome(e.target.value)} /></div>
          <div className="space-y-1"><Label className="text-xs">WhatsApp</Label><Input value={whatsapp} onChange={e => setWhatsapp(phoneMask(e.target.value))} /></div>
          <div className="space-y-1"><Label className="text-xs">E-mail</Label><Input value={email} onChange={e => setEmail(e.target.value)} /></div>
          <div className="space-y-1"><Label className="text-xs">Nascimento</Label><Input type="date" value={nasc} onChange={e => setNasc(e.target.value)} /></div>
          <div className="space-y-1"><Label className="text-xs">Indicada por</Label><Input value={ind} onChange={e => setInd(e.target.value)} /></div>
          <div className="space-y-1 sm:col-span-2"><Label className="text-xs">Notas internas</Label><Textarea rows={2} value={obs} onChange={e => setObs(e.target.value)} /></div>
        </div>
        <Button className="rounded-full" disabled={nome.length < 2 || whatsapp.replace(/\D/g, "").length < 10 || criar.isPending} onClick={() => criar.mutate({ nome, whatsapp, email, nascimento: nasc, indicadaPor: ind || undefined, observacoesInternas: obs || undefined })}>Cadastrar</Button>
      </DialogContent>
    </Dialog>
  );
}

export function ClienteDetalhe() {
  const { id } = useParams<{ id: string }>();
  const cid = Number(id);
  const q = trpc.admin.clientes.detalhe.useQuery({ id: cid }, { enabled: Number.isInteger(cid) });
  const utils = trpc.useUtils();
  const [form, setForm] = useState<null | ReturnType<typeof toForm>>(null);
  const [ocor, setOcor] = useState<{ tipo: "no_show" | "cancelamento_tardio" | "atraso" | "falta_justificada"; obs: string }>({ tipo: "no_show", obs: "" });
  const [ajuste, setAjuste] = useState({ valor: "", motivo: "" });
  const invalidar = () => { utils.admin.clientes.detalhe.invalidate({ id: cid }); utils.admin.clientes.lista.invalidate(); };
  const salvar = trpc.admin.clientes.atualizar.useMutation({ onSuccess: () => { toast.success("Dados salvos."); invalidar(); } });
  const regOcor = trpc.admin.clientes.ocorrencia.useMutation({ onSuccess: () => { toast.success("Ocorrência registrada."); invalidar(); } });
  const perdoar = trpc.admin.clientes.perdoar.useMutation({ onSuccess: () => { toast.success("Ocorrência perdoada."); invalidar(); } });
  const ajusteM = trpc.admin.clientes.fidelidadeAjuste.useMutation({ onSuccess: () => { toast.success("Ajuste registrado."); setAjuste({ valor: "", motivo: "" }); invalidar(); }, onError: e => toast.error(e.message) });

  if (!q.data) return <AdminLayout title="Cliente"><p className="text-sm text-muted-foreground">Carregando…</p></AdminLayout>;
  const d = q.data;
  const f = form ?? toForm(d.cliente);
  const set = (patch: Partial<typeof f>) => setForm({ ...f, ...patch });
  const prox = d.agendamentos.filter(a => ["pendente", "confirmado"].includes(a.status) && a.data >= todayLocal());
  const historico = d.agendamentos.filter(a => !prox.includes(a));

  return (
    <AdminLayout title={d.cliente.nome} subtitle={`${d.cliente.whatsapp} · ${d.cliente.totalAtendimentos} atendimentos · total ${brl(d.totalGasto)}`}>
      <div className="grid gap-6 xl:grid-cols-[1fr_360px]">
        <div className="space-y-6">
          <Tabs defaultValue="timeline">
            <div className="-mx-4 overflow-x-auto px-4 sm:mx-0 sm:px-0">
            <TabsList className="w-max min-w-full sm:grid sm:grid-cols-5 sm:w-full">
              <TabsTrigger value="timeline">Linha do tempo</TabsTrigger>
              <TabsTrigger value="agenda">Agenda</TabsTrigger>
              <TabsTrigger value="fichas">Fichas</TabsTrigger>
              <TabsTrigger value="ocorrencias">Faltas</TabsTrigger>
              <TabsTrigger value="mensagens">Mensagens</TabsTrigger>
            </TabsList>
            </div>
            <TabsContent value="timeline" className="pt-4">
              <Panel>
                <ol className="relative border-l border-border ml-2 space-y-4">
                  {d.timeline.map(t => (
                    <li key={t.id} className="pl-4">
                      <span className="absolute -left-1.5 mt-1.5 h-3 w-3 rounded-full border-2 border-paper bg-ametista" />
                      <p className="text-sm font-medium">{t.titulo}</p>
                      {t.descricao && <p className="text-xs text-muted-foreground">{t.descricao}</p>}
                      <p className="text-[11px] text-muted-foreground mt-0.5">{dateTime(t.ocorridoEm)} · {t.tipo}</p>
                    </li>
                  ))}
                </ol>
                {d.timeline.length === 0 && <Empty>Sem registros.</Empty>}
              </Panel>
            </TabsContent>
            <TabsContent value="agenda" className="pt-4 space-y-4">
              <Panel title="Próximos">
                {prox.length === 0 ? <Empty>Nenhum horário reservado. <Link href="/admin/agenda?novo=1" className="text-ametista font-semibold">Agendar</Link></Empty> : (
                  <ul className="space-y-2 text-sm">
                    {prox.map(a => <li key={a.id} className="flex justify-between"><span>{brDate(a.data)} {a.horaInicio} · {a.servicoNome}</span><Tag tone={statusTone(a.status)}>{STATUS_LABEL[a.status]}</Tag></li>)}
                  </ul>
                )}
              </Panel>
              <Panel title="Histórico">
                <ul className="divide-y divide-border/60 text-sm">
                  {historico.map(a => (
                    <li key={a.id} className="py-2 flex justify-between gap-2">
                      <span>{brDate(a.data)} · {a.servicoNome}{a.corProduto ? ` · ${a.corProduto}` : ""}</span>
                      <span className="flex items-center gap-2"><span className="tabular-nums">{brl(a.valorFinalCentavos)}</span><Tag tone={statusTone(a.status)}>{STATUS_LABEL[a.status]}</Tag></span>
                    </li>
                  ))}
                </ul>
              </Panel>
            </TabsContent>
            <TabsContent value="fichas" className="pt-4 space-y-3">
              {d.fichas.length === 0 && <Empty>Nenhuma ficha ainda.</Empty>}
              {d.fichas.map(fi => (
                <Panel key={fi.id} title={fi.servicoNome ?? "Ficha"} eyebrow={brDate(fi.criadoEm.toISOString().slice(0, 10))}>
                  <p className="text-sm">{fi.tecnica === "mao_livre" ? "Mão livre" : "Molde F1"} · {[fi.modelo, fi.formato, fi.comprimento, fi.produtos].filter(Boolean).join(" · ")}</p>
                  <ul className="mt-2 grid gap-1 sm:grid-cols-2 text-xs">
                    {(fi.unhas ?? []).filter(u => u.status !== "integra").map((u, i) => (
                      <li key={i} className="text-muted-foreground">{u.mao === "esquerda" ? "E" : "D"} {DEDOS_LABEL[["polegar", "indicador", "medio", "anelar", "minimo"].indexOf(u.dedo)]}: <Tag tone={u.status === "quebrada" ? "danger" : "brass"}>{UNHA_STATUS_LABEL[u.status]}</Tag> {u.intervencao} {u.motivo ? `— ${u.motivo}` : ""}</li>
                    ))}
                  </ul>
                  {fi.observacoes && <p className="text-xs mt-2">{fi.observacoes}</p>}
                </Panel>
              ))}
            </TabsContent>
            <TabsContent value="ocorrencias" className="pt-4 space-y-4">
              <Panel title="Restrição atual">
                <p className="text-sm">
                  {d.restricao.bloqueadoOnline ? <Tag tone="danger">Bloqueada para agendamento online</Tag> : d.restricao.exigeSinal ? <Tag tone="brass">Exige sinal Pix</Tag> : <Tag tone="sage">Sem restrição</Tag>}
                  <span className="text-muted-foreground ml-2">{d.restricao.total}/{d.restricao.limite} faltas no período</span>
                </p>
              </Panel>
              <Panel title="Registrar ocorrência">
                <div className="flex flex-wrap gap-2">
                  <select value={ocor.tipo} onChange={e => setOcor({ ...ocor, tipo: e.target.value as never })} className="h-11 sm:h-9 rounded-md border border-input bg-transparent px-2 text-sm">
                    <option value="no_show">Falta sem aviso (no show)</option>
                    <option value="cancelamento_tardio">Cancelamento fora do prazo</option>
                    <option value="atraso">Atraso</option>
                    <option value="falta_justificada">Falta justificada</option>
                  </select>
                  <Input value={ocor.obs} onChange={e => setOcor({ ...ocor, obs: e.target.value })} placeholder="Observação" className="flex-1 min-w-40" />
                  <Button size="sm" onClick={() => regOcor.mutate({ clienteId: cid, tipo: ocor.tipo, observacao: ocor.obs || undefined })}>Registrar</Button>
                </div>
              </Panel>
              <Panel title="Histórico">
                <ul className="divide-y divide-border/60 text-sm">
                  {d.ocorrencias.map(o => (
                    <li key={o.id} className="py-2 flex justify-between gap-2">
                      <span className={o.perdoada ? "line-through text-muted-foreground" : ""}>{STATUS_LABEL[o.tipo] ?? o.tipo} · {dateTime(o.ocorridoEm)} {o.observacao && `— ${o.observacao}`}</span>
                      {!o.perdoada && <button className="text-xs text-ametista" onClick={() => perdoar.mutate({ id: o.id })}>perdoar</button>}
                    </li>
                  ))}
                </ul>
                {d.ocorrencias.length === 0 && <Empty>Nenhuma ocorrência.</Empty>}
              </Panel>
            </TabsContent>
            <TabsContent value="mensagens" className="pt-4">
              <Panel>
                <ul className="space-y-2 text-sm">
                  {d.mensagens.map(m => (
                    <li key={m.id} className="rounded-xl border border-border p-3">
                      <p className="text-[11px] text-muted-foreground flex justify-between"><span>{DISPARO_LABEL[m.tipo] ?? m.tipo}</span><span>{dateTime(m.enviadoEm ?? m.agendadoPara ?? m.criadoEm)} · {m.status}</span></p>
                      <p className="whitespace-pre-line mt-1">{m.conteudo}</p>
                    </li>
                  ))}
                </ul>
                {d.mensagens.length === 0 && <Empty>Nenhuma mensagem.</Empty>}
              </Panel>
            </TabsContent>
          </Tabs>
        </div>

        <div className="space-y-6">
          <Panel title="Fidelidade">
            <p className="font-display text-3xl text-ametista">{d.fidelidade.cfg.modelo === "cashback" ? brl(d.fidelidade.saldo) : `${d.fidelidade.saldo} pts`}</p>
            <div className="flex gap-2 mt-3">
              <Input inputMode="decimal" value={ajuste.valor} onChange={e => setAjuste({ ...ajuste, valor: e.target.value })} placeholder="Valor (R$)" className="h-8" />
              <Input value={ajuste.motivo} onChange={e => setAjuste({ ...a => a, ...{ valor: ajuste.valor }, motivo: e.target.value })} placeholder="Motivo" className="h-8" />
            </div>
            <div className="flex gap-2 mt-2">
              {[1, -1].map(sinal => (
                <Button
                  key={sinal}
                  size="sm"
                  variant="outline"
                  className="flex-1"
                  onClick={() => {
                    const n = Number(ajuste.valor.replace(",", "."));
                    if (!ajuste.motivo || !n) return toast.error("Informe valor e motivo.");
                    ajusteM.mutate({ clienteId: cid, valor: sinal * (d.fidelidade.cfg.modelo === "cashback" ? Math.round(n * 100) : Math.round(n)), motivo: ajuste.motivo });
                  }}
                >
                  {sinal > 0 ? "+ creditar" : "− debitar"}
                </Button>
              ))}
            </div>
            <ul className="mt-3 space-y-1 text-xs max-h-48 overflow-y-auto">
              {d.fidelidade.movimentos.map(m => (
                <li key={m.id} className="flex justify-between"><span>{m.motivo}</span><span className={m.tipo === "resgate" ? "text-destructive" : "text-sage"}>{m.tipo === "resgate" ? "−" : "+"}{d.fidelidade.cfg.modelo === "cashback" ? brl(Math.abs(m.valor)) : Math.abs(m.valor)}</span></li>
              ))}
            </ul>
          </Panel>

          <Panel title="Dados e preferências">
            <div className="space-y-3">
              <div className="space-y-1"><Label className="text-xs">Nome</Label><Input value={f.nome} onChange={e => set({ nome: e.target.value })} /></div>
              <div className="grid grid-cols-2 gap-2">
                <div className="space-y-1"><Label className="text-xs">E-mail</Label><Input value={f.email} onChange={e => set({ email: e.target.value })} /></div>
                <div className="space-y-1"><Label className="text-xs">Nascimento</Label><Input type="date" value={f.nascimento} onChange={e => set({ nascimento: e.target.value })} /></div>
                <div className="space-y-1"><Label className="text-xs">Última manutenção</Label><Input type="date" value={f.ultimaManutencaoEm} onChange={e => set({ ultimaManutencaoEm: e.target.value })} /></div>
                <div className="space-y-1"><Label className="text-xs">Próxima</Label><Input type="date" value={f.proximaManutencaoEm} onChange={e => set({ proximaManutencaoEm: e.target.value })} /></div>
                <div className="space-y-1"><Label className="text-xs">Indicada por</Label><Input value={f.indicadaPor} onChange={e => set({ indicadaPor: e.target.value })} /></div>
                <div className="space-y-1">
                  <Label className="text-xs">Canal</Label>
                  <select value={f.canalPreferido} onChange={e => set({ canalPreferido: e.target.value as never })} className="h-11 sm:h-9 w-full rounded-md border border-input bg-transparent px-2 text-sm">
                    <option value="whatsapp">WhatsApp</option>
                    <option value="email">E-mail</option>
                    <option value="ambos">Ambos</option>
                  </select>
                </div>
              </div>
              <div className="rounded-xl border border-border p-3 space-y-1">
                <p className="text-xs font-semibold">Duração personalizada (min)</p>
                {d.servicos.map(s => (
                  <div key={s.id} className="flex items-center justify-between gap-2 text-xs">
                    <span>{s.nome}</span>
                    <Input
                      className="h-10 sm:h-10 sm:h-7 w-20 text-xs"
                      defaultValue={f.duracaoPersonalizada[s.id] ?? ""}
                      placeholder="padrão"
                      onBlur={e => {
                        const v = Number(e.target.value);
                        const dp = { ...f.duracaoPersonalizada };
                        if (v > 0) dp[s.id] = Math.round(v);
                        else delete dp[s.id];
                        set({ duracaoPersonalizada: dp });
                      }}
                    />
                  </div>
                ))}
              </div>
              <label className="flex items-center gap-2 text-sm"><Checkbox checked={f.consentLembretes} onCheckedChange={v => set({ consentLembretes: !!v })} /> Recebe lembretes</label>
              <label className="flex items-center gap-2 text-sm"><Checkbox checked={f.consentPromo} onCheckedChange={v => set({ consentPromo: !!v })} /> Recebe promoções</label>
              <label className="flex items-center gap-2 text-sm text-destructive"><Checkbox checked={f.bloqueioManual} onCheckedChange={v => set({ bloqueioManual: !!v })} /> Bloquear agendamento online</label>
              <div className="space-y-1"><Label className="text-xs">Notas internas</Label><Textarea rows={3} value={f.observacoesInternas} onChange={e => set({ observacoesInternas: e.target.value })} /></div>
              <Button size="sm" className="w-full rounded-full" disabled={salvar.isPending} onClick={() => salvar.mutate({ id: cid, ...f })}>Salvar</Button>
            </div>
          </Panel>

          <Panel title="Termos aceitos">
            {d.termos.map(t => (
              <p key={t.id} className="text-xs text-muted-foreground">Termo {t.versao} · {dateTime(t.aceitoEm)} · {t.respostas.filter(r => r.aceito).length}/{t.respostas.length} itens</p>
            ))}
            {d.termos.length === 0 && <p className="text-xs text-muted-foreground">Ainda não aceitou o termo.</p>}
          </Panel>
        </div>
      </div>
    </AdminLayout>
  );
}

function toForm(c: { nome: string; email: string | null; nascimento: string | null; indicadaPor: string | null; observacoesInternas: string | null; bloqueioManual: boolean; ultimaManutencaoEm: string | null; proximaManutencaoEm: string | null; duracaoPersonalizada: Record<string, number> | null; canalPreferido: "whatsapp" | "email" | "ambos"; consentLembretes: boolean; consentPromo: boolean }) {
  return {
    nome: c.nome,
    email: c.email ?? "",
    nascimento: c.nascimento ?? "",
    indicadaPor: c.indicadaPor ?? "",
    observacoesInternas: c.observacoesInternas ?? "",
    bloqueioManual: c.bloqueioManual,
    ultimaManutencaoEm: c.ultimaManutencaoEm ?? "",
    proximaManutencaoEm: c.proximaManutencaoEm ?? "",
    duracaoPersonalizada: (c.duracaoPersonalizada ?? {}) as Record<string, number>,
    canalPreferido: c.canalPreferido,
    consentLembretes: c.consentLembretes,
    consentPromo: c.consentPromo,
  };
}
