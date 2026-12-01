-- ============================================================================
-- MonTotem — TESTS : R7 A+B — États du compte prestataire (machine à états)
-- et confirmation du contact par OTP natif (migrations
-- 20261108000018 + 20261108000019).
--
-- Exécution (après migrations 20261108000005..19) :
--   supabase db query --remote --file supabase/tests/r7_compte_etat_test.sql
--
-- Couverture :
--   T.1  flags et clés R7 par défaut (kill switch 0, valeurs validées) ;
--   T.2  initialisation : tout prestataire possède un état (trigger AFTER
--        INSERT + backfill), JAMAIS « verifie » ; contact confirmé dans
--        auth.users → contact_confirme, sinon inscrit ;
--   T.13 transitions INTERDITES lèvent une exception (trigger machine à
--        états — testé avant tout posage de claims, donc en rôle système) ;
--   T.3  kill switch : pro_confirmer_contact / pro_soumettre_dossier refusés
--        tant que le flag vaut 0 ;
--   T.4  confirmation du contact : canal invalide, requête trop longue,
--        message GÉNÉRIQUE sans contact confirmé (pas d'énumération) ;
--   T.5  inscrit → contact_confirme (OTP natif réussi simulé côté
--        auth.users) : transition posée, historique « prestataire », rejeu
--        idempotent (aucune double ligne) ;
--   T.6  pro_soumettre_dossier : nominal + rejeu idempotent ; refusé à
--        « inscrit » ;
--   T.7  écriture directe refusée (écriture RPC-only) ;
--   T.8  admin : non-admin refusé ; en_verification / verifie nominaux +
--        audit ; transition impossible depuis un état non attendu ;
--   T.9  admin_refuser_compte : motif obligatoire, nominal + audit ;
--   T.10 re-soumission refuse → contact_confirme : délai entre deux (app_config)
--        puis limite de 3 (app_config) ;
--   T.11 admin_reouvrir_dossier : motif obligatoire, audité (la fraude passe
--        par suspendu, pas par refuse) ;
--   T.12 suspension : motif obligatoire, audité ; réactivation : retour
--        DIRECT à « verifie » interdit (seconde validation exigée), cible
--        invalide refusée, nominal via en_verification ;
--   T.14 RLS : l'autre pro ne lit rien, le propriétaire lit le sien, anon
--        sans accès, l'admin lit tout ;
--   T.15 pro_noter_tentative_otp : nominal, renvoi trop rapide, plafond/jour
--        par identifiant, blocage temporaire après essais_max, accès anon ;
--   T.16 pro_inscription_tentative : HASHES uniquement (aucune donnée en
--        clair, HMAC 64 hex), lecture admin seulement, audits admin complets.
-- Tout se joue dans une transaction annulée : AUCUNE donnée persistée.
-- ============================================================================

begin;

-- ── Fixtures (sous le rôle propriétaire, SANS claims : auth.uid() = null,
--    le trigger machine voit le rôle « systeme ») ─────────────────────────────
set local role postgres;
set local search_path = public, extensions;

insert into auth.users (id, email, encrypted_password, phone,
                        phone_confirmed_at, email_confirmed_at)
values ('11111111-1111-1111-1111-111111111111', 'admin-r7@test.local',  'x', '+22990000091', now(),  now()),
       ('22222222-2222-2222-2222-222222222222', 'pro-r7@test.local',    'x', '+22990000092', now(),  null),
       ('33333333-3333-3333-3333-333333333333', 'pro-q-r7@test.local',  'x', '+22990000093', null,   null),
       ('44444444-4444-4444-4444-444444444444', 'pro-e-r7@test.local',  'x', '+22990000095', null,   null);

insert into public.profiles (id, role, phone) values
  ('11111111-1111-1111-1111-111111111111', 'admin',    '+22990000091'),
  ('22222222-2222-2222-2222-222222222222', 'provider', '+22990000092'),
  ('33333333-3333-3333-3333-333333333333', 'provider', '+22990000093'),
  ('44444444-4444-4444-4444-444444444444', 'provider', '+22990000095');

insert into public.providers (id, business_name, metier, provider_kind,
                              latitude, longitude, statut_validation,
                              disponible)
values ('22222222-2222-2222-2222-222222222222', 'Atelier R7 P', 'mecanicien', 'mecanicien',
        6.3703, 2.3912, 'pending', true),
       ('33333333-3333-3333-3333-333333333333', 'Atelier R7 Q', 'mecanicien', 'mecanicien',
        6.3600, 2.4200, 'pending', true),
       ('44444444-4444-4444-4444-444444444444', 'Atelier R7 E', 'mecanicien', 'mecanicien',
        6.3500, 2.4000, 'pending', true);

-- ── T.1 : flags et clés R7 par défaut ───────────────────────────────────────
do $$ begin
  if coalesce((select value_int from public.app_config
                where key = 'pro.onboarding_v2.enabled'), 1) <> 0 then
    raise exception 'ECHEC : le flag pro.onboarding_v2.enabled doit valoir 0 par défaut';
  end if;
  if coalesce((select value_int from public.app_config
                where key = 'pro.onboarding.delai_traitement_h'), 0) <> 72 then
    raise exception 'ECHEC : délai de traitement affiché attendu = 72 h';
  end if;
  if coalesce((select value_int from public.app_config
                where key = 'pro.onboarding.visibilite_declare_niveau_max'), 0) <> 1 then
    raise exception 'ECHEC : visibilité « déclaré » attendue limitée au niveau 1';
  end if;
  if coalesce((select value_int from public.app_config
                where key = 'pro.onboarding.ressoumissions_max'), 0) <> 3 then
    raise exception 'ECHEC : 3 re-soumissions maximum attendues';
  end if;
  if coalesce((select value_int from public.app_config
                where key = 'pro.onboarding.otp.expiration_s'), 0) <> 600 then
    raise exception 'ECHEC : expiration OTP attendue = 600 s';
  end if;
end $$;

-- ── T.2 : initialisation (trigger AFTER INSERT + backfill) ──────────────────
do $$ begin
  -- P : téléphone confirmé → contact_confirme.
  if (select etat from public.pro_compte_etat
       where provider_id = '22222222-2222-2222-2222-222222222222')
     <> 'contact_confirme' then
    raise exception 'ECHEC : P (téléphone confirmé) devrait être contact_confirme';
  end if;
  -- Q et E : aucun contact confirmé → inscrit.
  if (select etat from public.pro_compte_etat
       where provider_id = '33333333-3333-3333-3333-333333333333')
     <> 'inscrit' then
    raise exception 'ECHEC : Q (aucun contact confirmé) devrait être inscrit';
  end if;
  if (select etat from public.pro_compte_etat
       where provider_id = '44444444-4444-4444-4444-444444444444')
     <> 'inscrit' then
    raise exception 'ECHEC : E (aucun contact confirmé) devrait être inscrit';
  end if;
  -- Personne n'est initialisé à « vérifié ».
  if exists (select 1 from public.pro_compte_etat where etat = 'verifie') then
    raise exception 'ECHEC : aucun compte ne doit être initialisé à verifie';
  end if;
  -- L'historique est écrit pour chaque initialisation.
  if (select count(*) from public.pro_compte_etat_histo
       where provider_id = '22222222-2222-2222-2222-222222222222') < 1 then
    raise exception 'ECHEC : ligne d''historique d''initialisation manquante pour P';
  end if;
end $$;

-- ── T.13 : transitions INTERDITES (trigger machine à états, rôle système) ───
-- inscrit → verifie : interdit.
do $$ begin
  begin
    update public.pro_compte_etat set etat = 'verifie'
     where provider_id = '44444444-4444-4444-4444-444444444444';
  exception when others then
    if sqlerrm not like 'Transition d''état non autorisée %' then
      raise exception 'ECHEC : transition interdite attendue (inscrit→verifie), obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : transition inscrit → verifie acceptée';
end $$;

-- verifie → contact_confirme : interdit.
delete from public.pro_compte_etat
 where provider_id = '44444444-4444-4444-4444-444444444444';
insert into public.pro_compte_etat (provider_id, etat)
values ('44444444-4444-4444-4444-444444444444', 'verifie');
do $$ begin
  begin
    update public.pro_compte_etat set etat = 'contact_confirme'
     where provider_id = '44444444-4444-4444-4444-444444444444';
  exception when others then
    if sqlerrm not like 'Transition d''état non autorisée %' then
      raise exception 'ECHEC : transition interdite attendue (verifie→contact_confirme), obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : transition verifie → contact_confirme acceptée';
end $$;
-- E revient à son état initial « inscrit » pour la suite des tests.
delete from public.pro_compte_etat
 where provider_id = '44444444-4444-4444-4444-444444444444';
insert into public.pro_compte_etat (provider_id, etat)
values ('44444444-4444-4444-4444-444444444444', 'inscrit');

-- ── T.3 : kill switch (flag 0) ───────────────────────────────────────────────
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

do $$ begin
  begin
    perform public.pro_confirmer_contact('sms');
  exception when others then
    if sqlerrm <> 'La fonctionnalité est actuellement désactivée' then
      raise exception 'ECHEC : kill switch attendu sur pro_confirmer_contact, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : confirmation acceptée alors que le flag est désactivé';
end $$;

do $$ begin
  begin
    perform public.pro_soumettre_dossier('req-kill-switch');
  exception when others then
    if sqlerrm <> 'La fonctionnalité est actuellement désactivée' then
      raise exception 'ECHEC : kill switch attendu sur pro_soumettre_dossier, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : soumission acceptée alors que le flag est désactivé';
end $$;

-- Activation (fixture, sous le rôle propriétaire).
set local role postgres;
update public.app_config set value_int = 1
where key = 'pro.onboarding_v2.enabled';

-- ── T.4 : confirmation du contact — validations et messages génériques ──────
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
set local "request.jwt.claim.sub" = '33333333-3333-3333-3333-333333333333';

do $$ begin
  begin
    perform public.pro_confirmer_contact('courrier');
  exception when others then
    if sqlerrm <> 'Canal de confirmation invalide (sms, whatsapp, email)' then
      raise exception 'ECHEC : canal invalide attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : canal invalide accepté';
end $$;

do $$ begin
  begin
    perform public.pro_confirmer_contact('email', repeat('x', 121));
  exception when others then
    if sqlerrm <> 'Identifiant de requête trop long (120 caractères maximum)' then
      raise exception 'ECHEC : requête trop longue attendue, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : requête trop longue acceptée';
end $$;

-- Q : aucun contact confirmé dans auth.users → message GÉNÉRIQUE (le message
-- ne doit ni révéler l'existence d'un compte ni le numéro).
do $$ begin
  begin
    perform public.pro_confirmer_contact('sms');
  exception when others then
    if sqlerrm <> 'Contact non confirmé. Demandez un nouveau code.' then
      raise exception 'ECHEC : message générique attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : confirmation acceptée sans contact confirmé';
end $$;

-- ── T.5 : inscrit → contact_confirme (OTP natif réussi, simulé) ─────────────
set local role postgres;
update auth.users set email_confirmed_at = now()
where id = '33333333-3333-3333-3333-333333333333';

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
set local "request.jwt.claim.sub" = '33333333-3333-3333-3333-333333333333';

do $$ begin
  declare v text;
  begin
    v := public.pro_confirmer_contact('email', 'req-q-confirm-1');
    if v <> 'contact_confirme' then
      raise exception 'ECHEC : état attendu contact_confirme, obtenu %', v;
    end if;
  end;
end $$;

-- Historique « prestataire » + rejeu idempotent (même client_request_id).
set local role postgres;
do $$ begin
  if (select count(*) from public.pro_compte_etat_histo
       where provider_id = '33333333-3333-3333-3333-333333333333'
         and ancien_etat = 'inscrit'
         and nouveau_etat = 'contact_confirme'
         and acteur_role = 'prestataire') <> 1 then
    raise exception 'ECHEC : historique de la confirmation manquant ou double';
  end if;
end $$;

set local role authenticated;
do $$ begin
  declare v text;
  begin
    v := public.pro_confirmer_contact('email', 'req-q-confirm-1');
    if v <> 'contact_confirme' then
      raise exception 'ECHEC : rejeu attendu contact_confirme, obtenu %', v;
    end if;
  end;
end $$;

set local role postgres;
do $$ begin
  if (select count(*) from public.pro_compte_etat_histo
       where provider_id = '33333333-3333-3333-3333-333333333333'
         and ancien_etat = 'inscrit'
         and nouveau_etat = 'contact_confirme') <> 1 then
    raise exception 'ECHEC : le rejeu a écrit une deuxième transition';
  end if;
end $$;

-- ── T.6 : pro_soumettre_dossier ──────────────────────────────────────────────
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
set local "request.jwt.claim.sub" = '33333333-3333-3333-3333-333333333333';

do $$ begin
  declare v text;
  begin
    v := public.pro_soumettre_dossier('req-q-dossier-1');
    if v <> 'dossier_soumis' then
      raise exception 'ECHEC : dossier_soumis attendu, obtenu %', v;
    end if;
  end;
end $$;

do $$ begin
  declare v text;
  begin
    v := public.pro_soumettre_dossier('req-q-dossier-1');
    if v <> 'dossier_soumis' then
      raise exception 'ECHEC : rejeu attendu dossier_soumis, obtenu %', v;
    end if;
  end;
end $$;

set local role postgres;
do $$ begin
  if (select count(*) from public.pro_compte_etat_histo
       where provider_id = '33333333-3333-3333-3333-333333333333'
         and ancien_etat = 'contact_confirme'
         and nouveau_etat = 'dossier_soumis') <> 1 then
    raise exception 'ECHEC : rejeu de soumission = double transition';
  end if;
  if (select maj_par from public.pro_compte_etat
       where provider_id = '33333333-3333-3333-3333-333333333333')
     <> '33333333-3333-3333-3333-333333333333' then
    raise exception 'ECHEC : maj_par devrait être le prestataire';
  end if;
end $$;

-- Un prestataire à « inscrit » est refusé (E n'a pas confirmé son contact).
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "44444444-4444-4444-4444-444444444444"}';
set local "request.jwt.claim.sub" = '44444444-4444-4444-4444-444444444444';

do $$ begin
  begin
    perform public.pro_soumettre_dossier('req-e-dossier-0');
  exception when others then
    if sqlerrm <> 'Confirmez d''abord votre contact (email ou téléphone)' then
      raise exception 'ECHEC : refus attendu à « inscrit », obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : soumission acceptée à « inscrit »';
end $$;

-- ── T.7 : écriture directe refusée (écriture RPC-only) ──────────────────────
do $$ begin
  begin
    update public.pro_compte_etat set etat = 'verifie'
     where provider_id = '22222222-2222-2222-2222-222222222222';
  exception when insufficient_privilege then
    return;
  end;
  raise exception 'ECHEC : écriture directe acceptée sur pro_compte_etat';
end $$;

-- ── T.8 : RPC admin — permission, nominaux, audit ────────────────────────────
-- Non-admin refusé (P n'est pas admin).
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

do $$ begin
  begin
    perform public.admin_passer_en_verification(
      '33333333-3333-3333-3333-333333333333');
  exception when others then
    if sqlerrm <> 'Réservé aux administrateurs' then
      raise exception 'ECHEC : refus non-admin attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : RPC admin acceptée pour un non-admin';
end $$;

-- L'admin est marqué comme tel (is_admin() lit profiles.role).
set local role postgres;
update public.profiles set role = 'admin'
where id = '11111111-1111-1111-1111-111111111111';

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';

do $$ begin
  declare v text;
  begin
    v := public.admin_passer_en_verification(
      '33333333-3333-3333-3333-333333333333');
    if v <> 'en_verification' then
      raise exception 'ECHEC : en_verification attendu, obtenu %', v;
    end if;
    v := public.admin_verifier_compte('33333333-3333-3333-3333-333333333333',
                                      'Dossier complet et conforme');
    if v <> 'verifie' then
      raise exception 'ECHEC : verifie attendu, obtenu %', v;
    end if;
  end;
end $$;

-- Transition impossible depuis un état non attendu (Q est à « verifie »).
do $$ begin
  begin
    perform public.admin_passer_en_verification(
      '33333333-3333-3333-3333-333333333333');
  exception when others then
    if sqlerrm not like 'Transition impossible depuis l''état actuel du dossier %' then
      raise exception 'ECHEC : transition impossible attendue, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : transition acceptée depuis un état non attendu';
end $$;

set local role postgres;
do $$ begin
  if (select count(*) from public.admin_audit_log
       where action = 'admin_passer_en_verification'
         and cible = '33333333-3333-3333-3333-333333333333') < 1 then
    raise exception 'ECHEC : audit admin_passer_en_verification manquant';
  end if;
  if (select count(*) from public.admin_audit_log
       where action = 'admin_verifier_compte'
         and cible = '33333333-3333-3333-3333-333333333333') < 1 then
    raise exception 'ECHEC : audit admin_verifier_compte manquant';
  end if;
end $$;

-- ── Préparation de E : contact confirmé puis dossier soumis, mis en
--    vérification (E servira aux tests refus / re-soumission / suspension) ──
set local role postgres;
update auth.users set phone_confirmed_at = now()
where id = '44444444-4444-4444-4444-444444444444';

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "44444444-4444-4444-4444-444444444444"}';
set local "request.jwt.claim.sub" = '44444444-4444-4444-4444-444444444444';

do $$ begin
  declare v text;
  begin
    v := public.pro_confirmer_contact('sms', 'req-e-confirm-1');
    if v <> 'contact_confirme' then
      raise exception 'ECHEC : contact_confirme attendu pour E, obtenu %', v;
    end if;
    v := public.pro_soumettre_dossier('req-e-dossier-1');
    if v <> 'dossier_soumis' then
      raise exception 'ECHEC : dossier_soumis attendu pour E, obtenu %', v;
    end if;
  end;
end $$;

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';

do $$ begin
  declare v text;
  begin
    v := public.admin_passer_en_verification(
      '44444444-4444-4444-4444-444444444444');
    if v <> 'en_verification' then
      raise exception 'ECHEC : en_verification attendu pour E, obtenu %', v;
    end if;
  end;
end $$;

-- ── T.9 : admin_refuser_compte — motif obligatoire, nominal, audit ──────────
do $$ begin
  begin
    perform public.admin_refuser_compte(
      '44444444-4444-4444-4444-444444444444', '   ');
  exception when others then
    if sqlerrm <> 'Un motif de refus est obligatoire' then
      raise exception 'ECHEC : motif obligatoire attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : refus sans motif accepté';
end $$;

do $$ begin
  declare v text;
  begin
    v := public.admin_refuser_compte(
      '44444444-4444-4444-4444-444444444444',
      'Justificatif d''identité illisible');
    if v <> 'refuse' then
      raise exception 'ECHEC : refuse attendu, obtenu %', v;
    end if;
  end;
end $$;

set local role postgres;
do $$ begin
  if (select count(*) from public.pro_compte_etat_histo
       where provider_id = '44444444-4444-4444-4444-444444444444'
         and nouveau_etat = 'refuse'
         and motif = 'Justificatif d''identité illisible') <> 1 then
    raise exception 'ECHEC : historique du refus (avec motif) manquant';
  end if;
end $$;

-- ── T.10 : re-soumission refuse → contact_confirme (délai + limite) ─────────
-- Cycle complet : ressoumettre (admin) → soumettre (prestataire) →
-- en_verification + refuse (admin). Le délai est neutralisé pour les deux
-- premiers cycles (app_config, valeur remise après).
set local role postgres;
update public.app_config set value_int = 0
where key = 'pro.onboarding.ressoumission_delai_jours';

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';

do $$ begin
  declare v text;
  begin
    v := public.admin_ressoumettre_apres_refus(
      '44444444-4444-4444-4444-444444444444', 'Dossier corrigé (1)');
    if v <> 'contact_confirme' then
      raise exception 'ECHEC : re-soumission 1 attendue, obtenu %', v;
    end if;
  end;
end $$;

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "44444444-4444-4444-4444-444444444444"}';
set local "request.jwt.claim.sub" = '44444444-4444-4444-4444-444444444444';
do $$ begin
  declare v text;
  begin
    v := public.pro_soumettre_dossier('req-e-dossier-2');
    if v <> 'dossier_soumis' then
      raise exception 'ECHEC : soumission cycle 1 attendue, obtenu %', v;
    end if;
  end;
