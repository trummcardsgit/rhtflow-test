-- TEST ONLY. Separate bucket; existing ticket storage and production are unchanged.
begin;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('tp-device-attachments','tp-device-attachments',false,10485760,array['application/octet-stream']);
-- Storage objects are the only source of metadata. Device paths use UUIDs
-- and a URL-safe encoded filename. Existence also enforces device read RLS.
create policy tp_device_files_read on storage.objects for select to authenticated
using (bucket_id='tp-device-attachments' and tp_private.enterprise_member() and exists (
 select 1 from public.tp_it_devices d
 where d.id=case when split_part(objects.name,'/',1) ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
 then split_part(objects.name,'/',1)::uuid end
));
create policy tp_device_files_insert on storage.objects for insert to authenticated
with check (
 bucket_id='tp-device-attachments' and tp_private.enterprise_member()
 and (storage.foldername(name))[2]=(select auth.uid())::text
 and name ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}/[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}/[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}-[A-Za-z0-9_-]{1,684}$'
 and exists (
  select 1 from public.tp_it_devices d
  where d.id=case when split_part(objects.name,'/',1) ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
  then split_part(objects.name,'/',1)::uuid end
 ));
create policy tp_device_files_delete on storage.objects for delete to authenticated
using (
 bucket_id='tp-device-attachments' and tp_private.enterprise_member()
 and ((storage.foldername(name))[2]=(select auth.uid())::text or tp_private.enterprise_admin())
 and exists (
  select 1 from public.tp_it_devices d
  where d.id=case when split_part(objects.name,'/',1) ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
  then split_part(objects.name,'/',1)::uuid end
 ));
-- No update policy: uploads cannot overwrite or move existing files.
commit;
