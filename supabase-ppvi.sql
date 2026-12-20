-- =====================================================================
-- Perkumpulan Pendidik Vokasi Indonesia — skema database Supabase
-- Cara pakai: Supabase Dashboard > SQL Editor > New query >
-- tempel seluruh isi file ini > Run. Aman dijalankan ulang.
--
-- KEAMANAN: Row Level Security (RLS) aktif di semua tabel.
-- Pengunjung hanya bisa MEMBACA konten publik. Data anggota
-- (email, WA, NIP) TIDAK bisa dibaca publik. Hanya akun berperan
-- admin yang bisa mengubah konten lewat Panel Pengelola.
-- =====================================================================

create extension if not exists pgcrypto;

-- ---------- Tabel ----------
create table if not exists public.ppvi_settings (
  key text primary key,
  value text not null default ''
);

create table if not exists public.ppvi_programs (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  description text not null default '',
  icon text not null default 'sparkles',
  sort int not null default 0,
  created_at timestamptz not null default now()
);

create table if not exists public.ppvi_events (
  id uuid primary key default gen_random_uuid(),
  kind text not null default 'kegiatan' check (kind in ('kegiatan','berita')),
  title text not null,
  category text not null default '',
  date date,
  time text not null default '',
  location text not null default '',
  description text not null default '',
  cover_url text not null default '',
  registration_open boolean not null default true,
  quota int not null default 0,
  created_at timestamptz not null default now()
);

create table if not exists public.ppvi_materials (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  category text not null default 'Modul Ajar',
  level text not null default '',
  description text not null default '',
  url text not null default '',
  file_name text not null default '',
  created_at timestamptz not null default now()
);

create table if not exists public.ppvi_gallery (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  caption text not null default '',
  image_url text not null default '',
  created_at timestamptz not null default now()
);

-- Slider gambar beranda: foto diunggah admin ke bucket ppvi-media.
create table if not exists public.ppvi_slides (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  caption text not null default '',
  date date,
  image_url text not null default '',
  sort int not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.ppvi_videos (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  youtube_id text not null,
  description text not null default '',
  date date,
  created_at timestamptz not null default now()
);

-- Profil anggota, terhubung ke akun login Supabase Auth.
create table if not exists public.ppvi_profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text not null default '',
  name text not null default '',
  school text not null default '',
  city text not null default '',
  phone text not null default '',
  nip text not null default '',
  role text not null default 'member' check (role in ('member','admin')),
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  created_at timestamptz not null default now()
);

create table if not exists public.ppvi_registrations (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.ppvi_events(id) on delete cascade,
  member_id uuid not null references public.ppvi_profiles(id) on delete cascade,
  status text not null default 'terdaftar' check (status in ('terdaftar','hadir','tidak_hadir')),
  certificate_no text,
  certificate_issued_at timestamptz,
  created_at timestamptz not null default now(),
  unique (event_id, member_id)
);

create table if not exists public.ppvi_messages (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 1 and 100),
  email text not null default '' check (char_length(email) <= 120),
  message text not null check (char_length(message) between 1 and 2000),
  is_read boolean not null default false,
  created_at timestamptz not null default now()
);