end $$;

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';
do $$ begin
  declare v text;
  begin
    v := public.admin_passer_en_verification('44444444-4444-4444-4444-444444444444');
    v := public.admin_refuser_compte('44444444-4444-4444-4444-444444444444',
                                     'Toujours incomplet (1)');
    if v <> 'refuse' then
      raise exception 'ECHEC : refuse cycle 1 attendu, obtenu %', v;
    end if;
    -- Cycle 2.
    v := public.admin_ressoumettre_apres_refus(
      '44444444-4444-4444-4444-444444444444', 'Dossier corrigé (2)');
    if v <> 'contact_confirme' then
      raise exception 'ECHEC : re-soumission 2 attendue, obtenu %', v;
    end if;
  end;
end $$;

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "44444444-4444-4444-4444-444444444444"}';
set local "request.jwt.claim.sub" = '44444444-4444-4444-4444-444444444444';
do $$ begin
  declare v text;
  begin
    v := public.pro_soumettre_dossier('req-e-dossier-3');
    if v <> 'dossier_soumis' then
      raise exception 'ECHEC : soumission cycle 2 attendue, obtenu %', v;
    end if;
  end;
end $$;

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';
do $$ begin
  declare v text;
  begin
    v := public.admin_passer_en_verification('44444444-4444-4444-4444-444444444444');
    v := public.admin_refuser_compte('44444444-4444-4444-4444-444444444444',
                                     'Toujours incomplet (2)');
  end;
