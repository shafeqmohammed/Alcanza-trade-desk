-- Alcanza Trade Desk v1.5: lists + daily feed in one go. Paste ALL of this into Supabase SQL Editor and Run.

-- Alcanza Trade Desk: everything the app shows comes from the database
-- Run once in Supabase: SQL Editor > New query > paste all > Run. Safe to run again (your edits are kept).
-- Needs 01-schema.sql and 04-team.sql first.

-- 1. Who may edit shared lists: admins and managers
create or replace function public.can_manage() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and active and role in ('admin','manager'));
$$;
revoke execute on function public.can_manage() from public, anon;
grant execute on function public.can_manage() to authenticated;

-- 2. Lists and reference data (countries, ports, stages, currencies, document rules, links…)
create table if not exists public.lookups (
  list text not null,
  value text not null,
  label text,
  sort int not null default 0,
  meta jsonb not null default '{}'::jsonb,
  active boolean not null default true,
  updated_at timestamptz not null default now(),
  updated_by uuid default auth.uid(),
  primary key (list, value)
);
-- 3. App-wide settings (tool defaults, company line)
create table if not exists public.app_settings (
  key text primary key,
  value jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  updated_by uuid default auth.uid()
);
-- 4. Each person's own saved inputs (calculators, checklists)
create table if not exists public.user_prefs (
  user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  key text not null,
  value jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  primary key (user_id, key)
);

create or replace function public.stamp_row() returns trigger
language plpgsql set search_path = public as $$
begin new.updated_at := now(); if auth.uid() is not null then new.updated_by := auth.uid(); end if; return new; end $$;
drop trigger if exists stamp_lookups on public.lookups;
create trigger stamp_lookups before insert or update on public.lookups for each row execute function public.stamp_row();
drop trigger if exists stamp_settings on public.app_settings;
create trigger stamp_settings before insert or update on public.app_settings for each row execute function public.stamp_row();

alter table public.lookups enable row level security;
alter table public.app_settings enable row level security;
alter table public.user_prefs enable row level security;
drop policy if exists "staff read lookups" on public.lookups;
create policy "staff read lookups" on public.lookups for select using (public.is_staff());
drop policy if exists "managers edit lookups" on public.lookups;
create policy "managers edit lookups" on public.lookups for all using (public.can_manage()) with check (public.can_manage());
drop policy if exists "staff read settings" on public.app_settings;
create policy "staff read settings" on public.app_settings for select using (public.is_staff());
drop policy if exists "managers edit settings" on public.app_settings;
create policy "managers edit settings" on public.app_settings for all using (public.can_manage()) with check (public.can_manage());
drop policy if exists "own prefs" on public.user_prefs;
create policy "own prefs" on public.user_prefs for all using (user_id = auth.uid() and public.is_staff()) with check (user_id = auth.uid() and public.is_staff());
grant select, insert, update, delete on public.lookups, public.app_settings, public.user_prefs to authenticated;

do $$ begin alter publication supabase_realtime add table public.lookups; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.app_settings; exception when duplicate_object then null; end $$;

