import AdminLayout from "@/components/admin/AdminLayout";
import { Empty, Field, Panel, Tag } from "@/components/admin/Kit";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { trpc } from "@/lib/trpc";
import { Building2, HardHat, Package, Pencil, Phone, Plus, Search, Trash2, Wrench } from "lucide-react";
import { useMemo, useState } from "react";
import { toast } from "sonner";

const CATEGORIAS = {
  materiais: "Materiais",
  manutencao_predial: "Manutenção predial",
  equipamentos: "Equipamentos",
  descartaveis: "Descartáveis",
  outros: "Outros",
} as const;
type Categoria = keyof typeof CATEGORIAS;
type Form = { id?: number; nome: string; categoria: Categoria; telefone: string; whatsapp: string; observacoes: string; ativo: boolean };

const ICONES: Record<Categoria, typeof Package> = {
  materiais: Package,
  manutencao_predial: HardHat,
  equipamentos: Wrench,
  descartaveis: Building2,
  outros: Building2,
};

function telefoneLink(value: string) {
  const digits = value.replace(/\D/g, "");
  return digits.length >= 10 ? `https://wa.me/${digits.startsWith("55") ? digits : `55${digits}`}` : "#";
}

export default function Fornecedores() {
  const [busca, setBusca] = useState("");
  const [categoria, setCategoria] = useState("todas");
  const [form, setForm] = useState<Form | null>(null);
  const utils = trpc.useUtils();
  const q = trpc.admin.fornecedores.lista.useQuery({ busca: busca || undefined, categoria });
  const salvar = trpc.admin.fornecedores.salvar.useMutation({ onSuccess: () => { utils.admin.fornecedores.lista.invalidate(); setForm(null); toast.success("Contato salvo no diretório."); }, onError: e => toast.error(e.message) });
  const arquivar = trpc.admin.fornecedores.arquivar.useMutation({ onSuccess: () => { utils.admin.fornecedores.lista.invalidate(); toast.success("Contato removido do diretório."); }, onError: e => toast.error(e.message) });
  const totais = useMemo(() => Object.keys(CATEGORIAS).map(k => ({ categoria: k as Categoria, total: q.data?.filter(f => f.categoria === k).length ?? 0 })), [q.data]);

  return (
    <AdminLayout
      title="Fornecedores e manutenção"
      subtitle="Contatos internos para reposição, suporte e emergências do estúdio."
      actions={<Button size="sm" className="rounded-full" onClick={() => setForm({ nome: "", categoria: "materiais", telefone: "", whatsapp: "", observacoes: "", ativo: true })}><Plus className="h-4 w-4" /> Novo contato</Button>}
    >
      <div className="space-y-6">
        <div className="grid gap-3 grid-cols-2 lg:grid-cols-5">
          {totais.map(({ categoria: key, total }) => <div key={key} className="rounded-2xl border border-border/70 bg-paper p-4"><p className="text-xs text-muted-foreground">{CATEGORIAS[key]}</p><p className="mt-1 font-display text-2xl text-navy">{total}</p></div>)}
        </div>
        <Panel title="Busca rápida" eyebrow="Diretório restrito ao painel administrativo">
          <div className="grid gap-3 md:grid-cols-[1fr_220px]">
            <label className="relative"><Search className="absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-muted-foreground" /><Input className="pl-9" value={busca} onChange={e => setBusca(e.target.value)} placeholder="Nome, telefone ou observação…" /></label>
            <select value={categoria} onChange={e => setCategoria(e.target.value)} className="h-10 rounded-md border border-input bg-transparent px-3 text-sm"><option value="todas">Todas as categorias</option>{Object.entries(CATEGORIAS).map(([k, v]) => <option key={k} value={k}>{v}</option>)}</select>
          </div>
        </Panel>
        <Panel title="Contatos cadastrados" action={<span className="text-xs text-muted-foreground">{q.data?.length ?? 0} encontrados</span>}>
          {q.isLoading ? <p className="text-sm text-muted-foreground">Carregando diretório…</p> : q.data?.length === 0 ? <Empty>Nenhum contato encontrado. Cadastre fornecedores de materiais, manutenção ou equipamentos.</Empty> : (
            <div className="grid gap-3 md:grid-cols-2 xl:grid-cols-3">
              {q.data?.map(f => { const Icon = ICONES[f.categoria as Categoria] ?? Building2; const contato = f.whatsapp || f.telefone; return (
                <article key={f.id} className="rounded-2xl border border-border/70 bg-paper p-4 transition hover:border-nude/60 hover:shadow-sm">
                  <div className="flex items-start justify-between gap-3"><div className="flex min-w-0 items-center gap-3"><div className="grid h-10 w-10 shrink-0 place-items-center rounded-xl bg-beige text-navy"><Icon className="h-5 w-5" /></div><div className="min-w-0"><h3 className="truncate font-semibold">{f.nome}</h3><Tag tone="muted">{CATEGORIAS[f.categoria as Categoria]}</Tag></div></div><Button size="icon" variant="ghost" className="h-9 w-9 shrink-0" aria-label="Editar contato" onClick={() => setForm({ id: f.id, nome: f.nome, categoria: f.categoria as Categoria, telefone: f.telefone ?? "", whatsapp: f.whatsapp ?? "", observacoes: f.observacoes ?? "", ativo: f.ativo })}><Pencil className="h-4 w-4" /></Button></div>
                  {contato && <a href={telefoneLink(contato)} target="_blank" rel="noreferrer" className="mt-4 flex items-center gap-2 text-sm font-medium text-navy hover:text-nude"><Phone className="h-4 w-4" /> {f.whatsapp || f.telefone}{f.whatsapp ? " · WhatsApp" : ""}</a>}
                  {f.observacoes && <p className="mt-3 whitespace-pre-wrap text-sm leading-relaxed text-muted-foreground">{f.observacoes}</p>}
                  <button className="mt-4 inline-flex items-center gap-1 text-xs text-muted-foreground hover:text-destructive" onClick={() => confirm(`Remover ${f.nome} do diretório?`) && arquivar.mutate({ id: f.id })}><Trash2 className="h-3.5 w-3.5" /> Remover</button>
                </article>
              ); })}
            </div>
          )}
        </Panel>
      </div>
      {form && <Dialog open onOpenChange={open => !open && setForm(null)}><DialogContent className="max-w-lg"><DialogHeader><DialogTitle>{form.id ? "Editar contato" : "Novo contato"}</DialogTitle></DialogHeader><div className="grid gap-3 sm:grid-cols-2"><Field label="Nome da empresa ou prestador" className="sm:col-span-2"><Input autoFocus value={form.nome} onChange={e => setForm({ ...form, nome: e.target.value })} placeholder="Ex.: Distribuidora das Nail Designers" /></Field><Field label="Categoria"><select value={form.categoria} onChange={e => setForm({ ...form, categoria: e.target.value as Categoria })} className="h-10 w-full rounded-md border border-input bg-transparent px-2 text-sm">{Object.entries(CATEGORIAS).map(([k, v]) => <option key={k} value={k}>{v}</option>)}</select></Field><Field label="Telefone"><Input value={form.telefone} onChange={e => setForm({ ...form, telefone: e.target.value })} placeholder="(47) 99999-9999" /></Field><Field label="WhatsApp" className="sm:col-span-2"><Input value={form.whatsapp} onChange={e => setForm({ ...form, whatsapp: e.target.value })} placeholder="(47) 99999-9999" /></Field><Field label="Observações internas" className="sm:col-span-2"><textarea value={form.observacoes} onChange={e => setForm({ ...form, observacoes: e.target.value })} className="min-h-24 w-full rounded-md border border-input bg-transparent px-3 py-2 text-sm" placeholder="Horário, prazo de entrega, chave Pix, garantia…" /></Field></div><Button className="w-full rounded-full sm:w-auto" disabled={form.nome.trim().length < 2 || salvar.isPending} onClick={() => salvar.mutate({ ...form, telefone: form.telefone || null, whatsapp: form.whatsapp || null, observacoes: form.observacoes || null })}>Salvar contato</Button></DialogContent></Dialog>}
    </AdminLayout>
  );
}
