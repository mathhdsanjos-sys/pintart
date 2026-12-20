import AdminLayout from "@/components/admin/AdminLayout";
import { baixarCsv, Empty, Field, MoneyInput, Panel, statusTone, Tag } from "@/components/admin/Kit";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Dialog, DialogContent, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Switch } from "@/components/ui/switch";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Textarea } from "@/components/ui/textarea";
import { trpc } from "@/lib/trpc";
import { brl, dateOnly, todayLocal } from "@/lib/format";
import { uploadFile } from "@/lib/upload";
import { Download, Loader2, Pencil, Plus, Trash2 } from "lucide-react";
import { useMemo, useState } from "react";
import { Bar, BarChart, CartesianGrid, ResponsiveContainer, Tooltip, XAxis, YAxis } from "recharts";
import { toast } from "sonner";

/* ───────────────────────── Álbum ───────────────────────── */
type Insp = { id?: number; titulo: string; pasta: "meu_trabalho" | "internet"; tecnica: string; formato: string; cor: string; tags: string; url: string; fonte: string; visivel: boolean; ordem: number };

export function AlbumAdmin() {
  const q = trpc.admin.album.lista.useQuery();
  const utils = trpc.useUtils();
  const [f, setF] = useState<Insp | null>(null);
  const salvar = trpc.admin.album.salvar.useMutation({ onSuccess: () => { utils.admin.album.lista.invalidate(); setF(null); } });
  const excluir = trpc.admin.album.excluir.useMutation({ onSuccess: () => utils.admin.album.lista.invalidate() });
  return (
    <AdminLayout title="Álbum de inspirações" subtitle="Fotos mostradas às clientes no portal" actions={<Button size="sm" className="rounded-full" onClick={() => setF({ titulo: "", pasta: "meu_trabalho", tecnica: "", formato: "", cor: "", tags: "", url: "", fonte: "", visivel: true, ordem: 0 })}><Plus className="h-4 w-4" /> Foto</Button>}>
      <div className="grid gap-4 grid-cols-2 md:grid-cols-4 xl:grid-cols-5">
        {q.data?.map(i => (
          <figure key={i.id} className="rounded-2xl border border-border bg-paper overflow-hidden">
            <img src={i.url} alt={i.titulo} className="aspect-[3/4] w-full object-cover" />
            <figcaption className="p-3 space-y-1">
              <p className="text-sm font-semibold truncate">{i.titulo}</p>
              <p className="text-[11px] text-muted-foreground truncate">{[i.tecnica, i.formato, i.cor].filter(Boolean).join(" · ")}</p>
              <div className="flex items-center gap-1">
                <Tag>{i.pasta === "meu_trabalho" ? "Portfólio" : "Internet"}</Tag>
                {!i.visivel && <Tag tone="danger">Oculta</Tag>}
                <button className="ml-auto text-muted-foreground" onClick={() => setF({ id: i.id, titulo: i.titulo, pasta: i.pasta, tecnica: i.tecnica ?? "", formato: i.formato ?? "", cor: i.cor ?? "", tags: (i.tags ?? []).join(", "), url: i.url, fonte: i.fonte ?? "", visivel: i.visivel, ordem: i.ordem })}><Pencil className="h-3.5 w-3.5" /></button>
              </div>
            </figcaption>
          </figure>
        ))}
      </div>
      {f && (
        <Dialog open onOpenChange={o => !o && setF(null)}>
          <DialogContent>
            <DialogHeader><DialogTitle>Foto do álbum</DialogTitle></DialogHeader>
            <div className="grid gap-3 sm:grid-cols-2">
              <Field label="Título" className="sm:col-span-2"><Input value={f.titulo} onChange={e => setF({ ...f, titulo: e.target.value })} /></Field>
              <Field label="Pasta">
                <select value={f.pasta} onChange={e => setF({ ...f, pasta: e.target.value as never })} className="h-11 sm:h-9 w-full rounded-md border border-input bg-transparent px-2 text-sm">
                  <option value="meu_trabalho">Meu trabalho</option>
                  <option value="internet">Referência da internet</option>
                </select>
              </Field>
              <Field label="Fonte"><Input value={f.fonte} onChange={e => setF({ ...f, fonte: e.target.value })} /></Field>
              <Field label="Técnica"><Input value={f.tecnica} onChange={e => setF({ ...f, tecnica: e.target.value })} /></Field>
              <Field label="Formato"><Input value={f.formato} onChange={e => setF({ ...f, formato: e.target.value })} /></Field>
              <Field label="Cor"><Input value={f.cor} onChange={e => setF({ ...f, cor: e.target.value })} /></Field>
              <Field label="Tags (separadas por vírgula)"><Input value={f.tags} onChange={e => setF({ ...f, tags: e.target.value })} /></Field>
              <Field label="Imagem" className="sm:col-span-2">
                <div className="flex items-center gap-2">
                  {f.url && <img src={f.url} className="h-14 w-14 rounded-lg object-cover" alt="" />}
                  <Input type="file" accept="image/*" onChange={async e => { const file = e.target.files?.[0]; if (!file) return; try { const r = await uploadFile(file, "album"); setF({ ...f, url: r.url! }); } catch (err) { toast.error((err as Error).message); } }} />
                </div>
              </Field>
              <label className="flex items-center gap-2 text-sm"><Switch checked={f.visivel} onCheckedChange={v => setF({ ...f, visivel: v })} /> Visível no portal</label>
            </div>
            <div className="flex justify-between">
              {f.id && <Button variant="ghost" className="text-destructive" onClick={() => { excluir.mutate({ id: f.id! }); setF(null); }}><Trash2 className="h-4 w-4" /></Button>}
              <Button className="rounded-full ml-auto" disabled={!f.url || f.titulo.length < 2 || salvar.isPending} onClick={() => salvar.mutate({ id: f.id, titulo: f.titulo, pasta: f.pasta, tecnica: f.tecnica || null, formato: f.formato || null, cor: f.cor || null, tags: f.tags.split(",").map(t => t.trim()).filter(Boolean), url: f.url, fonte: f.fonte || null, visivel: f.visivel, ordem: f.ordem })}>Salvar</Button>
            </div>
          </DialogContent>
        </Dialog>
      )}
    </AdminLayout>
  );
}

