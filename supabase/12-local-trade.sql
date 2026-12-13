-- Alcanza Trade Desk 1.10: Local trade (buy and sell to shops and supermarkets): stock items, purchases (stock in),
-- sales, shops and daily expenses. Run once in Supabase: SQL Editor > New query > paste all > Run. Safe to run again.
-- Needs 01, 05 and 09 first (11 too, for the attachments list below).

-- 1. Five record tables, built like the others (fields live in "data")
do $$
declare t text;
begin
  foreach t in array array['stock_items','purchases','sales','shops','expenses'] loop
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

-- 2. Receipt photos on expenses, bills on purchases, product photos on stock items
alter table public.attachments drop constraint if exists attachments_entity_check;
alter table public.attachments add constraint attachments_entity_check
  check (entity in ('buyers','suppliers','enquiries','certificates','company','samples','products','shipments','expenses','purchases','stock_items'));

-- 3. Choices (edit them in the app: Settings > Lists & reference data)
insert into public.lookups (list, value, label, sort, meta) values
('expense_category','Fuel','Fuel',0,'{}'),('expense_category','Vehicle repair','Vehicle repair',1,'{}'),('expense_category','Salaries','Salaries',2,'{}'),
('expense_category','Loading / labour','Loading / labour',3,'{}'),('expense_category','Rent','Rent',4,'{}'),('expense_category','Packing material','Packing material',5,'{}'),
('expense_category','Phone / internet','Phone / internet',6,'{}'),('expense_category','Utilities','Utilities',7,'{}'),('expense_category','Food / tea','Food / tea',8,'{}'),
('expense_category','Marketing','Marketing',9,'{}'),('expense_category','Licence / fees','Licence / fees',10,'{}'),('expense_category','Other','Other',11,'{}'),
('shop_type','Grocery / shop','Grocery / shop',0,'{}'),('shop_type','Supermarket','Supermarket',1,'{}'),('shop_type','Hypermarket','Hypermarket',2,'{}'),
('shop_type','Restaurant / hotel','Restaurant / hotel',3,'{}'),('shop_type','Wholesaler','Wholesaler',4,'{}'),('shop_type','Other','Other',5,'{}')
on conflict (list, value) do nothing;

-- 4. Currency for local trade (change 'AED' to 'INR' if you trade in India)
insert into public.app_settings (key, value) values ('distribution', '{"currency": "AED"}'::jsonb)
on conflict (key) do nothing;
