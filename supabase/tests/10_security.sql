\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on

create function public.ok(cond boolean, label text) returns text language plpgsql as
$$ begin if cond is not true then raise exception 'FALHOU: %', label; end if; return 'ok - ' || label; end $$;
create function public.fails(q text, label text) returns text language plpgsql as
$$ begin
  begin execute q; exception when others then return 'ok - ' || label || ' (' || sqlerrm || ')'; end;
  raise exception 'FALHOU (foi permitido): %', label;
end $$;
grant execute on function public.ok(boolean,text), public.fails(text,text) to anon, authenticated, service_role;

-- Professor (t), aluno (s), administrador (a)
insert into auth.users values
 ('00000000-0000-0000-0000-00000000000a','{"full_name":"Admin"}'),
 ('00000000-0000-0000-0000-00000000000b','{"full_name":"Professora Ana","phone":"+244900000000"}'),
 ('00000000-0000-0000-0000-00000000000c','{"full_name":"Aluno Beto"}');
insert into admins values ('00000000-0000-0000-0000-00000000000a');

\set admin   '{"sub":"00000000-0000-0000-0000-00000000000a","aal":"aal2"}'
\set weak    '{"sub":"00000000-0000-0000-0000-00000000000a","aal":"aal1"}'
\set teacher '{"sub":"00000000-0000-0000-0000-00000000000b"}'
\set student '{"sub":"00000000-0000-0000-0000-00000000000c"}'

set role authenticated;
set request.jwt.claims = :'teacher';
insert into verifications (user_id, role) values (auth.uid(), 'teacher');
insert into products (owner_id,kind,title,price_cents) values (auth.uid(),'course','Excel do zero',1000000)
  returning id as course \gset
insert into courses values (:'course', 60);
insert into modules (course_id,title,position) values (:'course','Início',1) returning id as module \gset
insert into lessons (module_id,title,position) values (:'module','Aula 1',1) returning id as lesson \gset
insert into lesson_contents (lesson_id,video_asset_id) values (:'lesson','video-secreto');
select fails($$update products set status='published'$$, 'professor não publica sem revisão');
select fails(format('select submit_product(%L)', :'course'), 'professor não verificado não submete');
select fails($$insert into admins values (auth.uid())$$, 'ninguém se torna administrador');

set request.jwt.claims = :'weak';
select fails(format('select review_verification(%L,%L,true)','00000000-0000-0000-0000-00000000000b','teacher'), 'admin sem 2.º fator é recusado');
set request.jwt.claims = :'admin';
select review_verification('00000000-0000-0000-0000-00000000000b','teacher',true);
set request.jwt.claims = :'teacher';
select submit_product(:'course');
set request.jwt.claims = :'admin';
select review_product(:'course', true);

set request.jwt.claims = :'student';
select ok((select count(*) from lesson_contents) = 0, 'aluno sem compra não vê o vídeo');
select ok((select count(*) from profile_contacts where user_id <> auth.uid()) = 0, 'telefones dos outros são privados');
select create_order(array[:'course'::uuid]) as ord \gset
select fails(format('select confirm_payment(%L,%L,%L,%s)','x','e0',:'ord',1000000), 'cliente não confirma o próprio pagamento');
select fails(format('insert into entitlements (user_id,product_id) values (auth.uid(),%L)', :'course'), 'cliente não se inscreve sozinho');

reset role; set role service_role;
select ok(confirm_payment('teste','e1',:'ord',5) = 'amount_mismatch', 'valor errado não confirma');
select ok(confirm_payment('teste','e2',:'ord',1000000) = 'paid', 'pagamento correto confirma');
select ok(confirm_payment('teste','e2',:'ord',1000000) = 'duplicate', 'webhook repetido é ignorado');
select ok(confirm_payment('teste','e3',:'ord',1000000) = 'already_paid', 'segundo pagamento não duplica crédito');

reset role; set role authenticated;
set request.jwt.claims = :'student';
select ok((select count(*) from lesson_contents) = 1, 'comprador vê o conteúdo');
select fails(format('select issue_certificate(%L)', :'course'), 'sem certificado antes de concluir');
insert into lesson_progress (user_id,lesson_id) values (auth.uid(), :'lesson');
select issue_certificate(:'course') as code \gset
select ok((select student_name from verify_certificate(:'code')) = 'Aluno Beto', 'certificado validável');

set request.jwt.claims = :'teacher';
select ok((select pending_cents from wallets) = 900000 and (select available_cents from wallets) = 0, 'comissão de 10% e saldo pendente');
select fails($$update wallets set available_cents = 99999999$$, 'saldo não é editável');
insert into bank_accounts (user_id,holder_name,iban) values (auth.uid(),'Ana','AO06000000000000000000000');
reset role; set role service_role;
select ok(release_funds() = 0, 'dinheiro retido 7 dias');
select ok(release_funds(interval '0') = 1, 'libertação após retenção');
select ok(release_funds(interval '0') = 0, 'não liberta duas vezes');
reset role; set role authenticated;
set request.jwt.claims = :'teacher';
select id as acc from bank_accounts \gset
select fails(format('select request_withdrawal(%L,100,gen_random_uuid())', :'acc'), 'conta não verificada não levanta');
set request.jwt.claims = :'admin';
select verify_bank_account(:'acc');
set request.jwt.claims = :'teacher';
select fails(format('select request_withdrawal(%L,900001,gen_random_uuid())', :'acc'), 'não levanta acima do saldo');
select request_withdrawal(:'acc', 900000, '11111111-1111-1111-1111-111111111111') as w \gset
select ok(request_withdrawal(:'acc', 900000, '11111111-1111-1111-1111-111111111111') = :'w', 'pedido repetido não debita duas vezes');
select ok((select available_cents from wallets) = 0, 'saldo debitado uma vez');
set request.jwt.claims = :'admin';
select resolve_withdrawal(:'w', false);
select fails(format('select resolve_withdrawal(%L,true,%L)', :'w', 'ref'), 'pedido tratado não se repete');
set request.jwt.claims = :'teacher';
select ok((select available_cents from wallets) = 900000, 'rejeição devolve o saldo');

reset role;
select fails($$delete from ledger_entries$$, 'livro-razão imutável');
set role anon; set request.jwt.claims = '';
select ok((select count(*) from products) = 1, 'visitante vê o catálogo publicado');
select fails($$select * from wallets$$, 'visitante não vê carteiras');
