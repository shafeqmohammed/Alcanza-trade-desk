-- Alcanza Trade Desk v1.8: photos, videos and files on buyers, suppliers and enquiries, plus the company document vault.
-- Run once in Supabase: SQL Editor > New query > paste all > Run. Safe to run again.
-- Needs 01, 04, 05 and 08 first.
--
-- Who can do what (enforced by the database and Supabase Storage, not only by the app):
--   * Every active team member can upload files and see them as watermarked previews.
--   * Only admins and managers can read the original files: download them or make an expiring share link.
--   * Staff cannot fetch an original even with their own login and the Supabase API, because the storage
--     rule below only lets admins and managers read anything under "orig/".
-- Honest limit: anything shown on a screen can be photographed or screenshotted. The watermark carries the
-- viewer's name and the time so a leaked picture can be traced back.

-- 1. The file list (one row per uploaded file)
create table if not exists public.attachments (
  id uuid primary key default gen_random_uuid(),
  entity text not null check (entity in ('buyers','suppliers','enquiries','certificates','company','samples','products')),
  entity_id text,
  kind text not null check (kind in ('photo','video','document')),
  title text not null,
  category text,
  notes text,
  file_name text not null,
  mime text,
  size bigint,
  orig_path text not null,
  preview_pages int not null default 0,     -- watermarked page images: preview/<id>/p1.jpg … pN.jpg
  preview_video text,                       -- watermarked video: preview/<id>/v.mp4 or v.webm
  has_thumb boolean not null default false, -- preview/<id>/thumb.jpg
  preview_note text,
  created_by uuid references public.profiles(id) default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists attachments_entity on public.attachments (entity, entity_id);
alter table public.attachments enable row level security;

drop policy if exists "staff see files" on public.attachments;
create policy "staff see files" on public.attachments for select using (public.is_staff());
drop policy if exists "staff add files" on public.attachments;
create policy "staff add files" on public.attachments for insert with check (public.is_staff() and created_by = auth.uid());
drop policy if exists "owner or manager edits files" on public.attachments;
create policy "owner or manager edits files" on public.attachments for update
  using (public.can_manage() or (public.is_staff() and created_by = auth.uid()))
  with check (public.can_manage() or (public.is_staff() and created_by = auth.uid()));
drop policy if exists "owner or manager removes files" on public.attachments;
create policy "owner or manager removes files" on public.attachments for delete
  using (public.can_manage() or (public.is_staff() and created_by = auth.uid()));
grant select, insert, update, delete on public.attachments to authenticated;

create or replace function public.touch_attachment() returns trigger
language plpgsql set search_path = public as $$
begin
  new.updated_at = now();
  if tg_op = 'UPDATE' then  -- where the file lives never changes after upload
    new.orig_path = old.orig_path; new.created_by = old.created_by; new.created_at = old.created_at;
  end if;
  return new;
end $$;
drop trigger if exists touch on public.attachments;
create trigger touch before insert or update on public.attachments for each row execute function public.touch_attachment();

-- 2. Who opened, downloaded or shared what (managers see it in the viewer)
create table if not exists public.file_log (
  id bigint generated always as identity primary key,
  attachment_id uuid references public.attachments(id) on delete cascade,
  action text not null check (action in ('view','download','share')),
  detail text,
  user_id uuid references public.profiles(id) default auth.uid(),
  at timestamptz not null default now()
);
alter table public.file_log enable row level security;
drop policy if exists "staff log" on public.file_log;
create policy "staff log" on public.file_log for insert with check (public.is_staff() and user_id = auth.uid()
  and (action = 'view' or public.can_manage()));
drop policy if exists "managers read log" on public.file_log;
create policy "managers read log" on public.file_log for select using (public.can_manage());
grant select, insert on public.file_log to authenticated;

-- 3. Private storage bucket. Originals under orig/, watermarked previews under preview/.
insert into storage.buckets (id, name, public, file_size_limit)
values ('vault', 'vault', false, 52428800)  -- 50 MB per file (the Supabase Free plan limit)
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit;

drop policy if exists "vault previews: team can view" on storage.objects;
create policy "vault previews: team can view" on storage.objects for select to authenticated
  using (bucket_id = 'vault' and (storage.foldername(name))[1] = 'preview' and public.is_staff());

drop policy if exists "vault originals: admins and managers only" on storage.objects;
create policy "vault originals: admins and managers only" on storage.objects for select to authenticated
  using (bucket_id = 'vault' and public.can_manage());

drop policy if exists "vault: team can upload" on storage.objects;
create policy "vault: team can upload" on storage.objects for insert to authenticated
  with check (bucket_id = 'vault' and (storage.foldername(name))[1] in ('orig','preview') and public.is_staff());

drop policy if exists "vault: uploader or manager can delete" on storage.objects;
create policy "vault: uploader or manager can delete" on storage.objects for delete to authenticated
  using (bucket_id = 'vault' and (public.can_manage() or (public.is_staff() and owner_id = auth.uid()::text)));
-- No update policy on purpose: nobody can overwrite a stored file.

-- 4. Document categories for the vault (edit them in the app: Settings & team > Lists & reference data)
insert into public.lookups (list, value, label, sort, meta) values
('doc_category','Certification','Certification',0,'{}'),
('doc_category','License / registration','License / registration',1,'{}'),
('doc_category','Company document','Company document (incorporation, PAN, GST)',2,'{}'),
('doc_category','Bank','Bank (AD code, account letters)',3,'{}'),
('doc_category','Insurance','Insurance',4,'{}'),
('doc_category','Lab report','Lab report',5,'{}'),
('doc_category','Product sheet','Product sheet / specification',6,'{}'),
('doc_category','Contract','Contract / agreement',7,'{}'),
('doc_category','Photo','Photo (warehouse, product, packing)',8,'{}'),
('doc_category','Other','Other',9,'{}')
on conflict (list, value) do nothing;

-- 5. Live updates
do $$ begin
  alter publication supabase_realtime add table public.attachments;
exception when duplicate_object then null; end $$;
