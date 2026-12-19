import AdminLayout from "@/components/admin/AdminLayout";
import { Empty, Field, Kpi, Panel, statusTone, Tag } from "@/components/admin/Kit";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Switch } from "@/components/ui/switch";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Textarea } from "@/components/ui/textarea";
import { DISPARO_LABEL, brDate, brl, dateTime, todayLocal, WEEKDAYS_LONG } from "@/lib/format";
import { trpc } from "@/lib/trpc";
import { BellRing, Loader2, Play, Send, Zap } from "lucide-react";
import { useState } from "react";
import { toast } from "sonner";

export default function Automacoes() {
  const q = trpc.admin.automacoes.painel.useQuery();
  const utils = trpc.useUtils();
  const inv = () => utils.admin.automacoes.painel.invalidate();
  const processar = trpc.admin.automacoes.processar.useMutation({ onSuccess: r => { inv(); toast.success(`Fila processada: ${JSON.stringify(r)}`); } });
  const rotinas = trpc.admin.automacoes.rodarRotinas.useMutation({ onSuccess: r => { inv(); toast.success(`Rotinas executadas: ${JSON.stringify(r)}`); } });
  const antecipar = trpc.admin.automacoes.antecipar.useMutation({ onSuccess: inv });
  const cancelar = trpc.admin.automacoes.cancelar.useMutation({ onSuccess: inv });
  const testar = trpc.admin.automacoes.testarTemplate.useMutation();
  const divulgar = trpc.admin.automacoes.divulgarVagas.useMutation({ onSuccess: r => { inv(); toast.success(`Vagas divulgadas no grupo (${r.vagas} horários).`); }, onError: e => toast.error(e.message) });
  const recibo = trpc.admin.automacoes.reciboDia.useMutation({ onSuccess: r => { inv(); toast.success(`Recibos enviados: ${r.enviados}`); } });
  const enviarRel = trpc.admin.automacoes.enviarRelatorio.useMutation({ onSuccess: () => { inv(); toast.success("Relatório enviado."); } });
  const rel = trpc.admin.automacoes.relatorio.useQuery({});
  const vagas = trpc.admin.automacoes.vagas.useQuery({ dias: 7 });
  const [dia, setDia] = useState(todayLocal());
  const relDia = trpc.admin.automacoes.relatorio.useQuery({ data: dia });
  const reciboDia = trpc.admin.automacoes.reciboDia.useMutation({ onSuccess: r => { inv(); toast.success(`Recibos de ${brDate(dia)} enviados: ${r.enviados}`); } });

  const [destino, setDestino] = useState<"cliente" | "grupo">("cliente");
  const [clienteId, setClienteId] = useState<number>(0);
  const manual = trpc.admin.automacoes.enviarManual.useMutation({ onSuccess: () => { inv(); setTexto(""); toast.success("Mensagem enviada."); }, onError: e => toast.error(e.message) });
  const [texto, setTexto] = useState("");
  const clientes = trpc.admin.clientes.lista.useQuery();
  const [tpl, setTpl] = useState<string | null>(null);
  const templates = Object.entries(q.data?.config.templates ?? {}) as [string, string][];

  return (
    <AdminLayout
      title="Automações"
      subtitle={`WhatsApp · provedor: ${q.data?.config.provedor === "outbox" ? "modo caixa de saída (teste)" : q.data?.config.provedor}`}
      actions={
        <div className="flex flex-wrap gap-2">
          <Button size="sm" variant="outline" className="rounded-full" onClick={() => rotinas.mutate()}>{rotinas.isPending ? <Loader2 className="h-3.5 w-3.5 animate-spin" /> : <Zap className="h-3.5 w-3.5" />} Rotinas do dia</Button>
          <Button size="sm" className="rounded-full" onClick={() => processar.mutate()}>{processar.isPending ? <Loader2 className="h-3.5 w-3.5 animate-spin" /> : <Play className="h-3.5 w-3.5" />} Processar fila</Button>
        </div>
      }
    >
      {q.data?.config.provedor === "outbox" && (
        <div className="mb-6 rounded-2xl border border-brass/40 bg-brass/10 p-4 text-sm">
          <strong>Modo teste:</strong> nenhuma mensagem sai do sistema ainda. Tudo fica registrado no histórico abaixo (e o código de acesso aparece na tela). Para conectar o WhatsApp de verdade, troque o provedor em <em>Configurações → WhatsApp</em>.
        </div>
      )}
      <div className="grid gap-3 grid-cols-2 lg:grid-cols-4 mb-6">
        <Kpi label="Na fila" value={q.data?.fila.length ?? 0} tone="ametista" hint="Lembretes, manutenção, retenção…" />
        <Kpi label="Mensagens 24h" value={q.data?.enviadas24h ?? 0} tone="sage" />
        <Kpi label="Atendimentos hoje" value={rel.data?.concluidos ?? 0} tone="brass" hint={`${brl(rel.data?.liquido ?? 0)} líquido`} />
        <Kpi label="Horários livres (7d)" value={vagas.data?.reduce((s, v) => s + v.horas.length, 0) ?? 0} tone="brass" />
      </div>

      <Tabs defaultValue="fila">
        <TabsList className="flex-wrap">
          <TabsTrigger value="fila">Fila</TabsTrigger>
          <TabsTrigger value="rotinas">Ações rápidas</TabsTrigger>
          <TabsTrigger value="historico">Histórico</TabsTrigger>
          <TabsTrigger value="templates">Templates</TabsTrigger>
          <TabsTrigger value="manual">Enviar mensagem</TabsTrigger>
        </TabsList>

        <TabsContent value="fila" className="pt-4">
          <Panel title="Disparos agendados">
            {q.data?.fila.length === 0 && <Empty>Nada na fila. Os lembretes são criados automaticamente quando a cliente agenda.</Empty>}
            <ul className="divide-y divide-border/60 text-sm">
              {q.data?.fila.map(f => (
                <li key={f.id} className="py-2 flex flex-wrap items-center justify-between gap-2">
                  <span><BellRing className="inline h-3.5 w-3.5 text-ametista mr-1" />{DISPARO_LABEL[f.tipo] ?? f.tipo} · <strong>{f.clienteNome}</strong></span>
                  <span className="flex items-center gap-2 text-xs text-muted-foreground">
                    {dateTime(f.agendadoPara)}
                    <Button size="sm" variant="ghost" className="h-10 sm:h-7 text-xs" onClick={() => antecipar.mutate({ id: f.id })}>Enviar agora</Button>
                    <Button size="sm" variant="ghost" className="h-10 sm:h-7 text-xs" onClick={() => cancelar.mutate({ id: f.id })}>Cancelar</Button>
                  </span>
                </li>
              ))}
            </ul>
          </Panel>
          <Panel title="Histórico de disparos" className="mt-6">
            <ul className="divide-y divide-border/60 text-sm">
              {q.data?.historico.map(h => (
                <li key={h.id} className="py-1.5 flex flex-wrap justify-between gap-2">
                  <span>{DISPARO_LABEL[h.tipo] ?? h.tipo} · {h.clienteNome}</span>
                  <span className="text-xs text-muted-foreground flex gap-2"><Tag tone={statusTone(h.status)}>{h.status}</Tag>{h.processadoEm ? dateTime(h.processadoEm) : ""}{h.motivo ? ` · ${h.motivo}` : ""}</span>
                </li>
              ))}
            </ul>
          </Panel>
        </TabsContent>

        <TabsContent value="rotinas" className="pt-4 grid gap-4 md:grid-cols-2">
          <Panel title="Divulgar vagas no grupo">
            <p className="text-xs text-muted-foreground mb-3">Manda para "{q.data?.config.grupoNome}" os horários livres dos próximos 7 dias.</p>
            <div className="mb-3 flex flex-wrap gap-1">
              {vagas.data?.filter(v => v.horas.length).slice(0, 6).map(v => <Tag key={v.data} tone="sage">{WEEKDAYS_LONG[new Date(`${v.data}T12:00:00Z`).getUTCDay()].slice(0, 3)} {v.curta} · {v.horas.length}h</Tag>)}
            </div>
            <Button className="rounded-full" disabled={divulgar.isPending} onClick={() => divulgar.mutate()}><Send className="h-4 w-4" /> Divulgar</Button>
          </Panel>
          <Panel title="Recibo do dia">
            <p className="text-xs text-muted-foreground mb-3">Envia o recibo (com valores, descontos e fidelidade) para cada cliente atendida no dia.</p>
            <div className="flex gap-2">
              <Input type="date" value={dia} onChange={e => setDia(e.target.value)} className="w-auto" />
              <Button className="rounded-full" disabled={reciboDia.isPending} onClick={() => reciboDia.mutate({ data: dia })}>Enviar recibos</Button>
              <Button variant="ghost" className="rounded-full" onClick={() => recibo.mutate({})}>Hoje</Button>
            </div>
          </Panel>
          <Panel title="Relatório do dia">
            {relDia.data && (
              <ul className="text-sm space-y-1 mb-3">
                <li className="flex justify-between"><span>Atendimentos</span><span>{relDia.data.concluidos}</span></li>
                <li className="flex justify-between"><span>Faltas / cancelamentos</span><span>{relDia.data.faltas} / {relDia.data.cancelados}</span></li>
                <li className="flex justify-between"><span>Bruto</span><span>{brl(relDia.data.bruto)}</span></li>
                <li className="flex justify-between"><span>Descontos</span><span>{brl(relDia.data.descontos)}</span></li>
                <li className="flex justify-between"><span>Vendas de curso</span><span>{brl(relDia.data.vendasCursos)}</span></li>
                <li className="flex justify-between"><span>Saídas pagas</span><span>{brl(relDia.data.saidas)}</span></li>
                <li className="flex justify-between font-semibold"><span>Saldo</span><span>{brl(relDia.data.saldo)}</span></li>
              </ul>
            )}
            <Button className="rounded-full" variant="outline" disabled={enviarRel.isPending} onClick={() => enviarRel.mutate({ data: dia })}>Enviar relatório para mim</Button>
          </Panel>
          <Panel title="Cobrança automática?">
            <p className="text-xs text-muted-foreground">Lembretes, aviso de faltas, aniversário, pós-venda, retenção e manutenção rodam sozinhos uma vez por dia. Para antecipar, use "Rotinas do dia" no topo.</p>
          </Panel>
        </TabsContent>

        <TabsContent value="historico" className="pt-4">
          <Panel title="Caixa de saída">
            {q.data?.mensagens.length === 0 && <Empty>Nenhuma mensagem ainda.</Empty>}
            <ul className="space-y-2">
              {q.data?.mensagens.map(m => (
                <li key={m.id} className="rounded-xl border border-border p-3 text-sm">
                  <div className="flex flex-wrap justify-between gap-2 text-xs text-muted-foreground mb-1">
                    <span>{DISPARO_LABEL[m.tipo] ?? m.tipo} · {m.clienteNome ?? m.destinatario} · {m.destinoTipo === "grupo" ? "grupo" : "cliente"}</span>
                    <span className="flex gap-2"><Tag tone={statusTone(m.status)}>{m.status}</Tag>{dateTime(m.criadoEm)}</span>
                  </div>
                  <p className="whitespace-pre-line">{m.conteudo}</p>
                  {m.erro && <p className="text-xs text-destructive mt-1">{m.erro}</p>}
                </li>
              ))}
            </ul>
          </Panel>
        </TabsContent>

        <TabsContent value="templates" className="pt-4">
          <Panel title="Mensagens automáticas">
            <p className="text-xs text-muted-foreground mb-4">Variáveis entre chaves são preenchidas sozinhas: {"{{nome_cliente}}, {{data}}, {{hora}}, {{procedimento}}, {{link_agendamento}}…"}</p>
            <ul className="space-y-3">
              {templates.map(([k, t]) => (
                <li key={k} className="rounded-xl border border-border p-3">
                  <div className="flex items-center justify-between gap-2">
                    <p className="font-semibold text-sm">{DISPARO_LABEL[camelToSnake(k)] ?? k}</p>
                    <Button size="sm" variant="ghost" className="h-10 sm:h-7 text-xs" onClick={async () => { const r = await testar.mutateAsync({ key: k }); setTpl(tpl === k ? null : r.texto); }}>{tpl === k ? "Fechar" : "Ver prévia"}</Button>
                  </div>
                  {tpl === k && (
                    <div className="mt-2 space-y-2">
                      <pre className="whitespace-pre-wrap rounded-lg bg-muted p-3 text-xs">{tpl}</pre>
                      <p className="text-[11px] text-muted-foreground">Para editar, use Configurações → WhatsApp.</p>
                    </div>
                  )}
                </li>
              ))}
            </ul>
          </Panel>
        </TabsContent>

        <TabsContent value="manual" className="pt-4">
          <Panel title="Mensagem manual">
            <div className="space-y-3 max-w-lg">
              <div className="flex gap-2">
                <Button size="sm" variant={destino === "cliente" ? "default" : "outline"} onClick={() => setDestino("cliente")}>Cliente</Button>
                <Button size="sm" variant={destino === "grupo" ? "default" : "outline"} onClick={() => setDestino("grupo")}>Grupo</Button>
              </div>
              {destino === "cliente" && (
                <Field label="Cliente">
                  <select value={clienteId || ""} onChange={e => setClienteId(Number(e.target.value))} className="h-11 sm:h-9 w-full rounded-md border border-input bg-transparent px-2 text-sm">
                    <option value="">Selecione…</option>
                    {clientes.data?.map(c => <option key={c.id} value={c.id} disabled={!c.consentLembretes}>{c.nome}{!c.consentLembretes ? " (sem consentimento)" : ""}</option>)}
                  </select>
                </Field>
              )}
              <Textarea rows={4} value={texto} onChange={e => setTexto(e.target.value)} placeholder="Olá! …" />
              <Button className="rounded-full" disabled={texto.length < 2 || (destino === "cliente" && !clienteId) || manual.isPending} onClick={() => manual.mutate({ destino, clienteId: destino === "cliente" ? clienteId : undefined, texto })}><Send className="h-4 w-4" /> Enviar</Button>
            </div>
          </Panel>
        </TabsContent>
      </Tabs>
    </AdminLayout>
  );
}

function camelToSnake(s: string) {
  return s.replace(/[A-Z]/g, m => "_" + m.toLowerCase()).replace(/[a-z](\d)/g, m => m[0] + "_" + m[1]);
}
