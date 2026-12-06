-- Alcanza Trade Desk v1.7: samples, certificates & registrations, export plan & milestones, lead sites.
-- Run once in Supabase: SQL Editor > New query > paste all > Run. Safe to run again; nothing you edited is overwritten.
-- Needs 01 and 05 first.

-- 1. Three new record tables, built like the others (fields live in "data")
do $$
declare t text;
begin
  foreach t in array array['samples','certificates','milestones'] loop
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

-- 2. Choices used by the new forms (edit them in the app: Settings & team > Lists & reference data)
insert into public.lookups (list, value, label, sort, meta) values
('sample_status','Requested','Requested',0,'{}'),('sample_status','Preparing','Preparing',1,'{}'),('sample_status','Sent','Sent',2,'{"waiting":true}'),
('sample_status','Delivered','Delivered',3,'{"waiting":true}'),('sample_status','Approved','Approved',4,'{"good":true,"closed":true}'),
('sample_status','Rejected','Rejected',5,'{"bad":true,"closed":true}'),('sample_status','Received','Received (from supplier)',6,'{}'),
('sample_status','Tested','Tested',7,'{"closed":true}'),
('lab_result','Not tested','Not tested',0,'{}'),('lab_result','At lab','At lab',1,'{}'),('lab_result','Passed','Passed',2,'{"good":true}'),('lab_result','Failed','Failed',3,'{"bad":true}'),
('cert_status','To check','To check',0,'{}'),('cert_status','To apply','To apply',1,'{"todo":true}'),('cert_status','Applied','Applied',2,'{"waiting":true}'),
('cert_status','Active','Active',3,'{"good":true}'),('cert_status','Expired','Expired',4,'{"bad":true}'),('cert_status','Not needed','Not needed',5,'{"closed":true}'),
('cert_kind','Company registration','Company registration',0,'{}'),('cert_kind','Product certificate','Product certificate',1,'{}'),
('cert_kind','Shipment document','Shipment document',2,'{}'),('cert_kind','Lab report','Lab report',3,'{}'),('cert_kind','Insurance','Insurance',4,'{}'),
('milestone_status','Not started','Not started',0,'{}'),('milestone_status','In progress','In progress',1,'{}'),('milestone_status','Blocked','Blocked',2,'{"bad":true}'),
('milestone_status','Done','Done',3,'{"done":true}'),('milestone_status','Skipped','Skipped',4,'{"done":true}'),
('source','Volza','Volza',20,'{}'),('source','go4WorldBusiness','go4WorldBusiness',21,'{}'),('source','Export Business Mart','Export Business Mart',22,'{}'),
('source','Sri Lanka EDB directory','Sri Lanka EDB directory',23,'{}'),('source','Dubai market visit','Dubai market visit',24,'{}'),
('data_source','Volza','Volza',20,'{"url":"https://www.volza.com/","note":"Shipment-level import records and buyer profiles. Pull UAE, Oman and Qatar importers of Indian chilli (090421), pepper (090411) and coconut (080119). Paid; free trial.","lead":true,"priority":"High"}'),
('data_source','go4WorldBusiness','go4WorldBusiness',21,'{"url":"https://www.go4worldbusiness.com/find?searchText=coconut&FindBuyers=","note":"Buy leads posted by importers; many GCC coconut requests (usually one 20 ft, LC or TT). Verify every buyer.","lead":true,"priority":"Medium"}'),
('data_source','Sri Lanka EDB exporters (chilli)','Sri Lanka EDB exporters (chilli)',22,'{"url":"https://www.srilankabusiness.com/exporters-directory/fruits-nuts-vegetables-exporters-in-sri-lanka/vegetables-exporters/chilie-suppliers/","note":"Official list of Sri Lankan chilli exporters. Mostly competitors; a few traders may buy Indian chilli once the Sri Lanka chilli dispute settles.","lead":true,"priority":"Low"}'),
('data_source','Export Business Mart','Export Business Mart',23,'{"url":"https://www.exportbusinessmart.com/products","note":"Indian B2B marketplace. List the three products free for inbound enquiries and benchmark supplier prices.","lead":true,"priority":"Low"}')
on conflict (list, value) do nothing;

