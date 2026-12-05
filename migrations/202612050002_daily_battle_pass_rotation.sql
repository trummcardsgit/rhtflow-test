-- Rotate six goals daily. Today's claims, base mission history and all seasonal settings stay intact.
create table tp_private.bp_daily_rotation(singleton boolean primary key default true check(singleton), starts date not null);
insert into tp_private.bp_daily_rotation(starts) values ((now() at time zone 'Europe/Vienna')::date + 1);
create table tp_private.bp_daily_pool(
 code text primary key, lane text not null, slot smallint not null, label text not null,
 metric text not null, goal integer not null check(goal between 1 and 3), xp integer not null check(xp between 100 and 200),
 second_metric text, unique(lane,slot)
);
alter table tp_private.bp_daily_rotation enable row level security;
alter table tp_private.bp_daily_pool enable row level security;
revoke all on tp_private.bp_daily_rotation,tp_private.bp_daily_pool from public,anon,authenticated;

alter table tp_private.bp_daily_task_events
 drop constraint bp_daily_task_events_code_check,
 add check(code in ('extra:personal_done','extra:project_done','extra:project_plan','extra:personal_plan')),
 add column category text,
 add column priority text,
 add column due_at timestamptz;
create unique index bp_daily_one_plan_per_entry on tp_private.bp_daily_task_events(entry_id)
 where code in ('extra:personal_plan','extra:project_plan');

create or replace function tp_private.record_bp_daily_task() returns trigger
language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); was_done boolean:=false; had_due boolean:=false; label_code text; stamp timestamptz:=now();
begin
 if new.kind is distinct from 'task' or actor is null or not coalesce(tp_private.enterprise_member(),false) then return new; end if;
 if TG_OP='UPDATE' then
  was_done:=old.kind='task' and old.status='done';
  had_due:=old.kind='task' and old.due_at is not null;
 end if;
 if new.status='done' and not was_done then
  if not exists(select 1 from public.tp_game_xp_events x where x.owner_id=new.owner_id and x.entry_id=new.id) then
   label_code:=case when new.project_id is null then 'extra:personal_done' else 'extra:project_done' end;
  end if;
 elsif new.status='open' and new.due_at is not null and not had_due then
  label_code:=case when new.project_id is null then 'extra:personal_plan' else 'extra:project_plan' end;
 end if;
 if label_code is not null then
  insert into tp_private.bp_daily_task_events(entry_id,code,actor_id,happened_at,category,priority,due_at)
  values(new.id,label_code,actor,stamp,new.work_category,new.priority,new.due_at) on conflict do nothing;
 end if;
 return new;
end $$;
revoke all on function tp_private.record_bp_daily_task() from public,anon,authenticated;

