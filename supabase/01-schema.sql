-- Alcanza Trade Desk: Supabase database setup
-- Run once in Supabase: SQL Editor > New query > paste all > Run.

-- 1. Staff profiles (one row per login, created automatically)
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text,
  email text,
  role text not null default 'staff' check (role in ('admin','staff')),
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, email, full_name)
  values (new.id, new.email, coalesce(new.raw_user_meta_data->>'full_name', split_part(new.email,'@',1)))
  on conflict (id) do nothing;
  return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

create or replace function public.is_staff() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and active);
$$;

alter table public.profiles enable row level security;
drop policy if exists "staff read profiles" on public.profiles;
create policy "staff read profiles" on public.profiles for select using (public.is_staff());
drop policy if exists "edit own name" on public.profiles;
create policy "edit own name" on public.profiles for update using (id = auth.uid()) with check (id = auth.uid());

-- 2. Trade records: one table per section; fields live in "data" (JSON) so the app can grow without migrations.
--    created_by / updated_by record which employee added and last changed each row.
create or replace function public.touch_row() returns trigger
language plpgsql set search_path = public as $$
begin
  new.updated_at := now();
  new.updated_by := auth.uid();
  if tg_op = 'INSERT' then
    new.created_by := coalesce(auth.uid(), new.created_by);
    new.created_at := coalesce(new.created_at, now());
  else
    new.created_by := old.created_by;
    new.created_at := old.created_at;
  end if;
  return new;
end $$;

do $$
declare t text;
begin
  foreach t in array array['buyers','suppliers','products','enquiries','followups','sourcing','studies'] loop
    execute format($f$
      create table if not exists public.%1$I (
        id text primary key default gen_random_uuid()::text,
        data jsonb not null default '{}'::jsonb,
        created_by uuid references public.profiles(id),
        updated_by uuid references public.profiles(id),
        created_at timestamptz not null default now(),
        updated_at timestamptz not null default now()
      );
      alter table public.%1$I enable row level security;
      drop policy if exists "staff all" on public.%1$I;
      create policy "staff all" on public.%1$I for all using (public.is_staff()) with check (public.is_staff());
      drop trigger if exists touch on public.%1$I;
      create trigger touch before insert or update on public.%1$I for each row execute function public.touch_row();
    $f$, t);
  end loop;
end $$;

-- 3. Website enquiries: the public quote form can ONLY insert; only staff can read.
create table if not exists public.web_enquiries (
  id bigint generated always as identity primary key,
  name text not null check (char_length(name) between 1 and 120),
  company text check (char_length(company) <= 160),
  country text check (char_length(country) <= 80),
  email text check (char_length(email) <= 160),
  phone text check (char_length(phone) <= 40),
  product text check (char_length(product) <= 160),
  quantity text check (char_length(quantity) <= 80),
  incoterm text check (char_length(incoterm) <= 20),
  port text check (char_length(port) <= 120),
  message text check (char_length(message) <= 4000),
  page text check (char_length(page) <= 200),
  status text not null default 'new' check (status in ('new','converted','dismissed')),
  converted_enquiry text,
  handled_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  constraint has_contact check (coalesce(email,'') <> '' or coalesce(phone,'') <> '')
);
alter table public.web_enquiries enable row level security;
drop policy if exists "public can submit" on public.web_enquiries;
create policy "public can submit" on public.web_enquiries for insert to anon, authenticated
  with check (status = 'new' and converted_enquiry is null and handled_by is null);
drop policy if exists "staff read" on public.web_enquiries;
create policy "staff read" on public.web_enquiries for select using (public.is_staff());
drop policy if exists "staff update" on public.web_enquiries;
create policy "staff update" on public.web_enquiries for update using (public.is_staff()) with check (public.is_staff());
-- the public role may insert rows but never read them back
revoke select on public.web_enquiries from anon;

-- 4. Live updates for the app
do $$
declare t text;
begin
  foreach t in array array['buyers','suppliers','products','enquiries','followups','sourcing','studies','web_enquiries','profiles'] loop
    begin
      execute format('alter publication supabase_realtime add table public.%I', t);
    exception when duplicate_object then null;
    end;
  end loop;
end $$;

-- 5. API permissions (newer Supabase projects don't grant these automatically)
grant usage on schema public to anon, authenticated;
grant select, insert, update, delete on public.buyers, public.suppliers, public.products, public.enquiries, public.followups, public.sourcing, public.studies to authenticated;
grant select on public.profiles to authenticated;
grant update (full_name) on public.profiles to authenticated;
grant insert on public.web_enquiries to anon, authenticated;
grant select, update on public.web_enquiries to authenticated;
grant usage on sequence public.web_enquiries_id_seq to anon, authenticated;
revoke execute on function public.handle_new_user() from public, anon, authenticated;
revoke execute on function public.is_staff() from public, anon;
grant execute on function public.is_staff() to authenticated;

-- 6. Users created before this script ran get a profile too
insert into public.profiles (id, email, full_name)
select u.id, u.email, coalesce(u.raw_user_meta_data->>'full_name', split_part(u.email,'@',1)) from auth.users u
on conflict (id) do nothing;
