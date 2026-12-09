-- Allow active MFA-authenticated members to add comments and files to any ticket.
-- Keep private storage, path ownership, allowed types, and delete/edit rules unchanged.
begin;
CREATE OR REPLACE FUNCTION public.tp_add_ticket_comment(p_ticket bigint, p_message text)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare e bigint;
begin
 if auth.uid() is null or not tp_private.enterprise_member() or not exists(select 1 from public.tp_tickets where id=p_ticket) then raise exception 'Access denied'; end if;
 if p_message is null or length(p_message) not between 1 and 10000 or p_message !~ '[^[:space:]]' then raise exception 'Invalid comment'; end if;
 insert into public.tp_ticket_events(ticket_id,actor_id,kind,message) values(p_ticket,auth.uid(),'comment',p_message) returning id into e;
 return e;
end $function$;

CREATE OR REPLACE FUNCTION tp_private.ticket_file_allowed(p_name text, p_delete boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare f text[]:=storage.foldername(p_name); tid bigint; cid bigint; e public.tp_ticket_events%rowtype;
begin
 if auth.uid() is null or not tp_private.enterprise_member() or cardinality(f) not in (2,3) or f[1] !~ '^[0-9]{1,18}$' then return false; end if;
 tid:=f[1]::bigint;
 if not exists(select 1 from public.tp_tickets where id=tid) then return false; end if;
 if not p_delete and (f[2]<>auth.uid()::text or storage.extension(p_name) not in ('png','jpg','jpeg','webp','pdf','txt','csv','docx','xlsx','pptx','zip')) then return false; end if;
 if cardinality(f)=2 then
  return not p_delete or f[2]=auth.uid()::text or tp_private.enterprise_admin();
 end if;
 if f[3] !~ '^[0-9]{1,18}$' then return false; end if;
 cid:=f[3]::bigint;
 select * into e from public.tp_ticket_events where id=cid and ticket_id=tid and kind='comment' and deleted_at is null for key share;
 return found and (coalesce(e.actor_id=auth.uid(),false) or tp_private.enterprise_admin());
end $function$;
commit;
