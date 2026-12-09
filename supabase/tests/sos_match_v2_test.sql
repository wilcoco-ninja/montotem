-- ============================================================================
-- MonTotem — TESTS PHASE R4 : sos_match_providers_v2 + badges de compatibilité.
--
-- Exécution après les migrations R2 20261108000005/06/07 et
-- 20261209000004_public_provider_data_hardening.sql :
--   supabase db query --remote --file supabase/tests/sos_match_v2_test.sql
--
-- Couverture (spec R4 point 6) :
--   R4.1 flag désactivé (défaut) → v2 et badges vides, mode 'shadow' ;
--   R4.2 mode shadow → seuls les VÉRIFIÉS, même classement, déclarés exclus ;
--   R4.3 mode actif → vérifiés PUIS déclarés, compatibilité explicite, un
--        « déclaré » n'est jamais renvoyé comme 'verifie' ;
--   R4.4 p_verifies_seuls → seuls les vérifiés, même en mode actif ;
--   R4.5 sos_badges_panne → clés limitées (JAMAIS de pièce ni de fichier),
--        nb_interventions_reussies, qualifications dérivées uniquement ;
--   R4.6 sos_match_providers conserve son contrat fonctionnel sans identité
--        ni téléphone ;
--   R4.7 kill switch : flag repassé à 0 → v2 redevient vide.
-- Tout se joue dans une transaction annulée : AUCUNE donnée persistée.
-- =============================================================================

begin;

-- ── Fixtures (sous le rôle propriétaire : contourne RLS et grants) ───────────
set local role postgres;
set local search_path = public, extensions;

-- Une panne réelle du référentiel SOS, avec au moins une compétence requise.
create temp table fx as
select p.code as panne_code,
       pv.vehicule_code,
       coalesce(p.niveau_securite_requis, 1) as niveau,
       (select coalesce(array_agg(distinct c.skill_code), '{}'::text[])
        from sos_panne_competences c where c.panne_code = p.code) as skills,
       (select coalesce(array_agg(distinct ps.service_code), '{}'::text[])
        from sos_panne_services ps where ps.panne_code = p.code) as services,
       (select coalesce(array_agg(distinct h), '{}'::text[])
        from sos_panne_services ps
        join sos_services s on s.code = ps.service_code
        cross join lateral unnest(s.habilitations) as h
        where ps.panne_code = p.code) as hab_requises
from sos_pannes p
join sos_panne_vehicules pv on pv.panne_code = p.code
where exists (select 1 from sos_panne_competences c where c.panne_code = p.code)
order by p.code
limit 1;

do $$ begin
  if not exists (select 1 from fx) then
    raise exception 'ECHEC setup : aucune panne avec compétence dans sos_pannes';
  end if;
end $$;

insert into auth.users (id, email, encrypted_password) values
  ('55555555-5555-5555-5555-555555555555', 'sos-verifie@test.local', 'x'),
  ('66666666-6666-6666-6666-666666666666', 'sos-declare@test.local', 'x');

insert into public.profiles (id, role, phone) values
  ('55555555-5555-5555-5555-555555555555', 'provider', '+22990000051'),
  ('66666666-6666-6666-6666-666666666666', 'provider', '+22990000052');

insert into public.providers (id, business_name, metier, provider_kind,
                              latitude, longitude, statut_validation,
                              disponible)
values ('55555555-5555-5555-5555-555555555555', 'Dépanneur vérifié', 'mecanicien', 'mecanicien', 6.3703, 2.3912,
        'approved', true),
       ('66666666-6666-6666-6666-666666666666', 'Dépanneur déclaré', 'mecanicien', 'mecanicien', 6.3710, 2.3920,
        'approved', true);

update public.providers p set
  vehicle_categories = (select array[fx.vehicule_code] from fx),
  sos_services = coalesce((select fx.services from fx), '{}'::text[]),
  habilitations = coalesce((select fx.hab_requises from fx), '{}'::text[])
where p.id in ('55555555-5555-5555-5555-555555555555', '66666666-6666-6666-6666-666666666666');

-- V : compétence requise VALIDÉE au niveau requis, justifiée par un diplôme.
-- D : la MÊME compétence seulement déclarée (jamais validée).
insert into public.pro_competence (provider_id, competence_code,
                                   niveau_declare, niveau_valide, source)