insert into tp_private.bp_daily_pool(code,lane,slot,label,metric,goal,xp,second_metric) values
 ('pool:personal_done:01','personal_done',1,'Eine Aufgabe ohne Projekt erledigen','personal_done',1,100,null),
 ('pool:personal_done:02','personal_done',2,'Zwei Aufgaben ohne Projekt erledigen','personal_done',2,150,null),
 ('pool:personal_done:03','personal_done',3,'Eine IT-Aufgabe ohne Projekt erledigen','personal_done:IT',1,100,null),
 ('pool:personal_done:04','personal_done',4,'Eine Softline-Aufgabe ohne Projekt erledigen','personal_done:Softline',1,100,null),
 ('pool:personal_done:05','personal_done',5,'Eine sonstige Aufgabe ohne Projekt erledigen','personal_done:Sonstiges',1,100,null),
 ('pool:personal_done:06','personal_done',6,'Eine persönliche Aufgabe mit hoher Priorität erledigen','personal_done:high',1,100,null),
 ('pool:personal_done:07','personal_done',7,'Eine persönliche Aufgabe ohne Fälligkeitstermin erledigen','personal_done:undated',1,100,null),
 ('pool:personal_done:08','personal_done',8,'Eine persönliche Aufgabe vor ihrem Fälligkeitstermin erledigen','personal_done:ontime',1,100,null),
 ('pool:personal_done:09','personal_done',9,'Eine heute fällige persönliche Aufgabe erledigen','personal_done:today',1,100,null),
 ('pool:personal_done:10','personal_done',10,'Eine überfällige persönliche Aufgabe erledigen','personal_done:late',1,100,null),
 ('pool:personal_plan:01','personal_plan',1,'Eine offene Aufgabe ohne Projekt erstmals terminieren','personal_plan',1,100,null),
 ('pool:personal_plan:02','personal_plan',2,'Zwei offene Aufgaben ohne Projekt erstmals terminieren','personal_plan',2,150,null),
 ('pool:personal_plan:03','personal_plan',3,'Eine offene persönliche IT-Aufgabe erstmals terminieren','personal_plan:IT',1,100,null),
 ('pool:personal_plan:04','personal_plan',4,'Eine offene persönliche Softline-Aufgabe erstmals terminieren','personal_plan:Softline',1,100,null),
 ('pool:personal_plan:05','personal_plan',5,'Eine offene persönliche Aufgabe aus „Sonstiges“ erstmals terminieren','personal_plan:Sonstiges',1,100,null),
 ('pool:personal_plan:06','personal_plan',6,'Einer offenen persönlichen Aufgabe mit hoher Priorität erstmals einen Termin geben','personal_plan:high',1,100,null),
 ('pool:personal_plan:07','personal_plan',7,'Eine persönliche Aufgabe erstmals für heute einplanen','personal_plan:today',1,100,null),
 ('pool:personal_plan:08','personal_plan',8,'Eine persönliche Aufgabe erstmals für morgen einplanen','personal_plan:tomorrow',1,100,null),
 ('pool:personal_plan:09','personal_plan',9,'Eine persönliche Aufgabe erstmals für die nächsten drei Tage einplanen','personal_plan:next3',1,100,null),
 ('pool:personal_plan:10','personal_plan',10,'Einer offenen persönlichen Aufgabe mit normaler Priorität erstmals einen Termin geben','personal_plan:normal',1,100,null),
 ('pool:ticket_flow:01','ticket_flow',1,'Ein Ticket erfassen','t:created',1,100,null),
 ('pool:ticket_flow:02','ticket_flow',2,'Ein zugewiesenes Ticket annehmen','t:accepted',1,100,null),
 ('pool:ticket_flow:03','ticket_flow',3,'Ein Ticket abschließen','t:closed',1,100,null),
 ('pool:ticket_flow:04','ticket_flow',4,'Zwei verschiedene Tickets abschließen','t:closed',2,150,null),
 ('pool:ticket_flow:05','ticket_flow',5,'Zwei verschiedene Tickets annehmen','t:accepted',2,150,null),
 ('pool:ticket_flow:06','ticket_flow',6,'Ein Ticket mit hoher Priorität annehmen','t:accepted:high',1,100,null),
 ('pool:ticket_flow:07','ticket_flow',7,'Die Beschreibung eines Tickets überarbeiten','t:description_edited',1,100,null),
 ('pool:ticket_flow:08','ticket_flow',8,'Zwei verschiedene Ticketbeschreibungen überarbeiten','t:description_edited',2,150,null),
 ('pool:ticket_flow:09','ticket_flow',9,'Ein IT-Ticket abschließen','t:closed:IT',1,100,null),
 ('pool:ticket_flow:10','ticket_flow',10,'Ein Softline-Ticket abschließen','t:closed:Softline',1,100,null),
 ('pool:ticket_communication:01','ticket_communication',1,'Ein Ticket kommentieren','t:comment',1,100,null),
 ('pool:ticket_communication:02','ticket_communication',2,'Zwei verschiedene Tickets kommentieren','t:comment',2,150,null),
 ('pool:ticket_communication:03','ticket_communication',3,'Ein IT-Ticket kommentieren','t:comment:IT',1,100,null),
 ('pool:ticket_communication:04','ticket_communication',4,'Ein Softline-Ticket kommentieren','t:comment:Softline',1,100,null),
 ('pool:ticket_communication:05','ticket_communication',5,'Ein Ticket aus „Sonstiges“ kommentieren','t:comment:Sonstiges',1,100,null),
 ('pool:ticket_communication:06','ticket_communication',6,'Ein Ticket mit hoher Priorität kommentieren','t:comment:high',1,100,null),
 ('pool:ticket_communication:07','ticket_communication',7,'Tickets von zwei verschiedenen Firmen kommentieren','t:comment:companies',2,150,null),
 ('pool:ticket_communication:08','ticket_communication',8,'Ein Ticket kommentieren und eine Ticketbeschreibung überarbeiten','t:comment',1,150,'t:description_edited'),
 ('pool:ticket_communication:09','ticket_communication',9,'Ein Ticket kommentieren und ein Ticket annehmen','t:comment',1,150,'t:accepted'),
 ('pool:ticket_communication:10','ticket_communication',10,'Ein Ticket kommentieren und eine persönliche Aufgabe erledigen','t:comment',1,150,'personal_done'),
 ('pool:workflow_mix:01','workflow_mix',1,'Eine persönliche Aufgabe erledigen und eine offene persönliche Aufgabe terminieren','personal_done',1,150,'personal_plan'),
 ('pool:workflow_mix:02','workflow_mix',2,'Eine persönliche Aufgabe erledigen und ein Ticket annehmen','personal_done',1,150,'t:accepted'),
 ('pool:workflow_mix:03','workflow_mix',3,'Eine persönliche Aufgabe erledigen und ein Ticket abschließen','personal_done',1,150,'t:closed'),
 ('pool:workflow_mix:04','workflow_mix',4,'Eine persönliche Aufgabe erledigen und ein Ticket erfassen','personal_done',1,150,'t:created'),
 ('pool:workflow_mix:05','workflow_mix',5,'Eine persönliche Aufgabe erledigen und eine Ticketbeschreibung überarbeiten','personal_done',1,150,'t:description_edited'),
 ('pool:workflow_mix:06','workflow_mix',6,'Eine offene persönliche Aufgabe terminieren und ein Ticket kommentieren','personal_plan',1,150,'t:comment'),
 ('pool:workflow_mix:07','workflow_mix',7,'Eine offene persönliche Aufgabe terminieren und ein Ticket annehmen','personal_plan',1,150,'t:accepted'),
 ('pool:workflow_mix:08','workflow_mix',8,'Eine offene persönliche Aufgabe terminieren und ein Ticket abschließen','personal_plan',1,150,'t:closed'),
 ('pool:workflow_mix:09','workflow_mix',9,'Eine offene persönliche Aufgabe terminieren und ein Ticket erfassen','personal_plan',1,150,'t:created'),
 ('pool:workflow_mix:10','workflow_mix',10,'Ein Ticket erfassen und ein Ticket abschließen','t:created',1,150,'t:closed'),
 ('pool:ticket_categories:01','ticket_categories',1,'Ein IT-Ticket erfassen','t:created:IT',1,100,null),
 ('pool:ticket_categories:02','ticket_categories',2,'Ein Softline-Ticket erfassen','t:created:Softline',1,100,null),
 ('pool:ticket_categories:03','ticket_categories',3,'Ein Ticket aus „Sonstiges“ erfassen','t:created:Sonstiges',1,100,null),
 ('pool:ticket_categories:04','ticket_categories',4,'Ein IT-Ticket annehmen','t:accepted:IT',1,100,null),
 ('pool:ticket_categories:05','ticket_categories',5,'Ein Softline-Ticket annehmen','t:accepted:Softline',1,100,null),
 ('pool:ticket_categories:06','ticket_categories',6,'Ein Ticket aus „Sonstiges“ abschließen','t:closed:Sonstiges',1,100,null),
 ('pool:ticket_categories:07','ticket_categories',7,'Ein Ticket mit hoher Priorität abschließen','t:closed:high',1,100,null),
 ('pool:ticket_categories:08','ticket_categories',8,'Die Beschreibung eines IT-Tickets überarbeiten','t:description_edited:IT',1,100,null),
 ('pool:ticket_categories:09','ticket_categories',9,'Die Beschreibung eines Softline-Tickets überarbeiten','t:description_edited:Softline',1,100,null),
 ('pool:ticket_categories:10','ticket_categories',10,'Tickets aus zwei verschiedenen Kategorien bearbeiten','t:action:categories',2,150,null),
 ('pool:project_done:01','project_done',1,'Eine Projektaufgabe erledigen','project_done',1,100,null),
 ('pool:project_done:02','project_done',2,'Zwei Projektaufgaben erledigen','project_done',2,150,null),
 ('pool:project_done:03','project_done',3,'Eine IT-Projektaufgabe erledigen','project_done:IT',1,100,null),
 ('pool:project_done:04','project_done',4,'Eine Softline-Projektaufgabe erledigen','project_done:Softline',1,100,null),
 ('pool:project_done:05','project_done',5,'Eine Projektaufgabe aus „Sonstiges“ erledigen','project_done:Sonstiges',1,100,null),
 ('pool:project_done:06','project_done',6,'Eine Projektaufgabe mit hoher Priorität erledigen','project_done:high',1,100,null),
 ('pool:project_done:07','project_done',7,'Eine Projektaufgabe ohne Fälligkeitstermin erledigen','project_done:undated',1,100,null),
 ('pool:project_done:08','project_done',8,'Eine Projektaufgabe vor ihrem Fälligkeitstermin erledigen','project_done:ontime',1,100,null),
 ('pool:project_done:09','project_done',9,'Eine heute fällige Projektaufgabe erledigen','project_done:today',1,100,null),
 ('pool:project_done:10','project_done',10,'Eine überfällige Projektaufgabe erledigen','project_done:late',1,100,null),
 ('pool:project_plan:01','project_plan',1,'Eine offene Projektaufgabe erstmals terminieren','project_plan',1,100,null),
 ('pool:project_plan:02','project_plan',2,'Zwei offene Projektaufgaben erstmals terminieren','project_plan',2,150,null),
 ('pool:project_plan:03','project_plan',3,'Eine offene IT-Projektaufgabe erstmals terminieren','project_plan:IT',1,100,null),
 ('pool:project_plan:04','project_plan',4,'Eine offene Softline-Projektaufgabe erstmals terminieren','project_plan:Softline',1,100,null),
 ('pool:project_plan:05','project_plan',5,'Eine offene Projektaufgabe aus „Sonstiges“ erstmals terminieren','project_plan:Sonstiges',1,100,null),
 ('pool:project_plan:06','project_plan',6,'Einer offenen Projektaufgabe mit hoher Priorität erstmals einen Termin geben','project_plan:high',1,100,null),
 ('pool:project_plan:07','project_plan',7,'Eine Projektaufgabe erstmals für heute einplanen','project_plan:today',1,100,null),
 ('pool:project_plan:08','project_plan',8,'Eine Projektaufgabe erstmals für morgen einplanen','project_plan:tomorrow',1,100,null),
 ('pool:project_plan:09','project_plan',9,'Eine Projektaufgabe erstmals für die nächsten drei Tage einplanen','project_plan:next3',1,100,null),
 ('pool:project_plan:10','project_plan',10,'Einer offenen Projektaufgabe mit normaler Priorität erstmals einen Termin geben','project_plan:normal',1,100,null);

