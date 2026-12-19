import AdminLayout from "@/components/admin/AdminLayout";
import { Empty, Kpi, Panel, statusTone, Tag } from "@/components/admin/Kit";
import { Button } from "@/components/ui/button";
import { trpc } from "@/lib/trpc";
import { brl, brDate, relativeDay, todayLocal } from "@/lib/format";
import { AlertTriangle, ArrowRight, CalendarPlus } from "lucide-react";
import { Link } from "wouter";

export default function VisaoGeral() {
  const q = trpc.admin.overview.painel.useQuery(undefined, { refetchInterval: 60_000 });
  const d = q.data;
  const hoje = todayLocal();
  return (
    <AdminLayout
      title="Visão geral"
      subtitle={new Date().toLocaleDateString("pt-BR", { weekday: "long", day: "numeric", month: "long", timeZone: "America/Sao_Paulo" })}
      actions={<Button asChild size="sm" className="rounded-full"><Link href="/admin/agenda?novo=1"><CalendarPlus className="h-4 w-4" /> <span className="hidden sm:inline">Novo agendamento</span></Link></Button>}
    >
      {!d ? (
        <p className="text-sm text-muted-foreground">Carregando…</p>
      ) : (
        <div className="space-y-6">
          <div className="grid gap-3 grid-cols-2 lg:grid-cols-4">
            <Kpi label="Hoje" value={d.kpis.hojeAgendamentos} hint={`${brl(d.kpis.hojePrevisto)} previstos`} tone="ametista" />
            <Kpi label="Faturamento do mês" value={brl(d.kpis.mesFaturamento)} hint={`${d.kpis.mesConcluidos} atendimentos`} />
            <Kpi label="Ocupação da semana" value={`${Math.round(d.kpis.ocupacaoSemana * 100)}%`} hint="Dos blocos disponíveis" tone={d.kpis.ocupacaoSemana >= 0.6 ? "sage" : "brass"} />
            <Kpi label="Novas clientes no mês" value={d.kpis.novosClientes} hint={`${d.kpis.faltasMes} faltas no mês`} />
          </div>

          {d.alertas.length > 0 && (
            <div className="grid gap-3 md:grid-cols-2 xl:grid-cols-4">
              {d.alertas.map(a => (
                <Link key={a.tipo + a.titulo} href={a.rota} className="rounded-2xl border border-brass/40 bg-brass/10 p-4 hover:bg-brass/15 transition-colors">
                  <p className="flex items-center gap-2 text-sm font-semibold"><AlertTriangle className="h-4 w-4 text-brass" /> {a.titulo}</p>
                  <p className="text-xs text-muted-foreground mt-1">{a.texto}</p>
                </Link>
              ))}
            </div>
          )}

          <div className="grid gap-6 lg:grid-cols-[1.3fr_1fr]">
            <Panel title="Agenda de hoje" action={<Link href="/admin/agenda" className="text-xs font-semibold text-ametista">Ver agenda →</Link>}>
              {d.hoje.length === 0 ? (
                <Empty>Nenhum atendimento hoje. Que tal divulgar as vagas? <Link href="/admin/automacoes" className="text-ametista font-semibold">Divulgar horários livres</Link></Empty>
              ) : (
                <ul className="divide-y divide-border/60">
                  {d.hoje.map(a => (
                    <li key={a.id} className="py-3 flex items-center gap-4">
                      <span className="font-display text-xl tabular-nums w-14">{a.horaInicio}</span>
                      <div className="min-w-0 flex-1">
                        <p className="font-semibold truncate"><Link href={`/admin/clientes/${a.clienteId}`} className="hover:text-ametista">{a.clienteNome}</Link></p>
                        <p className="text-xs text-muted-foreground truncate">{a.servicoNome} · {a.duracaoMin} min</p>
                      </div>
                      <div className="text-right">
                        <p className="text-sm tabular-nums">{brl(a.valorFinalCentavos)}</p>
                        <Tag tone={statusTone(a.status)}>{a.status}</Tag>
                      </div>
                    </li>
                  ))}
                </ul>
              )}
            </Panel>

            <Panel title="Próximos 7 dias">
              <ul className="space-y-2">
                {Array.from({ length: 7 }, (_, i) => {
                  const d2 = new Date(`${hoje}T12:00:00Z`);
                  d2.setUTCDate(d2.getUTCDate() + i);
                  const dia = d2.toISOString().slice(0, 10);
                  const lista = d.semana.filter(a => a.data === dia);
                  return (
                    <li key={dia}>
                      <Link href={`/admin/agenda?data=${dia}`} className="flex items-center justify-between rounded-xl px-3 py-2 hover:bg-muted">
                        <span className="text-sm font-medium">{relativeDay(dia, hoje)}</span>
                        <span className="flex items-center gap-3 text-xs text-muted-foreground">
                          {lista.length} atend. · {brl(lista.reduce((s, a) => s + a.valorFinalCentavos, 0))}
                          <ArrowRight className="h-3 w-3" />
                        </span>
                      </Link>
                    </li>
                  );
                })}
              </ul>
            </Panel>
          </div>

          <div className="grid gap-6 lg:grid-cols-3">
            <Panel title="Pedidos de reparo" action={<Link href="/admin/agenda" className="text-xs text-ametista font-semibold">Abrir</Link>}>
              {d.reparosPend.length === 0 ? <Empty>Nenhum pedido pendente.</Empty> : (
                <ul className="space-y-2 text-sm">
                  {d.reparosPend.map(r => (
                    <li key={r.id} className="flex justify-between gap-2"><span>{r.quantidadeUnhas} unha(s)</span><span className="text-muted-foreground">{brDate(r.criadoEm.toISOString().slice(0, 10))}</span></li>
                  ))}
                </ul>
              )}
            </Panel>
            <Panel title="Estoque baixo">
              {d.estoqueBaixo.length === 0 ? <Empty>Tudo em ordem.</Empty> : (
                <ul className="space-y-2 text-sm">
                  {d.estoqueBaixo.map(e => (
                    <li key={e.id} className="flex justify-between gap-2"><span>{e.nome}</span><Tag tone="danger">{e.quantidade} {e.unidade}</Tag></li>
                  ))}
                </ul>
              )}
            </Panel>
            <Panel title="Manutenções em atraso">
              {d.manutencoesAtrasadas.length === 0 ? <Empty>Ninguém atrasada.</Empty> : (
                <ul className="space-y-2 text-sm">
                  {d.manutencoesAtrasadas.slice(0, 8).map(c => (
                    <li key={c.id} className="flex justify-between gap-2"><Link href={`/admin/clientes/${c.id}`} className="hover:text-ametista">{c.nome}</Link><span className="text-muted-foreground">{c.proximaManutencaoEm && brDate(c.proximaManutencaoEm)}</span></li>
                  ))}
                </ul>
              )}
            </Panel>
          </div>
        </div>
      )}
    </AdminLayout>
  );
}
