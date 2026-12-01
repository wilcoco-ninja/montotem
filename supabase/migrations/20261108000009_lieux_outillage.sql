-- ============================================================================
-- MONTOTEM — 20261108000009 : Lieux et outillage des prestataires pro.
--
-- Contexte : deux types de prestataires — lieu fixe (garage, atelier,
-- boutique) OU mobile (outils embarqués, déplacement chez le client).
-- Un prestataire peut avoir un lieu fixe ET un mode mobile.
--
-- Portée stricte (point 1 « Données ») : AUCUN impact sur le matching,
-- les prix ni le wallet. sos_pannes.outillage_requis sert UNIQUEMENT à
-- l'affichage d'un badge — jamais à un classement.
--
-- Conventions :
--   - migration 100 % additive ;
--   - RLS dès la création, lecture propriétaire + admin ;
--   - AUCUNE écriture directe : RPC security definer, search_path épinglé ;
--   - limites lues dans app_config (jamais codées en dur) ;
--   - propositions de référentiel étendues au type 'outil'.
-- ============================================================================

begin;
set local search_path = public, extensions;

-- -----------------------------------------------------------------------------
-- 1. Flag + configuration (kill switch DÉSACTIVÉ par défaut — convention R2/R4)
-- -----------------------------------------------------------------------------
insert into public.app_config (key, value_int, note) values
  ('pro.lieux_outillage.enabled', 0,
   'Lieux et outillage du profil pro (0 = désactivé)'),
  ('pro_mobile_rayon_max_km', 50,
   'Rayon de déplacement maximal d''un prestataire mobile — PROPOSÉ à valider')
on conflict (key) do nothing;

create or replace function public.pro_lieux_flag()
returns boolean
language sql
stable
security definer
set search_path = public, extensions
as $func$
  select coalesce((select c.value_int from public.app_config c
                    where c.key = 'pro.lieux_outillage.enabled'), 0) = 1;
$func$;

-- Rayon maximal d'un mobile, lu dans app_config (jamais codé en dur).
create or replace function public.pro_mobile_rayon_max_km()
returns integer
language sql
stable
security definer
set search_path = public, extensions
as $func$
  select coalesce((select c.value_int from public.app_config c
                    where c.key = 'pro_mobile_rayon_max_km'), 50);
$func$;

-- -----------------------------------------------------------------------------
-- 2. Référentiel outil_type (alimenté par le référentiel R1 via métier_code ;
--    un outil absent passe par proposition_referentiel, type 'outil').
-- -----------------------------------------------------------------------------
create table if not exists public.outil_type (
  code       text primary key check (code ~ '^[a-z0-9_]+$'),
  libelle    text not null,
  metier_code text references public.metier (code) on delete set null,
  famille    text,
  -- traçabilité additive (convention R1) :
  source     text,
  actif      boolean
);

-- -----------------------------------------------------------------------------
-- 3. pro_lieu — lieu fixe ET/OU mode mobile (unique (provider_id, type) :
--    un lieu fixe + un mode mobile par prestataire).
-- -----------------------------------------------------------------------------
create table if not exists public.pro_lieu (
  id                    uuid primary key default gen_random_uuid(),
  provider_id           uuid not null references public.providers (id)
                        on delete cascade,
  type                  text not null check (type in ('fixe', 'mobile')),
  libelle               text not null,
  adresse_texte         text,
  repere_local          text,
  latitude              double precision,
  longitude             double precision,
  rayon_deplacement_km  integer,
  horaires              jsonb,
  statut                text not null default 'declare'
                        check (statut in ('declare', 'verifie', 'refuse')),
  verifie_par           uuid references public.profiles (id) on delete set null,
  verifie_le            timestamptz,
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now(),
  unique (provider_id, type)
);

create index if not exists pro_lieu_provider_idx
  on public.pro_lieu (provider_id, statut);

-- -----------------------------------------------------------------------------
-- 4. pro_outillage — outils déclarés du prestataire (état déclaré/vérifié).
-- -----------------------------------------------------------------------------
create table if not exists public.pro_outillage (
  provider_id    uuid not null references public.providers (id)
                 on delete cascade,
  outil_code     text not null references public.outil_type (code)
                 on delete cascade,
  libelle_libre  text,
  quantite       integer not null default 1 check (quantite > 0),
  etat           text not null default 'declare'
                 check (etat in ('declare', 'verifie')),
  verifie_par    uuid references public.profiles (id) on delete set null,
  verifie_le     timestamptz,
  updated_at     timestamptz not null default now(),
  primary key (provider_id, outil_code)
);

