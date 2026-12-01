-- ============================================================================
-- MONTOTEM — 20261108000010 : Lieux et outillage — RPC prestataire _v1.
--
-- Point 2 de la phase « Lieux & Outillage ». Portée stricte : AUCUN impact
-- sur le matching, les prix ni le wallet.
--
-- Contenu :
--   1. colonnes additives client_request_id (pro_lieu, pro_outillage) +
--      index uniques partiels (idempotence par requête client) ;
--   2. garde commune pro_lieux_garde() : flag kill switch, auth.uid(),
--      prestataire existant, REFUS d'un prestataire suspendu
--      (profiles.is_suspended — convention 034_fn_missions) ;
--   3. pro_declarer_lieu recréé AVEC p_client_request_id (l'ancienne
--      signature à 8 arguments est supprimée pour éviter toute surcharge) ;
--   4. pro_modifier_lieu (NOUVEAU) : modification de son PROPRE lieu,
--      mêmes règles de validation que la déclaration, type immuable,
--      la vérification antérieure est annulée (statut repasse à 'declare') ;
--   5. pro_supprimer_lieu recréé (même signature) derrière la garde ;
--   6. pro_declarer_outillage / pro_supprimer_outillage renommés en
--      pro_declarer_outil / pro_retirer_outil (anciennes signatures
--      supprimées), pro_declarer_outil avec idempotence client_request_id ;
--   7. grants ciblés (revoke public/anon, grant authenticated).
--
-- Conventions inchangées : security definer + search_path épinglé,
-- audit admin_audit_log, aucune écriture directe, limites via app_config.
-- ============================================================================

begin;
set local search_path = public, extensions;

-- -----------------------------------------------------------------------------
-- 1. Colonnes d'idempotence (100 % additives)
-- -----------------------------------------------------------------------------
alter table public.pro_lieu
  add column if not exists client_request_id text;

create unique index if not exists uq_pro_lieu_client_request
  on public.pro_lieu (provider_id, client_request_id)
  where client_request_id is not null;

alter table public.pro_outillage
  add column if not exists client_request_id text;

create unique index if not exists uq_pro_outillage_client_request
  on public.pro_outillage (provider_id, client_request_id)
  where client_request_id is not null;

-- -----------------------------------------------------------------------------
-- 2. Garde commune aux 5 RPC prestataire _v1 :
--    flag + auth.uid() + prestataire existant + NON suspendu.
--    Renvoie l'uid du prestataire (utilisé comme provider_id partout).
-- -----------------------------------------------------------------------------
create or replace function public.pro_lieux_garde()
returns uuid
language plpgsql
stable
security definer
set search_path = public, extensions
as $func$
declare v_uid uuid := auth.uid();
begin
  if not public.pro_lieux_flag() then
    raise exception 'La fonctionnalité lieux et outillage est actuellement désactivée';
  end if;
  if v_uid is null then
    raise exception 'Non connecté';
  end if;
  if not exists (select 1 from public.providers pr where pr.id = v_uid) then
    raise exception 'Réservé aux prestataires';
  end if;
  -- Prestataire suspendu : aucun mouvement (convention 034_fn_missions).
  if exists (select 1 from public.profiles pf
             where pf.id = v_uid and pf.is_suspended) then
    raise exception 'Compte suspendu';
  end if;
  return v_uid;
end;
$func$;

-- -----------------------------------------------------------------------------
-- 3. pro_declarer_lieu _v1 : + p_client_request_id (idempotence).
--    L'ancienne signature (8 arguments) est SUPPRIMÉE pour éviter une
--    surcharge ambiguë. Les appels existants à 8 arguments restent valides
--    (p_client_request_id est optionnel, défaut null).
-- -----------------------------------------------------------------------------
drop function if exists public.pro_declarer_lieu(text, text, text, text,
  double precision, double precision, integer, jsonb);

create or replace function public.pro_declarer_lieu(
  p_type                 text,
  p_libelle              text,
  p_adresse_texte        text default null,
  p_repere_local         text default null,
  p_latitude             double precision default null,
  p_longitude            double precision default null,
  p_rayon_deplacement_km integer default null,
  p_horaires             jsonb default null,
  p_client_request_id    text default null
)
returns uuid
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_uid  uuid := public.pro_lieux_garde();
  v_id   uuid;
  v_max  integer := public.pro_mobile_rayon_max_km();
