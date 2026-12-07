-- An internal resolution is optional; publication still requires a substantive description.
CREATE OR REPLACE FUNCTION public.tp_close_ticket(p_ticket bigint, p_resolution text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare t public.tp_tickets%rowtype; u uuid:=auth.uid(); e bigint; body text:=regexp_replace(coalesce(p_resolution,''), '^[[:space:]]+|[[:space:]]+$', '', 'g');
begin
 if not tp_private.enterprise_member() then raise exception 'Access denied'; end if;
 select * into t from public.tp_tickets where id=p_ticket for update;
 if not found or t.status<>'accepted' or (t.assignee_id<>u and not tp_private.enterprise_admin()) then raise exception 'Not allowed'; end if;
 if length(body)>20000 then raise exception 'Die Lösungsbeschreibung darf höchstens 20.000 Zeichen haben.'; end if;
 update public.tp_tickets set status='closed',resolution=nullif(body,''),updated_at=now() where id=p_ticket;
 insert into public.tp_ticket_events(ticket_id,actor_id,kind) values(p_ticket,u,'closed') returning id into e;
 insert into public.tp_ticket_notifications(ticket_id,recipient_id,event_id,message) values(p_ticket,t.creator_id,e,'Ticket #'||p_ticket||' wurde erledigt.');
end $function$
;

CREATE OR REPLACE FUNCTION public.tp_close_ticket(p_ticket bigint, p_resolution text, p_save_solution boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare body text:=regexp_replace(coalesce(p_resolution,''), '^[[:space:]]+|[[:space:]]+$', '', 'g'); solution jsonb;
begin
 if auth.uid() is null or not tp_private.enterprise_member() then raise exception 'Access denied';end if;
 if p_save_solution is null then raise exception 'Bitte angeben, ob die Lösung übernommen werden soll.';end if;
 if p_save_solution and length(body) not between 3 and 20000 then
  raise exception 'Bitte eine Lösungsbeschreibung mit mindestens drei Zeichen eingeben.';
 end if;
 perform public.tp_close_ticket(p_ticket,body);
 if p_save_solution then
  solution:=public.tp_publish_ticket_solution(p_ticket,body);
  return jsonb_build_object('closed',true,'solution_saved',true,'solution',solution);
 end if;
 return jsonb_build_object('closed',true,'solution_saved',false);
end $function$
;

