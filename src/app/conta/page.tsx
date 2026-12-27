import { redirect } from "next/navigation";
import { signOut } from "@/modules/authentication/actions";
import { AuthCard, button, field, type Messages } from "@/modules/authentication/AuthCard";
import { saveProfile } from "@/modules/profiles/actions";
import { createClient } from "@/shared/supabase/server";

const roleNames = { teacher: "Professor", speaker: "Palestrante", seller: "Vendedor" } as const;
const statusNames: Record<string, string> = { pending: "em verificação", approved: "aprovado", rejected: "recusado" };

export default async function Page({ searchParams }: { searchParams: Messages }) {
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/entrar");

  const [profile, contact, roles, checks] = await Promise.all([
    supabase.from("profiles").select("full_name,bio").eq("id", user.id).single(),
    supabase.from("profile_contacts").select("phone").eq("user_id", user.id).single(),
    supabase.from("user_roles").select("role").eq("user_id", user.id),
    supabase.from("verifications").select("role,status").eq("user_id", user.id),
  ]);
  const has = new Set(roles.data?.map((r) => r.role));
  const status = new Map(checks.data?.map((c) => [c.role, c.status]));

  return (
    <AuthCard title="O meu perfil" messages={searchParams}>
      <form action={saveProfile} className="space-y-4">
        <label className="block">Nome<input name="full_name" defaultValue={profile.data?.full_name} required className={field} /></label>
        <label className="block">Telefone<input name="phone" type="tel" defaultValue={contact.data?.phone ?? ""} required className={field} /></label>
        <label className="block">Biografia<textarea name="bio" rows={4} maxLength={2000} defaultValue={profile.data?.bio ?? ""} className={field} /></label>
        <fieldset>
          <legend className="font-semibold">Além de aluno, quero ser:</legend>
          {Object.entries(roleNames).map(([role, name]) => (
            <label key={role} className="mt-2 flex gap-2">
              <input type="checkbox" name="roles" value={role} defaultChecked={has.has(role)} />
              {name} {has.has(role) && status.has(role) && `(${statusNames[status.get(role)!]})`}
            </label>
          ))}
        </fieldset>
        <button className={button}>Guardar</button>
      </form>
      <form action={signOut} className="mt-4"><button className="underline">Terminar sessão</button></form>
    </AuthCard>
  );
}
