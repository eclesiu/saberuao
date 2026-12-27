-- SABERU: esquema base. Dinheiro sempre em cêntimos de Kwanza (bigint).
create type app_role        as enum ('student','teacher','speaker','seller');
create type verify_status   as enum ('pending','approved','rejected');
create type product_kind    as enum ('course','pdf','ebook','material','event');
create type publish_status  as enum ('draft','pending_review','published','rejected','archived');
create type order_status    as enum ('pending','paid','needs_refund','cancelled');
create type balance_bucket  as enum ('pending','available');
create type ledger_kind     as enum ('sale','release','withdrawal','withdrawal_reversal');
create type withdraw_status as enum ('requested','paid','rejected');

-- Utilizadores ---------------------------------------------------------------
create table profiles (
  id         uuid primary key references auth.users(id) on delete cascade,
  full_name  text not null check (length(full_name) between 2 and 120),
  bio        text check (length(bio) <= 2000),
  avatar_path text,
  locale     text not null default 'pt',
  created_at timestamptz not null default now()
);
-- Telefone separado: o perfil é público, o contacto não.
create table profile_contacts (
  user_id uuid primary key references profiles(id) on delete cascade,
  phone   text check (phone ~ '^\+?[0-9]{9,15}$')
);
create table user_roles (
  user_id uuid not null references profiles(id) on delete cascade,
  role    app_role not null,
  primary key (user_id, role)
);
create table admins (
  user_id uuid primary key references profiles(id) on delete cascade
);
create table verifications (
  user_id     uuid not null references profiles(id) on delete cascade,
  role        app_role not null check (role <> 'student'),
  status      verify_status not null default 'pending',
  reviewed_by uuid references profiles(id),
  reviewed_at timestamptz,
  primary key (user_id, role)
);

-- Catálogo -------------------------------------------------------------------
create table categories (
  id   uuid primary key default gen_random_uuid(),
  slug text not null unique,
  name text not null
);
create table products (
  id          uuid primary key default gen_random_uuid(),
  owner_id    uuid not null references profiles(id),
  kind        product_kind not null,
  category_id uuid references categories(id),
  title       text not null check (length(title) between 3 and 160),
  description text not null default '',
  cover_path  text,
  price_cents bigint not null check (price_cents >= 0),
  status      publish_status not null default 'draft',
  created_at  timestamptz not null default now()
);
create index on products (status, kind, category_id);
create index on products (owner_id);

-- Ficheiro vendido: só o dono e quem comprou veem o caminho.
create table product_files (
  id           uuid primary key default gen_random_uuid(),
  product_id   uuid not null references products(id) on delete cascade,
  storage_path text not null
);
create table courses (
  product_id       uuid primary key references products(id) on delete cascade,
  duration_minutes int not null default 0 check (duration_minutes >= 0)
);
create table modules (
  id        uuid primary key default gen_random_uuid(),
  course_id uuid not null references courses(product_id) on delete cascade,
  title     text not null,
  position  int not null,
  unique (course_id, position)
);
create table lessons (
  id         uuid primary key default gen_random_uuid(),
  module_id  uuid not null references modules(id) on delete cascade,
  title      text not null,
  position   int not null,
  is_preview boolean not null default false,
  unique (module_id, position)
);
create table lesson_contents (
  lesson_id      uuid primary key references lessons(id) on delete cascade,
  video_asset_id text,            -- ID no serviço externo de vídeo, nunca um URL público
  body           text,
  material_path  text
);
create table quizzes (
  id        uuid primary key default gen_random_uuid(),
  lesson_id uuid not null references lessons(id) on delete cascade,
  title     text not null
);
create table quiz_questions (
  id      uuid primary key default gen_random_uuid(),
  quiz_id uuid not null references quizzes(id) on delete cascade,
  prompt  text not null,
  options jsonb not null
);
-- Respostas certas em tabela própria: os alunos nunca as leem.
create table quiz_answers (
  question_id   uuid primary key references quiz_questions(id) on delete cascade,
  correct_index int not null check (correct_index >= 0)
);
create table events (
  product_id uuid primary key references products(id) on delete cascade,
  starts_at  timestamptz not null,
  ends_at    timestamptz not null,
  capacity   int check (capacity > 0),
  check (ends_at > starts_at)
);
create table event_rooms (
  event_id uuid primary key references events(product_id) on delete cascade,
  join_url text not null
);

