import PortalLayout from "@/components/portal/PortalLayout";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Textarea } from "@/components/ui/textarea";
import { trpc } from "@/lib/trpc";
import { brl, dateOnly } from "@/lib/format";
import { cn } from "@/lib/utils";
import { Award, Clock, Download, Lock, MessageCircle, PlayCircle } from "lucide-react";
import { useMemo, useState } from "react";
import { toast } from "sonner";
import { Link, useParams } from "wouter";

export function Cursos() {
  const cursos = trpc.cliente.cursos.useQuery(undefined, { retry: false });
  const eu = trpc.portal.eu.useQuery();
  return (
    <PortalLayout>
      <div className="mx-auto max-w-5xl px-5 pt-8 space-y-8">
        <div className="space-y-2">
          <p className="text-[11px] uppercase tracking-[0.28em] text-brass font-semibold">Área de membros</p>
          <h1 className="font-display text-4xl">Cursos</h1>
        </div>
        {!eu.data && <p className="text-sm text-muted-foreground">Entre na sua <Link href="/conta" className="text-ametista font-semibold">Conta</Link> para acessar os cursos liberados para você.</p>}
        <div className="grid gap-5 md:grid-cols-2">
          {cursos.data?.map(c => (
            <article key={c.id} className="rounded-3xl border border-border bg-paper overflow-hidden">
              {c.imagemUrl && <img src={c.imagemUrl} alt={c.titulo} className="aspect-[16/9] w-full object-cover" />}
              <div className="p-5 space-y-2">
                <div className="flex items-center gap-3 text-[11px] text-muted-foreground">
                  <span className="flex items-center gap-1"><Clock className="h-3 w-3" />{c.cargaHorariaH}h</span>
                  {c.instrutora && <span>com {c.instrutora}</span>}
                  <span className={cn("rounded-full px-2 py-0.5 font-semibold", c.matricula?.status === "ativa" ? "bg-sage/15 text-sage" : "bg-muted")}>
                    {c.matricula?.status === "ativa" ? "Liberado" : "Matrícula pela profissional"}
                  </span>
                </div>
                <h2 className="font-display text-2xl">{c.titulo}</h2>
                <p className="text-sm text-muted-foreground line-clamp-3">{c.descricao}</p>
                <div className="flex items-center justify-between pt-2">
                  <span className="font-semibold">{c.precoCentavos ? brl(c.precoCentavos) : "Incluso"}</span>
                  {eu.data && <Button asChild size="sm" className="rounded-full"><Link href={`/curso/${c.id}`}>{c.matricula?.status === "ativa" ? "Continuar" : "Ver conteúdo"}</Link></Button>}
                </div>
              </div>
            </article>
          ))}
        </div>
      </div>
    </PortalLayout>
  );
}

