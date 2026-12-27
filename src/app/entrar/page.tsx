import Link from "next/link";
import { signIn } from "@/modules/authentication/actions";
import { AuthCard, button, field, type Messages } from "@/modules/authentication/AuthCard";

export default function Page({ searchParams }: { searchParams: Messages }) {
  return (
    <AuthCard title="Entrar" messages={searchParams}>
      <form action={signIn} className="space-y-4">
        <label className="block">E-mail<input name="email" type="email" autoComplete="email" required className={field} /></label>
        <label className="block">Palavra-passe<input name="password" type="password" autoComplete="current-password" required className={field} /></label>
        <button className={button}>Entrar</button>
      </form>
      <p className="mt-4"><Link href="/recuperar" className="underline">Esqueci a palavra-passe</Link></p>
      <p className="mt-2"><Link href="/registar" className="underline">Criar conta</Link></p>
    </AuthCard>
  );
}
