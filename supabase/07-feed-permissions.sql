-- Alcanza Trade Desk: let the "daily-feed" function read your records and write the daily rates, news and suggestions.
-- Run once in Supabase: SQL Editor > New query > paste all > Run. Safe to run again.
-- Only the server-side function uses the service role. The app and staff still go through the normal sign-in and row rules.
grant usage on schema public to service_role;
grant select on public.lookups, public.app_settings, public.buyers, public.enquiries, public.followups, public.web_enquiries to service_role;
grant select, insert, update, delete on public.market_rates, public.news_items, public.insights, public.feed_runs to service_role;
grant usage, select on all sequences in schema public to service_role;

-- Fetch once right now so today's numbers are there straight away
select net.http_post(
  url := 'https://tithqmtsyfbqjdqffzvi.supabase.co/functions/v1/daily-feed',
  headers := '{"Content-Type":"application/json"}'::jsonb,
  body := '{"trigger":"setup"}'::jsonb,
  timeout_milliseconds := 120000);
