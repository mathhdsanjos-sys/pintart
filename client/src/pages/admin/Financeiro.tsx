import AdminLayout from "@/components/admin/AdminLayout";
import { baixarCsv, Empty, Field, Kpi, MoneyInput, Panel, statusTone, Tag } from "@/components/admin/Kit";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Switch } from "@/components/ui/switch";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { PAGAMENTO_LABEL, brDate, brl, dateOnly, todayLocal, addDaysLocal } from "@/lib/format";
import { trpc } from "@/lib/trpc";
import { uploadFile } from "@/lib/upload";
import { AlertTriangle, Download, Loader2, Pencil, Plus, Trash2 } from "lucide-react";
import { useMemo, useState } from "react";
import { Bar, BarChart, CartesianGrid, Legend, ResponsiveContainer, Tooltip, XAxis, YAxis } from "recharts";
import { toast } from "sonner";

const ORIGEM_LABEL: Record<string, string> = { servico: "Serviço", curso: "Curso", despesa_fixa: "Despesa fixa", despesa_variavel: "Despesa variável", compra_material: "Compra de material", outros: "Outros" };
type Pagamento = "pix" | "dinheiro" | "credito" | "debito" | "transferencia" | "nao_informado";

type LancForm = { id?: number; tipo: "entrada" | "saida"; origem: "servico" | "curso" | "despesa_fixa" | "despesa_variavel" | "compra_material" | "outros"; descricao: string; categoria: string; valorCentavos: number; descontoCentavos: number; formaPagamento: Pagamento; status: "pago" | "pendente"; data: string; vencimento: string; recorrente: boolean; comprovanteKey: string };

