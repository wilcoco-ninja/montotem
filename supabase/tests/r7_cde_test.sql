-- ============================================================================
-- MonTotem — TESTS : R7 C+D+E — pré-contrôles automatiques, file de
-- vérification et concurrence, visibilité et recharge (migrations
-- 20261108000020 + 20261108000021 + 20261108000022).
--
-- Exécution (après migrations 20261108000005..22) :
--   supabase db query --remote --file supabase/tests/r7_cde_test.sql
--
-- Couverture :
--   C.1  clés app_config par défaut (pré-contrôle 0, antivirus 0,
--        types_requis [], bail 15 min, alertes j3/j7, seuil recharge 0) ;
--   C.2  pro_precontrole_document : kill switch (flag 0) + accès réservé
--        service_role (authenticated REFUSÉ — le client ne peut jamais
--        marquer son propre dossier 'en_verification') ;
--   C.3  pré-contrôle nominal : écarts → 'refuse' + message GÉNÉRIQUE ;
--        passe → 'en_verification' + empreinte 64 hex ; doublon signalé
--        SANS blocage ; empreinte invalide refusée ;
--   C.4  porte antivirus : validation refusée tant que scan <> 'scan_ok'
--        quand l'option est active ; repasse quand scan_ok ;
--   C.5  soumission du dossier : document expiré → renvoi automatique ;
--        dossier incomplet (types_requis) → renvoi avec la liste ; nominal ;
--   D.1  prise exclusive : non-vérificateur refusé ; nominal ;
--   D.2  deux administrateurs ne traitent pas le même document (refus) ;
--   D.3  renouvellement de SA propre prise ; reprise après expiration
--        (auditée) ;
--   D.4  libération : SA prise uniquement ; prise d'autrui intouchable ;
--   D.5  file admin_file_documents : alertes j3/j7, doublon, scan_statut,
--        colonnes de prise, priorisation niveau 3 d'abord ;
--   D.6  double validation document (types_double_validation) : première →
--        DOUBLE_VALIDATION_ATTENTE ; le MÊME admin ne confirme pas ; un
--        AUTRE admin confirme ; lignes supprimées au passage à 'valide' ;
--   D.7  double validation compétence : niveau 3 → deux admins ; niveau 1-2
--        → validation simple ; habilitation → deux admins ;
--   D.8  conflit d'intérêt : un admin ne valide pas un compte qu'il a
--        créé/modifié (trace admin_audit_log) — document ET compétence ;
--   E.1  pro_est_visible : compte suspendu → invisible ;
--   E.2  flag R7 fermé : comportement historique (pas d'exigence contact) ;
--        compétence validée niveau 1 → visible ; sans compétence → non ;
--   E.3  seuil de recharge (app_config) : wallet absent / solde < seuil →
--        invisible ; solde >= seuil → visible (lecture seule du wallet) ;
--   E.4  niveau 2 : 'declare' NON visible ; validée + (flag fermé →
--        statut_validation approved / flag ouvert → etat 'verifie') ;
--   E.5  pro_visibilite_etat : message FR de la PREMIÈRE étape manquante
--        (contact, compétences, vérification), sans motif interne ;
--   E.6  sos_match_providers_v2 : mode shadow → champ 'visible' calculé,
--        aucun prestataire exclu, classement inchangé ; mode 'actif' →
--        les prestataires non visibles sont exclus (bascule par pays).
-- Tout se joue dans une transaction annulée : AUCUNE donnée persistée.
-- ============================================================================

begin;

-- ── Fixtures (sous le rôle propriétaire, SANS claims) ────────────────────────
set local role postgres;
set local search_path = public, extensions;

insert into auth.users (id, email, encrypted_password, phone,
                        phone_confirmed_at, email_confirmed_at)
values ('11111111-1111-1111-1111-111111111111',  'admin-r7cde@test.local',  'x', '+22990000101', now(),  now()),
       ('12121212-1212-1212-1212-121212121212', 'admin2-r7cde@test.local', 'x', '+22990000102', now(),  now()),
       ('22222222-2222-2222-2222-222222222222',  'pro-p-r7cde@test.local',  'x', '+22990000103', now(),  null),
       ('33333333-3333-3333-3333-333333333333',  'pro-q-r7cde@test.local',  'x', '+22990000104', null,   null),
       ('44444444-4444-4444-4444-444444444444',  'pro-e-r7cde@test.local',  'x', '+22990000105', null,   null);

insert into public.profiles (id, role, phone) values
  ('11111111-1111-1111-1111-111111111111',  'admin',    '+22990000101'),
  ('12121212-1212-1212-1212-121212121212', 'admin',    '+22990000102'),
  ('22222222-2222-2222-2222-222222222222',  'provider', '+22990000103'),
  ('33333333-3333-3333-3333-333333333333',  'provider', '+22990000104'),
  ('44444444-4444-4444-4444-444444444444',  'provider', '+22990000105');

insert into public.providers (id, business_name, metier, provider_kind,
                              latitude, longitude, statut_validation,
                              disponible)
values ('22222222-2222-2222-2222-222222222222', 'Atelier P R7CDE', 'mecanicien', 'mecanicien',
        6.3703, 2.3912, 'pending', true),
       ('33333333-3333-3333-3333-333333333333', 'Atelier Q R7CDE', 'mecanicien', 'mecanicien',
        6.3600, 2.4200, 'pending', true),
       ('44444444-4444-4444-4444-444444444444', 'Atelier E R7CDE', 'mecanicien', 'mecanicien',
        6.3500, 2.4000, 'pending', true);

-- Type de justificatif de TEST (le référentiel n'est PAS seedé en prod —
-- le test crée les siens ; rollback annule tout).
insert into public.justificatif_type (code, libelle, actif)
values ('cni', 'Carte nationale d''identité (test)', true);

-- Documents de test (statut 'soumis' — jamais 'en_verification' d'office).
insert into public.pro_document (id, provider_id, type_code, fichier_path,
                                 mime, taille, client_request_id)
values ('aaaaaaa1-0000-0000-0000-000000000001', '22222222-2222-2222-2222-222222222222', 'cni',
        '22222222-2222-2222-2222-222222222222/cni-p.jpg',
        'image/jpeg', 120000, 'req-c-1'),
       ('aaaaaaa1-0000-0000-0000-000000000002', '33333333-3333-3333-3333-333333333333', 'cni',
        '33333333-3333-3333-3333-333333333333/cni-q.jpg',
        'image/jpeg', 130000, 'req-c-2');

-- Compétences de test.
insert into public.pro_competence (provider_id, competence_code,
                                   niveau_declare, niveau_valide, source)
values ('22222222-2222-2222-2222-222222222222', 'PNEU_MOTO', 1, 1, 'diplome'),
       ('33333333-3333-3333-3333-333333333333', 'MECANIQUE_MOTO', 2, null, 'attestation');

-- ── C.1 : clés app_config par défaut ────────────────────────────────────────
do $$ begin
  if coalesce((select value_int from public.app_config
                where key = 'pro.documents.precontrole.enabled'), 1) <> 0 then
    raise exception 'ECHEC : pro.documents.precontrole.enabled doit valoir 0 par défaut';
  end if;
  if coalesce((select value_int from public.app_config
                where key = 'pro.documents.antivirus.active'), 1) <> 0 then
    raise exception 'ECHEC : pro.documents.antivirus.active doit valoir 0 par défaut';
  end if;
  if coalesce((select value_json from public.app_config
                where key = 'pro.onboarding.types_requis'), '[x]'::jsonb)
     <> '[]'::jsonb then
    raise exception 'ECHEC : pro.onboarding.types_requis doit valoir [] par défaut';
  end if;
  if coalesce((select value_int from public.app_config
                where key = 'pro.verif.bail_min'), 0) <> 15 then
    raise exception 'ECHEC : le bail de vérification doit valoir 15 minutes';
  end if;
  if coalesce((select value_int from public.app_config
                where key = 'pro.verif.alerte_j3'), 0) <> 3
     or coalesce((select value_int from public.app_config
                  where key = 'pro.verif.alerte_j7'), 0) <> 7 then
    raise exception 'ECHEC : alertes de délai attendues à j3 et j7';
  end if;
  if coalesce((select value_json from public.app_config
                where key = 'pro.verif.types_double_validation'), '[x]'::jsonb)
     <> '[]'::jsonb then
    raise exception 'ECHEC : pro.verif.types_double_validation doit valoir [] par défaut';
  end if;
  if coalesce((select value_int from public.app_config
                where key = 'pro.visibilite.seuil_recharge_fcfa'), -1) <> 0 then
    raise exception 'ECHEC : seuil de recharge attendu = 0 (aucune exigence tant que non décidée)';
  end if;
end $$;

-- ── C.2a : kill switch du pré-contrôle (flag 0 → aucune écriture) ───────────
do $$ begin
  begin
    perform public.pro_precontrole_document(
      'aaaaaaa1-0000-0000-0000-000000000001'::uuid,
      repeat('a', 64));
  exception when others then
    if sqlerrm <> 'Pré-contrôle désactivé' then
      raise exception 'ECHEC : kill switch pré-contrôle attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : pré-contrôle exécuté alors que le flag vaut 0';
end $$;

-- ── C.2b : accès service_role UNIQUEMENT — authenticated refusé ─────────────
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

do $$ begin
  begin
    perform public.pro_precontrole_document(
      'aaaaaaa1-0000-0000-0000-000000000001'::uuid, null);
  exception when others then
    if sqlerrm not like '%pro_precontrole_document%' then
      raise exception 'ECHEC : refus authenticated attendu sur pro_precontrole_document, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : un prestataire a exécuté le pré-contrôle de son propre dossier';
end $$;

set local role postgres;

-- ── C.3 : pré-contrôle nominal (flag activé) ────────────────────────────────
update public.app_config set value_int = 1
 where key = 'pro.documents.precontrole.enabled';

-- Empreinte invalide → refus.
do $$ begin
  begin
    perform public.pro_precontrole_document(
      'aaaaaaa1-0000-0000-0000-000000000001'::uuid, 'pas-une-empreinte');
  exception when others then
    if sqlerrm <> 'Empreinte invalide' then
      raise exception 'ECHEC : empreinte invalide attendue, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : empreinte invalide acceptée';
end $$;

-- Écarts → refus AUTOMATIQUE avec message GÉNÉRIQUE (détail conservé pour
-- l'admin dans precontrole_ecarts, jamais affiché au prestataire).
do $$ begin
  if public.pro_precontrole_document(
       'aaaaaaa1-0000-0000-0000-000000000002'::uuid, null,
       '[{"controle":"magic_bytes","detail":"PDF déclaré, octets ZIP"}]'::jsonb)
     <> 'refuse' then
    raise exception 'ECHEC : le pré-contrôle avec écarts doit renvoyer refuse';
  end if;
  if (select statut from public.pro_document
       where id = 'aaaaaaa1-0000-0000-0000-000000000002'::uuid)
     <> 'refuse' then
    raise exception 'ECHEC : le document avec écarts doit passer à refuse';
  end if;
  if (select motif_refus from public.pro_document
       where id = 'aaaaaaa1-0000-0000-0000-000000000002'::uuid)
     <> 'Document non conforme : renvoyez un fichier lisible (photo nette ou PDF).' then
    raise exception 'ECHEC : le motif de refus du pré-contrôle doit rester GÉNÉRIQUE';
  end if;
  if not exists (select 1 from public.admin_audit_log
                  where action = 'precontrole_refus'
                    and cible = 'aaaaaaa1-0000-0000-0000-000000000002') then
    raise exception 'ECHEC : audit precontrole_refus manquant';
  end if;
end $$;

-- Q repasse à 'soumis' pour la suite.
update public.pro_document set statut = 'soumis', motif_refus = null
 where id = 'aaaaaaa1-0000-0000-0000-000000000002'::uuid;

-- Passe → 'en_verification' + empreinte + audit.
do $$ begin
  if public.pro_precontrole_document(
       'aaaaaaa1-0000-0000-0000-000000000001'::uuid,
       repeat('a', 64))
     <> 'en_verification' then
    raise exception 'ECHEC : le pré-contrôle sans écart doit renvoyer en_verification';
  end if;
end $$;
do $$ begin
  if (select statut from public.pro_document
       where id = 'aaaaaaa1-0000-0000-0000-000000000001'::uuid)
     <> 'en_verification' then
    raise exception 'ECHEC : statut en_verification attendu après pré-contrôle';
  end if;
  if (select empreinte from public.pro_document
       where id = 'aaaaaaa1-0000-0000-0000-000000000001'::uuid)
     <> repeat('a', 64) then
    raise exception 'ECHEC : empreinte SHA-256 (64 hex) non enregistrée';
  end if;
  if not exists (select 1 from public.admin_audit_log
                  where action = 'precontrole_passe'
                    and cible = 'aaaaaaa1-0000-0000-0000-000000000001') then
    raise exception 'ECHEC : audit precontrole_passe manquant';
  end if;
end $$;

-- Doublon : Q soumet le MÊME fichier (même empreinte) → signalé à l'admin
-- SANS blocage (Q passe quand même en 'en_verification', P est intact).
do $$ begin
  if public.pro_precontrole_document(
       'aaaaaaa1-0000-0000-0000-000000000002'::uuid, repeat('a', 64))
     <> 'en_verification' then
    raise exception 'ECHEC : le doublon ne doit PAS bloquer le pré-contrôle';
  end if;
  if (select doublon_signale from public.pro_document
       where id = 'aaaaaaa1-0000-0000-0000-000000000002'::uuid) is not true then
    raise exception 'ECHEC : doublon_signale attendu sur le document de Q';
  end if;
  if (select doublon_signale from public.pro_document
       where id = 'aaaaaaa1-0000-0000-0000-000000000001'::uuid) is true then
    raise exception 'ECHEC : le document original ne doit pas être marqué doublon';
  end if;
  if not exists (select 1 from public.admin_audit_log
                  where action = 'precontrole_doublon'
                    and cible = 'aaaaaaa1-0000-0000-0000-000000000002') then
    raise exception 'ECHEC : audit precontrole_doublon manquant';
  end if;
end $$;

-- ── C.4 : porte antivirus (interface prévue, AUCUN fournisseur branché) ─────
update public.app_config set value_int = 1
 where key = 'pro.documents.antivirus.active';
update public.pro_document set scan_statut = 'scan_en_attente'
 where id = 'aaaaaaa1-0000-0000-0000-000000000001'::uuid;

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';

do $$ begin
  begin
    perform public.admin_valider_document(
      'aaaaaaa1-0000-0000-0000-000000000001'::uuid, 'valide');
  exception when others then
    if sqlerrm <> 'Scan antivirus requis avant validation (statut actuel : scan_en_attente)' then
      raise exception 'ECHEC : porte antivirus attendue, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : validation acceptée sans scan_ok alors que l''antivirus est actif';
end $$;

set local role postgres;
update public.pro_document set scan_statut = 'scan_ok'
 where id = 'aaaaaaa1-0000-0000-0000-000000000001'::uuid;

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';

do $$ begin
  perform public.admin_valider_document(
    'aaaaaaa1-0000-0000-0000-000000000001'::uuid, 'valide');
end $$;
do $$ begin
  if (select statut from public.pro_document
       where id = 'aaaaaaa1-0000-0000-0000-000000000001'::uuid) <> 'valide' then
    raise exception 'ECHEC : validation attendue une fois le scan OK';
  end if;
end $$;

set local role postgres;
update public.app_config set value_int = 0
 where key = 'pro.documents.antivirus.active';

-- ── C.5 : soumission du dossier — expiré / incomplet → renvoi automatique ──
update public.app_config set value_int = 1
 where key = 'pro.onboarding_v2.enabled';
update public.app_config set value_json = '["cni"]'::jsonb
 where key = 'pro.onboarding.types_requis';
-- Q : contact confirmé (transition autorisée) pour tester la soumission.
update public.pro_compte_etat set etat = 'contact_confirme'
 where provider_id = '33333333-3333-3333-3333-333333333333';

-- Dossier incomplet : Q n'a qu'un document 'refuse' (le compte n'est pas
-- valable) — et 'autre_type' est absent → renvoi avec la liste des manquants.
update public.pro_document set statut = 'refuse'
 where id = 'aaaaaaa1-0000-0000-0000-000000000002'::uuid;
update public.app_config set value_json = '["cni","autre_type"]'::jsonb
 where key = 'pro.onboarding.types_requis';

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
set local "request.jwt.claim.sub" = '33333333-3333-3333-3333-333333333333';

do $$ begin
  begin
    perform public.pro_soumettre_dossier('req-c5-1');
  exception when others then
    if sqlerrm not like 'Dossier incomplet : il manque le(s) justificatif(s)%'
       or sqlerrm not like '%autre_type%' then
      raise exception 'ECHEC : dossier incomplet attendu avec la liste, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : soumission acceptée avec un dossier incomplet';
end $$;

-- Document expiré (date déclarée) → renvoi automatique, sans vérificateur.
set local role postgres;
update public.app_config set value_json = '["cni"]'::jsonb
 where key = 'pro.onboarding.types_requis';
update public.pro_document
   set statut = 'soumis', expire_le = now() - interval '1 day'
 where id = 'aaaaaaa1-0000-0000-0000-000000000002'::uuid;

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
set local "request.jwt.claim.sub" = '33333333-3333-3333-3333-333333333333';

do $$ begin
  begin
    perform public.pro_soumettre_dossier('req-c5-2');
  exception when others then
    if sqlerrm <> 'Un de vos documents est expiré : envoyez-le à jour avant de soumettre votre dossier' then
      raise exception 'ECHEC : document expiré attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : soumission acceptée avec un document expiré';
end $$;
-- NB : le passage au statut 'expire' (posé AVANT l'exception dans la même
-- transaction) est annulé par la sous-transaction du bloc ci-dessus — il ne
-- peut pas être observé après rattrapage ; le message d'exception en atteste.

-- Nominal : document à jour → dossier_soumis.
set local role postgres;
update public.pro_document set expire_le = null
 where id = 'aaaaaaa1-0000-0000-0000-000000000002'::uuid;

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
set local "request.jwt.claim.sub" = '33333333-3333-3333-3333-333333333333';

do $$ begin
  if public.pro_soumettre_dossier('req-c5-3') <> 'dossier_soumis' then
    raise exception 'ECHEC : soumission nominale attendue';
  end if;
end $$;

set local role postgres;
update public.app_config set value_json = '[]'::jsonb
 where key = 'pro.onboarding.types_requis';
-- Le flag R7 repasse à 0 pour les tests E.2/E.3 (comportement historique).
update public.app_config set value_int = 0
 where key = 'pro.onboarding_v2.enabled';

-- ── D.1 : prise exclusive — non-vérificateur refusé, nominal ────────────────
update public.pro_document set statut = 'soumis'
 where id = 'aaaaaaa1-0000-0000-0000-000000000001'::uuid;

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

do $$ begin
  begin
    perform public.admin_prendre_verif(
      'aaaaaaa1-0000-0000-0000-000000000001'::uuid);
  exception when others then
    if sqlerrm <> 'Réservé aux vérificateurs partenaires' then
      raise exception 'ECHEC : refus non-vérificateur attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : un prestataire a pris un dossier en vérification';
end $$;

-- Nominal : A prend le dossier de P.
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';

do $$
declare v_exp timestamptz;
begin
  v_exp := public.admin_prendre_verif(
    'aaaaaaa1-0000-0000-0000-000000000001'::uuid);
  if v_exp is null or v_exp <= now() then
    raise exception 'ECHEC : la prise doit renvoyer une expiration future';
  end if;
end $$;

-- ── D.2 : deux administrateurs ne traitent pas le même document ─────────────
set local "request.jwt.claims" = '{"sub": "12121212-1212-1212-1212-121212121212"}';
set local "request.jwt.claim.sub" = '12121212-1212-1212-1212-121212121212';

do $$ begin
  begin
    perform public.admin_prendre_verif(
      'aaaaaaa1-0000-0000-0000-000000000001'::uuid);
  exception when others then
    if sqlerrm not like 'Document déjà pris par un autre vérificateur jusqu''à %' then
      raise exception 'ECHEC : refus de prise concurrente attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : deux administrateurs détiennent le même document';
end $$;

-- ── D.3 : renouvellement de SA prise + reprise après expiration ─────────────
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';

do $$
declare v_exp timestamptz;
begin
  v_exp := public.admin_prolonger_verif(
    'aaaaaaa1-0000-0000-0000-000000000001'::uuid);
  if v_exp is null or v_exp <= now() then
    raise exception 'ECHEC : le prolongement doit renvoyer une expiration future';
  end if;
end $$;

-- Le bail expire : A2 peut le reprendre (audit « reprise_apres_expiration »).
set local role postgres;
update public.pro_verif_prise set expire_le = now() - interval '1 minute'
 where document_id = 'aaaaaaa1-0000-0000-0000-000000000001'::uuid
   and libere_le is null;

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "12121212-1212-1212-1212-121212121212"}';
set local "request.jwt.claim.sub" = '12121212-1212-1212-1212-121212121212';

do $$ begin
  perform public.admin_prendre_verif(
    'aaaaaaa1-0000-0000-0000-000000000001'::uuid);
end $$;
do $$ begin
  if not exists (select 1 from public.admin_audit_log
                  where action = 'admin_prendre_verif'
                    and cible = 'aaaaaaa1-0000-0000-0000-000000000001'
                    and details ->> 'reprise_apres_expiration' = 'true') then
    raise exception 'ECHEC : la reprise après expiration doit être auditée';
  end if;
end $$;

-- ── D.4 : libération — SA prise uniquement ───────────────────────────────────
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';

do $$ begin
  begin
    perform public.admin_liberer_verif(
      'aaaaaaa1-0000-0000-0000-000000000001'::uuid);
  exception when others then
    if sqlerrm not like '%prise%' then
      raise exception 'ECHEC : libération d''une prise d''autrui refusée attendue, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : A a libéré la prise de A2';
end $$;

set local "request.jwt.claims" = '{"sub": "12121212-1212-1212-1212-121212121212"}';
set local "request.jwt.claim.sub" = '12121212-1212-1212-1212-121212121212';

do $$ begin
  perform public.admin_liberer_verif(
    'aaaaaaa1-0000-0000-0000-000000000001'::uuid);
end $$;
do $$ begin
  if exists (select 1 from public.pro_verif_prise
              where document_id = 'aaaaaaa1-0000-0000-0000-000000000001'::uuid
                and libere_le is null) then
    raise exception 'ECHEC : la prise doit être libérée';
  end if;
end $$;

-- ── D.5 : file admin_file_documents — alertes, doublon, prise, priorisation ─
set local role postgres;
-- P : niveau 3 déclaré (priorisation), document ancien (j7), doublon, scan.
update public.pro_competence set niveau_declare = 3
 where provider_id = '22222222-2222-2222-2222-222222222222';
update public.pro_document
   set created_at = now() - interval '8 days',
       doublon_signale = true,
       scan_statut = 'scan_en_attente'
 where id = 'aaaaaaa1-0000-0000-0000-000000000001'::uuid;
-- Q : niveau 2, document récent (j3), soumis plus tôt que P à l'origine —
-- le niveau 3 de P doit quand même passer EN PREMIER.
update public.pro_document
   set statut = 'soumis', created_at = now() - interval '4 days'
 where id = 'aaaaaaa1-0000-0000-0000-000000000002'::uuid;

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';

do $$
declare
  r record;
begin
  select * into r from public.admin_file_documents('a_verifier', null, null, null)
   limit 1;
  if r.id <> 'aaaaaaa1-0000-0000-0000-000000000001' then
    raise exception 'ECHEC : le dossier de niveau 3 doit passer en premier';
  end if;
  if r.alerte <> 'j7' then
    raise exception 'ECHEC : alerte j7 attendue pour un dossier de 8 jours, obtenu %', r.alerte;
  end if;
  if r.doublon is not true then
    raise exception 'ECHEC : le doublon doit être exposé dans la file';
  end if;
  if r.scan_statut <> 'scan_en_attente' then
    raise exception 'ECHEC : scan_statut attendu dans la file';
  end if;
  if r.niveau_max <> 3 then
    raise exception 'ECHEC : niveau_max = 3 attendu pour P';
  end if;
  -- Alerte j3 pour Q.
  select * into r from public.admin_file_documents('a_verifier', null, null, null)
   where id = 'aaaaaaa1-0000-0000-0000-000000000002';
  if r.alerte <> 'j3' then
    raise exception 'ECHEC : alerte j3 attendue pour un dossier de 4 jours, obtenu %', r.alerte;
  end if;
  if r.complet is not true then
    raise exception 'ECHEC : dossier complet attendu (types_requis = [])';
  end if;
end $$;

-- Colonnes de prise : A prend le dossier de P → visible dans la file.
do $$ begin
  perform public.admin_prendre_verif(
    'aaaaaaa1-0000-0000-0000-000000000001'::uuid);
end $$;
do $$
declare r record;
begin
  select * into r from public.admin_file_documents('a_verifier', null, null, null)
   where id = 'aaaaaaa1-0000-0000-0000-000000000001';
  if r.prise_par <> '11111111-1111-1111-1111-111111111111'
     or r.prise_par_nom is null
     or r.prise_expire_le is null then
    raise exception 'ECHEC : colonnes de prise attendues dans la file';
  end if;
end $$;

-- ── D.6 : double validation document (types_double_validation) ───────────────
set local role postgres;
update public.app_config set value_json = '["cni"]'::jsonb
 where key = 'pro.verif.types_double_validation';
update public.pro_document set statut = 'en_verification'
 where id = 'aaaaaaa1-0000-0000-0000-000000000001'::uuid;

-- Première validation (A) → DOUBLE_VALIDATION_ATTENTE, statut INCHANGÉ.
do $$ begin
  begin
    perform public.admin_valider_document(
      'aaaaaaa1-0000-0000-0000-000000000001'::uuid, 'valide');
  exception when others then
    if sqlerrm <> 'DOUBLE_VALIDATION_ATTENTE : première validation enregistrée — un autre administrateur doit confirmer' then
      raise exception 'ECHEC : attente de double validation attendue, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : validation de niveau double exigé acceptée du premier coup';
end $$;
do $$ begin
  if (select statut from public.pro_document
       where id = 'aaaaaaa1-0000-0000-0000-000000000001'::uuid)
     <> 'en_verification' then
    raise exception 'ECHEC : le statut ne doit pas changer pendant l''attente';
  end if;
  -- NB : la ligne d'attente et l'audit (posés AVANT l'exception dans la RPC)
  -- sont annulés par la sous-transaction du rattrapage — non observables ici.
end $$;

-- NB : l'insertion de la ligne d'attente (faite AVANT l'exception dans la
-- RPC) est annulée par la sous-transaction du bloc ci-dessus — on la recrée
-- comme fixture pour tester la CONFIRMATION.
set local role postgres;
insert into public.pro_double_validation
  (cible_type, cible_id, admin_id, cible_details)
values ('document', 'aaaaaaa1-0000-0000-0000-000000000001'::uuid,
        '11111111-1111-1111-1111-111111111111'::uuid,
        jsonb_build_object('provider_id',
          '22222222-2222-2222-2222-222222222222'::uuid));

-- Le MÊME admin retente → toujours en attente (il ne peut pas confirmer).
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';

do $$ begin
  begin
    perform public.admin_valider_document(
      'aaaaaaa1-0000-0000-0000-000000000001'::uuid, 'valide');
  exception when others then
    if sqlerrm not like 'DOUBLE_VALIDATION_ATTENTE%' then
      raise exception 'ECHEC : le même admin ne doit pas pouvoir confirmer, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : le même admin a confirmé sa propre validation';
end $$;

-- Un AUTRE admin (A2) confirme → la validation ABOUTIT, lignes supprimées.
set local "request.jwt.claims" = '{"sub": "12121212-1212-1212-1212-121212121212"}';
set local "request.jwt.claim.sub" = '12121212-1212-1212-1212-121212121212';

do $$ begin
  perform public.admin_valider_document(
    'aaaaaaa1-0000-0000-0000-000000000001'::uuid, 'valide');
end $$;
do $$ begin
  if (select statut from public.pro_document
       where id = 'aaaaaaa1-0000-0000-0000-000000000001'::uuid) <> 'valide' then
    raise exception 'ECHEC : validation attendue après double confirmation';
  end if;
  if (select verifie_par from public.pro_document
       where id = 'aaaaaaa1-0000-0000-0000-000000000001'::uuid)
     <> '12121212-1212-1212-1212-121212121212'::uuid then
    raise exception 'ECHEC : verifie_par doit être le SECOND administrateur';
  end if;
  if exists (select 1 from public.pro_double_validation
              where cible_type = 'document'
                and cible_id = 'aaaaaaa1-0000-0000-0000-000000000001'::uuid) then
    raise exception 'ECHEC : les lignes de double validation doivent être supprimées';
  end if;
end $$;

-- ── D.7 : double validation compétence (niveau 3 / habilitations) ────────────
-- NB : le niveau 3 est testé AVANT le niveau 2 — toute validation écrit un
-- audit détaillé avec provider_id, qui créerait un conflit d'intérêt pour
-- les validations suivantes du même admin sur ce compte (comportement
-- voulu). Le niveau 2 est donc validé par A APRÈS la confirmation niveau 3.
-- Niveau 1-2 : validation SIMPLE (pas de double) — A n'a aucune trace
-- persistée sur ce compte à ce stade (l'attente a été annulée).

-- Niveau 3 : première → attente (l'insertion d'attente est annulée par la
-- sous-transaction du rattrapage — fixture ci-dessous) ; autre admin → aboutit.
do $$ begin
  begin
    perform public.admin_valider_competence(
      '33333333-3333-3333-3333-333333333333'::uuid,  'MECANIQUE_MOTO', 3::smallint);
  exception when others then
    if sqlerrm not like 'DOUBLE_VALIDATION_ATTENTE%' then
      raise exception 'ECHEC : double validation niveau 3 attendue, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : niveau 3 validé sans double validation';
end $$;

set local role postgres;
insert into public.pro_double_validation
  (cible_type, cible_id, admin_id, cible_details)
values ('competence', '33333333-3333-3333-3333-333333333333'::uuid,
        '11111111-1111-1111-1111-111111111111'::uuid,
        jsonb_build_object('competence_code', 'MECANIQUE_MOTO',
                           'niveau_valide', 3));

set local "request.jwt.claims" = '{"sub": "12121212-1212-1212-1212-121212121212"}';
set local "request.jwt.claim.sub" = '12121212-1212-1212-1212-121212121212';

do $$ begin
  perform public.admin_valider_competence(
    '33333333-3333-3333-3333-333333333333'::uuid,  'MECANIQUE_MOTO', 3::smallint);
end $$;
do $$ begin
  if (select niveau_valide from public.pro_competence
       where provider_id = '33333333-3333-3333-3333-333333333333'::uuid
         and competence_code = 'MECANIQUE_MOTO') <> 3 then
    raise exception 'ECHEC : niveau 3 attendu après double validation';
  end if;
  if exists (select 1 from public.pro_double_validation
              where cible_type = 'competence'
                and cible_id = '33333333-3333-3333-3333-333333333333'::uuid) then
    raise exception 'ECHEC : lignes de double validation compétence à supprimer';
  end if;
end $$;

-- Niveau 1-2 : validation SIMPLE (pas de double).
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';

do $$ begin
  perform public.admin_valider_competence(
    '33333333-3333-3333-3333-333333333333'::uuid,  'MECANIQUE_MOTO', 2::smallint);
end $$;
do $$ begin
  if (select niveau_valide from public.pro_competence
       where provider_id = '33333333-3333-3333-3333-333333333333'::uuid
         and competence_code = 'MECANIQUE_MOTO') <> 2 then
    raise exception 'ECHEC : niveau 2 doit se valider sans double validation';
  end if;
end $$;

-- ── D.8 : conflit d'intérêt — un admin ne valide pas un compte qu'il a ──────
-- créé ou modifié (traces admin_audit_log, details->>'provider_id').
set local role postgres;
insert into public.admin_audit_log (admin_id, action, cible, details)
values ('11111111-1111-1111-1111-111111111111'::uuid, 'admin_test_trace',
        'trace-conflit', jsonb_build_object('provider_id',
          '33333333-3333-3333-3333-333333333333'::uuid));

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';

do $$ begin
  begin
    perform public.admin_valider_competence(
      '33333333-3333-3333-3333-333333333333'::uuid,  'MECANIQUE_MOTO', 1::smallint);
  exception when others then
    if sqlerrm <> 'Conflit d''intérêt : ce dossier vous concerne directement — un autre administrateur doit le valider' then
      raise exception 'ECHEC : conflit d''intérêt compétence attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : A a validé un compte qu''il a lui-même modifié';
end $$;

do $$ begin
  begin
    perform public.admin_valider_document(
      'aaaaaaa1-0000-0000-0000-000000000002'::uuid, 'valide');
  exception when others then
    if sqlerrm not like 'Conflit d''intérêt%' then
      raise exception 'ECHEC : conflit d''intérêt document attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : A a validé le document d''un compte qu''il a modifié';
end $$;

-- ── E.1 : pro_est_visible — compte suspendu → invisible ─────────────────────
set local role postgres;
update public.profiles set is_suspended = true
 where id = '22222222-2222-2222-2222-222222222222';
do $$ begin
  if public.pro_est_visible('22222222-2222-2222-2222-222222222222'::uuid, 1) then
    raise exception 'ECHEC : un compte suspendu doit être invisible';
  end if;
end $$;
update public.profiles set is_suspended = false
 where id = '22222222-2222-2222-2222-222222222222';

-- ── E.2 : flag R7 fermé (défaut) → comportement historique ──────────────────
do $$ begin
  if public.pro_onboarding_flag() then
    raise exception 'ECHEC : le flag pro.onboarding_v2.enabled devrait valoir 0 ici';
  end if;
  -- P : compétence PNEU_MOTO VALIDÉE niveau 1 → visible au niveau 1, sans
  -- exigence de contact ni de wallet (comportement historique préservé).
  if not public.pro_est_visible('22222222-2222-2222-2222-222222222222'::uuid, 1) then
    raise exception 'ECHEC : P (compétence validée niveau 1) devrait être visible';
  end if;
  -- Q : compétence MECANIQUE_MOTO DÉCLARÉE (niveau 2) — au niveau 1
  -- (<= visibilite_declare_niveau_max), un « déclaré » est visible, avec
  -- l'avertissement client « compétence déclarée, non vérifiée » (R4).
  if not public.pro_est_visible('33333333-3333-3333-3333-333333333333'::uuid, 1) then
    raise exception 'ECHEC : un « déclaré » doit être visible au niveau 1 (plafond = 1)';
  end if;
  -- E : AUCUNE compétence déclarée → non compatible → invisible.
  if public.pro_est_visible('44444444-4444-4444-4444-444444444444'::uuid, 1) then
    raise exception 'ECHEC : E (sans compétence compatible) devrait être invisible';
  end if;
end $$;

-- ── E.3 : seuil de recharge (lecture seule du wallet existant) ───────────────
update public.app_config set value_int = 5000
 where key = 'pro.visibilite.seuil_recharge_fcfa';
do $$ begin
  if public.pro_est_visible('22222222-2222-2222-2222-222222222222'::uuid, 1) then
    raise exception 'ECHEC : sans wallet, P doit être invisible (seuil 5000)';
  end if;
end $$;
insert into public.wallets (provider_id, balance_fcfa)
values ('22222222-2222-2222-2222-222222222222'::uuid, 3000);
do $$ begin
  if public.pro_est_visible('22222222-2222-2222-2222-222222222222'::uuid, 1) then
    raise exception 'ECHEC : solde 3000 < seuil 5000, P doit être invisible';
  end if;
end $$;
update public.wallets set balance_fcfa = 6000
 where provider_id = '22222222-2222-2222-2222-222222222222';
do $$ begin
  if not public.pro_est_visible('22222222-2222-2222-2222-222222222222'::uuid, 1) then
    raise exception 'ECHEC : solde 6000 >= seuil 5000, P doit être visible';
  end if;
end $$;
update public.app_config set value_int = 0
 where key = 'pro.visibilite.seuil_recharge_fcfa';

-- ── E.4 : niveau 2 — « déclaré » NON visible, « vérifié » oui ────────────────
-- Une panne de niveau 2 du référentiel (fixture, rollback).
update public.sos_pannes set niveau_securite_requis = 2
 where code = 'DEMARRAGE_BATTERIE';

do $$ begin
  -- Q : compétence MECANIQUE_MOTO ramenée à « déclarée seulement » (la
  -- validation de niveau 3 du test D.7 est annulée pour ce scénario).
  update public.pro_competence set niveau_valide = null
   where provider_id = '33333333-3333-3333-3333-333333333333'::uuid
     and competence_code = 'MECANIQUE_MOTO';
end $$;

do $$ begin
  -- Q : compétence déclarée niveau 2 → compat 'declare' → invisible au
  -- niveau 2 (> visibilite_declare_niveau_max = 1).
  if public.pro_est_visible('33333333-3333-3333-3333-333333333333'::uuid, 2) then
    raise exception 'ECHEC : une compétence déclarée ne doit pas suffire au niveau 2';
  end if;
end $$;

-- Compétence VALIDÉE niveau 2 + flag R7 fermé → cohabitation : l'approbation
-- historique (providers.statut_validation = 'approved') vaut vérification.
update public.pro_competence set niveau_valide = 2
 where provider_id = '33333333-3333-3333-3333-333333333333'
   and competence_code = 'MECANIQUE_MOTO';
update public.providers set statut_validation = 'approved'
 where id = '33333333-3333-3333-3333-333333333333';
do $$ begin
  if not public.pro_est_visible('33333333-3333-3333-3333-333333333333'::uuid, 2) then
    raise exception 'ECHEC : compétence validée + approved (flag fermé) → visible niveau 2';
  end if;
end $$;

-- Flag R7 OUVERT : l'état 'verifie' de la machine devient obligatoire.
update public.app_config set value_int = 1
 where key = 'pro.onboarding_v2.enabled';
do $$ begin
  if public.pro_est_visible('33333333-3333-3333-3333-333333333333'::uuid, 2) then
    raise exception 'ECHEC : au niveau 2 avec le flag ouvert, l''état doit être verifie';
  end if;
end $$;
-- Q : dossier_soumis → en_verification → verifie (machine à états).
update public.pro_compte_etat set etat = 'en_verification'
 where provider_id = '33333333-3333-3333-3333-333333333333';
update public.pro_compte_etat set etat = 'verifie'
 where provider_id = '33333333-3333-3333-3333-333333333333';
do $$ begin
  if not public.pro_est_visible('33333333-3333-3333-3333-333333333333'::uuid, 2) then
    raise exception 'ECHEC : état verifie + compétence validée → visible niveau 2';
  end if;
end $$;

-- ── E.5 : pro_visibilite_etat — message FR de la première étape manquante ───
-- E : inscrit (aucun contact confirmé) → message contact.
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "44444444-4444-4444-4444-444444444444"}';
set local "request.jwt.claim.sub" = '44444444-4444-4444-4444-444444444444';

do $$
declare v jsonb;
begin
  v := public.pro_visibilite_etat(1);
  if (v ->> 'visible') = 'true' then
    raise exception 'ECHEC : E (inscrit) ne doit pas être visible';
  end if;
  if v ->> 'message' <> 'Confirmez d''abord votre contact (email ou téléphone).' then
    raise exception 'ECHEC : premier message attendu = confirmation du contact, obtenu %',
      v ->> 'message';
  end if;
  if (v ->> 'contact_ok') = 'true' then
    raise exception 'ECHEC : contact_ok doit être false pour E';
  end if;
end $$;

-- E : contact confirmé, aucune compétence compatible → message compétences.
set local role postgres;
update public.pro_compte_etat set etat = 'contact_confirme'
 where provider_id = '44444444-4444-4444-4444-444444444444';

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "44444444-4444-4444-4444-444444444444"}';
set local "request.jwt.claim.sub" = '44444444-4444-4444-4444-444444444444';

do $$
declare v jsonb;
begin
  v := public.pro_visibilite_etat(1);
  if v ->> 'message' <> 'Déclarez les compétences requises pour ce niveau de panne.' then
    raise exception 'ECHEC : message compétences attendu, obtenu %', v ->> 'message';
  end if;
end $$;

-- E : compétence compatible déclarée niveau 1 (panne niveau 1 ≤ max) →
-- visible, message positif (le « vérifié » n'est jamais simulé).
set local role postgres;
insert into public.pro_competence (provider_id, competence_code,
                                   niveau_declare, source)
values ('44444444-4444-4444-4444-444444444444'::uuid, 'PNEU_MOTO', 1, 'test');

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "44444444-4444-4444-4444-444444444444"}';
set local "request.jwt.claim.sub" = '44444444-4444-4444-4444-444444444444';

do $$
declare v jsonb;
begin
  v := public.pro_visibilite_etat(1);
  if (v ->> 'visible') <> 'true' then
    raise exception 'ECHEC : E (déclaré niveau 1, panne niveau 1) devrait être visible';
  end if;
  if v ->> 'message' <> 'Vous êtes visible pour ce niveau de panne.' then
    raise exception 'ECHEC : message de visibilité attendu, obtenu %', v ->> 'message';
  end if;
  if (v ->> 'verifie_ok') = 'true' then
    raise exception 'ECHEC : verifie_ok doit rester false (déclaré ≠ vérifié)';
  end if;
end $$;

-- Aucun motif interne ne fuit dans le message.
do $$
declare v jsonb;
begin
  v := public.pro_visibilite_etat(1);
  if v ->> 'message' ilike '%precontrole%'
     or v ->> 'message' ilike '%doublon%'
     or v ->> 'message' ilike '%audit%'
     or v ->> 'message' ilike '%scan%' then
    raise exception 'ECHEC : motif interne exposé au prestataire : %', v ->> 'message';
  end if;
end $$;

-- ── E.6 : sos_match_providers_v2 — shadow calcule « visible », actif exclut ─
set local role postgres;
-- Une panne SANS pièce obligatoire (le lateral catalogue filtrerait),
-- compatible avec au moins un véhicule, avec au moins une compétence.
create temp table fx as
select p.code as panne_code,
       pv.vehicule_code,
       coalesce(p.niveau_securite_requis, 1) as niveau,
       (select coalesce(array_agg(distinct c.skill_code), '{}'::text[])
        from sos_panne_competences c where c.panne_code = p.code) as skills,
       (select coalesce(array_agg(distinct ps.service_code), '{}'::text[])
        from sos_panne_services ps where ps.panne_code = p.code) as services
from sos_pannes p
join sos_panne_vehicules pv on pv.panne_code = p.code
where p.piece_obligatoire = false
  and coalesce(p.niveau_securite_requis, 1) = 1
  and exists (select 1 from sos_panne_competences c where c.panne_code = p.code)
order by p.code
limit 1;

do $$ begin
  if not exists (select 1 from fx) then
    raise exception 'ECHEC setup : aucune panne sans pièce obligatoire avec compétence';
  end if;
end $$;

-- P et Q se calent sur la panne choisie (mêmes compétences requises).
update public.providers pr set
  vehicle_categories = (select array[fx.vehicule_code] from fx),
  sos_services = coalesce((select fx.services from fx), '{}'::text[])
where pr.id in ('22222222-2222-2222-2222-222222222222'::uuid,
                '33333333-3333-3333-3333-333333333333'::uuid);
delete from public.pro_competence
 where provider_id = '22222222-2222-2222-2222-222222222222'::uuid;
insert into public.pro_competence (provider_id, competence_code,
                                   niveau_declare, niveau_valide, source)
select '22222222-2222-2222-2222-222222222222'::uuid, fx.skills[1], fx.niveau,
       fx.niveau, 'diplome' from fx;
delete from public.pro_competence
 where provider_id = '33333333-3333-3333-3333-333333333333'::uuid
   and competence_code not in (select unnest(skills) from fx);
insert into public.pro_competence (provider_id, competence_code,
                                   niveau_declare, niveau_valide, source)
select '33333333-3333-3333-3333-333333333333'::uuid, fx.skills[1], fx.niveau,
       fx.niveau, 'attestation' from fx
on conflict (provider_id, competence_code)
do update set niveau_declare = excluded.niveau_declare,
              niveau_valide = excluded.niveau_valide;

-- P : wallet financé au-dessus du seuil ; Q : wallet ABSENT →
-- pro_est_visible(Q) = FALSE à cause de la recharge ALORS QUE sa compétence
-- est compatible (vérifiée). C'est exactement ce que shadow doit révéler
-- (champ 'visible' = false) SANS exclure personne.
update public.app_config set value_int = 5000
 where key = 'pro.visibilite.seuil_recharge_fcfa';
insert into public.wallets (provider_id, balance_fcfa)
values ('22222222-2222-2222-2222-222222222222'::uuid, 6000)
on conflict (provider_id) do update set balance_fcfa = 6000;

-- Le flag des badges doit être ouvert pour que la v2 renvoie des lignes.
update public.app_config set value_int = 1
 where key = 'pro.competence_badges.enabled';

set local role authenticated;

-- SHADOW (défaut) : P et Q présents TOUS LES DEUX, champ 'visible' calculé
-- (P true, Q false — recharge manquante), classement inchangé.
do $fx$
declare
  v_veh text; v_panne text;
  r jsonb;
  v_q_trouve boolean := false;
  v_p_trouve boolean := false;
  e jsonb;
begin
  select vehicule_code, panne_code into v_veh, v_panne from fx;
  r := public.sos_match_providers_v2(v_veh, v_panne, 6.3703, 2.3912, 15, 10,
                                     false, 'BJ');
  if r = '[]'::jsonb then
    raise exception 'ECHEC : shadow doit renvoyer les prestataires compatibles';
  end if;
  for e in select * from jsonb_array_elements(r) loop
    if e ->> 'id' = '22222222-2222-2222-2222-222222222222' then
      v_p_trouve := true;
      if (e ->> 'visible') is null then
        raise exception 'ECHEC : le champ visible doit être exposé en shadow';
      end if;
      if (e ->> 'visible') <> 'true' then
        raise exception 'ECHEC : P (recharge OK) doit être visible=true, obtenu %',
          e ->> 'visible';
      end if;
    end if;
    if e ->> 'id' = '33333333-3333-3333-3333-333333333333' then
      v_q_trouve := true;
      if (e ->> 'visible') <> 'false' then
        raise exception 'ECHEC : Q (sans recharge) doit être visible=false, obtenu %',
          e ->> 'visible';
      end if;
    end if;
  end loop;
  if not v_p_trouve or not v_q_trouve then
    raise exception 'ECHEC : shadow ne doit EXCLURE personne (P trouvé : %, Q trouvé : %)',
      v_p_trouve, v_q_trouve;
  end if;
end
$fx$;

-- ACTIF (bascule par pays — décision humaine, simulée ici) : Q est EXCLU
-- (non visible), P reste.
set local role postgres;
update public.app_config set value_json = '"actif"'::jsonb
 where key = 'sos_match_v2_mode_bj';

set local role authenticated;
do $fx$
declare
  v_veh text; v_panne text;
  r jsonb;
  e jsonb;
begin
  select vehicule_code, panne_code into v_veh, v_panne from fx;
  r := public.sos_match_providers_v2(v_veh, v_panne, 6.3703, 2.3912, 15, 10,
                                     false, 'BJ');
  for e in select * from jsonb_array_elements(r) loop
    if e ->> 'id' = '33333333-3333-3333-3333-333333333333' then
      raise exception 'ECHEC : en mode actif, un prestataire non visible doit être exclu';
    end if;
  end loop;
  if not exists (
    select 1 from jsonb_array_elements(r) e
     where e ->> 'id' = '22222222-2222-2222-2222-222222222222') then
    raise exception 'ECHEC : en mode actif, P (visible) doit rester';
  end if;
end
$fx$;

set local role postgres;
-- La v1 reste fonctionnelle (non-régression).
do $fx$
declare
  v_veh text; v_panne text;
begin
  select vehicule_code, panne_code into v_veh, v_panne from fx;
  perform public.sos_match_providers(v_veh, v_panne, 6.3703, 2.3912);
end
$fx$;

-- Retour à l'état par défaut des clés touchées (hygiène, avant rollback).
update public.app_config set value_json = '"shadow"'::jsonb
 where key = 'sos_match_v2_mode_bj';
update public.app_config set value_int = 0
 where key = 'pro.visibilite.seuil_recharge_fcfa';

rollback;

-- ============================================================================
-- FIN — transaction annulée : AUCUNE donnée persistée.
-- ============================================================================