create index if not exists pro_outillage_outil_idx
  on public.pro_outillage (outil_code);

-- -----------------------------------------------------------------------------
-- 5. Extension additive de sos_pannes : outillage_requis — AFFICHAGE UNIQUEMENT
--    (badge), n'entre dans AUCUN classement ni matching.
-- -----------------------------------------------------------------------------
alter table public.sos_pannes
  add column if not exists outillage_requis text[] not null default '{}';

-- -----------------------------------------------------------------------------
-- 6. Propositions de référentiel : le type 'outil' rejoint la liste.
--    (contrainte remplacée additivement, statuts R5 conservés)
-- -----------------------------------------------------------------------------
alter table public.proposition_referentiel drop constraint
  if exists proposition_referentiel_type_check;
alter table public.proposition_referentiel
  add constraint proposition_referentiel_type_check
  check (type in ('metier', 'competence', 'diplome', 'vehicule', 'outil'));

-- -----------------------------------------------------------------------------
-- 7. RLS dès la création (lecture propriétaire + admin, écriture RPC-only).
-- -----------------------------------------------------------------------------
alter table public.outil_type    enable row level security;
alter table public.pro_lieu      enable row level security;
alter table public.pro_outillage enable row level security;

revoke all on public.outil_type    from anon, public;
revoke all on public.pro_lieu      from anon, public;
revoke all on public.pro_outillage from anon, public;
grant select on public.outil_type    to authenticated;
grant select on public.pro_lieu      to authenticated;
grant select on public.pro_outillage to authenticated;

drop policy if exists outil_type_lecture on public.outil_type;
create policy outil_type_lecture on public.outil_type
  for select to authenticated using (true);
-- Aucune écriture directe sur outil_type : admin_accepter_proposition (audit)
-- ou la suite (RPC admin). Déclencheur d'audit R1 pour toute écriture
-- propriétaire éventuelle (r6).
drop trigger if exists trg_outil_type_audit on public.outil_type;
create trigger trg_outil_type_audit
  after insert or update or delete on public.outil_type
  for each row execute function public.referentiel_audit();

drop policy if exists pro_lieu_lecture on public.pro_lieu;
create policy pro_lieu_lecture on public.pro_lieu
  for select to authenticated
  using (provider_id = auth.uid() or public.is_admin());

drop policy if exists pro_outillage_lecture on public.pro_outillage;
create policy pro_outillage_lecture on public.pro_outillage
  for select to authenticated
  using (provider_id = auth.uid() or public.is_admin());

-- -----------------------------------------------------------------------------
-- 8. RPC prestataire — déclarations (security definer, search_path épinglé).
--    Coordonnées validées : plages lat/lng + cadrage Bénin (pays supporté).
--    Règles : 'fixe' exige adresse OU repère + coordonnées ;
--             'mobile' exige rayon_deplacement_km, borné par app_config.
-- -----------------------------------------------------------------------------
create or replace function public.pro_declarer_lieu(
  p_type                 text,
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
  v_uid  uuid := auth.uid();
  v_id   uuid;
  v_max  integer := public.pro_mobile_rayon_max_km();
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
                               rayon_deplacement_km, horaires, statut)
  values (v_uid, p_type, btrim(p_libelle),
          nullif(btrim(coalesce(p_adresse_texte, '')), ''),
          nullif(btrim(coalesce(p_repere_local, '')), ''),
          p_latitude, p_longitude, p_rayon_deplacement_km, p_horaires,
          'declare')
  on conflict (provider_id, type) do update
    set libelle              = excluded.libelle,
        adresse_texte        = excluded.adresse_texte,
        repere_local         = excluded.repere_local,
        latitude             = excluded.latitude,
        longitude            = excluded.longitude,
        rayon_deplacement_km = excluded.rayon_deplacement_km,
        horaires             = excluded.horaires,
        -- re-déclaration : la vérification antérieure est annulée.
        statut               = 'declare',
        verifie_par          = null,
        verifie_le           = null,
        updated_at           = now()
  returning id into v_id;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'pro_declarer_lieu', v_id::text,
          jsonb_build_object('provider_id', v_uid, 'type', p_type));
  return v_id;
end;
$func$;

