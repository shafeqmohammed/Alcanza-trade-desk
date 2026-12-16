-- Alcanza Trade Desk 1.12: Local trade with accounting (GST / VAT invoices, bills, payments, journals, bank accounts,
-- stock adjustments and locations). Run once in Supabase: SQL Editor > New query > paste all > Run. Safe to run again.
-- Needs 12-local-trade.sql first. Invoices and bills reuse the existing "sales" and "purchases" tables (multi-line now).

-- 1. Four new record tables, built like the others (fields live in "data")
do $$
declare t text;
begin
  foreach t in array array['payments','journals','accounts','stock_moves'] loop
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
      grant select, insert, update, delete on public.%1$I to authenticated;
      grant select on public.%1$I to service_role;
    $f$, t);
    begin execute format('alter publication supabase_realtime add table public.%I', t); exception when duplicate_object then null; end;
  end loop;
end $$;

-- 2. Attach files (bills, receipts, proofs) to invoices and payments too
alter table public.attachments drop constraint if exists attachments_entity_check;
alter table public.attachments add constraint attachments_entity_check
  check (entity in ('buyers','suppliers','enquiries','certificates','company','samples','products','shipments','expenses','purchases','stock_items','sales','payments','journals'));

-- 3. Stock locations and an extra expense category (edit them in the app: Settings > Lists & reference data)
insert into public.lookups (list, value, label, sort, meta) values
('warehouse','Main store','Main store',0,'{}'),
('expense_category','Bank charges','Bank charges',11,'{}')
on conflict (list, value) do nothing;

-- 4. Accounting defaults: India GST, INR, financial year from April. Keeps anything already saved.
insert into public.app_settings (key, value) values ('distribution', '{"currency":"INR"}'::jsonb)
on conflict (key) do nothing;
update public.app_settings
   set value = jsonb_build_object('taxMode','GST','fyStart',4,'defaultTax',5,'roundOff',true,'state','Kerala') || value
 where key = 'distribution';
