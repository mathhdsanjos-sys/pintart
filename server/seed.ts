/**
 * Seed do Pintart — dados de exemplo para a primeira execução.
 * Idempotente: roda uma única vez (chave settings "seed_v1").
 * Executar: pnpm tsx server/seed.ts
 */
import "dotenv/config";
import { eq } from "drizzle-orm";
import {
  agendamentos,
  albumInspiracoes,
  categoriasServico,
  clientes,
  comunicados,
  cursos,
  cursoAulas,
  cursoModulos,
  fidelidadeMovimentos,
  financeiroLancamentos,
  estoqueItens,
  servicoFotos,
  servicoVideos,
  servicos,
  settings,
  timelineEventos,
  vitrineCategorias,
  vitrineProdutos,
} from "../drizzle/schema";
import { requireDb } from "./db";
import { addDays, todaySP, weekday } from "./lib/time";
import { getConfig } from "./config/studioConfig";

const IMG = {
  hero: "/manus-storage/public/async-images/FK4OI1jTMQejYc13tVx2AZ/image-1.webp",
  album: [2, 3, 4, 5].map(n => `/manus-storage/public/async-images/FK4OI1jTMQejYc13tVx2AZ/image-${n}.webp`),
  curso: "/manus-storage/public/async-images/AEKGkc1uOPes445Fy1bXHP/image-1.webp",
  gel: "/manus-storage/public/async-images/AEKGkc1uOPes445Fy1bXHP/image-2.webp",
  drill: "/manus-storage/public/async-images/AEKGkc1uOPes445Fy1bXHP/image-3.webp",
};

