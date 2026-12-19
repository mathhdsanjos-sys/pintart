/** Envia um arquivo para /api/upload e devolve id/chave/url. */
export async function uploadFile(file: File, categoria: string, token?: string): Promise<{ id: number; chave: string; url: string | null }> {
  if (file.size > 8 * 1024 * 1024) throw new Error("Arquivo maior que 8 MB.");
  const base64: string = await new Promise((resolve, reject) => {
    const r = new FileReader();
    r.onload = () => resolve(String(r.result));
    r.onerror = () => reject(new Error("Falha ao ler o arquivo."));
    r.readAsDataURL(file);
  });
  const res = await fetch("/api/upload", {
    method: "POST",
    credentials: "include",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ base64, nome: file.name, mime: file.type || "application/octet-stream", categoria, token }),
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(data.error || "Falha no upload.");
  return data;
}