end $$;

-- Délai non écoulé entre deux re-soumissions : refusé.
set local role postgres;
update public.app_config set value_int = 7
where key = 'pro.onboarding.ressoumission_delai_jours';

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';

do $$ begin
  begin
    perform public.admin_ressoumettre_apres_refus(
      '44444444-4444-4444-4444-444444444444', 'Trop tôt');
  exception when others then
    if sqlerrm not like 'Veuillez patienter %' then
      raise exception 'ECHEC : délai entre re-soumissions attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : délai entre re-soumissions non appliqué';
end $$;

-- Délai remis à 0 : la 3e re-soumission passe ; la 4e est refusée (limite 3).
set local role postgres;
update public.app_config set value_int = 0
where key = 'pro.onboarding.ressoumission_delai_jours';

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';

do $$ begin
  declare v text;
  begin
    v := public.admin_ressoumettre_apres_refus(
      '44444444-4444-4444-4444-444444444444', 'Dossier corrigé (3)');
    if v <> 'contact_confirme' then
      raise exception 'ECHEC : re-soumission 3 attendue, obtenu %', v;
    end if;
  end;
end $$;

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "44444444-4444-4444-4444-444444444444"}';
set local "request.jwt.claim.sub" = '44444444-4444-4444-4444-444444444444';
do $$ begin
  declare v text;
  begin
    v := public.pro_soumettre_dossier('req-e-dossier-4');
    if v <> 'dossier_soumis' then
      raise exception 'ECHEC : soumission cycle 3 attendue, obtenu %', v;
    end if;
  end;
