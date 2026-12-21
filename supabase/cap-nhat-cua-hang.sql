-- Cập nhật cho web cửa hàng mới (kho hàng, đánh giá, tra cứu đơn, trạng thái "Đã giao").
-- Chạy SAU file supabase.sql. Dán toàn bộ vào Supabase > SQL Editor rồi bấm Run.
-- Chạy lại nhiều lần cũng không sao, không xoá dữ liệu cũ.

-- 1. Đơn hàng: thêm trạng thái "Đã giao"
alter table public.orders drop constraint if exists orders_status_check;
alter table public.orders add constraint orders_status_check
  check (status in ('new','printing','done','delivered','cancelled'));

-- 2. Kho hàng: mỗi dòng là một loại hàng (phôi móc khoá, khung theo cỡ, sổ, thiệp...)
create table if not exists public.stock_items (
  id text primary key,
  name text not null default '' check (char_length(name) <= 120),
  qty integer not null default 0,
  low integer not null default 2,
  sort integer not null default 0,
  updated_at timestamptz not null default now()
);
alter table public.stock_items enable row level security;
drop policy if exists "anyone reads stock" on public.stock_items;
create policy "anyone reads stock" on public.stock_items for select to anon, authenticated using (true);
drop policy if exists "staff manages stock" on public.stock_items;
create policy "staff manages stock" on public.stock_items for all to authenticated
  using (public.is_staff()) with check (public.is_staff());

-- Lấy số tồn đã nhập ở web cũ (nếu có)
insert into public.stock_items (id, name, qty, low, sort)
select r->>'id', coalesce(r->>'name',''), coalesce((r->>'qty')::int,0), coalesce((r->>'low')::int,2), (ord-1)::int
from public.settings s, jsonb_array_elements(s.value->'rows') with ordinality as t(r, ord)
where s.key = 'stock' and r ? 'id'
on conflict (id) do nothing;

-- Nhật ký nhập / xuất kho
create table if not exists public.stock_log (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  item_id text not null,
  change integer not null,
  reason text not null default '',
  order_id uuid
);
create index if not exists stock_log_created_idx on public.stock_log (created_at desc);
alter table public.stock_log enable row level security;
drop policy if exists "staff reads stock log" on public.stock_log;
create policy "staff reads stock log" on public.stock_log for all to authenticated
  using (public.is_staff()) with check (public.is_staff());

-- Nhập thêm / chỉnh số tồn (chỉ nhân viên)
create or replace function public.adjust_stock(p_item text, p_change integer, p_reason text default '')
returns integer language plpgsql security definer set search_path = public as $$
declare n integer;
begin
  if not public.is_staff() then raise exception 'not staff'; end if;
  update public.stock_items set qty = qty + p_change, updated_at = now() where id = p_item returning qty into n;
  if n is null then raise exception 'no item'; end if;
  insert into public.stock_log (item_id, change, reason) values (p_item, p_change, left(coalesce(p_reason,''),200));
  return n;
end $$;
grant execute on function public.adjust_stock(text, integer, text) to authenticated;

-- Tự trừ kho khi có đơn (web mới ghi layout.lines[].stock), cộng lại khi huỷ đơn
create or replace function public.order_stock_apply(o public.orders, sign integer, why text)
returns void language plpgsql security definer set search_path = public as $$
declare l jsonb; sid text; q integer;
begin
  if jsonb_typeof(o.layout->'lines') <> 'array' then return; end if;
  for l in select * from jsonb_array_elements(o.layout->'lines') loop
    q := greatest(coalesce((l->>'qty')::int, 1), 0);
    if jsonb_typeof(l->'stock') = 'array' then
      for sid in select jsonb_array_elements_text(l->'stock') loop
        update public.stock_items set qty = qty - sign*q, updated_at = now() where id = sid;
        if found then
          insert into public.stock_log (item_id, change, reason, order_id) values (sid, -sign*q, why, o.id);
        end if;
      end loop;
    end if;
  end loop;
end $$;

