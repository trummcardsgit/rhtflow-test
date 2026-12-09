begin;
alter table public.tp_company_slas add column revision bigint not null default 1,
 add column updated_at timestamptz,
 add column updated_by uuid references public.tp_members(user_id) on delete set null;

grant update (company_id,title,body) on public.tp_company_slas to authenticated;
create policy tp_company_slas_edit on public.tp_company_slas for update to authenticated
 using ((select auth.uid()) is not null and (select tp_private.enterprise_member()))
 with check ((select auth.uid()) is not null and (select tp_private.enterprise_member()));

create function tp_private.record_company_sla_update() returns trigger
 language plpgsql set search_path = '' as $$
begin
 new.revision:=old.revision+1;
 new.updated_at:=now();
 new.updated_by:=auth.uid();
 return new;
end $$;
revoke all on function tp_private.record_company_sla_update() from public,anon,authenticated;
create trigger tp_company_slas_audit_update before update of company_id,title,body on public.tp_company_slas
 for each row execute function tp_private.record_company_sla_update();
commit;