create or replace function public.pro_supprimer_lieu(p_lieu_id uuid)
returns void
language plpgsql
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

create or replace function public.pro_declarer_outillage(
  p_outil_code    text,
  p_quantite      integer default 1,
  p_libelle_libre text default null
)
returns void
language plpgsql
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
  if p_quantite is null or p_quantite < 1 or p_quantite > 999 then
    raise exception 'Quantité invalide (1 à 999)';
  end if;
  if not exists (select 1 from public.outil_type o
                 where o.code = p_outil_code
                   and coalesce(o.actif, true)) then
    raise exception 'Outil inconnu ou désactivé (proposez-le via le référentiel)';
  end if;

  insert into public.pro_outillage (provider_id, outil_code, libelle_libre,
                                    quantite, etat)
  values (v_uid, p_outil_code, nullif(btrim(coalesce(p_libelle_libre, '')), ''),
          p_quantite, 'declare')
  on conflict (provider_id, outil_code) do update
    set libelle_libre = excluded.libelle_libre,
        quantite      = excluded.quantite,
        -- re-déclaration : la vérification antérieure est annulée.
        etat          = 'declare',
        verifie_par   = null,
        verifie_le    = null,
        updated_at    = now();

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'pro_declarer_outillage', p_outil_code,
          jsonb_build_object('provider_id', v_uid, 'quantite', p_quantite));
end;
$func$;

create or replace function public.pro_supprimer_outillage(p_outil_code text)
returns void
language plpgsql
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
  delete from public.pro_outillage
   where outil_code = p_outil_code and provider_id = v_uid;
  if not found then
    raise exception 'Outil inconnu dans votre outillage';
  end if;
  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'pro_supprimer_outillage', p_outil_code,
          jsonb_build_object('provider_id', v_uid));
end;
$func$;

-- -----------------------------------------------------------------------------
-- 9. RPC admin — validation des lieux et de l'outillage (auditée).
-- -----------------------------------------------------------------------------
create or replace function public.admin_valider_lieu(
  p_provider_id uuid,
  p_lieu_id     uuid,
  p_statut      text,
  p_motif       text default null
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare v_uid uuid := auth.uid();
begin
  if not public.admin_peut_partenaires() then
    raise exception 'Réservé aux administrateurs';
  end if;
  if p_statut not in ('verifie', 'refuse', 'declare') then
    raise exception 'Statut invalide (verifie, refuse, declare)';
  end if;
  if p_statut = 'refuse' and coalesce(btrim(coalesce(p_motif, '')), '') = '' then
    raise exception 'Un motif est requis pour refuser un lieu';
  end if;

  update public.pro_lieu
     set statut      = p_statut,
         verifie_par = v_uid,
         verifie_le  = now(),
         updated_at  = now()
   where id = p_lieu_id
     and provider_id = p_provider_id;
  if not found then
    raise exception 'Lieu inconnu pour ce prestataire';
  end if;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'admin_valider_lieu', p_lieu_id::text,
          jsonb_build_object('provider_id', p_provider_id, 'statut', p_statut,
                             'motif', p_motif));
end;
$func$;

create or replace function public.admin_valider_outillage(
  p_provider_id uuid,
  p_outil_code  text,
  p_etat        text
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare v_uid uuid := auth.uid();
begin
  if not public.admin_peut_partenaires() then
    raise exception 'Réservé aux administrateurs';
  end if;
  if p_etat not in ('verifie', 'declare') then
    raise exception 'État invalide (verifie, declare)';
  end if;

  update public.pro_outillage
     set etat        = p_etat,
         verifie_par = case when p_etat = 'verifie' then v_uid end,
         verifie_le  = case when p_etat = 'verifie' then now() end,
         updated_at  = now()
   where provider_id = p_provider_id
     and outil_code = p_outil_code;
  if not found then
    raise exception 'Outil inconnu dans l''outillage de ce prestataire';
  end if;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'admin_valider_outillage', p_outil_code,
          jsonb_build_object('provider_id', p_provider_id, 'etat', p_etat));
end;
$func$;

-- -----------------------------------------------------------------------------
-- 10. Propositions de type 'outil' : acceptation et fusion étendues
--     (recréation additive des deux RPC R5 — mêmes signatures).
-- -----------------------------------------------------------------------------
create or replace function public.admin_accepter_proposition(
  p_proposition_id uuid
)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_uid     uuid := auth.uid();
  v_type    text;
  v_libelle text;
  v_code    text;
  v_cree    text;