-- Parity splits each category into disjoint halves, so adjacent dates cannot repeat a card.
-- Hashes pick within lanes and pick two of the four elective lanes; results are stable all day.
create function tp_private.bp_daily_pick(p_date date)
returns setof tp_private.bp_daily_pool language sql stable set search_path='' as $$
 with elective as (
  select lane from (values ('ticket_flow'),('ticket_communication'),('workflow_mix'),('ticket_categories')) q(lane)
  order by md5((p_date-date '2000-01-01')::text||':'||lane||':daily-election-v1'),lane limit 2
 ),
 ranked as (
  select m, row_number() over(partition by m.lane order by md5((p_date-date '2000-01-01')::text||':'||m.code||':daily-goal-v1'),m.code) as rn
  from tp_private.bp_daily_pool m
  where mod(m.slot,2)=abs(mod(p_date-date '2000-01-01',2))
    and (m.lane in ('personal_done','personal_plan','project_done','project_plan') or m.lane in(select lane from elective))
 )
 select (r.m).* from ranked r where r.rn=1;
$$;
revoke all on function tp_private.bp_daily_pick(date) from public,anon,authenticated;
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
 ),
 rotation_metrics as materialized (
  select b.d, v.metric, b.item
  from (
   select (x.happened_at at time zone 'Europe/Vienna')::date d, x.entry_id::text item, x.code,
    substring(x.code from 7) base_metric, x.category, x.priority, x.due_at, x.happened_at,
    (x.due_at at time zone 'Europe/Vienna')::date due_day
   from tp_private.bp_daily_task_events x cross join s
   where x.actor_id=p_owner and x.happened_at>=((select starts from tp_private.bp_daily_rotation)::timestamp at time zone 'Europe/Vienna')
    and x.happened_at>=(s.starts::timestamp at time zone 'Europe/Vienna')
    and x.happened_at<(s.ends::timestamp at time zone 'Europe/Vienna') and x.happened_at<=p_now and not (s.pause_ranges @> x.happened_at)
  ) b cross join lateral (values
   (b.base_metric),(b.base_metric||':'||b.category),(b.base_metric||':'||b.priority),
   (case when b.due_at is null then b.base_metric||':undated' end),
   (case when b.due_day=b.d then b.base_metric||':today' end),
   (case when b.due_day=b.d+1 then b.base_metric||':tomorrow' end),
   (case when b.due_day between b.d+1 and b.d+3 then b.base_metric||':next3' end),
   (case when b.happened_at<=b.due_at then b.base_metric||':ontime' end),
   (case when b.happened_at>b.due_at then b.base_metric||':late' end)
  ) v(metric) where v.metric is not null
  union all
  select (e.created_at at time zone 'Europe/Vienna')::date d, v.metric, v.item
  from public.tp_ticket_events e join public.tp_tickets t on t.id=e.ticket_id cross join s
  cross join lateral (values
   ('t:'||e.kind,t.id::text), ('t:'||e.kind||':'||t.work_category,t.id::text),
   ('t:'||e.kind||':'||t.priority,t.id::text),
   (case when e.kind='comment' then 't:comment:companies' end,t.company_id::text),
   (case when e.kind in ('created','accepted','closed','description_edited','comment') then 't:action:categories' end,t.work_category)
  ) v(metric,item)
  where v.metric is not null and e.actor_id=p_owner and e.kind in ('comment','created','accepted','closed','description_edited')
   and e.created_at>=((select starts from tp_private.bp_daily_rotation)::timestamp at time zone 'Europe/Vienna')
   and e.created_at >= (s.starts::timestamp at time zone 'Europe/Vienna')
   and e.created_at < (s.ends::timestamp at time zone 'Europe/Vienna') and e.created_at<=p_now and not (s.pause_ranges @> e.created_at)
 ),
 counts as materialized (select d,metric,count(distinct item)::integer progress from rotation_metrics group by d,metric)
 select p.k,p.a,p.b,f.code,f.label,f.goal,f.xp,
 (select case when f.metric='days' then count(distinct x.d) else count(distinct x.item) end::integer from activity x where x.d>=p.a and x.d<p.b and (f.metric='days' or (f.metric='action' and x.kind in ('accepted','closed','description_edited')) or x.kind=f.metric))
 from periods p join defs f on f.k=p.k
 where p.k<>'daily' or p.a<(select starts from tp_private.bp_daily_rotation)
 union all
 select p.k,p.a,p.b,e.code,e.label,1,100,
 (select count(*)::integer from tp_private.bp_daily_task_events x cross join s
  where x.actor_id=p_owner and x.code=e.code and x.happened_at<=p_now
  and x.happened_at >= (p.a::timestamp at time zone 'Europe/Vienna')
  and x.happened_at < (p.b::timestamp at time zone 'Europe/Vienna')
  and not (s.pause_ranges @> x.happened_at))
 from periods p cross join extra e cross join tp_private.bp_daily_expansion settings
  where p.k='daily' and p.a>=settings.starts and p.a<(select starts from tp_private.bp_daily_rotation)
 union all
 select p.k,p.a,p.b,m.code,m.label,case when m.second_metric is null then m.goal else 2 end,m.xp,
 case when m.second_metric is null then coalesce(a.progress,0) else
  (case when coalesce(a.progress,0)>=m.goal then 1 else 0 end) +
  (case when coalesce(b.progress,0)>0 then 1 else 0 end)
 end as progress
 from periods p cross join lateral tp_private.bp_daily_pick(p.a) m
 left join counts a on a.d=p.a and a.metric=m.metric
 left join counts b on b.d=p.a and b.metric=m.second_metric
 where p.k='daily' and p.a>=(select starts from tp_private.bp_daily_rotation);
