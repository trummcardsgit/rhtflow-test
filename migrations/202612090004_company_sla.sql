begin;
create table public.tp_company_slas (
 id bigint generated always as identity primary key,
 company_id uuid not null references public.tp_companies(id) on delete restrict,
 title text not null check (char_length(title) between 1 and 200 and title ~ '[^[:space:]]'),
 body text not null check (char_length(body) between 1 and 20000 and body ~ '[^[:space:]]'),
 created_by uuid default auth.uid() references public.tp_members(user_id) on delete set null,
 created_at timestamptz not null default now()
);
create index tp_company_slas_company_idx on public.tp_company_slas(company_id,id);
alter table public.tp_company_slas enable row level security;
revoke all on public.tp_company_slas from public,anon,authenticated;
grant select on public.tp_company_slas to authenticated;
grant insert (company_id,title,body) on public.tp_company_slas to authenticated;
create policy tp_company_slas_read on public.tp_company_slas for select to authenticated
 using ((select auth.uid()) is not null and (select tp_private.enterprise_member()));
create policy tp_company_slas_create on public.tp_company_slas for insert to authenticated
 with check (created_by = (select auth.uid()) and (select tp_private.enterprise_member()));

alter table public.tp_menu_preferences drop constraint tp_menu_hidden_valid, drop constraint tp_menu_order_valid;
alter table public.tp_menu_preferences
 add constraint tp_menu_hidden_valid check(cardinality(hidden_items)<=16 and coalesce(array_ndims(hidden_items),1)=1 and array_position(hidden_items,null) is null and hidden_items <@ array['dashboard','career','tickets','statistics','inventory','tasks','notes','solutions','projects','documents','companies','admin','settings','devices','mailinbox','sla']),
 add constraint tp_menu_order_valid check(cardinality(menu_order)<=16 and coalesce(array_ndims(menu_order),1)=1 and array_position(menu_order,null) is null and menu_order <@ array['dashboard','career','tickets','statistics','inventory','tasks','notes','solutions','projects','documents','companies','admin','settings','devices','mailinbox','sla']);

-- Preserve deployed Season validation; only extend the allowed key count and icon list.
do $migration$
declare d text; next text;
begin
 select pg_get_functiondef('public.tp_admin_season_design(text,bigint,bigint,jsonb)'::regprocedure) into d;
 next:=replace(d,')>21 then raise exception ''Zu viele Grafiken''',')>22 then raise exception ''Zu viele Grafiken''');
 if next=d then raise exception 'Unexpected Season asset count';end if;
 d:=replace(next,'''companies'',''admin'',''settings'',''devices'',''mailinbox'')','''companies'',''admin'',''settings'',''devices'',''mailinbox'',''sla'')');
 if d=next then raise exception 'Unexpected Season asset contract';end if;
 execute d;
end $migration$;
commit;