-- 5. Starting values (what the app used to have built in). Existing rows are left as you edited them.
insert into public.lookups (list, value, label, sort, meta) values
('region','UAE & GCC','UAE & GCC',0,'{}'::jsonb),
('region','Middle East & Africa','Middle East & Africa',1,'{}'::jsonb),
('region','Europe & UK','Europe & UK',2,'{}'::jsonb),
('region','Southeast Asia','Southeast Asia',3,'{}'::jsonb),
('region','Other markets','Other markets',4,'{}'::jsonb),
('region','India','India',5,'{}'::jsonb),
('country','United Arab Emirates','United Arab Emirates',0,'{"region":"UAE & GCC","currency":"AED","ports":[{"name":"Jebel Ali, Dubai","code":"AEJEA"},{"name":"Khalifa Port, Abu Dhabi","code":"AEKHL"},{"name":"Sharjah","code":"AESHJ"}],"notes":"Food items need importer-side registration (Dubai Municipality / ADAFSA). Arabic labelling for retail food. Certificate of origin and invoice attestation are usually requested.","dial":"+971"}'::jsonb),
('country','Saudi Arabia','Saudi Arabia',1,'{"region":"UAE & GCC","currency":"SAR","ports":[{"name":"Jeddah Islamic Port","code":"SAJED"},{"name":"King Abdulaziz Port, Dammam","code":"SADMM"}],"notes":"SFDA rules for food; SABER conformity for regulated goods; Arabic labels; Halal where applicable.","dial":"+966"}'::jsonb),
('country','Qatar','Qatar',2,'{"region":"UAE & GCC","currency":"QAR","ports":[{"name":"Hamad Port","code":"QAHMD"}],"notes":"Ministry of Public Health checks for food imports; COO and attested invoice usually needed.","dial":"+974"}'::jsonb),
('country','Oman','Oman',3,'{"region":"UAE & GCC","currency":"OMR","ports":[{"name":"Sohar","code":"OMSOH"},{"name":"Salalah","code":"OMSLL"}],"notes":"Food safety clearance at port; Arabic labelling for retail packs.","dial":"+968"}'::jsonb),
('country','Kuwait','Kuwait',4,'{"region":"UAE & GCC","currency":"KWD","ports":[{"name":"Shuwaikh","code":"KWSWK"},{"name":"Shuaiba","code":"KWSAA"}],"notes":"Public Authority for Food & Nutrition checks; attested documents commonly required.","dial":"+965"}'::jsonb),
('country','Bahrain','Bahrain',5,'{"region":"UAE & GCC","currency":"BHD","ports":[{"name":"Khalifa Bin Salman Port","code":"BHKBS"}],"notes":"Food import approval via Ministry of Health; GCC labelling standards.","dial":"+973"}'::jsonb),
('country','Jordan','Jordan',6,'{"region":"Middle East & Africa","currency":"JOD","ports":[{"name":"Aqaba","code":"JOAQJ"}],"notes":"JFDA approval for food items.","dial":"+962"}'::jsonb),
('country','Iraq','Iraq',7,'{"region":"Middle East & Africa","currency":"IQD","ports":[{"name":"Umm Qasr","code":"IQUQR"}],"notes":"Pre-shipment conformity (COC) often required.","dial":"+964"}'::jsonb),
('country','Egypt','Egypt',8,'{"region":"Middle East & Africa","currency":"EGP","ports":[{"name":"Port Said","code":"EGPSD"},{"name":"Alexandria","code":"EGALY"}],"notes":"Importer registration and NFSA checks for food.","dial":"+20"}'::jsonb),
('country','Kenya','Kenya',9,'{"region":"Middle East & Africa","currency":"KES","ports":[{"name":"Mombasa","code":"KEMBA"}],"notes":"KEBS pre-export verification (PVoC) for many goods.","dial":"+254"}'::jsonb),
('country','Netherlands','Netherlands',10,'{"region":"Europe & UK","currency":"EUR","ports":[{"name":"Rotterdam","code":"NLRTM"}],"notes":"EU pesticide MRLs; stricter official controls for some spices and foods from India; REX statement on origin for GSP.","dial":"+31"}'::jsonb),
('country','Belgium','Belgium',11,'{"region":"Europe & UK","currency":"EUR","ports":[{"name":"Antwerp-Bruges","code":"BEANR"}],"notes":"EU MRLs and official controls; organic needs a COI in TRACES.","dial":"+32"}'::jsonb),
('country','Germany','Germany',12,'{"region":"Europe & UK","currency":"EUR","ports":[{"name":"Hamburg","code":"DEHAM"},{"name":"Bremerhaven","code":"DEBRV"}],"notes":"EU MRLs; German buyers often ask for IFS/BRC-certified processors.","dial":"+49"}'::jsonb),
('country','France','France',13,'{"region":"Europe & UK","currency":"EUR","ports":[{"name":"Le Havre","code":"FRLEH"}],"notes":"EU MRLs and labelling in French for retail.","dial":"+33"}'::jsonb),
('country','Italy','Italy',14,'{"region":"Europe & UK","currency":"EUR","ports":[{"name":"Genoa","code":"ITGOA"}],"notes":"EU MRLs; Italian labelling for retail.","dial":"+39"}'::jsonb),
('country','Spain','Spain',15,'{"region":"Europe & UK","currency":"EUR","ports":[{"name":"Valencia","code":"ESVLC"}],"notes":"EU MRLs and official controls.","dial":"+34"}'::jsonb),
('country','Poland','Poland',16,'{"region":"Europe & UK","currency":"PLN","ports":[{"name":"Gdansk","code":"PLGDN"}],"notes":"EU MRLs and official controls.","dial":"+48"}'::jsonb),
('country','Greece','Greece',17,'{"region":"Europe & UK","currency":"EUR","ports":[{"name":"Piraeus","code":"GRPIR"}],"notes":"EU MRLs and official controls.","dial":""}'::jsonb),
('country','United Kingdom','United Kingdom',18,'{"region":"Europe & UK","currency":"GBP","ports":[{"name":"Felixstowe","code":"GBFXT"},{"name":"London Gateway","code":"GBLGP"}],"notes":"UK MRLs; IPAFFS pre-notification for higher-risk food; DCTS preferences need a statement on origin.","dial":"+44"}'::jsonb),
('country','Thailand','Thailand',19,'{"region":"Southeast Asia","currency":"THB","ports":[{"name":"Laem Chabang","code":"THLCH"},{"name":"Bangkok","code":"THBKK"}],"notes":"Thai FDA licence/registration for food; Department of Agriculture permit for plant products.","dial":"+66"}'::jsonb),
('country','Malaysia','Malaysia',20,'{"region":"Southeast Asia","currency":"MYR","ports":[{"name":"Port Klang","code":"MYPKG"},{"name":"Penang","code":"MYPEN"},{"name":"Tanjung Pelepas","code":"MYTPP"}],"notes":"MAQIS permit for plant and food items; JAKIM-recognised Halal certificate for food retail.","dial":"+60"}'::jsonb),
('country','Singapore','Singapore',21,'{"region":"Southeast Asia","currency":"SGD","ports":[{"name":"Singapore","code":"SGSIN"}],"notes":"SFA trader licence and import permit for food.","dial":"+65"}'::jsonb),
('country','Vietnam','Vietnam',22,'{"region":"Southeast Asia","currency":"VND","ports":[{"name":"Ho Chi Minh City","code":"VNSGN"}],"notes":"Plant quarantine permit for agri goods.","dial":"+84"}'::jsonb),
('country','Indonesia','Indonesia',23,'{"region":"Southeast Asia","currency":"IDR","ports":[{"name":"Tanjung Priok, Jakarta","code":"IDTPP"}],"notes":"BPOM registration for retail food; Halal labelling rules.","dial":"+62"}'::jsonb),
('country','United States','United States',24,'{"region":"Other markets","currency":"USD","ports":[{"name":"New York / New Jersey","code":"USNYC"},{"name":"Los Angeles","code":"USLAX"}],"notes":"FDA facility registration and Prior Notice for food; importer FSVP under FSMA.","dial":"+1"}'::jsonb),
('country','Canada','Canada',25,'{"region":"Other markets","currency":"CAD","ports":[{"name":"Vancouver","code":"CAVAN"}],"notes":"CFIA licence (SFCR) for food importers.","dial":"+1"}'::jsonb),
('country','Australia','Australia',26,'{"region":"Other markets","currency":"AUD","ports":[{"name":"Melbourne","code":"AUMEL"},{"name":"Sydney","code":"AUSYD"}],"notes":"Strict biosecurity (BICON import conditions) for agri products.","dial":"+61"}'::jsonb),
('country','Sri Lanka','Sri Lanka',27,'{"region":"Other markets","currency":"LKR","ports":[{"name":"Colombo","code":"LKCMB"}],"notes":"Import control licence for certain goods.","dial":"+94"}'::jsonb),
('country','Maldives','Maldives',28,'{"region":"Other markets","currency":"MVR","ports":[{"name":"Malé","code":"MVMLE"}],"notes":"MFDA clearance for food.","dial":"+960"}'::jsonb),
('country','Bangladesh','Bangladesh',29,'{"region":"Other markets","currency":"BDT","ports":[{"name":"Chattogram","code":"BDCGP"}],"notes":"Plant quarantine and LC-based trade is common.","dial":"+880"}'::jsonb),
('country','China','China',30,'{"region":"Other markets","currency":"CNY","ports":[{"name":"Shanghai","code":"CNSHA"}],"notes":"GACC registration of overseas food manufacturers.","dial":"+86"}'::jsonb),
('country','Japan','Japan',31,'{"region":"Other markets","currency":"JPY","ports":[{"name":"Tokyo","code":"JPTYO"}],"notes":"MHLW food import notification; positive-list MRLs.","dial":"+81"}'::jsonb),
('country','India','India',32,'{"region":"India","currency":"INR","ports":[],"notes":"Imports into India: IEC, Bill of Entry, FSSAI import clearance for food, plant quarantine permit for agri items.","dial":"+91"}'::jsonb),
('country','Sweden','Sweden',33,'{"region":"Other markets","currency":"","ports":[],"notes":"","dial":"+46"}'::jsonb),
('country','Philippines','Philippines',34,'{"region":"Other markets","currency":"","ports":[],"notes":"","dial":"+63"}'::jsonb),
('country','New Zealand','New Zealand',35,'{"region":"Other markets","currency":"","ports":[],"notes":"","dial":"+64"}'::jsonb),
('country','Lebanon','Lebanon',36,'{"region":"Other markets","currency":"","ports":[],"notes":"","dial":"+961"}'::jsonb),
('country','Iran','Iran',37,'{"region":"Other markets","currency":"","ports":[],"notes":"","dial":"+98"}'::jsonb),
('country','Turkey','Turkey',38,'{"region":"Other markets","currency":"","ports":[],"notes":"","dial":"+90"}'::jsonb),
('country','Russia','Russia',39,'{"region":"Other markets","currency":"","ports":[],"notes":"","dial":"+7"}'::jsonb),
('country','Nepal','Nepal',40,'{"region":"Other markets","currency":"","ports":[],"notes":"","dial":"+977"}'::jsonb),
('country','South Korea','South Korea',41,'{"region":"Other markets","currency":"","ports":[],"notes":"","dial":"+82"}'::jsonb),
('country','Hong Kong','Hong Kong',42,'{"region":"Other markets","currency":"","ports":[],"notes":"","dial":"+852"}'::jsonb),
('country','South Africa','South Africa',43,'{"region":"Other markets","currency":"","ports":[],"notes":"","dial":"+27"}'::jsonb),
('country','Nigeria','Nigeria',44,'{"region":"Other markets","currency":"","ports":[],"notes":"","dial":"+234"}'::jsonb),
('country','Morocco','Morocco',45,'{"region":"Other markets","currency":"","ports":[],"notes":"","dial":"+212"}'::jsonb),
('country','Algeria','Algeria',46,'{"region":"Other markets","currency":"","ports":[],"notes":"","dial":"+213"}'::jsonb),
('country','Tunisia','Tunisia',47,'{"region":"Other markets","currency":"","ports":[],"notes":"","dial":"+216"}'::jsonb),
('country','Yemen','Yemen',48,'{"region":"Other markets","currency":"","ports":[],"notes":"","dial":"+967"}'::jsonb),
('country','Pakistan','Pakistan',49,'{"region":"Other markets","currency":"","ports":[],"notes":"","dial":"+92"}'::jsonb),
('country','Afghanistan','Afghanistan',50,'{"region":"Other markets","currency":"","ports":[],"notes":"","dial":"+93"}'::jsonb),
('country','Mauritius','Mauritius',51,'{"region":"Other markets","currency":"","ports":[],"notes":"","dial":"+230"}'::jsonb),
('india_port','Cochin Port (Willingdon Island)','Cochin Port (Willingdon Island)',0,'{"code":"INCOK","mode":"Sea, Kerala"}'::jsonb),
('india_port','Vizhinjam International Seaport','Vizhinjam International Seaport',1,'{"code":"","mode":"Sea, Kerala (transshipment hub)"}'::jsonb),
('india_port','V.O. Chidambaranar, Tuticorin','V.O. Chidambaranar, Tuticorin',2,'{"code":"INTUT","mode":"Sea, Tamil Nadu"}'::jsonb),
('india_port','Chennai','Chennai',3,'{"code":"INMAA","mode":"Sea, Tamil Nadu"}'::jsonb),
('india_port','New Mangalore','New Mangalore',4,'{"code":"INNML","mode":"Sea, Karnataka"}'::jsonb),
('india_port','Nhava Sheva (JNPT)','Nhava Sheva (JNPT)',5,'{"code":"INNSA","mode":"Sea, Maharashtra"}'::jsonb),
('india_port','Mundra','Mundra',6,'{"code":"INMUN","mode":"Sea, Gujarat"}'::jsonb),
('india_port','Cochin International Airport','Cochin International Airport',7,'{"code":"COK","mode":"Air (IATA), Kerala"}'::jsonb),
('india_port','Trivandrum International Airport','Trivandrum International Airport',8,'{"code":"TRV","mode":"Air (IATA), Kerala"}'::jsonb),
('india_port','Calicut International Airport','Calicut International Airport',9,'{"code":"CCJ","mode":"Air (IATA), Kerala"}'::jsonb),
('india_port','Kannur International Airport','Kannur International Airport',10,'{"code":"CNN","mode":"Air (IATA), Kerala"}'::jsonb),
('category','Spices','Spices',0,'{}'::jsonb),
('category','Coconut & coir','Coconut & coir',1,'{}'::jsonb),
('category','Cashew & nuts','Cashew & nuts',2,'{}'::jsonb),
('category','Tea & coffee','Tea & coffee',3,'{}'::jsonb),
('category','Marine products','Marine products',4,'{}'::jsonb),
('category','Fresh fruit & vegetables','Fresh fruit & vegetables',5,'{}'::jsonb),
('category','Processed food','Processed food',6,'{}'::jsonb),
('category','Rice & grains','Rice & grains',7,'{}'::jsonb),
('category','Rubber & plantation','Rubber & plantation',8,'{}'::jsonb),
('category','Charcoal & carbon','Charcoal & carbon',9,'{}'::jsonb),
('category','Handicrafts & others','Handicrafts & others',10,'{}'::jsonb),
('product_library','Black pepper (whole)','Black pepper (whole)',0,'{"category":"Spices","hs":"0904.11","note":"Spices Board RCMC; MRL test for EU"}'::jsonb),
('product_library','Cardamom, small green','Cardamom, small green',1,'{"category":"Spices","hs":"0908.31","note":"Spices Board; Idukki origin"}'::jsonb),
('product_library','Turmeric (whole/finger)','Turmeric (whole/finger)',2,'{"category":"Spices","hs":"0910.30","note":"Curcumin % often specified"}'::jsonb),
('product_library','Dry ginger','Dry ginger',3,'{"category":"Spices","hs":"0910.11","note":""}'::jsonb),
('product_library','Cloves','Cloves',4,'{"category":"Spices","hs":"0907.10","note":""}'::jsonb),
('product_library','Nutmeg','Nutmeg',5,'{"category":"Spices","hs":"0908.11","note":"Aflatoxin limits for EU"}'::jsonb),
('product_library','Mace','Mace',6,'{"category":"Spices","hs":"0908.21","note":""}'::jsonb),
('product_library','Dry red chilli, whole (e.g. Teja S17)','Dry red chilli, whole (e.g. Teja S17)',7,'{"category":"Spices","hs":"0904.21","note":"ITC-HS 09042110; Spices Board; aflatoxin & Sudan dye tests"}'::jsonb),
('product_library','Cinnamon / cassia','Cinnamon / cassia',8,'{"category":"Spices","hs":"0906.11","note":""}'::jsonb),
('product_library','Vanilla beans','Vanilla beans',9,'{"category":"Spices","hs":"0905.10","note":""}'::jsonb),
('product_library','Desiccated coconut','Desiccated coconut',10,'{"category":"Coconut & coir","hs":"0801.11","note":"Fat grade: high/low"}'::jsonb),
('product_library','Coconut oil, virgin/crude','Coconut oil, virgin/crude',11,'{"category":"Coconut & coir","hs":"1513.11","note":""}'::jsonb),
('product_library','Coir fibre','Coir fibre',12,'{"category":"Coconut & coir","hs":"5305.00","note":"Coir Board"}'::jsonb),
('product_library','Coir mats & mattings','Coir mats & mattings',13,'{"category":"Coconut & coir","hs":"5702.20","note":"Coir Board"}'::jsonb),
('product_library','Cashew kernels','Cashew kernels',14,'{"category":"Cashew & nuts","hs":"0801.32","note":"CEPCI; grades W180/W240/W320"}'::jsonb),
('product_library','Black tea (bulk)','Black tea (bulk)',15,'{"category":"Tea & coffee","hs":"0902.40","note":"Tea Board"}'::jsonb),
('product_library','Coffee, green (not roasted)','Coffee, green (not roasted)',16,'{"category":"Tea & coffee","hs":"0901.11","note":"Coffee Board"}'::jsonb),
('product_library','Frozen shrimp','Frozen shrimp',17,'{"category":"Marine products","hs":"0306.17","note":"MPEDA, EIC health certificate"}'::jsonb),
('product_library','Frozen fish (whole)','Frozen fish (whole)',18,'{"category":"Marine products","hs":"0303.89","note":"MPEDA, EIC"}'::jsonb),
('product_library','Fresh bananas (Nendran etc.)','Fresh bananas (Nendran etc.)',19,'{"category":"Fresh fruit & vegetables","hs":"0803.90","note":"APEDA; phytosanitary"}'::jsonb),
('product_library','Fresh jackfruit','Fresh jackfruit',20,'{"category":"Fresh fruit & vegetables","hs":"0810.90","note":"APEDA; phytosanitary"}'::jsonb),
('product_library','Fresh vegetables (okra, drumstick, etc.)','Fresh vegetables (okra, drumstick, etc.)',21,'{"category":"Fresh fruit & vegetables","hs":"0709.99","note":"APEDA; phytosanitary"}'::jsonb),
('product_library','Banana chips','Banana chips',22,'{"category":"Processed food","hs":"2008.99","note":"FSSAI; APEDA"}'::jsonb),
('product_library','Pickles & curry pastes','Pickles & curry pastes',23,'{"category":"Processed food","hs":"2001.90","note":""}'::jsonb),
('product_library','Rice, milled (e.g. Matta, basmati)','Rice, milled (e.g. Matta, basmati)',24,'{"category":"Rice & grains","hs":"1006.30","note":"Check current DGFT export policy"}'::jsonb),
('product_library','Natural rubber (TSNR)','Natural rubber (TSNR)',25,'{"category":"Rubber & plantation","hs":"4001.22","note":"Rubber Board"}'::jsonb),
('product_library','Coconut shell charcoal','Coconut shell charcoal',26,'{"category":"Charcoal & carbon","hs":"4402.90","note":""}'::jsonb),
('product_library','Activated carbon','Activated carbon',27,'{"category":"Charcoal & carbon","hs":"3802.10","note":""}'::jsonb),
('product_library','Wooden handicrafts','Wooden handicrafts',28,'{"category":"Handicrafts & others","hs":"4420.19","note":"EPCH"}'::jsonb),
('product_library','Ayurvedic medicines','Ayurvedic medicines',29,'{"category":"Handicrafts & others","hs":"3004.90","note":"AYUSH licence; buyer-country registration"}'::jsonb),
('stage','enquiry','Enquiry received',0,'{"open":true,"order":false,"won":false,"lost":false}'::jsonb),
('stage','sample','Sample / specs',1,'{"open":true,"order":false,"won":false,"lost":false}'::jsonb),
('stage','quote','Quotation sent',2,'{"open":true,"order":false,"won":false,"lost":false}'::jsonb),
('stage','nego','Negotiation',3,'{"open":true,"order":false,"won":false,"lost":false}'::jsonb),
('stage','order','Order confirmed (PO / PI)',4,'{"open":true,"order":true,"won":false,"lost":false}'::jsonb),
('stage','sourcing','Sourcing & production',5,'{"open":true,"order":true,"won":false,"lost":false}'::jsonb),
('stage','docs','Documents & inspection',6,'{"open":true,"order":true,"won":false,"lost":false}'::jsonb),
('stage','shipped','Shipped',7,'{"open":true,"order":true,"won":false,"lost":false}'::jsonb),
('stage','paid','Payment received',8,'{"open":true,"order":true,"won":true,"lost":false}'::jsonb),
('stage','won','Closed – won',9,'{"open":false,"order":false,"won":true,"lost":false}'::jsonb),
('stage','lost','Closed – lost',10,'{"open":false,"order":false,"won":false,"lost":true}'::jsonb),
('currency','USD','USD',0,'{}'::jsonb),
('currency','INR','INR',1,'{}'::jsonb),
('currency','AED','AED',2,'{"usd_peg":3.6725}'::jsonb),
('currency','EUR','EUR',3,'{}'::jsonb),
('currency','GBP','GBP',4,'{}'::jsonb),
('currency','SAR','SAR',5,'{"usd_peg":3.75}'::jsonb),
('currency','QAR','QAR',6,'{"usd_peg":3.64}'::jsonb),
('currency','OMR','OMR',7,'{"usd_peg":0.3845}'::jsonb),
('currency','KWD','KWD',8,'{}'::jsonb),
('currency','MYR','MYR',9,'{}'::jsonb),
('currency','THB','THB',10,'{}'::jsonb),
('currency','SGD','SGD',11,'{}'::jsonb),
('currency','BHD','BHD',12,'{"usd_peg":0.376,"hidden_in_forms":true}'::jsonb),
('incoterm','EXW','EXW',0,'{}'::jsonb),
('incoterm','FCA','FCA',1,'{}'::jsonb),
('incoterm','FAS','FAS',2,'{}'::jsonb),
('incoterm','FOB','FOB',3,'{}'::jsonb),
('incoterm','CFR','CFR',4,'{}'::jsonb),
('incoterm','CIF','CIF',5,'{}'::jsonb),
('incoterm','CPT','CPT',6,'{}'::jsonb),
('incoterm','CIP','CIP',7,'{}'::jsonb),
('incoterm','DAP','DAP',8,'{}'::jsonb),
('incoterm','DPU','DPU',9,'{}'::jsonb),
('incoterm','DDP','DDP',10,'{}'::jsonb),
('pay_term','30% advance, 70% against scanned BL','30% advance, 70% against scanned BL',0,'{}'::jsonb),
('pay_term','100% advance','100% advance',1,'{}'::jsonb),
('pay_term','Part advance, balance against BL copy','Part advance, balance against BL copy',2,'{}'::jsonb),
('pay_term','LC at sight','LC at sight',3,'{}'::jsonb),
('pay_term','LC usance','LC usance',4,'{}'::jsonb),
('pay_term','CAD / D/P','CAD / D/P',5,'{}'::jsonb),
('pay_term','D/A','D/A',6,'{}'::jsonb),
('pay_term','Open account','Open account',7,'{}'::jsonb),
('unit','kg','kg',0,'{}'::jsonb),
('unit','MT','MT',1,'{}'::jsonb),
('unit','pcs','pcs',2,'{}'::jsonb),
('unit','cartons','cartons',3,'{}'::jsonb),
('unit','bags','bags',4,'{}'::jsonb),
('unit','containers (20ft)','containers (20ft)',5,'{}'::jsonb),
('unit','containers (40ft)','containers (40ft)',6,'{}'::jsonb),
('unit','litres','litres',7,'{}'::jsonb),
('source','Website enquiry','Website enquiry',0,'{}'::jsonb),
('source','WhatsApp','WhatsApp',1,'{}'::jsonb),
('source','Email','Email',2,'{}'::jsonb),
('source','Phone','Phone',3,'{}'::jsonb),
('source','IndiaMART','IndiaMART',4,'{}'::jsonb),
('source','TradeIndia','TradeIndia',5,'{}'::jsonb),
('source','Alibaba','Alibaba',6,'{}'::jsonb),
('source','Exhibition / trade fair','Exhibition / trade fair',7,'{}'::jsonb),
('source','Referral','Referral',8,'{}'::jsonb),
('source','LinkedIn','LinkedIn',9,'{}'::jsonb),
('source','Export council (EPC)','Export council (EPC)',10,'{}'::jsonb),
('source','Cold outreach','Cold outreach',11,'{}'::jsonb),
('source','Other','Other',12,'{}'::jsonb),
('priority','Hot','Hot',0,'{}'::jsonb),
('priority','Warm','Warm',1,'{}'::jsonb),
('priority','Cold','Cold',2,'{}'::jsonb),
('buyer_type','Importer','Importer',0,'{}'::jsonb),
('buyer_type','Distributor','Distributor',1,'{}'::jsonb),
('buyer_type','Wholesaler','Wholesaler',2,'{}'::jsonb),
('buyer_type','Supermarket / retail chain','Supermarket / retail chain',3,'{}'::jsonb),
('buyer_type','HoReCa','HoReCa',4,'{}'::jsonb),
('buyer_type','Trader','Trader',5,'{}'::jsonb),
('buyer_type','Manufacturer','Manufacturer',6,'{}'::jsonb),
('buyer_type','Other','Other',7,'{}'::jsonb),
('buyer_status','Lead','Lead',0,'{}'::jsonb),
('buyer_status','Contacted','Contacted',1,'{}'::jsonb),
('buyer_status','Qualified','Qualified',2,'{}'::jsonb),
('buyer_status','Active customer','Active customer',3,'{}'::jsonb),
('buyer_status','Dormant','Dormant',4,'{}'::jsonb),
('supplier_type','Manufacturer','Manufacturer',0,'{}'::jsonb),
('supplier_type','Processor','Processor',1,'{}'::jsonb),
('supplier_type','Farmer / FPO','Farmer / FPO',2,'{}'::jsonb),
('supplier_type','Trader / aggregator','Trader / aggregator',3,'{}'::jsonb),
('supplier_type','Cold storage','Cold storage',4,'{}'::jsonb),
('supplier_type','Exporter','Exporter',5,'{}'::jsonb),
('supplier_type','Packaging','Packaging',6,'{}'::jsonb),
('supplier_type','CHA / customs broker','CHA / customs broker',7,'{}'::jsonb),
('supplier_type','Freight forwarder','Freight forwarder',8,'{}'::jsonb),
('supplier_type','Testing lab','Testing lab',9,'{}'::jsonb),
('supplier_type','Transporter','Transporter',10,'{}'::jsonb),
('supplier_type','Other','Other',11,'{}'::jsonb),
('supplier_status','Prospect','Prospect',0,'{}'::jsonb),
('supplier_status','Sample approved','Sample approved',1,'{}'::jsonb),
('supplier_status','Verified','Verified',2,'{}'::jsonb),
('supplier_status','Active','Active',3,'{}'::jsonb),
('supplier_status','On hold','On hold',4,'{}'::jsonb),
('supplier_status','Do not use','Do not use',5,'{}'::jsonb),
('channel','WhatsApp','WhatsApp',0,'{}'::jsonb),
('channel','Call','Call',1,'{}'::jsonb),
('channel','Email','Email',2,'{}'::jsonb),
('channel','Meeting','Meeting',3,'{}'::jsonb),
('channel','Video call','Video call',4,'{}'::jsonb),
('channel','Visit','Visit',5,'{}'::jsonb),
('sourcing_status','Open','Open',0,'{}'::jsonb),
('sourcing_status','Quotes received','Quotes received',1,'{}'::jsonb),
('sourcing_status','Supplier selected','Supplier selected',2,'{}'::jsonb),
('sourcing_status','Closed','Closed',3,'{"closed":true}'::jsonb),
('council','Spices Board India','Spices Board India',0,'{"url":"https://www.indianspices.com","note":"Spices registration (CRES), quality certificates"}'::jsonb),
('council','APEDA','APEDA',1,'{"url":"https://apeda.gov.in","note":"Fresh produce, processed food, rice"}'::jsonb),
('council','MPEDA','MPEDA',2,'{"url":"https://mpeda.gov.in","note":"Marine products"}'::jsonb),
('council','Coir Board','Coir Board',3,'{"url":"https://coirboard.gov.in","note":"Coir fibre and products"}'::jsonb),
('council','CEPCI (Cashew)','CEPCI (Cashew)',4,'{"url":"https://cashewindia.org","note":"Cashew kernels"}'::jsonb),
('council','Tea Board India','Tea Board India',5,'{"url":"https://www.teaboard.gov.in","note":"Tea"}'::jsonb),
('council','Coffee Board','Coffee Board',6,'{"url":"https://www.indiacoffee.org","note":"Coffee"}'::jsonb),
('council','Rubber Board','Rubber Board',7,'{"url":"https://rubberboard.gov.in","note":"Natural rubber"}'::jsonb),
('council','FIEO','FIEO',8,'{"url":"https://www.fieo.org","note":"General RCMC, buyer-seller meets"}'::jsonb),
('council','Export Inspection Council','Export Inspection Council',9,'{"url":"https://eicindia.gov.in","note":"Health certificates (marine, egg, honey…)"}'::jsonb),
('council','Plant Quarantine (PPQS)','Plant Quarantine (PPQS)',10,'{"url":"https://ppqs.gov.in","note":"Phytosanitary certificates"}'::jsonb),
('data_source','DGFT','DGFT',0,'{"url":"https://www.dgft.gov.in","note":"IEC, ITC-HS codes, export policy, certificate of origin"}'::jsonb),
('data_source','ICEGATE','ICEGATE',1,'{"url":"https://www.icegate.gov.in","note":"Shipping bills, bills of entry, duty"}'::jsonb),
('data_source','Indian Trade Portal','Indian Trade Portal',2,'{"url":"https://www.indiantradeportal.in","note":"Tariffs and import rules by destination country and HS code"}'::jsonb),
('data_source','ITC Trade Map','ITC Trade Map',3,'{"url":"https://www.trademap.org","note":"Who imports what, from where, by HS code (free login)"}'::jsonb),
('data_source','UN Comtrade','UN Comtrade',4,'{"url":"https://comtradeplus.un.org","note":"Official import/export statistics by country and HS code"}'::jsonb),
('data_source','EU Access2Markets','EU Access2Markets',5,'{"url":"https://trade.ec.europa.eu/access-to-markets/en/home","note":"EU tariffs, rules of origin, product requirements"}'::jsonb),
('data_source','EU pesticide MRL database','EU pesticide MRL database',6,'{"url":"https://food.ec.europa.eu/plants/pesticides/eu-pesticides-database_en","note":"Residue limits for spices, fruit, tea"}'::jsonb),
('data_source','Dubai Customs','Dubai Customs',7,'{"url":"https://www.dubaicustoms.gov.ae","note":"UAE tariffs and procedures"}'::jsonb),
('data_source','Dubai Chamber','Dubai Chamber',8,'{"url":"https://www.dubaichamber.com","note":"UAE company directory, trade missions"}'::jsonb),
('data_source','MATRADE','MATRADE',9,'{"url":"https://www.matrade.gov.my","note":"Malaysian importers and trade events"}'::jsonb),
('data_source','Thailand DITP','Thailand DITP',10,'{"url":"https://www.ditp.go.th","note":"Thai trade promotion, importer directories"}'::jsonb),
('data_source','Kerala Industries (KSIDC)','Kerala Industries (KSIDC)',11,'{"url":"https://www.ksidc.org","note":"Kerala suppliers and industrial parks"}'::jsonb),
('official_link','Indian Trade Portal','Indian Trade Portal',0,'{"url":"https://indiantradeportal.in/","note":"Tariff, GST, RoDTEP, drawback and import rules by HS code"}'::jsonb),
('official_link','SPS-TBT alerts','SPS-TBT alerts',1,'{"url":"https://indiantradeportal.in/alerts_implemented_spstbt.jsp?lang=0","note":"New food-safety and technical rules notified by importing countries"}'::jsonb),
('official_link','EU alerts (RASFF)','EU alerts (RASFF)',2,'{"url":"https://indiantradeportal.in/vs.jsp?lang=0&id=0,959,10581,39785","note":"Border rejections and alerts in the EU, useful for spices"}'::jsonb),
('official_link','Finding tariffs and benefits','Finding tariffs and benefits',3,'{"url":"https://indiantradeportal.in/vs.jsp?lang=0&id=0,656","note":"Guide to reading tariffs and export benefits"}'::jsonb),
('official_link','Export schemes','Export schemes',4,'{"url":"https://indiantradeportal.in/vs.jsp?lang=0&id=0,31,40005","note":"RoDTEP, interest subvention and other schemes"}'::jsonb),
('official_link','Banking rules for exporters','Banking rules for exporters',5,'{"url":"https://indiantradeportal.in/vs.jsp?lang=0&id=0,39983,39999","note":"Export realisation, advances, FEMA"}'::jsonb),
('official_link','Trade agreements (FTAs)','Trade agreements (FTAs)',6,'{"url":"https://www.commerce.gov.in/#/international-trade/trade-agreements","note":"Preferential duty with UAE CEPA, ASEAN and others"}'::jsonb),
('official_link','Trade queries from missions','Trade queries from missions',7,'{"url":"https://indiantradeportal.in/vs.jsp?lang=0&id=0,25,3091","note":"Buyer and tender enquiries from Indian embassies"}'::jsonb),
('official_link','Export promotion bodies','Export promotion bodies',8,'{"url":"https://indiantradeportal.in/vs.jsp?lang=0&id=0,31,223","note":"EPCs and boards (Spices Board, APEDA, MPEDA, Cashew EPC)"}'::jsonb),
('official_link','ICEGATE','ICEGATE',9,'{"url":"https://www.icegate.gov.in/Webappl/","note":"Customs duty calculator, shipping bill status, IGST refund status"}'::jsonb),
('official_link','CBIC customs manual','CBIC customs manual',10,'{"url":"https://www.cbic.gov.in/entities/cbic-content-mst/NzE%3D","note":"Customs procedures and notifications"}'::jsonb),
('official_link','TradeStat export data bank','TradeStat export data bank',11,'{"url":"https://tradestat.commerce.gov.in/eidb/commodity_wise_export","note":"India''s export figures by HS code and country"}'::jsonb),
('official_link','Global tenders','Global tenders',12,'{"url":"https://tenders.indiantradeportal.in/","note":"Tenders listed on the Indian Trade Portal"}'::jsonb),
('container','20ft standard','20ft standard',0,'{"cbm":33.2,"payload_kg":28200}'::jsonb),
('container','40ft standard','40ft standard',1,'{"cbm":67.7,"payload_kg":26700}'::jsonb),
('container','40ft high cube','40ft high cube',2,'{"cbm":76.4,"payload_kg":26500}'::jsonb),
('container','20ft reefer','20ft reefer',3,'{"cbm":28.3,"payload_kg":27400}'::jsonb),
('container','40ft reefer HC','40ft reefer HC',4,'{"cbm":67.3,"payload_kg":29000}'::jsonb),
('lc_item','lc01','Beneficiary name and address match our IEC and bank records exactly',0,'{"group":"Terms"}'::jsonb),
('lc_item','lc02','Amount, currency and tolerance (±%) cover the contract quantity',1,'{"group":"Terms"}'::jsonb),
('lc_item','lc03','Incoterm and named port match the contract',2,'{"group":"Terms"}'::jsonb),
('lc_item','lc04','Latest shipment date and expiry leave enough time for sourcing and lab tests',3,'{"group":"Terms"}'::jsonb),
('lc_item','lc05','Partial shipment and transhipment allowed or not, as we need',4,'{"group":"Terms"}'::jsonb),
('lc_item','lc06','Available with a bank in India (ideally our bank), not only at the issuing bank',5,'{"group":"Terms"}'::jsonb),
('lc_item','lc07','Confirmation added if the issuing bank or country is a risk',6,'{"group":"Terms"}'::jsonb),
('lc_item','lc08','No clauses we cannot meet (inspection by a named agency, certificates nobody issues)',7,'{"group":"Terms"}'::jsonb),
('lc_item','lc09','Commercial invoice: goods description word for word as in the LC',8,'{"group":"Invoice"}'::jsonb),
('lc_item','lc10','Invoice amount does not exceed the LC amount; signed if the LC asks',9,'{"group":"Invoice"}'::jsonb),
('lc_item','lc11','Packing list and weight certificate agree with the invoice',10,'{"group":"Invoice"}'::jsonb),
('lc_item','lc12','Full set of clean on-board bills of lading, dated within the shipment window',11,'{"group":"Transport"}'::jsonb),
('lc_item','lc13','Consignee and notify party exactly as the LC says (for example ''to order of issuing bank'')',12,'{"group":"Transport"}'::jsonb),
('lc_item','lc14','Port of loading and discharge as named in the LC',13,'{"group":"Transport"}'::jsonb),
('lc_item','lc15','Freight marked prepaid (CFR/CIF) or collect (FOB)',14,'{"group":"Transport"}'::jsonb),
('lc_item','lc16','Insurance policy for 110% of CIF value, same currency, dated on or before the BL (CIF/CIP only)',15,'{"group":"Certificates"}'::jsonb),
('lc_item','lc17','Certificate of origin from the body the LC names (EPC, chamber, or preferential COO)',16,'{"group":"Certificates"}'::jsonb),
('lc_item','lc18','Phytosanitary certificate and fumigation certificate',17,'{"group":"Certificates"}'::jsonb),
('lc_item','lc19','Lab / quality certificate (aflatoxin, pesticide residue, Sudan dye) if required',18,'{"group":"Certificates"}'::jsonb),
('lc_item','lc20','Beneficiary certificate or shipment advice sent to the buyer, if required',19,'{"group":"Certificates"}'::jsonb),
('lc_item','lc21','Documents presented within the presentation period and before LC expiry',20,'{"group":"Presentation"}'::jsonb),
('lc_item','lc22','Names, numbers, dates and marks are the same across every document',21,'{"group":"Presentation"}'::jsonb),
('lc_item','lc23','Bill of exchange (draft) drawn correctly, if the LC calls for one',22,'{"group":"Presentation"}'::jsonb),
('hs_code','0904.11','Black pepper, whole (neither crushed nor ground)',0,'{"code":"0904.11"}'::jsonb),
('hs_code','0904.12','Pepper, crushed or ground',1,'{"code":"0904.12"}'::jsonb),
('hs_code','0904.21','Dried chillies / capsicum, whole (Teja: ITC-HS 09042110)',2,'{"code":"0904.21"}'::jsonb),
('hs_code','0904.22','Chilli powder, crushed or ground',3,'{"code":"0904.22"}'::jsonb),
('hs_code','0908.31','Cardamom (small/green), whole',4,'{"code":"0908.31"}'::jsonb),
('hs_code','0910.30','Turmeric',5,'{"code":"0910.30"}'::jsonb),
('hs_code','0910.11','Ginger, whole',6,'{"code":"0910.11"}'::jsonb),
('hs_code','0906.11','Cinnamon (Ceylon)',7,'{"code":"0906.11"}'::jsonb),
('hs_code','0906.19','Cassia / other cinnamon',8,'{"code":"0906.19"}'::jsonb),
('hs_code','0907.10','Cloves, whole',9,'{"code":"0907.10"}'::jsonb),
('hs_code','0908.11','Nutmeg, whole',10,'{"code":"0908.11"}'::jsonb),
('hs_code','0908.21','Mace, whole',11,'{"code":"0908.21"}'::jsonb),
('hs_code','0909.31','Cumin seeds, whole',12,'{"code":"0909.31"}'::jsonb),
('hs_code','0909.21','Coriander seeds, whole',13,'{"code":"0909.21"}'::jsonb),
('hs_code','0910.99','Other spices and mixtures',14,'{"code":"0910.99"}'::jsonb),
('hs_code','0801.32','Cashew kernels, shelled',15,'{"code":"0801.32"}'::jsonb),
('hs_code','0801.31','Cashew nuts, in shell',16,'{"code":"0801.31"}'::jsonb),
('hs_code','0801.11','Desiccated coconut',17,'{"code":"0801.11"}'::jsonb),
('hs_code','0801.19','Coconut, fresh (other)',18,'{"code":"0801.19"}'::jsonb),
('hs_code','1513.11','Coconut oil, crude',19,'{"code":"1513.11"}'::jsonb),
('hs_code','1513.19','Coconut oil, refined',20,'{"code":"1513.19"}'::jsonb),
('hs_code','5305.00','Coir fibre',21,'{"code":"5305.00"}'::jsonb),
('hs_code','5702.20','Coir floor coverings',22,'{"code":"5702.20"}'::jsonb),
('hs_code','0901.11','Coffee, not roasted, not decaffeinated',23,'{"code":"0901.11"}'::jsonb),
('hs_code','0902.30','Black tea, packets up to 3 kg',24,'{"code":"0902.30"}'::jsonb),
('hs_code','0902.40','Black tea, bulk',25,'{"code":"0902.40"}'::jsonb),
('hs_code','1006.30','Rice, semi or wholly milled (basmati and non-basmati)',26,'{"code":"1006.30"}'::jsonb),
('hs_code','0306.17','Shrimps and prawns, frozen',27,'{"code":"0306.17"}'::jsonb),
('hs_code','0303.89','Other fish, frozen',28,'{"code":"0303.89"}'::jsonb),
('hs_code','0803.90','Bananas, fresh',29,'{"code":"0803.90"}'::jsonb),
('hs_code','0804.50','Mangoes, fresh or dried',30,'{"code":"0804.50"}'::jsonb),
('hs_code','0807.20','Papaya, fresh',31,'{"code":"0807.20"}'::jsonb),
('hs_code','4001.22','Natural rubber (TSNR)',32,'{"code":"4001.22"}'::jsonb),
('hs_code','2106.90','Food preparations n.e.s.',33,'{"code":"2106.90"}'::jsonb),
('hs_code','0713.10','Peas, dried',34,'{"code":"0713.10"}'::jsonb),
('hs_code','1207.40','Sesame seeds',35,'{"code":"1207.40"}'::jsonb),
('hs_code','0910.12','Ginger, crushed or ground',36,'{"code":"0910.12"}'::jsonb),
('hs_code','2009.89','Other fruit juices',37,'{"code":"2009.89"}'::jsonb),
('doc_rule','d001','IEC and AD code registered on ICEGATE',0,'{"dir":"Export","grp":"base"}'::jsonb),
('doc_rule','d002','Proforma invoice issued',1,'{"dir":"Export","grp":"base"}'::jsonb),
('doc_rule','d003','Buyer PO / signed sales contract',2,'{"dir":"Export","grp":"base"}'::jsonb),
('doc_rule','d004','Payment received or LC checked',3,'{"dir":"Export","grp":"base"}'::jsonb),
('doc_rule','d005','Commercial invoice',4,'{"dir":"Export","grp":"base"}'::jsonb),
('doc_rule','d006','Packing list',5,'{"dir":"Export","grp":"base"}'::jsonb),
('doc_rule','d007','Shipping bill filed (ICEGATE)',6,'{"dir":"Export","grp":"base"}'::jsonb),
('doc_rule','d008','Bill of lading / airway bill',7,'{"dir":"Export","grp":"base"}'::jsonb),
('doc_rule','d009','Certificate of origin',8,'{"dir":"Export","grp":"base"}'::jsonb),
('doc_rule','d010','Marine insurance certificate',9,'{"dir":"Export","grp":"base","incoterm":["CIF","CIP"]}'::jsonb),
('doc_rule','d011','Spices Board registration (CRES) + quality/analysis certificate',10,'{"dir":"Export","grp":"prod","category":["Spices"]}'::jsonb),
('doc_rule','d012','Lab tests: aflatoxin, Sudan dye, pesticide residues (critical for EU / US)',11,'{"dir":"Export","grp":"prod","category":["Spices"]}'::jsonb),
('doc_rule','d013','Phytosanitary certificate',12,'{"dir":"Export","grp":"prod","category":["Spices","Fresh fruit & vegetables","Rice & grains","Cashew & nuts"]}'::jsonb),
('doc_rule','d014','APEDA RCMC',13,'{"dir":"Export","grp":"prod","category":["Fresh fruit & vegetables","Rice & grains"]}'::jsonb),
('doc_rule','d015','FSSAI licence + APEDA RCMC',14,'{"dir":"Export","grp":"prod","category":["Processed food"]}'::jsonb),
('doc_rule','d016','Lab report (micro / aflatoxin as needed)',15,'{"dir":"Export","grp":"prod","category":["Processed food"]}'::jsonb),
('doc_rule','d017','MPEDA registration',16,'{"dir":"Export","grp":"prod","category":["Marine products"]}'::jsonb),
('doc_rule','d018','EIC health certificate',17,'{"dir":"Export","grp":"prod","category":["Marine products"]}'::jsonb),
('doc_rule','d019','CEPCI RCMC',18,'{"dir":"Export","grp":"prod","category":["Cashew & nuts"]}'::jsonb),
('doc_rule','d020','Tea Board / Coffee Board registration',19,'{"dir":"Export","grp":"prod","category":["Tea & coffee"]}'::jsonb),
('doc_rule','d021','Coir Board RCMC (coir) / FSSAI (edible)',20,'{"dir":"Export","grp":"prod","category":["Coconut & coir"]}'::jsonb),
('doc_rule','d022','Chamber-attested COO + invoice legalisation if buyer asks',21,'{"dir":"Export","grp":"mkt","region":["UAE & GCC"]}'::jsonb),
('doc_rule','d023','Arabic label artwork approved (retail food)',22,'{"dir":"Export","grp":"mkt","region":["UAE & GCC"]}'::jsonb),
('doc_rule','d024','Halal certificate (if food)',23,'{"dir":"Export","grp":"mkt","region":["UAE & GCC"]}'::jsonb),
('doc_rule','d025','Pesticide residue (MRL) report from NABL lab',24,'{"dir":"Export","grp":"mkt","region":["Europe & UK"]}'::jsonb),
('doc_rule','d026','REX statement on origin on invoice (GSP / DCTS)',25,'{"dir":"Export","grp":"mkt","region":["Europe & UK"]}'::jsonb),
('doc_rule','d027','Pre-notification by importer (CHED / IPAFFS) where required',26,'{"dir":"Export","grp":"mkt","region":["Europe & UK"]}'::jsonb),
('doc_rule','d028','Importer''s import permit (MAQIS / Thai DOA / SFA)',27,'{"dir":"Export","grp":"mkt","region":["Southeast Asia"]}'::jsonb),
('doc_rule','d029','Halal certificate (Malaysia / Indonesia food)',28,'{"dir":"Export","grp":"mkt","region":["Southeast Asia"]}'::jsonb),
('doc_rule','d030','FDA facility registration + Prior Notice',29,'{"dir":"Export","grp":"mkt","market":["United States"]}'::jsonb),
('doc_rule','d031','Pre-shipment inspection (SGS / Bureau Veritas), if agreed',30,'{"dir":"Export","grp":"base"}'::jsonb),
('doc_rule','d032','RoDTEP / duty drawback claimed on shipping bill',31,'{"dir":"Export","grp":"base"}'::jsonb),
('doc_rule','d033','Export proceeds realised (e-BRC)',32,'{"dir":"Export","grp":"base"}'::jsonb),
('doc_rule','d034','IEC valid for imports',33,'{"dir":"Import","grp":"base"}'::jsonb),
('doc_rule','d035','Supplier proforma invoice',34,'{"dir":"Import","grp":"base"}'::jsonb),
('doc_rule','d036','Payment / LC opened',35,'{"dir":"Import","grp":"base"}'::jsonb),
('doc_rule','d037','Commercial invoice & packing list from supplier',36,'{"dir":"Import","grp":"base"}'::jsonb),
('doc_rule','d038','Bill of lading / airway bill',37,'{"dir":"Import","grp":"base"}'::jsonb),
('doc_rule','d039','Certificate of origin (for FTA duty benefit)',38,'{"dir":"Import","grp":"base"}'::jsonb),
('doc_rule','d040','Bill of entry filed (ICEGATE)',39,'{"dir":"Import","grp":"base"}'::jsonb),
('doc_rule','d041','Customs duty paid',40,'{"dir":"Import","grp":"base"}'::jsonb),
('doc_rule','d042','FSSAI import clearance',41,'{"dir":"Import","grp":"prod","category":["Spices","Fresh fruit & vegetables","Processed food","Cashew & nuts","Tea & coffee","Rice & grains","Marine products"]}'::jsonb),
('doc_rule','d043','Plant quarantine import permit (agri items)',42,'{"dir":"Import","grp":"prod","category":["Spices","Fresh fruit & vegetables","Processed food","Cashew & nuts","Tea & coffee","Rice & grains","Marine products"]}'::jsonb),
('doc_rule','d044','Goods cleared and received',43,'{"dir":"Import","grp":"base"}'::jsonb)
on conflict (list, value) do nothing;

