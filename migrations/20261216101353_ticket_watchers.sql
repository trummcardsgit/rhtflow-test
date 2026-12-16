-- RHTFLOW TEST: separate watchers from ticket ownership and assignment.
begin;

create table public.tp_ticket_watchers (
 ticket_id bigint not null references public.tp_tickets(id) on delete cascade,
 user_id uuid not null references public.tp_members(user_id) on delete cascade,
 primary key (ticket_id,user_id)
);
create index tp_ticket_watchers_user_ticket_idx on public.tp_ticket_watchers(user_id,ticket_id);
alter table public.tp_ticket_watchers enable row level security;
revoke all on public.tp_ticket_watchers from public,anon,authenticated;
grant select on public.tp_ticket_watchers to authenticated;

-- Watchers never grant ticket access outside the existing ticket/member read policies.
create policy tp_ticket_watchers_read on public.tp_ticket_watchers
 for select to authenticated
 using ((select auth.uid()) is not null and (select tp_private.enterprise_member())
  and exists (select 1 from public.tp_tickets t where t.id=tp_ticket_watchers.ticket_id));

create function tp_private.set_ticket_watchers(p_ticket_id bigint,p_user_ids uuid[])
 returns void language plpgsql security definer set search_path to '' as $$
begin
 if auth.uid() is null or not tp_private.enterprise_member() then raise exception 'Access denied'; end if;

 -- Same status and creator/assignee/admin/pending-candidate permissions as ticket editing.
 perform 1 from public.tp_tickets where id=p_ticket_id for update;
 if not found or not tp_private.can_contribute_ticket(p_ticket_id,true) then raise exception 'Not allowed'; end if;

 if p_user_ids is null or coalesce(array_ndims(p_user_ids),1)<>1 or cardinality(p_user_ids)>100 then
  raise exception 'Ungültige Beobachterliste.';
 end if;
 if exists (
  select 1 from unnest(p_user_ids) as u(id)
  where not exists (select 1 from public.tp_members m where m.user_id=u.id and m.active)
 ) then raise exception 'Beobachter müssen aktive Mitarbeiter sein.'; end if;

 delete from public.tp_ticket_watchers w where w.ticket_id=p_ticket_id and not(w.user_id=any(p_user_ids));
 insert into public.tp_ticket_watchers(ticket_id,user_id)
 select p_ticket_id,u.id from unnest(p_user_ids) as u(id) on conflict do nothing;
end $$;
revoke all on function tp_private.set_ticket_watchers(bigint,uuid[]) from public,anon,authenticated;
grant execute on function tp_private.set_ticket_watchers(bigint,uuid[]) to authenticated;

create function public.tp_set_ticket_watchers(p_ticket_id bigint,p_user_ids uuid[])
 returns void language sql security invoker set search_path to '' as $$
 select tp_private.set_ticket_watchers(p_ticket_id,p_user_ids);
$$;
revoke all on function public.tp_set_ticket_watchers(bigint,uuid[]) from public,anon,authenticated;
grant execute on function public.tp_set_ticket_watchers(bigint,uuid[]) to authenticated;

-- A watcher who is also a creator, assignee, admin or current pending candidate
-- keeps existing participant rights. Other watchers may contribute text only.
create function tp_private.ticket_watcher_only(p_ticket bigint)
 returns boolean language sql stable security definer set search_path to '' as $$
 select auth.uid() is not null and tp_private.enterprise_member() and exists (
  select 1 from public.tp_ticket_watchers w where w.ticket_id=p_ticket and w.user_id=auth.uid()
 ) and not tp_private.can_contribute_ticket(p_ticket,false);
$$;
revoke all on function tp_private.ticket_watcher_only(bigint) from public,anon,authenticated;

-- Preserve existing Storage restrictions and read policies; block watcher-only mutations
-- for both direct ticket files and historical or new comment files.
create or replace function tp_private.ticket_file_allowed(p_name text,p_delete boolean)
 returns boolean language plpgsql security definer set search_path to '' as $$
declare f text[]:=storage.foldername(p_name); tid bigint; cid bigint; e public.tp_ticket_events%rowtype;
begin
 if auth.uid() is null or not tp_private.enterprise_member() or cardinality(f) not in (2,3) or f[1] !~ '^[0-9]{1,18}$' then return false; end if;
 tid:=f[1]::bigint;
 if not exists(select 1 from public.tp_tickets where id=tid) or tp_private.ticket_watcher_only(tid) then return false; end if;
 if not p_delete and (f[2]<>auth.uid()::text or storage.extension(p_name) not in ('png','jpg','jpeg','webp','pdf','txt','csv','docx','xlsx','pptx','zip')) then return false; end if;
 if cardinality(f)=2 then
  return not p_delete or f[2]=auth.uid()::text or tp_private.enterprise_admin();
 end if;
 if f[3] !~ '^[0-9]{1,18}$' then return false; end if;
 cid:=f[3]::bigint;
 select * into e from public.tp_ticket_events where id=cid and ticket_id=tid and kind='comment' and deleted_at is null for key share;
 return found and (coalesce(e.actor_id=auth.uid(),false) or tp_private.enterprise_admin());
end $$;

-- Existing close rule means only the assignee or an admin. Handle accepted rows
-- whose assignee has been removed without letting SQL NULL bypass that rule.
create or replace function public.tp_close_ticket(p_ticket bigint,p_resolution text)
 returns void language plpgsql security definer set search_path to '' as $$
declare t public.tp_tickets%rowtype; u uuid:=auth.uid(); e bigint; body text:=regexp_replace(coalesce(p_resolution,''), '^[[:space:]]+|[[:space:]]+$', '', 'g');
begin
 if u is null or not tp_private.enterprise_member() then raise exception 'Access denied'; end if;
 select * into t from public.tp_tickets where id=p_ticket for update;
 if not found or t.status<>'accepted' or (t.assignee_id is distinct from u and not tp_private.enterprise_admin()) then raise exception 'Not allowed'; end if;
 if length(body)>20000 then raise exception 'Die Lösungsbeschreibung darf höchstens 20.000 Zeichen haben.'; end if;
 update public.tp_tickets set status='closed',resolution=nullif(body,''),updated_at=now() where id=p_ticket;
 insert into public.tp_ticket_events(ticket_id,actor_id,kind) values(p_ticket,u,'closed') returning id into e;
 insert into public.tp_ticket_notifications(ticket_id,recipient_id,event_id,message) values(p_ticket,t.creator_id,e,'Ticket #'||p_ticket||' wurde erledigt.');
end $$;

commit;
