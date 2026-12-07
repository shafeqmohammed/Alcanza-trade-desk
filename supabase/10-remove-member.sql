-- Alcanza Trade Desk 1.8.1: admins can remove a team member (and restore them later).
-- Run once in Supabase > SQL Editor. Safe to run again.
--
-- What "Remove" does:
--   * the person loses access straight away (profile set to no access, signed out everywhere)
--   * their login is blocked, so emailed codes and passwords stop working
--   * any open invite for their email is cancelled
--   * everything they added stays in the desk, still credited to their name
-- "Restore" undoes all of this.

alter table public.profiles add column if not exists removed_at timestamptz;

create or replace function public.remove_member(uid uuid) returns void
language plpgsql security definer set search_path = public, auth as $$
declare em text;
begin
  if not public.is_admin() then raise exception 'Only an admin can remove team members'; end if;
  if uid = auth.uid() then raise exception 'You cannot remove yourself'; end if;
  select email into em from public.profiles where id = uid;
  if em is null then raise exception 'Team member not found'; end if;
  -- guard_profile still enforces "keep at least one active admin"
  update public.profiles set active = false, removed_at = now() where id = uid;
  update auth.users set banned_until = '2999-12-31 00:00:00+00' where id = uid;
  delete from auth.sessions where user_id = uid;
  delete from public.invites where lower(email) = lower(em) and accepted_at is null;
end $$;

create or replace function public.restore_member(uid uuid) returns void
language plpgsql security definer set search_path = public, auth as $$
begin
  if not public.is_admin() then raise exception 'Only an admin can restore team members'; end if;
  update public.profiles set active = true, removed_at = null where id = uid;
  update auth.users set banned_until = null where id = uid;
end $$;

revoke execute on function public.remove_member(uuid) from public, anon;
revoke execute on function public.restore_member(uuid) from public, anon;
grant execute on function public.remove_member(uuid) to authenticated;
grant execute on function public.restore_member(uuid) to authenticated;