async function main() {
  const db = await requireDb();
  const feito = await db.select().from(settings).where(eq(settings.key, "seed_v1")).limit(1);
  if (feito[0]) {
    console.log("Seed já aplicado. Nada a fazer.");
    process.exit(0);
  }
  const cfg = await getConfig();

  const [c1] = await db.insert(categoriasServico).values({ nome: "Alongamento", ordem: 1 });
  const [c2] = await db.insert(categoriasServico).values({ nome: "Manutenção", ordem: 2 });
  const [c3] = await db.insert(categoriasServico).values({ nome: "Esmaltação", ordem: 3 });
  const [c4] = await db.insert(categoriasServico).values({ nome: "Cuidados", ordem: 4 });

  const [fibra] = await db.insert(servicos).values({ categoriaId: c1.insertId, nome: "Alongamento em fibra", descricao: "Extensão em fibra de vidro, formato amendoado, com acabamento em esmaltação em gel.", precoCentavos: 18000, duracaoMin: 150, prazoManutencaoDias: 21, prazoMaximoDias: 30, ehManutencao: true, ordem: 1, tagAplicacao: false });
  const [gelM] = await db.insert(servicos).values({ categoriaId: c1.insertId, nome: "Alongamento em molde F1", descricao: "Molde F1 com acabamento natural e decoração discreta.", precoCentavos: 15000, duracaoMin: 120, prazoManutencaoDias: 21, prazoMaximoDias: 28, ehManutencao: true, ordem: 2, tagAplicacao: true });
  const [manut] = await db.insert(servicos).values({ categoriaId: c2.insertId, nome: "Manutenção fibra", descricao: "Manutenção completa do alongamento com rebaixamento e balanceamento.", precoCentavos: 11000, duracaoMin: 105, prazoManutencaoDias: 21, prazoMaximoDias: 30, ehManutencao: true, servicoSubstitutoId: null, ordem: 1 });
  const [esm] = await db.insert(servicos).values({ categoriaId: c3.insertId, nome: "Esmaltação em gel", descricao: "Esmaltação em gel sobre unha natural ou alongamento recente.", precoCentavos: 6500, duracaoMin: 60, ehManutencao: false, isentoReinicio: true, prazoMaximoSecundarioDias: 30, ordem: 1 });
  const [banho] = await db.insert(servicos).values({ categoriaId: c4.insertId, nome: "Banho de gel", descricao: "Camada de gel fortalecedora sobre unha natural.", precoCentavos: 8000, duracaoMin: 75, ehManutencao: false, isentoReinicio: false, ordem: 1 });
  await db.update(servicos).set({ servicoSubstitutoId: fibra.insertId }).where(eq(servicos.id, manut.insertId));

  const [h1] = await db.insert(servicos).values({ categoriaId: c2.insertId, nome: "Remoção + manutenção (atrasada)", descricao: "Para clientes que passaram do prazo de manutenção: remoção, preparo e nova aplicação.", precoCentavos: 13000, duracaoMin: 150, prazoManutencaoDias: 21, prazoMaximoDias: 45, ehManutencao: true, ordem: 2 });
  void h1;

  await db.insert(servicoFotos).values([
    { servicoId: fibra.insertId, urlAntes: IMG.album[0], urlDepois: IMG.album[1], legenda: "Fibra com formato amendoado", capa: true },
    { servicoId: fibra.insertId, urlAntes: IMG.album[1], urlDepois: IMG.album[2], legenda: "Decoração minimalista" },
    { servicoId: gelM.insertId, urlAntes: IMG.album[2], urlDepois: IMG.album[3], legenda: "Molde F1 natural", capa: true },
    { servicoId: esm.insertId, urlAntes: IMG.album[3], urlDepois: IMG.album[0], legenda: "Esmaltação em tom rosé", capa: true },
  ]);
  await db.insert(servicoVideos).values([
    { categoriaId: c1.insertId, titulo: "Como preparar a unha para o alongamento", url: "https://www.youtube.com/results?search_query=preparo+unha+alongamento", descricao: "Vídeo explicativo com os cuidados antes do procedimento." },
    { servicoId: esm.insertId, titulo: "Pós-procedimento: esmaltação em gel", url: "https://www.youtube.com/results?search_query=cuidados+esmaltacao+em+gel", descricao: "Dicas para durar mais tempo." },
  ]);

  const albuns = [
    { titulo: "Amendoado nude acetinado", tecnica: "Fibra", formato: "Amendoado", cor: "Nude rosado", tags: ["natural", "trabalho"] },
    { titulo: "Francesinha clássica", tecnica: "Molde F1", formato: "Quadrada suave", cor: "Rosé", tags: ["clássico", "francesinha"] },
    { titulo: "Ametista com glitter", tecnica: "Fibra", formato: "Almond", cor: "Ametista", tags: ["decorado", "festa"] },
    { titulo: "Minimalista marfim", tecnica: "Molde F1", formato: "Amendoado", cor: "Marfim", tags: ["clean", "minimalista"] },
  ];
  await db.insert(albumInspiracoes).values(
    albuns.map((a, i) => ({ ...a, url: IMG.album[i], fonte: "Portfólio Pintart", pasta: "meu_trabalho" as const, ordem: i })),
  );
  await db.insert(albumInspiracoes).values({ titulo: "Referência: flor delicada", tecnica: "Nail art", formato: "Almond", cor: "Branco", tags: ["flor", "delicado"], url: IMG.album[1], fonte: "Pinterest (referência)", pasta: "internet", ordem: 10 });

  const [vc1] = await db.insert(vitrineCategorias).values({ nome: "Para manter em casa", ordem: 1 });
  const [vc2] = await db.insert(vitrineCategorias).values({ nome: "Ferramentas que eu uso", ordem: 2 });
  await db.insert(vitrineProdutos).values([
    { categoriaId: vc1.insertId, nome: "Esmalte em gel nude", descricao: "Tonalidade versátil que combina com tudo.", comentario: "Uso na maioria das francesinhas.", link: "https://www.amazon.com.br/s?k=esmalte+em+gel+nude", imagemUrl: IMG.gel, precoCentavos: 3990, destaque: true, ordem: 1 },
    { categoriaId: vc1.insertId, nome: "Óleo de cutícula nutritivo", descricao: "Hidratação diária para durar mais.", comentario: "Passo todo dia à noite.", link: "https://www.amazon.com.br/s?k=oleo+de+cuticula", precoCentavos: 2490, ordem: 2 },
    { categoriaId: vc2.insertId, nome: "Lixa elétrica portátil", descricao: "Compacta e silenciosa.", comentario: "Perfeita para iniciantes em gel.", link: "https://www.amazon.com.br/s?k=lixa+elétrica+unha", imagemUrl: IMG.drill, destaque: true, ordem: 1 },
  ]);

  const [curso] = await db.insert(cursos).values({ titulo: "Alongamento em fibra do zero", descricao: "Do preparo à finalização: técnica mão livre e molde F1, com fichas de clientes e cuidados pós-procedimento.", cargaHorariaH: 6, precoCentavos: 29700, percentualCertificado: 100, grupoLink: "", imagemUrl: IMG.curso, instrutora: cfg.marca.profissional, status: "publicado", ordem: 1 });
  const [m1] = await db.insert(cursoModulos).values({ cursoId: curso.insertId, titulo: "Fundamentos", ordem: 1 });
  const [m2] = await db.insert(cursoModulos).values({ cursoId: curso.insertId, titulo: "Técnica", ordem: 2 });
  const [m3] = await db.insert(cursoModulos).values({ cursoId: curso.insertId, titulo: "Finalização e ficha", ordem: 3 });
  await db.insert(cursoAulas).values([
    { moduloId: m1.insertId, titulo: "Materiais essenciais", duracaoMin: 25, descricao: "Lista de materiais, higiene e organização da bancada.", ordem: 1 },
    { moduloId: m1.insertId, titulo: "Anatomia e formato da unha", duracaoMin: 30, descricao: "Como escolher o formato ideal para cada cliente.", ordem: 2 },
    { moduloId: m2.insertId, titulo: "Preparo da unha natural", duracaoMin: 35, descricao: "Cutícula, desidratação e aderência.", ordem: 1 },
    { moduloId: m2.insertId, titulo: "Aplicação em fibra (mão livre)", duracaoMin: 45, descricao: "Curvatura C, ápice e balanceamento.", ordem: 2 },
    { moduloId: m2.insertId, titulo: "Molde F1 passo a passo", duracaoMin: 40, descricao: "Posicionamento do molde e extensão.", ordem: 3 },
    { moduloId: m3.insertId, titulo: "Lixamento e acabamento", duracaoMin: 35, descricao: "Lixamento manual e com lixa elétrica.", ordem: 1 },
    { moduloId: m3.insertId, titulo: "Ficha de procedimento e manutenção", duracaoMin: 20, descricao: "Registro de cada unha, cores e próxima manutenção.", ordem: 2 },
  ]);

  await db.insert(comunicados).values({ titulo: "Recesso de fim de ano", mensagem: "Entre 24/12 e 02/01 estaremos em recesso. Agendamentos já confirmados para este período serão remarcados com prioridade. Obrigada pela compreensão!", inicioEm: new Date("2026-12-01T00:00:00-03:00"), fimEm: new Date("2027-01-05T00:00:00-03:00"), ativo: true, versao: "recesso-2026" });

  await db.insert(estoqueItens).values([
    { nome: "Fibra de vidro", categoria: "Materiais", quantidade: 3, unidade: "un", estoqueMinimo: 2, ultimoCustoCentavos: 8500 },
    { nome: "Gel construtor clear", categoria: "Gel", quantidade: 1, unidade: "un", estoqueMinimo: 2, ultimoCustoCentavos: 12000 },
    { nome: "Esmalte em gel nude", categoria: "Esmalte", quantidade: 6, unidade: "un", estoqueMinimo: 2, ultimoCustoCentavos: 3990 },
    { nome: "Pontas de lixa (grão 240)", categoria: "Descartáveis", quantidade: 40, unidade: "un", estoqueMinimo: 20, ultimoCustoCentavos: 60 },
  ]);

  // Clientes de exemplo
  const hoje = todaySP();
  const exemplos = [
    { nome: "Ana Clara Souza", whatsapp: "+5547999110001", nascimento: `${hoje.slice(0, 4)}-${hoje.slice(5, 7)}-12`, ultimaManutencaoEm: addDays(hoje, -20), proximaManutencaoEm: addDays(hoje, 1), totalAtendimentos: 8, observacoesInternas: "Cliente de exemplo (dados fictícios)." },
    { nome: "Beatriz Lima", whatsapp: "+5547999110002", nascimento: "1994-03-05", ultimaManutencaoEm: addDays(hoje, -32), proximaManutencaoEm: addDays(hoje, -11), totalAtendimentos: 4, observacoesInternas: "Cliente de exemplo (dados fictícios)." },
    { nome: "Camila Rocha", whatsapp: "+5547999110003", ultimaManutencaoEm: null, proximaManutencaoEm: null, totalAtendimentos: 0, observacoesInternas: "Cliente de exemplo (dados fictícios)." },
  ];
  const ids: number[] = [];
  for (const e of exemplos) {
    const [r] = await db.insert(clientes).values({ ...e, termoAceitoEm: new Date(), termoVersao: cfg.termo.versao });
    ids.push(Number(r.insertId));
    await db.insert(timelineEventos).values({ clienteId: Number(r.insertId), tipo: "cadastro", titulo: "Cadastro no portal" });
  }

  // Histórico concluído (gera financeiro e fidelidade)
  const passados = [
    { c: 0, s: fibra.insertId, d: addDays(hoje, -20), h: "09:00", dur: 150, p: 18000 },
    { c: 1, s: gelM.insertId, d: addDays(hoje, -32), h: "14:00", dur: 120, p: 15000 },
    { c: 1, s: esm.insertId, d: addDays(hoje, -6), h: "10:00", dur: 60, p: 6500 },
  ];
  for (const x of passados) {
    const credito = Math.floor((x.p * cfg.fidelidade.cashbackPercentual) / 100);
    const [r] = await db.insert(agendamentos).values({ clienteId: ids[x.c], servicoId: x.s, data: x.d, horaInicio: x.h, duracaoMin: x.dur, precoBaseCentavos: x.p, valorFinalCentavos: x.p, status: "concluido", origem: "online", formaPagamento: "pix", concluidoEm: new Date(`${x.d}T12:00:00-03:00`), token: `seed${ids[x.c]}${x.d.replace(/-/g, "")}`.slice(0, 40), profissional: cfg.funcionamento.profissional });
    await db.insert(financeiroLancamentos).values({ tipo: "entrada", origem: "servico", descricao: `Atendimento — ${exemplos[x.c].nome}`, categoria: "Serviço", clienteId: ids[x.c], agendamentoId: Number(r.insertId), valorBrutoCentavos: x.p, valorLiquidoCentavos: x.p, formaPagamento: "pix", status: "pago", data: x.d });
    await db.insert(fidelidadeMovimentos).values({ clienteId: ids[x.c], agendamentoId: Number(r.insertId), tipo: "credito", valor: credito, motivo: "Crédito do atendimento (exemplo)", expiraEm: addDays(hoje, cfg.fidelidade.validadeDias) });
    await db.insert(timelineEventos).values({ clienteId: ids[x.c], agendamentoId: Number(r.insertId), tipo: "atendimento", titulo: "Alongamento", descricao: `Atendimento concluído (exemplo)`, ocorridoEm: new Date(`${x.d}T12:00:00-03:00`) });
  }
  await db.insert(financeiroLancamentos).values({ tipo: "saida", origem: "despesa_fixa", descricao: "Aluguel da bancada (exemplo)", categoria: "Fixas", valorBrutoCentavos: 60000, valorLiquidoCentavos: 60000, formaPagamento: "pix", status: "pago", data: addDays(hoje, -5), recorrente: true });

  // Próximos agendamentos em dias de atendimento
  const dias = cfg.funcionamento.dias;
  const proximoDia = (from: number) => {
    let d = addDays(hoje, from);
    for (let i = 0; i < 14 && !dias.includes(weekday(d)); i++) d = addDays(d, 1);
    return d;
  };
  const futuros = [
    { c: 0, s: manut.insertId, d: proximoDia(0), h: "09:00", dur: 105, p: 11000 },
    { c: 1, s: fibra.insertId, d: proximoDia(1), h: "14:00", dur: 150, p: 18000 },
    { c: 2, s: esm.insertId, d: proximoDia(1), h: "17:00", dur: 60, p: 6500 },
  ];
  for (const x of futuros) {
    await db.insert(agendamentos).values({ clienteId: ids[x.c], servicoId: x.s, data: x.d, horaInicio: x.h, duracaoMin: x.dur, precoBaseCentavos: x.p, valorFinalCentavos: x.p, status: "pendente", origem: "online", token: `seedf${ids[x.c]}${x.d.replace(/-/g, "")}`.slice(0, 40), profissional: cfg.funcionamento.profissional, aceiteReajusteId: null });
    await db.insert(timelineEventos).values({ clienteId: ids[x.c], tipo: "atendimento", titulo: "Novo agendamento (exemplo)", descricao: `${x.d} às ${x.h}`, interno: true });
  }

  await db.insert(settings).values({ key: "seed_v1", value: { em: new Date().toISOString() } });
  console.log("Seed concluído: catálogo, álbum, vitrine, curso, comunicado, estoque e clientes de exemplo.");
  process.exit(0);
}

main().catch(e => {
  console.error(e);
  process.exit(1);
});
