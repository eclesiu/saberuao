# SABERU: Fase 1

## 1. Arquitetura técnica

```
Telemóvel / computador
        |
Next.js (App Router): páginas no servidor, Server Actions, Route Handlers
        |
        +-- Supabase Auth ............ contas, e-mail, sessões, 2.º fator
        +-- PostgreSQL + RLS ......... dados, permissões, operações financeiras
        +-- Supabase Storage (privado) PDFs, entregues por URL assinado e temporário
        +-- Vídeo externo ............ reprodução com token (por escolher)
        +-- Operador de pagamentos ... Multicaixa Express / Referência (por contratar)
```

Decisões principais:

- **Permissões na base de dados.** Mesmo que o código da aplicação falhe, a RLS impede o acesso.
- **Dinheiro em cêntimos inteiros.** Os saldos resultam de um livro-razão que não se altera.
- **Só o servidor confirma pagamentos**, através de `confirm_payment`, depois de validar o webhook.
- **Administrador exige 2.º fator** (`aal2`).
- **Internacionalização:** textos em `src/shared/i18n`, idioma guardado no perfil.

## 2. Estrutura de pastas

As pastas marcadas com (F2 a F8) são criadas na fase indicada.

```
saberu/
  src/
    app/                 rotas
    proxy.ts             renovação de sessão
    shared/              money, i18n, supabase
    components/ (F2)     design system
    modules/             um por domínio
      authentication/ users/ profiles/ (F3)
      courses/ lessons/ marketplace/ products/ (F5)
      payments/ wallet/ withdrawals/ (F6)
      events/ messaging/ notifications/ certificates/ (F7)
      admin/ reports/ (F8)
  supabase/migrations/   esquema e segurança
  supabase/tests/        testes de permissões e dinheiro
  tests/                 testes da aplicação
```

## 3. Modelo da base de dados

| Área | Tabelas |
|---|---|
| Utilizadores | profiles, profile_contacts, user_roles, admins, verifications |
| Catálogo | categories, products, product_files |
| Cursos | courses, modules, lessons, lesson_contents, quizzes, quiz_questions, quiz_answers, lesson_progress, certificates |
| Eventos | events, event_rooms |
| Compras | orders, order_items, entitlements, payment_events |
| Finanças | wallets, ledger_entries, bank_accounts, withdrawals, platform_settings |
| Comunicação | comments, messages, notifications, reviews, favorites |
| Controlo | reports, audit_log |

`products` é o catálogo único (curso, PDF, e-book, material, evento). `entitlements` é o direito de acesso, seja inscrição, compra ou bilhete. O carrinho fica no navegador até ao checkout; `create_order` recalcula os preços.

Fluxo do dinheiro: pagamento confirmado -> saldo pendente (menos 10%) -> 7 dias -> saldo disponível -> pedido de levantamento -> transferência feita pela administração.

O prazo de 7 dias é uma proposta. Pode ser alterado.

## 4. Plano de implementação

| Fase | Entrega | Precisa de si |
|---|---|---|
| 1 | Arquitetura, identidade, base de dados | Aprovar |
| 2 | Página inicial, navegação, componentes | Textos reais (sem testemunhos inventados) |
| 3 | Registo, login, perfis | Projeto Supabase; envio de e-mail (SMTP) |
| 4 | Painéis por função | |
| 5 | Cursos, vídeo, PDFs, marketplace | Serviço de vídeo |
| 6 | Pagamentos e levantamentos | Contrato com operador de pagamentos |
| 7 | Aulas ao vivo e comunicação | Serviço de videoconferência |
| 8 | Administração, testes, lançamento | Domínio, alojamento, termos e privacidade |

## 5. Dependências

Ver `package.json`: Next.js 16.3, React 19, TypeScript, Tailwind CSS 4, Supabase (`supabase-js`, `ssr`), zod. Requer Node 22.18 ou superior.

## Pagamentos em Angola

A AppyPay anuncia no seu site Multicaixa Express, pagamento por referência, débito direto e UNITEL Money, com API (https://www.appypay.co.ao/). A integração começa por um pedido de proposta comercial. Antes de contratar, confirmar: documentos da empresa exigidos, taxas, ambiente de testes e forma de autenticar os webhooks. Comparar com outros operadores.

## Limitações atuais

- O código Next.js **não foi compilado**: os pacotes não puderam ser instalados no ambiente onde foi escrito.
- As migrations foram testadas num PostgreSQL 16 local com uma imitação do Supabase Auth, não num projeto Supabase real.
- Fase 3 (parcial): registo, login, recuperação e perfil escritos, **por testar** contra o Supabase. Falta a fotografia de perfil.
- Sem pagamentos: chegam na fase 6.
- Por fazer: políticas do Storage, rate limiting, reembolsos (encomendas `needs_refund`), notificações automáticas, CSP, backups.
- O professor ainda pode alterar aulas de um curso já aprovado. Decidir se uma alteração volta a revisão (Fase 5).
- A titularidade do IBAN é confirmada manualmente pela administração.
