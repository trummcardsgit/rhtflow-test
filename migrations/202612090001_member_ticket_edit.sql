-- Allow active MFA-authenticated members to edit ticket fields regardless of assignment or status.
-- Keep existing RPC grants, validation, optimistic concurrency and audit events.
begin;
CREATE OR REPLACE FUNCTION public.tp_edit_ticket(p_ticket bigint, p_title text, p_company uuid, p_priority text, p_description text, p_expected jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare t public.tp_tickets%rowtype; u uuid:=auth.uid(); nm text:=trim(p_title); body text:=trim(p_description); changed text[]:='{}'; old_company text; new_company text;
begin
 if u is null or not tp_private.enterprise_member() then raise exception 'Access denied'; end if;
 select * into t from public.tp_tickets where id=p_ticket for update;
 if not found then raise exception 'Not allowed'; end if;
 if nm is null or length(nm) not between 1 and 200 then raise exception 'Ungültiger Titel'; end if;
 if body is null or length(body) not between 1 and 20000 then raise exception 'Ungültige Beschreibung'; end if;
 if p_priority is null or p_priority not in ('low','normal','high','urgent') then raise exception 'Ungültige Priorität'; end if;
 select name into new_company from public.tp_companies where id=p_company;
 if not found then raise exception 'Ungültige Firma'; end if;
 if p_expected is distinct from jsonb_build_object('title',t.title,'company_id',t.company_id,'priority',t.priority,'description',t.description) then raise exception 'Ticket wurde inzwischen geändert. Bitte Dialog schließen, aktualisieren und erneut bearbeiten.'; end if;
 if nm is distinct from t.title then changed:=array_append(changed,'Titel: '||t.title||' → '||nm); end if;
 if p_company is distinct from t.company_id then
  select name into old_company from public.tp_companies where id=t.company_id;
  changed:=array_append(changed,'Firma: '||coalesce(old_company,'Unbekannt')||' → '||new_company);
 end if;
 if p_priority is distinct from t.priority then changed:=array_append(changed,'Priorität: '||case t.priority when 'low' then 'Niedrig' when 'normal' then 'Normal' when 'high' then 'Hoch' else 'Dringend' end||' → '||case p_priority when 'low' then 'Niedrig' when 'normal' then 'Normal' when 'high' then 'Hoch' else 'Dringend' end); end if;
 if cardinality(changed)=0 and body=t.description then return; end if;
 update public.tp_tickets set title=nm,company_id=p_company,priority=p_priority,description=body,updated_at=now() where id=p_ticket;
 if cardinality(changed)>0 then insert into public.tp_ticket_events(ticket_id,actor_id,kind,message) values(p_ticket,u,'ticket_edited',array_to_string(changed,E'\n')); end if;
 if body is distinct from t.description then insert into public.tp_ticket_events(ticket_id,actor_id,kind,message) values(p_ticket,u,'description_edited','Ticketbeschreibung wurde bearbeitet.'); end if;
end $function$;

CREATE OR REPLACE FUNCTION public.tp_edit_ticket(p_ticket bigint, p_title text, p_company uuid, p_priority text, p_description text, p_expected jsonb, p_work_category text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare t public.tp_tickets%rowtype; u uuid:=auth.uid(); nm text:=trim(p_title); body text:=trim(p_description); changed text[]:='{}'; old_company text; new_company text;
begin
 if u is null or not tp_private.enterprise_member() then raise exception 'Access denied'; end if;
 select * into t from public.tp_tickets where id=p_ticket for update;
 if not found then raise exception 'Not allowed'; end if;
 if p_work_category is null or p_work_category not in ('Softline','IT','Sonstiges') then raise exception 'Bitte eine gültige Kategorie auswählen.'; end if;
 if nm is null or length(nm) not between 1 and 200 then raise exception 'Ungültiger Titel'; end if;
 if body is null or length(body) not between 1 and 20000 then raise exception 'Ungültige Beschreibung'; end if;
 if p_priority is null or p_priority not in ('low','normal','high','urgent') then raise exception 'Ungültige Priorität'; end if;
 select name into new_company from public.tp_companies where id=p_company;
 if not found then raise exception 'Ungültige Firma'; end if;
 if p_expected is distinct from jsonb_build_object('title',t.title,'company_id',t.company_id,'priority',t.priority,'description',t.description,'work_category',t.work_category) then raise exception 'Ticket wurde inzwischen geändert. Bitte Dialog schließen, aktualisieren und erneut bearbeiten.'; end if;
 if nm is distinct from t.title then changed:=array_append(changed,'Titel: '||t.title||' → '||nm); end if;
 if p_company is distinct from t.company_id then
  select name into old_company from public.tp_companies where id=t.company_id;
  changed:=array_append(changed,'Firma: '||coalesce(old_company,'Unbekannt')||' → '||new_company);
 end if;
 if p_priority is distinct from t.priority then changed:=array_append(changed,'Priorität: '||case t.priority when 'low' then 'Niedrig' when 'normal' then 'Normal' when 'high' then 'Hoch' else 'Dringend' end||' → '||case p_priority when 'low' then 'Niedrig' when 'normal' then 'Normal' when 'high' then 'Hoch' else 'Dringend' end); end if;
 if p_work_category is distinct from t.work_category then changed:=array_append(changed,'Kategorie: '||t.work_category||' → '||p_work_category); end if;
 if cardinality(changed)=0 and body=t.description then return; end if;
 update public.tp_tickets set title=nm,company_id=p_company,priority=p_priority,description=body,work_category=p_work_category,updated_at=now() where id=p_ticket;
 if cardinality(changed)>0 then insert into public.tp_ticket_events(ticket_id,actor_id,kind,message) values(p_ticket,u,'ticket_edited',array_to_string(changed,E'\n')); end if;
 if body is distinct from t.description then insert into public.tp_ticket_events(ticket_id,actor_id,kind,message) values(p_ticket,u,'description_edited','Ticketbeschreibung wurde bearbeitet.'); end if;
end $function$;

CREATE OR REPLACE FUNCTION public.tp_edit_ticket_description(p_ticket bigint, p_description text, p_expected text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare t public.tp_tickets%rowtype; u uuid:=auth.uid(); body text:=trim(p_description);
begin
 if u is null or not tp_private.enterprise_member() then raise exception 'Access denied';end if;
 select * into t from public.tp_tickets where id=p_ticket for update;
 if not found then raise exception 'Not allowed';end if;
 if body is null or length(body) not between 1 and 20000 then raise exception 'Invalid description';end if;
 if t.description is distinct from p_expected then raise exception 'Beschreibung wurde inzwischen geändert. Bitte Dialog schließen, Ticket aktualisieren und erneut bearbeiten.';end if;
 if body=t.description then return;end if;
 update public.tp_tickets set description=body,updated_at=now() where id=p_ticket;
 insert into public.tp_ticket_events(ticket_id,actor_id,kind,message) values(p_ticket,u,'description_edited','Ticketbeschreibung wurde bearbeitet.');
end $function$;
commit;