/* ───────────────────────── Vitrine ───────────────────────── */
type Prod = { id?: number; categoriaId: number; nome: string; descricao: string; comentario: string; link: string; imagemUrl: string; precoCentavos: number | null; destaque: boolean; status: "ativo" | "rascunho"; ordem: number };

export function LojaAdmin() {
  const [dias, setDias] = useState(30);
  const lista = trpc.admin.vitrine.lista.useQuery();
  const met = trpc.admin.vitrine.metricas.useQuery({ dias });
  const utils = trpc.useUtils();
  const [p, setP] = useState<Prod | null>(null);
  const [cat, setCat] = useState<{ id?: number; nome: string } | null>(null);
  const salvar = trpc.admin.vitrine.salvar.useMutation({ onSuccess: () => { utils.admin.vitrine.lista.invalidate(); setP(null); toast.success("Produto salvo."); } });
  const salvarCat = trpc.admin.vitrine.salvarCategoria.useMutation({ onSuccess: () => { utils.admin.vitrine.lista.invalidate(); setCat(null); } });
  const excluir = trpc.admin.vitrine.excluir.useMutation({ onSuccess: () => utils.admin.vitrine.lista.invalidate() });
  const csv = trpc.admin.vitrine.exportCsv.useQuery(undefined, { enabled: false });
  const grafico = useMemo(() => met.data?.porDia.map(d => ({ ...d, dia: d.data.slice(8, 10) + "/" + d.data.slice(5, 7) })) ?? [], [met.data]);

  return (
    <AdminLayout
      title="Vitrine e métricas"
      subtitle="Produtos recomendados (links de afiliado)"
      actions={
        <div className="flex gap-2">
          <Button size="sm" variant="outline" className="rounded-full" onClick={() => setCat({ nome: "" })}>Categoria</Button>
          <Button size="sm" className="rounded-full" onClick={() => lista.data?.categorias[0] && setP({ categoriaId: lista.data.categorias[0].id, nome: "", descricao: "", comentario: "", link: "", imagemUrl: "", precoCentavos: null, destaque: false, status: "ativo", ordem: 0 })}><Plus className="h-4 w-4" /> Produto</Button>
        </div>
      }
    >
      <div className="grid gap-3 grid-cols-2 lg:grid-cols-4 mb-6">
        {[
          ["Visitantes", met.data?.visitantesUnicos ?? 0],
          ["Visualizações da vitrine", met.data?.totalViews ?? 0],
          ["Cliques nos produtos", met.data?.cliques ?? 0],
          ["Taxa de clique", `${Math.round((met.data?.ctr ?? 0) * 100)}%`],
        ].map(([l, v]) => (
          <div key={String(l)} className="rounded-2xl border border-border bg-paper p-4">
            <p className="text-[11px] uppercase tracking-[0.2em] text-muted-foreground font-semibold">{l}</p>
            <p className="font-display text-2xl mt-1">{v}</p>
          </div>
        ))}
      </div>
      <div className="grid gap-6 lg:grid-cols-2 mb-6">
        <Panel title="Últimos dias" action={<select value={dias} onChange={e => setDias(Number(e.target.value))} className="h-10 sm:h-7 rounded-md border border-input bg-transparent px-3 sm:px-2 text-sm sm:text-xs"><option value={7}>7 dias</option><option value={30}>30 dias</option><option value={90}>90 dias</option></select>}>
          <div className="h-56">
            <ResponsiveContainer width="100%" height="100%">
              <BarChart data={grafico}>
                <CartesianGrid strokeDasharray="3 3" stroke="var(--border)" />
                <XAxis dataKey="dia" fontSize={11} />
                <YAxis fontSize={11} allowDecimals={false} />
                <Tooltip />
                <Bar dataKey="views" name="Vitrine" fill="var(--nude)" radius={[4, 4, 0, 0]} />
                <Bar dataKey="clicks" name="Cliques" fill="var(--navy)" radius={[4, 4, 0, 0]} />
              </BarChart>
            </ResponsiveContainer>
          </div>
        </Panel>
        <Panel title="Produtos mais clicados" action={<Button size="sm" variant="ghost" onClick={async () => { const r = await csv.refetch(); if (r.data) baixarCsv(r.data.nome, r.data.csv); }}><Download className="h-3.5 w-3.5" /> CSV</Button>}>
          <ul className="space-y-2 text-sm">
            {met.data?.porProduto.slice(0, 10).map(x => (
              <li key={x.id} className="flex justify-between gap-2">
                <span className="truncate">{x.nome}</span>
                <span className="text-xs text-muted-foreground tabular-nums">{x.cliques} cliques · {Math.round(x.ctr * 100)}% CTR</span>
              </li>
            ))}
          </ul>
          {met.data?.porProduto.length === 0 && <Empty>Sem dados ainda. Os cliques das clientes aparecem aqui.</Empty>}
        </Panel>
      </div>
      {lista.data?.categorias.map(c => (
        <Panel key={c.id} title={c.nome} className="mb-6" action={<Button size="sm" variant="ghost" onClick={() => setCat({ id: c.id, nome: c.nome })}><Pencil className="h-3.5 w-3.5" /></Button>}>
          <div className="grid gap-3 md:grid-cols-3">
            {lista.data!.produtos.filter(x => x.categoriaId === c.id).map(x => (
              <div key={x.id} className="rounded-xl border border-border p-3 flex gap-3">
                {x.imagemUrl ? <img src={x.imagemUrl} className="h-16 w-16 rounded-lg object-cover" alt="" /> : <div className="h-16 w-16 rounded-lg bg-blush/50" />}
                <div className="min-w-0 flex-1">
                  <p className="font-semibold text-sm truncate">{x.nome}</p>
                  <p className="text-xs text-muted-foreground">{x.precoCentavos ? brl(x.precoCentavos) : ""}</p>
                  <div className="flex gap-1 mt-1"><Tag tone={statusTone(x.status)}>{x.status}</Tag>{x.destaque && <Tag tone="brass">destaque</Tag>}</div>
                </div>
                <div className="flex flex-col gap-1">
                  <button onClick={() => setP({ id: x.id, categoriaId: x.categoriaId, nome: x.nome, descricao: x.descricao ?? "", comentario: x.comentario ?? "", link: x.link, imagemUrl: x.imagemUrl ?? "", precoCentavos: x.precoCentavos, destaque: x.destaque, status: x.status, ordem: x.ordem })}><Pencil className="h-3.5 w-3.5" /></button>
                  <button className="text-destructive" onClick={() => confirm("Excluir produto?") && excluir.mutate({ id: x.id })}><Trash2 className="h-3.5 w-3.5" /></button>
                </div>
              </div>
            ))}
          </div>
        </Panel>
      ))}

      {cat && (
        <Dialog open onOpenChange={o => !o && setCat(null)}>
          <DialogContent>
            <DialogHeader><DialogTitle>Categoria da vitrine</DialogTitle></DialogHeader>
            <Input value={cat.nome} onChange={e => setCat({ ...cat, nome: e.target.value })} />
            <Button disabled={cat.nome.length < 2} onClick={() => salvarCat.mutate({ id: cat.id, nome: cat.nome })}>Salvar</Button>
          </DialogContent>
        </Dialog>
      )}
      {p && (
        <Dialog open onOpenChange={o => !o && setP(null)}>
          <DialogContent className="max-w-lg">
            <DialogHeader><DialogTitle>Produto</DialogTitle></DialogHeader>
            <div className="grid gap-3 sm:grid-cols-2">
              <Field label="Nome" className="sm:col-span-2"><Input value={p.nome} onChange={e => setP({ ...p, nome: e.target.value })} /></Field>
              <Field label="Categoria">
                <select value={p.categoriaId} onChange={e => setP({ ...p, categoriaId: Number(e.target.value) })} className="h-11 sm:h-9 w-full rounded-md border border-input bg-transparent px-2 text-sm">
                  {lista.data?.categorias.map(c => <option key={c.id} value={c.id}>{c.nome}</option>)}
                </select>
              </Field>
              <Field label="Preço (opcional)"><MoneyInput value={p.precoCentavos ?? 0} onChange={c => setP({ ...p, precoCentavos: c || null })} /></Field>
              <Field label="Link de afiliado" className="sm:col-span-2"><Input value={p.link} onChange={e => setP({ ...p, link: e.target.value })} placeholder="https://…" /></Field>
              <Field label="Descrição" className="sm:col-span-2"><Textarea rows={2} value={p.descricao} onChange={e => setP({ ...p, descricao: e.target.value })} /></Field>
              <Field label="Seu comentário" className="sm:col-span-2"><Input value={p.comentario} onChange={e => setP({ ...p, comentario: e.target.value })} /></Field>
              <Field label="Foto" className="sm:col-span-2">
                <div className="flex items-center gap-2">
                  {p.imagemUrl && <img src={p.imagemUrl} className="h-14 w-14 rounded-lg object-cover" alt="" />}
                  <Input type="file" accept="image/*" onChange={async e => { const file = e.target.files?.[0]; if (!file) return; try { const r = await uploadFile(file, "produto"); setP({ ...p, imagemUrl: r.url! }); } catch (err) { toast.error((err as Error).message); } }} />
                </div>
              </Field>
              <label className="flex items-center gap-2 text-sm"><Checkbox checked={p.destaque} onCheckedChange={v => setP({ ...p, destaque: !!v })} /> Destaque</label>
              <label className="flex items-center gap-2 text-sm"><Switch checked={p.status === "ativo"} onCheckedChange={v => setP({ ...p, status: v ? "ativo" : "rascunho" })} /> Visível</label>
            </div>
            <Button className="rounded-full" disabled={p.nome.length < 2 || !/^https?:\/\//.test(p.link)} onClick={() => salvar.mutate({ id: p.id, categoriaId: p.categoriaId, nome: p.nome, descricao: p.descricao || null, comentario: p.comentario || null, link: p.link, imagemUrl: p.imagemUrl || null, precoCentavos: p.precoCentavos, destaque: p.destaque, status: p.status, ordem: p.ordem })}>Salvar</Button>
          </DialogContent>
        </Dialog>
      )}
    </AdminLayout>
  );
}

/* ───────────────────────── Cursos ───────────────────────── */
export function CursosAdmin() {
  const q = trpc.admin.cursos.lista.useQuery();
  const com = trpc.admin.cursos.comentarios.useQuery();
  const utils = trpc.useUtils();
  const inv = () => utils.admin.cursos.lista.invalidate();
  const [curso, setCurso] = useState<{ id?: number; titulo: string; descricao: string; cargaHorariaH: number; precoCentavos: number; percentualCertificado: number; grupoLink: string; imagemUrl: string; instrutora: string; status: "publicado" | "rascunho"; ordem: number } | null>(null);
  const [mod, setMod] = useState<{ id?: number; cursoId: number; titulo: string } | null>(null);
  const [aula, setAula] = useState<{ id?: number; moduloId: number; titulo: string; videoUrl: string; duracaoMin: number; descricao: string; obrigatoria: boolean; materialKey: string; materialNome: string } | null>(null);
  const [mat, setMat] = useState<{ cursoId: number; clienteId: number; precoPagoCentavos: number; formaPagamento: string; status: "pendente" | "ativa" | "cancelada" } | null>(null);
  const salvar = trpc.admin.cursos.salvar.useMutation({ onSuccess: () => { inv(); setCurso(null); } });
  const salvarMod = trpc.admin.cursos.salvarModulo.useMutation({ onSuccess: () => { inv(); setMod(null); } });
  const salvarAula = trpc.admin.cursos.salvarAula.useMutation({ onSuccess: () => { inv(); setAula(null); } });
  const delMod = trpc.admin.cursos.excluirModulo.useMutation({ onSuccess: inv });
  const delAula = trpc.admin.cursos.excluirAula.useMutation({ onSuccess: inv });
  const matricular = trpc.admin.cursos.matricular.useMutation({ onSuccess: () => { inv(); setMat(null); toast.success("Matrícula registrada."); } });
  const mudarMat = trpc.admin.cursos.mudarMatricula.useMutation({ onSuccess: inv });
  const moderar = trpc.admin.cursos.moderarComentario.useMutation({ onSuccess: () => utils.admin.cursos.comentarios.invalidate() });
  const [resposta, setResposta] = useState<Record<number, string>>({});
  const [aberto, setAberto] = useState<number | null>(null);

  return (
    <AdminLayout title="Cursos" subtitle="Área de membros com progresso e certificado" actions={<Button size="sm" className="rounded-full" onClick={() => setCurso({ titulo: "", descricao: "", cargaHorariaH: 0, precoCentavos: 0, percentualCertificado: 100, grupoLink: "", imagemUrl: "", instrutora: "", status: "rascunho", ordem: 0 })}><Plus className="h-4 w-4" /> Curso</Button>}>
      <Tabs defaultValue="cursos">
        <TabsList className="flex-wrap"><TabsTrigger value="cursos">Cursos</TabsTrigger><TabsTrigger value="matriculas">Matrículas</TabsTrigger><TabsTrigger value="comentarios">Comentários</TabsTrigger></TabsList>
        <TabsContent value="cursos" className="pt-4 space-y-4">
          {q.data?.cursos.map(c => {
            const mods = q.data!.modulos.filter(m => m.cursoId === c.id);
            return (
              <Panel key={c.id} title={c.titulo} eyebrow={`${c.status} · ${c.cargaHorariaH}h · ${brl(c.precoCentavos)} · ${c.aulas} aulas`} action={
                <div className="flex gap-1">
                  <Button size="sm" variant="outline" onClick={() => setMat({ cursoId: c.id, clienteId: 0, precoPagoCentavos: c.precoCentavos, formaPagamento: "pix", status: "ativa" })}>Matricular</Button>
                  <Button size="sm" variant="ghost" onClick={() => setCurso({ id: c.id, titulo: c.titulo, descricao: c.descricao ?? "", cargaHorariaH: c.cargaHorariaH, precoCentavos: c.precoCentavos, percentualCertificado: c.percentualCertificado, grupoLink: c.grupoLink ?? "", imagemUrl: c.imagemUrl ?? "", instrutora: c.instrutora ?? "", status: c.status, ordem: c.ordem })}><Pencil className="h-3.5 w-3.5" /></Button>
                </div>
              }>
                <p className="text-xs text-muted-foreground mb-3">{c.matriculas} matrículas · {brl(c.receita)} receita</p>
                <div className="space-y-2">
                  {mods.map(m => (
                    <div key={m.id} className="rounded-xl border border-border p-3">
                      <div className="flex items-center justify-between">
                        <button className="font-semibold text-sm" onClick={() => setAberto(aberto === m.id ? null : m.id)}>{m.titulo}</button>
                        <div className="flex gap-1">
                          <Button size="sm" variant="ghost" className="h-10 sm:h-7 text-xs" onClick={() => setAula({ moduloId: m.id, titulo: "", videoUrl: "", duracaoMin: 0, descricao: "", obrigatoria: true, materialKey: "", materialNome: "" })}>+ aula</Button>
                          <Button size="sm" variant="ghost" className="h-10 sm:h-7" onClick={() => setMod({ id: m.id, cursoId: c.id, titulo: m.titulo })}><Pencil className="h-3 w-3" /></Button>
                          <Button size="sm" variant="ghost" className="h-10 sm:h-7 text-destructive" onClick={() => confirm("Excluir módulo e aulas?") && delMod.mutate({ id: m.id })}><Trash2 className="h-3 w-3" /></Button>
                        </div>
                      </div>
                      <ul className="mt-2 space-y-1">
                        {q.data!.aulas.filter(a => a.moduloId === m.id).map(a => (
                          <li key={a.id} className="flex items-center justify-between text-sm">
                            <button className="text-left" onClick={() => setAula({ id: a.id, moduloId: a.moduloId, titulo: a.titulo, videoUrl: a.videoUrl ?? "", duracaoMin: a.duracaoMin, descricao: a.descricao ?? "", obrigatoria: a.obrigatoria, materialKey: a.materialKey ?? "", materialNome: a.materialNome ?? "" })}>{a.titulo} <span className="text-xs text-muted-foreground">{a.duracaoMin} min</span></button>
                            <button className="text-destructive" onClick={() => confirm("Excluir aula?") && delAula.mutate({ id: a.id })}><Trash2 className="h-3 w-3" /></button>
                          </li>
                        ))}
                      </ul>
                    </div>
                  ))}
                  <Button size="sm" variant="outline" className="rounded-full" onClick={() => setMod({ cursoId: c.id, titulo: "" })}>+ módulo</Button>
                </div>
              </Panel>
            );
          })}
        </TabsContent>
        <TabsContent value="matriculas" className="pt-4">
          <Panel>
            <ul className="divide-y divide-border/60 text-sm">
              {q.data?.matriculas.map(m => (
                <li key={m.id} className="py-2 flex flex-wrap items-center justify-between gap-2">
                  <span>{m.clienteNome} · <span className="text-muted-foreground">{q.data.cursos.find(c => c.id === m.cursoId)?.titulo}</span></span>
                  <span className="flex items-center gap-2">
                    <span className="text-xs text-muted-foreground">{m.aulasFeitas} aulas · {brl(m.precoPagoCentavos)} · {dateOnly(m.criadoEm)}</span>
                    <Tag tone={statusTone(m.status)}>{m.status}</Tag>
                    {m.certificadoCodigo && <Tag tone="brass">certificado</Tag>}
                    <select value={m.status} onChange={e => mudarMat.mutate({ id: m.id, status: e.target.value as never })} className="h-10 sm:h-7 rounded-md border border-input bg-transparent px-3 sm:px-2 text-sm sm:text-xs">
                      <option value="pendente">pendente</option><option value="ativa">ativa</option><option value="cancelada">cancelada</option>
                    </select>
                  </span>
                </li>
              ))}
            </ul>
          </Panel>
        </TabsContent>
        <TabsContent value="comentarios" className="pt-4">
          <Panel>
            <ul className="space-y-3 text-sm">
              {com.data?.map(x => (
                <li key={x.c.id} className="rounded-xl border border-border p-3 space-y-2">
                  <p className="text-xs text-muted-foreground">{x.nome} · {x.aula} · <Tag tone={statusTone(x.c.status)}>{x.c.status}</Tag></p>
                  <p>{x.c.texto}</p>
                  {x.c.respostaAdmin && <p className="text-xs text-ametista-deep">Resposta: {x.c.respostaAdmin}</p>}
                  <div className="flex gap-2">
                    <Input value={resposta[x.c.id] ?? ""} onChange={e => setResposta({ ...resposta, [x.c.id]: e.target.value })} placeholder="Responder…" className="h-8" />
                    <Button size="sm" variant="outline" onClick={() => moderar.mutate({ id: x.c.id, resposta: resposta[x.c.id] })}>Responder</Button>
                    <Button size="sm" variant="ghost" onClick={() => moderar.mutate({ id: x.c.id, status: x.c.status === "oculto" ? "aprovado" : "oculto" })}>{x.c.status === "oculto" ? "Mostrar" : "Ocultar"}</Button>
                  </div>
                </li>
              ))}
            </ul>
          </Panel>
        </TabsContent>
      </Tabs>

      {curso && (
        <Dialog open onOpenChange={o => !o && setCurso(null)}>
          <DialogContent className="max-w-lg">
            <DialogHeader><DialogTitle>Curso</DialogTitle></DialogHeader>
            <div className="grid gap-3 sm:grid-cols-2">
              <Field label="Título" className="sm:col-span-2"><Input value={curso.titulo} onChange={e => setCurso({ ...curso, titulo: e.target.value })} /></Field>
              <Field label="Descrição" className="sm:col-span-2"><Textarea rows={3} value={curso.descricao} onChange={e => setCurso({ ...curso, descricao: e.target.value })} /></Field>
              <Field label="Carga horária (h)"><Input inputMode="numeric" value={curso.cargaHorariaH} onChange={e => setCurso({ ...curso, cargaHorariaH: Number(e.target.value.replace(/\D/g, "")) || 0 })} /></Field>
              <Field label="Preço"><MoneyInput value={curso.precoCentavos} onChange={c => setCurso({ ...curso, precoCentavos: c })} /></Field>
              <Field label="% para certificado"><Input inputMode="numeric" value={curso.percentualCertificado} onChange={e => setCurso({ ...curso, percentualCertificado: Number(e.target.value.replace(/\D/g, "")) || 100 })} /></Field>
              <Field label="Instrutora"><Input value={curso.instrutora} onChange={e => setCurso({ ...curso, instrutora: e.target.value })} /></Field>
              <Field label="Link do grupo de alunas" className="sm:col-span-2"><Input value={curso.grupoLink} onChange={e => setCurso({ ...curso, grupoLink: e.target.value })} /></Field>
              <Field label="Capa" className="sm:col-span-2">
                <div className="flex items-center gap-2">
                  {curso.imagemUrl && <img src={curso.imagemUrl} className="h-12 w-20 rounded-lg object-cover" alt="" />}
                  <Input type="file" accept="image/*" onChange={async e => { const file = e.target.files?.[0]; if (!file) return; try { const r = await uploadFile(file, "curso_capa"); setCurso({ ...curso, imagemUrl: r.url! }); } catch (err) { toast.error((err as Error).message); } }} />
                </div>
              </Field>
              <label className="flex items-center gap-2 text-sm"><Switch checked={curso.status === "publicado"} onCheckedChange={v => setCurso({ ...curso, status: v ? "publicado" : "rascunho" })} /> Publicado</label>
            </div>
            <Button className="rounded-full" disabled={curso.titulo.length < 2 || salvar.isPending} onClick={() => salvar.mutate({ id: curso.id, titulo: curso.titulo, descricao: curso.descricao || null, cargaHorariaH: curso.cargaHorariaH, precoCentavos: curso.precoCentavos, percentualCertificado: curso.percentualCertificado, grupoLink: curso.grupoLink || null, imagemUrl: curso.imagemUrl || null, instrutora: curso.instrutora || null, status: curso.status, ordem: curso.ordem })}>Salvar</Button>
          </DialogContent>
        </Dialog>
      )}
      {mod && (
        <Dialog open onOpenChange={o => !o && setMod(null)}>
          <DialogContent>
            <DialogHeader><DialogTitle>Módulo</DialogTitle></DialogHeader>
            <Input value={mod.titulo} onChange={e => setMod({ ...mod, titulo: e.target.value })} />
            <Button disabled={mod.titulo.length < 2} onClick={() => salvarMod.mutate({ id: mod.id, cursoId: mod.cursoId, titulo: mod.titulo })}>Salvar</Button>
          </DialogContent>
        </Dialog>
      )}
      {aula && (
        <Dialog open onOpenChange={o => !o && setAula(null)}>
          <DialogContent>
            <DialogHeader><DialogTitle>Aula</DialogTitle></DialogHeader>
            <div className="grid gap-3 sm:grid-cols-2">
              <Field label="Título" className="sm:col-span-2"><Input value={aula.titulo} onChange={e => setAula({ ...aula, titulo: e.target.value })} /></Field>
              <Field label="Vídeo (link)" className="sm:col-span-2" hint="YouTube não listado, Vimeo ou link do storage"><Input value={aula.videoUrl} onChange={e => setAula({ ...aula, videoUrl: e.target.value })} /></Field>
              <Field label="Duração (min)"><Input inputMode="numeric" value={aula.duracaoMin} onChange={e => setAula({ ...aula, duracaoMin: Number(e.target.value.replace(/\D/g, "")) || 0 })} /></Field>
              <label className="flex items-end gap-2 pb-2 text-sm"><Checkbox checked={aula.obrigatoria} onCheckedChange={v => setAula({ ...aula, obrigatoria: !!v })} /> Obrigatória</label>
              <Field label="Descrição" className="sm:col-span-2"><Textarea rows={2} value={aula.descricao} onChange={e => setAula({ ...aula, descricao: e.target.value })} /></Field>
              <Field label="Material (PDF)" className="sm:col-span-2">
                <div className="flex items-center gap-2">
                  {aula.materialNome && <span className="text-xs">{aula.materialNome}</span>}
                  <Input type="file" accept=".pdf,image/*" onChange={async e => { const file = e.target.files?.[0]; if (!file) return; try { const r = await uploadFile(file, "material_curso"); setAula({ ...aula, materialKey: r.chave, materialNome: file.name }); toast.success("Material enviado."); } catch (err) { toast.error((err as Error).message); } }} />
                </div>
              </Field>
            </div>
            <Button className="rounded-full" disabled={aula.titulo.length < 2 || salvarAula.isPending} onClick={() => salvarAula.mutate({ id: aula.id, moduloId: aula.moduloId, titulo: aula.titulo, videoUrl: aula.videoUrl || null, duracaoMin: aula.duracaoMin, descricao: aula.descricao || null, obrigatoria: aula.obrigatoria, materialKey: aula.materialKey || null, materialNome: aula.materialNome || null })}>Salvar</Button>
          </DialogContent>
        </Dialog>
      )}
      {mat && (
        <Dialog open onOpenChange={o => !o && setMat(null)}>
          <DialogContent>
            <DialogHeader><DialogTitle>Nova matrícula</DialogTitle></DialogHeader>
            <div className="space-y-3">
              <Field label="Aluna">
                <select value={mat.clienteId || ""} onChange={e => setMat({ ...mat, clienteId: Number(e.target.value) })} className="h-11 sm:h-9 w-full rounded-md border border-input bg-transparent px-2 text-sm">
                  <option value="">Selecione…</option>
                  {q.data?.clientes.map(c => <option key={c.id} value={c.id}>{c.nome}</option>)}
                </select>
              </Field>
              <Field label="Valor pago"><MoneyInput value={mat.precoPagoCentavos} onChange={c => setMat({ ...mat, precoPagoCentavos: c })} /></Field>
              <Field label="Forma de pagamento">
                <select value={mat.formaPagamento} onChange={e => setMat({ ...mat, formaPagamento: e.target.value })} className="h-11 sm:h-9 w-full rounded-md border border-input bg-transparent px-2 text-sm">
                  <option value="pix">Pix</option><option value="dinheiro">Dinheiro</option><option value="credito">Crédito</option><option value="debito">Débito</option><option value="transferencia">Transferência</option>
                </select>
              </Field>
              <p className="text-xs text-muted-foreground">A venda ativa entra automaticamente no financeiro.</p>
              <Button className="rounded-full" disabled={!mat.clienteId || matricular.isPending} onClick={() => matricular.mutate({ cursoId: mat.cursoId, clienteId: mat.clienteId, precoPagoCentavos: mat.precoPagoCentavos, formaPagamento: mat.formaPagamento as never, status: mat.status })}>Matricular</Button>
            </div>
          </DialogContent>
        </Dialog>
      )}
    </AdminLayout>
  );
}

/* ───────────────────────── Comunicados ───────────────────────── */
export function ComunicadosAdmin() {
  const q = trpc.admin.comunicados.lista.useQuery();
  const utils = trpc.useUtils();
  const [f, setF] = useState<{ id?: number; titulo: string; mensagem: string; inicio: string; fim: string; ativo: boolean } | null>(null);
  const salvar = trpc.admin.comunicados.salvar.useMutation({ onSuccess: () => { utils.admin.comunicados.lista.invalidate(); setF(null); toast.success("Comunicado salvo."); }, onError: e => toast.error(e.message) });
  const desativar = trpc.admin.comunicados.desativar.useMutation({ onSuccess: () => utils.admin.comunicados.lista.invalidate() });
  const hoje = todayLocal();
  return (
    <AdminLayout title="Comunicados" subtitle="Avisos exibidos no portal até a cliente marcar ciência" actions={<Button size="sm" className="rounded-full" onClick={() => setF({ titulo: "", mensagem: "", inicio: hoje, fim: hoje, ativo: true })}><Plus className="h-4 w-4" /> Comunicado</Button>}>
      <div className="space-y-4">
        {q.data?.length === 0 && <Empty>Nenhum comunicado.</Empty>}
        {q.data?.map(c => {
          const pct = c.totalClientes ? Math.min(1, c.aceites / c.totalClientes) : 0;
          return (
            <Panel key={c.id} title={c.titulo} eyebrow={`${dateOnly(c.inicioEm)} a ${dateOnly(c.fimEm)} · ${c.ativo ? "ativo" : "encerrado"}`} action={c.ativo && <Button size="sm" variant="ghost" onClick={() => desativar.mutate({ id: c.id })}>Encerrar</Button>}>
              <p className="text-sm text-muted-foreground whitespace-pre-line">{c.mensagem}</p>
              <div className="mt-4 space-y-1">
                <div className="flex justify-between text-xs"><span>Ciências</span><span>{c.aceites} de {c.totalClientes} clientes</span></div>
                <div className="h-2 rounded-full bg-muted overflow-hidden"><div className="h-full bg-ametista" style={{ width: `${pct * 100}%` }} /></div>
              </div>
              {c.lista.filter(l => l.nome).length > 0 && (
                <details className="mt-3 text-xs text-muted-foreground">
                  <summary className="cursor-pointer">Ver quem já marcou ciência</summary>
                  <ul className="mt-2 grid gap-1 sm:grid-cols-2">
                    {c.lista.filter(l => l.nome).map(l => <li key={l.aceitoEm.toString() + l.nome}>{l.nome} · {dateOnly(l.aceitoEm)}</li>)}
                  </ul>
                </details>
              )}
            </Panel>
          );
        })}
      </div>
      {f && (
        <Dialog open onOpenChange={o => !o && setF(null)}>
          <DialogContent>
            <DialogHeader><DialogTitle>Comunicado</DialogTitle></DialogHeader>
            <div className="space-y-3">
              <Field label="Título"><Input value={f.titulo} onChange={e => setF({ ...f, titulo: e.target.value })} /></Field>
              <Field label="Mensagem"><Textarea rows={5} value={f.mensagem} onChange={e => setF({ ...f, mensagem: e.target.value })} /></Field>
              <div className="grid grid-cols-2 gap-2">
                <Field label="Início"><Input type="date" value={f.inicio} onChange={e => setF({ ...f, inicio: e.target.value })} /></Field>
                <Field label="Fim"><Input type="date" value={f.fim} onChange={e => setF({ ...f, fim: e.target.value })} /></Field>
              </div>
              <label className="flex items-center gap-2 text-sm"><Switch checked={f.ativo} onCheckedChange={v => setF({ ...f, ativo: v })} /> Ativo</label>
              <Button className="rounded-full" disabled={f.titulo.length < 2 || f.mensagem.length < 5 || !f.inicio || !f.fim || salvar.isPending} onClick={() => salvar.mutate({ id: f.id, titulo: f.titulo, mensagem: f.mensagem, inicioEm: new Date(`${f.inicio}T00:00:00-03:00`).toISOString(), fimEm: new Date(`${f.fim}T23:59:59-03:00`).toISOString(), ativo: f.ativo })}>
                {salvar.isPending && <Loader2 className="h-4 w-4 animate-spin" />} Salvar
              </Button>
            </div>
          </DialogContent>
        </Dialog>
      )}
    </AdminLayout>
  );
}
