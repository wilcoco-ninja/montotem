-- ============================================================================
-- MonTotem — TESTS : R7 F+G+H — sécurité du poste admin, données
-- personnelles, parcours prestataire (migrations 20261108000023 + 24 + 25).
--
-- Exécution (après migrations 20261108000005..25) :
--   supabase db query --remote --file supabase/tests/r7_fghij_test.sql
--
-- Couverture :
--   F.1  clés app_config par défaut (mfa.exige 0 — bascule en deux temps,
--        ré-auth 600 s, inactivité 15 min, demandes de rôle 48 h, alertes
--        20 pièces/h, heures de service 07-21, fuseau, purge identité 0) ;
--   F.2  flag 0 = comportement ACTUEL : un admin en session aal1 (claims
--        sans 'aal') passe sur chaque RPC admin testée. Ordre des actions :
--        la validation de document d'abord (son audit ne contient PAS le
--        provider_id, donc ne crée pas de conflit d'intérêt), puis la
--        validation de compétence (qui, elle, crée le conflit A ↔ P) ;
--   F.3  flag 1 : le MÊME admin en aal1 est REFUSÉ sur CHAQUE RPC admin
--        (ouvrir, valider document/compétence, test pratique, traiter
--        proposition, valider métier/lieu, stock, file, bail, compte,
--        rôles du personnel). Le flag R7 onboarding est monté à 1 le temps
--        de la section : sans lui, la machine à états (R7-A) lèverait le
--        message du kill switch AVANT le gate aal2 ;
--   F.4  flag 1 + aal2 : ré-authentification via la claim `amr` — défi frais
--        accepté, défi absent refusé, défi plus vieux que delai_max_s refusé
--        (admin_ouvrir_document ; admin_valider_competence niveau 3 ;
--        admin_valider_document quand la double validation est requise) ;
--        niveau 1-2 : pas de ré-auth exigée. Chorégraphie anti-conflit :
--        toute ligne d'audit portant details->>'provider_id' crée un conflit
--        (ouverture de pièce, validation/attente de compétence, test
--        pratique) — PAS les validations de document ; la ré-auth est
--        vérifiée AVANT le conflit d'intérêt dans chaque RPC ;
--   F.5  staff_role : auto-attribution refusée ; le demandeur ne confirme
--        pas sa propre demande ; double validation nominale (A demande,
--        A3 accepte, cible A2) ; désactivation immédiate (actif=false) ;
--        garde « dernier super_admin actif » (direct + via demande) ;
--        demande expirée refusée et marquée 'expiree' ;
--   F.6  admin_audit_log APPEND-ONLY : UPDATE et DELETE bloqués (même pour
--        le propriétaire) ;
--   F.7  admin_alerte : > 20 ouvertures/h → alerte 'volume_pieces' non
--        bloquante, dédoublonnée sur l'heure ; ouverture hors heures de
--        service (évaluée dans le FUSEAU, pas en UTC) → 'hors_horaire' ;
--        ouverture à 12 h locale → aucune alerte ;
--   G.1  purge identité : flag 0 → aucun effet ;
--   G.2  flag activé : pièce d'identité validée (délai dépassé) → chemin
--        supprimé (fichier_path NULL) + purge_le + ligne d'audit système ;
--        pièce 'en_verification' JAMAIS purgée ; dossier d'un compte
--        'en_verification' JAMAIS purgé ;
--   G.3  visibilité (rappel compact — couverture complète en r7_cde_test
--        E.1–E.6) : suspendu invisible ; déclaré niveau 1 visible /
--        niveau 2 non ; recharge sans effet sur 'verifie'.
-- Tout se joue dans une transaction annulée : AUCUNE donnée persistée.
-- ============================================================================

begin;

-- ── Fixtures (sous le rôle propriétaire, SANS claims) ────────────────────────
set local role postgres;
set local search_path = public, extensions;

insert into auth.users (id, email, encrypted_password, phone,
                        phone_confirmed_at, email_confirmed_at)
values ('11111111-1111-1111-1111-111111111111',  'admin-f-r7@test.local',  'x', '+22990000201', now(),  now()),
       ('12121212-1212-1212-1212-121212121212', 'admin2-f-r7@test.local', 'x', '+22990000202', now(),  now()),
       ('13131313-1313-1313-1313-131313131313', 'admin3-f-r7@test.local', 'x', '+22990000203', now(),  now()),
       ('14141414-1414-1414-1414-141414141414', 'admin4-f-r7@test.local', 'x', '+22990000204', now(),  now()),
       ('22222222-2222-2222-2222-222222222222',  'pro-p-f-r7@test.local',  'x', '+22990000205', now(),  null),
       ('33333333-3333-3333-3333-333333333333',  'pro-q-f-r7@test.local',  'x', '+22990000206', null,   null);

insert into public.profiles (id, role, phone) values
  ('11111111-1111-1111-1111-111111111111',  'admin',    '+22990000201'),
  ('12121212-1212-1212-1212-121212121212', 'admin',    '+22990000202'),
  ('13131313-1313-1313-1313-131313131313', 'admin',    '+22990000203'),
  ('14141414-1414-1414-1414-141414141414', 'admin',    '+22990000204'),
  ('22222222-2222-2222-2222-222222222222',  'provider', '+22990000205'),
  ('33333333-3333-3333-3333-333333333333',  'provider', '+22990000206');

insert into public.providers (id, business_name, metier, provider_kind,
                              latitude, longitude, statut_validation,
                              disponible)
values ('22222222-2222-2222-2222-222222222222', 'Atelier P R7F', 'mecanicien', 'mecanicien',
        6.3703, 2.3912, 'pending', true),
       ('33333333-3333-3333-3333-333333333333', 'Atelier Q R7F', 'mecanicien', 'mecanicien',
        6.3600, 2.4200, 'pending', true);

-- Types de justificatifs de TEST (référentiel non seedé en prod).
insert into public.justificatif_type (code, libelle, actif, identite)
values ('cni',        'Carte nationale d''identité (test)', true, true),
       ('passeport',  'Passeport (test)',                   true, true),
       ('attestation','Attestation (test)',                 true, false);

