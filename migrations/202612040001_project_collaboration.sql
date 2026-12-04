-- Project sharing never grants organization-wide access or creates public file links.
create table tp_private.project_collaborators (
 project_id uuid not null references public.tp_projects(id) on delete cascade,
 user_id uuid not null references public.tp_members(user_id) on delete cascade,
 primary key(project_id,user_id)
);
alter table tp_private.project_collaborators enable row level security;
revoke all on tp_private.project_collaborators from public,anon,authenticated;
create index project_collaborators_user on tp_private.project_collaborators(user_id,project_id);

create function tp_private.project_can_access(p_id uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select (select tp_private.enterprise_member()) and exists (
  select 1 from public.tp_projects p where p.id=p_id and
  (p.owner_id=(select auth.uid()) or exists (select 1 from tp_private.project_collaborators c where c.project_id=p.id and c.user_id=(select auth.uid()))));
$$;
create function tp_private.project_can_access_task(p_id uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select exists (select 1 from public.tp_entries e where e.id=p_id and e.kind='task' and e.project_id is not null and tp_private.project_can_access(e.project_id));
$$;
create function tp_private.project_attachment_context(p_project uuid,p_entry uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select case when p_project is not null then tp_private.project_can_access(p_project)
 when p_entry is not null then coalesce((select (e.project_id is null and e.owner_id=(select auth.uid())) or tp_private.project_can_access(e.project_id) from public.tp_entries e where e.id=p_entry),false)
 else true end;
$$;
create function tp_private.project_can_read_object(p_path text,p_owner text) returns boolean
language sql stable security definer set search_path='' as $$
 select p_owner is not null and
 (exists (select 1 from public.tp_attachments a where a.storage_path=p_path and a.owner_id::text=p_owner
   and split_part(p_path,'/',1)=p_owner and split_part(p_path,'/',2)='files'
   and (tp_private.project_can_access(a.project_id) or tp_private.project_can_access_task(a.entry_id)))
 or exists (select 1 from public.tp_documents d where d.storage_path=p_path and d.owner_id::text=p_owner
    and p_path=p_owner||'/docs/'||d.id::text||'.docx'
    and (tp_private.project_can_access(d.project_id) or tp_private.project_can_access_task(d.entry_id))));
$$;
revoke all on function tp_private.project_can_access(uuid),tp_private.project_can_access_task(uuid),tp_private.project_attachment_context(uuid,uuid),tp_private.project_can_read_object(text,text) from public,anon,authenticated;
grant execute on function tp_private.project_can_access(uuid),tp_private.project_can_access_task(uuid),tp_private.project_attachment_context(uuid,uuid),tp_private.project_can_read_object(text,text) to authenticated;

-- Contact list and changes are always gated by the project owner. Use the existing
-- restricted directory; this function returns only participant IDs for this project.
create function public.tp_project_share_members(p_project uuid,p_members uuid[] default null,p_expected uuid[] default null) returns uuid[]
language plpgsql security definer set search_path='' as $$
declare previous uuid[]; chosen uuid[];
begin
 if auth.uid() is null or not coalesce(tp_private.enterprise_member(),false) then raise exception 'Kein Projektzugriff' using errcode='42501';end if;
 perform 1 from public.tp_projects where id=p_project and owner_id=auth.uid() for update;
 if not found then raise exception 'Nur der Projektersteller kann die Freigabe ändern' using errcode='42501';end if;
 select coalesce(array_agg(user_id order by user_id),'{}') into previous from tp_private.project_collaborators where project_id=p_project;
 if p_members is null then return previous;end if;
 if previous is distinct from p_expected then raise exception 'Die Freigabe wurde zwischenzeitlich geändert. Bitte erneut öffnen.' using errcode='40001';end if;
 if cardinality(p_members)>250 or array_position(p_members,null) is not null then raise exception 'Ungültige Teilnehmerliste';end if;
 select coalesce(array_agg(distinct m.user_id order by m.user_id),'{}') into chosen from public.tp_members m where m.user_id=any(p_members) and m.active and m.user_id<>auth.uid();
 if chosen is distinct from (select coalesce(array_agg(distinct u order by u),'{}') from unnest(p_members) u) then raise exception 'Bitte nur aktive Mitarbeiter auswählen.';end if;
 delete from tp_private.project_collaborators where project_id=p_project and not (user_id=any(chosen));
 insert into tp_private.project_collaborators(project_id,user_id)
 select p_project,u from unnest(chosen) u on conflict do nothing;
 return chosen;
end $$;

-- Existing owner writes stay on the original route. Collaborators can edit only task
-- content/status/deadlines, never owner, company, project, reminder or record type.
create function public.tp_project_edit_task(p_entry uuid,p_expected timestamptz,p_title text,p_description text,p_priority text,p_status text,p_work_category text,p_due_at timestamptz) returns uuid
language plpgsql security definer set search_path='' as $$
declare target uuid; saved uuid;
begin
 if auth.uid() is null or not coalesce(tp_private.enterprise_member(),false) then raise exception 'Kein Projektzugriff' using errcode='42501';end if;
 select project_id into target from public.tp_entries where id=p_entry and kind='task';
 if target is null or not coalesce(tp_private.project_can_access(target),false) then raise exception 'Kein Projektzugriff' using errcode='42501';end if;
 perform 1 from public.tp_projects where id=target for share;
 -- Serialize with access changes and re-check against the current membership snapshot.
 if not found or not coalesce(tp_private.project_can_access(target),false) then raise exception 'Kein Projektzugriff' using errcode='42501';end if;
 if p_title is null or char_length(trim(p_title)) not between 1 and 180
 or p_description is null or char_length(p_description)>500000
 or p_status is null or p_status not in ('open','done')
 or p_priority is null or p_priority not in ('low','normal','high')
 or p_work_category is null or p_work_category not in ('Softline','IT','Sonstiges') then
  raise exception 'Aufgabendaten sind ungültig' using errcode='22023';
 end if;
 update public.tp_entries set title=trim(p_title),description=p_description,priority=p_priority,status=p_status,
 work_category=p_work_category,due_at=p_due_at,updated_at=clock_timestamp()
 where id=p_entry and project_id=target and kind='task' and updated_at is not distinct from p_expected
 returning id into saved;
 if saved is null then raise exception 'Die Aufgabe wurde inzwischen geändert. Bitte erneut öffnen.' using errcode='40001';end if;
 return saved;
end $$;
revoke all on function public.tp_project_share_members(uuid,uuid[],uuid[]),public.tp_project_edit_task(uuid,timestamptz,text,text,text,text,text,timestamptz) from public,anon,authenticated;
grant execute on function public.tp_project_share_members(uuid,uuid[],uuid[]),public.tp_project_edit_task(uuid,timestamptz,text,text,text,text,text,timestamptz) to authenticated;

-- Keep same-company constraints and task-attachment ownership. Only project links
-- may cross owners, and then only for a current participant.
alter table public.tp_projects add constraint tp_projects_id_company_unique unique(id,company_id);
alter table public.tp_entries drop constraint tp_entries_project_same_company_owner_fk,
 add constraint tp_entries_project_company_fk foreign key(project_id,company_id) references public.tp_projects(id,company_id) on delete set null(project_id) not valid;
alter table public.tp_entries validate constraint tp_entries_project_company_fk;
alter table public.tp_documents drop constraint tp_docs_project_owner_fk,
 add constraint tp_docs_project_fk foreign key(project_id) references public.tp_projects(id) on delete set null not valid;
alter table public.tp_documents validate constraint tp_docs_project_fk;
alter table public.tp_attachments drop constraint tp_attach_project_owner_fk,
 add constraint tp_attach_project_fk foreign key(project_id) references public.tp_projects(id) on delete restrict not valid;
alter table public.tp_attachments validate constraint tp_attach_project_fk;

create index tp_entries_project_collaboration on public.tp_entries(project_id) where project_id is not null;
create policy tp_projects_read_collaborative on public.tp_projects for select to authenticated using (tp_private.project_can_access(id));
create policy tp_entries_read_project_tasks on public.tp_entries for select to authenticated using (kind='task' and project_id is not null and tp_private.project_can_access(project_id));
create policy tp_entries_project_scope on public.tp_entries as restrictive for all to authenticated
 using (project_id is null or tp_private.project_can_access(project_id))
 with check (project_id is null or tp_private.project_can_access(project_id));
create policy tp_docs_read_project_documents on public.tp_documents for select to authenticated using
 (tp_private.project_can_access(project_id) or tp_private.project_can_access_task(entry_id));
create policy tp_docs_project_scope on public.tp_documents as restrictive for all to authenticated
 using (tp_private.project_attachment_context(project_id,entry_id))
 with check (tp_private.project_attachment_context(project_id,entry_id));
create policy tp_attach_read_project_files on public.tp_attachments for select to authenticated using
 (tp_private.project_can_access(project_id) or tp_private.project_can_access_task(entry_id));
create policy tp_attach_project_scope on public.tp_attachments as restrictive for all to authenticated
 using (tp_private.project_attachment_context(project_id,entry_id))
 with check (tp_private.project_attachment_context(project_id,entry_id));
create policy tp_private_storage_read_project_files on storage.objects for select to authenticated
 using (bucket_id='tp-private-files' and tp_private.project_can_read_object(name,owner_id));