begin
  if not public.admin_peut_partenaires() then
    raise exception 'Réservé aux administrateurs';
  end if;

  select type, libelle into v_type, v_libelle
  from public.proposition_referentiel
  where id = p_proposition_id;
  if v_type is null then
    raise exception 'Proposition inconnue';
  end if;

  v_code := public.admin_slug_referentiel(v_libelle);
  if v_code is null or length(v_code) < 2 then
    raise exception 'Libellé impropre à un code de référentiel';
  end if;

  if v_type = 'metier' then
    insert into public.metier (code, libelle, source, actif)
    values (v_code, v_libelle, 'proposition:' || p_proposition_id::text, true)
    on conflict (code) do nothing;
    if not found then
      raise exception 'Un métier avec ce code existe déjà (%). Utilisez la fusion.', v_code;
    end if;
    v_cree := 'metier:' || v_code;
  elsif v_type = 'competence' then
    insert into public.sos_competences (code, libelle)
    values (upper(v_code), v_libelle)
    on conflict (code) do nothing;
    if not found then
      raise exception 'Une compétence avec ce code existe déjà (%). Utilisez la fusion.', upper(v_code);
    end if;
    v_cree := 'competence:' || upper(v_code);
  elsif v_type = 'diplome' then
    insert into public.justificatif_type (code, libelle, source, actif)
    values (v_code, v_libelle, 'proposition:' || p_proposition_id::text, true)
    on conflict (code) do nothing;
    if not found then
      raise exception 'Un type de justificatif avec ce code existe déjà (%). Utilisez la fusion.', v_code;
    end if;
    v_cree := 'diplome:' || v_code;
  elsif v_type = 'vehicule' then
    insert into public.vehicule_type (code, libelle, source, actif)
    values (v_code, v_libelle, 'proposition:' || p_proposition_id::text, true)
    on conflict (code) do nothing;
    if not found then
      raise exception 'Un type de véhicule avec ce code existe déjà (%). Utilisez la fusion.', v_code;
    end if;
    v_cree := 'vehicule:' || v_code;
  elsif v_type = 'outil' then
    insert into public.outil_type (code, libelle, source, actif)
    values (v_code, v_libelle, 'proposition:' || p_proposition_id::text, true)
    on conflict (code) do nothing;
    if not found then
      raise exception 'Un outil avec ce code existe déjà (%). Utilisez la fusion.', v_code;
    end if;
    v_cree := 'outil:' || v_code;
  else
    raise exception 'Type de proposition invalide';
  end if;

  update public.proposition_referentiel
     set statut = 'acceptee', traitee_par = v_uid, traitee_le = now()
   where id = p_proposition_id and statut = 'en_attente';
  if not found then
    raise exception 'Proposition déjà traitée — vérifiez le référentiel';
  end if;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'admin_accepter_proposition', p_proposition_id::text,
          jsonb_build_object('type', v_type, 'libelle', v_libelle,
                             'cree', v_cree));
  return v_cree;
end;
$func$;

create or replace function public.admin_fusionner_proposition(
  p_proposition_id uuid,
  p_cible_code     text
)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_uid   uuid := auth.uid();
  v_type  text;
  v_cible text := btrim(coalesce(p_cible_code, ''));
begin
  if not public.admin_peut_partenaires() then
    raise exception 'Réservé aux administrateurs';
  end if;
  select type into v_type from public.proposition_referentiel
  where id = p_proposition_id;
  if v_type is null then
    raise exception 'Proposition inconnue';
  end if;
  if v_cible = '' then
    raise exception 'Code cible requis pour fusionner';
  end if;

  if v_type = 'metier' then
    v_cible := lower(v_cible);
    if not exists (select 1 from public.metier where code = v_cible) then
      raise exception 'Métier cible inconnu : %', v_cible;
    end if;
  elsif v_type = 'competence' then
    v_cible := upper(v_cible);
    if not exists (select 1 from public.sos_competences where code = v_cible) then
      raise exception 'Compétence cible inconnue : %', v_cible;
    end if;
  elsif v_type = 'diplome' then
    v_cible := lower(v_cible);
    if not exists (select 1 from public.justificatif_type where code = v_cible) then
      raise exception 'Type de justificatif cible inconnu : %', v_cible;
    end if;
  elsif v_type = 'vehicule' then
    v_cible := lower(v_cible);
    if not exists (select 1 from public.vehicule_type where code = v_cible) then
      raise exception 'Type de véhicule cible inconnu : %', v_cible;
    end if;
  elsif v_type = 'outil' then
    v_cible := lower(v_cible);
    if not exists (select 1 from public.outil_type where code = v_cible) then
      raise exception 'Outil cible inconnu : %', v_cible;
    end if;
  else
    raise exception 'Type de proposition invalide';
  end if;

  update public.proposition_referentiel
     set statut      = 'fusionnee',
         fusion_dans = v_type || ':' || v_cible,
         traitee_par = v_uid,
         traitee_le  = now()
   where id = p_proposition_id and statut = 'en_attente';
  if not found then
    raise exception 'Proposition inconnue ou déjà traitée';
  end if;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'admin_fusionner_proposition', p_proposition_id::text,
          jsonb_build_object('type', v_type, 'fusion_dans',
                             v_type || ':' || v_cible));
  return v_type || ':' || v_cible;
