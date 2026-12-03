-- RHTFLOW TEST: only a signed-in, active administrator can start a manual import.
create function public.tp_exchange_inbox_can_sync() returns boolean
language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and coalesce(tp_private.enterprise_member(),false) and coalesce(tp_private.enterprise_admin(),false);
$$;
revoke all on function public.tp_exchange_inbox_can_sync() from public,anon,authenticated;
grant execute on function public.tp_exchange_inbox_can_sync() to authenticated;
