-- Alcanza Trade Desk 1.9: Distribution > Shipments (track an order from payment terms to delivery, photos at every step).
-- Run once in Supabase: SQL Editor > New query > paste all > Run. Safe to run again.
-- Needs 01, 05 and 09 first.

-- 1. Shipments table, built like the other record tables (fields live in "data", steps in data.steps)
create table if not exists public.shipments (
  id text primary key default gen_random_uuid()::text,
  data jsonb not null default '{}'::jsonb,
  created_by uuid references public.profiles(id),
  updated_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.shipments enable row level security;
drop policy if exists "staff all" on public.shipments;
create policy "staff all" on public.shipments for all using (public.is_staff()) with check (public.is_staff());
drop trigger if exists touch on public.shipments;
create trigger touch before insert or update on public.shipments for each row execute function public.touch_row();
grant select, insert, update, delete on public.shipments to authenticated;
grant select on public.shipments to service_role;
do $$ begin alter publication supabase_realtime add table public.shipments; exception when duplicate_object then null; end $$;

-- 2. Photos and files can be attached to a shipment and to each of its steps
alter table public.attachments drop constraint if exists attachments_entity_check;
alter table public.attachments add constraint attachments_entity_check
  check (entity in ('buyers','suppliers','enquiries','certificates','company','samples','products','shipments'));

-- 3. The tracking steps (edit them in the app: Settings > Lists & reference data, list "shipment_step")
insert into public.lookups (list, value, label, sort, meta) values
('shipment_step','po','Order confirmed (PO signed)',0,'{"phase": "Order and payment"}'),
('shipment_step','terms','Payment terms accepted',1,'{"phase": "Order and payment"}'),
('shipment_step','advance','Advance received or LC opened',2,'{"phase": "Order and payment"}'),
('shipment_step','procure','Goods bought from supplier',3,'{"phase": "Procurement and packing"}'),
('shipment_step','qc','Quality check and lab report',4,'{"phase": "Procurement and packing"}'),
('shipment_step','pack','Packed and labelled',5,'{"phase": "Procurement and packing"}'),
('shipment_step','booking','Container booked',6,'{"phase": "Origin and export"}'),
('shipment_step','stuffing','Goods loaded into container and sealed',7,'{"phase": "Origin and export"}'),
('shipment_step','to_port','Container reached the port (gate-in)',8,'{"phase": "Origin and export"}'),
('shipment_step','export_customs','Export customs cleared (shipping bill, LEO)',9,'{"phase": "Origin and export"}'),
('shipment_step','onboard','Loaded on vessel, sailed',10,'{"phase": "Origin and export"}'),
('shipment_step','docs','Documents sent (BL, invoice, packing list, phyto, COO)',11,'{"phase": "Documents and money"}'),
('shipment_step','balance','Balance payment received',12,'{"phase": "Documents and money"}'),
('shipment_step','bl_release','BL released to customer',13,'{"phase": "Documents and money"}'),
('shipment_step','arrived','Arrived at destination port',14,'{"phase": "Destination and delivery"}'),
('shipment_step','import_customs','Import customs cleared',15,'{"phase": "Destination and delivery"}'),
('shipment_step','dispatch','Out for delivery (trucking)',16,'{"phase": "Destination and delivery"}'),
('shipment_step','delivered','Delivered to customer',17,'{"phase": "Destination and delivery"}'),
('shipment_step','accepted','Customer accepted the goods (feedback, photos)',18,'{"phase": "Destination and delivery"}')
on conflict (list, value) do nothing;