create or replace function public.orders_stock_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    if new.status <> 'cancelled' then perform public.order_stock_apply(new, 1, 'Đơn mới'); end if;
  elsif tg_op = 'UPDATE' and new.status is distinct from old.status then
    if new.status = 'cancelled' and old.status <> 'cancelled' then perform public.order_stock_apply(new, -1, 'Huỷ đơn'); end if;
    if old.status = 'cancelled' and new.status <> 'cancelled' then perform public.order_stock_apply(new, 1, 'Mở lại đơn'); end if;
  elsif tg_op = 'DELETE' then
    if old.status in ('new','printing') then perform public.order_stock_apply(old, -1, 'Xoá đơn'); end if;
    return old;
  end if;
  return new;
end $$;
drop trigger if exists orders_stock on public.orders;
create trigger orders_stock after insert or update of status or delete on public.orders
  for each row execute function public.orders_stock_trg();

-- 3. Khách tra cứu đơn bằng số điện thoại (không lộ địa chỉ)
-- So số điện thoại kiểu Hàn: +82 10-1234-5678 và 010-1234-5678 là một số
create or replace function public.kr_phone(p text) returns text language sql immutable as $$
  select case when d ~ '^82[0-9]{9,10}$' then '0'||substr(d,3) else d end
  from (select regexp_replace(coalesce(p,''), '\D', '', 'g') as d) x
$$;
drop function if exists public.track_orders(text);
create or replace function public.track_orders(p_phone text)
returns table (id uuid, created_at timestamptz, status text, total numeric, lines jsonb, ship text, pay text, paid boolean, has_bill boolean)
language sql stable security definer set search_path = public as $$
  select o.id, o.created_at, o.status, o.total,
         coalesce((select jsonb_agg(jsonb_build_object('name', l->>'name', 'qty', l->'qty', 'opts', l->'opts'))
                   from jsonb_array_elements(case when jsonb_typeof(o.layout->'lines')='array' then o.layout->'lines' else '[]'::jsonb end) l), '[]'::jsonb),
         coalesce(o.layout->>'ship',''), coalesce(o.layout->>'pay',''),
         coalesce((o.layout->>'paid')::boolean, false), coalesce(o.layout->>'bill','') <> ''
  from public.orders o
  where length(public.kr_phone(p_phone)) >= 8
    and public.kr_phone(o.phone) = public.kr_phone(p_phone)
  order by o.created_at desc
  limit 20
$$;
grant execute on function public.track_orders(text) to anon, authenticated;

-- 4. Đánh giá của khách
create table if not exists public.reviews (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  product_id text not null default '',
  product_name text not null default '' check (char_length(product_name) <= 200),
  name text not null default '' check (char_length(name) <= 80),
  phone text not null default '' check (char_length(phone) <= 40),
  stars integer not null default 5 check (stars between 1 and 5),
  body text not null default '' check (char_length(body) <= 1500),
  photos jsonb not null default '[]'::jsonb,
  status text not null default 'pending' check (status in ('pending','shown','hidden')),
  featured boolean not null default false,
  reply text not null default '' check (char_length(reply) <= 1500)
);
create index if not exists reviews_created_idx on public.reviews (created_at desc);
alter table public.reviews enable row level security;
drop policy if exists "staff manages reviews" on public.reviews;
create policy "staff manages reviews" on public.reviews for all to authenticated
  using (public.is_staff()) with check (public.is_staff());

-- Đánh giá đã duyệt, không kèm số điện thoại
create or replace function public.public_reviews(p_product text default null)
returns table (id uuid, created_at timestamptz, product_id text, product_name text, name text, stars integer, body text, photos jsonb, featured boolean, reply text)
language sql stable security definer set search_path = public as $$
  select r.id, r.created_at, r.product_id, r.product_name, r.name, r.stars, r.body, r.photos, r.featured, r.reply
  from public.reviews r
  where r.status = 'shown' and (p_product is null or r.product_id = p_product)
  order by r.featured desc, r.created_at desc
  limit 200
$$;
grant execute on function public.public_reviews(text) to anon, authenticated;