-- Documents de test.
insert into public.pro_document (id, provider_id, type_code, fichier_path,
                                 mime, taille, statut, client_request_id)
values ('aaaaaaa1-0000-0000-0000-000000000011', '22222222-2222-2222-2222-222222222222', 'cni',
        '22222222-2222-2222-2222-222222222222/cni-p.jpg',
        'image/jpeg', 120000, 'soumis', 'req-f-1'),
       ('aaaaaaa1-0000-0000-0000-000000000012', '22222222-2222-2222-2222-222222222222', 'passeport',
        '22222222-2222-2222-2222-222222222222/passeport-p.jpg',
        'image/jpeg', 130000, 'valide', 'req-f-2'),
       ('aaaaaaa1-0000-0000-0000-000000000013', '33333333-3333-3333-3333-333333333333', 'passeport',
        '33333333-3333-3333-3333-333333333333/passeport-q.jpg',
        'image/jpeg', 140000, 'en_verification', 'req-f-3'),
       ('aaaaaaa1-0000-0000-0000-000000000014', '22222222-2222-2222-2222-222222222222', 'passeport',
        '22222222-2222-2222-2222-222222222222/passeport-p2.jpg',
        'image/jpeg', 150000, 'valide', 'req-f-4');
update public.pro_document set verifie_le = now() - interval '2 days'
 where id in ('aaaaaaa1-0000-0000-0000-000000000012',
              'aaaaaaa1-0000-0000-0000-000000000014');

-- Compétences de test.
insert into public.pro_competence (provider_id, competence_code,
                                   niveau_declare, niveau_valide, source)
values ('22222222-2222-2222-2222-222222222222', 'PNEU_MOTO', 2, null, 'diplome'),
       ('33333333-3333-3333-3333-333333333333', 'MECANIQUE_MOTO', 3, null, 'attestation');

-- ── F.1 : clés app_config par défaut ────────────────────────────────────────
do $$ begin
  if coalesce((select value_int from public.app_config
                where key = 'admin.mfa.exige'), 1) <> 0 then
    raise exception 'ECHEC : admin.mfa.exige doit valoir 0 par défaut (bascule en deux temps)';
  end if;
  if coalesce((select value_int from public.app_config
                where key = 'admin.reauth.delai_max_s'), 0) <> 600 then
    raise exception 'ECHEC : admin.reauth.delai_max_s doit valoir 600';
  end if;
  if coalesce((select value_int from public.app_config
                where key = 'admin.session.inactivite_min'), 0) <> 15 then
    raise exception 'ECHEC : admin.session.inactivite_min doit valoir 15';
  end if;
  if coalesce((select value_int from public.app_config
                where key = 'admin.staff_role.demande.expire_h'), 0) <> 48 then
    raise exception 'ECHEC : admin.staff_role.demande.expire_h doit valoir 48';
  end if;
  if coalesce((select value_int from public.app_config
                where key = 'admin.alerte.pieces_par_h'), 0) <> 20 then
    raise exception 'ECHEC : admin.alerte.pieces_par_h doit valoir 20';
  end if;
  if coalesce((select value_json from public.app_config
                where key = 'admin.alerte.heures_service'), 'x'::jsonb)
     <> '"07-21"'::jsonb then
    raise exception 'ECHEC : admin.alerte.heures_service doit valoir "07-21"';
  end if;
  if coalesce((select value_json from public.app_config
                where key = 'admin.alerte.fuseau'), 'x'::jsonb)
     <> '"Africa/Porto-Novo"'::jsonb then
    raise exception 'ECHEC : admin.alerte.fuseau doit être explicite (jamais UTC)';
  end if;
  if coalesce((select value_int from public.app_config
                where key = 'pro.documents.identite.purge.enabled'), 1) <> 0 then
    raise exception 'ECHEC : purge identité OFF par défaut (décision humaine)';
  end if;
  if coalesce((select value_int from public.app_config
                where key = 'pro.documents.identite.purge.delai_j'), 0) <> 30 then
    raise exception 'ECHEC : délai de purge identité attendu 30 jours';
  end if;
end $$;

-- ── F.2 : flag 0 = comportement ACTUEL (admin aal1 accepté) ─────────────────
-- Claims aal1 (pas de claim 'aal' → aal1 implicite) pour A.
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';

do $$ begin
  if not public.admin_peut_partenaires() then
    raise exception 'ECHEC : flag 0 — un admin en aal1 doit passer (comportement actuel)';
  end if;
end $$;

-- Validation de document d'abord : son audit ne contient pas le provider_id,
-- il ne crée donc aucun conflit d'intérêt (double validation non requise par
-- défaut : la liste vaut '[]').
do $$ begin
  perform public.admin_valider_document(
    'aaaaaaa1-0000-0000-0000-000000000011'::uuid, 'valide', null, null);
end $$;

