"use server";

import { redirect } from "next/navigation";
import { z } from "zod";
import { createClient } from "@/shared/supabase/server";

const schema = z.object({
  full_name: z.string().trim().min(2).max(120),
  bio: z.string().trim().max(2000),
  phone: z.string().trim().regex(/^\+?[0-9]{9,15}$/),
  roles: z.array(z.enum(["teacher", "speaker", "seller"])),
});

export async function saveProfile(form: FormData) {
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/entrar");

  const input = schema.safeParse({ ...Object.fromEntries(form), roles: form.getAll("roles") });
  if (!input.success) redirect("/conta?erro=" + encodeURIComponent("Verifique o nome, o telefone e a biografia."));
  const { full_name, bio, phone, roles } = input.data;

  const results = [
    await supabase.from("profiles").update({ full_name, bio }).eq("id", user.id),
    await supabase.from("profile_contacts").update({ phone }).eq("user_id", user.id),
    await supabase.from("user_roles").delete().eq("user_id", user.id).neq("role", "student"),
  ];
  if (roles.length) {
    const rows = roles.map((role) => ({ user_id: user.id, role }));
    results.push(await supabase.from("user_roles").upsert(rows, { onConflict: "user_id,role", ignoreDuplicates: true }));
    // Escolher uma função abre um pedido de verificação; a aprovação é da administração.
    results.push(await supabase.from("verifications").upsert(rows, { onConflict: "user_id,role", ignoreDuplicates: true }));
  }
  if (results.some((r) => r.error)) redirect("/conta?erro=" + encodeURIComponent("Não foi possível guardar tudo."));
  redirect("/conta?aviso=" + encodeURIComponent("Perfil guardado."));
}
