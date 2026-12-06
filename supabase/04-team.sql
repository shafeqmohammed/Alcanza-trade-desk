-- Alcanza Trade Desk: team, roles and invitations
-- Run once in Supabase: SQL Editor > New query > paste all > Run. Safe to run again.

-- 1. More details on each team member
alter table public.profiles add column if not exists designation text;
alter table public.profiles add column if not exists phone text;
alter table public.profiles add column if not exists whatsapp text;
alter table public.profiles add column if not exists department text;
alter table public.profiles add column if not exists location text;
alter table public.profiles add column if not exists bio text;
alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles add constraint profiles_role_check check (role in ('admin','manager','staff'));

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and active and role = 'admin');
$$;
revoke execute on function public.is_admin() from public, anon;
grant execute on function public.is_admin() to authenticated;

-- 2. Invitations (only admins can see or create them)
create table if not exists public.invites (
  token uuid primary key default gen_random_uuid(),
  email text not null check (position('@' in email) > 1),
  full_name text not null,
  role text not null default 'staff' check (role in ('admin','manager','staff')),
  designation text,
  phone text,
  invited_by uuid references public.profiles(id) default auth.uid(),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '14 days',
  accepted_at timestamptz,
  accepted_by uuid references public.profiles(id)
);
create unique index if not exists invites_open_email on public.invites (lower(email)) where accepted_at is null;
alter table public.invites enable row level security;
drop policy if exists "admins manage invites" on public.invites;
create policy "admins manage invites" on public.invites for all using (public.is_admin()) with check (public.is_admin());
grant select, insert, update, delete on public.invites to authenticated;

-- What the join screen may know about an invite: only with the secret token, and nothing else.
create or replace function public.invite_info(t uuid) returns table(email text, full_name text, valid boolean)
language sql stable security definer set search_path = public as $$
  select i.email, i.full_name, (i.accepted_at is null and i.expires_at > now())
  from public.invites i where i.token = t;
$$;
revoke execute on function public.invite_info(uuid) from public;
grant execute on function public.invite_info(uuid) to anon, authenticated;

-- 3. New logins: active ONLY when an admin invited that email. Anyone else who signs up gets no access.
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare inv public.invites;
begin
  select * into inv from public.invites
   where lower(email) = lower(new.email) and accepted_at is null and expires_at > now()
   order by created_at desc limit 1;
  insert into public.profiles (id, email, full_name, role, designation, phone, active)
  values (new.id, new.email,
          coalesce(inv.full_name, new.raw_user_meta_data->>'full_name', split_part(new.email,'@',1)),
          coalesce(inv.role, 'staff'), inv.designation, inv.phone, inv.token is not null)
  on conflict (id) do nothing;
  if inv.token is not null then
    update public.invites set accepted_at = now(), accepted_by = new.id where token = inv.token;
  end if;
  return new;
end $$;
revoke execute on function public.handle_new_user() from public, anon, authenticated;

-- 4. Who may change what on a profile
drop policy if exists "edit own name" on public.profiles;
drop policy if exists "edit own profile" on public.profiles;
create policy "edit own profile" on public.profiles for update using (id = auth.uid()) with check (id = auth.uid());
drop policy if exists "admins edit team" on public.profiles;
create policy "admins edit team" on public.profiles for update using (public.is_admin()) with check (public.is_admin());
revoke update on public.profiles from authenticated;
grant update (full_name, designation, phone, whatsapp, department, location, bio, role, active) on public.profiles to authenticated;

create or replace function public.guard_profile() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if (new.role is distinct from old.role or new.active is distinct from old.active) and not public.is_admin() then
    raise exception 'Only an admin can change roles or access';
  end if;
  if old.role = 'admin' and old.active and (new.role <> 'admin' or not new.active)
     and (select count(*) from public.profiles where role = 'admin' and active and id <> old.id) = 0 then
    raise exception 'Keep at least one active admin';
  end if;
  return new;
end $$;
revoke execute on function public.guard_profile() from public, anon, authenticated;
drop trigger if exists guard_profile on public.profiles;
create trigger guard_profile before update on public.profiles for each row execute function public.guard_profile();

-- 5. Shafeq is the application admin
update public.profiles set role = 'admin', active = true
 where lower(email) = 'shafeq.shafeq.mohammed@gmail.com';

-- 6. Live updates for the team list
do $$ begin
  alter publication supabase_realtime add table public.invites;
exception when duplicate_object then null; end $$;
