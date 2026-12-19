import AdminLayout from "@/components/admin/AdminLayout";
import { Field, MoneyInput, Panel, statusTone, Tag } from "@/components/admin/Kit";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Input } from "@/components/ui/input";
import { Switch } from "@/components/ui/switch";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Textarea } from "@/components/ui/textarea";
import { WEEKDAYS_LONG, brDate, brl, todayLocal } from "@/lib/format";
import { trpc } from "@/lib/trpc";
import { Loader2, Plus, Trash2 } from "lucide-react";
import { useEffect, useState } from "react";
import { toast } from "sonner";

/** Espelha server/config/studioConfig.ts (StudioConfig). */
type Cfg = {
  funcionamento: { dias: number[]; abertura: string; fechamento: string; almocoInicio: string | null; almocoFim: string | null; intervaloMin: number; profissional: string };
  agenda: { janelaMeses: number; dataInicial: string | null; bloqueios: Record<string, "bloqueado" | "extra">; otimizacaoAtiva: boolean; preenchimentoMinimo: number; liberacaoProgressiva: boolean; antecedenciaMinimaHoras: number };
  faltas: { periodoDias: number; limite: number; acao: "sinal" | "bloqueio" | "alerta"; sinalPercentual: number; sinalValidadeHoras: number; toleranciaAtrasoMin: number; multaCentavos: number; limiteAtrasos: number; avisoPreventivo: boolean };
  manutencao: { diasLembrete: number; diasFollowup: number };
  fidelidade: { ativo: boolean; modelo: "pontos" | "cashback"; pontosPorReal: number; cashbackPercentual: number; saldoMinimoResgate: number; descontoMaximoPct: number; validadeDias: number; bonusManutencaoPontos: number; bonusIndicacaoPontos: number; permitirEmPromocoes: boolean; lembreteExpiracaoDias: number };
  whatsapp: { provedor: "outbox" | "evolution" | "zapi" | "meta"; grupoNome: string; grupoDestino: string; janelaInicio: string; janelaFim: string; ativos: Record<string, boolean>; posVendaHoras: number; retencaoHoras: number; templates: Record<string, string> };
  divulgacaoVagas: { ativo: boolean; frequencia: "diaria" | "semanal"; hora: string; minimoHorasLivres: number; diasAntecedencia: number };
  aberturaAgenda: { ativo: boolean; publico: "todas" | "recorrentes" | "lista_espera"; confirmarAntes: boolean };
  fechamento: { horario: string; reciboWhatsapp: boolean; relatorioWhatsapp: boolean; emailAdmin: string; ativo: boolean };
  reajuste: { antecedenciaDias: number };
  listaEspera: { ativo: boolean; expiracaoMin: number; limitePorDia: number };
  termo: { versao: string; itens: string[] };
  aniversario: { ativo: boolean; cupom: string };
  reparo: { minutosPorUnha: number; custoPorUnhaCentavos: number };
  vitrine: { visivel: boolean };
};

const AUTOMACAO_LABEL: Record<string, string> = { lembrete24h: "Lembrete 24h", lembrete2h: "Lembrete 2h", aniversario: "Aniversário", manutencao: "Manutenção", posVenda: "Pós-venda", retencao: "Retenção", listaEspera: "Lista de espera", saldoExpirando: "Saldo expirando" };
const TEMPLATE_LABEL: Record<string, string> = { lembrete24h: "Lembrete 24h", lembrete2h: "Lembrete 2h", aniversario: "Aniversário", manutencaoD5: "Manutenção D-5", manutencaoD0: "Manutenção no dia", manutencaoD3: "Manutenção atrasada", posVenda: "Pós-venda", retencao: "Retenção", listaEspera: "Lista de espera", divulgacaoVagas: "Divulgação de vagas", saldoExpirando: "Saldo expirando", aberturaAgenda: "Abertura de agenda", recibo: "Recibo", avisoFaltas: "Aviso de faltas", linkInspiracoes: "Link do álbum", sinal: "Sinal Pix", otp: "Código de acesso" };