begin
  -- Idempotence : une requête déjà traitée renvoie le lieu créé tel quel,
  -- SANS réappliquer les valeurs (replay réseau, outbox, double-clic).
  if p_client_request_id is not null and btrim(p_client_request_id) <> '' then
    if length(btrim(p_client_request_id)) > 120 then
      raise exception 'Identifiant de requête trop long (120 caractères maximum)';
    end if;
    p_client_request_id := btrim(p_client_request_id);
    select id into v_id from public.pro_lieu
     where provider_id = v_uid and client_request_id = p_client_request_id;
    if v_id is not null then
      return v_id;
    end if;
  else
    p_client_request_id := null;
  end if;

  if p_type not in ('fixe', 'mobile') then
    raise exception 'Type de lieu invalide (fixe ou mobile)';
  end if;
  if p_libelle is null or length(btrim(p_libelle)) not between 2 and 120 then
    raise exception 'Libellé invalide (2 à 120 caractères)';
  end if;

  if p_type = 'fixe' then
    if coalesce(btrim(coalesce(p_adresse_texte, '')), '') = ''
       and coalesce(btrim(coalesce(p_repere_local, '')), '') = '' then
      raise exception 'Un lieu fixe exige une adresse ou un repère local';
    end if;
    if p_latitude is null or p_longitude is null then
      raise exception 'Un lieu fixe exige des coordonnées (latitude, longitude)';
    end if;
    -- Un lieu fixe n'a pas de rayon de déplacement.
    p_rayon_deplacement_km := null;
  else
    if p_rayon_deplacement_km is null then
      raise exception 'Un prestataire mobile doit déclarer son rayon de déplacement';
    end if;
    if p_rayon_deplacement_km < 1 or p_rayon_deplacement_km > v_max then
      raise exception 'Rayon de déplacement invalide (1 à % km)', v_max;
    end if;
  end if;

  -- Plages générales…
  if p_latitude is not null
     and (p_latitude < -90 or p_latitude > 90) then
    raise exception 'Latitude hors plage';
  end if;
  if p_longitude is not null
     and (p_longitude < -180 or p_longitude > 180) then
    raise exception 'Longitude hors plage';
  end if;
  -- …et cadrage Bénin (pays supporté) avec marge.
  if p_latitude is not null and p_longitude is not null
     and (p_latitude < 5.5 or p_latitude > 12.8
          or p_longitude < 0.5 or p_longitude > 4.2) then
    raise exception 'Coordonnées hors du Bénin';
  end if;

  insert into public.pro_lieu (provider_id, type, libelle, adresse_texte,
                               repere_local, latitude, longitude,
                               rayon_deplacement_km, horaires, statut,
                               client_request_id)
  values (v_uid, p_type, btrim(p_libelle),
          nullif(btrim(coalesce(p_adresse_texte, '')), ''),
          nullif(btrim(coalesce(p_repere_local, '')), ''),
          p_latitude, p_longitude, p_rayon_deplacement_km, p_horaires,
          'declare', p_client_request_id)
  on conflict (provider_id, type) do update
    set libelle              = excluded.libelle,
        adresse_texte        = excluded.adresse_texte,
        repere_local         = excluded.repere_local,
        latitude             = excluded.latitude,
        longitude            = excluded.longitude,
        rayon_deplacement_km = excluded.rayon_deplacement_km,
        horaires             = excluded.horaires,
        client_request_id    = excluded.client_request_id,
        -- re-déclaration : la vérification antérieure est annulée.
        statut               = 'declare',
        verifie_par          = null,
        verifie_le           = null,
        updated_at           = now()
  returning id into v_id;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'pro_declarer_lieu', v_id::text,
          jsonb_build_object('provider_id', v_uid, 'type', p_type,
                             'client_request_id', p_client_request_id));
  return v_id;
end;
$func$;

