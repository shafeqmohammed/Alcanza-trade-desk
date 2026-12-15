-- Alcanza Trade Desk 1.11: daily India and Dubai market prices.
-- Run once in Supabase: SQL Editor > New query > paste all > Run. Safe to run again.
-- Needs the updated "daily-feed" Edge Function (supabase/functions/daily-feed/index.ts) to be deployed first.

-- 1. Products to watch. The function already knows these; listing them here shows them in Lists & reference data,
--    where admins can rename, reorder or switch any of them off.
insert into public.lookups (list, value, label, sort, meta) values
  ('price_watch', 'Black pepper', 'Black pepper',          1, '{"sb":"pepper"}'),
  ('price_watch', 'Dry Chillies', 'Dry red chilli',        2, '{"sb":"chill"}'),
  ('price_watch', 'Coconut',      'Coconut (semi-husked)', 3, '{"ae":"coconut"}'),
  ('price_watch', 'Cashewnuts',   'Cashew',                4, '{}'),
  ('price_watch', 'Onion',        'Onion',                 5, '{"ae":"onion|shallot"}'),
  ('price_watch', 'Garlic',       'Garlic',                9, '{"ae":"garlic"}')
on conflict (list, value) do update set label = excluded.label, sort = excluded.sort, meta = public.lookups.meta || excluded.meta, active = true;

-- 2. Run the fetch from Mumbai (x-region: ap-south-1) so Indian government sites (Agmarknet, Spices Board) answer.
--    06:30 India time for India prices, and again at 10:00 Dubai time once the Al Aweer market rates are out.
create extension if not exists pg_net;
create extension if not exists pg_cron;
do $$ begin perform cron.unschedule('alcanza-daily-feed'); exception when others then null; end $$;
do $$ begin perform cron.unschedule('alcanza-daily-feed-dubai'); exception when others then null; end $$;
select cron.schedule('alcanza-daily-feed', '0 1 * * *', $cron$
  select net.http_post(
    url := 'https://tithqmtsyfbqjdqffzvi.supabase.co/functions/v1/daily-feed',
    headers := '{"Content-Type":"application/json","x-region":"ap-south-1"}'::jsonb,
    body := '{"trigger":"cron"}'::jsonb,
    timeout_milliseconds := 150000);
$cron$);
select cron.schedule('alcanza-daily-feed-dubai', '0 6 * * *', $cron$
  select net.http_post(
    url := 'https://tithqmtsyfbqjdqffzvi.supabase.co/functions/v1/daily-feed',
    headers := '{"Content-Type":"application/json","x-region":"ap-south-1"}'::jsonb,
    body := '{"trigger":"cron-dubai"}'::jsonb,
    timeout_milliseconds := 150000);
$cron$);

-- 3. Fetch once right now
select net.http_post(
  url := 'https://tithqmtsyfbqjdqffzvi.supabase.co/functions/v1/daily-feed',
  headers := '{"Content-Type":"application/json","x-region":"ap-south-1"}'::jsonb,
  body := '{"trigger":"setup-1.11"}'::jsonb,
  timeout_milliseconds := 150000);
