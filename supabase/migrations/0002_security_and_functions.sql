-- Segurança: tudo fechado por defeito, depois abre-se apenas o necessário.
revoke all on all tables in schema public from anon, authenticated;
revoke all on all sequences in schema public from anon, authenticated;
alter default privileges in schema public revoke all on tables from anon, authenticated;
alter default privileges in schema public revoke execute on functions from public, anon, authenticated;

do $$ declare t record; begin
  for t in select tablename from pg_tables where schemaname = 'public' loop
    execute format('alter table public.%I enable row level security', t.tablename);
  end loop;
end $$;

-- Funções auxiliares ---------------------------------------------------------
-- Administrador só conta com 2.º fator (aal2).
create function is_admin() returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(auth.jwt()->>'aal','') = 'aal2'
     and exists (select 1 from admins where user_id = auth.uid())
$$;
create function owns_product(p uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from products where id = p and owner_id = auth.uid())
$$;
create function can_access(p uuid) returns boolean language sql stable security definer set search_path = public as $$
  select owns_product(p) or is_admin()
      or exists (select 1 from entitlements where user_id = auth.uid() and product_id = p)
$$;
create function is_visible(p uuid) returns boolean language sql stable security definer set search_path = public as $$
  select can_access(p) or exists (select 1 from products where id = p and status = 'published')
$$;
create function lesson_course(l uuid) returns uuid language sql stable security definer set search_path = public as $$
  select m.course_id from lessons x join modules m on m.id = x.module_id where x.id = l
$$;
create function can_view_lesson(l uuid) returns boolean language sql stable security definer set search_path = public as $$
  select can_access(lesson_course(l))
      or exists (select 1 from lessons x where x.id = l and x.is_preview and is_visible(lesson_course(l)))
$$;
create function is_approved(u uuid, k product_kind) returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from verifications where user_id = u and status = 'approved'
    and role = case k when 'course' then 'teacher'::app_role when 'event' then 'speaker'::app_role else 'seller'::app_role end)
$$;

-- Registo --------------------------------------------------------------------
create function handle_new_user() returns trigger language plpgsql security definer set search_path = public as $$
declare v_name text := trim(coalesce(new.raw_user_meta_data->>'full_name',''));
        v_phone text := new.raw_user_meta_data->>'phone';
begin
  if length(v_name) not between 2 and 120 then v_name := 'Utilizador'; end if;
  insert into profiles (id, full_name) values (new.id, v_name);
  insert into profile_contacts values (new.id, case when v_phone ~ '^\+?[0-9]{9,15}$' then v_phone end);
  insert into user_roles values (new.id, 'student');
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users for each row execute function handle_new_user();

-- Livro-razão: atualiza o saldo e proíbe alterações ---------------------------
create function apply_ledger() returns trigger language plpgsql security definer set search_path = public as $$
begin
  update wallets set
    pending_cents   = pending_cents   + case when new.bucket = 'pending'   then new.amount_cents else 0 end,
    available_cents = available_cents + case when new.bucket = 'available' then new.amount_cents else 0 end
  where user_id = new.user_id;
  return new;
end $$;
create trigger ledger_apply after insert on ledger_entries for each row execute function apply_ledger();

create function forbid_change() returns trigger language plpgsql as $$
begin raise exception 'registo imutável'; end $$;
create trigger ledger_immutable before update or delete on ledger_entries for each row execute function forbid_change();
create trigger audit_immutable  before update or delete on audit_log      for each row execute function forbid_change();

create function log_action(a text, e text, i text, d jsonb default '{}') returns void
language sql security definer set search_path = public as $$
  insert into audit_log (actor_id, action, entity, entity_id, details) values (auth.uid(), a, e, i, d)
$$;