-- Konten generik + catatan aktivitas pengelola.
create table if not exists public.ppvi_content (
  id uuid primary key default gen_random_uuid(),
  key text not null default '',
  title text not null default '',
  body text not null default '',
  sort int not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.ppvi_activity (
  id uuid primary key default gen_random_uuid(),
  actor_email text not null default '',
  action text not null default '',
  detail text not null default '',
  created_at timestamptz not null default now()
);
alter table public.ppvi_content  add column if not exists photo_url text not null default '';

-- ---------- Fungsi bantu ----------
create or replace function public.ppvi_is_admin()
returns boolean language sql security definer set search_path = public stable as $$
  select exists (select 1 from public.ppvi_profiles where id = auth.uid() and role = 'admin');
$$;

create or replace function public.ppvi_is_approved_member()
returns boolean language sql security definer set search_path = public stable as $$
  select exists (select 1 from public.ppvi_profiles where id = auth.uid() and status = 'approved');
$$;

create or replace function public.ppvi_event_has_quota(p_event uuid)
returns boolean language sql security definer set search_path = public stable as $$
  select coalesce((select quota = 0 or (select count(*) from public.ppvi_registrations r where r.event_id = p_event) < quota
                   from public.ppvi_events where id = p_event), false);
$$;

-- Statistik publik: hanya angka, tanpa data pribadi anggota.
create or replace function public.ppvi_get_public_stats()
returns table (members bigint, events bigint, materials bigint, certificates bigint)
language sql security definer set search_path = public stable as $$
  select
    (select count(*) from public.ppvi_profiles where status = 'approved'),
    (select count(*) from public.ppvi_events where kind = 'kegiatan'),
    (select count(*) from public.ppvi_materials),
    (select count(*) from public.ppvi_registrations where certificate_no is not null);
$$;

create or replace function public.ppvi_get_registration_counts()
returns table (event_id uuid, registered bigint)
language sql security definer set search_path = public stable as $$
  select r.event_id, count(*) from public.ppvi_registrations r group by r.event_id;
$$;

revoke all on function public.ppvi_get_public_stats() from public;
revoke all on function public.ppvi_get_registration_counts() from public;
grant execute on function public.ppvi_get_public_stats() to anon, authenticated;
grant execute on function public.ppvi_get_registration_counts() to anon, authenticated;

-- Profil ppvi_profiles dibuat otomatis oleh website saat anggota pertama login
-- (project Supabase dipakai bersama situs lain, jadi TIDAK ada trigger auth baru
-- agar pendaftar situs lain tidak ikut membuat profil PPVI, begitu pula sebaliknya).

-- Anggota tidak boleh menaikkan peran/status dirinya sendiri.
create or replace function public.ppvi_protect_profile()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and not public.ppvi_is_admin() then
    new.role := old.role;
    new.status := old.status;
    new.email := old.email;
  end if;
  return new;
end;
$$;

drop trigger if exists ppvi_protect_profile_trg on public.ppvi_profiles;
create trigger ppvi_protect_profile_trg
  before update on public.ppvi_profiles
  for each row execute function public.ppvi_protect_profile();

-- Anggota tidak boleh mengubah status kehadiran / sertifikatnya.
create or replace function public.ppvi_protect_registration()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and not public.ppvi_is_admin() then
    new.status := old.status;
    new.certificate_no := old.certificate_no;
    new.certificate_issued_at := old.certificate_issued_at;
    new.event_id := old.event_id;
    new.member_id := old.member_id;
  end if;
  return new;
end;
$$;

drop trigger if exists ppvi_protect_registration_trg on public.ppvi_registrations;
create trigger ppvi_protect_registration_trg
  before update on public.ppvi_registrations
  for each row execute function public.ppvi_protect_registration();

-- ---------- Row Level Security ----------
alter table public.ppvi_settings      enable row level security;
alter table public.ppvi_programs      enable row level security;
alter table public.ppvi_events        enable row level security;
alter table public.ppvi_materials     enable row level security;
alter table public.ppvi_gallery       enable row level security;
alter table public.ppvi_slides        enable row level security;
alter table public.ppvi_videos        enable row level security;
alter table public.ppvi_profiles      enable row level security;
alter table public.ppvi_registrations enable row level security;
alter table public.ppvi_messages      enable row level security;
alter table public.ppvi_content       enable row level security;
alter table public.ppvi_activity      enable row level security;

-- Konten publik: semua boleh membaca, hanya admin boleh menulis.
do $$
declare t text;
begin
  foreach t in array array['ppvi_settings','ppvi_programs','ppvi_events','ppvi_materials','ppvi_gallery','ppvi_slides','ppvi_videos','ppvi_content'] loop
    execute format('drop policy if exists %I on public.%I', t || '_public_read', t);
    execute format('create policy %I on public.%I for select using (true)', t || '_public_read', t);
    execute format('drop policy if exists %I on public.%I', t || '_admin_write', t);
    execute format('create policy %I on public.%I for all using (public.ppvi_is_admin()) with check (public.ppvi_is_admin())', t || '_admin_write', t);
  end loop;
end $$;

-- Profil: hanya pemiliknya dan admin. Publik tidak bisa membaca.
drop policy if exists ppvi_profiles_select on public.ppvi_profiles;
create policy ppvi_profiles_select on public.ppvi_profiles
  for select using (id = auth.uid() or public.ppvi_is_admin());
drop policy if exists ppvi_profiles_insert on public.ppvi_profiles;
create policy ppvi_profiles_insert on public.ppvi_profiles
  for insert with check (id = auth.uid() and role = 'member' and status = 'pending');
drop policy if exists ppvi_profiles_update on public.ppvi_profiles;
create policy ppvi_profiles_update on public.ppvi_profiles
  for update using (id = auth.uid() or public.ppvi_is_admin())
  with check (id = auth.uid() or public.ppvi_is_admin());
drop policy if exists ppvi_profiles_delete on public.ppvi_profiles;
create policy ppvi_profiles_delete on public.ppvi_profiles
  for delete using (public.ppvi_is_admin());

-- Pendaftaran: anggota terverifikasi mendaftar untuk dirinya sendiri.
drop policy if exists ppvi_registrations_select on public.ppvi_registrations;
create policy ppvi_registrations_select on public.ppvi_registrations
  for select using (member_id = auth.uid() or public.ppvi_is_admin());
drop policy if exists ppvi_registrations_insert on public.ppvi_registrations;
create policy ppvi_registrations_insert on public.ppvi_registrations
  for insert with check (
    member_id = auth.uid()
    and public.ppvi_is_approved_member()
    and exists (select 1 from public.ppvi_events e where e.id = event_id and e.registration_open)
    and public.ppvi_event_has_quota(event_id)
  );
drop policy if exists ppvi_registrations_update on public.ppvi_registrations;
create policy ppvi_registrations_update on public.ppvi_registrations
  for update using (public.ppvi_is_admin()) with check (public.ppvi_is_admin());
drop policy if exists ppvi_registrations_delete on public.ppvi_registrations;
create policy ppvi_registrations_delete on public.ppvi_registrations
  for delete using (member_id = auth.uid() or public.ppvi_is_admin());

-- Pesan kontak: siapa pun boleh mengirim, hanya admin boleh membaca.
drop policy if exists ppvi_messages_insert on public.ppvi_messages;
create policy ppvi_messages_insert on public.ppvi_messages
  for insert with check (true);
drop policy if exists ppvi_messages_admin on public.ppvi_messages;
create policy ppvi_messages_admin on public.ppvi_messages
  for select using (public.ppvi_is_admin());
drop policy if exists ppvi_messages_admin_update on public.ppvi_messages;
create policy ppvi_messages_admin_update on public.ppvi_messages
  for update using (public.ppvi_is_admin()) with check (public.ppvi_is_admin());
drop policy if exists ppvi_messages_admin_delete on public.ppvi_messages;
create policy ppvi_messages_admin_delete on public.ppvi_messages
  for delete using (public.ppvi_is_admin());

-- Aktivitas: hanya admin yang bisa membaca/menulis.
drop policy if exists ppvi_activity_admin on public.ppvi_activity;
create policy ppvi_activity_admin on public.ppvi_activity
  for all using (public.ppvi_is_admin()) with check (public.ppvi_is_admin());

-- ---------- Storage: bucket ppvi-media (foto & berkas) ----------
insert into storage.buckets (id, name, public)
values ('ppvi-media', 'ppvi-media', true)
on conflict (id) do update set public = true;

drop policy if exists ppvi_media_public_read on storage.objects;
create policy ppvi_media_public_read on storage.objects
  for select using (bucket_id = 'ppvi-media');
drop policy if exists ppvi_media_admin_insert on storage.objects;
create policy ppvi_media_admin_insert on storage.objects
  for insert with check (bucket_id = 'ppvi-media' and public.ppvi_is_admin());
drop policy if exists ppvi_media_admin_update on storage.objects;
create policy ppvi_media_admin_update on storage.objects
  for update using (bucket_id = 'ppvi-media' and public.ppvi_is_admin());
drop policy if exists ppvi_media_admin_delete on storage.objects;
create policy ppvi_media_admin_delete on storage.objects
  for delete using (bucket_id = 'ppvi-media' and public.ppvi_is_admin());

-- ---------- Isi awal ----------
insert into public.ppvi_settings (key, value) values
  ('org_name', 'Perkumpulan Pendidik Vokasi Indonesia'),
  ('logo_url', ''),
  ('tagline', 'Vokasi Kuat, Menguatkan Indonesia'),
  ('about', 'Perkumpulan Pendidik Vokasi Indonesia (PPVI) adalah wadah kolaborasi pendidik vokasi Indonesia untuk mengembangkan kompetensi profesional, menyusun perangkat ajar, dan berbagi praktik baik pembelajaran yang relevan dengan dunia kerja dan perkembangan teknologi.'),
  ('visi', 'Terwujudnya pendidik vokasi Indonesia yang profesional, inovatif, dan berdaya saing global.'),
  ('misi', E'Mengembangkan kompetensi pedagogik dan profesional pendidik vokasi.\nMemfasilitasi kolaborasi penyusunan perangkat ajar dan asesmen.\nMendorong inovasi pembelajaran berbasis teknologi dan kecerdasan artifisial.\nMembangun jejaring dengan dunia usaha, dunia industri, dan perguruan tinggi.'),
  ('ketua_name', ''),
  ('ketua_title', 'Ketua Perkumpulan Pendidik Vokasi Indonesia'),
  ('sambutan', ''),
  ('secretariat', 'Sekertariat : -'),
  ('address', ''),
  ('email', ''),
  ('phone', ''),
  ('whatsapp', ''),
  ('instagram', ''),
  ('youtube', ''),
  ('signer_name', ''),
  ('signer_title', 'Ketua Perkumpulan Pendidik Vokasi Indonesia'),
  ('cert_prefix', 'PPVI')
on conflict (key) do nothing;

insert into public.ppvi_programs (title, description, icon, sort)
select * from (values
  ('Workshop & Bimtek', 'Pelatihan terstruktur untuk menguatkan kompetensi pendidik vokasi.', 'wrench', 1),
  ('Kolaborasi Perangkat Ajar', 'Penyusunan bersama ATP, modul ajar, LKPD, asesmen, dan media pembelajaran yang siap pakai di kelas vokasi.', 'book', 2),
  ('Berbagi Praktik Baik', 'Forum diskusi profesional antarguru untuk bertukar pengalaman, strategi mengajar, dan solusi persoalan pembelajaran.', 'users', 3),
  ('Kemitraan Industri', 'Menjembatani sekolah dengan dunia usaha dan dunia industri agar pembelajaran selaras kebutuhan kerja.', 'briefcase', 4)
) as v(title, description, icon, sort)
where not exists (select 1 from public.ppvi_programs);

-- Foto profil anggota Perkumpulan Pendidik Vokasi Indonesia
-- Jalankan SEKALI di Supabase Dashboard > SQL Editor > New query > Run.
-- Aman dijalankan ulang.

-- 1. Kolom URL foto pada profil anggota
alter table public.ppvi_profiles
  add column if not exists photo_url text not null default '';

-- 2. Anggota boleh upload/ganti/hapus foto di foldernya sendiri:
--    ppvi-media/avatar/<user-id>/...
--    (sebelumnya bucket ppvi-media hanya boleh ditulis admin)
drop policy if exists ppvi_media_member_avatar_insert on storage.objects;
create policy ppvi_media_member_avatar_insert on storage.objects
  for insert with check (
    bucket_id = 'ppvi-media'
    and (storage.foldername(name))[1] = 'avatar'
    and (storage.foldername(name))[2] = auth.uid()::text
  );

drop policy if exists ppvi_media_member_avatar_update on storage.objects;
create policy ppvi_media_member_avatar_update on storage.objects
  for update using (
    bucket_id = 'ppvi-media'
    and (storage.foldername(name))[1] = 'avatar'
    and (storage.foldername(name))[2] = auth.uid()::text
  );

drop policy if exists ppvi_media_member_avatar_delete on storage.objects;
create policy ppvi_media_member_avatar_delete on storage.objects
  for delete using (
    bucket_id = 'ppvi-media'
    and (storage.foldername(name))[1] = 'avatar'
    and (storage.foldername(name))[2] = auth.uid()::text
  );
-- Membaca foto tetap publik lewat policy ppvi_media_public_read yang sudah ada.

-- Verifikasi QR kartu anggota Perkumpulan Pendidik Vokasi Indonesia
-- Jalankan SEKALI di Supabase > SQL Editor > New query > Run.
-- Aman: publik hanya bisa mencocokkan SATU nomor kartu.
-- Yang tampil hanya nama, sekolah, provinsi, foto, status.
-- Email, nomor WA, dan NIP tidak pernah dikeluarkan.
-- Daftar anggota tidak bisa diambil sekaligus (beda dengan Synova).

create or replace function public.ppvi_verifikasi_anggota(nomor text)
returns table (name text, school text, city text, photo_url text, status text)
language sql
security definer
set search_path = public
stable
as $$
  select p.name, p.school, p.city, p.photo_url, p.status
  from public.ppvi_profiles p
  where p.status = 'approved'
    and upper(trim(nomor)) =
        'PPVI-'
        || extract(year from (p.created_at at time zone 'Asia/Jakarta'))::int::text
        || '-'
        || upper(right(regexp_replace(p.id::text, '[^a-zA-Z0-9]', '', 'g'), 6))
  limit 1;
$$;

revoke all on function public.ppvi_verifikasi_anggota(text) from public;
grant execute on function public.ppvi_verifikasi_anggota(text) to anon, authenticated;

-- Dashboard Anggota Perkumpulan Pendidik Vokasi Indonesia
-- Jalankan SEKALI di Supabase > SQL Editor > New query > Run.
-- Aman: publik hanya melihat nama, sekolah, provinsi anggota approved.
-- Email, nomor WA, dan NIP tidak pernah dikeluarkan.

create or replace function public.ppvi_dashboard_anggota()
returns table (name text, school text, city text)
language sql
security definer
set search_path = public
stable
as $$
  select p.name, p.school, p.city
  from public.ppvi_profiles p
  where p.status = 'approved'
  order by coalesce(nullif(trim(p.city), ''), 'Belum diisi'), p.name;
$$;

revoke all on function public.ppvi_dashboard_anggota() from public;
grant execute on function public.ppvi_dashboard_anggota() to anon, authenticated;

-- =====================================================================
-- Admin awal: akun pengelola yang sudah terdaftar di project Supabase ini
-- langsung dijadikan admin + approved di tabel PPVI.
-- (Kalau akun belum ada, daftar dulu di Portal Anggota website ini,
-- lalu jalankan ulang file ini.)
insert into public.ppvi_profiles (id, email, name, city, role, status)
select id, email, 'Budi Santosa', 'Jawa Timur', 'admin', 'approved'
from auth.users
where lower(email) = 'budisantosa80@guru.smk.belajar.id'
on conflict (id) do update set role = 'admin', status = 'approved';
-- =====================================================================

notify pgrst, 'reload schema';