-- Compras e acesso -----------------------------------------------------------
create table orders (
  id          uuid primary key default gen_random_uuid(),
  buyer_id    uuid not null references profiles(id),
  total_cents bigint not null check (total_cents >= 0),
  status      order_status not null default 'pending',
  created_at  timestamptz not null default now(),
  paid_at     timestamptz
);
create table order_items (
  order_id         uuid not null references orders(id) on delete cascade,
  product_id       uuid not null references products(id),
  seller_id        uuid not null references profiles(id),
  price_cents      bigint not null check (price_cents >= 0),
  commission_cents bigint not null check (commission_cents >= 0),
  primary key (order_id, product_id),
  check (commission_cents <= price_cents)
);
-- Uma linha = direito de acesso (inscrição, PDF comprado ou bilhete).
create table entitlements (
  user_id    uuid not null references profiles(id),
  product_id uuid not null references products(id),
  order_id   uuid references orders(id),
  granted_at timestamptz not null default now(),
  primary key (user_id, product_id)
);
-- Cada notificação do operador de pagamentos, uma única vez (idempotência).
create table payment_events (
  provider     text not null,
  event_id     text not null,
  order_id     uuid not null references orders(id),
  amount_cents bigint not null,
  outcome      text not null,
  received_at  timestamptz not null default now(),
  primary key (provider, event_id)
);

-- Finanças -------------------------------------------------------------------
create table platform_settings (
  id             boolean primary key default true check (id),
  commission_bps int not null default 1000 check (commission_bps between 0 and 5000)
);
insert into platform_settings default values;

create table wallets (
  user_id         uuid primary key references profiles(id),
  pending_cents   bigint not null default 0 check (pending_cents >= 0),
  available_cents bigint not null default 0 check (available_cents >= 0)
);
create table bank_accounts (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references profiles(id),
  holder_name text not null,
  iban        text not null check (iban ~ '^AO06[0-9]{21}$'),
  verified_at timestamptz,          -- só a administração confirma a titularidade
  created_at  timestamptz not null default now()
);
create table withdrawals (
  id              uuid primary key default gen_random_uuid(),
  user_id         uuid not null references profiles(id),
  bank_account_id uuid not null references bank_accounts(id),
  amount_cents    bigint not null check (amount_cents > 0),
  status          withdraw_status not null default 'requested',
  idempotency_key uuid not null,
  bank_reference  text,
  created_at      timestamptz not null default now(),
  resolved_at     timestamptz,
  unique (user_id, idempotency_key)
);
-- Livro-razão imutável: é a fonte de verdade dos saldos.
create table ledger_entries (
  id            bigint generated always as identity primary key,
  user_id       uuid not null references wallets(user_id),
  bucket        balance_bucket not null,
  amount_cents  bigint not null check (amount_cents <> 0),
  kind          ledger_kind not null,
  order_id      uuid references orders(id),
  product_id    uuid references products(id),
  withdrawal_id uuid references withdrawals(id),
  created_at    timestamptz not null default now()
);
create unique index ledger_one_release on ledger_entries (order_id, product_id, bucket)
  where kind = 'release';

-- Aprendizagem e comunicação -------------------------------------------------
create table lesson_progress (
  user_id      uuid not null references profiles(id) on delete cascade,
  lesson_id    uuid not null references lessons(id) on delete cascade,
  completed_at timestamptz not null default now(),
  primary key (user_id, lesson_id)
);
create table certificates (
  code         text primary key default upper(encode(extensions.gen_random_bytes(8),'hex')),
  user_id      uuid not null references profiles(id),
  course_id    uuid not null references courses(product_id),
  student_name text not null,
  course_title text not null,
  teacher_name text not null,
  issued_at    timestamptz not null default now(),
  unique (user_id, course_id)
);
create table favorites (
  user_id    uuid not null references profiles(id) on delete cascade,
  product_id uuid not null references products(id) on delete cascade,
  primary key (user_id, product_id)
);
create table reviews (
  user_id    uuid not null references profiles(id) on delete cascade,
  product_id uuid not null references products(id) on delete cascade,
  rating     int not null check (rating between 1 and 5),
  body       text check (length(body) <= 2000),
  created_at timestamptz not null default now(),
  primary key (user_id, product_id)
);
create table comments (
  id         uuid primary key default gen_random_uuid(),
  lesson_id  uuid not null references lessons(id) on delete cascade,
  author_id  uuid not null references profiles(id) on delete cascade,
  parent_id  uuid references comments(id) on delete cascade,
  body       text not null check (length(body) between 1 and 4000),
  created_at timestamptz not null default now()
);
create table messages (
  id           uuid primary key default gen_random_uuid(),
  sender_id    uuid not null references profiles(id),
  recipient_id uuid not null references profiles(id),
  body         text not null check (length(body) between 1 and 4000),
  created_at   timestamptz not null default now(),
  check (sender_id <> recipient_id)
);
create table notifications (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references profiles(id) on delete cascade,
  title      text not null,
  body       text,
  read_at    timestamptz,
  created_at timestamptz not null default now()
);
create table reports (
  id          uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references profiles(id),
  product_id  uuid references products(id),
  comment_id  uuid references comments(id) on delete set null,
  reason      text not null check (length(reason) between 5 and 2000),
  resolved_at timestamptz,
  created_at  timestamptz not null default now()
);
create table audit_log (
  id         bigint generated always as identity primary key,
  actor_id   uuid,
  action     text not null,
  entity     text not null,
  entity_id  text,
  details    jsonb not null default '{}',
  created_at timestamptz not null default now()
);