$function$
;

CREATE OR REPLACE FUNCTION public.tp_sync_battlepass()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); s tp_private.bp_seasons%rowtype; stamp timestamptz:=now(); d date:=(stamp at time zone 'Europe/Vienna')::date; points integer; result jsonb;
begin
 if u is null or not tp_private.enterprise_member() then raise exception 'Access denied';end if;
 perform pg_advisory_xact_lock_shared(hashtextextended('tp_bp_admin',0));
 for s in select * from tp_private.bp_seasons where published and enabled and starts<=d order by id loop
 perform pg_advisory_xact_lock(hashtextextended('tp_bp:'||u::text||':'||s.id::text,0));
 insert into tp_private.bp_claims(season_id,owner_id,period_kind,period_start,code,xp)
 select s.id,u,c.period_kind,c.period_start,c.code,c.xp from tp_private.bp_challenges(u,s.id,stamp) c where c.progress>=c.goal on conflict do nothing;
 insert into tp_private.bp_claims(season_id,owner_id,period_kind,period_start,code,xp)
 select s.id,u,c.period_kind,c.period_start,'bonus',case c.period_kind when 'daily' then s.daily_bonus else s.weekly_bonus end
 from tp_private.bp_claims c where c.season_id=s.id and c.owner_id=u and c.period_kind in ('daily','weekly') and c.code<>'bonus'
 and (case when c.period_kind='daily' and c.period_start>=(select starts from tp_private.bp_daily_rotation)
  then exists(select 1 from tp_private.bp_daily_pick(c.period_start) pick where pick.code=c.code)
  else exists(select 1 from tp_private.bp_missions m where m.season_id=s.id and m.period_kind=c.period_kind and m.code=c.code) end)
 and (case c.period_kind when 'daily' then s.daily_bonus else s.weekly_bonus end)>0
 group by c.period_kind,c.period_start having count(*)>=
 (case when c.period_kind='daily' and c.period_start>=(select starts from tp_private.bp_daily_rotation) then 3
  else (select count(*) from tp_private.bp_missions m where m.season_id=s.id and m.period_kind=c.period_kind) end) on conflict do nothing;
 end loop;
 select * into s from tp_private.bp_seasons where published and enabled and starts<=d and ends>d order by starts desc,id desc limit 1;
 if not found then return jsonb_build_object('available',false);end if;
 select coalesce(sum(c.xp),0)::integer into points from tp_private.bp_claims c where c.season_id=s.id and c.owner_id=u;
 select jsonb_build_object('available',true,'season_id',s.id,'name',s.name,'starts',s.starts,'ends',s.ends,'active',d<s.ends,'days_left',greatest(s.ends-d,0),'xp',points,'level_count',s.level_count,'xp_per_level',s.xp_per_level,'daily_bonus',s.daily_bonus,'weekly_bonus',s.weekly_bonus,'level',least(s.level_count,points/s.xp_per_level),
 'challenges',coalesce((select jsonb_agg(jsonb_build_object('period',c.period_kind,'code',c.code,'label',c.label,'goal',c.goal,'xp',c.xp,'progress',case when a.code is not null then greatest(c.goal,c.progress) else c.progress end,'earned',a.code is not null) order by case c.period_kind when 'daily' then 1 when 'weekly' then 2 else 3 end,c.code) from tp_private.bp_challenges(u,s.id,stamp) c left join tp_private.bp_claims a on a.season_id=s.id and a.owner_id=u and a.period_kind=c.period_kind and a.period_start=c.period_start and a.code=c.code where c.period_kind='season' or (d<s.ends and d>=c.period_start and d<c.period_end)),'[]'::jsonb),
 'archive',(select coalesce(jsonb_agg(jsonb_build_object('id',h.id,'name',h.name,'level',least(h.level_count,coalesce((select sum(c.xp) from tp_private.bp_claims c where c.season_id=h.id and c.owner_id=u),0)/h.xp_per_level),'level_count',h.level_count) order by h.starts desc),'[]'::jsonb) from tp_private.bp_seasons h where h.published and (h.ends<=d or not h.enabled) and h.id<>s.id),'rewards',(select jsonb_agg(jsonb_build_object('season_id',r.season_id,'art',r.art,'level',r.level,'name',r.name,'kind',r.kind,'rarity',r.rarity,'glyph',r.glyph,'unlocked',r.level<=least(s.level_count,points/s.xp_per_level)) order by r.level) from tp_private.bp_rewards r where r.season_id=s.id)) into result;
 return result;
end $function$
;