-- Khách gửi đánh giá: chỉ khi số điện thoại đã có đơn Xong hoặc Đã giao. Đánh giá chờ tiệm duyệt.
create or replace function public.submit_review(p_phone text, p_name text, p_product text, p_product_name text, p_stars integer, p_body text, p_photos jsonb default '[]'::jsonb)
returns text language plpgsql security definer set search_path = public as $$
declare d text := public.kr_phone(p_phone);
begin
  if length(d) < 8 then return 'bad_phone'; end if;
  if not exists (select 1 from public.orders o where public.kr_phone(o.phone) = d and o.status in ('done','delivered')) then
    return 'no_order';
  end if;
  if (select count(*) from public.reviews r where public.kr_phone(r.phone) = d and r.created_at > now() - interval '1 day') >= 5 then
    return 'too_many';
  end if;
  insert into public.reviews (product_id, product_name, name, phone, stars, body, photos)
  values (left(coalesce(p_product,''),80), left(coalesce(p_product_name,''),200), left(coalesce(p_name,''),80), left(coalesce(p_phone,''),40),
          least(greatest(coalesce(p_stars,5),1),5), left(coalesce(p_body,''),1500),
          case when jsonb_typeof(p_photos)='array' then p_photos else '[]'::jsonb end);
  return 'ok';
end $$;
grant execute on function public.submit_review(text, text, text, text, integer, text, jsonb) to anon, authenticated;

-- 5. Ảnh công khai: ảnh sản phẩm, banner, ảnh khách gửi kèm đánh giá
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('media','media',true,10485760,array['image/jpeg','image/png','image/webp','image/gif'])
on conflict (id) do update set public=true, file_size_limit=excluded.file_size_limit, allowed_mime_types=excluded.allowed_mime_types;
drop policy if exists "customer uploads review photos" on storage.objects;
create policy "customer uploads review photos" on storage.objects for insert to anon, authenticated
  with check (bucket_id = 'media' and (storage.foldername(name))[1] = 'reviews');
drop policy if exists "staff manages media" on storage.objects;
create policy "staff manages media" on storage.objects for all to authenticated
  using (bucket_id = 'media' and public.is_staff()) with check (bucket_id = 'media' and public.is_staff());

-- 6. Chuyển khoản trước: khách gửi ảnh bill, nhân viên xác nhận đã nhận tiền
-- Đơn khách tự đặt không được tự ghi "đã thanh toán"
create or replace function public.orders_clean_pay_trg() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.source = 'customer' and jsonb_typeof(new.layout) = 'object' then
    new.layout := new.layout - 'paid' - 'paidAt' - 'paidBy' - 'bill' - 'billAt' - 'acct';
  end if;
  return new;
end $$;
drop trigger if exists orders_clean_pay on public.orders;
create trigger orders_clean_pay before insert on public.orders
  for each row execute function public.orders_clean_pay_trg();

-- Khách gắn ảnh bill vào đơn của mình (cần đúng mã đơn và số điện thoại)
create or replace function public.attach_bill(p_id uuid, p_phone text, p_path text)
returns text language plpgsql security definer set search_path = public as $$
declare o public.orders;
begin
  if p_path is null or p_path !~ '^orders/[A-Za-z0-9_-]+/[A-Za-z0-9_.-]+$' or p_path like '%..%' then return 'bad_path'; end if;
  select * into o from public.orders where id = p_id;
  if not found or length(public.kr_phone(p_phone)) < 8 or public.kr_phone(o.phone) <> public.kr_phone(p_phone) then return 'not_found'; end if;
  if coalesce((o.layout->>'paid')::boolean, false) then return 'already_paid'; end if;
  update public.orders
     set layout = coalesce(case when jsonb_typeof(layout)='object' then layout end, '{}'::jsonb)
                  || jsonb_build_object('bill', p_path, 'billAt', now())
   where id = p_id;
  return 'ok';
end $$;
grant execute on function public.attach_bill(uuid, text, text) to anon, authenticated;

-- 7. Giữ kín cài đặt riêng của tiệm: khách không đọc được danh sách khách hàng và khoá private_*
drop policy if exists "anyone reads settings" on public.settings;
create policy "anyone reads settings" on public.settings for select to anon, authenticated
  using ((key <> 'customers' and key not like 'private\_%') or public.is_staff());

-- 8. Kho "media" nhận thêm video (mp4, webm, mov) tối đa 50 MB
update storage.buckets
   set file_size_limit = 52428800,
       allowed_mime_types = array['image/jpeg','image/png','image/webp','image/gif','video/mp4','video/webm','video/quicktime']
 where id = 'media';

