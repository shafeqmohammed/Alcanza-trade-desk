-- Alcanza Trade Desk: daily auto-fetched rates, market prices, news and suggestions
-- Run once in Supabase: SQL Editor > New query > paste all > Run. Safe to run again.
-- Needs 05-dynamic.sql first. The "daily-feed" Edge Function fills these tables every morning.

do $$ begin if to_regclass('public.lookups') is null then raise exception 'Run 05-dynamic.sql first, then run this file again.'; end if; end $$;

-- 1. What gets fetched each day
create table if not exists public.market_rates (
  day date not null,
  kind text not null check (kind in ('fx','price')),
  key text not null,
  label text,
  value numeric,
  unit text,
  meta jsonb not null default '{}'::jsonb,
  source text,
  url text,
  fetched_at timestamptz not null default now(),
  primary key (day, kind, key)
);
create table if not exists public.news_items (
  id text primary key,
  day date not null,
  title text not null,
  link text,
  source text,
  topic text,
  published_at timestamptz,
  fetched_at timestamptz not null default now()
);
create table if not exists public.insights (
  id uuid primary key default gen_random_uuid(),
  day date not null,
  kind text not null,
  ref text not null default '',
  title text not null,
  body text,
  link text,
  severity text not null default 'info' check (severity in ('info','good','warn','bad')),
  done_by uuid references public.profiles(id),
  done_at timestamptz,
  created_at timestamptz not null default now(),
  unique (day, kind, ref)
);
create table if not exists public.feed_runs (
  id bigint generated always as identity primary key,
  started_at timestamptz not null default now(),
  finished_at timestamptz,
  ok boolean,
  report jsonb not null default '{}'::jsonb
);
create index if not exists market_rates_key_day on public.market_rates (kind, key, day desc);
create index if not exists news_items_day on public.news_items (day desc);
create index if not exists insights_day on public.insights (day desc);

-- 2. Staff can read everything; staff can tick a suggestion as done. Only the Edge Function writes the rest.
alter table public.market_rates enable row level security;
alter table public.news_items enable row level security;
alter table public.insights enable row level security;
alter table public.feed_runs enable row level security;
drop policy if exists "staff read rates" on public.market_rates;
create policy "staff read rates" on public.market_rates for select using (public.is_staff());
drop policy if exists "staff read news" on public.news_items;
create policy "staff read news" on public.news_items for select using (public.is_staff());
drop policy if exists "staff read insights" on public.insights;
create policy "staff read insights" on public.insights for select using (public.is_staff());
drop policy if exists "staff tick insights" on public.insights;
create policy "staff tick insights" on public.insights for update using (public.is_staff()) with check (public.is_staff());
drop policy if exists "staff read runs" on public.feed_runs;
create policy "staff read runs" on public.feed_runs for select using (public.is_staff());
grant select on public.market_rates, public.news_items, public.insights, public.feed_runs to authenticated;
revoke update on public.insights from authenticated;
grant update (done_by, done_at) on public.insights to authenticated;

do $$ begin alter publication supabase_realtime add table public.insights; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.market_rates; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.news_items; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.feed_runs; exception when duplicate_object then null; end $$;

-- 3. What to watch (edit these in the app: Settings & team > Lists & reference data)
insert into public.lookups (list, value, label, sort, meta) values
('price_watch','Dry Chillies','Dry red chilli',0,'{"commodity":"Dry Chillies"}'),
('price_watch','Black pepper','Black pepper',1,'{"commodity":"Black pepper"}'),
('price_watch','Turmeric','Turmeric',2,'{"commodity":"Turmeric"}'),
('price_watch','Cardamoms','Cardamom',3,'{"commodity":"Cardamoms"}'),
('price_watch','Ginger(Dry)','Dry ginger',4,'{"commodity":"Ginger(Dry)"}'),
('price_watch','Copra','Copra',5,'{"commodity":"Copra"}'),
('price_watch','Cashewnuts','Cashew',6,'{"commodity":"Cashewnuts"}'),
('news_feed','BusinessLine agri-business','BusinessLine agri-business',0,'{"url":"https://www.thehindubusinessline.com/economy/agri-business/feeder/default.rss"}'),
('news_feed','BusinessLine commodities','BusinessLine commodities',1,'{"url":"https://www.thehindubusinessline.com/markets/commodities/feeder/default.rss"}'),
('news_feed','Economic Times foreign trade','Economic Times foreign trade',2,'{"url":"https://economictimes.indiatimes.com/news/economy/foreign-trade/rssfeeds/1200949414.cms"}'),
('news_feed','Economic Times agriculture','Economic Times agriculture',3,'{"url":"https://economictimes.indiatimes.com/news/economy/agriculture/rssfeeds/1202099874.cms"}'),
('news_feed','PIB press releases','PIB press releases',4,'{"url":"https://pib.gov.in/RssMain.aspx?ModId=6&Lang=1&Regid=3"}')
on conflict (list, value) do nothing;
insert into public.lookups (list, value, label, sort)
select 'news_keyword', k, k, n from unnest(array['chilli','chili','pepper','spice','cardamom','turmeric','ginger','cashew','coconut','coir','copra','shrimp','seafood','export','import','DGFT','APEDA','Spices Board','RoDTEP','freight','container','shipping','rupee','UAE','Gulf','GCC','tariff','customs duty','FTA','CEPA']) with ordinality as t(k, n)
on conflict (list, value) do nothing;

-- 4. Run the fetch every morning at 06:30 India time (01:00 UTC)
create extension if not exists pg_net;
create extension if not exists pg_cron;
do $$ begin perform cron.unschedule('alcanza-daily-feed'); exception when others then null; end $$;
select cron.schedule('alcanza-daily-feed', '0 1 * * *', $cron$
  select net.http_post(
    url := 'https://tithqmtsyfbqjdqffzvi.supabase.co/functions/v1/daily-feed',
    headers := '{"Content-Type":"application/json"}'::jsonb,
    body := '{"trigger":"cron"}'::jsonb,
    timeout_milliseconds := 120000);
$cron$);

-- 5. Fetch once right now so today's numbers are there straight away
select net.http_post(
  url := 'https://tithqmtsyfbqjdqffzvi.supabase.co/functions/v1/daily-feed',
  headers := '{"Content-Type":"application/json"}'::jsonb,
  body := '{"trigger":"setup"}'::jsonb,
  timeout_milliseconds := 120000);