end $$;

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';
do $$ begin
  declare v text;
  begin
    v := public.admin_passer_en_verification('44444444-4444-4444-4444-444444444444');
    v := public.admin_refuser_compte('44444444-4444-4444-4444-444444444444',
                                     'Toujours incomplet (3)');
  end;
end $$;

do $$ begin
  begin
    perform public.admin_ressoumettre_apres_refus(
      '44444444-4444-4444-4444-444444444444', 'Encore une');
  exception when others then
    if sqlerrm <> 'Nombre maximum de re-soumissions atteint (3)' then
      raise exception 'ECHEC : limite de re-soumissions attendue, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : limite de re-soumissions non appliquée';
end $$;

-- ── T.11 : admin_reouvrir_dossier — motif obligatoire, audité ────────────────
do $$ begin
  begin
    perform public.admin_reouvrir_dossier(
      '44444444-4444-4444-4444-444444444444', null);
  exception when others then
    if sqlerrm <> 'Un motif est obligatoire pour rouvrir un dossier refusé' then
      raise exception 'ECHEC : motif obligatoire attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : réouverture sans motif acceptée';
end $$;

set local role postgres;
do $$ begin
  if (select count(*) from public.admin_audit_log
       where action = 'admin_reouvrir_dossier') < 1 then
    raise exception 'ECHEC : audit admin_reouvrir_dossier manquant';
  end if;
  if (select count(*) from public.admin_audit_log
       where action = 'admin_ressoumettre_apres_refus') < 3 then
    raise exception 'ECHEC : audits admin_ressoumettre_apres_refus manquants';
  end if;