-- 9. Tài khoản khách đơn giản: ID + mật khẩu (mã hoá), không cần email hay xác minh
create extension if not exists pgcrypto with schema extensions;
create table if not exists public.customer_accounts (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  username text not null unique check (username ~ '^[a-z0-9_.]{3,30}$'),
  pass_hash text not null,
  name text not null default '' check (char_length(name) <= 80),
  phone text not null default '' check (char_length(phone) <= 40),
  addr jsonb not null default '{}'::jsonb,
  fails integer not null default 0,
  locked_until timestamptz
);
alter table public.customer_accounts enable row level security;
create table if not exists public.customer_sessions (
  token_hash text primary key,
  account_id uuid not null references public.customer_accounts(id) on delete cascade,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '180 days'
);
alter table public.customer_sessions enable row level security;
-- Không mở bảng nào cho khách đọc trực tiếp: mọi thao tác đi qua các hàm dưới

create or replace function public.acct_new_session(p_acct uuid) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare t text := encode(extensions.gen_random_bytes(24), 'hex');
begin
  delete from public.customer_sessions where expires_at < now();
  insert into public.customer_sessions (token_hash, account_id) values (encode(extensions.digest(t, 'sha256'), 'hex'), p_acct);
  return t;
end $$;
revoke all on function public.acct_new_session(uuid) from public, anon, authenticated;

create or replace function public.acct_of(p_token text) returns uuid
language sql stable security definer set search_path = public, extensions as $$
  select account_id from public.customer_sessions
   where token_hash = encode(extensions.digest(coalesce(p_token,''), 'sha256'), 'hex') and expires_at > now()
$$;
revoke all on function public.acct_of(text) from public, anon, authenticated;

create or replace function public.acct_register(p_user text, p_pass text, p_name text default '', p_phone text default '')
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare u text := lower(trim(coalesce(p_user,''))); a public.customer_accounts;
begin
  if u !~ '^[a-z0-9_.]{3,30}$' then return jsonb_build_object('error','bad_user'); end if;
  if char_length(coalesce(p_pass,'')) < 6 or char_length(p_pass) > 72 then return jsonb_build_object('error','bad_pass'); end if;
  if exists (select 1 from public.customer_accounts where username = u) then return jsonb_build_object('error','taken'); end if;
  insert into public.customer_accounts (username, pass_hash, name, phone)
  values (u, extensions.crypt(p_pass, extensions.gen_salt('bf', 10)), left(coalesce(p_name,''),80), left(coalesce(p_phone,''),40))
  returning * into a;
  return jsonb_build_object('token', public.acct_new_session(a.id), 'user', a.username, 'name', a.name, 'phone', a.phone, 'addr', a.addr);
end $$;
grant execute on function public.acct_register(text, text, text, text) to anon, authenticated;

