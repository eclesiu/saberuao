# SABERU

Aprende. Ensina. Evolui.

Estado: **Fase 1 e parte da Fase 3 (por testar)**. Arquitetura e limitações em `docs/ARQUITETURA.md`.

## Arrancar

1. Instalar Node 22.18 ou superior.
2. `npm install`
3. `npm run dev` e abrir http://localhost:3000

## Ligar o Supabase

1. Criar um projeto em supabase.com.
2. No editor SQL, executar por ordem os ficheiros de `supabase/migrations/`.
3. Copiar `.env.example` para `.env.local` e preencher as chaves.

Nunca executar `supabase/tests/00_local_stub.sql` num projeto real.

## Testes

- `npm test`: formatação de valores.
- `npm run test:db`: permissões e dinheiro (precisa de PostgreSQL local, utilizador não root).
- `npm run typecheck`
