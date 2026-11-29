-- =============================================================================
-- Realtime (20260416000000) — : publier sos_interventions
--
-- Le suivi SOS côté client écoute les changements de la table en temps réel
-- (filtre eq id). La table n'était pas dans la publication supabase_realtime :
-- sans cette migration, aucun évènement n'arrive et l'écran reste aveugle.
-- Idempotent : repasse si la table est déjà publiée.
-- Dépend de : 20260415000001_sos_panne_module.sql (table sos_interventions)
-- =============================================================================
begin;

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    if exists (
      select 1 from information_schema.tables
      where table_schema = 'public' and table_name = 'sos_interventions'
    ) and not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = 'public'
        and tablename = 'sos_interventions'
    ) then
      alter publication supabase_realtime add table public.sos_interventions;
    end if;
  end if;
end $$;

commit;
