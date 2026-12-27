"use server";

import { redirect } from "next/navigation";
import { z } from "zod";
import { createClient } from "@/shared/supabase/server";

const email = z.email("E-mail inválido").max(200);
const password = z.string().min(8, "A palavra-passe precisa de pelo menos 8 caracteres").max(72);
const signUpSchema = z.object({
  full_name: z.string().trim().min(2, "Escreva o seu nome").max(120),
  phone: z.string().trim().regex(/^\+?[0-9]{9,15}$/, "Telefone inválido (só números, ex.: +244900000000)"),
  email,
  password,
});

function back(path: string, key: "erro" | "aviso", text: string): never {
  redirect(`${path}?${key}=${encodeURIComponent(text)}`);
}
function siteUrl() {
  const url = process.env.NEXT_PUBLIC_SITE_URL;
  if (!url) throw new Error("NEXT_PUBLIC_SITE_URL por configurar");
  return url;
}

export async function signUp(form: FormData) {
  const input = signUpSchema.safeParse(Object.fromEntries(form));
  if (!input.success) back("/registar", "erro", input.error.issues[0].message);
  const { email, password, full_name, phone } = input.data;
  const supabase = await createClient();
  const { error } = await supabase.auth.signUp({
    email,
    password,
    options: { data: { full_name, phone }, emailRedirectTo: `${siteUrl()}/auth/confirmar` },
  });
  if (error) back("/registar", "erro", "Não foi possível criar a conta. Tente novamente.");
  back("/entrar", "aviso", "Verifique o seu e-mail para ativar a conta.");
}

export async function signIn(form: FormData) {
  const input = z.object({ email, password: z.string().min(1) }).safeParse(Object.fromEntries(form));
  if (!input.success) back("/entrar", "erro", "Preencha o e-mail e a palavra-passe.");
  const supabase = await createClient();
  const { error } = await supabase.auth.signInWithPassword(input.data);
  if (error) back("/entrar", "erro", "E-mail ou palavra-passe incorretos, ou e-mail por confirmar.");
  redirect("/conta");
}

export async function signOut() {
  const supabase = await createClient();
  await supabase.auth.signOut();
  redirect("/");
}

export async function requestReset(form: FormData) {
  const input = email.safeParse(form.get("email"));
  if (!input.success) back("/recuperar", "erro", "E-mail inválido");
  const supabase = await createClient();
  await supabase.auth.resetPasswordForEmail(input.data, {
    redirectTo: `${siteUrl()}/auth/confirmar?destino=/nova-palavra-passe`,
  });
  // A mesma resposta exista ou não a conta, para não revelar quem está registado.
  back("/entrar", "aviso", "Se a conta existir, enviámos um e-mail com instruções.");
}

export async function setPassword(form: FormData) {
  const input = password.safeParse(form.get("password"));
  if (!input.success) back("/nova-palavra-passe", "erro", input.error.issues[0].message);
  const supabase = await createClient();
  const { error } = await supabase.auth.updateUser({ password: input.data });
  if (error) back("/nova-palavra-passe", "erro", "Não foi possível alterar. Peça um novo e-mail.");
  back("/conta", "aviso", "Palavra-passe alterada.");
}
