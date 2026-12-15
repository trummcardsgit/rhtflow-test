-- RHTFLOW test: an optional display color, using existing company RLS.
alter table public.tp_companies add column display_color text;
alter table public.tp_companies add constraint tp_companies_display_color_check
  check (display_color is null or (length(display_color) = 7 and display_color ~ '^#[0-9A-Fa-f]{6}$'));
grant update (display_color) on public.tp_companies to authenticated;
comment on column public.tp_companies.display_color is 'Optional RGB hex label color. NULL uses the season default.';
notify pgrst, 'reload schema';
