import { cn } from "@/lib/utils";
import type { ReactNode } from "react";

export function Panel({ className, children, title, action, eyebrow }: { className?: string; children: ReactNode; title?: string; action?: ReactNode; eyebrow?: string }) {
  return (
    <section className={cn("rounded-2xl border border-border bg-paper", className)}>
      {(title || action) && (
        <div className="flex items-center justify-between gap-3 border-b border-border/70 px-4 py-3 sm:px-5">
          <div>
            {eyebrow && <p className="text-[11px] uppercase tracking-[0.25em] text-brass font-semibold">{eyebrow}</p>}
            {title && <h2 className="font-display text-lg leading-tight">{title}</h2>}
          </div>
          {action}
        </div>
      )}
      <div className="p-4 sm:p-5">{children}</div>
    </section>
  );
}

export function Kpi({ label, value, hint, tone }: { label: string; value: ReactNode; hint?: ReactNode; tone?: "ametista" | "sage" | "brass" | "danger" }) {
  return (
    <div className="min-w-0 rounded-2xl border border-border bg-paper p-3.5 sm:p-4">
      <p className="text-[11px] uppercase leading-snug tracking-[0.14em] text-muted-foreground font-semibold sm:tracking-[0.2em]">{label}</p>
      <p className={cn("font-display text-xl sm:text-2xl mt-1 tabular-nums break-words", tone === "ametista" && "text-ametista", tone === "sage" && "text-sage", tone === "brass" && "text-brass", tone === "danger" && "text-destructive")}>{value}</p>
      {hint && <p className="text-[11px] text-muted-foreground mt-0.5">{hint}</p>}
    </div>
  );
}

export function Empty({ children }: { children: ReactNode }) {
  return <div className="rounded-xl border border-dashed border-border px-4 py-8 text-center text-sm text-muted-foreground">{children}</div>;
}

export function Field({ label, children, hint, className }: { label: string; children: ReactNode; hint?: string; className?: string }) {
  return (
    <div className={cn("space-y-1.5", className)}>
      <p className="text-xs font-semibold text-muted-foreground">{label}</p>
      {children}
      {hint && <p className="text-[11px] text-muted-foreground">{hint}</p>}
    </div>
  );
}

/** Input de dinheiro em reais que devolve centavos. */
export function MoneyInput({ value, onChange, className }: { value: number; onChange: (cents: number) => void; className?: string }) {
  return (
    <div className={cn("relative", className)}>
      <span className="pointer-events-none absolute left-3 top-1/2 -translate-y-1/2 text-xs text-muted-foreground">R$</span>
      <input
        inputMode="decimal"
        className="h-11 sm:h-9 w-full rounded-md border border-input bg-transparent pl-9 pr-3 text-base tabular-nums sm:text-sm"
        defaultValue={(value / 100).toFixed(2).replace(".", ",")}
        onBlur={e => {
          const n = Number(e.target.value.replace(/\./g, "").replace(",", "."));
          if (Number.isFinite(n)) onChange(Math.round(n * 100));
        }}
      />
    </div>
  );
}

export function Tag({ children, tone = "muted" }: { children: ReactNode; tone?: "muted" | "ametista" | "sage" | "brass" | "danger" }) {
  const map = {
    muted: "bg-muted text-muted-foreground",
    ametista: "bg-blush text-ametista-deep",
    sage: "bg-sage/15 text-sage",
    brass: "bg-brass/15 text-brass",
    danger: "bg-destructive/10 text-destructive",
  };
  return <span className={cn("inline-flex items-center rounded-full px-2 py-0.5 text-[11px] font-semibold whitespace-nowrap", map[tone])}>{children}</span>;
}

export function statusTone(s: string): "muted" | "ametista" | "sage" | "brass" | "danger" {
  if (["concluido", "pago", "confirmada", "ativa", "aprovado"].includes(s)) return "sage";
  if (["confirmado", "notificada", "agendado", "enviado"].includes(s)) return "ametista";
  if (["pendente", "aguardando", "programado", "rascunho"].includes(s)) return "brass";
  if (["cancelado", "cancelada", "faltou", "falhou", "expirada", "oculto"].includes(s)) return "danger";
  return "muted";
}

export function baixarCsv(nome: string, csv: string) {
  const blob = new Blob([csv], { type: "text/csv;charset=utf-8" });
  const url = URL.createObjectURL(blob);
  const a = document.createElement("a");
  a.href = url;
  a.download = nome;
  a.click();
  URL.revokeObjectURL(url);
}