-- Validation de compétence niveau 2 (validation simple, pas de ré-auth).
-- NB : cette validation crée le conflit A ↔ P — aucune autre validation de
-- P ne pourra plus être faite par A dans ce test (c'est voulu).
do $$ begin
  perform public.admin_valider_competence(
    '22222222-2222-2222-2222-222222222222'::uuid,  'PNEU_MOTO', 2::smallint);
end $$;

-- Prise et libération de bail (l'audit de bail ne porte pas le provider_id).
do $$ begin
  perform public.admin_prendre_verif(
    'aaaaaaa1-0000-0000-0000-000000000011'::uuid);
  perform public.admin_liberer_verif(
    'aaaaaaa1-0000-0000-0000-000000000011'::uuid);
end $$;

-- Ouverture de pièce (auditée ; pas de contrôle de conflit à l'ouverture).
do $$ begin
  perform public.admin_ouvrir_document(
    'aaaaaaa1-0000-0000-0000-000000000011'::uuid);
end $$;

-- Test pratique (l'audit porte le provider_id — A est déjà en conflit avec
-- P, cela ne change rien : ce RPC n'a pas de contrôle de conflit).
do $$ begin
  perform public.admin_enregistrer_test_pratique(
    '22222222-2222-2222-2222-222222222222'::uuid, 'mecanicien',
    '{"conduite": "ok"}'::jsonb, 80, 600);
end $$;

-- ── F.3 : flag 1 — le MÊME admin en aal1 est REFUSÉ partout ────────────────
set local role postgres;
update public.app_config set value_int = 1 where key = 'admin.mfa.exige';
-- Le kill switch R7 (flag onboarding) est vérifié AVANT le gate aal2 dans
-- pro_onboarding_admin_transition : on le monte aussi à 1 pour que les RPC
-- de compte (R7-A) testent bien le refus aal2 et non la désactivation.
update public.app_config set value_int = 1
 where key = 'pro.onboarding_v2.enabled';

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';

do $$ begin
  if public.admin_peut_partenaires() then
    raise exception 'ECHEC : flag 1 — un admin sans aal2 doit être refusé';
  end if;
end $$;

-- Chaque RPC admin est testée (le refus arrive AVANT toute écriture : aucune
-- trace de conflit d'intérêt n'est créée par ces échecs).
do $$ begin
  begin
    perform public.admin_ouvrir_document(
      'aaaaaaa1-0000-0000-0000-000000000011'::uuid);
  exception when others then
    if sqlerrm <> 'Réservé aux administrateurs' then
      raise exception 'ECHEC : refus aal1 attendu sur admin_ouvrir_document, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : admin_ouvrir_document passé sans aal2';
end $$;

do $$ begin
  begin
    perform public.admin_valider_document(
      'aaaaaaa1-0000-0000-0000-000000000012'::uuid, 'valide', null, null);
  exception when others then
    if sqlerrm <> 'Réservé aux administrateurs' then
      raise exception 'ECHEC : refus aal1 attendu sur admin_valider_document, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : admin_valider_document passé sans aal2';
end $$;

do $$ begin
  begin
    perform public.admin_valider_competence(
      '33333333-3333-3333-3333-333333333333'::uuid,  'MECANIQUE_MOTO', 3::smallint);
  exception when others then
    if sqlerrm <> 'Réservé aux administrateurs' then
      raise exception 'ECHEC : refus aal1 attendu sur admin_valider_competence, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : admin_valider_competence passé sans aal2';
end $$;

do $$ begin
  begin
    perform public.admin_enregistrer_test_pratique(
      '22222222-2222-2222-2222-222222222222'::uuid, 'mecanicien',
      null, 50, 300);
  exception when others then
    if sqlerrm <> 'Réservé aux administrateurs' then
      raise exception 'ECHEC : refus aal1 attendu sur admin_enregistrer_test_pratique, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : admin_enregistrer_test_pratique passé sans aal2';
end $$;

do $$ begin
  begin
    perform public.admin_traiter_proposition(
      gen_random_uuid(), true, null);
  exception when others then
    if sqlerrm <> 'Réservé aux administrateurs' then
      raise exception 'ECHEC : refus aal1 attendu sur admin_traiter_proposition, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : admin_traiter_proposition passé sans aal2';
end $$;

do $$ begin
  begin
    perform public.admin_valider_metier(
      '22222222-2222-2222-2222-222222222222'::uuid, 'mecanicien', 'valide');
  exception when others then
    if sqlerrm <> 'Réservé aux administrateurs' then
      raise exception 'ECHEC : refus aal1 attendu sur admin_valider_metier, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : admin_valider_metier passé sans aal2';
end $$;

do $$ begin
  begin
    perform public.admin_valider_lieu(
      '33333333-3333-3333-3333-333333333333'::uuid, gen_random_uuid(),
      'verifie', null);
  exception when others then
    if sqlerrm <> 'Réservé aux administrateurs' then
      raise exception 'ECHEC : refus aal1 attendu sur admin_valider_lieu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : admin_valider_lieu passé sans aal2';
end $$;

do $$ begin
  begin
    perform public.admin_lire_stock_pro(
      '22222222-2222-2222-2222-222222222222'::uuid);
  exception when others then
    if sqlerrm <> 'Réservé aux administrateurs' then
      raise exception 'ECHEC : refus aal1 attendu sur admin_lire_stock_pro, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : admin_lire_stock_pro passé sans aal2';
end $$;

do $$ begin
  begin
    perform public.admin_file_documents(null, null, null, 50);
  exception when others then
    if sqlerrm <> 'Réservé aux vérificateurs partenaires' then
      raise exception 'ECHEC : refus aal1 attendu sur admin_file_documents, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : admin_file_documents passé sans aal2';
end $$;

do $$ begin
  begin
    perform public.admin_prendre_verif(
      'aaaaaaa1-0000-0000-0000-000000000011'::uuid);
  exception when others then
    if sqlerrm <> 'Réservé aux vérificateurs partenaires' then
      raise exception 'ECHEC : refus aal1 attendu sur admin_prendre_verif, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : admin_prendre_verif passé sans aal2';
end $$;

do $$ begin
  begin
    perform public.admin_prolonger_verif(
      'aaaaaaa1-0000-0000-0000-000000000011'::uuid);
  exception when others then
    if sqlerrm <> 'Réservé aux vérificateurs partenaires' then
      raise exception 'ECHEC : refus aal1 attendu sur admin_prolonger_verif, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : admin_prolonger_verif passé sans aal2';
end $$;

do $$ begin
  begin
    perform public.admin_liberer_verif(
      'aaaaaaa1-0000-0000-0000-000000000011'::uuid);
  exception when others then
    if sqlerrm <> 'Réservé aux vérificateurs partenaires' then
      raise exception 'ECHEC : refus aal1 attendu sur admin_liberer_verif, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : admin_liberer_verif passé sans aal2';
end $$;

do $$ begin
  begin
    perform public.admin_passer_en_verification(
      '22222222-2222-2222-2222-222222222222'::uuid);
  exception when others then
    if sqlerrm <> 'Réservé aux administrateurs' then
      raise exception 'ECHEC : refus aal1 attendu sur admin_passer_en_verification, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : admin_passer_en_verification passé sans aal2';
end $$;

do $$ begin
  begin
    perform public.admin_verifier_compte(
      '22222222-2222-2222-2222-222222222222'::uuid);
  exception when others then
    if sqlerrm <> 'Réservé aux administrateurs' then
      raise exception 'ECHEC : refus aal1 attendu sur admin_verifier_compte, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : admin_verifier_compte passé sans aal2';
end $$;

do $$ begin
  begin
    perform public.admin_demander_role(
      '12121212-1212-1212-1212-121212121212'::uuid, 'verificateur', 'accorder');
  exception when others then
    if sqlerrm <> 'Réservé aux administrateurs' then
      raise exception 'ECHEC : refus aal1 attendu sur admin_demander_role, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : admin_demander_role passé sans aal2';
end $$;

do $$ begin
  begin
    perform public.admin_desactiver_role(
      '12121212-1212-1212-1212-121212121212'::uuid);
  exception when others then
    if sqlerrm <> 'Réservé aux administrateurs' then
      raise exception 'ECHEC : refus aal1 attendu sur admin_desactiver_role, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : admin_desactiver_role passé sans aal2';
end $$;

-- ── F.4 : flag 1 + aal2 — ré-authentification via la claim `amr` ─────────────
-- Fin de F.3 : retour au comportement par défaut du flag onboarding.
set local role postgres;
update public.app_config set value_int = 0
 where key = 'pro.onboarding_v2.enabled';

-- Timestamps Unix des défis TOTP (frais = il y a 60 s ; vieux = il y a 1 h) :
-- recalculés à l'exécution à chaque usage (aucune variable psql).
-- Claims JWT prêtes à l'emploi (posées via set_config local — le timestamp
-- du défi est calculé à l'exécution, jamais codé en dur). Conflits d'intérêt :
--   - ouvrir une pièce, valider / mettre en attente une compétence ou
--     enregistrer un test pratique crée un conflit auteur ↔ prestataire
--     (details->>'provider_id') ;
--   - valider un DOCUMENT n'en crée pas (audit sans provider_id) ;
--   - la ré-auth est vérifiée AVANT le conflit d'intérêt dans chaque RPC.
-- Les claims JWT sont désormais inlinées à chaque set_config (supabase db
-- query ne dispose pas de cette capture) — le timestamp du défi reste
-- calculé à l'exécution, jamais codé en dur.

set local role authenticated;

-- 4.1 A2 — ré-auth sur admin_ouvrir_document : défi ABSENT → refus (rien
--     d'écrit : A2 garde ses conflits vierges pour la suite).
select set_config('request.jwt.claims',
                  format('{"sub": "%s", "aal": "aal2"}',
                         '12121212-1212-1212-1212-121212121212'), true);
select set_config('request.jwt.claim.sub',
                  '12121212-1212-1212-1212-121212121212', true);
do $$ begin
  begin
    perform public.admin_ouvrir_document(
      'aaaaaaa1-0000-0000-0000-000000000013'::uuid);
  exception when others then
    if sqlerrm not like 'Nouvelle vérification de sécurité requise%' then
      raise exception 'ECHEC : ré-auth requise attendue (défi absent), obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : ouverture acceptée sans aucun défi TOTP';
end $$;

-- 4.2 Défi VIEUX (1 h > 600 s) → refus.
select set_config('request.jwt.claims',
                  format('{"sub": "%s", "aal": "aal2", "amr": [{"method": "totp", "timestamp": %s}]}',
                         '12121212-1212-1212-1212-121212121212',
                         (extract(epoch from now())::bigint - 3600)::text), true);
do $$ begin
  begin
    perform public.admin_ouvrir_document(
      'aaaaaaa1-0000-0000-0000-000000000013'::uuid);
  exception when others then
    if sqlerrm not like 'Nouvelle vérification de sécurité requise%' then
      raise exception 'ECHEC : ré-auth attendue (défi trop vieux), obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : ouverture acceptée avec un défi TOTP de plus d''une heure';
end $$;

-- 4.3 Compétence niveau 1 par A2, défi VIEUX : pas de ré-auth exigée, pas de
--     conflit (aucune trace de A2 sur P) → validée. Crée le conflit A2 ↔ P.
do $$ begin
  perform public.admin_valider_competence(
    '22222222-2222-2222-2222-222222222222'::uuid,  'PNEU_MOTO', 1::smallint);
end $$;

-- 4.4 Compétence NIVEAU 3 par A2, défi VIEUX → refus de ré-auth AVANT tout
--     traitement (la ré-auth prime sur le conflit d'intérêt).
do $$ begin
  begin
    perform public.admin_valider_competence(
      '33333333-3333-3333-3333-333333333333'::uuid,  'MECANIQUE_MOTO', 3::smallint);
  exception when others then
    if sqlerrm not like 'Nouvelle vérification de sécurité requise%' then
      raise exception 'ECHEC : ré-auth attendue pour une validation de niveau 3, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : validation niveau 3 acceptée avec un défi expiré';
end $$;

-- 4.5 Parseur de la claim `amr` : un défi FRAIS (60 s) est reconnu récent.
select set_config('request.jwt.claims',
                  format('{"sub": "%s", "aal": "aal2", "amr": [{"method": "totp", "timestamp": %s}]}',
                         '12121212-1212-1212-1212-121212121212',
                         (extract(epoch from now())::bigint - 60)::text), true);
do $$ begin
  if not public.admin_reauth_recente() then
    raise exception 'ECHEC : un défi TOTP frais doit être reconnu comme récent';
  end if;
end $$;

-- 4.6 NIVEAU 3 : première passe par A3 (défi frais, aucune trace sur Q) →
--     DOUBLE_VALIDATION_ATTENTE. Crée le conflit A3 ↔ Q.
select set_config('request.jwt.claims',
                  format('{"sub": "%s", "aal": "aal2", "amr": [{"method": "totp", "timestamp": %s}]}',
                         '13131313-1313-1313-1313-131313131313',
                         (extract(epoch from now())::bigint - 60)::text), true);
select set_config('request.jwt.claim.sub',
                  '13131313-1313-1313-1313-131313131313', true);
do $$ begin
  begin
    perform public.admin_valider_competence(
      '33333333-3333-3333-3333-333333333333'::uuid,  'MECANIQUE_MOTO', 3::smallint);
  exception when others then
    if sqlerrm not like 'DOUBLE_VALIDATION_ATTENTE%' then
      raise exception 'ECHEC : double validation attendue pour le niveau 3 (défi frais), obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : validation niveau 3 sans seconde validation aurait dû attendre';
end $$;

-- 4.7 Second admin (A2, défi frais, encore sans trace sur Q) confirme le
--     niveau 3 → validé (l'ouverture de pièce de Q vient APRÈS, en 4.11).
select set_config('request.jwt.claims',
                  format('{"sub": "%s", "aal": "aal2", "amr": [{"method": "totp", "timestamp": %s}]}',
                         '12121212-1212-1212-1212-121212121212',
                         (extract(epoch from now())::bigint - 60)::text), true);
do $$ begin
  perform public.admin_valider_competence(
    '33333333-3333-3333-3333-333333333333'::uuid,  'MECANIQUE_MOTO', 3::smallint);
end $$;

do $$ begin
  if (select niveau_valide from public.pro_competence
       where provider_id = '33333333-3333-3333-3333-333333333333'::uuid
         and competence_code = 'MECANIQUE_MOTO') is distinct from 3 then
    raise exception 'ECHEC : le niveau 3 doit être validé après la double validation';
  end if;
end $$;

-- 4.8 admin_valider_document : double validation requise ('cni' listé) + défi
--     VIEUX → ré-auth refusée AVANT la validation (A2 est déjà en conflit
--     avec P depuis 4.3 : le refus de ré-auth doit primer).
set local role postgres;
update public.app_config
   set value_json = '["cni"]'::jsonb
 where key = 'pro.verif.types_double_validation';

set local role authenticated;
select set_config('request.jwt.claims',
                  format('{"sub": "%s", "aal": "aal2", "amr": [{"method": "totp", "timestamp": %s}]}',
                         '12121212-1212-1212-1212-121212121212',
                         (extract(epoch from now())::bigint - 3600)::text), true);
do $$ begin
  begin
    perform public.admin_valider_document(
      'aaaaaaa1-0000-0000-0000-000000000011'::uuid, 'valide', null, null);
  exception when others then
    if sqlerrm not like 'Nouvelle vérification de sécurité requise%' then
      raise exception 'ECHEC : ré-auth attendue pour une validation sensible de document, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : validation sensible de document acceptée avec un défi expiré';
end $$;

-- 4.9 Défi frais : première passe par A3 (déjà en conflit avec Q, mais
--     AUCUNE trace sur P) → DOUBLE_VALIDATION_ATTENTE (la ré-auth ne
--     remplace pas la double validation).
select set_config('request.jwt.claims',
                  format('{"sub": "%s", "aal": "aal2", "amr": [{"method": "totp", "timestamp": %s}]}',
                         '13131313-1313-1313-1313-131313131313',
                         (extract(epoch from now())::bigint - 60)::text), true);
select set_config('request.jwt.claim.sub',
                  '13131313-1313-1313-1313-131313131313', true);
do $$ begin
  begin
    perform public.admin_valider_document(
      'aaaaaaa1-0000-0000-0000-000000000011'::uuid, 'valide', null, null);
  exception when others then
    if sqlerrm not like 'DOUBLE_VALIDATION_ATTENTE%' then
      raise exception 'ECHEC : double validation attendue pour ce document, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : validation sensible passée sans double validation';
end $$;

-- 4.10 Second admin (A4, défi frais, aucune trace sur P) confirme → validé
--      (verifie_par = A4). L'audit document ne portant pas le provider_id,
--      cette confirmation ne crée pas de nouveau conflit.
select set_config('request.jwt.claims',
                  format('{"sub": "%s", "aal": "aal2", "amr": [{"method": "totp", "timestamp": %s}]}',
                         '14141414-1414-1414-1414-141414141414',
                         (extract(epoch from now())::bigint - 60)::text), true);
select set_config('request.jwt.claim.sub',
                  '14141414-1414-1414-1414-141414141414', true);
do $$ begin
  perform public.admin_valider_document(
    'aaaaaaa1-0000-0000-0000-000000000011'::uuid, 'valide', null, null);
end $$;

-- 4.11 Ouverture de la pièce de Q par A2 (défi frais) → acceptée et auditée.
--      Elle crée le conflit A2 ↔ Q : elle vient donc après la double
--      validation de la compétence de Q (4.7).
select set_config('request.jwt.claims',
                  format('{"sub": "%s", "aal": "aal2", "amr": [{"method": "totp", "timestamp": %s}]}',
                         '12121212-1212-1212-1212-121212121212',
                         (extract(epoch from now())::bigint - 60)::text), true);
do $$ begin
  perform public.admin_ouvrir_document(
    'aaaaaaa1-0000-0000-0000-000000000013'::uuid);
end $$;

-- ── F.5 : staff_role — double validation, auto-attribution, gardes ──────────
-- (déjà sous flag 1 — les rôles du personnel passent par la même porte aal2)

-- 5.a Auto-attribution refusée.
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111", "aal": "aal2"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';
do $$ begin
  begin
    perform public.admin_demander_role(
      '11111111-1111-1111-1111-111111111111'::uuid, 'super_admin', 'accorder');
  exception when others then
    if sqlerrm <> 'Vous ne pouvez pas modifier votre propre rôle' then
      raise exception 'ECHEC : auto-attribution refusée attendue, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : un admin s''est accordé un rôle';
end $$;

-- 5.b Le demandeur ne peut pas accepter SA propre demande.
do $$ declare v_id uuid;
begin
  v_id := public.admin_demander_role(
    '12121212-1212-1212-1212-121212121212'::uuid, 'verificateur', 'accorder');
  begin
    perform public.admin_accepter_role_demande(v_id);
  exception when others then
    if sqlerrm <> 'Le demandeur ne peut pas accepter sa propre demande' then
      raise exception 'ECHEC : auto-acceptation refusée attendue, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : le demandeur a accepté sa propre demande';
end $$;

-- 5.c Double validation nominale : A demande (verificateur pour A2 — demande
-- déjà en attente ci-dessus), A3 accepte → rôle actif.
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "13131313-1313-1313-1313-131313131313", "aal": "aal2"}';
do $$ declare v_id uuid;
begin
  select d.id into v_id
    from public.staff_role_demande d
   where d.user_id = '12121212-1212-1212-1212-121212121212'::uuid
     and d.role = 'verificateur' and d.statut = 'en_attente'
   limit 1;
  perform public.admin_accepter_role_demande(v_id);
end $$;

do $$ begin
  if not exists (select 1 from public.staff_role
                  where user_id = '12121212-1212-1212-1212-121212121212'::uuid
                    and role = 'verificateur' and actif) then
    raise exception 'ECHEC : le rôle verificateur d''A2 doit être actif après double validation';
  end if;
  if (select count(*) from public.admin_audit_log
       where action = 'staff_role_change'
         and cible = '12121212-1212-1212-1212-121212121212') = 0 then
    raise exception 'ECHEC : le changement de rôle doit être audité';
  end if;
end $$;

-- 5.d Désactivation IMMÉDIATE (actif=false coupe au prochain appel).
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111", "aal": "aal2"}';
do $$ begin
  perform public.admin_desactiver_role(
    '12121212-1212-1212-1212-121212121212'::uuid);
end $$;
do $$ begin
  if exists (select 1 from public.staff_role
              where user_id = '12121212-1212-1212-1212-121212121212'::uuid
                and actif) then
    raise exception 'ECHEC : la désactivation doit couper le rôle immédiatement';
  end if;
end $$;

-- 5.e Garde « dernier super_admin actif » — A3 devient le seul super_admin
-- (fixture directe, procédure bootstrap documentée).
set local role postgres;
insert into public.staff_role (user_id, role, accorde_par)
values ('13131313-1313-1313-1313-131313131313', 'super_admin', null)
on conflict (user_id) do update set role = 'super_admin', actif = true;

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111", "aal": "aal2"}';
do $$ begin
  begin
    perform public.admin_desactiver_role(
      '13131313-1313-1313-1313-131313131313'::uuid);
  exception when others then
    if sqlerrm <> 'Impossible de désactiver le dernier super_admin actif' then
      raise exception 'ECHEC : garde dernier super_admin attendue, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : le dernier super_admin actif a été désactivé';
end $$;

-- Garde aussi via demande + double validation.
do $$ declare v_id uuid;
begin
  v_id := public.admin_demander_role(
    '13131313-1313-1313-1313-131313131313'::uuid, 'super_admin', 'desactiver');
  begin
    set local "request.jwt.claims" = '{"sub": "12121212-1212-1212-1212-121212121212", "aal": "aal2"}';
    perform public.admin_accepter_role_demande(v_id);
  exception when others then
    if sqlerrm <> 'Impossible de désactiver le dernier super_admin actif' then
      raise exception 'ECHEC : garde dernier super_admin attendue via demande, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : le dernier super_admin a été désactivé via demande';
end $$;

-- 5.f Demande EXPIRÉE : refus + statut 'expiree'.
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111", "aal": "aal2"}';
do $$ declare v_id uuid;
begin
  v_id := public.admin_demander_role(
    '12121212-1212-1212-1212-121212121212'::uuid, 'verificateur', 'accorder');
  -- La faire expirer (l'expiration est posée par la RPC — on la force ici).
  update public.staff_role_demande set expire_le = now() - interval '1 hour'
   where id = v_id;
  begin
    set local "request.jwt.claims" = '{"sub": "13131313-1313-1313-1313-131313131313", "aal": "aal2"}';
    perform public.admin_accepter_role_demande(v_id);
  exception when others then
    if sqlerrm <> 'Demande expirée — faites une nouvelle demande' then
      raise exception 'ECHEC : demande expirée attendue, obtenu %', sqlerrm;
    end if;
    if (select statut from public.staff_role_demande where id = v_id)
       is distinct from 'expiree' then
      raise exception 'ECHEC : la demande expirée doit être marquée expiree';
    end if;
    return;
  end;
  raise exception 'ECHEC : une demande expirée a été acceptée';
end $$;

-- ── F.6 : admin_audit_log APPEND-ONLY ────────────────────────────────────────
set local role postgres;
do $$ declare v_id bigint;
begin
  select min(id) into v_id from public.admin_audit_log;
  begin
    update public.admin_audit_log set action = 'falsifie' where id = v_id;
  exception when others then
    if sqlerrm not like 'Le journal d''audit est en append-only%' then
      raise exception 'ECHEC : blocage UPDATE attendu sur le journal, obtenu %', sqlerrm;
    end if;
    begin
      delete from public.admin_audit_log where id = v_id;
    exception when others then
      if sqlerrm not like 'Le journal d''audit est en append-only%' then
        raise exception 'ECHEC : blocage DELETE attendu sur le journal, obtenu %', sqlerrm;
      end if;
      return;
    end;
    raise exception 'ECHEC : une ligne du journal a été supprimée';
  end;
  raise exception 'ECHEC : une ligne du journal a été modifiée';
end $$;

-- ── F.7 : admin_alerte — volume + hors horaires (fuseau explicite) ──────────
-- A4 est dédié à la détection : aucune autre trace pour lui.
do $$ begin
  if exists (select 1 from public.admin_alerte
              where admin_id = '14141414-1414-1414-1414-141414141414'::uuid) then
    raise exception 'ECHEC : aucune alerte ne doit préexister pour A4';
  end if;
end $$;

-- 21 ouvertures en moins d'une heure (seuil 20) → UNE alerte volume.
insert into public.admin_audit_log (admin_id, action, cible, details)
select '14141414-1414-1414-1414-141414141414'::uuid, 'admin_ouvrir_document',
       'doc-' || g, jsonb_build_object('provider_id', null)
  from generate_series(1, 21) g;

do $$ begin
  if (select count(*) from public.admin_alerte
       where admin_id = '14141414-1414-1414-1414-141414141414'::uuid
         and type = 'volume_pieces') <> 1 then
    raise exception 'ECHEC : exactement une alerte volume attendue après 21 ouvertures';
  end if;
end $$;

-- Dédoublonnage : une 22e ouverture dans l'heure ne crée PAS de 2e alerte.
insert into public.admin_audit_log (admin_id, action, cible, details)
values ('14141414-1414-1414-1414-141414141414'::uuid, 'admin_ouvrir_document',
        'doc-22', jsonb_build_object('provider_id', null));
do $$ begin
  if (select count(*) from public.admin_alerte
       where admin_id = '14141414-1414-1414-1414-141414141414'::uuid
         and type = 'volume_pieces') <> 1 then
    raise exception 'ECHEC : les alertes volume doivent être dédoublonnées sur l''heure';
  end if;
end $$;

-- Hors horaires : ouverture à 03 h LOCALE (fuseau Africa/Porto-Novo) → alerte.
-- La déduplication est glissante (une heure à partir de now()) : selon l'heure
-- d'exécution du test, les ouvertures de volume ci-dessus peuvent avoir déjà
-- levé une alerte hors_horaire — on repart d'une base propre pour que
-- l'assertion ci-dessous prouve que C'EST l'ouverture de 03 h qui alerte.
delete from public.admin_alerte
 where admin_id = '14141414-1414-1414-1414-141414141414'::uuid
   and type = 'hors_horaire';
insert into public.admin_audit_log (admin_id, action, cible, details, created_at)
values ('14141414-1414-1414-1414-141414141414'::uuid, 'admin_ouvrir_document',
        'doc-nuit', jsonb_build_object('provider_id', null),
        (current_date + interval '3 hours') at time zone 'Africa/Porto-Novo');
do $$ begin
  if (select count(*) from public.admin_alerte
       where admin_id = '14141414-1414-1414-1414-141414141414'::uuid
         and type = 'hors_horaire') <> 1 then
    raise exception 'ECHEC : une ouverture à 03 h locale doit lever une alerte hors_horaire';
  end if;
end $$;

-- En heures : 12 h locale → AUCUNE nouvelle alerte hors_horaire.
insert into public.admin_audit_log (admin_id, action, cible, details, created_at)
values ('14141414-1414-1414-1414-141414141414'::uuid, 'admin_ouvrir_document',
        'doc-jour', jsonb_build_object('provider_id', null),
        (current_date + interval '12 hours') at time zone 'Africa/Porto-Novo');
do $$ begin
  if (select count(*) from public.admin_alerte
       where admin_id = '14141414-1414-1414-1414-141414141414'::uuid
         and type = 'hors_horaire') <> 1 then
    raise exception 'ECHEC : une ouverture à 12 h locale ne doit pas alerter';
  end if;
end $$;

-- L'alerte n'est JAMAIS bloquante : les insertions ci-dessus ont toutes abouti
-- (le simple fait d'arriver ici le prouve).

-- ── G.1 : purge identité — flag 0 → AUCUN effet ─────────────────────────────
set local role postgres;
do $$ begin
  if public.admin_purge_documents_identite(200) <> 0 then
    raise exception 'ECHEC : la purge doit être un no-op tant que le flag vaut 0';
  end if;
  if exists (select 1 from public.pro_document where purge_le is not null) then
    raise exception 'ECHEC : aucune purge ne doit être tracée tant que le flag vaut 0';
  end if;
end $$;

-- ── G.2 : purge identité activée ────────────────────────────────────────────
update public.app_config set value_int = 1
 where key = 'pro.documents.identite.purge.enabled';
update public.app_config set value_int = 0
 where key = 'pro.documents.identite.purge.delai_j';

-- P passe en 'en_verification' (dossier en cours) : sa pièce validée DOIT
-- être protégée. Machine à états : les étapes successives (convention
-- r7_cde_test D.x).
update public.pro_compte_etat set etat = 'contact_confirme'
 where provider_id = '22222222-2222-2222-2222-222222222222';
update public.pro_compte_etat set etat = 'dossier_soumis'
 where provider_id = '22222222-2222-2222-2222-222222222222';
update public.pro_compte_etat set etat = 'en_verification'
 where provider_id = '22222222-2222-2222-2222-222222222222';

do $$ begin
  perform public.admin_purge_documents_identite(200);
end $$;

do $$ begin
  -- Q : pièce d'identité EN VÉRIFICATION → jamais purgée.
  if (select fichier_path from public.pro_document
       where id = 'aaaaaaa1-0000-0000-0000-000000000013')
     is null then
    raise exception 'ECHEC : une pièce en_verification ne doit jamais être purgée';
  end if;
  -- P : compte en_verification → sa pièce validée DOIT rester en place.
  if (select fichier_path from public.pro_document
       where id = 'aaaaaaa1-0000-0000-0000-000000000014')
     is null then
    raise exception 'ECHEC : le dossier d''un compte en_verification ne doit pas être purgé';
  end if;
  -- Aucune purge tracée pour l'instant.
  if exists (select 1 from public.admin_audit_log
              where action = 'purge_document_identite') then
    raise exception 'ECHEC : aucune purge ne devait avoir lieu dans ce scénario';
  end if;
end $$;

-- P sort de vérification : sa pièce validée (délai 0) est alors purgée.
update public.pro_compte_etat set etat = 'verifie'
 where provider_id = '22222222-2222-2222-2222-222222222222';

do $$ begin
  perform public.admin_purge_documents_identite(200);
end $$;

do $$ begin
  -- Pièce d'identité VALIDÉE, délai dépassé → chemin supprimé + purge_le.
  if (select fichier_path from public.pro_document
       where id = 'aaaaaaa1-0000-0000-0000-000000000012')
     is not null
     or (select purge_le from public.pro_document
          where id = 'aaaaaaa1-0000-0000-0000-000000000012') is null then
    raise exception 'ECHEC : la pièce d''identité validée doit être purgée (chemin NULL + purge_le)';
  end if;
  -- Chaque purge est une ligne d'audit système (admin_id NULL), sans chemin.
  if (select count(*) from public.admin_audit_log
       where action = 'purge_document_identite'
         and cible = 'aaaaaaa1-0000-0000-0000-000000000012'
         and admin_id is null) <> 1 then
    raise exception 'ECHEC : la purge doit être journalisée (append-only, admin_id NULL)';
  end if;
  if exists (select 1 from public.admin_audit_log
              where action = 'purge_document_identite'
                and details ->> 'fichier_path' is not null) then
    raise exception 'ECHEC : aucun chemin de fichier dans le journal de purge';
  end if;
  -- Une pièce NON-identité (attestation) ne serait pas ciblée : la pièce
  -- d'identité de Q reste protégée (en_verification).
  if (select fichier_path from public.pro_document
       where id = 'aaaaaaa1-0000-0000-0000-000000000013') is null then
    raise exception 'ECHEC : la pièce de Q (en_verification) doit rester';
  end if;
end $$;

-- ── G.3 : visibilité — rappel compact (couverture complète : r7_cde E.1–E.6)
-- Q : contact confirmé (flag R7 ouvert → exigé), déclaré niveau 3, seuil 0.
-- Une panne passe au niveau de sécurité 2 pour que l'invisibilité de niveau 2
-- teste le gate d'état (contact_confirme ≠ verifie) et non une simple absence
-- de panne de niveau 2.
set local role postgres;
update public.app_config set value_int = 1
 where key = 'pro.onboarding_v2.enabled';
update public.sos_pannes set niveau_securite_requis = 2
 where code = 'DEMARRAGE_BATTERIE';
update public.pro_compte_etat set etat = 'contact_confirme'
 where provider_id = '33333333-3333-3333-3333-333333333333';

do $$ begin
  -- Déclaré niveau 1 → visible au niveau 1 (avertissement côté client).
  if not public.pro_est_visible('33333333-3333-3333-3333-333333333333'::uuid, 1) then
    raise exception 'ECHEC : un compte déclaré doit être visible au niveau 1';
  end if;
  -- Déclaré (non vérifié) niveau 2 → invisible.
  if public.pro_est_visible('33333333-3333-3333-3333-333333333333'::uuid, 2) then
    raise exception 'ECHEC : un compte non vérifié doit être invisible au niveau 2';
  end if;
end $$;

-- Suspendu → invisible (peu importe le niveau).
set local role postgres;
update public.profiles set is_suspended = true
 where id = '33333333-3333-3333-3333-333333333333';
do $$ begin
  if public.pro_est_visible('33333333-3333-3333-3333-333333333333'::uuid, 1) then
    raise exception 'ECHEC : un compte suspendu doit être invisible';
  end if;
end $$;
update public.profiles set is_suspended = false
 where id = '33333333-3333-3333-3333-333333333333';

-- Non rechargé : seuil 5000, wallet vide → invisible même vérifié.
set local role postgres;
update public.app_config set value_int = 5000
 where key = 'pro.visibilite.seuil_recharge_fcfa';
-- Q : compétence validée niveau 1 → règle « vérifié » satisfaite au niveau 1.
update public.pro_competence set niveau_valide = 1
 where provider_id = '33333333-3333-3333-3333-333333333333'
   and competence_code = 'MECANIQUE_MOTO';
do $$ begin
  if public.pro_est_visible('33333333-3333-3333-3333-333333333333'::uuid, 1) then
    raise exception 'ECHEC : un compte non rechargé (seuil 5000) doit être invisible';
  end if;
end $$;

-- La recharge ne produit JAMAIS le badge « vérifié » : avec un solde
-- suffisant, Q redevient visible au niveau 1, mais son état de compte et sa
-- compétence validée restent INTACTS — seul le solde du wallet a changé.
insert into public.wallets (provider_id, balance_fcfa, blocked)
values ('33333333-3333-3333-3333-333333333333', 10000, false)
on conflict (provider_id) do update set balance_fcfa = 10000;
do $$ begin
  if not public.pro_est_visible('33333333-3333-3333-3333-333333333333'::uuid, 1) then
    raise exception 'ECHEC : un compte rechargé (seuil atteint) doit être visible';
  end if;
  -- L'état du compte est inchangé (la recharge ne passe personne à « verifie »).
  if (select etat from public.pro_compte_etat
       where provider_id = '33333333-3333-3333-3333-333333333333'::uuid)
     is distinct from 'contact_confirme' then
    raise exception 'ECHEC : la recharge ne doit pas changer l''état de vérification du compte';
  end if;
  -- Le niveau de compétence validé est inchangé (la recharge ne pose aucun
  -- badge : il vient uniquement de la validation admin).
  if (select niveau_valide from public.pro_competence
       where provider_id = '33333333-3333-3333-3333-333333333333'::uuid
         and competence_code = 'MECANIQUE_MOTO') is distinct from 1 then
    raise exception 'ECHEC : la recharge ne doit pas poser de niveau de compétence validé';
  end if;
  -- Toujours invisible au niveau 2 : compétence validée au niveau 1 seulement
  -- (aucune compétence validée ne couvre une panne de niveau 2).
  if public.pro_est_visible('33333333-3333-3333-3333-333333333333'::uuid, 2) then
    raise exception 'ECHEC : un compte vérifié niveau 1 doit rester invisible au niveau 2';
  end if;
end $$;

rollback;
