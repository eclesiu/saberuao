import Link from "next/link";

export type Messages = Promise<{ erro?: string; aviso?: string }>;

export const field = "mt-1 w-full rounded-xl border border-black/10 bg-mist px-4 py-3";
export const button = "w-full rounded-full bg-ink px-5 py-3 font-semibold text-paper";

export async function AuthCard({ title, messages, children }: {
  title: string;
  messages: Messages;
  children: React.ReactNode;
}) {
  const { erro, aviso } = await messages;
  return (
    <main className="mx-auto max-w-sm px-4 py-12">
      <Link href="/" className="font-extrabold tracking-widest">SABERU</Link>
      <h1 className="mb-6 mt-6 text-2xl font-extrabold">{title}</h1>
      {erro && <p role="alert" className="mb-4 rounded-xl border border-ink p-3">{erro}</p>}
      {aviso && <p role="status" className="mb-4 rounded-xl bg-mist p-3">{aviso}</p>}
      {children}
    </main>
  );
}