-- -----------------------------------------------------------------------------
-- 4. pro_modifier_lieu (NOUVEAU) : modification de son PROPRE lieu.
--    - le type de la ligne est IMMUABLE (un fixe ne devient pas mobile) ;
--    - mêmes règles de validation que pro_declarer_lieu, appliquées au type
--      existant ;
--    - la vérification antérieure est annulée (statut repasse à 'declare').
-- -----------------------------------------------------------------------------
create or replace function public.pro_modifier_lieu(
  p_lieu_id              uuid,
  p_libelle              text,
  p_adresse_texte        text default null,
  p_repere_local         text default null,
  p_latitude             double precision default null,
  p_longitude            double precision default null,
  p_rayon_deplacement_km integer default null,
  p_horaires             jsonb default null
)
returns uuid
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_uid  uuid := public.pro_lieux_garde();
  v_type text;
  v_max  integer := public.pro_mobile_rayon_max_km();
begin
  -- La ligne doit appartenir au prestataire appelant (auth.uid() = provider_id).
  select type into v_type from public.pro_lieu
   where id = p_lieu_id and provider_id = v_uid;
  if v_type is null then
    raise exception 'Lieu inconnu';
  end if;

  if p_libelle is null or length(btrim(p_libelle)) not between 2 and 120 then
    raise exception 'Libellé invalide (2 à 120 caractères)';
  end if;

  if v_type = 'fixe' then
    if coalesce(btrim(coalesce(p_adresse_texte, '')), '') = ''
       and coalesce(btrim(coalesce(p_repere_local, '')), '') = '' then
      raise exception 'Un lieu fixe exige une adresse ou un repère local';
    end if;
    if p_latitude is null or p_longitude is null then
      raise exception 'Un lieu fixe exige des coordonnées (latitude, longitude)';
    end if;
    -- Un lieu fixe n'a pas de rayon de déplacement.
    p_rayon_deplacement_km := null;
  else
    if p_rayon_deplacement_km is null then
      raise exception 'Un prestataire mobile doit déclarer son rayon de déplacement';
    end if;
    if p_rayon_deplacement_km < 1 or p_rayon_deplacement_km > v_max then
      raise exception 'Rayon de déplacement invalide (1 à % km)', v_max;
    end if;
  end if;

  -- Plages générales…
  if p_latitude is not null
     and (p_latitude < -90 or p_latitude > 90) then
    raise exception 'Latitude hors plage';
  end if;
  if p_longitude is not null
     and (p_longitude < -180 or p_longitude > 180) then
    raise exception 'Longitude hors plage';
  end if;
  -- …et cadrage Bénin (pays supporté) avec marge.
  if p_latitude is not null and p_longitude is not null
     and (p_latitude < 5.5 or p_latitude > 12.8
          or p_longitude < 0.5 or p_longitude > 4.2) then
    raise exception 'Coordonnées hors du Bénin';
  end if;

  update public.pro_lieu
     set libelle              = btrim(p_libelle),
         adresse_texte        = nullif(btrim(coalesce(p_adresse_texte, '')), ''),
         repere_local         = nullif(btrim(coalesce(p_repere_local, '')), ''),
         latitude             = p_latitude,
         longitude            = p_longitude,
         rayon_deplacement_km = p_rayon_deplacement_km,
         horaires             = p_horaires,
         -- modification : la vérification antérieure est annulée.
         statut               = 'declare',
         verifie_par          = null,
         verifie_le           = null,
         updated_at           = now()
   where id = p_lieu_id and provider_id = v_uid;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'pro_modifier_lieu', p_lieu_id::text,
          jsonb_build_object('provider_id', v_uid, 'type', v_type));
  return p_lieu_id;
end;
$func$;

-- -----------------------------------------------------------------------------
-- 5. pro_supprimer_lieu : même signature, derrière la garde commune
--    (flag + prestataire existant + non suspendu), suppression de sa
--    PROPRE ligne uniquement.
-- -----------------------------------------------------------------------------
create or replace function public.pro_supprimer_lieu(p_lieu_id uuid)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare v_uid uuid := public.pro_lieux_garde();
begin
  delete from public.pro_lieu
   where id = p_lieu_id and provider_id = v_uid;
  if not found then
    raise exception 'Lieu inconnu';
  end if;
  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'pro_supprimer_lieu', p_lieu_id::text,
          jsonb_build_object('provider_id', v_uid));
end;
$func$;