end $$;

-- ── T.12 : suspension et réactivation ────────────────────────────────────────
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';

-- Motif obligatoire.
do $$ begin
  begin
    perform public.admin_suspendre_compte(
      '44444444-4444-4444-4444-444444444444', null);
  exception when others then
    if sqlerrm <> 'Un motif de suspension est obligatoire' then
      raise exception 'ECHEC : motif de suspension attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : suspension sans motif acceptée';
end $$;

-- Nominal : refuse → suspendu (depuis tout état), audité.
do $$ begin
  declare v text;
  begin
    v := public.admin_suspendre_compte(
      '44444444-4444-4444-4444-444444444444', 'Activité frauduleuse signalée');
    if v <> 'suspendu' then
      raise exception 'ECHEC : suspendu attendu, obtenu %', v;
    end if;
  end;
end $$;

-- Retour DIRECT à « verifie » interdit (seconde validation exigée).
do $$ begin
  begin
    perform public.admin_reactiver_compte(
      '44444444-4444-4444-4444-444444444444', 'verifie', 'Réactivation');
  exception when others then
    if sqlerrm not like 'Pour revenir à « vérifié », repassez par la vérification%' then
      raise exception 'ECHEC : seconde validation exigée, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : retour direct à verifie accepté';
end $$;

-- État cible invalide refusé.
do $$ begin
  begin
    perform public.admin_reactiver_compte(
      '44444444-4444-4444-4444-444444444444', 'perdu', 'Réactivation');
  exception when others then
    if sqlerrm <> 'État cible invalide' then
      raise exception 'ECHEC : état cible invalide attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : état cible invalide accepté';