insert into public.app_settings (key, value) values
('plan', '{"title":"First shipment (Dec 2026 – Feb 2027)","doc_url":"https://claude.ai/artifact/3cD3vLj9hFtaqQECajr5wV","gate":"Signed PO + advance by 10 Jan 2027"}'::jsonb)
on conflict (key) do nothing;

-- 3. Starting records from the export plan: registrations to sort out, and the week-by-week milestones
insert into public.certificates (id, data) values
('cert-01','{"name": "IEC (DGFT) + AD code at bank and ICEGATE", "kind": "Company registration", "authority": "DGFT / bank / ICEGATE", "status": "To check", "usedFor": "All exports", "notes": "Free to update; 1–3 days"}'::jsonb),
('cert-02','{"name": "GST LUT (letter of undertaking)", "kind": "Company registration", "authority": "GST portal", "status": "To apply", "usedFor": "Export without paying IGST", "notes": "Free; online, same day. Renew every financial year"}'::jsonb),
('cert-03','{"name": "FSSAI Central License (import/export)", "kind": "Company registration", "authority": "FSSAI", "status": "To check", "usedFor": "All food exports", "notes": "2–4 weeks"}'::jsonb),
('cert-04','{"name": "Spices Board CRES (merchant exporter)", "kind": "Company registration", "authority": "Spices Board India", "status": "To apply", "usedFor": "Pepper and chilli", "notes": "₹11,800 incl. GST for 3 years; 5–7 working days"}'::jsonb),
('cert-05','{"name": "Coconut Development Board RCMC", "kind": "Company registration", "authority": "Coconut Development Board", "status": "To apply", "usedFor": "Coconut; trade-policy benefits", "notes": "About ₹5,000"}'::jsonb),
('cert-06','{"name": "ECGC policy (Small Exporters or buyer-wise)", "kind": "Insurance", "authority": "ECGC", "status": "To apply", "usedFor": "Cover against buyer non-payment", "notes": "Premium per shipment; needed before any credit terms"}'::jsonb)
on conflict (id) do nothing;

