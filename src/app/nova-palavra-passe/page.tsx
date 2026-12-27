import { setPassword } from "@/modules/authentication/actions";
import { AuthCard, button, field, type Messages } from "@/modules/authentication/AuthCard";

export default function Page({ searchParams }: { searchParams: Messages }) {
  return (
    <AuthCard title="Nova palavra-passe" messages={searchParams}>
      <form action={setPassword} className="space-y-4">
        <label className="block">Nova palavra-passe<input name="password" type="password" autoComplete="new-password" minLength={8} required className={field} /></label>
        <button className={button}>Guardar</button>
      </form>
    </AuthCard>
  );
}