-- -----------------------------------------------------------------------------
-- 6. Outillage _v1 : renommage pro_declarer_outillage → pro_declarer_outil
--    et pro_supprimer_outillage → pro_retirer_outil (anciennes signatures
--    SUPPRIMÉES), idempotence par client_request_id sur la déclaration.
-- -----------------------------------------------------------------------------
drop function if exists public.pro_declarer_outillage(text, integer, text);
drop function if exists public.pro_supprimer_outillage(text);

create or replace function public.pro_declarer_outil(
  p_outil_code        text,
  p_quantite          integer default 1,
  p_libelle_libre     text default null,
  p_client_request_id text default null
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare v_uid uuid := public.pro_lieux_garde();
begin
  -- Idempotence : une requête déjà traitée ne modifie RIEN (replay réseau).
  if p_client_request_id is not null and btrim(p_client_request_id) <> '' then
    if length(btrim(p_client_request_id)) > 120 then
      raise exception 'Identifiant de requête trop long (120 caractères maximum)';
    end if;
    p_client_request_id := btrim(p_client_request_id);
    if exists (select 1 from public.pro_outillage
               where provider_id = v_uid
                 and client_request_id = p_client_request_id) then
      return;
    end if;
  else
    p_client_request_id := null;
  end if;

  if p_quantite is null or p_quantite < 1 or p_quantite > 999 then
    raise exception 'Quantité invalide (1 à 999)';
  end if;
  if not exists (select 1 from public.outil_type o
                 where o.code = p_outil_code
                   and coalesce(o.actif, true)) then
    raise exception 'Outil inconnu ou désactivé (proposez-le via le référentiel)';
  end if;

  insert into public.pro_outillage (provider_id, outil_code, libelle_libre,
                                    quantite, etat, client_request_id)
  values (v_uid, p_outil_code, nullif(btrim(coalesce(p_libelle_libre, '')), ''),
          p_quantite, 'declare', p_client_request_id)
  on conflict (provider_id, outil_code) do update
    set libelle_libre    = excluded.libelle_libre,
        quantite         = excluded.quantite,
        client_request_id = excluded.client_request_id,
        -- re-déclaration : la vérification antérieure est annulée.
        etat             = 'declare',
        verifie_par      = null,
        verifie_le       = null,
        updated_at       = now();

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'pro_declarer_outil', p_outil_code,
          jsonb_build_object('provider_id', v_uid, 'quantite', p_quantite,
                             'client_request_id', p_client_request_id));
end;
$func$;

create or replace function public.pro_retirer_outil(p_outil_code text)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare v_uid uuid := public.pro_lieux_garde();
begin
  delete from public.pro_outillage
   where outil_code = p_outil_code and provider_id = v_uid;
  if not found then
    raise exception 'Outil inconnu dans votre outillage';
  end if;
  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'pro_retirer_outil', p_outil_code,
          jsonb_build_object('provider_id', v_uid));
end;
$func$;

-- -----------------------------------------------------------------------------
-- 7. Grants ciblés (r3) — nouvelles signatures uniquement.
--    (les anciennes signatures sont supprimées ci-dessus : plus rien à
--    révoquer pour elles)
-- -----------------------------------------------------------------------------
revoke all on function public.pro_lieux_garde() from public, anon;
grant execute on function public.pro_lieux_garde() to authenticated;

revoke all on function public.pro_declarer_lieu(text, text, text, text,
  double precision, double precision, integer, jsonb, text) from public, anon;
grant execute on function public.pro_declarer_lieu(text, text, text, text,
  double precision, double precision, integer, jsonb, text) to authenticated;

revoke all on function public.pro_modifier_lieu(uuid, text, text, text,
  double precision, double precision, integer, jsonb) from public, anon;
grant execute on function public.pro_modifier_lieu(uuid, text, text, text,
  double precision, double precision, integer, jsonb) to authenticated;

revoke all on function public.pro_supprimer_lieu(uuid) from public, anon;
grant execute on function public.pro_supprimer_lieu(uuid) to authenticated;

revoke all on function public.pro_declarer_outil(text, integer, text, text)
  from public, anon;
grant execute on function public.pro_declarer_outil(text, integer, text, text)
  to authenticated;

revoke all on function public.pro_retirer_outil(text) from public, anon;
grant execute on function public.pro_retirer_outil(text) to authenticated;

commit;