end $$;

-- Nominal : réactivation vers en_verification puis seconde validation.
do $$ begin
  declare v text;
  begin
    v := public.admin_reactiver_compte(
      '44444444-4444-4444-4444-444444444444', 'en_verification',
      'Dossier réexaminé et complet');
    if v <> 'en_verification' then
      raise exception 'ECHEC : en_verification attendu, obtenu %', v;
    end if;
    v := public.admin_verifier_compte(
      '44444444-4444-4444-4444-444444444444', 'Seconde validation');
    if v <> 'verifie' then
      raise exception 'ECHEC : verifie attendu après seconde validation, obtenu %', v;
    end if;
  end;
end $$;

set local role postgres;
do $$ begin
  if (select count(*) from public.pro_compte_etat_histo
       where provider_id = '44444444-4444-4444-4444-444444444444'
         and nouveau_etat = 'suspendu'
         and motif = 'Activité frauduleuse signalée') <> 1 then
    raise exception 'ECHEC : historique de suspension manquant';
  end if;
  if (select count(*) from public.admin_audit_log
       where action in ('admin_suspendre_compte', 'admin_reactiver_compte')
         and cible = '44444444-4444-4444-4444-444444444444') < 2 then
    raise exception 'ECHEC : audits suspension/réactivation manquants';
  end if;
