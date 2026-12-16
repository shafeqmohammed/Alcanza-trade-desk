-- Alcanza Trade Desk 1.13.1 (16): expenses need approval (CEO / CFO) before they count in the books.
-- Run once in Supabase: SQL Editor > New query > paste all > Run. Safe to run again.
-- Approvers live in app_settings 'distribution' -> 'approvers' (profile ids). Admins change them in the app:
-- Local trade > Books & reports > Settings > Expense approval.

-- 1. Who may approve
create or replace function public.is_expense_approver() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select (value->'approvers') ? auth.uid()::text from public.app_settings where key = 'distribution'), false)
$$;
grant execute on function public.is_expense_approver() to authenticated;

-- 2. The database enforces it, whatever the app sends
create or replace function public.guard_expense() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  appr boolean := public.is_expense_approver();
  has_flow boolean := coalesce((select jsonb_array_length(value->'approvers') > 0 from public.app_settings where key = 'distribution' and jsonb_typeof(value->'approvers') = 'array'), false);
  keys text[] := array['status','decidedBy','decidedAt','rejectReason','clearedOn'];
begin
  if auth.uid() is null or not has_flow then  -- SQL editor / service role, or no approvers chosen yet
    return case when tg_op = 'DELETE' then old else new end;
  end if;
  if tg_op = 'DELETE' then
    if not appr and coalesce(old.data->>'status','Approved') = 'Approved' then
      raise exception 'Only an expense approver can delete an approved expense' using errcode = '42501';
    end if;
    return old;
  end if;
  if appr then
    if tg_op = 'INSERT' and coalesce(new.data->>'status','') in ('','Pending') then
      new.data := new.data || jsonb_build_object('status','Approved','decidedBy',auth.uid()::text,'decidedAt',now()::text,'rejectReason','');
    end if;
    return new;
  end if;
  -- not an approver
  if tg_op = 'UPDATE' and (new.data - keys) = (old.data - keys)
     and new.data->>'status' is not distinct from old.data->>'status'
     and new.data->>'decidedBy' is not distinct from old.data->>'decidedBy' then
    return new;  -- only ticked "on bank statement"
  end if;
  new.data := new.data || jsonb_build_object('status','Pending','decidedBy','','decidedAt','','rejectReason','');
  return new;
end $$;

drop trigger if exists guard_expense on public.expenses;
create trigger guard_expense before insert or update or delete on public.expenses
  for each row execute function public.guard_expense();

-- 3. CEO and CFO approve (Shafeq and Joel), kept if already chosen
update public.app_settings s
   set value = s.value || jsonb_build_object('approvers', (
         select coalesce(jsonb_agg(p.id::text), '[]'::jsonb) from public.profiles p
          where lower(p.email) in ('shafeq.shafeq.mohammed@gmail.com','cfo@alcanzaglobalexim.com') and p.active))
 where s.key = 'distribution' and not (s.value ? 'approvers');

-- 4. Expenses already entered by someone other than an approver go for approval
update public.expenses e
   set data = e.data || '{"status":"Pending"}'::jsonb
 where coalesce(e.data->>'status','') = ''
   and not coalesce((select (value->'approvers') ? e.created_by::text from public.app_settings where key = 'distribution'), false);