insert into public.milestones (id, data) values
('ms-001','{"title": "Confirm IEC is active and linked to the company PAN; register AD code with the bank and on ICEGATE", "phase": "Week 1 · Dec 7–13 · Paperwork and prospect list", "phaseOrder": 1, "order": 1, "start": "2026-12-07", "due": "2026-12-13", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-002','{"title": "File GST LUT so exports go out without paying IGST", "phase": "Week 1 · Dec 7–13 · Paperwork and prospect list", "phaseOrder": 1, "order": 2, "start": "2026-12-07", "due": "2026-12-13", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-003','{"title": "Apply for FSSAI Central License (export) if not held", "phase": "Week 1 · Dec 7–13 · Paperwork and prospect list", "phaseOrder": 1, "order": 3, "start": "2026-12-07", "due": "2026-12-13", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-004','{"title": "Apply for Spices Board CRES as merchant exporter", "phase": "Week 1 · Dec 7–13 · Paperwork and prospect list", "phaseOrder": 1, "order": 4, "start": "2026-12-07", "due": "2026-12-13", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-005','{"title": "Apply for Coconut Development Board RCMC", "phase": "Week 1 · Dec 7–13 · Paperwork and prospect list", "phaseOrder": 1, "order": 5, "start": "2026-12-07", "due": "2026-12-13", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-006','{"title": "Open a USD/AED export account; ask the bank about LC advising and packing credit (PCFC)", "phase": "Week 1 · Dec 7–13 · Paperwork and prospect list", "phaseOrder": 1, "order": 6, "start": "2026-12-07", "due": "2026-12-13", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-007','{"title": "Build a list of 100 UAE importers and wholesalers in Trade Desk and start Dubai meetings", "phase": "Week 1 · Dec 7–13 · Paperwork and prospect list", "phaseOrder": 1, "order": 7, "start": "2026-12-07", "due": "2026-12-13", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-008','{"title": "Make a 1-page product sheet per product with specs, packing and indicative FOB price", "phase": "Week 1 · Dec 7–13 · Paperwork and prospect list", "phaseOrder": 1, "order": 8, "start": "2026-12-07", "due": "2026-12-13", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-009','{"title": "Visit Guntur chilli yard and 3 cold-storage traders; collect Teja S17, 334 and Byadgi samples", "phase": "Week 2 · Dec 14–20 · Suppliers, samples and logistics", "phaseOrder": 2, "order": 1, "start": "2026-12-14", "due": "2026-12-20", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-010','{"title": "Visit 2–3 pepper processors or traders in Kochi and Wayanad/Idukki; collect 500 GL and 550 GL samples", "phase": "Week 2 · Dec 14–20 · Suppliers, samples and logistics", "phaseOrder": 2, "order": 2, "start": "2026-12-14", "due": "2026-12-20", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-011','{"title": "Visit 2 coconut packhouses in Pollachi or Tiptur; check grading, packing and reefer loading", "phase": "Week 2 · Dec 14–20 · Suppliers, samples and logistics", "phaseOrder": 2, "order": 3, "start": "2026-12-14", "due": "2026-12-20", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-012','{"title": "Send one sample of each product to an NABL lab (pesticides, aflatoxin, moisture, Sudan dyes)", "phase": "Week 2 · Dec 14–20 · Suppliers, samples and logistics", "phaseOrder": 2, "order": 4, "start": "2026-12-14", "due": "2026-12-20", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-013','{"title": "Get freight quotes from 2 forwarders to Dubai via Khor Fakkan or Fujairah (20 ft dry and reefer)", "phase": "Week 2 · Dec 14–20 · Suppliers, samples and logistics", "phaseOrder": 2, "order": 5, "start": "2026-12-14", "due": "2026-12-20", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-014','{"title": "Appoint a customs broker (CHA) at the chosen port", "phase": "Week 2 · Dec 14–20 · Suppliers, samples and logistics", "phaseOrder": 2, "order": 6, "start": "2026-12-14", "due": "2026-12-20", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-015','{"title": "Pre-book 15–20 buyer meetings in Dubai", "phase": "Week 2 · Dec 14–20 · Suppliers, samples and logistics", "phaseOrder": 2, "order": 7, "start": "2026-12-14", "due": "2026-12-20", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-016','{"title": "Pack sample kits (250–500 g each) with spec sheets and lab reports", "phase": "Week 2 · Dec 14–20 · Suppliers, samples and logistics", "phaseOrder": 2, "order": 8, "start": "2026-12-14", "due": "2026-12-20", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-017','{"title": "Run 25–40 meetings across Deira, Al Ras, Al Aweer, Al Quoz and Sharjah", "phase": "Weeks 1–5 · Dec 7 – Jan 10 · Buyer meetings in Dubai", "phaseOrder": 3, "order": 1, "start": "2026-12-07", "due": "2027-01-10", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-018','{"title": "Leave samples with every serious buyer; log spec, volume and target price the same day", "phase": "Weeks 1–5 · Dec 7 – Jan 10 · Buyer meetings in Dubai", "phaseOrder": 3, "order": 2, "start": "2026-12-07", "due": "2027-01-10", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-019','{"title": "Reach 3–5 serious buyers and 1 trial order", "phase": "Weeks 1–5 · Dec 7 – Jan 10 · Buyer meetings in Dubai", "phaseOrder": 3, "order": 3, "start": "2026-12-07", "due": "2027-01-10", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-020','{"title": "Send a proforma invoice within 24 hours of each serious meeting", "phase": "Weeks 1–5 · Dec 7 – Jan 10 · Buyer meetings in Dubai", "phaseOrder": 3, "order": 4, "start": "2026-12-07", "due": "2027-01-10", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-021','{"title": "Negotiate price, specs, packing, Incoterm and payment", "phase": "Week 5 · Jan 4–10 · Close the order", "phaseOrder": 4, "order": 1, "start": "2027-01-04", "due": "2027-01-10", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-022','{"title": "Signed purchase order plus 30–50% advance (or LC opened) by 10 January", "phase": "Week 5 · Jan 4–10 · Close the order", "phaseOrder": 4, "order": 2, "start": "2027-01-04", "due": "2027-01-10", "status": "Not started", "gate": true, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-023','{"title": "Place the procurement order with the supplier (written spec, 10–20% advance)", "phase": "Week 5 · Jan 4–10 · Close the order", "phaseOrder": 4, "order": 3, "start": "2027-01-04", "due": "2027-01-10", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-024','{"title": "Book the container for a vessel around 20–25 January", "phase": "Week 5 · Jan 4–10 · Close the order", "phaseOrder": 4, "order": 4, "start": "2027-01-04", "due": "2027-01-10", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-025','{"title": "Buy chilli before the Guntur Sankranti closure (about 13–16 Jan)", "phase": "Week 6 · Jan 11–17 · Procure, clean, pack, test", "phaseOrder": 5, "order": 1, "start": "2027-01-11", "due": "2027-01-17", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-026','{"title": "Supervise cleaning, sorting and packing, or appoint an inspection company", "phase": "Week 6 · Jan 11–17 · Procure, clean, pack, test", "phaseOrder": 5, "order": 2, "start": "2027-01-11", "due": "2027-01-17", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-027','{"title": "Draw the pre-shipment sample, test at an NABL lab and get buyer approval", "phase": "Week 6 · Jan 11–17 · Procure, clean, pack, test", "phaseOrder": 5, "order": 3, "start": "2027-01-11", "due": "2027-01-17", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-028','{"title": "Apply for the phytosanitary certificate and CEPA Certificate of Origin", "phase": "Week 6 · Jan 11–17 · Procure, clean, pack, test", "phaseOrder": 5, "order": 4, "start": "2027-01-11", "due": "2027-01-17", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-029','{"title": "Stuff the container under supervision; record seal number and photos", "phase": "Week 7 · Jan 18–24 · Stuff and ship", "phaseOrder": 6, "order": 1, "start": "2027-01-18", "due": "2027-01-24", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-030','{"title": "CHA files the shipping bill; customs clearance; goods on board", "phase": "Week 7 · Jan 18–24 · Stuff and ship", "phaseOrder": 6, "order": 2, "start": "2027-01-18", "due": "2027-01-24", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-031','{"title": "Get the bill of lading draft approved by the buyer", "phase": "Week 7 · Jan 18–24 · Stuff and ship", "phaseOrder": 6, "order": 3, "start": "2027-01-18", "due": "2027-01-24", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-032','{"title": "Send the full document set to the buyer or the bank (LC)", "phase": "Week 8 · Jan 25–31 · Documents and money", "phaseOrder": 7, "order": 1, "start": "2027-01-25", "due": "2027-01-31", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-033','{"title": "Release the original or telex BL only after the balance payment arrives", "phase": "Week 8 · Jan 25–31 · Documents and money", "phaseOrder": 7, "order": 2, "start": "2027-01-25", "due": "2027-01-31", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-034','{"title": "Get the e-BRC once funds land", "phase": "Week 8 · Jan 25–31 · Documents and money", "phaseOrder": 7, "order": 3, "start": "2027-01-25", "due": "2027-01-31", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-035','{"title": "Container arrives at Jebel Ali", "phase": "Week 9 · Feb 1–7 · Arrival and second order", "phaseOrder": 8, "order": 1, "start": "2027-02-01", "due": "2027-02-07", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-036','{"title": "Get buyer feedback, photos and written quality acceptance", "phase": "Week 9 · Feb 1–7 · Arrival and second order", "phaseOrder": 8, "order": 2, "start": "2027-02-01", "due": "2027-02-07", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-037','{"title": "Claim RoDTEP and drawback where applicable", "phase": "Week 9 · Feb 1–7 · Arrival and second order", "phaseOrder": 8, "order": 3, "start": "2027-02-01", "due": "2027-02-07", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb),
('ms-038','{"title": "Quote shipment two before Ramadan (fresh coconut is the natural add-on)", "phase": "Week 9 · Feb 1–7 · Arrival and second order", "phaseOrder": 8, "order": 4, "start": "2027-02-01", "due": "2027-02-07", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)"}'::jsonb)
on conflict (id) do nothing;

-- Headline milestones from the plan's milestone chart (9 steps, 1 gate; the gate itself is ms-022)
insert into public.milestones (id, data) values
('km-01','{"title": "Registrations done (IEC, AD code, GST LUT, FSSAI, Spices Board CRES, CDB RCMC)", "phase": "Key milestones · Dec 2026 – Feb 2027", "phaseOrder": 0, "order": 1, "start": "2026-12-07", "due": "2026-12-20", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)", "notes": "Headline milestone from the plan chart"}'::jsonb),
('km-02','{"title": "India supplier trip (Guntur chilli, Kerala pepper, coconut packhouses)", "phase": "Key milestones · Dec 2026 – Feb 2027", "phaseOrder": 0, "order": 2, "start": "2026-12-14", "due": "2026-12-20", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)", "notes": "Headline milestone from the plan chart"}'::jsonb),
('km-03','{"title": "Dubai buyer meetings: 3–5 serious buyers and 1 trial order", "phase": "Key milestones · Dec 2026 – Feb 2027", "phaseOrder": 0, "order": 3, "start": "2026-12-07", "due": "2027-01-08", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)", "notes": "Headline milestone from the plan chart"}'::jsonb),
('km-04','{"title": "PO + advance received (go/no-go gate, see Week 5)", "phase": "Key milestones · Dec 2026 – Feb 2027", "phaseOrder": 0, "order": 4, "start": "2027-01-10", "due": "2027-01-10", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)", "notes": "Headline milestone from the plan chart"}'::jsonb),
('km-05','{"title": "Procure, pack and test (pre-shipment NABL report approved)", "phase": "Key milestones · Dec 2026 – Feb 2027", "phaseOrder": 0, "order": 5, "start": "2027-01-05", "due": "2027-01-17", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)", "notes": "Headline milestone from the plan chart"}'::jsonb),
('km-06','{"title": "Stuff and ship (goods on board)", "phase": "Key milestones · Dec 2026 – Feb 2027", "phaseOrder": 0, "order": 6, "start": "2027-01-18", "due": "2027-01-24", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)", "notes": "Headline milestone from the plan chart"}'::jsonb),
('km-07','{"title": "Documents and payment (balance received, BL released)", "phase": "Key milestones · Dec 2026 – Feb 2027", "phaseOrder": 0, "order": 7, "start": "2027-01-25", "due": "2027-01-31", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)", "notes": "Headline milestone from the plan chart"}'::jsonb),
('km-08','{"title": "Arrival at Jebel Ali and buyer acceptance", "phase": "Key milestones · Dec 2026 – Feb 2027", "phaseOrder": 0, "order": 8, "start": "2027-02-01", "due": "2027-02-07", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)", "notes": "Headline milestone from the plan chart"}'::jsonb),
('km-09','{"title": "Ramadan begins (approx.): shipment two quoted before this", "phase": "Key milestones · Dec 2026 – Feb 2027", "phaseOrder": 0, "order": 9, "start": "2027-02-08", "due": "2027-02-08", "status": "Not started", "gate": false, "plan": "First shipment (Dec 2026 – Feb 2027)", "notes": "Headline milestone from the plan chart"}'::jsonb)
on conflict (id) do nothing;
