-- TradeStat (DGCI&S) figures for the Trade Data screen. Run once in the SQL Editor.
create table if not exists public.trade_stats (
  id bigint generated always as identity primary key,
  flow text not null check (flow in ('Export','Import')),
  hs_code text not null,
  commodity text,
  country text not null,
  year text not null,
  value numeric,
  value_unit text not null default 'USD Million',
  quantity numeric,
  quantity_unit text,
  source text not null default 'TradeStat (DGCI&S, Ministry of Commerce)',
  created_by uuid references public.profiles(id) default auth.uid(),
  created_at timestamptz not null default now(),
  unique (flow, hs_code, country, year, value_unit)
);
alter table public.trade_stats enable row level security;
drop policy if exists "staff all" on public.trade_stats;
create policy "staff all" on public.trade_stats for all using (public.is_staff()) with check (public.is_staff());
grant select, insert, update, delete on public.trade_stats to authenticated;
grant usage on sequence public.trade_stats_id_seq to authenticated;