create or replace function public.acct_login(p_user text, p_pass text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare a public.customer_accounts;
begin
  select * into a from public.customer_accounts where username = lower(trim(coalesce(p_user,'')));
  if not found then return jsonb_build_object('error','wrong'); end if;
  if a.locked_until is not null and a.locked_until > now() then return jsonb_build_object('error','locked'); end if;
  if a.pass_hash <> extensions.crypt(coalesce(p_pass,''), a.pass_hash) then
    update public.customer_accounts
       set locked_until = case when fails + 1 >= 8 then now() + interval '15 minutes' end,
           fails = case when fails + 1 >= 8 then 0 else fails + 1 end
     where id = a.id;
    return jsonb_build_object('error','wrong');
  end if;
  update public.customer_accounts set fails = 0, locked_until = null where id = a.id;
  return jsonb_build_object('token', public.acct_new_session(a.id), 'user', a.username, 'name', a.name, 'phone', a.phone, 'addr', a.addr);
end $$;
grant execute on function public.acct_login(text, text) to anon, authenticated;

create or replace function public.acct_me(p_token text)
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('user', username, 'name', name, 'phone', phone, 'addr', addr)
    from public.customer_accounts where id = public.acct_of(p_token)
$$;
grant execute on function public.acct_me(text) to anon, authenticated;

create or replace function public.acct_update(p_token text, p_name text, p_phone text, p_addr jsonb)
returns text language plpgsql security definer set search_path = public as $$
declare a uuid := public.acct_of(p_token);
begin
  if a is null then return 'no_session'; end if;
  update public.customer_accounts set name = left(coalesce(p_name,''),80), phone = left(coalesce(p_phone,''),40),
    addr = case when jsonb_typeof(p_addr)='object' then p_addr else '{}'::jsonb end where id = a;
  return 'ok';
end $$;
grant execute on function public.acct_update(text, text, text, jsonb) to anon, authenticated;

create or replace function public.acct_change_pass(p_token text, p_old text, p_new text)
returns text language plpgsql security definer set search_path = public, extensions as $$
declare a public.customer_accounts;
begin
  select * into a from public.customer_accounts where id = public.acct_of(p_token);
  if not found then return 'no_session'; end if;
  if a.pass_hash <> extensions.crypt(coalesce(p_old,''), a.pass_hash) then return 'wrong'; end if;
  if char_length(coalesce(p_new,'')) < 6 or char_length(p_new) > 72 then return 'bad_pass'; end if;
  update public.customer_accounts set pass_hash = extensions.crypt(p_new, extensions.gen_salt('bf', 10)) where id = a.id;
  return 'ok';
end $$;
grant execute on function public.acct_change_pass(text, text, text) to anon, authenticated;

create or replace function public.acct_logout(p_token text) returns void
language sql security definer set search_path = public, extensions as $$
  delete from public.customer_sessions where token_hash = encode(extensions.digest(coalesce(p_token,''), 'sha256'), 'hex')
$$;
grant execute on function public.acct_logout(text) to anon, authenticated;

-- Gắn đơn vừa đặt vào tài khoản (chỉ đơn mới tạo trong 30 phút, chưa gắn tài khoản nào)
create or replace function public.acct_link_order(p_token text, p_order uuid)
returns text language plpgsql security definer set search_path = public as $$
declare a uuid := public.acct_of(p_token);
begin
  if a is null then return 'no_session'; end if;
  update public.orders set layout = coalesce(case when jsonb_typeof(layout)='object' then layout end,'{}'::jsonb) || jsonb_build_object('acct', a::text)
   where id = p_order and source = 'customer' and created_at > now() - interval '30 minutes' and coalesce(layout->>'acct','') = '';
  return case when found then 'ok' else 'no' end;
end $$;
grant execute on function public.acct_link_order(text, uuid) to anon, authenticated;

-- Đơn của tài khoản: đơn đã gắn, hoặc đơn cùng số điện thoại của tài khoản
create or replace function public.acct_orders(p_token text)
returns table (id uuid, created_at timestamptz, status text, total numeric, lines jsonb, ship text, pay text, paid boolean, has_bill boolean)
language sql stable security definer set search_path = public as $$
  select o.id, o.created_at, o.status, o.total,
         coalesce((select jsonb_agg(jsonb_build_object('name', l->>'name', 'qty', l->'qty', 'opts', l->'opts'))
                   from jsonb_array_elements(case when jsonb_typeof(o.layout->'lines')='array' then o.layout->'lines' else '[]'::jsonb end) l), '[]'::jsonb),
         coalesce(o.layout->>'ship',''), coalesce(o.layout->>'pay',''),
         coalesce((o.layout->>'paid')::boolean, false), coalesce(o.layout->>'bill','') <> ''
    from public.orders o, public.customer_accounts c
   where c.id = public.acct_of(p_token)
     and (o.layout->>'acct' = c.id::text or (length(public.kr_phone(c.phone)) >= 8 and public.kr_phone(o.phone) = public.kr_phone(c.phone)))
   order by o.created_at desc limit 50
$$;
grant execute on function public.acct_orders(text) to anon, authenticated;

-- Nhân viên xem danh sách tài khoản (không có mật khẩu) và đặt lại mật khẩu khi khách quên
create or replace function public.staff_accounts()
returns table (id uuid, created_at timestamptz, username text, name text, phone text)
language sql stable security definer set search_path = public as $$
  select id, created_at, username, name, phone from public.customer_accounts where public.is_staff() order by created_at desc
$$;
grant execute on function public.staff_accounts() to authenticated;
create or replace function public.staff_reset_pass(p_id uuid, p_new text)
returns text language plpgsql security definer set search_path = public, extensions as $$
begin
  if not public.is_staff() then return 'denied'; end if;
  if char_length(coalesce(p_new,'')) < 6 then return 'bad_pass'; end if;
  update public.customer_accounts set pass_hash = extensions.crypt(p_new, extensions.gen_salt('bf', 10)), fails = 0, locked_until = null where id = p_id;
  delete from public.customer_sessions where account_id = p_id;
  return 'ok';
end $$;
grant execute on function public.staff_reset_pass(uuid, text) to authenticated;
create or replace function public.staff_delete_account(p_id uuid)
returns text language plpgsql security definer set search_path = public as $$
begin
  if not public.is_staff() then return 'denied'; end if;
  delete from public.customer_accounts where id = p_id;
  return 'ok';
end $$;
grant execute on function public.staff_delete_account(uuid) to authenticated;

-- 10. Tra cứu đơn và viết đánh giá chỉ dành cho khách đã đăng nhập tài khoản
alter table public.reviews add column if not exists account_id uuid;
create or replace function public.acct_submit_review(p_token text, p_product text, p_product_name text, p_stars integer, p_body text, p_photos jsonb default '[]'::jsonb)
returns text language plpgsql security definer set search_path = public as $$
declare c public.customer_accounts;
begin
  select * into c from public.customer_accounts where id = public.acct_of(p_token);
  if not found then return 'no_session'; end if;
  if not exists (select 1 from public.orders o where o.status <> 'cancelled'
                  and (o.layout->>'acct' = c.id::text or (length(public.kr_phone(c.phone)) >= 8 and public.kr_phone(o.phone) = public.kr_phone(c.phone)))) then
    return 'no_order';
  end if;
  if (select count(*) from public.reviews r where r.account_id = c.id and r.created_at > now() - interval '1 day') >= 5 then
    return 'too_many';
  end if;
  insert into public.reviews (product_id, product_name, name, phone, stars, body, photos, account_id)
  values (left(coalesce(p_product,''),80), left(coalesce(p_product_name,''),200), left(coalesce(nullif(c.name,''), c.username),80), left(c.phone,40),
          least(greatest(coalesce(p_stars,5),1),5), left(coalesce(p_body,''),1500),
          case when jsonb_typeof(p_photos)='array' then p_photos else '[]'::jsonb end, c.id);
  return 'ok';
end $$;
grant execute on function public.acct_submit_review(text, text, text, integer, text, jsonb) to anon, authenticated;
-- Khách chưa đăng nhập không tra cứu đơn theo số điện thoại hay gửi đánh giá được nữa
revoke execute on function public.track_orders(text) from public, anon, authenticated;
revoke execute on function public.submit_review(text, text, text, text, integer, text, jsonb) from public, anon, authenticated;

-- 11. Khách phải đăng nhập mới đặt được đơn: đơn khách gửi kèm mã phiên, máy chủ kiểm tra rồi gắn đơn vào tài khoản
create or replace function public.orders_clean_pay_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare a uuid;
begin
  if new.source = 'customer' and not public.is_staff() then
    if jsonb_typeof(new.layout) <> 'object' then raise exception 'login_required'; end if;
    a := public.acct_of(new.layout->>'acctToken');
    if a is null then raise exception 'login_required'; end if;
    new.layout := (new.layout - 'paid' - 'paidAt' - 'paidBy' - 'bill' - 'billAt' - 'acct' - 'acctToken')
                  || jsonb_build_object('acct', a);
  end if;
  return new;
end $$;

-- 12. Đơn khách phải đủ thông tin: tên, số điện thoại, cách nhận, cách thanh toán, và địa chỉ khi gửi 택배
create or replace function public.orders_require_info_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.source = 'customer' and not public.is_staff() then
    if length(trim(coalesce(new.customer_name,''))) < 1
       or length(regexp_replace(coalesce(new.phone,''), '\D', '', 'g')) < 9
       or coalesce(new.layout->>'ship','') not in ('pickup','main','island')
       or coalesce(new.layout->>'pay','') not in ('bank','cod')
       or (new.layout->>'ship' <> 'pickup' and (length(trim(coalesce(new.layout->>'addr1',''))) < 5
                                               or length(trim(coalesce(new.layout->>'addr2',''))) < 1)) then
      raise exception 'missing_info';
    end if;
  end if;
  return new;
end $$;
drop trigger if exists orders_require_info on public.orders;
create trigger orders_require_info before insert on public.orders
  for each row execute function public.orders_require_info_trg();
