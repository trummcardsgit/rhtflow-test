-- Adds three server-owned bonus goals without changing the saved season, base goals or XP.
create table tp_private.bp_daily_expansion (
 singleton boolean primary key default true check(singleton),
 starts date not null
);
insert into tp_private.bp_daily_expansion(starts) values ((now() at time zone 'Europe/Vienna')::date);
create table tp_private.bp_daily_task_events (
 entry_id uuid not null,
 code text not null check(code in ('extra:personal_done','extra:project_done','extra:project_plan')),
 actor_id uuid not null references auth.users(id) on delete cascade,
 happened_at timestamptz not null default now(),
 primary key (entry_id, code)
);
create unique index bp_daily_one_completion_per_entry on tp_private.bp_daily_task_events(entry_id)
 where code in ('extra:personal_done','extra:project_done');
create index bp_daily_task_events_actor_code_date on tp_private.bp_daily_task_events(actor_id,code,happened_at);
alter table tp_private.bp_daily_expansion enable row level security;
alter table tp_private.bp_daily_task_events enable row level security;
revoke all on tp_private.bp_daily_expansion,tp_private.bp_daily_task_events from public,anon,authenticated;

create function tp_private.record_bp_daily_task() returns trigger
language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); was_done boolean:=false; had_due boolean:=false; label_code text;
begin
 if new.kind is distinct from 'task' or actor is null or not coalesce(tp_private.enterprise_member(),false) then return new; end if;
 if TG_OP='UPDATE' then
  was_done:=old.kind='task' and old.status='done';
  had_due:=old.kind='task' and old.due_at is not null;
 end if;
 if new.status='done' and not was_done then
  -- The existing career trigger follows this one alphabetically. Its existing
  -- award is evidence of a completion from before this feature (including a reopen).
  if not exists(select 1 from public.tp_game_xp_events x where x.owner_id=new.owner_id and x.entry_id=new.id) then
   label_code:=case when new.project_id is null then 'extra:personal_done' else 'extra:project_done' end;
   insert into tp_private.bp_daily_task_events(entry_id,code,actor_id) values(new.id,label_code,actor) on conflict do nothing;
  end if;
 elsif new.status='open' and new.project_id is not null and new.due_at is not null and not had_due then
  insert into tp_private.bp_daily_task_events(entry_id,code,actor_id) values(new.id,'extra:project_plan',actor) on conflict do nothing;
 end if;
 return new;
end $$;
revoke all on function tp_private.record_bp_daily_task() from public,anon,authenticated;
create trigger tp_bp_record_daily_task after insert or update of kind,status,due_at,project_id on public.tp_entries
for each row execute function tp_private.record_bp_daily_task();

CREATE OR REPLACE FUNCTION tp_private.bp_challenges(p_owner uuid, p_season integer, p_now timestamp with time zone)
 RETURNS TABLE(period_kind text, period_start date, period_end date, code text, label text, goal integer, xp integer, progress integer)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 with s as (select * from tp_private.bp_seasons where id=p_season),
 days as (select g::date d from s cross join lateral generate_series(s.starts::timestamp,least(s.ends-1,(p_now at time zone 'Europe/Vienna')::date)::timestamp,interval '1 day') g),
 periods as (
 select 'daily'::text k,d a,d+1 b from days
 union all select distinct 'weekly',greatest(s.starts,date_trunc('week',d)::date),least(s.ends,date_trunc('week',d)::date+7) from days cross join s
 union all select 'season',starts,ends from s where starts<=(p_now at time zone 'Europe/Vienna')::date
 ),
 extra(code,label) as (values
 ('extra:personal_done','Eine Aufgabe ohne Projekt erledigen'),
 ('extra:project_done','Eine Projektaufgabe erledigen'),
 ('extra:project_plan','Eine offene Projektaufgabe erstmals terminieren')
 ),
 defs(k,code,label,goal,xp,metric) as (select period_kind,code,label,goal,xp,metric from tp_private.bp_missions where season_id=p_season),
 activity as materialized (
 select e.kind::text kind,'t:'||e.ticket_id::text item,e.created_at ts,(e.created_at at time zone 'Europe/Vienna')::date d
 from public.tp_ticket_events e cross join s where e.actor_id=p_owner and e.kind in ('comment','accepted','closed','description_edited') and e.created_at >= (s.starts::timestamp at time zone 'Europe/Vienna') and e.created_at < (s.ends::timestamp at time zone 'Europe/Vienna') and e.created_at<=p_now and not (s.pause_ranges @> e.created_at)
 union all
 select 'task','a:'||e.entry_id::text,e.awarded_at,(e.awarded_at at time zone 'Europe/Vienna')::date
 from public.tp_game_xp_events e cross join s where e.owner_id=p_owner and e.awarded_at >= (s.starts::timestamp at time zone 'Europe/Vienna') and e.awarded_at < (s.ends::timestamp at time zone 'Europe/Vienna') and e.awarded_at<=p_now and not (s.pause_ranges @> e.awarded_at)
 )
 select p.k,p.a,p.b,f.code,f.label,f.goal,f.xp,
 (select case when f.metric='days' then count(distinct x.d) else count(distinct x.item) end::integer from activity x where x.d>=p.a and x.d<p.b and (f.metric='days' or (f.metric='action' and x.kind in ('accepted','closed','description_edited')) or x.kind=f.metric))
 from periods p join defs f on f.k=p.k
 union all
 select p.k,p.a,p.b,e.code,e.label,1,100,
 (select count(*)::integer from tp_private.bp_daily_task_events x cross join s
  where x.actor_id=p_owner and x.code=e.code and x.happened_at<=p_now
  and x.happened_at >= (p.a::timestamp at time zone 'Europe/Vienna')
  and x.happened_at < (p.b::timestamp at time zone 'Europe/Vienna')
  and not (s.pause_ranges @> x.happened_at))
 from periods p cross join extra e cross join tp_private.bp_daily_expansion settings
 where p.k='daily' and p.a>=settings.starts;
$function$
;