insert into public.app_settings (key, value) values
('tool_defaults', '{"cL":60,"cW":40,"cH":30,"cGw":26,"cNw":25,"cN":560,"cFac":85,"qty":14,"buy":175,"loss":2,"clean":6,"pack":4,"inland":55000,"lab":18000,"cha":22000,"docs":9000,"fin":1,"fx":"","margin":8,"frt":1200,"insr":0.15,"quote":"","dMode":"india","dCif":"","dCur":"USD","dFx":"","dBcd":30,"dSws":10,"dIgst":5,"dOther":0,"dClear":25000,"dClear2":0,"dKg":"","dDuty":5,"dVat":5,"iFob":"","iFx":"","iRod":"","iDbk":"","iRoute":"lut","iIgst":5,"iItc":"","nVal":"","nUp":10,"nRate":0.15,"nGst":18,"fxAmt":1000,"fxFrom":"USD","fxTo":"INR","uAmt":1,"uFrom":"MT","tEtd":"","tTransit":7,"tEnq":"","lc":{},"lcNo":"","lcExp":"","lcShip":"","lcDays":21,"dt":"Commercial invoice","dInco":"FOB","dCurr":"USD","dEnq":"","lines":[{"desc":"","hs":"","pk":"","nw":"","gw":"","qty":"","unit":"MT","price":""}],"hsQ":""}'::jsonb),
('company', '{"name":"Alcanza Global Exim","tagline":"Export from Kerala, import from the Gulf, Europe and Southeast Asia"}'::jsonb)
on conflict (key) do nothing;