end;
$func$;

-- -----------------------------------------------------------------------------
-- 11. pro_proposer_referentiel : le type 'outil' rejoint la liste (recréation
--     additive — mêmes signature et comportement).
-- -----------------------------------------------------------------------------
create or replace function public.pro_proposer_referentiel(
  p_type        text,
  p_libelle     text,
  p_description text default ''
)
returns uuid
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare v_uid uuid := auth.uid(); v_id uuid;
begin
  if not public.pro_documents_flag() then
    raise exception 'La fonctionnalité documents pro est actuellement désactivée';
  end if;
  if v_uid is null then
    raise exception 'Non connecté';
  end if;
  if p_type not in ('metier', 'competence', 'diplome', 'vehicule', 'outil') then
    raise exception 'Type de proposition invalide';
  end if;
  if p_libelle is null or length(btrim(p_libelle)) not between 2 and 120 then
    raise exception 'Libellé invalide (2 à 120 caractères)';
  end if;

  insert into public.proposition_referentiel
    (type, libelle, description, propose_par, statut)
  values (p_type, btrim(p_libelle), coalesce(p_description, ''), v_uid,
          'en_attente')
  returning id into v_id;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'pro_proposer_referentiel', v_id::text,
          jsonb_build_object('type', p_type, 'libelle', btrim(p_libelle)));
  return v_id;
end;
$func$;

-- -----------------------------------------------------------------------------
-- 12. Grants ciblés (r3) — prestataires et admins.
-- -----------------------------------------------------------------------------
revoke all on function public.pro_lieux_flag() from public, anon;
grant execute on function public.pro_lieux_flag() to authenticated;
revoke all on function public.pro_mobile_rayon_max_km() from public, anon;
grant execute on function public.pro_mobile_rayon_max_km() to authenticated;

revoke all on function public.pro_declarer_lieu(text, text, text, text,
  double precision, double precision, integer, jsonb) from public, anon;
grant execute on function public.pro_declarer_lieu(text, text, text, text,
  double precision, double precision, integer, jsonb) to authenticated;
revoke all on function public.pro_supprimer_lieu(uuid) from public, anon;
grant execute on function public.pro_supprimer_lieu(uuid) to authenticated;
revoke all on function public.pro_declarer_outillage(text, integer, text) from public, anon;
grant execute on function public.pro_declarer_outillage(text, integer, text) to authenticated;
revoke all on function public.pro_supprimer_outillage(text) from public, anon;
grant execute on function public.pro_supprimer_outillage(text) to authenticated;

revoke all on function public.admin_valider_lieu(uuid, uuid, text, text) from public, anon;
grant execute on function public.admin_valider_lieu(uuid, uuid, text, text) to authenticated;
revoke all on function public.admin_valider_outillage(uuid, text, text) from public, anon;
grant execute on function public.admin_valider_outillage(uuid, text, text) to authenticated;

revoke all on function public.admin_accepter_proposition(uuid) from public, anon;
grant execute on function public.admin_accepter_proposition(uuid) to authenticated;
revoke all on function public.admin_fusionner_proposition(uuid, text) from public, anon;
grant execute on function public.admin_fusionner_proposition(uuid, text) to authenticated;
revoke all on function public.pro_proposer_referentiel(text, text, text) from public, anon;
grant execute on function public.pro_proposer_referentiel(text, text, text) to authenticated;

commit;
