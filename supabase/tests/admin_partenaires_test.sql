-- ============================================================================
-- MonTotem — TESTS PHASE R5 : poste « Responsable Partenaires » (flavor admin).
--
-- Exécution (après migrations R2 20261108000005/06, R5 20261108000008) :
--   supabase db query --remote --file supabase/tests/admin_partenaires_test.sql
--
-- Couverture (spec R5 point 5) :
--   R5.1 un NON-ADMIN est refusé sur les RPC du poste (4 nouvelles + R2) et
--        RIEN n'est audité en son nom ;
--   R5.2 admin_file_documents : file + filtres métier / type / ancienneté,
--        JAMAIS de fichier_path exposé ;
--   R5.3 valider un document + audit ; fixer le niveau d'une compétence (1-3)
--        + audit ; valider un métier déclaré + audit ;
--   R5.4 accepter une proposition → entrée créée dans le référentiel + audit ;
--   R5.5 accepter un doublon de code → refusé (inviter à fusionner) ;
--   R5.6 fusionner → statut 'fusionnee' + fusion_dans + audit.
-- Tout se joue dans une transaction annulée : AUCUNE donnée persistée.
-- ============================================================================

begin;

-- ── Fixtures (sous le rôle propriétaire : contourne RLS et grants) ──────────
set local role postgres;
set local search_path = public, extensions;

insert into auth.users (id, email, encrypted_password) values
  ('11111111-1111-1111-1111-111111111111', 'admin-partenaires@test.local', 'x'),
  ('22222222-2222-2222-2222-222222222222', 'pro-soudeur@test.local', 'x'),
  ('33333333-3333-3333-3333-333333333333', 'autre-pro@test.local', 'x');

insert into public.profiles (id, role, phone) values
  ('11111111-1111-1111-1111-111111111111', 'admin', '+22990000061'),
  ('22222222-2222-2222-2222-222222222222', 'provider', '+22990000062'),
  ('33333333-3333-3333-3333-333333333333', 'provider', '+22990000063');

insert into public.providers (id, business_name, metier, provider_kind,
                              latitude, longitude, statut_validation,
                              disponible)
values ('22222222-2222-2222-2222-222222222222', 'Atelier Soudeur Test', 'mecanicien', 'mecanicien',
        6.3703, 2.3912, 'approved', true);

-- Entrées de référentiel dédiées au test (cibles existantes).
insert into public.metier (code, libelle, actif)
values ('soudeur_tg', 'Soudeur TG', true)
on conflict (code) do nothing;

insert into public.justificatif_type (code, libelle, actif)
values ('cqm_tg', 'CQM test TG', true)
on conflict (code) do nothing;

-- Le pro a déclaré un métier, une compétence, et soumis une pièce.
insert into public.pro_metier (provider_id, metier_code, statut)
values ('22222222-2222-2222-2222-222222222222', 'soudeur_tg', 'declare');

insert into public.pro_competence (provider_id, competence_code,
                                   niveau_declare, source)
values ('22222222-2222-2222-2222-222222222222', 'ELEC_AUTO', 2, 'attestation');

insert into public.pro_document (id, provider_id, type_code, fichier_path,
                                 mime, taille, statut, client_request_id)
values ('44444444-4444-4444-4444-444444444444', '22222222-2222-2222-2222-222222222222', 'cqm_tg',
        '22222222-2222-2222-2222-222222222222/cqm_tg.pdf',
        'image/jpeg', 120000, 'soumis', 'req-tg-1');

insert into public.proposition_referentiel (id, type, libelle, description,
                                            propose_par)
values ('55555555-5555-5555-5555-555555555555', 'metier', 'Soudeur aluminium',
        'Réparation de carrosserie aluminium', '22222222-2222-2222-2222-222222222222');

insert into public.proposition_referentiel (id, type, libelle, description,
                                            propose_par)
values ('66666666-6666-6666-6666-666666666666', 'metier', 'Soudeur TG',
        'Doublon volontaire pour la fusion', '22222222-2222-2222-2222-222222222222');