-- 6. Incoterm notes and sea transit times
update public.lookups set meta = meta || '{"seller_pays": "Goods ready at your warehouse", "use": "Rare for exports; buyer handles Indian export clearance"}'::jsonb where list='incoterm' and value='EXW' and not (meta ? 'seller_pays');
update public.lookups set meta = meta || '{"seller_pays": "Goods loaded on vessel at Cochin / Tuticorin", "use": "Most common for bulk spices and coir"}'::jsonb where list='incoterm' and value='FOB' and not (meta ? 'seller_pays');
update public.lookups set meta = meta || '{"seller_pays": "Sea freight to destination port", "use": "Gulf buyers often ask CFR Jebel Ali"}'::jsonb where list='incoterm' and value='CFR' and not (meta ? 'seller_pays');
update public.lookups set meta = meta || '{"seller_pays": "Freight + marine insurance to destination port", "use": "Needed when the buyer''s LC asks for an insurance certificate"}'::jsonb where list='incoterm' and value='CIF' and not (meta ? 'seller_pays');
update public.lookups set meta = meta || '{"seller_pays": "Carriage + insurance to named place (any mode)", "use": "Air shipments of fresh produce"}'::jsonb where list='incoterm' and value='CIP' and not (meta ? 'seller_pays');
update public.lookups set meta = meta || '{"seller_pays": "Delivered to buyer''s place, import duty unpaid", "use": "Small retail orders, courier"}'::jsonb where list='incoterm' and value='DAP' and not (meta ? 'seller_pays');
update public.lookups set meta = meta || '{"seller_pays": "Delivered with import duty paid", "use": "Only with a trusted partner in the destination"}'::jsonb where list='incoterm' and value='DDP' and not (meta ? 'seller_pays');
insert into public.lookups (list, value, label, sort, meta) values
('transit_time','UAE / Oman','UAE / Oman',0,'{"days": 6}'::jsonb),
('transit_time','Saudi Arabia, Qatar, Kuwait, Bahrain','Saudi Arabia, Qatar, Kuwait, Bahrain',1,'{"days": 9}'::jsonb),
('transit_time','Malaysia / Singapore','Malaysia / Singapore',2,'{"days": 14}'::jsonb),
('transit_time','Thailand','Thailand',3,'{"days": 18}'::jsonb),
('transit_time','Europe, North','Europe, North',4,'{"days": 28}'::jsonb),
('transit_time','Europe, Mediterranean','Europe, Mediterranean',5,'{"days": 22}'::jsonb),
('transit_time','USA East Coast','USA East Coast',6,'{"days": 35}'::jsonb)
on conflict (list, value) do nothing;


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
