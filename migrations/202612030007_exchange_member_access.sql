-- RHTFLOW TEST: active members with fresh MFA can process shared mail drafts.
-- Keep RLS, explicit grants, mailbox scoping and worker-only ingestion unchanged.
do $migration$
declare signature text; definition text; updated text;
begin
 foreach signature in array array[
  'public.tp_exchange_inbox_list(boolean)',
  'public.tp_exchange_inbox_discard(uuid,boolean)',
  'public.tp_exchange_inbox_adopt(uuid,uuid,text,text,text,uuid[],text,uuid[])',
  'public.tp_exchange_inbox_can_sync()'
 ] loop
  select pg_get_functiondef(signature::regprocedure) into definition;
  if signature like '%can_sync%' then
   updated:=replace(definition,' and coalesce(tp_private.enterprise_admin(),false)','');
  else
   updated:=replace(definition,' or not coalesce(tp_private.enterprise_admin(),false)','');
  end if;
  if updated=definition or position('tp_private.enterprise_member()' in updated)=0 then
   raise exception 'Unexpected Exchange access contract: %',signature;
  end if;
  execute updated;
 end loop;
end $migration$;
