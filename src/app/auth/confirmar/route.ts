import { NextResponse, type NextRequest } from "next/server";
import { createClient } from "@/shared/supabase/server";

export async function GET(request: NextRequest) {
  const code = request.nextUrl.searchParams.get("code");
  // Lista fechada de destinos, para evitar redirecionamentos abertos.
  const destino = request.nextUrl.searchParams.get("destino") === "/nova-palavra-passe" ? "/nova-palavra-passe" : "/conta";
  if (code) {
    const supabase = await createClient();
    const { error } = await supabase.auth.exchangeCodeForSession(code);
    if (!error) return NextResponse.redirect(new URL(destino, request.url));
  }
  const url = new URL("/entrar", request.url);
  url.searchParams.set("erro", "Ligação inválida ou expirada. Abra o e-mail no mesmo navegador onde fez o pedido.");
  return NextResponse.redirect(url);
}