export default function Configuracoes() {
  const q = trpc.admin.config.obter.useQuery();
  const utils = trpc.useUtils();
  const salvar = trpc.admin.config.salvar.useMutation({ onSuccess: () => { utils.admin.config.obter.invalidate(); toast.success("Configuração salva."); }, onError: e => toast.error(e.message) });
  const [cfg, setCfg] = useState<Cfg | null>(null);
  useEffect(() => { if (q.data) setCfg(q.data.config as unknown as Cfg); }, [q.data]);

  if (!cfg) return <AdminLayout title="Configurações"><Loader2 className="h-5 w-5 animate-spin text-ametista" /></AdminLayout>;

  const sec = <K extends keyof Cfg>(k: K, patch: Partial<Cfg[K]>) => setCfg({ ...cfg, [k]: { ...cfg[k], ...patch } });
  const save = (k: keyof Cfg) => salvar.mutate({ [k]: cfg[k] } as Record<string, unknown>);

  return (
    <AdminLayout title="Configurações" subtitle="Regras que o sistema aplica automaticamente">
      <Tabs defaultValue="funcionamento" className="flex flex-col lg:flex-row gap-6">
        <TabsList className="lg:flex-col lg:h-auto lg:items-stretch lg:w-56 flex-wrap justify-start">
          <TabsTrigger value="funcionamento" className="lg:justify-start">Funcionamento</TabsTrigger>
          <TabsTrigger value="agenda" className="lg:justify-start">Agenda</TabsTrigger>
          <TabsTrigger value="faltas" className="lg:justify-start">Faltas e sinal</TabsTrigger>
          <TabsTrigger value="fidelidade" className="lg:justify-start">Fidelidade</TabsTrigger>
          <TabsTrigger value="whatsapp" className="lg:justify-start">WhatsApp</TabsTrigger>
          <TabsTrigger value="rotinas" className="lg:justify-start">Rotinas</TabsTrigger>
          <TabsTrigger value="termo" className="lg:justify-start">Termo de ciência</TabsTrigger>
          <TabsTrigger value="outros" className="lg:justify-start">Aniversário, reparo e vitrine</TabsTrigger>
        </TabsList>
        <div className="flex-1 space-y-6">
          <TabsContent value="funcionamento" className="m-0">
            <Panel title="Dias e horários de atendimento">
              <div className="space-y-4">
                <div className="flex flex-wrap gap-3">
                  {WEEKDAYS_LONG.map((d, i) => (
                    <label key={d} className="flex items-center gap-2 text-sm">
                      <Checkbox checked={cfg.funcionamento.dias.includes(i)} onCheckedChange={v => sec("funcionamento", { dias: v ? [...cfg.funcionamento.dias, i].sort() : cfg.funcionamento.dias.filter(x => x !== i) })} />
                      {d}
                    </label>
                  ))}
                </div>
                <div className="grid gap-3 sm:grid-cols-3">
                  <Field label="Abre"><Input type="time" value={cfg.funcionamento.abertura} onChange={e => sec("funcionamento", { abertura: e.target.value })} /></Field>
                  <Field label="Fecha"><Input type="time" value={cfg.funcionamento.fechamento} onChange={e => sec("funcionamento", { fechamento: e.target.value })} /></Field>
                  <Field label="Intervalo entre blocos (min)"><Input inputMode="numeric" value={cfg.funcionamento.intervaloMin} onChange={e => sec("funcionamento", { intervaloMin: Number(e.target.value.replace(/\D/g, "")) || 0 })} /></Field>
                  <Field label="Almoço início"><Input type="time" value={cfg.funcionamento.almocoInicio ?? ""} onChange={e => sec("funcionamento", { almocoInicio: e.target.value || null })} /></Field>
                  <Field label="Almoço fim"><Input type="time" value={cfg.funcionamento.almocoFim ?? ""} onChange={e => sec("funcionamento", { almocoFim: e.target.value || null })} /></Field>
                  <Field label="Profissional"><Input value={cfg.funcionamento.profissional} onChange={e => sec("funcionamento", { profissional: e.target.value })} /></Field>
                </div>
                <SaveButton pending={salvar.isPending} onClick={() => save("funcionamento")} />
              </div>
            </Panel>
          </TabsContent>

          <TabsContent value="agenda" className="m-0 space-y-6">
            <Panel title="Janela de agendamento">
              <div className="grid gap-3 sm:grid-cols-2">
                <Field label="Abrir agenda com até X meses" hint="Calculado a partir da data de hoje"><Input inputMode="numeric" value={cfg.agenda.janelaMeses} onChange={e => sec("agenda", { janelaMeses: Number(e.target.value.replace(/\D/g, "")) || 1 })} /></Field>
                <Field label="Antecedência mínima (horas)"><Input inputMode="numeric" value={cfg.agenda.antecedenciaMinimaHoras} onChange={e => sec("agenda", { antecedenciaMinimaHoras: Number(e.target.value.replace(/\D/g, "")) || 0 })} /></Field>
                <label className="flex items-center gap-2 text-sm"><Switch checked={cfg.agenda.otimizacaoAtiva} onCheckedChange={v => sec("agenda", { otimizacaoAtiva: v })} /> Otimizar horários (reduz buracos)</label>
                <Field label={`Preenchimento mínimo dos blocos (${Math.round(cfg.agenda.preenchimentoMinimo * 100)}%)`}>
                  <input type="range" min={0} max={1} step={0.1} value={cfg.agenda.preenchimentoMinimo} onChange={e => sec("agenda", { preenchimentoMinimo: Number(e.target.value) })} className="w-full accent-[var(--color-ametista)]" />
                </Field>
                <label className="flex items-center gap-2 text-sm"><Switch checked={cfg.agenda.liberacaoProgressiva} onCheckedChange={v => sec("agenda", { liberacaoProgressiva: v })} /> Liberação progressiva (vai abrindo mês a mês)</label>
              </div>
              <SaveButton pending={salvar.isPending} onClick={() => save("agenda")} />
            </Panel>
            <Bloqueios bloqueios={cfg.agenda.bloqueios} onChange={b => sec("agenda", { bloqueios: b })} onSave={() => save("agenda")} pending={salvar.isPending} />
          </TabsContent>

          <TabsContent value="faltas" className="m-0">
            <Panel title="Política de faltas e atrasos">
              <div className="grid gap-3 sm:grid-cols-3">
                <Field label="Janela de análise (dias)"><Num v={cfg.faltas.periodoDias} on={v => sec("faltas", { periodoDias: v })} /></Field>
                <Field label="Faltas sem aviso até…"><Num v={cfg.faltas.limite} on={v => sec("faltas", { limite: v })} /></Field>
                <Field label="…então">
                  <select value={cfg.faltas.acao} onChange={e => sec("faltas", { acao: e.target.value as never })} className="h-11 sm:h-9 w-full rounded-md border border-input bg-transparent px-2 text-sm">
                    <option value="alerta">Só alertar a cliente</option>
                    <option value="sinal">Exigir sinal Pix</option>
                    <option value="bloqueio">Bloquear agendamento online</option>
                  </select>
                </Field>
                <Field label="Sinal (% do serviço)"><Num v={cfg.faltas.sinalPercentual} on={v => sec("faltas", { sinalPercentual: v })} /></Field>
                <Field label="Validade do sinal (horas)"><Num v={cfg.faltas.sinalValidadeHoras} on={v => sec("faltas", { sinalValidadeHoras: v })} /></Field>
                <Field label="Tolerância de atraso (min)"><Num v={cfg.faltas.toleranciaAtrasoMin} on={v => sec("faltas", { toleranciaAtrasoMin: v })} /></Field>
                <Field label="Multa por falta sem aviso"><MoneyInput key={cfg.faltas.multaCentavos} value={cfg.faltas.multaCentavos} onChange={c => sec("faltas", { multaCentavos: c })} /></Field>
                <Field label="Limite de atrasos"><Num v={cfg.faltas.limiteAtrasos} on={v => sec("faltas", { limiteAtrasos: v })} /></Field>
                <label className="flex items-end gap-2 pb-2 text-sm"><Switch checked={cfg.faltas.avisoPreventivo} onCheckedChange={v => sec("faltas", { avisoPreventivo: v })} /> Aviso preventivo antes de punir</label>
              </div>
              <SaveButton pending={salvar.isPending} onClick={() => save("faltas")} />
            </Panel>
          </TabsContent>

          <TabsContent value="fidelidade" className="m-0">
            <Panel title="Programa de fidelidade">
              <div className="grid gap-3 sm:grid-cols-3">
                <label className="flex items-center gap-2 text-sm"><Switch checked={cfg.fidelidade.ativo} onCheckedChange={v => sec("fidelidade", { ativo: v })} /> Ativo</label>
                <Field label="Modelo">
                  <select value={cfg.fidelidade.modelo} onChange={e => sec("fidelidade", { modelo: e.target.value as never })} className="h-11 sm:h-9 w-full rounded-md border border-input bg-transparent px-2 text-sm">
                    <option value="cashback">Cashback (em R$)</option>
                    <option value="pontos">Pontos</option>
                  </select>
                </Field>
                {cfg.fidelidade.modelo === "cashback" ? (
                  <Field label="Cashback (% do valor pago)"><Num v={cfg.fidelidade.cashbackPercentual} on={v => sec("fidelidade", { cashbackPercentual: v })} /></Field>
                ) : (
                  <Field label="Pontos por R$ 1,00"><Num v={cfg.fidelidade.pontosPorReal} on={v => sec("fidelidade", { pontosPorReal: v })} /></Field>
                )}
                <Field label="Resgate mínimo" hint={cfg.fidelidade.modelo === "cashback" ? "Em reais" : "Em pontos"}>
                  {cfg.fidelidade.modelo === "cashback" ? <MoneyInput key={cfg.fidelidade.saldoMinimoResgate} value={cfg.fidelidade.saldoMinimoResgate} onChange={c => sec("fidelidade", { saldoMinimoResgate: c })} /> : <Num v={cfg.fidelidade.saldoMinimoResgate} on={v => sec("fidelidade", { saldoMinimoResgate: v })} />}
                </Field>
                <Field label="Desconto máximo por atendimento (%)"><Num v={cfg.fidelidade.descontoMaximoPct} on={v => sec("fidelidade", { descontoMaximoPct: v })} /></Field>
                <Field label="Validade do saldo (dias)"><Num v={cfg.fidelidade.validadeDias} on={v => sec("fidelidade", { validadeDias: v })} /></Field>
                <Field label="Bônus manutenção (pontos)"><Num v={cfg.fidelidade.bonusManutencaoPontos} on={v => sec("fidelidade", { bonusManutencaoPontos: v })} /></Field>
                <Field label="Bônus indicação (pontos)"><Num v={cfg.fidelidade.bonusIndicacaoPontos} on={v => sec("fidelidade", { bonusIndicacaoPontos: v })} /></Field>
                <Field label="Lembrete antes de expirar (dias)"><Num v={cfg.fidelidade.lembreteExpiracaoDias} on={v => sec("fidelidade", { lembreteExpiracaoDias: v })} /></Field>
                <label className="flex items-end gap-2 pb-2 text-sm"><Switch checked={cfg.fidelidade.permitirEmPromocoes} onCheckedChange={v => sec("fidelidade", { permitirEmPromocoes: v })} /> Pode acumular com promoções</label>
              </div>
              <SaveButton pending={salvar.isPending} onClick={() => save("fidelidade")} />
            </Panel>
          </TabsContent>

          <TabsContent value="whatsapp" className="m-0 space-y-6">
            <Panel title="Conexão">
              <div className="grid gap-3 sm:grid-cols-2">
                <Field label="Provedor" hint="Mude quando tiver o número conectado (Evolution, Z-API ou Meta).">
                  <select value={cfg.whatsapp.provedor} onChange={e => sec("whatsapp", { provedor: e.target.value as never })} className="h-11 sm:h-9 w-full rounded-md border border-input bg-transparent px-2 text-sm">
                    <option value="outbox">Modo teste (só registra)</option>
                    <option value="evolution">Evolution API</option>
                    <option value="zapi">Z-API</option>
                    <option value="meta">Meta (WhatsApp Business)</option>
                  </select>
                </Field>
                <Field label="Nome do grupo de clientes"><Input value={cfg.whatsapp.grupoNome} onChange={e => sec("whatsapp", { grupoNome: e.target.value })} /></Field>
                <Field label="ID/número do grupo" hint="ID do grupo no provedor (ex.: 1203630…@g.us)"><Input value={cfg.whatsapp.grupoDestino} onChange={e => sec("whatsapp", { grupoDestino: e.target.value })} /></Field>
                <div className="grid grid-cols-2 gap-2">
                  <Field label="Enviar de"><Input type="time" value={cfg.whatsapp.janelaInicio} onChange={e => sec("whatsapp", { janelaInicio: e.target.value })} /></Field>
                  <Field label="até"><Input type="time" value={cfg.whatsapp.janelaFim} onChange={e => sec("whatsapp", { janelaFim: e.target.value })} /></Field>
                </div>
              </div>
              <div className="mt-4 flex flex-wrap gap-4">
                {Object.keys(AUTOMACAO_LABEL).map(k => (
                  <label key={k} className="flex items-center gap-2 text-sm"><Checkbox checked={cfg.whatsapp.ativos[k] ?? true} onCheckedChange={v => sec("whatsapp", { ativos: { ...cfg.whatsapp.ativos, [k]: !!v } })} /> {AUTOMACAO_LABEL[k]}</label>
                ))}
              </div>
              <SaveButton pending={salvar.isPending} onClick={() => save("whatsapp")} />
            </Panel>
            <Panel title="Textos das mensagens">
              <div className="space-y-3">
                {Object.entries(cfg.whatsapp.templates).map(([k, t]) => (
                  <Field key={k} label={TEMPLATE_LABEL[k] ?? k}>
                    <Textarea rows={t.split("\n").length > 2 ? 6 : 3} value={t} onChange={e => sec("whatsapp", { templates: { ...cfg.whatsapp.templates, [k]: e.target.value } })} />
                  </Field>
                ))}
              </div>
              <SaveButton pending={salvar.isPending} onClick={() => save("whatsapp")} />
            </Panel>
          </TabsContent>

          <TabsContent value="rotinas" className="m-0 space-y-6">
            <Panel title="Divulgação de vagas no grupo">
              <div className="grid gap-3 sm:grid-cols-2">
                <label className="flex items-center gap-2 text-sm"><Switch checked={cfg.divulgacaoVagas.ativo} onCheckedChange={v => sec("divulgacaoVagas", { ativo: v })} /> Ativo</label>
                <Field label="Frequência">
                  <select value={cfg.divulgacaoVagas.frequencia} onChange={e => sec("divulgacaoVagas", { frequencia: e.target.value as never })} className="h-11 sm:h-9 w-full rounded-md border border-input bg-transparent px-2 text-sm">
                    <option value="diaria">Diária</option><option value="semanal">Semanal</option>
                  </select>
                </Field>
                <Field label="Horário"><Input type="time" value={cfg.divulgacaoVagas.hora} onChange={e => sec("divulgacaoVagas", { hora: e.target.value })} /></Field>
                <Field label="Mínimo de horas livres" hint="Não divulga se tiver menos que isso"><Num v={cfg.divulgacaoVagas.minimoHorasLivres} on={v => sec("divulgacaoVagas", { minimoHorasLivres: v })} /></Field>
                <Field label="Dias à frente para mostrar"><Num v={cfg.divulgacaoVagas.diasAntecedencia} on={v => sec("divulgacaoVagas", { diasAntecedencia: v })} /></Field>
              </div>
              <SaveButton pending={salvar.isPending} onClick={() => save("divulgacaoVagas")} />
            </Panel>
            <Panel title="Abertura de agenda">
              <div className="grid gap-3 sm:grid-cols-2">
                <label className="flex items-center gap-2 text-sm"><Switch checked={cfg.aberturaAgenda.ativo} onCheckedChange={v => sec("aberturaAgenda", { ativo: v })} /> Avisar clientes quando abrir</label>
                <label className="flex items-center gap-2 text-sm"><Switch checked={cfg.aberturaAgenda.confirmarAntes} onCheckedChange={v => sec("aberturaAgenda", { confirmarAntes: v })} /> Pedir confirmação antes de avisar</label>
                <Field label="Público">
                  <select value={cfg.aberturaAgenda.publico} onChange={e => sec("aberturaAgenda", { publico: e.target.value as never })} className="h-11 sm:h-9 w-full rounded-md border border-input bg-transparent px-2 text-sm">
                    <option value="todas">Todas as clientes</option><option value="recorrentes">Só recorrentes</option><option value="lista_espera">Só lista de espera</option>
                  </select>
                </Field>
              </div>
              <SaveButton pending={salvar.isPending} onClick={() => save("aberturaAgenda")} />
            </Panel>
            <Panel title="Fechamento do dia">
              <div className="grid gap-3 sm:grid-cols-2">
                <label className="flex items-center gap-2 text-sm"><Switch checked={cfg.fechamento.ativo} onCheckedChange={v => sec("fechamento", { ativo: v })} /> Rotinas de fechamento ativas</label>
                <Field label="Horário"><Input type="time" value={cfg.fechamento.horario} onChange={e => sec("fechamento", { horario: e.target.value })} /></Field>
                <label className="flex items-center gap-2 text-sm"><Switch checked={cfg.fechamento.reciboWhatsapp} onCheckedChange={v => sec("fechamento", { reciboWhatsapp: v })} /> Enviar recibo às clientes</label>
                <label className="flex items-center gap-2 text-sm"><Switch checked={cfg.fechamento.relatorioWhatsapp} onCheckedChange={v => sec("fechamento", { relatorioWhatsapp: v })} /> Enviar relatório para mim</label>
                <Field label="E-mail para relatório"><Input type="email" value={cfg.fechamento.emailAdmin} onChange={e => sec("fechamento", { emailAdmin: e.target.value })} /></Field>
              </div>
              <SaveButton pending={salvar.isPending} onClick={() => save("fechamento")} />
            </Panel>
            <Panel title="Manutenção, lista de espera e reajuste">
              <div className="grid gap-3 sm:grid-cols-3">
                <Field label="Lembrete manutenção (dias antes)"><Num v={cfg.manutencao.diasLembrete} on={v => setCfg({ ...cfg, manutencao: { ...cfg.manutencao, diasLembrete: v } })} /></Field>
                <Field label="Follow-up atrasada (dias depois)"><Num v={cfg.manutencao.diasFollowup} on={v => setCfg({ ...cfg, manutencao: { ...cfg.manutencao, diasFollowup: v } })} /></Field>
                <Field label="Aviso de reajuste (dias antes)"><Num v={cfg.reajuste.antecedenciaDias} on={v => sec("reajuste", { antecedenciaDias: v })} /></Field>
                <label className="flex items-center gap-2 text-sm"><Switch checked={cfg.listaEspera.ativo} onCheckedChange={v => sec("listaEspera", { ativo: v })} /> Lista de espera ativa</label>
                <Field label="Expiração da vaga (min)"><Num v={cfg.listaEspera.expiracaoMin} on={v => sec("listaEspera", { expiracaoMin: v })} /></Field>
                <Field label="Máx. entradas por dia"><Num v={cfg.listaEspera.limitePorDia} on={v => sec("listaEspera", { limitePorDia: v })} /></Field>
              </div>
              <SaveButton pending={salvar.isPending} onClick={() => salvar.mutate({ manutencao: cfg.manutencao, reajuste: cfg.reajuste, listaEspera: cfg.listaEspera })} />
            </Panel>
          </TabsContent>

          <TabsContent value="termo" className="m-0">
            <Panel title="Termo de ciência">
              <p className="text-xs text-muted-foreground mb-3">A cliente lê e aceita antes de concluir o agendamento. Ao mudar os itens, altere a versão para todas aceitarem de novo.</p>
              <Field label="Versão"><Input value={cfg.termo.versao} onChange={e => sec("termo", { versao: e.target.value })} className="max-w-[160px]" /></Field>
              <ol className="mt-3 space-y-2">
                {cfg.termo.itens.map((it, i) => (
                  <li key={i} className="flex gap-2">
                    <span className="pt-2 text-xs text-muted-foreground w-4">{i + 1}</span>
                    <Textarea rows={2} value={it} onChange={e => sec("termo", { itens: cfg.termo.itens.map((x, j) => (j === i ? e.target.value : x)) })} />
                    <button className="text-destructive self-start pt-2" onClick={() => sec("termo", { itens: cfg.termo.itens.filter((_, j) => j !== i) })}><Trash2 className="h-4 w-4" /></button>
                  </li>
                ))}
              </ol>
              <div className="mt-3 flex gap-2">
                <Button size="sm" variant="outline" onClick={() => sec("termo", { itens: [...cfg.termo.itens, ""] })}><Plus className="h-3.5 w-3.5" /> Item</Button>
                <SaveButton pending={salvar.isPending} onClick={() => save("termo")} />
              </div>
            </Panel>
          </TabsContent>

          <TabsContent value="outros" className="m-0 space-y-6">
            <Panel title="Aniversário">
              <div className="grid gap-3 sm:grid-cols-2">
                <label className="flex items-center gap-2 text-sm"><Switch checked={cfg.aniversario.ativo} onCheckedChange={v => sec("aniversario", { ativo: v })} /> Mensagem de aniversário automática</label>
                <Field label="Cupom"><Input value={cfg.aniversario.cupom} onChange={e => sec("aniversario", { cupom: e.target.value })} /></Field>
              </div>
              <SaveButton pending={salvar.isPending} onClick={() => save("aniversario")} />
            </Panel>
            <Panel title="Reparo emergencial (unha quebrada)">
              <div className="grid gap-3 sm:grid-cols-2">
                <Field label="Minutos por unha"><Num v={cfg.reparo.minutosPorUnha} on={v => setCfg({ ...cfg, reparo: { ...cfg.reparo, minutosPorUnha: v } })} /></Field>
                <Field label="Custo por unha reparada"><MoneyInput key={cfg.reparo.custoPorUnhaCentavos} value={cfg.reparo.custoPorUnhaCentavos} onChange={c => setCfg({ ...cfg, reparo: { ...cfg.reparo, custoPorUnhaCentavos: c } })} /></Field>
              </div>
              <SaveButton pending={salvar.isPending} onClick={() => save("reparo")} />
            </Panel>
            <Panel title="Vitrine de produtos">
              <label className="flex items-center gap-2 text-sm"><Switch checked={cfg.vitrine.visivel} onCheckedChange={v => sec("vitrine", { visivel: v })} /> Mostrar a loja no portal</label>
              <SaveButton pending={salvar.isPending} onClick={() => save("vitrine")} />
            </Panel>
          </TabsContent>
        </div>
      </Tabs>
    </AdminLayout>
  );
}