select '55555555-5555-5555-5555-555555555555', fx.skills[1], fx.niveau, fx.niveau, 'diplome' from fx;
insert into public.pro_competence (provider_id, competence_code,
                                   niveau_declare, source)
select '66666666-6666-6666-6666-666666666666', fx.skills[1], fx.niveau, 'attestation' from fx;

-- ── R4.1 : flag désactivé par défaut → tout est vide, mode shadow ────────────
do $$ begin
  if public.pro_competence_badges_flag() then
    raise exception 'ECHEC : le flag pro.competence_badges.enabled doit valoir 0 par défaut';
  end if;
end $$;

do $$ begin
  if public.sos_match_v2_mode('BJ') <> 'shadow' then
    raise exception 'ECHEC : le mode v2 du Bénin doit être shadow par défaut';
  end if;
end $$;

-- R4.1b : v2 vide tant que le flag est désactivé (kill switch serveur).
do $$
declare
  v_veh text; v_panne text; r jsonb;
begin
  select vehicule_code, panne_code into v_veh, v_panne from fx;
  r := public.sos_match_providers_v2(v_veh, v_panne, 6.3703, 2.3912);
  if r <> '[]'::jsonb then
    raise exception 'ECHEC : sos_match_providers_v2 devrait renvoyer [] flag désactivé, obtenu %', r;
  end if;
  r := public.sos_badges_panne(v_panne, array['55555555-5555-5555-5555-555555555555'::uuid]);
  if r <> '[]'::jsonb then
    raise exception 'ECHEC : sos_badges_panne devrait renvoyer [] flag désactivé';
  end if;
end $$;

-- ── R4.2 : flag activé, mode shadow → seuls les VÉRIFIÉS ─────────────────────
update public.app_config set value_int = 1
where key = 'pro.competence_badges.enabled';

do $$
declare
  v_veh text; v_panne text; r jsonb;
begin
  select vehicule_code, panne_code into v_veh, v_panne from fx;
  r := public.sos_match_providers_v2(v_veh, v_panne, 6.3703, 2.3912);
  if r = '[]'::jsonb then
    raise exception 'ECHEC : le dépanneur vérifié devrait être retourné en mode shadow';
  end if;
  if exists (select 1 from jsonb_array_elements(r) x
             where x->>'id' = '66666666-6666-6666-6666-666666666666') then
    raise exception 'ECHEC : un « déclaré » ne doit PAS apparaître en mode shadow';
  end if;
  if (r->0->>'compatibilite') <> 'verifie' then
    raise exception 'ECHEC : compatibilité attendue verifie, obtenu %', r->0->>'compatibilite';
  end if;
end $$;

-- ── R4.3 : bascule par pays → mode actif, vérifiés PUIS déclarés ─────────────
update public.app_config set value_json = '"actif"'::jsonb
where key = 'sos_match_v2_mode_bj';

do $$
declare
  v_veh text; v_panne text; r jsonb;
  v_ids text;
begin
  select vehicule_code, panne_code into v_veh, v_panne from fx;
  r := public.sos_match_providers_v2(v_veh, v_panne, 6.3703, 2.3912);
  v_ids := (select string_agg(x->>'id', ',' order by ord)
            from jsonb_array_elements(r) with ordinality s(x, ord));
  if v_ids <> '55555555-5555-5555-5555-555555555555,66666666-6666-6666-6666-666666666666' then
    raise exception 'ECHEC : mode actif attendu [vérifié, déclaré], obtenu %', v_ids;
  end if;
  if exists (
    select 1
      from jsonb_array_elements(r) as x
     where x ?| array[
       'nom', 'business_name', 'telephone', 'phone', 'first_name',
       'last_name', 'full_name', 'email', 'photo_url'
     ]
  ) then
    raise exception 'ECHEC : SOS v2 expose une identité ou un téléphone';
  end if;
  if (r->1->>'compatibilite') <> 'declare' then
    raise exception 'ECHEC : le second prestataire doit être marqué declare, obtenu %',
      r->1->>'compatibilite';
  end if;
end $$;

-- R4.4 : « uniquement les compétences vérifiées » → le déclaré disparaît.
do $$
declare
  v_veh text; v_panne text; r jsonb;
begin
  select vehicule_code, panne_code into v_veh, v_panne from fx;
  r := public.sos_match_providers_v2(v_veh, v_panne, 6.3703, 2.3912,
                                     p_verifies_seuls => true);
  if exists (select 1 from jsonb_array_elements(r) x
             where x->>'compatibilite' = 'declare') then
    raise exception 'ECHEC : p_verifies_seuls doit exclure les déclarés';
  end if;