export function CursoDetalhe() {
  const params = useParams<{ id: string }>();
  const id = Number(params.id);
  const q = trpc.cliente.curso.useQuery({ id }, { retry: false, enabled: Number.isInteger(id) });
  const concluir = trpc.cliente.concluirAula.useMutation({ onSuccess: () => q.refetch() });
  const comentar = trpc.cliente.comentar.useMutation({ onSuccess: () => { setTexto(""); q.refetch(); toast.success("Comentário enviado."); } });
  const [atual, setAtual] = useState<number | null>(null);
  const [texto, setTexto] = useState("");
  const aulas = useMemo(() => q.data?.modulos.flatMap(m => m.aulas) ?? [], [q.data]);
  const aula = aulas.find(a => a.id === atual) ?? aulas.find(a => !a.concluida) ?? aulas[0];

  if (q.isLoading) return <PortalLayout><div className="p-10 text-sm text-muted-foreground">Carregando…</div></PortalLayout>;
  if (!q.data) return <PortalLayout><div className="p-10 text-sm text-muted-foreground">Curso não encontrado ou você precisa entrar na Conta. <Link href="/conta" className="text-ametista">Entrar</Link></div></PortalLayout>;
  const { curso, progresso, ativa, matricula } = q.data;

  return (
    <PortalLayout>
      <div className="mx-auto max-w-5xl px-5 pt-6 sm:pt-8 grid gap-8 lg:grid-cols-[1fr_300px]">
        <div className="space-y-5 min-w-0">
          <Link href="/curso" className="-ml-2 inline-flex h-11 items-center px-2 text-sm text-muted-foreground">← Cursos</Link>
          <h1 className="font-display text-3xl">{curso.titulo}</h1>
          <div className="h-1.5 rounded-full bg-muted overflow-hidden">
            <div className="h-full bg-ametista transition-all" style={{ width: `${progresso.pct}%` }} />
          </div>
          <p className="text-xs text-muted-foreground">{progresso.feitas} de {progresso.total} aulas · certificado ao concluir {progresso.percentualCertificado}%</p>

          {aula && (
            <div className="space-y-4">
              <div className="aspect-video rounded-2xl bg-espresso grid place-items-center text-ivory">
                {ativa && aula.videoUrl ? (
                  <a href={aula.videoUrl} target="_blank" rel="noreferrer" className="flex flex-col items-center gap-2 text-sm">
                    <PlayCircle className="h-12 w-12" /> Assistir à aula
                  </a>
                ) : (
                  <span className="flex items-center gap-2 text-sm text-ivory/70"><Lock className="h-4 w-4" /> Liberado após matrícula ativa</span>
                )}
              </div>
              <div className="flex flex-wrap items-start justify-between gap-3">
                <div>
                  <h2 className="font-display text-2xl">{aula.titulo}</h2>
                  <p className="text-sm text-muted-foreground mt-1">{aula.descricao}</p>
                </div>
                {ativa && (
                  <label className="flex min-h-11 items-center gap-2 text-sm">
                    <Checkbox checked={aula.concluida} disabled={concluir.isPending} onCheckedChange={v => concluir.mutate({ cursoId: curso.id, aulaId: aula.id, concluida: !!v })} />
                    Aula concluída
                  </label>
                )}
              </div>
              {ativa && aula.materialKey && <MaterialCurso chave={aula.materialKey} nome={aula.materialNome} />}
              {ativa && (
                <div className="rounded-2xl border border-border bg-paper p-4 space-y-3">
                  <p className="text-sm font-semibold flex items-center gap-2"><MessageCircle className="h-4 w-4 text-ametista" /> Comentários da aula</p>
                  {aula.comentarios.map(c => (
                    <div key={c.id} className="text-sm border-l-2 border-blush pl-3">
                      <p>{c.texto}</p>
                      {c.respostaAdmin && <p className="mt-1 text-xs text-ametista-deep"><strong>Resposta da instrutora:</strong> {c.respostaAdmin}</p>}
                    </div>
                  ))}
                  <Textarea rows={2} value={texto} onChange={e => setTexto(e.target.value)} placeholder="Dúvida ou comentário…" />
                  <Button size="sm" disabled={texto.trim().length < 2 || comentar.isPending} onClick={() => comentar.mutate({ aulaId: aula.id, texto })}>Enviar</Button>
                </div>
              )}
            </div>
          )}
          {matricula?.certificadoCodigo && <Certificado titulo={curso.titulo} instrutora={curso.instrutora} nome={null} data={matricula.concluidoEm} codigo={matricula.certificadoCodigo} carga={curso.cargaHorariaH} />}
        </div>
        <aside className="space-y-4">
          {ativa && curso.grupoLink && (
            <a href={curso.grupoLink} target="_blank" rel="noreferrer" className="flex min-h-12 items-center rounded-2xl bg-ametista p-4 text-sm font-semibold text-white">Entrar no grupo de alunas →</a>
          )}
          {q.data.modulos.map((m, mi) => (
            <div key={m.id} className="rounded-2xl border border-border bg-paper p-4">
              <p className="text-[11px] uppercase tracking-[0.2em] text-brass font-semibold">Módulo {mi + 1}</p>
              <p className="font-semibold">{m.titulo}</p>
              <ul className="mt-2 space-y-1">
                {m.aulas.map(a => (
                  <li key={a.id}>
                    <button onClick={() => setAtual(a.id)} className={cn("w-full min-h-11 text-left text-sm rounded-lg px-2 py-2.5 flex gap-2 items-start", aula?.id === a.id ? "bg-blush/60" : "hover:bg-muted")}>
                      <span className={cn("mt-1 h-2 w-2 rounded-full shrink-0", a.concluida ? "bg-sage" : "bg-border")} />
                      {a.titulo}
                    </button>
                  </li>
                ))}
              </ul>
            </div>
          ))}
        </aside>
      </div>
    </PortalLayout>
  );
}

