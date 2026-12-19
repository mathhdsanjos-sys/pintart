import AdminLayout from "@/components/admin/AdminLayout";
import { Empty, MoneyInput, Panel, statusTone, Tag } from "@/components/admin/Kit";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Dialog, DialogContent, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { trpc } from "@/lib/trpc";
import { addDaysLocal, brDate, brl, DEDOS, DEDOS_LABEL, PAGAMENTO_LABEL, relativeDay, todayLocal, UNHA_STATUS_LABEL } from "@/lib/format";
import { uploadFile } from "@/lib/upload";
import { cn } from "@/lib/utils";
import { ChevronLeft, ChevronRight, ImagePlus, Loader2, Plus } from "lucide-react";
import { useEffect, useMemo, useState } from "react";
import { toast } from "sonner";
import { Link, useSearch } from "wouter";

type Ag = NonNullable<ReturnType<typeof useDia>["data"]>["agendamentos"][number];
function useDia(data: string) {
  return trpc.admin.agenda.dia.useQuery({ data }, { refetchInterval: 60_000 });
}

export default function Agenda() {
  const search = useSearch();
  const params = new URLSearchParams(search);
  const [data, setData] = useState(params.get("data") ?? todayLocal());
  const [novo, setNovo] = useState(params.get("novo") === "1");
  const [sel, setSel] = useState<Ag | null>(null);
  const [ficha, setFicha] = useState<Ag | null>(null);
  const dia = useDia(data);
  const reparos = trpc.admin.agenda.reparos.useQuery();
  const hoje = todayLocal();

  return (
    <AdminLayout
      title="Agenda"
      subtitle={`${relativeDay(data, hoje)} · ${brDate(data)}`}
      actions={<Button size="sm" className="rounded-full" onClick={() => setNovo(true)}><Plus className="h-4 w-4" /> Agendar</Button>}
    >
      <div className="mb-5 flex flex-wrap items-center gap-2">
        <Button variant="outline" size="icon" aria-label="Dia anterior" className="sm:h-8 sm:w-8" onClick={() => setData(addDaysLocal(data, -1))}><ChevronLeft className="h-4 w-4" /></Button>
        <Input type="date" value={data} onChange={e => e.target.value && setData(e.target.value)} className="w-40 flex-1 sm:h-8 sm:w-auto sm:flex-none" />
        <Button variant="outline" size="icon" aria-label="Próximo dia" className="sm:h-8 sm:w-8" onClick={() => setData(addDaysLocal(data, 1))}><ChevronRight className="h-4 w-4" /></Button>
        <Button variant="ghost" onClick={() => setData(hoje)}>Hoje</Button>
        <div className="w-full sm:ml-auto sm:w-auto">
          <BloqueioDia data={data} bloqueio={dia.data?.bloqueio ?? null} />
        </div>
      </div>

      <div className="grid gap-6 lg:grid-cols-[1fr_320px]">
        <Panel title={`Atendimentos (${dia.data?.agendamentos.filter(a => !["cancelado", "reagendado"].includes(a.status)).length ?? 0})`}>
          {dia.isLoading && <p className="text-sm text-muted-foreground">Carregando…</p>}
          {dia.data && dia.data.agendamentos.length === 0 && (
            <Empty>
              {dia.data.grade.aberto ? `Dia livre. ${dia.data.grade.slots.length} horários abertos.` : dia.data.grade.motivo ?? "Dia fechado."}
            </Empty>
          )}
          <ul className="divide-y divide-border/60">
            {dia.data?.agendamentos.map(a => (
              <li key={a.id} className={cn("py-3.5 flex items-center gap-3 sm:gap-4", ["cancelado", "reagendado"].includes(a.status) && "opacity-50")}>
                <div className="w-12 shrink-0 text-center sm:w-14">
                  <p className="font-display text-lg tabular-nums sm:text-xl">{a.horaInicio}</p>
                  <p className="text-[11px] text-muted-foreground">{a.horaInicio.slice(0, 2)}:{String(Number(a.horaInicio.slice(3)) + a.duracaoMin).padStart(2, "0")}…{a.duracaoMin}min</p>
                </div>
                <div className="min-w-0 flex-1">
                  <p className="font-semibold truncate">
                    <Link href={`/admin/clientes/${a.clienteId}`} className="hover:text-ametista">{a.clienteNome}</Link>
                  </p>
                  <p className="text-xs text-muted-foreground truncate">
                    {a.servicoNome}
                    {a.origem === "lista_espera" ? " · lista de espera" : a.origem === "manual" ? " · manual" : ""}
                  </p>
                  <div className="flex flex-wrap gap-1 mt-1">
                    <Tag tone={statusTone(a.status)}>{a.status}</Tag>
                    {a.sinalStatus === "pendente" && <Tag tone="danger">Sinal {brl(a.sinalCentavos)}</Tag>}
                    {a.sinalStatus === "pago" && <Tag tone="sage">Sinal pago</Tag>}
                    {a.descontoCentavos > 0 && <Tag tone="ametista">Fidelidade −{brl(a.descontoCentavos)}</Tag>}
                  </div>
                </div>
                <div className="shrink-0 text-right">
                  <p className="whitespace-nowrap text-sm tabular-nums font-semibold">{brl(a.valorFinalCentavos)}</p>
                  <Button size="sm" variant="outline" className="mt-1 h-7 rounded-full text-xs" onClick={() => setSel(a)}>Abrir</Button>
                </div>
              </li>
            ))}
          </ul>
        </Panel>

        <div className="space-y-6">
          <Panel title="Lista de espera">
            <ListaEspera />
          </Panel>
          <Panel title="Pedidos de reparo">
            {reparos.data?.length === 0 && <Empty>Sem pedidos.</Empty>}
            <ul className="space-y-2 text-sm">
              {reparos.data?.slice(0, 8).map(r => (
                <ReparoItem key={r.r.id} r={r} />
              ))}
            </ul>
          </Panel>
        </div>
      </div>

      {sel && (
        <DetalheAgendamento
          a={sel}
          onClose={() => setSel(null)}
          onFicha={() => { setFicha(sel); setSel(null); }}
          onChanged={() => dia.refetch()}
        />
      )}
      {ficha && <FichaDialog a={ficha} onClose={() => setFicha(null)} />}
      {novo && <NovoAgendamento dataInicial={data} onClose={() => setNovo(false)} onCriado={() => dia.refetch()} />}
    </AdminLayout>
  );
}

