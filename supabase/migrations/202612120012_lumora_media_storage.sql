-- LUMORA migration 012: private media storage and owner-scoped uploads.
-- Apply after migrations 001-011. Buckets are private except public profile avatars.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('lumora-avatars', 'lumora-avatars', true, 5242880,
    array['image/jpeg','image/png','image/webp']),
  ('lumora-chat-media', 'lumora-chat-media', false, 15728640,
    array['image/jpeg','image/png','image/webp','audio/webm','audio/ogg','audio/mpeg','audio/mp4','audio/aac'])
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "avatar owner uploads own folder" on storage.objects;
create policy "avatar owner uploads own folder"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'lumora-avatars'
  and (storage.foldername(name))[1] = auth.uid()::text
);

drop policy if exists "avatar owner updates own folder" on storage.objects;
create policy "avatar owner updates own folder"
on storage.objects for update to authenticated
using (
  bucket_id = 'lumora-avatars'
  and (storage.foldername(name))[1] = auth.uid()::text
)
with check (
  bucket_id = 'lumora-avatars'
  and (storage.foldername(name))[1] = auth.uid()::text
);

drop policy if exists "avatar owner deletes own folder" on storage.objects;
create policy "avatar owner deletes own folder"
on storage.objects for delete to authenticated
using (
  bucket_id = 'lumora-avatars'
  and (storage.foldername(name))[1] = auth.uid()::text
);

-- Chat media path format: {conversation_id}/{uploader_user_id}/{random_file_name}.
-- A conversation participant may read media only while the conversation is not blocked.
drop policy if exists "conversation members read chat media" on storage.objects;
create policy "conversation members read chat media"
on storage.objects for select to authenticated
using (
  bucket_id = 'lumora-chat-media'
  and case
    when (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    then public.is_conversation_member(((storage.foldername(name))[1])::uuid)
      and not public.conversation_has_blocked_peer(((storage.foldername(name))[1])::uuid, auth.uid())
    else false
  end
);

drop policy if exists "members upload chat media as themselves" on storage.objects;
create policy "members upload chat media as themselves"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'lumora-chat-media'
  and case
    when (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     and (storage.foldername(name))[2] = auth.uid()::text
    then public.is_conversation_member(((storage.foldername(name))[1])::uuid)
      and not public.conversation_has_blocked_peer(((storage.foldername(name))[1])::uuid, auth.uid())
    else false
  end
);

drop policy if exists "owners update own chat media" on storage.objects;
create policy "owners update own chat media"
on storage.objects for update to authenticated
using (
  bucket_id = 'lumora-chat-media'
  and (storage.foldername(name))[2] = auth.uid()::text
  and case
    when (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    then public.is_conversation_member(((storage.foldername(name))[1])::uuid)
      and not public.conversation_has_blocked_peer(((storage.foldername(name))[1])::uuid, auth.uid())
    else false
  end
)
with check (
  bucket_id = 'lumora-chat-media'
  and (storage.foldername(name))[2] = auth.uid()::text
  and case
    when (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    then public.is_conversation_member(((storage.foldername(name))[1])::uuid)
      and not public.conversation_has_blocked_peer(((storage.foldername(name))[1])::uuid, auth.uid())
    else false
  end
);

drop policy if exists "owners delete own chat media" on storage.objects;
create policy "owners delete own chat media"
on storage.objects for delete to authenticated
using (
  bucket_id = 'lumora-chat-media'
  and (storage.foldername(name))[2] = auth.uid()::text
);
