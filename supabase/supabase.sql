-- Ghép ảnh in: dữ liệu dùng chung cho tiệm
-- Dán toàn bộ vào Supabase > SQL Editor rồi bấm Run (chạy lại nhiều lần cũng không sao).

-- 0. Danh sách nhân viên (email). Chỉ email có trong bảng này mới xem được đơn.
create table if not exists public.staff (
  email text primary key,
  added_at timestamptz not null default now()
);
alter table public.staff enable row level security;
create or replace function public.is_staff() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.staff where lower(email) = lower(coalesce(auth.jwt()->>'email','')))
$$;
insert into public.staff (email) values ('buithien2810@gmail.com') on conflict do nothing;
drop policy if exists "staff list read" on public.staff;
create policy "staff list read" on public.staff for select to authenticated
  using (public.is_staff() or lower(email) = lower(coalesce(auth.jwt()->>'email','')));
drop policy if exists "staff list manage" on public.staff;
create policy "staff list manage" on public.staff for all to authenticated
  using (public.is_staff()) with check (public.is_staff());

-- 1. Đơn hàng
create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  source text not null default 'shop' check (source in ('shop','customer')),
  status text not null default 'new' check (status in ('new','printing','done','cancelled')),
  customer_name text not null default '' check (char_length(customer_name) <= 120),
  phone text not null default '' check (char_length(phone) <= 120),
  note text not null default '' check (char_length(note) <= 2000),
  material text not null default 'glossy',
  total numeric not null default 0,
  layout jsonb not null default '{}'::jsonb,
  files jsonb not null default '[]'::jsonb,
  staff_email text
);
create index if not exists orders_created_at_idx on public.orders (created_at desc);
alter table public.orders enable row level security;
drop policy if exists "customer can create order" on public.orders;
create policy "customer can create order" on public.orders for insert to anon, authenticated
  with check (source = 'customer' and status = 'new');
drop policy if exists "staff full access" on public.orders;
create policy "staff full access" on public.orders for all to authenticated
  using (public.is_staff()) with check (public.is_staff());

-- 2. Cài đặt chung (bảng giá): ai cũng đọc, chỉ nhân viên sửa
create table if not exists public.settings (
  key text primary key,
  value jsonb not null,
  updated_at timestamptz not null default now()
);
alter table public.settings enable row level security;
drop policy if exists "anyone reads settings" on public.settings;
create policy "anyone reads settings" on public.settings for select to anon, authenticated using (true);
drop policy if exists "staff writes settings" on public.settings;
create policy "staff writes settings" on public.settings for all to authenticated
  using (public.is_staff()) with check (public.is_staff());

-- 3. Kho ảnh gốc: riêng tư, tối đa 25 MB/ảnh, chỉ nhận file ảnh
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('photos','photos',false,26214400,array['image/jpeg','image/png','image/webp','image/gif','image/bmp'])
on conflict (id) do update set public=false, file_size_limit=excluded.file_size_limit, allowed_mime_types=excluded.allowed_mime_types;
drop policy if exists "customer uploads photos" on storage.objects;
create policy "customer uploads photos" on storage.objects for insert to anon, authenticated
  with check (bucket_id = 'photos' and (storage.foldername(name))[1] = 'orders');
drop policy if exists "staff manages photos" on storage.objects;
create policy "staff manages photos" on storage.objects for all to authenticated
  using (bucket_id = 'photos' and public.is_staff()) with check (bucket_id = 'photos' and public.is_staff());