end $$;

-- ── T.14 : RLS — lectures ────────────────────────────────────────────────────
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

do $$ begin
  -- P lit SON état.
  if (select count(*) from public.pro_compte_etat
       where provider_id = '22222222-2222-2222-2222-222222222222') <> 1 then
    raise exception 'ECHEC : P doit lire son propre état';
  end if;
  -- P ne lit PAS l'état de Q.
  if (select count(*) from public.pro_compte_etat
       where provider_id = '33333333-3333-3333-3333-333333333333') <> 0 then
    raise exception 'ECHEC : P ne doit pas lire l''état de Q';
  end if;
  -- P ne lit PAS l'historique de Q.
  if (select count(*) from public.pro_compte_etat_histo
       where provider_id = '33333333-3333-3333-3333-333333333333') <> 0 then
    raise exception 'ECHEC : P ne doit pas lire l''historique de Q';
  end if;
end $$;

-- anon : aucun accès (grants révoqués).
set local role anon;
do $$ begin
  begin
    perform (select count(*) from public.pro_compte_etat);
  exception when insufficient_privilege then
    return;
  end;
  raise exception 'ECHEC : anon accède à pro_compte_etat';
end $$;

-- L'admin lit tout.
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';
do $$ begin
  if (select count(*) from public.pro_compte_etat) < 2 then
    raise exception 'ECHEC : l''admin doit lire tous les états';
  end if;
end $$;

-- ── T.15 : pro_noter_tentative_otp — anti-abus ───────────────────────────────
-- Un prestataire (P) note l'envoi d'un code : nominal.
do $$ begin
  begin
    if not public.pro_noter_tentative_otp('+229 97 00 00 92', 'envoi', 'sms',
                                          'succes', 'appareil-p-1') then
      raise exception 'ECHEC : envoi attendu autorisé';
    end if;
  end;
end $$;

