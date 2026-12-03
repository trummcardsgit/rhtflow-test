-- Fix the 2201B error on device attachment inserts. PostgreSQL's ARE
-- bounded quantifiers stop at 255, so validate length separately.
begin;
alter policy tp_device_files_insert on storage.objects with check (
 bucket_id='tp-device-attachments' and tp_private.enterprise_member()
 and (storage.foldername(name))[2]=(select auth.uid())::text
 and octet_length(storage.filename(name)) between 38 and 721
 and name ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}/[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}/[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}-[A-Za-z0-9_-]+$'
 and exists (
  select 1 from public.tp_it_devices d
  where d.id=case when split_part(objects.name,'/',1) ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
  then split_part(objects.name,'/',1)::uuid end
 ));
commit;