-- ── R5.1 : un NON-ADMIN est refusé sur TOUT, et rien n'est audité ───────────
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

do $$ begin
  begin
    perform public.admin_file_documents();
  exception when others then
    -- R7 (m23) : admin_file_documents est un wrapper derrière
    -- admin_peut_partenaires(), message « Réservé aux vérificateurs
    -- partenaires » (cohérent avec m21 ; les autres RPC du poste restent
    -- « Réservé aux administrateurs »).
    if sqlerrm <> 'Réservé aux vérificateurs partenaires' then
      raise exception 'ECHEC : refus attendu pour non-admin (file), obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : un non-admin a lu la file des pièces';
end $$;

do $$ begin
  begin
    perform public.admin_valider_metier(
      '22222222-2222-2222-2222-222222222222'::uuid, 'soudeur_tg', 'valide');
  exception when others then
    if sqlerrm <> 'Réservé aux administrateurs' then
      raise exception 'ECHEC : refus attendu pour non-admin (métier), obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : un non-admin a validé un métier';
end $$;

do $$ begin
  begin
    perform public.admin_accepter_proposition(
      '55555555-5555-5555-5555-555555555555'::uuid);
  exception when others then
    if sqlerrm <> 'Réservé aux administrateurs' then
      raise exception
        'ECHEC : refus attendu pour non-admin (accepter), obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : un non-admin a accepté une proposition';
end $$;

do $$ begin
  begin
    perform public.admin_fusionner_proposition(
      '55555555-5555-5555-5555-555555555555'::uuid, 'soudeur_tg');
  exception when others then
    if sqlerrm <> 'Réservé aux administrateurs' then
      raise exception
        'ECHEC : refus attendu pour non-admin (fusionner), obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : un non-admin a fusionné une proposition';
end $$;

do $$ begin
  begin
    perform public.admin_valider_document(
      '44444444-4444-4444-4444-444444444444'::uuid, 'valide');
  exception when others then
    if sqlerrm <> 'Réservé aux administrateurs' then
      raise exception
        'ECHEC : refus attendu pour non-admin (document), obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : un non-admin a validé un document';
end $$;

-- Aucun refus ne doit laisser de trace d'audit au nom du non-admin.
set local role postgres;
do $$ begin
  if exists (select 1 from public.admin_audit_log
             where admin_id = '22222222-2222-2222-2222-222222222222'::uuid) then
    raise exception 'ECHEC : des actions ont été auditées pour un non-admin';
  end if;
end $$;

-- ── R5.2 : admin — file des pièces + filtres, JAMAIS de fichier_path ────────
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';

do $$
declare n int; v_nom text; v_metiers text;
begin
  -- min() n'existe pas pour jsonb : comparaison via la forme texte canonique
  -- (la file attendue ne compte qu'une ligne, donc l'agrégat est sans ambiguïté).
  select count(*), min(nom), min(metiers::text) into n, v_nom, v_metiers
    from public.admin_file_documents();
  if n <> 1 or v_nom is distinct from 'Atelier Soudeur Test'
     or v_metiers is distinct from '["soudeur_tg"]' then
    raise exception
      'ECHEC : file attendue 1 ligne (Atelier Soudeur Test), obtenu % | % | %',
      n, v_nom, v_metiers;
  end if;

  -- Filtre par métier déclaré du pro.
  select count(*) into n from public.admin_file_documents('a_verifier', 'soudeur_tg');
  if n <> 1 then
    raise exception 'ECHEC : filtre métier soudeur_tg attendu 1, obtenu %', n;
  end if;
  select count(*) into n from public.admin_file_documents('a_verifier', 'zemidjan');
  if n <> 0 then
    raise exception 'ECHEC : filtre métier zemidjan attendu 0, obtenu %', n;
  end if;

  -- Filtre par type de justificatif.
  select count(*) into n from public.admin_file_documents('a_verifier', null, 'cqm_tg');
  if n <> 1 then
    raise exception 'ECHEC : filtre type cqm_tg attendu 1, obtenu %', n;
  end if;
  select count(*) into n from public.admin_file_documents('a_verifier', null, 'autre');
  if n <> 0 then
    raise exception 'ECHEC : filtre type autre attendu 0, obtenu %', n;
  end if;

  -- Filtre d'ancienneté : la pièce vient d'être soumise (0 jour).
  select count(*) into n from public.admin_file_documents('a_verifier', null, null, 30);
  if n <> 0 then
    raise exception 'ECHEC : filtre ancienneté 30 j attendu 0, obtenu %', n;
  end if;

  -- JAMAIS de fichier_path dans la file (ouverture par admin_ouvrir_document).
  begin
    perform fichier_path from public.admin_file_documents();
  exception when undefined_column then
    return;
  end;
  raise exception 'ECHEC : admin_file_documents expose fichier_path';