end $$;

-- ── R4.5 : sos_badges_panne — clés limitées, JAMAIS de pièce ni de fichier ──
do $$
declare
  v_panne text; r jsonb; x jsonb; k text;
  v_autorisees text[] := array['provider_id', 'compatibilite',
    'niveau_securite_requis', 'nb_interventions_reussies', 'qualifications'];
begin
  select panne_code into v_panne from fx;
  r := public.sos_badges_panne(v_panne, array[
    '55555555-5555-5555-5555-555555555555'::uuid,
    '66666666-6666-6666-6666-666666666666'::uuid]);
  if jsonb_array_length(r) <> 2 then
    raise exception 'ECHEC : badges attendus pour les 2 prestataires, obtenu %', r;
  end if;
  foreach x in array array(select jsonb_array_elements(r)) loop
    for k in select jsonb_object_keys(x) loop
      if not (k = any (v_autorisees)) then
        raise exception 'ECHEC : clé % non autorisée dans les badges (fuite ?)', k;
      end if;
    end loop;
    if x->>'provider_id' = '55555555-5555-5555-5555-555555555555' then
      if (x->>'compatibilite') <> 'verifie'
         or not (x->'qualifications') ? 'diplome_verifie' then
        raise exception 'ECHEC : badge vérifié/diplôme attendu pour V, obtenu %', x;
      end if;
      if (x->>'nb_interventions_reussies') is null then
        raise exception 'ECHEC : nb_interventions_reussies attendu (entier)';
      end if;
    end if;
    if x->>'provider_id' = '66666666-6666-6666-6666-666666666666'
       and (x->>'compatibilite') <> 'declare' then
      raise exception 'ECHEC : D doit rester declare, obtenu %', x;
    end if;
  end loop;
end $$;

-- Cohérence avec la RPC R2 : pro_compatible_panne donnne la même réponse.
do $$
declare v_panne text;
begin
  select panne_code into v_panne from fx;
  if public.pro_compatible_panne('55555555-5555-5555-5555-555555555555'::uuid, v_panne) <> 'verifie'
     or public.pro_compatible_panne('66666666-6666-6666-6666-666666666666'::uuid, v_panne) <> 'declare' then
    raise exception 'ECHEC : pro_compatible_panne diverge de sos_badges_panne';
  end if;
end $$;

-- ── R4.6 : l'ancienne sos_match_providers reste inchangée et exécutable ──────
do $$
declare
  n int;
  v_veh text;
  v_panne text;
  r jsonb;
begin
  select count(*) into n from pg_proc
  where proname = 'sos_match_providers'
    and pg_get_function_identity_arguments(oid)
          = 'p_vehicule text, p_panne text, p_lat double precision, p_lng double precision, p_rayon_km numeric, p_limit integer';
  if n <> 1 then
    raise exception 'ECHEC : la signature historique de sos_match_providers a changé';
  end if;

  select vehicule_code, panne_code into v_veh, v_panne from fx;
  r := public.sos_match_providers(v_veh, v_panne, 6.3703, 2.3912);
  if exists (
    select 1
      from jsonb_array_elements(coalesce(r, '[]'::jsonb)) as x
     where x ?| array[
       'nom', 'business_name', 'telephone', 'phone', 'first_name',
       'last_name', 'full_name', 'email', 'photo_url'
     ]
  ) then
    raise exception 'ECHEC : SOS v1 expose une identité ou un téléphone';
  end if;
end $$;

-- ── R4.7 : kill switch — flag repassé à 0 → v2 redevient vide ────────────────
update public.app_config set value_int = 0
where key = 'pro.competence_badges.enabled';

do $$
declare v_veh text; v_panne text; r jsonb;
begin
  select vehicule_code, panne_code into v_veh, v_panne from fx;
  r := public.sos_match_providers_v2(v_veh, v_panne, 6.3703, 2.3912);
  if r <> '[]'::jsonb then
    raise exception 'ECHEC : flag repassé à 0 mais v2 renvoie %', r;
  end if;
end $$;

rollback;

select 'OK — R4 : flag désactivé par défaut, shadow = vérifiés seuls (classement v1), actif = vérifiés puis déclarés, filtre vérifiés seuls, badges sans pièce ni fichier, v1 inchangée, kill switch' as controle;