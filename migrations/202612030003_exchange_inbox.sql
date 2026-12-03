-- RHTFLOW TEST only. Store plaintext mail text in the private schema, never directly exposed.
create table tp_private.exchange_inbox (
 id uuid primary key default gen_random_uuid(),
 mailbox text not null,
 graph_id text not null check (length(graph_id) between 1 and 2048),
 sender text not null check (length(sender)<=320),
 subject text not null check (length(subject) between 1 and 200),
 body text not null check (length(body)<=20000),
 received_at timestamptz not null,
 state text not null default 'pending' check (state in ('pending','discarded','adopted')),
 ticket_id bigint,
 handled_at timestamptz,
 unique(mailbox, graph_id)
);
alter table tp_private.exchange_inbox enable row level security;
revoke all on tp_private.exchange_inbox from public, anon, authenticated;
create index exchange_inbox_state_time on tp_private.exchange_inbox(state,received_at desc,id desc);

create table tp_private.exchange_cursor (
 source text primary key,
 cursor_url text,
 lease uuid,
 lease_until timestamptz
);
alter table tp_private.exchange_cursor enable row level security;
revoke all on tp_private.exchange_cursor from public,anon,authenticated;

create function tp_private.exchange_company(p_sender text) returns uuid
language sql stable set search_path='' as $$
 with args as (select lower(trim(p_sender)) addr,split_part(lower(trim(p_sender)),'@',2) domain),
 contacts as (select c.id,lower(trim(e.address)) address from public.tp_companies c cross join lateral (values(c.email),(c.email2)) e(address) where e.address is not null),
 hits as (select c.id,min(case when c.address=a.addr then 1 else 2 end) as rank
  from contacts c cross join args a where a.addr ~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'
  and (c.address=a.addr or (a.domain not in ('gmail.com','outlook.com','hotmail.com','live.com','yahoo.com','icloud.com','gmx.at','gmx.de','gmx.net','web.de','proton.me','protonmail.com','aol.com')
   and split_part(c.address,'@',2)=a.domain))
  group by c.id)
 select case when count(*)=1 then (array_agg(id))[1] end from hits where rank=(select min(rank) from hits);
$$;
revoke all on function tp_private.exchange_company(text) from public,anon,authenticated;

create function public.tp_exchange_inbox_list(p_archived boolean default false) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not coalesce(tp_private.enterprise_member(),false) or not coalesce(tp_private.enterprise_admin(),false) then raise exception 'Access denied' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(to_jsonb(x) order by x.received_at desc,x.id desc),'[]'::jsonb) from (
 select m.id,m.sender,m.subject,m.body,m.received_at,c.id company_id,c.name company_name
 from tp_private.exchange_inbox m left join public.tp_companies c on c.id=tp_private.exchange_company(m.sender)
 where state=case when p_archived then 'discarded' else 'pending' end
 order by m.received_at desc,m.id desc limit 100) x);
end $$;

create function public.tp_exchange_inbox_discard(p_id uuid,p_restore boolean default false) returns boolean
language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not coalesce(tp_private.enterprise_member(),false) or not coalesce(tp_private.enterprise_admin(),false) then raise exception 'Access denied' using errcode='42501';end if;
 update tp_private.exchange_inbox set state=case when p_restore then 'pending' else 'discarded' end,
 handled_at=case when p_restore then null else now() end
 where id=p_id and state=case when p_restore then 'discarded' else 'pending' end;
 return found;
end $$;

create function public.tp_exchange_inbox_adopt(p_id uuid,p_company uuid,p_title text,p_description text,p_priority text,p_users uuid[],p_work_category text,p_devices uuid[] default '{}') returns bigint
language plpgsql security definer set search_path='' as $$
declare source tp_private.exchange_inbox%rowtype; tid bigint;
begin
 if auth.uid() is null or not coalesce(tp_private.enterprise_member(),false) or not coalesce(tp_private.enterprise_admin(),false) then raise exception 'Access denied' using errcode='42501';end if;
 select * into source from tp_private.exchange_inbox where id=p_id for update;
 if not found or source.state<>'pending' then raise exception 'Dieser E-Mail-Vorschlag wurde bereits bearbeitet. Bitte aktualisieren.';end if;
 if cardinality(coalesce(p_devices,'{}'))>0 then
  tid:=public.tp_create_ticket_with_devices(p_company,p_title,p_description,p_priority,p_users,p_work_category,p_devices);
 else
  tid:=public.tp_create_ticket(p_company,p_title,p_description,p_priority,p_users,p_work_category);
 end if;
 if tid is null then raise exception 'Ticket konnte nicht erstellt werden.';end if;
 update tp_private.exchange_inbox set state='adopted',ticket_id=tid,handled_at=now() where id=p_id;
 return tid;
end $$;

create function public.tp_exchange_sync_begin(p_source text,p_lease uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare cur text;
begin
 insert into tp_private.exchange_cursor as c(source,lease,lease_until) values(p_source,p_lease,now()+interval '5 minutes')
 on conflict(source) do update set lease=p_lease,lease_until=now()+interval '5 minutes'
 where c.lease_until is null or c.lease_until<now()
 returning cursor_url into cur;
 return jsonb_build_object('locked',found,'cursor',cur);
end $$;

create function public.tp_exchange_sync_page(p_source text,p_lease uuid,p_mailbox text,p_messages jsonb,p_cursor text,p_release boolean default false) returns integer
language plpgsql security definer set search_path='' as $$
declare inserted integer;
begin
 perform 1 from tp_private.exchange_cursor where source=p_source and lease=p_lease for update;
 if not found then raise exception 'Sync lease expired';end if;
 if jsonb_typeof(p_messages) is distinct from 'array' or jsonb_array_length(p_messages)>50 then raise exception 'Invalid sync batch';end if;
 insert into tp_private.exchange_inbox(mailbox,graph_id,sender,subject,body,received_at)
 select lower(trim(p_mailbox)), m.id,left(coalesce(m.sender,''),320),left(coalesce(nullif(trim(m.subject),''),'(Ohne Betreff)'),200),left(coalesce(m.body,''),20000),m.received_at
 from jsonb_to_recordset(p_messages) as m(id text,sender text,subject text,body text,received_at timestamptz)
 on conflict(mailbox,graph_id) do nothing;
 get diagnostics inserted=row_count;
 update tp_private.exchange_cursor set cursor_url=p_cursor,
 lease=case when p_release then null else p_lease end,
 lease_until=case when p_release then null else now()+interval '5 minutes' end
 where source=p_source;
 return inserted;
end $$;
revoke all on function public.tp_exchange_inbox_list(boolean),public.tp_exchange_inbox_discard(uuid,boolean),public.tp_exchange_inbox_adopt(uuid,uuid,text,text,text,uuid[],text,uuid[]) from public,anon,authenticated;
grant execute on function public.tp_exchange_inbox_list(boolean),public.tp_exchange_inbox_discard(uuid,boolean),public.tp_exchange_inbox_adopt(uuid,uuid,text,text,text,uuid[],text,uuid[]) to authenticated;
revoke all on function public.tp_exchange_sync_begin(text,uuid),public.tp_exchange_sync_page(text,uuid,text,jsonb,text,boolean) from public,anon,authenticated;
grant execute on function public.tp_exchange_sync_begin(text,uuid),public.tp_exchange_sync_page(text,uuid,text,jsonb,text,boolean) to service_role;