end $$;

-- ── R5.3a : valider le document + audit ─────────────────────────────────────
select public.admin_valider_document(
  '44444444-4444-4444-4444-444444444444'::uuid, 'valide', null,
  now() + interval '365 days');

set local role postgres;
do $$
declare r record;
begin
  select statut, verifie_par, expire_le into r from public.pro_document
   where id = '44444444-4444-4444-4444-444444444444'::uuid;
  if r.statut <> 'valide' or r.verifie_par is distinct from
       '11111111-1111-1111-1111-111111111111'::uuid or r.expire_le is null then
    raise exception 'ECHEC : document non validé (% | % | %)', r.statut,
      r.verifie_par, r.expire_le;
  end if;
  if not exists (select 1 from public.admin_audit_log
                 where action = 'admin_valider_document'
                   and admin_id = '11111111-1111-1111-1111-111111111111'::uuid
                   and cible = '44444444-4444-4444-4444-444444444444') then
    raise exception 'ECHEC : validation de document non auditée';
  end if;
end $$;

-- ── R5.3b : fixer le niveau d'une compétence (1-3) + audit ──────────────────
select public.admin_valider_competence(
  '22222222-2222-2222-2222-222222222222'::uuid,  'ELEC_AUTO', 2::smallint);

do $$ begin
  begin
    perform public.admin_valider_competence(
      '22222222-2222-2222-2222-222222222222'::uuid,  'ELEC_AUTO', 4::smallint);
  exception when others then
    if sqlerrm <> 'Niveau invalide (attendu 1, 2 ou 3)' then
      raise exception 'ECHEC : niveau 4 attendu invalide, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : un niveau 4 a été accepté';
end $$;

set local role postgres;
do $$
declare v_niveau smallint;
begin
  select niveau_valide into v_niveau from public.pro_competence
   where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
     and competence_code = 'ELEC_AUTO';
  if v_niveau <> 2 then
    raise exception 'ECHEC : niveau validé attendu 2, obtenu %', v_niveau;
  end if;
  if not exists (select 1 from public.admin_audit_log
                 where action = 'admin_valider_competence'
                   and admin_id = '11111111-1111-1111-1111-111111111111'::uuid
                   and cible = 'ELEC_AUTO') then
    raise exception 'ECHEC : validation de compétence non auditée';
  end if;
end $$;

-- ── R5.3c : valider le métier déclaré + audit ───────────────────────────────
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';

select public.admin_valider_metier(
  '22222222-2222-2222-2222-222222222222'::uuid, 'soudeur_tg', 'valide', null);

set local role postgres;
do $$
declare v_statut text;
begin
  select statut into v_statut from public.pro_metier
   where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
     and metier_code = 'soudeur_tg';
  if v_statut <> 'valide' then
    raise exception 'ECHEC : métier attendu valide, obtenu %', v_statut;
  end if;
  if not exists (select 1 from public.admin_audit_log
                 where action = 'admin_valider_metier'
                   and admin_id = '11111111-1111-1111-1111-111111111111'::uuid
                   and cible = 'soudeur_tg') then
    raise exception 'ECHEC : validation de métier non auditée';
  end if;
end $$;

-- ── R5.4 : accepter une proposition → entrée créée + audit ──────────────────
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';

