import { cn } from "@/lib/utils";

/** Logotipo PINTART com o "I" como gota invertida. */
export function Wordmark({ className, tone = "dark" }: { className?: string; tone?: "dark" | "light" }) {
  return (
    <span className={cn("font-display inline-flex items-center select-none tracking-[0.18em] font-medium", tone === "light" ? "text-[#fbf6ef]" : "text-espresso", className)} aria-label="Pintart">
      P<span className={cn("wordmark-i", tone === "light" && "bg-[var(--nude)]")} aria-hidden />NTART
    </span>
  );
}

/** Selo redondo (favicon/app). */
export function Monogram({ className }: { className?: string }) {
  return (
    <span className={cn("inline-grid place-items-center rounded-full border border-brass/60 bg-ametista text-[#fbf6ef]", className)} aria-hidden>
      <svg viewBox="0 0 24 24" className="h-[55%] w-[55%]" fill="none">
        <path d="M12 3c4 5.2 6 8.4 6 11.2A6 6 0 0 1 6 14.2C6 11.4 8 8.2 12 3Z" fill="#fbf6ef" />
        <circle cx="12" cy="14.4" r="2.1" fill="var(--nude)" />
      </svg>
    </span>
  );
}

export function SectionTitle({ eyebrow, title, children, className }: { eyebrow?: string; title: string; children?: React.ReactNode; className?: string }) {
  return (
    <div className={cn("space-y-1", className)}>
      {eyebrow && <p className="text-[11px] uppercase tracking-[0.28em] text-brass font-semibold">{eyebrow}</p>}
      <h2 className="font-display text-2xl md:text-3xl font-normal leading-tight">{title}</h2>
      {children && <div className="text-sm text-muted-foreground max-w-prose">{children}</div>}
    </div>
  );
}