function BloqueioDia({ data, bloqueio }: { data: string; bloqueio: string | null }) {
  const utils = trpc.useUtils();
  const m = trpc.admin.agenda.bloquear.useMutation({ onSuccess: () => { utils.admin.agenda.dia.invalidate(); toast.success("Agenda atualizada."); } });
  return (
    <select
      className="h-11 w-full rounded-md border border-input bg-transparent px-3 text-sm sm:h-8 sm:w-auto sm:px-2 sm:text-xs"
      value={bloqueio ?? ""}
      onChange={e => m.mutate({ data, tipo: (e.target.value || null) as "bloqueado" | "extra" | null })}
    >
      <option value="">Regra normal</option>
      <option value="bloqueado">Bloquear este dia</option>
      <option value="extra">Abrir dia extra</option>
    </select>
  );
}

function ListaEspera() {
  const q = trpc.admin.agenda.listaEspera.useQuery();
  const utils = trpc.useUtils();
  const notif = trpc.admin.agenda.notificarVaga.useMutation({ onSuccess: r => { toast.success(`${r.notificadas} cliente(s) notificada(s).`); utils.admin.agenda.listaEspera.invalidate(); } });
  if (q.data?.length === 0) return <Empty>Ninguém esperando.</Empty>;
  return (
    <ul className="space-y-2 text-sm">
      {q.data?.map(x => (
        <li key={x.item.id} className="space-y-1">
          <div className="flex justify-between gap-2">
            <Link href={`/admin/clientes/${x.item.clienteId}`} className="font-medium hover:text-ametista">{x.clienteNome}</Link>
            <span className="text-xs text-muted-foreground">{brDate(x.item.dataDesejada)}</span>
          </div>
          <div className="flex items-center justify-between text-xs text-muted-foreground">
            <span>
              {x.servicoNome} · {x.item.periodo === "manha" ? "manhã" : x.item.periodo === "tarde" ? "tarde" : "qualquer"} · <Tag tone={statusTone(x.item.status)}>{x.item.status}</Tag>
            </span>
            {x.item.vagaHora && <Button size="sm" variant="ghost" className="h-9 sm:h-6 text-[11px] text-ametista" onClick={() => notif.mutate({ data: x.item.dataDesejada, servicoId: x.item.servicoId, hora: x.item.vagaHora! })}>Reavisar {x.item.vagaHora}</Button>}
          </div>
        </li>
      ))}
    </ul>
  );
}