do $$
declare v_cree text;
begin
  v_cree := public.admin_accepter_proposition(
    '55555555-5555-5555-5555-555555555555'::uuid);
  if v_cree <> 'metier:soudeur_aluminium' then
    raise exception 'ECHEC : création attendue metier:soudeur_aluminium, obtenu %',
      v_cree;
  end if;
end $$;

set local role postgres;
do $$
declare v_source text; v_statut text;
begin
  select source into v_source from public.metier where code = 'soudeur_aluminium';
  if v_source is distinct from
       'proposition:55555555-5555-5555-5555-555555555555' then
    raise exception 'ECHEC : métier créé sans traçabilité source (%)', v_source;
  end if;
  select statut into v_statut from public.proposition_referentiel
   where id = '55555555-5555-5555-5555-555555555555'::uuid;
  if v_statut <> 'acceptee' then
    raise exception 'ECHEC : proposition attendue acceptee, obtenu %', v_statut;
  end if;
  if not exists (select 1 from public.admin_audit_log
                 where action = 'admin_accepter_proposition'
                   and admin_id = '11111111-1111-1111-1111-111111111111'::uuid
                   and cible = '55555555-5555-5555-5555-555555555555') then
    raise exception 'ECHEC : acceptation de proposition non auditée';
  end if;
end $$;

-- ── R5.5 : accepter un DOUBLON de code → refusé (fusionner à la place) ──────
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';

do $$ begin
  begin
    -- « Soudeur TG » → code soudeur_tg déjà présent dans le référentiel.
    perform public.admin_accepter_proposition(
      '66666666-6666-6666-6666-666666666666'::uuid);
  exception when others then
    if sqlerrm not like 'Un métier avec ce code existe déjà%' then
      raise exception 'ECHEC : doublon de code attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : un doublon de référentiel a été créé';
end $$;

set local role postgres;
do $$ begin
  if (select statut from public.proposition_referentiel
      where id = '66666666-6666-6666-6666-666666666666'::uuid)
       <> 'en_attente' then
    raise exception 'ECHEC : un doublon refusé ne doit pas changer de statut';
  end if;
end $$;

-- ── R5.6 : fusionner → statut 'fusionnee' + fusion_dans + audit ─────────────
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';

do $$
declare v_cible text;
begin
  -- La casse de la cible est normalisée côté serveur.
  v_cible := public.admin_fusionner_proposition(
    '66666666-6666-6666-6666-666666666666'::uuid, 'Soudeur_TG');
  if v_cible <> 'metier:soudeur_tg' then
    raise exception 'ECHEC : fusion attendue metier:soudeur_tg, obtenu %', v_cible;
  end if;
end $$;

set local role postgres;
do $$
declare v_statut text; v_fusion text;
begin
  select statut, fusion_dans into v_statut, v_fusion
    from public.proposition_referentiel
   where id = '66666666-6666-6666-6666-666666666666'::uuid;
  if v_statut <> 'fusionnee' or v_fusion <> 'metier:soudeur_tg' then
    raise exception 'ECHEC : fusion attendue (fusionnee | metier:soudeur_tg), obtenu % | %',
      v_statut, v_fusion;
  end if;
  -- Aucune nouvelle entrée créée par la fusion (alias tracé, pas de doublon).
  if exists (select 1 from public.metier where code = 'soudeur_tg_alu') then
    raise exception 'ECHEC : la fusion ne doit pas créer de doublon';
  end if;
  if not exists (select 1 from public.admin_audit_log
                 where action = 'admin_fusionner_proposition'
                   and admin_id = '11111111-1111-1111-1111-111111111111'::uuid
                   and cible = '66666666-6666-6666-6666-666666666666') then
    raise exception 'ECHEC : fusion non auditée';
  end if;
end $$;

rollback;

select 'OK — R5 : non-admin refusé sur tout le poste (sans audit), file + filtres sans fichier_path, document/niveau/métier validés et audités, proposition acceptée tracée dans le référentiel, doublon refusé, fusionnee avec fusion_dans' as controle;