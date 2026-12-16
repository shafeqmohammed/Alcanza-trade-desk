-- Alcanza Trade Desk 1.12: daily market study with suggestions.
-- Run once in Supabase: SQL Editor > New query > paste all > Run. Safe to run again.
-- Needs the "market-study" Edge Function (supabase/functions/market-study/index.ts) to be deployed first.

-- 1. Let the server-side function read prices, products and enquiries and write the daily study.
grant usage on schema public to service_role;
grant select on public.products, public.enquiries, public.news_items, public.market_rates, public.lookups, public.app_settings to service_role;
grant select, insert, update, delete on public.studies to service_role;

-- 2. Study settings (admins can change them later). kgPerNut turns coconut prices per nut into per kg.
insert into public.app_settings (key, value) values
  ('study', '{"exportWindowPct": 15, "moveAlertPct": 5, "kgPerNut": 0.52}'::jsonb)
on conflict (key) do nothing;

-- 3. Run the study every day at 11:50 India time (06:20 UTC), after the Dubai price run.
create extension if not exists pg_net;
create extension if not exists pg_cron;
do $$ begin perform cron.unschedule('alcanza-market-study'); exception when others then null; end $$;
select cron.schedule('alcanza-market-study', '20 6 * * *', $cron$
  select net.http_post(
    url := 'https://tithqmtsyfbqjdqffzvi.supabase.co/functions/v1/market-study',
    headers := '{"Content-Type":"application/json","x-region":"ap-south-1"}'::jsonb,
    body := '{"trigger":"cron"}'::jsonb,
    timeout_milliseconds := 150000);
$cron$);

-- 4. Write today's study now
select net.http_post(
  url := 'https://tithqmtsyfbqjdqffzvi.supabase.co/functions/v1/market-study',
  headers := '{"Content-Type":"application/json","x-region":"ap-south-1"}'::jsonb,
  body := '{"trigger":"setup-1.12"}'::jsonb,
  timeout_milliseconds := 150000);