function ReparoItem({ r }: { r: { r: { id: number; quantidadeUnhas: number; dor: boolean; descolamento: boolean; minutosExtra: number; custoExtraCentavos: number; status: string; fotoKey: string | null; observacao: string | null }; clienteNome: string; data: string; hora: string | null } }) {
  const utils = trpc.useUtils();
  const m = trpc.admin.agenda.resolverReparo.useMutation({ onSuccess: () => utils.admin.agenda.reparos.invalidate() });
  const [url, setUrl] = useState<string | null>(null);
  const arquivo = trpc.admin.arquivos.url.useMutation({ onSuccess: x => setUrl(x.url) });
  return (
    <li className="rounded-xl border border-border p-3 space-y-1">
      <div className="flex justify-between gap-2">
        <span className="font-medium">{r.clienteNome}</span>
        <Tag tone={statusTone(r.r.status)}>{r.r.status}</Tag>
      </div>
      <p className="text-xs text-muted-foreground">
        {r.r.quantidadeUnhas} unha(s) · +{r.r.minutosExtra} min · {brl(r.r.custoExtraCentavos)} · {brDate(r.data)} {r.hora}
        {r.r.dor ? " · dor" : ""}
        {r.r.descolamento ? " · descolamento" : ""}
      </p>
      {r.r.observacao && <p className="text-xs italic">{r.r.observacao}</p>}
      <div className="flex flex-wrap gap-1 pt-1">
        {r.r.fotoKey && !url && <Button size="sm" variant="ghost" className="h-9 sm:h-6 text-[11px]" onClick={() => arquivo.mutate({ chave: r.r.fotoKey! })}><ImagePlus className="h-3 w-3" /> Foto</Button>}
        {url && <a href={url} target="_blank" rel="noreferrer" className="text-[11px] text-ametista underline">Abrir foto</a>}
        {["pendente", "encaixado"].includes(r.r.status) && r.r.status === "pendente" && (
          <>
            <Button size="sm" variant="outline" className="h-9 sm:h-6 text-[11px]" onClick={() => m.mutate({ id: r.r.id, status: "encaixado" })}>Resolvido</Button>
            <Button size="sm" variant="ghost" className="h-9 sm:h-6 text-[11px]" onClick={() => m.mutate({ id: r.r.id, status: "recusado" })}>Recusar</Button>
          </>
        )}
      </div>
    </li>
  );
}