function MaterialCurso({ chave, nome }: { chave: string; nome: string | null }) {
  const utils = trpc.useUtils();
  const [url, setUrl] = useState<string | null>(null);
  const m = trpc.admin.arquivos.url.useMutation({ onSuccess: r => setUrl(r.url) });
  return url ? (
    <a href={url} target="_blank" rel="noreferrer" className="inline-flex items-center gap-2 text-sm text-ametista font-semibold"><Download className="h-4 w-4" /> {nome ?? "Material"}</a>
  ) : (
    <button className="inline-flex min-h-11 items-center gap-2 text-sm text-ametista font-semibold" onClick={() => m.mutate({ chave })}>
      <Download className="h-4 w-4" /> {nome ?? "Baixar material"}
    </button>
  );
}

export function Certificado({ titulo, instrutora, nome, data, codigo, carga }: { titulo: string; instrutora: string | null; nome: string | null; data: Date | string | null; codigo: string; carga: number }) {
  const cliente = trpc.cliente.me.useQuery(undefined, { retry: false, enabled: !nome });
  const pessoa = nome ?? cliente.data?.nome ?? "";
  async function baixar() {
    const { jsPDF } = await import("jspdf");
    const doc = new jsPDF({ orientation: "landscape", unit: "mm", format: "a4" });
    doc.setFillColor(246, 241, 232);
    doc.rect(0, 0, 297, 210, "F");
    doc.setDrawColor(176, 141, 87);
    doc.setLineWidth(0.6);
    doc.rect(10, 10, 277, 190);
    doc.setFont("times", "normal");
    doc.setFontSize(16);
    doc.setTextColor(176, 141, 87);
    doc.text("PINTART", 148.5, 38, { align: "center" });
    doc.setFontSize(30);
    doc.setTextColor(42, 29, 24);
    doc.text("Certificado de Conclusão", 148.5, 58, { align: "center" });
    doc.setFontSize(14);
    doc.text("Certificamos que", 148.5, 82, { align: "center" });
    doc.setFontSize(26);
    doc.setTextColor(126, 63, 85);
    doc.text(pessoa, 148.5, 98, { align: "center" });
    doc.setFontSize(14);
    doc.setTextColor(42, 29, 24);
    doc.text(`concluiu o curso "${titulo}"${carga ? `, com carga horária de ${carga} horas` : ""}.`, 148.5, 116, { align: "center", maxWidth: 220 });
    doc.setFontSize(11);
    doc.text(`${instrutora ?? ""}`, 80, 165, { align: "center" });
    doc.line(50, 168, 110, 168);
    doc.text("Instrutora", 80, 174, { align: "center" });
    doc.text(dateOnly(data ?? new Date()), 215, 165, { align: "center" });
    doc.line(185, 168, 245, 168);
    doc.text(`Código de validação: ${codigo}`, 215, 174, { align: "center" });
    doc.save(`certificado-pintart-${codigo}.pdf`);
  }
  return (
    <div className="rounded-3xl border-2 border-brass/50 bg-paper p-6 text-center space-y-2">
      <Award className="mx-auto h-8 w-8 text-brass" />
      <p className="font-display text-2xl">Certificado disponível</p>
      <p className="text-xs text-muted-foreground">Código {codigo}</p>
      <Button className="rounded-full" onClick={baixar}><Download className="h-4 w-4" /> Baixar PDF</Button>
    </div>
  );
}