-- Renvoi trop rapide (délai 60 s par défaut) : refusé, message générique.
do $$ begin
  begin
    perform public.pro_noter_tentative_otp('+22997000092', 'envoi', 'sms',
                                           'succes', 'appareil-p-1');
  exception when others then
    if sqlerrm <> 'Patientez un instant avant de demander un nouveau code.' then
      raise exception 'ECHEC : délai de renvoi attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : renvoi immédiat accepté';
end $$;

-- Plafond / jour par identifiant : renvoi neutralisé, plafond = 1 → le 2e
-- envoi du jour pour un même identifiant est refusé.
set local role postgres;
update public.app_config set value_int = 0
where key = 'pro.onboarding.otp.renvoi_delai_s';
update public.app_config set value_int = 1
where key = 'pro.onboarding.otp.plafond_jour_identifiant';

set local role authenticated;
do $$ begin
  begin
    perform public.pro_noter_tentative_otp('+22998000001', 'envoi', 'sms',
                                           'succes', 'appareil-x-1');
  end;
end $$;
do $$ begin
  begin
    perform public.pro_noter_tentative_otp('+22998000001', 'envoi', 'sms',
                                           'succes', 'appareil-x-1');
  exception when others then
    if sqlerrm <> 'Trop de tentatives aujourd''hui. Réessayez demain.' then
      raise exception 'ECHEC : plafond/jour par identifiant attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : plafond/jour par identifiant non appliqué';
end $$;

-- Blocage temporaire : essais_max = 2 → après 2 échecs de vérification,
-- toute nouvelle demande pour cet identifiant est bloquée.
set local role postgres;
update public.app_config set value_int = 2
where key = 'pro.onboarding.otp.essais_max';

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
set local "request.jwt.claim.sub" = '33333333-3333-3333-3333-333333333333';

do $$ begin
  declare i int;
  begin
    for i in 1..2 loop
      perform public.pro_noter_tentative_otp('+22997000093', 'verification',
                                             'sms', 'echec', 'appareil-q-1');
    end loop;
  end;
end $$;

do $$ begin
  begin
    perform public.pro_noter_tentative_otp('+22997000093', 'envoi', 'sms',
                                           'succes', 'appareil-q-1');
  exception when others then
    if sqlerrm <> 'Trop de tentatives. Réessayez plus tard.' then
      raise exception 'ECHEC : blocage temporaire attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : blocage temporaire non appliqué';
end $$;

-- anon peut noter une tentative (flux d'inscription pré-authentification).
set local role anon;
do $$ begin
  begin
    perform public.pro_noter_tentative_otp('+22997000099', 'envoi', 'sms',
                                           'succes', 'appareil-anon-1');
  end;
end $$;

-- ── T.16 : hashes uniquement — aucune donnée en clair ───────────────────────
set local role postgres;
do $$ begin
  if exists (select 1 from public.pro_inscription_tentative
              where identifiant_hash like '%229%'
                 or identifiant_hash like '%test.local%'
                 or coalesce(appareil_hash, '') like '%appareil%') then
    raise exception 'ECHEC : donnée en clair trouvée dans pro_inscription_tentative';
  end if;
  -- Les hashes sont bien des HMAC hexadécimaux de 64 caractères.
  if exists (select 1 from public.pro_inscription_tentative
              where length(identifiant_hash) <> 64
                 or identifiant_hash !~ '^[0-9a-f]+$') then
    raise exception 'ECHEC : identifiant_hash invalide (64 hex attendus)';
  end if;
end $$;

-- Lecture réservée à l'admin.
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';
do $$ begin
  begin
    perform (select count(*) from public.pro_inscription_tentative);
  exception when insufficient_privilege then
    return;
  end;
  raise exception 'ECHEC : un non-admin lit pro_inscription_tentative';
end $$;

-- Toutes les actions admin de la machine à états sont auditées.
set local role postgres;
do $$ begin
  if (select count(*) from public.admin_audit_log
       where action in ('admin_passer_en_verification', 'admin_verifier_compte',
                        'admin_refuser_compte', 'admin_suspendre_compte',
                        'admin_reactiver_compte', 'admin_reouvrir_dossier',
                        'admin_ressoumettre_apres_refus')) < 7 then
    raise exception 'ECHEC : toutes les actions admin doivent être auditées';
  end if;
end $$;

rollback;
