import AdminLayout from "@/components/admin/AdminLayout";
import { Field, Panel } from "@/components/admin/Kit";
import { Wordmark } from "@/components/Brand";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";
import { trpc } from "@/lib/trpc";
import { Loader2 } from "lucide-react";
import { useEffect, useState } from "react";
import { toast } from "sonner";

type Marca = { nome: string; slogan: string; profissional: string; whatsapp: string; instagram: string; endereco: string; chavePix: string; portalUrl: string; versao: string };

export default function PerfilEmpresa() {
  const q = trpc.admin.config.obter.useQuery();
  const utils = trpc.useUtils();
  const salvar = trpc.admin.config.salvar.useMutation({
    onSuccess: () => { utils.admin.config.obter.invalidate(); utils.portal.config.invalidate(); toast.success("Perfil salvo."); },
    onError: e => toast.error(e.message),
  });
  const [m, setM] = useState<Marca | null>(null);
  useEffect(() => { if (q.data?.config.marca) setM(q.data.config.marca as Marca); }, [q.data]);
  if (!m) return <AdminLayout title="Perfil da empresa"><Loader2 className="h-5 w-5 animate-spin text-ametista" /></AdminLayout>;
  const set = (p: Partial<Marca>) => setM({ ...m, ...p });

  return (
    <AdminLayout title="Perfil da empresa" subtitle="Aparece no portal, nas mensagens e nos recibos">
      <div className="grid gap-6 lg:grid-cols-[1fr_320px]">
        <Panel title="Dados do studio">
          <div className="grid gap-3 sm:grid-cols-2">
            <Field label="Nome do studio" className="sm:col-span-2"><Input value={m.nome} onChange={e => set({ nome: e.target.value })} /></Field>
            <Field label="Slogan" className="sm:col-span-2"><Input value={m.slogan} onChange={e => set({ slogan: e.target.value })} /></Field>
            <Field label="Profissional"><Input value={m.profissional} onChange={e => set({ profissional: e.target.value })} /></Field>
            <Field label="WhatsApp" hint="Com DDI, ex.: +5547999999999"><Input value={m.whatsapp} onChange={e => set({ whatsapp: e.target.value })} /></Field>
            <Field label="Instagram"><Input value={m.instagram} onChange={e => set({ instagram: e.target.value })} /></Field>
            <Field label="Endereço" className="sm:col-span-2"><Textarea rows={2} value={m.endereco} onChange={e => set({ endereco: e.target.value })} /></Field>
            <Field label="Chave Pix" className="sm:col-span-2" hint="Usada nas mensagens de sinal"><Input value={m.chavePix} onChange={e => set({ chavePix: e.target.value })} /></Field>
            <Field label="Endereço do portal" className="sm:col-span-2" hint="Ex.: https://pintart.exemplo.com — entra nos links enviados por WhatsApp"><Input value={m.portalUrl} onChange={e => set({ portalUrl: e.target.value })} /></Field>
            <Field label="Versão"><Input value={m.versao} onChange={e => set({ versao: e.target.value })} /></Field>
          </div>
          <Button className="rounded-full mt-5" disabled={salvar.isPending || m.nome.length < 2} onClick={() => salvar.mutate({ marca: m })}>
            {salvar.isPending && <Loader2 className="h-4 w-4 animate-spin" />} Salvar perfil
          </Button>
        </Panel>
        <Panel title="Prévia">
          <div className="rounded-2xl border border-border bg-background p-6 text-center">
            <Wordmark />
            <p className="font-display text-xl mt-4">{m.nome}</p>
            <p className="text-xs text-muted-foreground italic mt-1">{m.slogan}</p>
            <p className="text-xs mt-4">{m.profissional} · {m.instagram}</p>
            <p className="text-[11px] text-muted-foreground mt-2">{m.endereco}</p>
          </div>
        </Panel>
      </div>
    </AdminLayout>
  );
}
