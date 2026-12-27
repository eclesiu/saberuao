import { pt } from "@/shared/i18n/pt";

// Página provisória. A página inicial completa é a Fase 2.
export default function Home() {
  return (
    <main className="grid min-h-dvh place-items-center bg-ink px-6 text-center text-paper">
      <div>
        <h1 className="text-5xl font-extrabold tracking-tight">{pt.brand}</h1>
        <p className="mt-3 text-lg text-mist">{pt.slogan}</p>
        <p className="mt-8 flex justify-center gap-4">
          <a href="/registar" className="rounded-full bg-paper px-5 py-3 font-semibold text-ink">Criar conta</a>
          <a href="/entrar" className="rounded-full border border-paper px-5 py-3 font-semibold">Entrar</a>
        </p>
      </div>
    </main>
  );
}
