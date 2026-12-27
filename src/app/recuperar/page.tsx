import { requestReset } from "@/modules/authentication/actions";
import { AuthCard, button, field, type Messages } from "@/modules/authentication/AuthCard";

export default function Page({ searchParams }: { searchParams: Messages }) {
  return (
    <AuthCard title="Recuperar palavra-passe" messages={searchParams}>
      <form action={requestReset} className="space-y-4">
        <label className="block">E-mail<input name="email" type="email" required className={field} /></label>
        <button className={button}>Enviar instruções</button>
      </form>
    </AuthCard>
  );
}