function Num({ v, on }: { v: number; on: (v: number) => void }) {
  return <Input inputMode="numeric" value={v} onChange={e => on(Number(e.target.value.replace(/[^\d]/g, "")) || 0)} />;
}

function SaveButton({ onClick, pending }: { onClick: () => void; pending: boolean }) {
  return (
    <Button className="rounded-full mt-5" onClick={onClick} disabled={pending}>
      {pending && <Loader2 className="h-4 w-4 animate-spin" />} Salvar
    </Button>
  );
}

function Bloqueios({ bloqueios, onChange, onSave, pending }: { bloqueios: Record<string, "bloqueado" | "extra">; onChange: (b: Record<string, "bloqueado" | "extra">) => void; onSave: () => void; pending: boolean }) {
  const [dia, setDia] = useState(todayLocal());
  const [tipo, setTipo] = useState<"bloqueado" | "extra">("bloqueado");
  const lista = Object.entries(bloqueios).sort(([a], [b]) => a.localeCompare(b));
  return (
    <Panel title="Dias bloqueados ou extras">
      <p className="text-xs text-muted-foreground mb-3">Bloqueio = não abre na agenda (folga, viagem). Extra = abre mesmo fora dos dias normais (plantão).</p>
      <div className="flex flex-wrap items-end gap-2 mb-4">
        <Input type="date" value={dia} onChange={e => setDia(e.target.value)} className="w-auto" />
        <select value={tipo} onChange={e => setTipo(e.target.value as never)} className="h-9 rounded-md border border-input bg-transparent px-2 text-sm">
          <option value="bloqueado">Bloquear</option><option value="extra">Abrir extra</option>
        </select>
        <Button size="sm" variant="outline" onClick={() => dia && onChange({ ...bloqueios, [dia]: tipo })}>Adicionar</Button>
      </div>
      <ul className="space-y-1 text-sm">
        {lista.map(([d, t]) => (
          <li key={d} className="flex items-center justify-between">
            <span>{brDate(d)} · {WEEKDAYS_LONG[new Date(`${d}T12:00:00Z`).getUTCDay()]}</span>
            <span className="flex items-center gap-2"><Tag tone={statusTone(t === "extra" ? "enviado" : "cancelado")}>{t}</Tag><button className="text-destructive" onClick={() => { const { [d]: _, ...rest } = bloqueios; onChange(rest); }}><Trash2 className="h-3.5 w-3.5" /></button></span>
          </li>
        ))}
      </ul>
      <SaveButton pending={pending} onClick={onSave} />
    </Panel>
  );
}

export { brl };
