-- ============================================================================
-- MONTOTEM — 20261108000017 : R6 (G) — FILE DES LIEUX DE TRAVAIL À VÉRIFIER.
--
-- admin_file_lieux(p_statut, p_type, p_anciennete_min_jours) : file des
-- lieux de travail des prestataires, MÊMES FILTRES et MÊME PERMISSION que la
-- file des pièces (admin_file_documents, R5) : statut, type de lieu
-- (fixe/mobile), ancienneté minimale en jours. Permission via
-- admin_peut_partenaires() (point unique de bascule future vers les rôles
-- du personnel). CHAQUE ouverture de la file est auditée
-- (admin_audit_log, details nb_lieux) — consultation traçable comme la
-- lecture du stock (admin_lire_stock_pro, migration 20261108000016).
--
-- Lecture seule : la validation reste admin_valider_lieu (migration
-- 20261108000011 — seuls 'verifie' et 'refuse' avec motif obligatoire).
-- ============================================================================
begin;
set local search_path = public, extensions;

create or replace function public.admin_file_lieux(
  p_statut               text default 'declare',
  p_type                 text default null,
  p_anciennete_min_jours int default null
)
returns table (
  id                    uuid,
  provider_id           uuid,
  nom                   text,
  type                  text,
  libelle               text,
  adresse_texte         text,
  repere_local          text,
  latitude              double precision,
  longitude             double precision,
  rayon_deplacement_km  integer,
  statut                text,
  verifie_le            timestamptz,
  jours_attente         integer
)
language plpgsql
stable
security definer
set search_path = public, extensions
as $func$
declare
  v_uid uuid := auth.uid();
  v_nb  integer;
begin
  if not public.admin_peut_partenaires() then
    raise exception 'Réservé aux administrateurs';
  end if;

  if p_type is not null and p_type not in ('fixe', 'mobile') then
    raise exception 'Type de lieu invalide (fixe, mobile)';
  end if;

  return query
  select l.id,
         l.provider_id,
         coalesce(nullif(trim(p.business_name), ''), pr.phone, '?') as nom,
         l.type,
         l.libelle,
         l.adresse_texte,
         l.repere_local,
         l.latitude,
         l.longitude,
         l.rayon_deplacement_km,
         l.statut,
         l.verifie_le,
         (extract(epoch from (now() - l.created_at)) / 86400)::integer
    from public.pro_lieu l
    join public.providers p on p.id = l.provider_id
    left join public.profiles pr on pr.id = l.provider_id
   where (
           (p_statut = 'a_verifier' and l.statut = 'declare')
           or p_statut = 'tous'
           or (p_statut not in ('a_verifier', 'tous') and l.statut = p_statut)
         )
     and (p_type is null or l.type = p_type)
     and (p_anciennete_min_jours is null
          or l.created_at <= now()
               - make_interval(days => p_anciennete_min_jours))
   order by l.created_at asc;

  get diagnostics v_nb = row_count;

  -- CHAQUE ouverture de la file est auditée (mêmes règles que les pièces).
  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'admin_file_lieux', p_statut,
          jsonb_build_object('nb_lieux', v_nb, 'type', p_type,
                             'anciennete_min_jours', p_anciennete_min_jours));
end;
$func$;

revoke all on function public.admin_file_lieux(text, text, int)
  from public, anon;
grant execute on function public.admin_file_lieux(text, text, int)
  to authenticated;

commit;
