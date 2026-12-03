-- Add the TEST mailbox menu icon while preserving the deployed Season editor.
do $migration$
declare d text; next text;
begin
 select pg_get_functiondef('public.tp_admin_season_design(text,bigint,bigint,jsonb)'::regprocedure) into d;
 next:=replace(d,')>20 then raise exception ''Zu viele Grafiken''',')>21 then raise exception ''Zu viele Grafiken''');
 if next=d then raise exception 'Unexpected Season asset count';end if;
 d:=replace(next,'''companies'',''admin'',''settings'',''devices'')','''companies'',''admin'',''settings'',''devices'',''mailinbox'')');
 if d=next then raise exception 'Unexpected Season asset contract';end if;
 execute d;
end $migration$;
