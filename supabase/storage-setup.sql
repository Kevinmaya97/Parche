-- Run this once in Supabase Dashboard > SQL Editor.
-- Reads are public so profile images can render without exposing account data.
-- Writes/deletes are available only through the Edge Function, which validates
-- the Firebase ID token and scopes every object path to that Firebase UID.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'profile-photos',
  'profile-photos',
  true,
  665600,
  array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;
