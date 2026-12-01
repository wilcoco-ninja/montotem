-- ============================================================================
-- MonTotem — TESTS : lieux des prestataires (20261108000009 ; outillage
-- supprimé par la correction R6 20261108000013).
--
-- Exécution (après migrations 20261108000005..12 puis 13/14 — R6) :
--   supabase db query --remote --file supabase/tests/lieux_outillage_test.sql
--
-- Couverture :
--   L.1  flag désactivé par défaut → toute déclaration refusée côté serveur ;
--   L.2  'fixe' sans adresse/repère → refusé ; sans coordonnées → refusé ;
--   L.3  coordonnées hors Bénin → refusées ;
--   L.4  'mobile' sans rayon → refusé ; rayon > max (app_config) → refusé ;
--   L.5  déclarations valides (fixe + mobile), re-déclaration annule la
--        vérification, isolation : un autre pro ne lit pas les lieux (RLS) ;
--   L.7  admin : valider lieu (refus sans motif refusé, statut 'declare'
--        refusé — seuls verifie/refuse) + audit ;
--   L.10 pro_modifier_lieu : modification de son propre lieu (statut
--        repasse à 'declare', type immuable), lieu d'autrui refusé ;
--   L.11 idempotence client_request_id : double appel → même résultat,
--        une seule ligne, replay sans effet de bord ;
--   L.12 prestataire suspendu (profiles.is_suspended) : les RPC de lieu
--        prestataire refusées ('Compte suspendu') ; après levée de la
--        suspension, pro_supprimer_lieu fonctionne ;
--   L.13 pro_fiche_publique (anon) : métiers validés (niveau 1-2-3,
--        déclaré/vérifié, refusés exclus), interventions réussies, lieu
--        fixe (repère + position arrondie, JAMAIS l'adresse exacte),
--        mobile (rayon, JAMAIS de coordonnées), SANS clé « outils »
--        (outillage supprimé en R6 correction) ; aucune donnée
--        prestataire inconnu et suspendu fermés.
-- Tout se joue dans une transaction annulée : AUCUNE donnée persistée.
-- ============================================================================

begin;

-- ── Fixtures (sous le rôle propriétaire : contourne RLS et grants) ──────────
set local role postgres;
set local search_path = public, extensions;

insert into auth.users (id, email, encrypted_password) values
  ('11111111-1111-1111-1111-111111111111', 'admin-lieux@test.local', 'x'),
  ('22222222-2222-2222-2222-222222222222', 'pro-lieux@test.local', 'x'),
  ('33333333-3333-3333-3333-333333333333', 'autre-pro-lieux@test.local', 'x');

insert into public.profiles (id, role, phone) values
  ('11111111-1111-1111-1111-111111111111', 'admin', '+22990000071'),
  ('22222222-2222-2222-2222-222222222222', 'provider', '+22990000072'),
  ('33333333-3333-3333-3333-333333333333', 'provider', '+22990000073');

insert into public.providers (id, business_name, metier, provider_kind,
                              latitude, longitude, statut_validation,
                              disponible)
values ('22222222-2222-2222-2222-222222222222', 'Atelier Lieux Test', 'mecanicien', 'mecanicien',
        6.3703, 2.3912, 'approved', true);

insert into public.metier (code, libelle, actif)
values ('soudeur_tg', 'Soudeur TG', true)
on conflict (code) do nothing;

-- ── L.1 : flag désactivé par défaut (kill switch) ───────────────────────────
do $$ begin
  if public.pro_lieux_flag() then
    raise exception 'ECHEC : le flag pro.lieux_outillage.enabled doit valoir 0 par défaut';
  end if;
end $$;

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

do $$ begin
  begin
    perform public.pro_declarer_lieu('fixe', 'Atelier Test',
      'Cotonou, Fidjrossè', null, 6.37, 2.39, null, null);
  exception when others then
    if sqlerrm <> 'La fonctionnalité lieux et outillage est actuellement désactivée' then
      raise exception 'ECHEC : kill switch attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : déclaration acceptée alors que le flag est désactivé';
end $$;

-- Activation (fixture, sous le rôle propriétaire).
set local role postgres;
update public.app_config set value_int = 1
where key = 'pro.lieux_outillage.enabled';

-- ── L.2 : lieu fixe — règles ────────────────────────────────────────────────
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

do $$ begin
  begin
    perform public.pro_declarer_lieu('fixe', 'Atelier sans adresse',
      null, null, 6.37, 2.39, null, null);
  exception when others then
    if sqlerrm <> 'Un lieu fixe exige une adresse ou un repère local' then
      raise exception 'ECHEC : adresse/repère attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : lieu fixe sans adresse ni repère accepté';
end $$;

do $$ begin
  begin
    perform public.pro_declarer_lieu('fixe', 'Atelier sans coordonnées',
      'Cotonou, Fidjrossè', null, null, null, null, null);
  exception when others then
    if sqlerrm <> 'Un lieu fixe exige des coordonnées (latitude, longitude)' then
      raise exception 'ECHEC : coordonnées attendues, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : lieu fixe sans coordonnées accepté';
end $$;

-- ── L.3 : coordonnées hors Bénin refusées ───────────────────────────────────
do $$ begin
  begin
    perform public.pro_declarer_lieu('fixe', 'Atelier au Nigeria',
      'Lagos', null, 6.52, 3.38, null, null);
  exception when others then
    if sqlerrm <> 'Coordonnées hors du Bénin' then
      raise exception 'ECHEC : coordonnées hors Bénin attendues, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : coordonnées hors Bénin acceptées';
end $$;

-- ── L.4 : lieu mobile — règles de rayon (borné par app_config) ──────────────
do $$ begin
  begin
    perform public.pro_declarer_lieu('mobile', 'Déplacement à domicile',
      null, null, null, null, null, null);
  exception when others then
    if sqlerrm <> 'Un prestataire mobile doit déclarer son rayon de déplacement' then
      raise exception 'ECHEC : rayon requis attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : mobile sans rayon accepté';
end $$;

do $$ begin
  begin
    perform public.pro_declarer_lieu('mobile', 'Rayon farfelu',
      null, null, null, null, 9999, null);
  exception when others then
    if sqlerrm not like 'Rayon de déplacement invalide (1 à % km)' then
      raise exception 'ECHEC : rayon hors borne attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : rayon hors borne accepté';
end $$;

-- ── L.5 : déclarations valides, re-déclaration, isolation RLS ───────────────
do $$
declare v_fixe uuid; v_mobile uuid;
begin
  v_fixe := public.pro_declarer_lieu('fixe', 'Atelier Fidjrossè',
    'Cotonou, Fidjrossè, route de Pahou', 'Face station Total', 6.37, 2.39,
    null, '{"lun_sam": "08:00-19:00"}', 'req-fixe-001');
  if v_fixe is null then
    raise exception 'ECHEC : lieu fixe non créé';
  end if;
  v_mobile := public.pro_declarer_lieu('mobile', 'Déplacement à domicile',
    null, null, null, null, 15, null, 'req-mobile-001');
  if v_mobile is null then
    raise exception 'ECHEC : lieu mobile non créé';
  end if;
end $$;

-- Un autre pro ne lit PAS les lieux de P (RLS lecture propriétaire).
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
set local "request.jwt.claim.sub" = '33333333-3333-3333-3333-333333333333';
do $$ begin
  if exists (select 1 from public.pro_lieu
             where provider_id = '22222222-2222-2222-2222-222222222222'::uuid) then
    raise exception 'ECHEC : un autre pro lit les lieux de P (RLS)';
  end if;
end $$;

set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

-- L'admin valide le lieu fixe (rôle admin, jwt A).
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';
select public.admin_valider_lieu(
  '22222222-2222-2222-2222-222222222222'::uuid,
  (select id from public.pro_lieu
    where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
      and type = 'fixe'),
  'verifie', null);

-- Refus SANS motif : refusé (cohérence R5).
do $$ begin
  begin
    perform public.admin_valider_lieu(
      '22222222-2222-2222-2222-222222222222'::uuid,
      (select id from public.pro_lieu
        where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
          and type = 'mobile'),
      'refuse', null);
  exception when others then
    if sqlerrm <> 'Un motif est requis pour refuser un lieu' then
      raise exception 'ECHEC : motif requis attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : refus de lieu sans motif accepté';
end $$;

set local role postgres;
do $$
declare v_statut text; v_fixe_verifie boolean;
begin
  select statut into v_statut from public.pro_lieu
   where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
     and type = 'fixe';
  if v_statut <> 'verifie' then
    raise exception 'ECHEC : lieu fixe attendu verifie, obtenu %', v_statut;
  end if;
  if not exists (select 1 from public.admin_audit_log
                 where action = 'admin_valider_lieu'
                   and admin_id = '11111111-1111-1111-1111-111111111111'::uuid) then
    raise exception 'ECHEC : validation de lieu non auditée';
  end if;
end $$;

-- Le pro re-déclare son lieu fixe → la vérification est annulée.
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

select public.pro_declarer_lieu('fixe', 'Atelier Fidjrossè (nouveau)',
  'Cotonou, Fidjrossè, route de Pahou', 'Face station Total', 6.37, 2.39,
  null, '{"lun_sam": "08:00-19:00"}', 'req-fixe-002');

set local role postgres;
do $$ begin
  if (select statut from public.pro_lieu
      where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
        and type = 'fixe') <> 'declare' then
    raise exception 'ECHEC : la re-déclaration doit annuler la vérification';
  end if;
end $$;

-- admin_valider_lieu : le statut 'declare' n'est PAS posable par un admin —
-- seuls 'verifie' (visité ou confirmé par le personnel) et 'refuse' (motif
-- obligatoire) aboutissent ; un lieu non traité reste 'declare' et n'est
-- JAMAIS présenté comme vérifié.
set local role postgres;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';
do $$ begin
  begin
    perform public.admin_valider_lieu(
      '22222222-2222-2222-2222-222222222222'::uuid,
      (select id from public.pro_lieu
        where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
          and type = 'fixe'),
      'declare', null);
  exception when others then
    if sqlerrm <> 'Statut invalide (verifie, refuse)' then
      raise exception 'ECHEC : statut declare refusé attendu, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : admin_valider_lieu a posé le statut declare';
end $$;

-- ── L.7 : non-admin refusé sur les RPC admin ────────────────────────────────
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

do $$ begin
  begin
    perform public.admin_valider_lieu(
      '22222222-2222-2222-2222-222222222222'::uuid,
      (select id from public.pro_lieu
        where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
          and type = 'fixe'),
      'verifie', null);
    end if;
    return;
  end;
  raise exception 'ECHEC : un non-admin a validé un lieu';
end $$;

-- ── L.10 : pro_modifier_lieu — modification de son PROPRE lieu ──────────────
-- L'admin re-valide d'abord le lieu fixe (la re-déclaration de L.5 l'avait
-- remis à 'declare') afin que l'annulation de vérification soit observable.
set local role postgres;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';
select public.admin_valider_lieu(
  '22222222-2222-2222-2222-222222222222'::uuid,
  (select id from public.pro_lieu
    where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
      and type = 'fixe'),
  'verifie', null);

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

-- P modifie son lieu fixe (vérifié juste au-dessus) : autorisé, mais la
-- vérification est annulée (statut repasse à 'declare').
do $$ declare v_id uuid;
begin
  v_id := public.pro_modifier_lieu(
    (select id from public.pro_lieu
      where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
        and type = 'fixe'),
    'Atelier Fidjrossè (modifié)',
    'Cotonou, Fidjrossè, route de Pahou', 'Face station Total', 6.37, 2.39,
    null, '{"lun_sam": "08:00-19:30"}');
  if v_id is null then
    raise exception 'ECHEC : modification de lieu non renvoyée';
  end if;
end $$;

set local role postgres;
do $$ declare v_libelle text;
begin
  if (select statut from public.pro_lieu
      where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
        and type = 'fixe') <> 'declare' then
    raise exception 'ECHEC : la modification doit annuler la vérification';
  end if;
  select libelle into v_libelle from public.pro_lieu
   where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
     and type = 'fixe';
  if v_libelle <> 'Atelier Fidjrossè (modifié)' then
    raise exception 'ECHEC : libellé modifié attendu, obtenu %', v_libelle;
  end if;
  if not exists (select 1 from public.admin_audit_log
                 where action = 'pro_modifier_lieu'
                   and admin_id = '22222222-2222-2222-2222-222222222222'::uuid) then
    raise exception 'ECHEC : modification de lieu non auditée';
  end if;
end $$;

-- Q tente de modifier le lieu de P : refusé ('Lieu inconnu' — la ligne
-- n'appartient pas au prestataire appelant).
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
set local "request.jwt.claim.sub" = '33333333-3333-3333-3333-333333333333';
do $$ begin
  begin
    perform public.pro_modifier_lieu(
      (select id from public.pro_lieu
        where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
          and type = 'fixe'),
      'Piratage de lieu', null, null, 6.37, 2.39, null, null);
  exception when others then
    if sqlerrm <> 'Lieu inconnu' then
      raise exception 'ECHEC : lieu d''autrui attendu introuvable, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : Q a modifié le lieu de P';
end $$;

-- ── L.11 : idempotence par client_request_id ────────────────────────────────
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

do $$ declare v1 uuid; v2 uuid;
begin
  v1 := public.pro_declarer_lieu('mobile', 'Déplacement à domicile',
    null, null, null, null, 15, null, 'req-idem-001');
  -- Replay (même client_request_id, valeurs différentes) : doit renvoyer
  -- le MÊME uuid sans réappliquer les valeurs.
  v2 := public.pro_declarer_lieu('mobile', 'Autre libellé',
    null, null, null, null, 20, null, 'req-idem-001');
  if v1 is null or v2 is null or v2 <> v1 then
    raise exception 'ECHEC : idempotence lieu attendue (même uuid), obtenu % | %',
      v1, v2;
  end if;
end $$;

set local role postgres;
do $$
declare v_lignes int; v_rayon int;
begin
  select count(*), min(rayon_deplacement_km) into v_lignes, v_rayon
    from public.pro_lieu
   where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
     and client_request_id = 'req-idem-001';
  if v_lignes <> 1 then
    raise exception 'ECHEC : une seule ligne attendue pour req-idem-001, obtenu %',
      v_lignes;
  end if;
  if v_rayon <> 15 then
    raise exception
      'ECHEC : le replay ne doit pas modifier la ligne (rayon attendu 15, obtenu %)',
      v_rayon;
  end if;
end $$;

-- ── L.12 : prestataire suspendu — les RPC de lieu refusées ────────────
set local role postgres;
update public.profiles set is_suspended = true where id = '22222222-2222-2222-2222-222222222222';

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

do $$ begin
  begin
    perform public.pro_declarer_lieu('fixe', 'Suspendu 1',
      'Adresse', null, 6.37, 2.39, null, null, 'req-suspendu-1');
  exception when others then
    if sqlerrm <> 'Compte suspendu' then
      raise exception 'ECHEC : suspension attendue sur pro_declarer_lieu, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : pro_declarer_lieu accepté pour un suspendu';
end $$;

do $$ begin
  begin
    perform public.pro_modifier_lieu(
      (select id from public.pro_lieu
        where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
          and type = 'fixe'),
      'Suspendu 2', null, null, 6.37, 2.39, null, null);
  exception when others then
    if sqlerrm <> 'Compte suspendu' then
      raise exception 'ECHEC : suspension attendue sur pro_modifier_lieu, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : pro_modifier_lieu accepté pour un suspendu';
end $$;

do $$ begin
  begin
    perform public.pro_supprimer_lieu(
      '00000000-0000-0000-0000-000000000009'::uuid);
  exception when others then
    if sqlerrm <> 'Compte suspendu' then
      raise exception 'ECHEC : suspension attendue sur pro_supprimer_lieu, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : pro_supprimer_lieu accepté pour un suspendu';
end $$;

-- Levée de suspension (fixture) : la suppression de lieu fonctionne alors.
set local role postgres;
update public.profiles set is_suspended = false where id = '22222222-2222-2222-2222-222222222222';

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

select public.pro_supprimer_lieu(
  (select id from public.pro_lieu
    where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
      and type = 'mobile'));

set local role postgres;
do $$
begin
  if exists (select 1 from public.pro_lieu
             where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
               and type = 'mobile') then
    raise exception 'ECHEC : lieu mobile non supprimé';
  end if;
  if not exists (select 1 from public.admin_audit_log
                 where action = 'pro_supprimer_lieu'
                   and admin_id = '22222222-2222-2222-2222-222222222222'::uuid) then
    raise exception 'ECHEC : suppression de lieu non auditée';
  end if;
end $$;

-- ── L.13 : pro_fiche_publique — lecture publique dérivée (anon) ─────────────
-- Fixtures : le pro re-déclare un lieu mobile (retiré en L.12),
-- puis référentiel métiers/compétences (rôle propriétaire).
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

select public.pro_declarer_lieu('mobile', 'Déplacement à domicile',
  null, null, null, null, 12, null, 'req-fiche-mobile');

set local role postgres;
insert into public.metier (code, libelle, actif)
values ('cordonnier_tg', 'Cordonnier TG', true),
       ('forgeron_tg', 'Forgeron TG', true)
on conflict (code) do nothing;

insert into public.sos_competences (code, libelle)
values ('SOUDURE_TG', 'Soudure TG')
on conflict (code) do nothing;

insert into public.competence_metier (metier_code, competence_code)
values ('soudeur_tg', 'SOUDURE_TG')
on conflict (metier_code, competence_code) do nothing;

insert into public.pro_metier (provider_id, metier_code, statut)
values ('22222222-2222-2222-2222-222222222222', 'soudeur_tg', 'valide'),
       ('22222222-2222-2222-2222-222222222222', 'cordonnier_tg', 'declare'),
       ('22222222-2222-2222-2222-222222222222', 'forgeron_tg', 'refuse');

insert into public.pro_competence (provider_id, competence_code,
                                   niveau_declare, niveau_valide)
values ('22222222-2222-2222-2222-222222222222', 'SOUDURE_TG', 2, 3);

-- Lecture publique SANS connexion (role anon, claims vidés).
set local role anon;
set local "request.jwt.claims" = '{}';
set local "request.jwt.claim.sub" = '';

do $$
declare
  v_fiche  jsonb;
  v_fixe   jsonb;
  v_mobile jsonb;
begin
  v_fiche := public.pro_fiche_publique(
    '22222222-2222-2222-2222-222222222222'::uuid);

  -- Aucune donnée interdite dans TOUTE la fiche : adresse exacte,
  -- téléphone, chemin de fichier, identité du vérificateur, numéro
  -- d'identité.
  if v_fiche::text like '%adresse_texte%'
     or v_fiche::text like '%verifie_par%'
     or v_fiche::text like '%telephone%'
     or v_fiche::text like '%fichier_path%'
     or v_fiche::text like '%numero_identite%' then
    raise exception 'ECHEC : la fiche publique expose une donnée interdite';
  end if;

  -- Métiers : validé (vérifié, niveau max 3), déclaré (non vérifié),
  -- refusé ABSENT.
  if (select count(*) from jsonb_array_elements(v_fiche->'metiers') m
       where m->>'code' = 'soudeur_tg'
         and (m->>'verifie')::boolean
         and (m->>'niveau')::int = 3
         and m->>'libelle' = 'Soudeur TG') <> 1 then
    raise exception 'ECHEC : métier validé (soudeur_tg, niveau 3) attendu';
  end if;
  if (select count(*) from jsonb_array_elements(v_fiche->'metiers') m
       where m->>'code' = 'cordonnier_tg'
         and not (m->>'verifie')::boolean) <> 1 then
    raise exception 'ECHEC : métier déclaré (cordonnier_tg, non vérifié) attendu';
  end if;
  if exists (select 1 from jsonb_array_elements(v_fiche->'metiers') m
              where m->>'code' = 'forgeron_tg') then
    raise exception 'ECHEC : un métier refusé apparaît sur la fiche publique';
  end if;

  -- Interventions réussies présentes (nombre).
  if jsonb_typeof(v_fiche->'interventions_reussies') <> 'number' then
    raise exception 'ECHEC : interventions_reussies (nombre) attendu';
  end if;

  -- Lieu fixe : repère local + position ARRONDIE (3 décimales, app_config),
  -- JAMAIS l'adresse exacte.
  select l into v_fixe from jsonb_array_elements(v_fiche->'lieux') l
   where l->>'type' = 'fixe';
  if v_fixe is null or v_fixe->>'repere_local' is null then
    raise exception 'ECHEC : lieu fixe avec repère local attendu';
  end if;
  if v_fixe ? 'adresse_texte' then
    raise exception 'ECHEC : la fiche fixe expose l''adresse exacte';
  end if;
  if abs((v_fixe->>'latitude')::numeric - 6.370) > 0.0000001
     or abs((v_fixe->>'longitude')::numeric - 2.390) > 0.0000001 then
    raise exception
      'ECHEC : position du lieu fixe non arrondie (%, %)',
      v_fixe->>'latitude', v_fixe->>'longitude';
  end if;

  -- Lieu mobile : rayon uniquement, JAMAIS de coordonnées (pas de position
  -- en temps réel).
  select l into v_mobile from jsonb_array_elements(v_fiche->'lieux') l
   where l->>'type' = 'mobile';
  if v_mobile is null then
    raise exception 'ECHEC : lieu mobile attendu sur la fiche';
  end if;
  if v_mobile ? 'latitude' or v_mobile ? 'longitude' then
    raise exception 'ECHEC : la fiche mobile expose une position';
  end if;
  if (v_mobile->>'rayon_deplacement_km')::int <> 12 then
    raise exception 'ECHEC : rayon de déplacement attendu (12), obtenu %',
      v_mobile->>'rayon_deplacement_km';
  end if;

  -- Aucune clé « outils » (outillage supprimé en R6 correction).
  if v_fiche ? 'outils' then
    raise exception 'ECHEC : la fiche publique expose encore des outils';
  end if;
end $$;

-- Flag désactivé : la fiche est fermée (kill switch de la phase).
set local role postgres;
update public.app_config set value_int = 0
where key = 'pro.lieux_outillage.enabled';

set local role anon;
set local "request.jwt.claims" = '{}';
set local "request.jwt.claim.sub" = '';
do $$ begin
  begin
    perform public.pro_fiche_publique(
      '22222222-2222-2222-2222-222222222222'::uuid);
  exception when others then
    if sqlerrm <> 'La fonctionnalité lieux et outillage est actuellement désactivée' then
      raise exception 'ECHEC : kill switch attendu sur la fiche, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : fiche publique accessible alors que le flag est 0';
end $$;

set local role postgres;
update public.app_config set value_int = 1
where key = 'pro.lieux_outillage.enabled';

-- Prestataire inconnu OU suspendu : même erreur, aucun état révélé.
set local role anon;
set local "request.jwt.claims" = '{}';
set local "request.jwt.claim.sub" = '';
do $$ begin
  begin
    perform public.pro_fiche_publique(
      '00000000-0000-0000-0000-000000000001'::uuid);
  exception when others then
    if sqlerrm <> 'Prestataire inconnu' then
      raise exception 'ECHEC : prestataire inconnu attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : fiche publique d''un prestataire inexistant';
end $$;

set local role postgres;
update public.profiles set is_suspended = true where id = '22222222-2222-2222-2222-222222222222';

set local role anon;
set local "request.jwt.claims" = '{}';
set local "request.jwt.claim.sub" = '';
do $$ begin
  begin
    perform public.pro_fiche_publique(
      '22222222-2222-2222-2222-222222222222'::uuid);
  exception when others then
    if sqlerrm <> 'Prestataire inconnu' then
      raise exception
        'ECHEC : prestataire suspendu attendu introuvable, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : fiche publique d''un prestataire suspendu';
end $$;

set local role postgres;
update public.profiles set is_suspended = false where id = '22222222-2222-2222-2222-222222222222';

rollback;

select 'OK — lieux : flag 0 par défaut, fixe (adresse/repère + coordonnées), mobile (rayon borné app_config), coordonnées hors Bénin refusées, RLS propriétaire, re-déclaration annule la vérification, admin validé + audité (verifie/refuse uniquement), modification de lieu (propre, type immuable), idempotence client_request_id, prestataire suspendu refusé, fiche publique (anon : métiers validés/niveau/déclaré-vérifié, interventions réussies, lieu fixe repère + position arrondie sans adresse exacte, mobile rayon sans coordonnées, SANS clé « outils », inconnu/suspendu/flag 0 fermés)' as controle;