-- Publicação -----------------------------------------------------------------
create function submit_product(p uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  update products set status = 'pending_review'
   where id = p and owner_id = auth.uid() and status in ('draft','rejected') and is_approved(owner_id, kind);
  if not found then raise exception 'não é possível submeter (dono, estado ou verificação)'; end if;
end $$;

create function review_product(p uuid, approve boolean) returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'sem permissão'; end if;
  update products set status = case when approve then 'published' else 'rejected' end::publish_status
   where id = p and status = 'pending_review';
  if not found then raise exception 'produto não está em revisão'; end if;
  perform log_action('review_product','products',p::text, jsonb_build_object('approve',approve));
end $$;

create function review_verification(u uuid, r app_role, approve boolean) returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'sem permissão'; end if;
  update verifications set status = case when approve then 'approved' else 'rejected' end::verify_status,
         reviewed_by = auth.uid(), reviewed_at = now()
   where user_id = u and role = r;
  if not found then raise exception 'pedido inexistente'; end if;
  perform log_action('review_verification','verifications',u::text, jsonb_build_object('role',r,'approve',approve));
end $$;

-- Encomenda: os preços vêm sempre da base de dados, nunca do cliente ----------
create function create_order(p_products uuid[]) returns uuid language plpgsql security definer set search_path = public as $$
declare v_order uuid; v_bps int; v_count int; v_cap int; v_taken int; r record;
begin
  if auth.uid() is null then raise exception 'inicie sessão'; end if;
  if coalesce(cardinality(p_products),0) not between 1 and 30 then raise exception 'carrinho inválido'; end if;

  select count(*) into v_count from products
   where id = any(p_products) and status = 'published' and owner_id <> auth.uid();
  if v_count <> cardinality(p_products) then raise exception 'produto indisponível ou repetido'; end if;
  if exists (select 1 from entitlements where user_id = auth.uid() and product_id = any(p_products)) then
    raise exception 'já adquiriu um destes produtos';
  end if;

  -- Lotação: conta lugares pagos e reservas com menos de 30 minutos.
  for r in select product_id, capacity from events where product_id = any(p_products) order by product_id for update loop
    select count(*) into v_taken from order_items i join orders o on o.id = i.order_id
     where i.product_id = r.product_id
       and (o.status = 'paid' or (o.status = 'pending' and o.created_at > now() - interval '30 minutes'));
    if r.capacity is not null and v_taken >= r.capacity then raise exception 'evento esgotado'; end if;
  end loop;

  select commission_bps into v_bps from platform_settings;
  insert into orders (buyer_id, total_cents)
    select auth.uid(), sum(price_cents) from products where id = any(p_products)
    returning id into v_order;
  insert into order_items
    select v_order, id, owner_id, price_cents, price_cents * v_bps / 10000 from products where id = any(p_products);
  return v_order;
end $$;

-- Confirmação: só o servidor (service_role), depois de validar o webhook ------
create function confirm_payment(p_provider text, p_event text, p_order uuid, p_amount bigint)
returns text language plpgsql security definer set search_path = public as $$
declare o orders; r record; v_outcome text := 'paid';
begin
  select * into o from orders where id = p_order for update;
  if not found then raise exception 'encomenda inexistente'; end if;

  insert into payment_events values (p_provider, p_event, p_order, p_amount, 'processing')
    on conflict (provider, event_id) do nothing;
  if not found then return 'duplicate'; end if;

  if p_amount <> o.total_cents then v_outcome := 'amount_mismatch';
  elsif o.status <> 'pending' then v_outcome := 'already_' || o.status;   -- dinheiro a rever manualmente
  elsif exists (select 1 from order_items i join entitlements e
                  on e.product_id = i.product_id and e.user_id = o.buyer_id
                 where i.order_id = o.id) then v_outcome := 'needs_refund';
  else
    for r in select v.product_id, v.capacity from events v join order_items i on i.product_id = v.product_id
              where i.order_id = o.id order by v.product_id for update of v loop
      if r.capacity <= (select count(*) from entitlements where product_id = r.product_id) then
        v_outcome := 'needs_refund';
      end if;
    end loop;
  end if;

  if v_outcome = 'needs_refund' then
    update orders set status = 'needs_refund' where id = o.id;
  elsif v_outcome = 'paid' then
    update orders set status = 'paid', paid_at = now() where id = o.id;
    insert into entitlements (user_id, product_id, order_id)
      select o.buyer_id, product_id, o.id from order_items where order_id = o.id;
    for r in select * from order_items where order_id = o.id order by seller_id loop
      insert into wallets (user_id) values (r.seller_id) on conflict do nothing;
      if r.price_cents > r.commission_cents then
        insert into ledger_entries (user_id,bucket,amount_cents,kind,order_id,product_id)
        values (r.seller_id,'pending', r.price_cents - r.commission_cents,'sale',o.id,r.product_id);
      end if;
    end loop;
  end if;

  update payment_events set outcome = v_outcome where provider = p_provider and event_id = p_event;
  perform log_action('payment','orders',o.id::text, jsonb_build_object('provider',p_provider,'outcome',v_outcome));
  return v_outcome;
end $$;

-- Passa saldo pendente a disponível após o período de retenção.
create function release_funds(p_hold interval default interval '7 days') returns int
language plpgsql security definer set search_path = public as $$
declare r record; n int := 0;
begin
  perform pg_advisory_xact_lock(hashtext('release_funds'));
  for r in select s.* from ledger_entries s join orders o on o.id = s.order_id
    where s.kind = 'sale' and o.status = 'paid' and o.paid_at <= now() - p_hold
      and not exists (select 1 from ledger_entries x where x.kind = 'release'
                      and x.order_id = s.order_id and x.product_id = s.product_id)
    order by s.user_id loop
    insert into ledger_entries (user_id,bucket,amount_cents,kind,order_id,product_id) values
      (r.user_id,'pending',  -r.amount_cents,'release',r.order_id,r.product_id),
      (r.user_id,'available', r.amount_cents,'release',r.order_id,r.product_id);
    n := n + 1;
  end loop;
  return n;
end $$;

-- Levantamentos --------------------------------------------------------------
create function request_withdrawal(p_account uuid, p_amount bigint, p_key uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_balance bigint;
begin
  select available_cents into v_balance from wallets where user_id = auth.uid() for update;
  select id into v_id from withdrawals where user_id = auth.uid() and idempotency_key = p_key;
  if found then return v_id; end if;
  if p_amount is null or p_amount <= 0 or coalesce(v_balance,0) < p_amount then raise exception 'saldo insuficiente'; end if;
  if not exists (select 1 from bank_accounts where id = p_account and user_id = auth.uid() and verified_at is not null) then
    raise exception 'conta bancária não verificada';
  end if;
  insert into withdrawals (user_id,bank_account_id,amount_cents,idempotency_key)
    values (auth.uid(),p_account,p_amount,p_key) returning id into v_id;
  insert into ledger_entries (user_id,bucket,amount_cents,kind,withdrawal_id)
    values (auth.uid(),'available',-p_amount,'withdrawal',v_id);
  perform log_action('request_withdrawal','withdrawals',v_id::text);
  return v_id;
end $$;

create function resolve_withdrawal(p_id uuid, p_paid boolean, p_reference text default null) returns void
language plpgsql security definer set search_path = public as $$
declare w withdrawals;
begin
  if not is_admin() then raise exception 'sem permissão'; end if;
  if p_paid and coalesce(trim(p_reference),'') = '' then raise exception 'indique a referência bancária'; end if;
  update withdrawals set status = case when p_paid then 'paid' else 'rejected' end::withdraw_status,
         bank_reference = p_reference, resolved_at = now()
   where id = p_id and status = 'requested' returning * into w;
  if not found then raise exception 'pedido já tratado ou inexistente'; end if;
  if not p_paid then
    insert into ledger_entries (user_id,bucket,amount_cents,kind,withdrawal_id)
      values (w.user_id,'available',w.amount_cents,'withdrawal_reversal',w.id);
  end if;
  perform log_action('resolve_withdrawal','withdrawals',p_id::text, jsonb_build_object('paid',p_paid));
end $$;

create function verify_bank_account(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'sem permissão'; end if;
  update bank_accounts set verified_at = now() where id = p_id;
  perform log_action('verify_bank_account','bank_accounts',p_id::text);
end $$;

-- Certificados ---------------------------------------------------------------
create function issue_certificate(p_course uuid) returns text language plpgsql security definer set search_path = public as $$
declare v_code text; v_total int; v_done int;
begin
  if not exists (select 1 from entitlements where user_id = auth.uid() and product_id = p_course) then
    raise exception 'não está inscrito';
  end if;
  select count(*), count(g.lesson_id) into v_total, v_done
    from lessons l join modules m on m.id = l.module_id
    left join lesson_progress g on g.lesson_id = l.id and g.user_id = auth.uid()
   where m.course_id = p_course;
  if v_total = 0 or v_done < v_total then raise exception 'curso por concluir'; end if;
  insert into certificates (user_id,course_id,student_name,course_title,teacher_name)
    select s.id, p.id, s.full_name, p.title, t.full_name
      from profiles s, products p join profiles t on t.id = p.owner_id
     where s.id = auth.uid() and p.id = p_course
    on conflict (user_id,course_id) do nothing;
  select code into v_code from certificates where user_id = auth.uid() and course_id = p_course;
  return v_code;
end $$;

create function verify_certificate(p_code text)
returns table (student_name text, course_title text, teacher_name text, issued_at timestamptz)
language sql stable security definer set search_path = public as $$
  select student_name, course_title, teacher_name, issued_at from certificates where code = upper(p_code)
$$;

-- Permissões de execução ------------------------------------------------------
revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function is_admin(), owns_product(uuid), can_access(uuid), is_visible(uuid),
  lesson_course(uuid), can_view_lesson(uuid) to anon, authenticated;
grant execute on function verify_certificate(text) to anon, authenticated;
grant execute on function submit_product(uuid), review_product(uuid,boolean), review_verification(uuid,app_role,boolean),
  create_order(uuid[]), request_withdrawal(uuid,bigint,uuid), resolve_withdrawal(uuid,boolean,text),
  verify_bank_account(uuid), issue_certificate(uuid) to authenticated;
grant execute on function confirm_payment(text,text,uuid,bigint), release_funds(interval) to service_role;

-- Privilégios por tabela ------------------------------------------------------
grant select on profiles, categories, products, courses, modules, lessons, events, reviews, platform_settings to anon, authenticated;
grant select on profile_contacts, user_roles, admins, verifications, product_files, lesson_contents, quizzes, quiz_questions,
  quiz_answers, event_rooms, orders, order_items, entitlements, payment_events, wallets, bank_accounts, withdrawals,
  ledger_entries, lesson_progress, certificates, favorites, comments, messages, notifications, reports, audit_log to authenticated;

grant update (full_name, bio, avatar_path, locale) on profiles to authenticated;
grant update (phone) on profile_contacts to authenticated;
grant insert, delete on user_roles to authenticated;
grant insert (user_id, role) on verifications to authenticated;
grant insert, update, delete on categories to authenticated;
grant update (commission_bps) on platform_settings to authenticated;
-- 'status' e 'kind' ficam de fora do UPDATE: publicar passa sempre pela revisão.
grant insert (owner_id,kind,category_id,title,description,cover_path,price_cents) on products to authenticated;
grant update (category_id,title,description,cover_path,price_cents) on products to authenticated;
grant insert, update, delete on product_files, courses, modules, lessons, lesson_contents, quizzes, quiz_questions,
  quiz_answers, events, event_rooms to authenticated;
grant insert (user_id,holder_name,iban), delete on bank_accounts to authenticated;
grant insert, delete on lesson_progress, favorites, comments to authenticated;
grant insert (user_id,product_id,rating,body), update (rating,body), delete on reviews to authenticated;
grant insert (sender_id,recipient_id,body) on messages to authenticated;
grant update (read_at) on notifications to authenticated;
grant insert (reporter_id,product_id,comment_id,reason) on reports to authenticated;
grant update (resolved_at) on reports to authenticated;

-- Políticas ------------------------------------------------------------------
create policy read on profiles for select using (true);
create policy own_update on profiles for update using (id = auth.uid()) with check (id = auth.uid());
create policy own on profile_contacts for select using (user_id = auth.uid() or is_admin());
create policy own_update on profile_contacts for update using (user_id = auth.uid());
create policy read on user_roles for select using (user_id = auth.uid() or is_admin());
create policy add on user_roles for insert with check (user_id = auth.uid());
create policy del on user_roles for delete using (user_id = auth.uid());
create policy read on admins for select using (user_id = auth.uid());
create policy read on verifications for select using (user_id = auth.uid() or is_admin());
create policy ask on verifications for insert with check (user_id = auth.uid());

create policy read on categories for select using (true);
create policy adm on categories for all using (is_admin()) with check (is_admin());
create policy read on platform_settings for select using (true);
create policy adm on platform_settings for update using (is_admin()) with check (is_admin());

-- Condições diretas na própria linha, para o INSERT ... RETURNING funcionar.
create policy read on products for select using (status = 'published' or owner_id = auth.uid() or can_access(id));
create policy add on products for insert with check (owner_id = auth.uid());
create policy edit on products for update using (owner_id = auth.uid() and status in ('draft','rejected'))
  with check (owner_id = auth.uid());

create policy read on courses for select using (is_visible(product_id));
create policy own on courses for all using (owns_product(product_id)) with check (owns_product(product_id));
create policy read on events for select using (is_visible(product_id));
create policy own on events for all using (owns_product(product_id)) with check (owns_product(product_id));
create policy read on event_rooms for select using (can_access(event_id));
create policy own on event_rooms for all using (owns_product(event_id)) with check (owns_product(event_id));
create policy read on product_files for select using (can_access(product_id));
create policy own on product_files for all using (owns_product(product_id)) with check (owns_product(product_id));
create policy read on modules for select using (is_visible(course_id));
create policy own on modules for all using (owns_product(course_id)) with check (owns_product(course_id));
create policy read on lessons for select using (exists (select 1 from modules m where m.id = module_id and is_visible(m.course_id)));
create policy own on lessons for all
  using (exists (select 1 from modules m where m.id = module_id and owns_product(m.course_id)))
  with check (exists (select 1 from modules m where m.id = module_id and owns_product(m.course_id)));
create policy read on lesson_contents for select using (can_view_lesson(lesson_id));
create policy own on lesson_contents for all
  using (owns_product(lesson_course(lesson_id))) with check (owns_product(lesson_course(lesson_id)));
create policy read on quizzes for select using (can_view_lesson(lesson_id));
create policy own on quizzes for all
  using (owns_product(lesson_course(lesson_id))) with check (owns_product(lesson_course(lesson_id)));
create policy read on quiz_questions for select using (exists (select 1 from quizzes q where q.id = quiz_id));
create policy own on quiz_questions for all
  using (exists (select 1 from quizzes q where q.id = quiz_id and owns_product(lesson_course(q.lesson_id))))
  with check (exists (select 1 from quizzes q where q.id = quiz_id and owns_product(lesson_course(q.lesson_id))));
create policy own on quiz_answers for all
  using (exists (select 1 from quiz_questions x join quizzes q on q.id = x.quiz_id
                  where x.id = question_id and owns_product(lesson_course(q.lesson_id))))
  with check (exists (select 1 from quiz_questions x join quizzes q on q.id = x.quiz_id
                  where x.id = question_id and owns_product(lesson_course(q.lesson_id))));

create policy read on orders for select using (buyer_id = auth.uid() or is_admin());
create policy read on order_items for select using (seller_id = auth.uid() or is_admin()
  or exists (select 1 from orders o where o.id = order_id and o.buyer_id = auth.uid()));
create policy read on entitlements for select using (user_id = auth.uid() or owns_product(product_id) or is_admin());
create policy adm on payment_events for select using (is_admin());
create policy read on wallets for select using (user_id = auth.uid() or is_admin());
create policy read on ledger_entries for select using (user_id = auth.uid() or is_admin());
create policy read on withdrawals for select using (user_id = auth.uid() or is_admin());
create policy read on bank_accounts for select using (user_id = auth.uid() or is_admin());
create policy add on bank_accounts for insert with check (user_id = auth.uid());
create policy del on bank_accounts for delete using (user_id = auth.uid());

create policy read on lesson_progress for select using (user_id = auth.uid() or owns_product(lesson_course(lesson_id)));
create policy add on lesson_progress for insert with check (user_id = auth.uid() and can_access(lesson_course(lesson_id)));
create policy del on lesson_progress for delete using (user_id = auth.uid());
create policy read on certificates for select using (user_id = auth.uid() or is_admin());
create policy own on favorites for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy read on reviews for select using (is_visible(product_id));
create policy add on reviews for insert with check (user_id = auth.uid()
  and exists (select 1 from entitlements e where e.user_id = auth.uid() and e.product_id = reviews.product_id));
create policy edit on reviews for update using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy del on reviews for delete using (user_id = auth.uid() or is_admin());
create policy read on comments for select using (can_view_lesson(lesson_id));
create policy add on comments for insert with check (author_id = auth.uid() and can_access(lesson_course(lesson_id)));
create policy del on comments for delete using (author_id = auth.uid() or is_admin() or owns_product(lesson_course(lesson_id)));
create policy read on messages for select using (auth.uid() in (sender_id, recipient_id));
create policy add on messages for insert with check (sender_id = auth.uid());
create policy read on notifications for select using (user_id = auth.uid());
create policy mark on notifications for update using (user_id = auth.uid());
create policy read on reports for select using (reporter_id = auth.uid() or is_admin());
create policy add on reports for insert with check (reporter_id = auth.uid());
create policy adm on reports for update using (is_admin());
create policy adm on audit_log for select using (is_admin());
