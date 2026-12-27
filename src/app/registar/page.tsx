import Link from "next/link";
import { signUp } from "@/modules/authentication/actions";
import { AuthCard, button, field, type Messages } from "@/modules/authentication/AuthCard";

export default function Page({ searchParams }: { searchParams: Messages }) {
  return (
    <AuthCard title="Criar conta" messages={searchParams}>
      <form action={signUp} className="space-y-4">
        <label className="block">Nome<input name="full_name" autoComplete="name" required className={field} /></label>
        <label className="block">Telefone<input name="phone" type="tel" autoComplete="tel" required className={field} /></label>
        <label className="block">E-mail<input name="email" type="email" autoComplete="email" required className={field} /></label>
        <label className="block">Palavra-passe<input name="password" type="password" autoComplete="new-password" minLength={8} required className={field} /></label>
        <button className={button}>Criar conta</button>
      </form>
      <p className="mt-4"><Link href="/entrar" className="underline">Já tenho conta</Link></p>
    </AuthCard>
  );
}