export default function Financeiro() {
  const [from, setFrom] = useState(() => todayLocal().slice(0, 8) + "01");
  const [to, setTo] = useState(todayLocal());
  const q = trpc.admin.financeiro.resumo.useQuery({ from, to });
  const utils = trpc.useUtils();
  const inv = () => utils.admin.financeiro.resumo.invalidate();
  const [f, setF] = useState<LancForm | null>(null);
  const salvar = trpc.admin.financeiro.salvar.useMutation({ onSuccess: () => { inv(); setF(null); toast.success("Lançamento salvo."); }, onError: e => toast.error(e.message) });
  const pago = trpc.admin.financeiro.marcarPago.useMutation({ onSuccess: inv });
  const excluir = trpc.admin.financeiro.excluir.useMutation({ onSuccess: inv });
  const csv = trpc.admin.financeiro.exportCsv.useQuery({ from, to }, { enabled: false });
  const grafico = useMemo(() => q.data?.porDia.map(d => ({ ...d, dia: d.data.slice(8, 10) + "/" + d.data.slice(5, 7), entradas: d.entradas / 100, saidas: d.saidas / 100 })) ?? [], [q.data]);
  const novaDespesa = (tipo: "despesa_fixa" | "despesa_variavel" | "entrada") => setF({ tipo: tipo === "entrada" ? "entrada" : "saida", origem: tipo === "entrada" ? "outros" : tipo, descricao: "", categoria: "", valorCentavos: 0, descontoCentavos: 0, formaPagamento: "pix", status: "pago", data: todayLocal(), vencimento: "", recorrente: tipo === "despesa_fixa", comprovanteKey: "" });

  return (
    <AdminLayout
      title="Financeiro"
      actions={
        <div className="flex flex-wrap items-center gap-2">
          <div className="flex w-full items-center gap-2 sm:w-auto">
            <Input type="date" aria-label="De" value={from} onChange={e => setFrom(e.target.value)} className="h-11 min-w-0 flex-1 text-sm sm:h-8 sm:w-auto sm:flex-none sm:text-xs" />
            <span className="text-xs text-muted-foreground">até</span>
            <Input type="date" aria-label="Até" value={to} onChange={e => setTo(e.target.value)} className="h-11 min-w-0 flex-1 text-sm sm:h-8 sm:w-auto sm:flex-none sm:text-xs" />
          </div>
          <Button size="sm" variant="outline" className="rounded-full" onClick={async () => { const r = await csv.refetch(); if (r.data) baixarCsv(r.data.nome, r.data.csv); }}><Download className="h-3.5 w-3.5" /> CSV</Button>
          <Button size="sm" className="rounded-full" onClick={() => novaDespesa("entrada")}><Plus className="h-4 w-4" /> Lançamento</Button>
        </div>
      }
    >
      <Tabs defaultValue="fluxo">
        <TabsList><TabsTrigger value="fluxo">Fluxo</TabsTrigger><TabsTrigger value="estoque">Estoque</TabsTrigger></TabsList>
        <TabsContent value="fluxo" className="pt-4 space-y-6">
          <div className="grid gap-3 grid-cols-2 lg:grid-cols-4">
            <Kpi label="Entradas recebidas" value={brl(q.data?.entradas ?? 0)} tone="sage" />
            <Kpi label="Saídas pagas" value={brl(q.data?.saidas ?? 0)} tone="danger" />
            <Kpi label="Saldo do período" value={brl(q.data?.saldo ?? 0)} tone="ametista" />
            <Kpi label="Ticket médio" value={brl(q.data?.ticketMedio ?? 0)} hint={`${q.data?.atendimentos ?? 0} atendimentos · ${brl(q.data?.pendentes ?? 0)} a receber`} tone="brass" />
          </div>
          <div className="grid gap-6 lg:grid-cols-[2fr_1fr]">
            <Panel title="Entradas e saídas por dia">
              <div className="h-64">
                <ResponsiveContainer width="100%" height="100%">
                  <BarChart data={grafico}>
                    <CartesianGrid strokeDasharray="3 3" stroke="var(--border)" />
                    <XAxis dataKey="dia" fontSize={11} />
                    <YAxis fontSize={11} />
                    <Tooltip formatter={(v: number) => brl(v * 100)} />
                    <Legend />
                    <Bar dataKey="entradas" name="Entradas" fill="var(--navy)" radius={[4, 4, 0, 0]} />
                    <Bar dataKey="saidas" name="Saídas" fill="var(--nude)" radius={[4, 4, 0, 0]} />
                  </BarChart>
                </ResponsiveContainer>
              </div>
            </Panel>
            <div className="space-y-6">
              <Panel title="Por forma de pagamento">
                <ul className="text-sm space-y-1">
                  {Object.entries(q.data?.porForma ?? {}).map(([k, v]) => <li key={k} className="flex justify-between"><span>{k}</span><span className="tabular-nums">{brl(v)}</span></li>)}
                  {!q.data || Object.keys(q.data.porForma).length === 0 ? <Empty>Sem entradas pagas.</Empty> : null}
                </ul>
              </Panel>
              <Panel title="Despesas por categoria">
                <ul className="text-sm space-y-1">
                  {Object.entries(q.data?.porCategoria ?? {}).map(([k, v]) => <li key={k} className="flex justify-between"><span>{k}</span><span className="tabular-nums">{brl(v)}</span></li>)}
                </ul>
                <div className="mt-3 grid grid-cols-2 gap-2">
                  <Button size="sm" variant="outline" onClick={() => novaDespesa("despesa_fixa")}>+ Fixa</Button>
                  <Button size="sm" variant="outline" onClick={() => novaDespesa("despesa_variavel")}>+ Variável</Button>
                </div>
              </Panel>
            </div>
          </div>
          <Panel title="Serviços mais rentáveis">
            <ul className="text-sm space-y-1">
              {q.data?.servicosRank.map(s => <li key={s.nome} className="flex justify-between"><span>{s.nome}</span><span className="tabular-nums text-muted-foreground">{s.n}× · {brl(s.total)}</span></li>)}
            </ul>
            {q.data?.servicosRank.length === 0 && <Empty>Nenhum atendimento concluído no período.</Empty>}
          </Panel>
          <Panel title={`Lançamentos · ${brDate(from)} a ${brDate(to)}`}>
            <div className="-mx-4 overflow-x-auto px-4 sm:mx-0 sm:px-0">
              <table className="w-full min-w-[680px] text-sm">
                <thead className="text-left text-[11px] uppercase tracking-[0.15em] text-muted-foreground">
                  <tr><th className="py-2">Data</th><th>Descrição</th><th>Forma</th><th className="text-right">Valor</th><th>Status</th><th /></tr>
                </thead>
                <tbody className="divide-y divide-border/60">
                  {q.data?.lancamentos.map(l => (
                    <tr key={l.id}>
                      <td className="py-2 whitespace-nowrap">{brDate(l.data)}</td>
                      <td className="min-w-40 pr-2"><p>{l.descricao}</p><p className="text-[11px] text-muted-foreground">{ORIGEM_LABEL[l.origem]}{l.categoria ? ` · ${l.categoria}` : ""}{l.recorrente ? " · recorrente" : ""}</p></td>
                      <td className="text-xs">{PAGAMENTO_LABEL[l.formaPagamento]}</td>
                      <td className={`text-right tabular-nums ${l.tipo === "entrada" ? "text-sage-deep" : "text-destructive"}`}>{l.tipo === "entrada" ? "+" : "−"}{brl(l.valorLiquidoCentavos)}</td>
                      <td className="py-2"><button className="inline-flex min-h-10 items-center sm:min-h-0" onClick={() => pago.mutate({ id: l.id, pago: l.status !== "pago" })}><Tag tone={statusTone(l.status)}>{l.status}</Tag></button></td>
                      <td className="text-right">
                        <button className="p-2.5 sm:p-1" aria-label="Editar lançamento" onClick={() => setF({ id: l.id, tipo: l.tipo, origem: l.origem, descricao: l.descricao, categoria: l.categoria ?? "", valorCentavos: l.valorBrutoCentavos, descontoCentavos: l.descontoCentavos, formaPagamento: l.formaPagamento as Pagamento, status: l.status, data: l.data, vencimento: l.vencimento ?? "", recorrente: l.recorrente, comprovanteKey: l.comprovanteKey ?? "" })}><Pencil className="h-3.5 w-3.5" /></button>
                        <button className="p-2.5 text-destructive sm:p-1" aria-label="Excluir lançamento" onClick={() => confirm("Excluir lançamento?") && excluir.mutate({ id: l.id })}><Trash2 className="h-3.5 w-3.5" /></button>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            {q.data?.lancamentos.length === 0 && <Empty>Nenhum lançamento no período.</Empty>}
          </Panel>
        </TabsContent>
        <TabsContent value="estoque" className="pt-4"><Estoque /></TabsContent>
      </Tabs>

      {f && (
        <Dialog open onOpenChange={o => !o && setF(null)}>
          <DialogContent className="max-w-lg">
            <DialogHeader><DialogTitle>{f.id ? "Editar lançamento" : "Novo lançamento"}</DialogTitle></DialogHeader>
            <div className="grid gap-3 sm:grid-cols-2">
              <Field label="Tipo">
                <select value={f.tipo} onChange={e => setF({ ...f, tipo: e.target.value as never })} className="h-11 sm:h-9 w-full rounded-md border border-input bg-transparent px-2 text-sm">
                  <option value="entrada">Entrada</option><option value="saida">Saída</option>
                </select>
              </Field>
              <Field label="Origem">
                <select value={f.origem} onChange={e => setF({ ...f, origem: e.target.value as never })} className="h-11 sm:h-9 w-full rounded-md border border-input bg-transparent px-2 text-sm">
                  {Object.entries(ORIGEM_LABEL).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
                </select>
              </Field>
              <Field label="Descrição" className="sm:col-span-2"><Input value={f.descricao} onChange={e => setF({ ...f, descricao: e.target.value })} /></Field>
              <Field label="Categoria"><Input value={f.categoria} onChange={e => setF({ ...f, categoria: e.target.value })} placeholder="Aluguel, energia…" /></Field>
              <Field label="Data"><Input type="date" value={f.data} onChange={e => setF({ ...f, data: e.target.value })} /></Field>
              <Field label="Valor"><MoneyInput value={f.valorCentavos} onChange={c => setF({ ...f, valorCentavos: c })} /></Field>
              <Field label="Desconto"><MoneyInput value={f.descontoCentavos} onChange={c => setF({ ...f, descontoCentavos: c })} /></Field>
              <Field label="Forma de pagamento">
                <select value={f.formaPagamento} onChange={e => setF({ ...f, formaPagamento: e.target.value as Pagamento })} className="h-11 sm:h-9 w-full rounded-md border border-input bg-transparent px-2 text-sm">
                  {Object.entries(PAGAMENTO_LABEL).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
                </select>
              </Field>
              <Field label="Vencimento" hint="Para contas a pagar"><Input type="date" value={f.vencimento} onChange={e => setF({ ...f, vencimento: e.target.value })} /></Field>
              <label className="flex min-h-11 items-center gap-2 text-sm sm:min-h-0"><Switch checked={f.status === "pago"} onCheckedChange={v => setF({ ...f, status: v ? "pago" : "pendente" })} /> Já foi pago/recebido</label>
              <label className="flex min-h-11 items-center gap-2 text-sm sm:min-h-0"><Switch checked={f.recorrente} onCheckedChange={v => setF({ ...f, recorrente: v })} /> Recorrente (mensal)</label>
              <Field label="Comprovante (foto)" className="sm:col-span-2">
                <div className="flex items-center gap-2">
                  {f.comprovanteKey && <span className="text-xs text-sage-deep">anexado</span>}
                  <Input type="file" accept="image/*,application/pdf" onChange={async e => { const file = e.target.files?.[0]; if (!file) return; try { const r = await uploadFile(file, "comprovante"); setF({ ...f, comprovanteKey: r.chave }); toast.success("Comprovante enviado."); } catch (err) { toast.error((err as Error).message); } }} />
                </div>
              </Field>
            </div>
            <Button className="h-11 w-full rounded-full sm:h-9 sm:w-auto" disabled={f.descricao.length < 2 || !f.data || salvar.isPending} onClick={() => salvar.mutate({ id: f.id, tipo: f.tipo, origem: f.origem, descricao: f.descricao, categoria: f.categoria || null, valorCentavos: f.valorCentavos, descontoCentavos: f.descontoCentavos, formaPagamento: f.formaPagamento, status: f.status, data: f.data, vencimento: f.vencimento || null, recorrente: f.recorrente, comprovanteKey: f.comprovanteKey || null })}>
              {salvar.isPending && <Loader2 className="h-4 w-4 animate-spin" />} Salvar
            </Button>
          </DialogContent>
        </Dialog>
      )}
    </AdminLayout>
  );
}

function Estoque() {
  const q = trpc.admin.estoque.lista.useQuery();
  const utils = trpc.useUtils();
  const inv = () => utils.admin.estoque.lista.invalidate();
  const [item, setItem] = useState<{ id?: number; nome: string; categoria: string; unidade: string; quantidade: number; estoqueMinimo: number; ultimoCustoCentavos: number } | null>(null);
  const [compra, setCompra] = useState<{ itemId: number; quantidade: number; custoTotalCentavos: number; fornecedor: string; formaPagamento: Pagamento; status: "pago" | "pendente"; data: string } | null>(null);
  const [lote, setLote] = useState<{ itemId: number; codigoLote: string; validadeEm: string; quantidadeInicial: number; quantidadeRestante: number; custoTotalCentavos: number; recebidoEm: string; observacoes: string } | null>(null);
  const salvar = trpc.admin.estoque.salvarItem.useMutation({ onSuccess: () => { inv(); setItem(null); } });
  const ajustar = trpc.admin.estoque.ajustar.useMutation({ onSuccess: inv });
  const comprar = trpc.admin.estoque.compra.useMutation({ onSuccess: () => { inv(); utils.admin.financeiro.resumo.invalidate(); setCompra(null); toast.success("Compra registrada e lançada no financeiro."); }, onError: e => toast.error(e.message) });
  const salvarLote = trpc.admin.estoque.salvarLote.useMutation({ onSuccess: () => { inv(); setLote(null); toast.success("Lote cadastrado."); }, onError: e => toast.error(e.message) });
  const statusLote = trpc.admin.estoque.alterarStatusLote.useMutation({ onSuccess: inv, onError: e => toast.error(e.message) });
  const baixos = q.data?.itens.filter(i => i.baixo) ?? [];

  return (
    <div className="space-y-6">
      <div className="grid gap-3 grid-cols-2 lg:grid-cols-3">
        <Kpi label="Itens cadastrados" value={q.data?.itens.length ?? 0} tone="brass" />
        <Kpi label="Abaixo do mínimo" value={baixos.length} tone={baixos.length ? "danger" : "sage"} hint={baixos.map(b => b.nome).join(", ")} />
        <Kpi label="Valor em estoque" value={brl(q.data?.itens.reduce((s, i) => s + i.quantidade * i.ultimoCustoCentavos, 0) ?? 0)} tone="ametista" />
      </div>
      <Panel title="Itens" action={<Button size="sm" variant="outline" className="rounded-full" onClick={() => setItem({ nome: "", categoria: "", unidade: "un", quantidade: 0, estoqueMinimo: 1, ultimoCustoCentavos: 0 })}><Plus className="h-3.5 w-3.5" /> Item</Button>}>
        <div className="-mx-4 overflow-x-auto px-4 sm:mx-0 sm:px-0">
          <table className="w-full min-w-[560px] text-sm">
            <thead className="text-left text-[11px] uppercase tracking-[0.15em] text-muted-foreground">
              <tr><th className="py-2">Item</th><th>Quantidade</th><th>Mínimo</th><th>Custo unit.</th><th className="text-right">Ações</th></tr>
            </thead>
            <tbody className="divide-y divide-border/60">
              {q.data?.itens.map(i => (
                <tr key={i.id} className={i.baixo ? "bg-danger/5" : undefined}>
                  <td className="py-2"><p>{i.nome}</p><p className="text-[11px] text-muted-foreground">{i.categoria}</p></td>
                  <td className="tabular-nums">{i.quantidade} {i.unidade} {i.baixo && <Tag tone="danger">baixo</Tag>}</td>
                  <td className="tabular-nums">{i.estoqueMinimo}</td>
                  <td className="tabular-nums">{brl(i.ultimoCustoCentavos)}</td>
                  <td className="text-right whitespace-nowrap">
                    <Button size="sm" variant="ghost" className="h-10 sm:h-7 text-xs" onClick={() => ajustar.mutate({ id: i.id, delta: -1, motivo: "Uso no atendimento" })}>−1</Button>
                    <Button size="sm" variant="ghost" className="h-10 sm:h-7 text-xs" onClick={() => ajustar.mutate({ id: i.id, delta: 1, motivo: "Ajuste manual" })}>+1</Button>
                    <Button size="sm" variant="outline" className="h-10 sm:h-7 ml-1 text-xs" onClick={() => setCompra({ itemId: i.id, quantidade: 1, custoTotalCentavos: 0, fornecedor: "", formaPagamento: "pix", status: "pago", data: todayLocal() })}>Compra</Button>
                    <Button size="sm" variant="ghost" className="h-10 sm:h-7" onClick={() => setItem({ id: i.id, nome: i.nome, categoria: i.categoria ?? "", unidade: i.unidade, quantidade: i.quantidade, estoqueMinimo: i.estoqueMinimo, ultimoCustoCentavos: i.ultimoCustoCentavos })}><Pencil className="h-3 w-3" /></Button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        {q.data?.itens.length === 0 && <Empty>Nenhum item. Cadastre géis, tips, lixas…</Empty>}
      </Panel>
      {(q.data?.sugestoesCompra.length ?? 0) > 0 && (
        <Panel title="Lista de compras sugerida" eyebrow="Gerada automaticamente pelo estoque mínimo">
          <div className="space-y-2">
            {q.data?.sugestoesCompra.map(s => (
              <div key={s.itemId} className="flex flex-col gap-3 rounded-xl border border-border/70 bg-secondary/30 p-3 sm:flex-row sm:items-center sm:justify-between">
                <div className="flex items-start gap-2">
                  <AlertTriangle className="mt-0.5 h-4 w-4 shrink-0 text-[var(--color-brass)]" />
                  <div>
                    <p className="font-medium">{s.itemNome}</p>
                    <p className="text-xs text-muted-foreground">{s.motivo} · atual: {s.quantidadeAtual} {s.unidade} · mínimo: {s.estoqueMinimo}</p>
                  </div>
                </div>
                <div className="flex items-center justify-between gap-4 sm:justify-end">
                  <span className="text-sm">Comprar <strong>{s.quantidadeSugerida} {s.unidade}</strong> · {brl(s.custoEstimadoCentavos)}</span>
                  <Button size="sm" variant="outline" className="rounded-full" onClick={() => setCompra({ itemId: s.itemId, quantidade: s.quantidadeSugerida, custoTotalCentavos: s.custoEstimadoCentavos, fornecedor: "", formaPagamento: "pix", status: "pago", data: todayLocal() })}>Registrar</Button>
                </div>
              </div>
            ))}
          </div>
        </Panel>
      )}
      <Panel title="Últimas compras">
        <ul className="text-sm space-y-1">
          {q.data?.compras.slice(0, 15).map(c => <li key={c.id} className="flex justify-between"><span>{brDate(c.data)} · {c.itemNome} ({c.quantidade}){c.fornecedor ? ` · ${c.fornecedor}` : ""}</span><span className="tabular-nums">{brl(c.custoTotalCentavos)}</span></li>)}
        </ul>
      </Panel>
      <Panel title="Lotes, validade e saldo" eyebrow="Controle físico de produtos abertos e lacrados" action={<Button size="sm" variant="outline" className="rounded-full" disabled={!q.data?.itens.length} onClick={() => { const i = q.data?.itens[0]; if (i) setLote({ itemId: i.id, codigoLote: "", validadeEm: "", quantidadeInicial: 1, quantidadeRestante: 1, custoTotalCentavos: 0, recebidoEm: todayLocal(), observacoes: "" }); }}><Plus className="h-3.5 w-3.5" /> Lote</Button>}>
        {(q.data?.lotes?.length ?? 0) === 0 ? <Empty>Nenhum lote cadastrado. Registre a validade e o saldo de cada produto recebido.</Empty> : <div className="space-y-2">{q.data?.lotes.map(l => <div key={l.id} className="flex flex-col gap-2 rounded-xl border border-border/70 bg-paper p-3 sm:flex-row sm:items-center sm:justify-between"><div><div className="flex items-center gap-2"><p className="font-medium">{l.itemNome}</p><Tag tone={l.vencido ? "danger" : l.venceEmBreve ? "brass" : "sage"}>{l.status}</Tag></div><p className="text-xs text-muted-foreground">Lote {l.codigoLote || "sem código"} · saldo {l.quantidadeRestante}/{l.quantidadeInicial} {l.unidade}{l.validadeEm ? ` · validade ${brDate(l.validadeEm)}` : ""}</p></div><div className="flex items-center gap-2"><Button size="sm" variant="ghost" className="h-9 text-xs" disabled={l.status === "aberto" || l.status === "esgotado" || l.status === "descartado"} onClick={() => statusLote.mutate({ id: l.id, status: "aberto" })}>Abrir</Button><Button size="sm" variant="ghost" className="h-9 text-xs text-destructive" disabled={l.status === "descartado" || l.status === "esgotado"} onClick={() => statusLote.mutate({ id: l.id, status: "descartado" })}>Descartar</Button></div></div>)}</div>}
      </Panel>

      {item && (
        <Dialog open onOpenChange={o => !o && setItem(null)}>
          <DialogContent>
            <DialogHeader><DialogTitle>Item de estoque</DialogTitle></DialogHeader>
            <div className="grid gap-3 sm:grid-cols-2">
              <Field label="Nome" className="sm:col-span-2"><Input value={item.nome} onChange={e => setItem({ ...item, nome: e.target.value })} /></Field>
              <Field label="Categoria"><Input value={item.categoria} onChange={e => setItem({ ...item, categoria: e.target.value })} /></Field>
              <Field label="Unidade"><Input value={item.unidade} onChange={e => setItem({ ...item, unidade: e.target.value })} placeholder="un, frasco, pacote" /></Field>
              <Field label="Quantidade atual"><Input inputMode="numeric" value={item.quantidade} onChange={e => setItem({ ...item, quantidade: Math.max(0, Number(e.target.value.replace(/\D/g, "")) || 0) })} /></Field>
              <Field label="Estoque mínimo"><Input inputMode="numeric" value={item.estoqueMinimo} onChange={e => setItem({ ...item, estoqueMinimo: Number(e.target.value.replace(/\D/g, "")) || 0 })} /></Field>
              <Field label="Último custo unitário" className="sm:col-span-2"><MoneyInput value={item.ultimoCustoCentavos} onChange={c => setItem({ ...item, ultimoCustoCentavos: c })} /></Field>
            </div>
            <Button className="h-11 w-full rounded-full sm:h-9 sm:w-auto" disabled={item.nome.length < 2 || salvar.isPending} onClick={() => salvar.mutate({ id: item.id, nome: item.nome, categoria: item.categoria || null, unidade: item.unidade || "un", quantidade: item.quantidade, estoqueMinimo: item.estoqueMinimo, ultimoCustoCentavos: item.ultimoCustoCentavos })}>Salvar</Button>
          </DialogContent>
        </Dialog>
      )}
      {compra && (
        <Dialog open onOpenChange={o => !o && setCompra(null)}>
          <DialogContent>
            <DialogHeader><DialogTitle>Registrar compra</DialogTitle></DialogHeader>
            <div className="grid gap-3 sm:grid-cols-2">
              <Field label="Quantidade"><Input inputMode="numeric" value={compra.quantidade} onChange={e => setCompra({ ...compra, quantidade: Math.max(1, Number(e.target.value.replace(/\D/g, "")) || 1) })} /></Field>
              <Field label="Custo total"><MoneyInput value={compra.custoTotalCentavos} onChange={c => setCompra({ ...compra, custoTotalCentavos: c })} /></Field>
              <Field label="Fornecedor" className="sm:col-span-2"><Input value={compra.fornecedor} onChange={e => setCompra({ ...compra, fornecedor: e.target.value })} /></Field>
              <Field label="Data"><Input type="date" value={compra.data} onChange={e => setCompra({ ...compra, data: e.target.value })} /></Field>
              <Field label="Forma">
                <select value={compra.formaPagamento} onChange={e => setCompra({ ...compra, formaPagamento: e.target.value as Pagamento })} className="h-11 sm:h-9 w-full rounded-md border border-input bg-transparent px-2 text-sm">
                  {Object.entries(PAGAMENTO_LABEL).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
                </select>
              </Field>
              <label className="flex min-h-11 items-center gap-2 text-sm sm:min-h-0"><Switch checked={compra.status === "pago"} onCheckedChange={v => setCompra({ ...compra, status: v ? "pago" : "pendente" })} /> Já pago</label>
            </div>
            <Button className="h-11 w-full rounded-full sm:h-9 sm:w-auto" disabled={comprar.isPending} onClick={() => comprar.mutate({ ...compra, fornecedor: compra.fornecedor || undefined })}>Registrar</Button>
          </DialogContent>
        </Dialog>
      )}
      {lote && <Dialog open onOpenChange={o => !o && setLote(null)}><DialogContent><DialogHeader><DialogTitle>Novo lote de estoque</DialogTitle></DialogHeader><div className="grid gap-3 sm:grid-cols-2"><Field label="Produto" className="sm:col-span-2"><select value={lote.itemId} onChange={e => setLote({ ...lote, itemId: Number(e.target.value) })} className="h-10 w-full rounded-md border border-input bg-transparent px-2 text-sm">{q.data?.itens.map(i => <option key={i.id} value={i.id}>{i.nome} ({i.unidade})</option>)}</select></Field><Field label="Código do lote"><Input value={lote.codigoLote} onChange={e => setLote({ ...lote, codigoLote: e.target.value })} /></Field><Field label="Validade"><Input type="date" value={lote.validadeEm} onChange={e => setLote({ ...lote, validadeEm: e.target.value })} /></Field><Field label="Quantidade"><Input inputMode="numeric" value={lote.quantidadeInicial} onChange={e => setLote({ ...lote, quantidadeInicial: Math.max(1, Number(e.target.value) || 1), quantidadeRestante: Math.max(1, Number(e.target.value) || 1) })} /></Field><Field label="Custo total"><MoneyInput value={lote.custoTotalCentavos} onChange={c => setLote({ ...lote, custoTotalCentavos: c })} /></Field><Field label="Recebido em"><Input type="date" value={lote.recebidoEm} onChange={e => setLote({ ...lote, recebidoEm: e.target.value })} /></Field><Field label="Observações" className="sm:col-span-2"><Input value={lote.observacoes} onChange={e => setLote({ ...lote, observacoes: e.target.value })} placeholder="Marca, cor, armazenamento…" /></Field></div><Button className="w-full rounded-full sm:w-auto" disabled={salvarLote.isPending} onClick={() => salvarLote.mutate({ itemId: lote.itemId, fornecedorId: null, codigoLote: lote.codigoLote || null, validadeEm: lote.validadeEm || null, quantidadeInicial: lote.quantidadeInicial, quantidadeRestante: lote.quantidadeRestante, unidade: q.data?.itens.find(i => i.id === lote.itemId)?.unidade ?? "un", custoTotalCentavos: lote.custoTotalCentavos, status: "lacrado", recebidoEm: lote.recebidoEm, observacoes: lote.observacoes || null })}>Salvar lote</Button></DialogContent></Dialog>}
    </div>
  );
}
