-- Only explicitly public editorial images may be stored in this bucket.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('pintart-public-media','pintart-public-media',true,3145728,array['image/jpeg','image/png','image/webp'])
on conflict(id) do nothing;
create policy pintart_public_media_insert on storage.objects for insert to authenticated with check
(bucket_id='pintart-public-media' and (select pintart_private.is_admin()) and (select auth.jwt()->>'aal')='aal2' and name ~ '^[a-f0-9-]{36}\.(jpg|png|webp)$');