function DetalheAgendamento({ a, onClose, onChanged, onFicha }: { a: Ag; onClose: () => void; onChanged: () => void; onFicha: () => void }) {
  const utils = trpc.useUtils();
  const [forma, setForma] = useState<string>(a.formaPagamento);
  const [cor, setCor] = useState(a.corProduto ?? "");
  const [obs, setObs] = useState(a.observacoes ?? "");
  const ok = () => { onChanged(); utils.admin.overview.painel.invalidate(); onClose(); };
  const concluir = trpc.admin.agenda.concluir.useMutation({ onSuccess: r => { toast.success(r.jaConcluido ? "Já estava concluído." : "Atendimento concluído. Crédito de fidelidade e recibo gerados."); ok(); }, onError: e => toast.error(e.message) });
  const falta = trpc.admin.agenda.falta.useMutation({ onSuccess: () => { toast.success("Falta registrada."); ok(); } });
  const cancelar = trpc.admin.agenda.cancelar.useMutation({ onSuccess: () => { toast.success("Cancelado e lista de espera acionada."); ok(); } });
  const confirmar = trpc.admin.agenda.confirmar.useMutation({ onSuccess: () => { toast.success("Confirmado."); ok(); } });
  const sinal = trpc.admin.agenda.sinal.useMutation({ onSuccess: () => { toast.success("Sinal atualizado."); ok(); } });
  const recibo = trpc.admin.clientes.enviarRecibo.useMutation({ onSuccess: () => toast.success("Recibo enviado no WhatsApp.") });
  const link = `${window.location.origin}/r/${a.token}`;

  return (
    <Dialog open onOpenChange={o => !o && onClose()}>
      <DialogContent className="max-w-lg">
        <DialogHeader>
          <DialogTitle className="font-display text-2xl font-normal">{a.clienteNome}</DialogTitle>
          <p className="text-sm text-muted-foreground">{a.servicoNome} · {brDate(a.data)} às {a.horaInicio} · {a.duracaoMin} min · <Tag tone={statusTone(a.status)}>{a.status}</Tag></p>
        </DialogHeader>
        <div className="space-y-4 text-sm">
          <div className="rounded-xl bg-muted/60 p-3 space-y-1">
            <div className="flex justify-between"><span>Base</span><span className="tabular-nums">{brl(a.precoBaseCentavos)}</span></div>
            {a.custoExtraCentavos > 0 && <div className="flex justify-between"><span>Extras (reparo)</span><span className="tabular-nums">{brl(a.custoExtraCentavos)}</span></div>}
            {a.descontoCentavos > 0 && <div className="flex justify-between text-ametista"><span>Fidelidade</span><span className="tabular-nums">−{brl(a.descontoCentavos)}</span></div>}
            <div className="flex justify-between font-semibold"><span>Total</span><span className="tabular-nums">{brl(a.valorFinalCentavos)}</span></div>
            <p className="text-xs text-muted-foreground">WhatsApp: {a.clienteWhatsapp}</p>
          </div>

          {["pendente", "confirmado"].includes(a.status) && (
            <div className="grid grid-cols-2 gap-2">
              {a.status === "pendente" && <Button variant="outline" size="sm" disabled={confirmar.isPending} onClick={() => confirmar.mutate({ id: a.id })}>Confirmar</Button>}
              {a.sinalStatus === "pendente" && <Button variant="outline" size="sm" onClick={() => sinal.mutate({ id: a.id, pago: true })}>Sinal recebido</Button>}
              <Button size="sm" variant="outline" onClick={onFicha}>Ficha de procedimento</Button>
              <a href={link} target="_blank" rel="noreferrer" className="inline-flex items-center justify-center rounded-md border border-border px-3 text-xs">Link do lembrete</a>
            </div>
          )}

          {["pendente", "confirmado"].includes(a.status) && (
            <div className="space-y-3 rounded-2xl border border-border p-3">
              <p className="font-semibold">Concluir atendimento</p>
              <div className="grid gap-2 sm:grid-cols-2">
                <div className="space-y-1">
                  <Label className="text-xs">Pagamento</Label>
                  <select value={forma} onChange={e => setForma(e.target.value)} className="h-11 sm:h-9 w-full rounded-md border border-input bg-transparent px-2 text-sm">
                    {Object.entries(PAGAMENTO_LABEL).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
                  </select>
                </div>
                <div className="space-y-1">
                  <Label className="text-xs">Cor/produto usado</Label>
                  <Input value={cor} onChange={e => setCor(e.target.value)} placeholder="ex.: nude rosado, base amaretto" className="h-11 sm:h-9" />
                </div>
              </div>
              <Textarea rows={2} value={obs} onChange={e => setObs(e.target.value)} placeholder="Observações internas" />
              <Button size="sm" className="w-full rounded-full" disabled={concluir.isPending} onClick={() => concluir.mutate({ id: a.id, formaPagamento: forma as never, corProduto: cor || undefined, observacoes: obs || undefined })}>
                {concluir.isPending && <Loader2 className="h-4 w-4 animate-spin" />} Concluir
              </Button>
              <div className="flex flex-wrap gap-2">
                <Button size="sm" variant="ghost" className="text-destructive" onClick={() => confirm("Registrar falta sem aviso (no show)?") && falta.mutate({ id: a.id, justificada: false })}>Faltou (no show)</Button>
                <Button size="sm" variant="ghost" onClick={() => falta.mutate({ id: a.id, justificada: true, observacao: "Justificada" })}>Faltou (justificada)</Button>
              </div>
            </div>
          )}

          {a.status !== "cancelado" && (
            <div className="flex justify-between">
              <Button size="sm" variant="outline" onClick={() => recibo.mutate({ agendamentoId: a.id })}>Enviar recibo</Button>
              {["pendente", "confirmado"].includes(a.status) && (
                <Button size="sm" variant="ghost" className="text-destructive" onClick={() => { const m = prompt("Motivo do cancelamento:"); if (m !== null) cancelar.mutate({ id: a.id, motivo: m || undefined }); }}>Cancelar</Button>
              )}
            </div>
          )}
        </div>
      </DialogContent>
    </Dialog>
  );
}

function NovoAgendamento({ dataInicial, onClose, onCriado }: { dataInicial: string; onClose: () => void; onCriado: () => void }) {
  const clientes = trpc.admin.clientes.lista.useQuery({ filtro: "todos" });
  const catalogo = trpc.portal.catalogo.useQuery();
  const [clienteId, setClienteId] = useState<number | null>(null);
  const [servicoId, setServicoId] = useState<number | null>(null);
  const [data, setData] = useState(dataInicial);
  const [hora, setHora] = useState<string | null>(null);
  const [obs, setObs] = useState("");
  const disp = trpc.admin.agenda.disponibilidade.useQuery({ servicoId: servicoId ?? 0, from: data, to: data, clienteId: clienteId ?? undefined }, { enabled: !!servicoId });
  const criar = trpc.admin.agenda.criar.useMutation({
    onSuccess: r => {
      if (r.ok) { toast.success("Agendamento criado."); onCriado(); onClose(); }
      else toast.error(r.motivo);
    },
    onError: e => toast.error(e.message),
  });
  const dia = disp.data?.dias[0];

  return (
    <Dialog open onOpenChange={o => !o && onClose()}>
      <DialogContent className="max-w-lg">
        <DialogHeader><DialogTitle className="font-display text-2xl font-normal">Novo agendamento</DialogTitle></DialogHeader>
        <div className="space-y-3">
          <div className="grid gap-2 sm:grid-cols-2">
            <div className="space-y-1">
              <Label className="text-xs">Cliente</Label>
              <select value={clienteId ?? ""} onChange={e => setClienteId(Number(e.target.value) || null)} className="h-11 sm:h-9 w-full rounded-md border border-input bg-transparent px-2 text-sm">
                <option value="">Selecione…</option>
                {clientes.data?.map(c => <option key={c.id} value={c.id}>{c.nome}</option>)}
              </select>
            </div>
            <div className="space-y-1">
              <Label className="text-xs">Serviço</Label>
              <select value={servicoId ?? ""} onChange={e => setServicoId(Number(e.target.value) || null)} className="h-11 sm:h-9 w-full rounded-md border border-input bg-transparent px-2 text-sm">
                <option value="">Selecione…</option>
                {catalogo.data?.flatMap(c => c.servicos.map(s => <option key={s.id} value={s.id}>{s.nome} — {brl(s.precoCentavos)}</option>))}
              </select>
            </div>
          </div>
          <div className="space-y-1">
            <Label className="text-xs">Data</Label>
            <Input type="date" value={data} onChange={e => { setData(e.target.value); setHora(null); }} className="h-11 sm:h-9" />
          </div>
          {servicoId && (
            <div className="space-y-2">
              {disp.data?.reajustes.length ? (
                <p className="text-xs text-brass">Há reajuste programado para {disp.data.reajustes[0].vigenciaEm ? brDate(String(disp.data.reajustes[0].vigenciaEm).slice(0, 10)) : ""}. Se o horário for depois da vigência, marque a ciência.</p>
              ) : null}
              <div className="flex flex-wrap gap-1.5">
                {dia?.slots.map(s => (
                  <button key={s.hora} onClick={() => setHora(s.hora)} className={cn("rounded-full border px-3 py-1 text-xs tabular-nums", hora === s.hora ? "bg-ametista text-white border-ametista" : "border-border")}>{s.hora}</button>
                ))}
              </div>
              {dia && !dia.aberto && <p className="text-xs text-muted-foreground">{dia.motivo}</p>}
              {dia && dia.aberto && dia.slots.length === 0 && <p className="text-xs text-muted-foreground">Sem horários livres nesse dia.</p>}
              <label className="flex items-center gap-2 text-xs"><Checkbox id="ciencia" /> <span>Cliente ciente de reajuste programado</span></label>
              <Textarea rows={2} value={obs} onChange={e => setObs(e.target.value)} placeholder="Observações" />
            </div>
          )}
          <Button
            className="w-full rounded-full"
            disabled={!clienteId || !servicoId || !hora || criar.isPending}
            onClick={() => {
              const ciencia = (document.getElementById("ciencia") as HTMLInputElement | null)?.checked ?? false;
              criar.mutate({ clienteId: clienteId!, servicoId: servicoId!, data, hora: hora!, observacoes: obs || undefined, aceiteAvisoReajuste: ciencia });
            }}
          >
            Criar agendamento
          </Button>
        </div>
      </DialogContent>
    </Dialog>
  );
}

type Unha = { mao: "esquerda" | "direita"; dedo: (typeof DEDOS)[number]; status: "integra" | "extensor" | "reparada" | "quebrada" | "recuperacao"; intervencao?: string; motivo?: string; fotoKey?: string };
function FichaDialog({ a, onClose }: { a: Ag; onClose: () => void }) {
  const q = trpc.admin.agenda.ficha.useQuery({ agendamentoId: a.id });
  const utils = trpc.useUtils();
  const [tec, setTec] = useState<"mao_livre" | "molde_f1">("mao_livre");
  const [modelo, setModelo] = useState("");
  const [produtos, setProdutos] = useState("");
  const [formato, setFormato] = useState("");
  const [comprimento, setComprimento] = useState("");
  const [obs, setObs] = useState("");
  const [unhas, setUnhas] = useState<Unha[]>(() => (["esquerda", "direita"] as const).flatMap(mao => DEDOS.map(dedo => ({ mao, dedo, status: "integra" as const }))));
  const [edit, setEdit] = useState<Unha | null>(null);
  const salvar = trpc.admin.agenda.salvarFicha.useMutation({ onSuccess: () => { toast.success("Ficha salva."); utils.admin.agenda.ficha.invalidate(); onClose(); } });

  useEffect(() => {
    const f = q.data?.ficha;
    if (!f) return;
    setTec(f.tecnica);
    setModelo(f.modelo ?? "");
    setProdutos(f.produtos ?? "");
    setFormato(f.formato ?? "");
    setComprimento(f.comprimento ?? "");
    setObs(f.observacoes ?? "");
    if (f.unhas?.length) setUnhas(f.unhas);
  }, [q.data?.ficha?.id]);

  const url = trpc.admin.arquivos.url.useMutation();
  async function subirFoto(u: Unha, file: File) {
    try {
      const r = await uploadFile(file, "ficha_foto");
      setUnhas(lista => lista.map(x => (x.mao === u.mao && x.dedo === u.dedo ? { ...x, fotoKey: r.chave } : x)));
      setEdit(e => (e && e.mao === u.mao && e.dedo === u.dedo ? { ...e, fotoKey: r.chave } : e));
      toast.success("Foto anexada.");
    } catch (e) {
      toast.error((e as Error).message);
    }
  }

  return (
    <Dialog open onOpenChange={o => !o && onClose()}>
      <DialogContent className="max-w-2xl max-h-[90vh] overflow-y-auto">
        <DialogHeader>
          <DialogTitle className="font-display text-2xl font-normal">Ficha · {a.clienteNome}</DialogTitle>
          <p className="text-xs text-muted-foreground">{a.servicoNome} · {brDate(a.data)}</p>
        </DialogHeader>
        <div className="grid gap-3 sm:grid-cols-2">
          <div className="space-y-1">
            <Label className="text-xs">Técnica</Label>
            <div className="flex gap-2">
              {(["mao_livre", "molde_f1"] as const).map(t => (
                <button key={t} onClick={() => setTec(t)} className={cn("rounded-full border px-3 py-1 text-xs", tec === t ? "bg-ametista text-white border-ametista" : "border-border")}>{t === "mao_livre" ? "Mão livre" : "Molde F1"}</button>
              ))}
            </div>
          </div>
          <div className="space-y-1"><Label className="text-xs">Modelo</Label><Input value={modelo} onChange={e => setModelo(e.target.value)} className="h-11 sm:h-9" /></div>
          <div className="space-y-1"><Label className="text-xs">Formato</Label><Input value={formato} onChange={e => setFormato(e.target.value)} className="h-11 sm:h-9" /></div>
          <div className="space-y-1"><Label className="text-xs">Comprimento</Label><Input value={comprimento} onChange={e => setComprimento(e.target.value)} className="h-11 sm:h-9" /></div>
          <div className="space-y-1 sm:col-span-2"><Label className="text-xs">Produtos</Label><Input value={produtos} onChange={e => setProdutos(e.target.value)} className="h-11 sm:h-9" /></div>
        </div>

        <div className="grid gap-4 sm:grid-cols-2">
          {(["esquerda", "direita"] as const).map(mao => (
            <div key={mao} className="rounded-2xl border border-border p-3">
              <p className="text-xs font-semibold mb-2">Mão {mao}</p>
              <div className="grid grid-cols-5 gap-1.5">
                {DEDOS.map((d, i) => {
                  const u = unhas.find(x => x.mao === mao && x.dedo === d)!;
                  const cor = { integra: "bg-sage/15 text-sage", extensor: "bg-brass/20 text-brass", reparada: "bg-ametista/15 text-ametista", quebrada: "bg-destructive/10 text-destructive", recuperacao: "bg-muted text-muted-foreground" }[u.status];
                  return (
                    <button key={d} title={DEDOS_LABEL[i]} onClick={() => setEdit(u)} className={cn("flex flex-col items-center gap-1", mao === "esquerda" && "flex-col-reverse")}>
                      <span className="w-4 rounded-full border border-border bg-paper sm:w-3.5" style={{ height: 34 + (4 - i) * 4 }} />
                      <span className={cn("rounded-md px-1 py-0.5 text-[11px] w-full text-center", cor)}>{u.status.slice(0, 3)}</span>
                    </button>
                  );
                })}
              </div>
            </div>
          ))}
        </div>

        {edit && (
          <div className="rounded-2xl border border-ametista/40 p-3 space-y-2">
            <p className="text-sm font-semibold">{DEDOS_LABEL[DEDOS.indexOf(edit.dedo)]} · {edit.mao}</p>
            <div className="flex flex-wrap gap-1.5">
              {(Object.keys(UNHA_STATUS_LABEL) as Unha["status"][]).map(s => (
                <button key={s} onClick={() => setEdit({ ...edit, status: s })} className={cn("rounded-full border px-3 py-1 text-xs", edit.status === s ? "bg-espresso text-ivory border-espresso" : "border-border")}>{UNHA_STATUS_LABEL[s]}</button>
              ))}
            </div>
            <div className="grid gap-2 sm:grid-cols-2">
              <Input value={edit.intervencao ?? ""} onChange={e => setEdit({ ...edit, intervencao: e.target.value })} placeholder="Intervenção (ex.: reparo com fibra)" className="h-11 sm:h-8 text-xs" />
              <Input value={edit.motivo ?? ""} onChange={e => setEdit({ ...edit, motivo: e.target.value })} placeholder="Motivo (ex.: batida na porta)" className="h-11 sm:h-8 text-xs" />
            </div>
            <div className="flex items-center gap-2">
              <Input type="file" accept="image/*" className="h-11 sm:h-8 text-xs" onChange={e => e.target.files?.[0] && subirFoto(edit, e.target.files[0])} />
              {edit.fotoKey && (
                <button className="text-xs text-ametista underline" onClick={async () => { const r = await url.mutateAsync({ chave: edit.fotoKey! }); window.open(r.url, "_blank"); }}>ver foto</button>
              )}
            </div>
            <div className="flex gap-2">
              <Button size="sm" variant="ghost" onClick={() => setEdit(null)}>Fechar</Button>
              <Button size="sm" onClick={() => { setUnhas(l => l.map(x => (x.mao === edit.mao && x.dedo === edit.dedo ? edit : x))); setEdit(null); }}>Aplicar</Button>
            </div>
          </div>
        )}

        <Textarea rows={2} value={obs} onChange={e => setObs(e.target.value)} placeholder="Observações da ficha" />
        <Button
          className="w-full rounded-full"
          disabled={salvar.isPending}
          onClick={() => salvar.mutate({ agendamentoId: a.id, tecnica: tec, modelo: modelo || undefined, produtos: produtos || undefined, formato: formato || undefined, comprimento: comprimento || undefined, unhas, observacoes: obs || undefined })}
        >
          Salvar ficha
        </Button>
        {q.data?.historico && q.data.historico.length > 1 && (
          <p className="text-xs text-muted-foreground">{q.data.historico.length} fichas anteriores desta cliente.</p>
        )}
        <MoneyInput value={0} onChange={() => undefined} className="hidden" />
      </DialogContent>
    </Dialog>
  );
}

