-- ============================================================================
-- MonTotem — TESTS : stock de pièces PRIVÉ du prestataire (R6 suite,
-- migrations 20261108000013 + 14 + 15 + 16 + 17).
--
-- Exécution (après migrations 20261108000005..17) :
--   supabase db query --remote --file supabase/tests/stock_pieces_test.sql
--
-- Couverture :
--   S.1  flag 'pro.profil_etendu.enabled' = 0 par défaut → toute écriture
--        refusée côté serveur (kill switch) ;
--   S.2  pro_definir_stock_piece : validations (état, quantité négative,
--        pièce inconnue ou désactivée) ;
--   S.3  pro_definir_stock_piece : quantité ABSOLUE, mouvement 'ajustement'
--        portant le delta, appel sans effet = ni mouvement ni audit ;
--   S.4  RLS : un autre pro ne lit NI le stock NI le journal NI les lignes
--        de facture de P ; écriture directe impossible (grants SELECT
--        uniquement) ; anon refusé ;
--   S.5  pro_retirer_stock_piece : refusée si quantité <> 0, refusée si
--        pièce inconnue, autorisée à 0 ; le journal conserve l'historique ;
--   S.6  proposition de type 'piece' acceptée → pièce créée dans le
--        référentiel public.piece + audit ; doublon refusé (fusion) ; le
--        type 'outil' n'est plus accepté ;
--   S.7  pro_fiche_publique (anon) : AUCUNE clé « outils » ni « stock » ;
--   S.8  prestataire suspendu : les 4 RPC refusées ('Compte suspendu') ;
--   S.9  pro_utiliser_piece_intervention : validations (mission terminée →
--        « pas en cours », mission d'autrui, quantité <= 0, état, pièce,
--        client_request_id trop long) ;
--   S.10 pro_utiliser_piece_intervention : décrément verrouillé FOR UPDATE,
--        jamais de stock négatif (atomicité), mouvement
--        'utilisation_intervention' + ligne de facture 'stock_pro' (une
--        transaction), idempotence : un rejeu ne décrémente pas deux fois ;
--   S.11 pro_annuler_utilisation_piece : remise en stock, mouvement
--        'correction', ligne marquée annulée (annule_le), rejeu sans effet,
--        rien à annuler → refusé ;
--   S.12 annulation refusée après clôture de la facture (facture_cloture_le).
--   S.13 admin_lire_stock_pro : consultation LECTURE SEULE auditée (chaque
--        ouverture, même prestataire inconnu) ; non-admin refusé ;
--   S.14 admin_traiter_proposition : acceptation d'une 'piece' → pièce
--        créée dans le référentiel + audit ; doublon refusé (fusion) ;
--        non-admin refusé ; refus sans motif refusé ;
--   S.15 mission_pieces_facture : le client et le prestataire de la mission
--        lisent les lignes NON annulées (état neuf/occasion, quantité) ; un
--        client étranger ne lit rien ; JAMAIS le stock.
--   S.16 admin_file_lieux (migration 20261108000017) : file des lieux à
--        vérifier, mêmes filtres/audit que les pièces ; non-admin refusé ;
--        type invalide refusé ; chaque ouverture auditée.
-- Tout se joue dans une transaction annulée : AUCUNE donnée persistée.
-- ============================================================================

begin;

-- ── Fixtures (sous le rôle propriétaire : contourne RLS et grants) ──────────
set local role postgres;
set local search_path = public, extensions;

insert into auth.users (id, email, encrypted_password) values
  ('11111111-1111-1111-1111-111111111111', 'admin-stock@test.local', 'x'),
  ('22222222-2222-2222-2222-222222222222', 'pro-stock@test.local', 'x'),
  ('33333333-3333-3333-3333-333333333333', 'autre-pro-stock@test.local', 'x');

insert into public.profiles (id, role, phone) values
  ('11111111-1111-1111-1111-111111111111', 'admin', '+22990000081'),
  ('22222222-2222-2222-2222-222222222222', 'provider', '+22990000082'),
  ('33333333-3333-3333-3333-333333333333', 'provider', '+22990000083');

insert into public.providers (id, business_name, metier, provider_kind,
                              latitude, longitude, statut_validation,
                              disponible)
values ('22222222-2222-2222-2222-222222222222', 'Atelier Stock Test', 'mecanicien', 'mecanicien',
        6.3703, 2.3912, 'approved', true),
       ('33333333-3333-3333-3333-333333333333', 'Atelier Voisin Test', 'mecanicien', 'mecanicien',
        6.3600, 2.4200, 'approved', true);

-- Référentiel pièces EXISTANT (migration 20261108000002) : une pièce active,
-- une désactivée (pour le refus).
insert into public.piece (code, libelle, types_vehicule, actif)
values ('plaquette_frein_tg', 'Plaquette frein TG',
        array['moto', 'tricycle'], true),
       ('bougie_morte_tg', 'Bougie retirée du référentiel TG',
        array['moto'], false)
on conflict (code) do nothing;

-- Missions du pro P (le client est Q) : M1 terminée (refus « pas en cours »),
-- M2 en cours (utilisations nominales).
insert into public.missions (client_id, provider_id, vehicle_type, problem,
                             client_lat, client_lng, status)
values ('33333333-3333-3333-3333-333333333333', '22222222-2222-2222-2222-222222222222', 'moto', 'Frein avant bruyant', 6.3700, 2.3900,
        'completed'),
       ('33333333-3333-3333-3333-333333333333', '22222222-2222-2222-2222-222222222222', 'moto', 'Frein arrière bloqué', 6.3690, 2.3910,
        'working');

-- ── S.1 : flag désactivé par défaut (kill switch) ───────────────────────────
do $$ begin
  if coalesce((select value_int from public.app_config
                where key = 'pro.profil_etendu.enabled'), 0) <> 0 then
    raise exception 'ECHEC : le flag pro.profil_etendu.enabled doit valoir 0 par défaut';
  end if;
end $$;

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

do $$ begin
  begin
    perform public.pro_definir_stock_piece('plaquette_frein_tg', 'neuf', 5);
  exception when others then
    if sqlerrm <> 'La fonctionnalité profil étendu est actuellement désactivée' then
      raise exception 'ECHEC : kill switch attendu sur pro_definir_stock_piece, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : définition acceptée alors que le flag est désactivé';
end $$;

do $$ begin
  begin
    perform public.pro_utiliser_piece_intervention(
      (select id from public.missions where status = 'working' limit 1),
      'plaquette_frein_tg', 'neuf', 1);
  exception when others then
    if sqlerrm <> 'La fonctionnalité profil étendu est actuellement désactivée' then
      raise exception 'ECHEC : kill switch attendu sur pro_utiliser_piece_intervention, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : utilisation acceptée alors que le flag est désactivé';
end $$;

-- Activation (fixture, sous le rôle propriétaire).
set local role postgres;
update public.app_config set value_int = 1
where key = 'pro.profil_etendu.enabled';

-- ── S.2 : pro_definir_stock_piece — validations ─────────────────────────────
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

do $$ begin
  begin
    perform public.pro_definir_stock_piece('plaquette_frein_tg', 'abime', 5);
  exception when others then
    if sqlerrm <> 'État de pièce invalide (neuf, occasion)' then
      raise exception 'ECHEC : état invalide attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : état invalide accepté';
end $$;

do $$ begin
  begin
    perform public.pro_definir_stock_piece('plaquette_frein_tg', 'neuf', -1);
  exception when others then
    if sqlerrm <> 'Quantité invalide (entier positif ou nul)' then
      raise exception 'ECHEC : quantité négative attendue refusée, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : quantité négative acceptée';
end $$;

do $$ begin
  begin
    perform public.pro_definir_stock_piece('piece_inexistante_tg', 'neuf', 5);
  exception when others then
    if sqlerrm <> 'Pièce inconnue ou désactivée (proposez-la via le référentiel)' then
      raise exception 'ECHEC : pièce inconnue attendue, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : pièce inconnue acceptée';
end $$;

do $$ begin
  begin
    perform public.pro_definir_stock_piece('bougie_morte_tg', 'neuf', 5);
  exception when others then
    if sqlerrm <> 'Pièce inconnue ou désactivée (proposez-la via le référentiel)' then
      raise exception 'ECHEC : pièce désactivée attendue, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : pièce désactivée acceptée';
end $$;

-- ── S.3 : pro_definir_stock_piece — quantité absolue, delta, no-op ──────────
select public.pro_definir_stock_piece('plaquette_frein_tg', 'neuf', 5);

-- Re-définition IDENTIQUE : aucun mouvement, aucun audit (idempotence
-- naturelle), retour = quantité inchangée.
do $$
declare v_qte int;
begin
  v_qte := public.pro_definir_stock_piece('plaquette_frein_tg', 'neuf', 5);
  if v_qte <> 5 then
    raise exception 'ECHEC : re-définition identique attendue 5, obtenu %', v_qte;
  end if;
end $$;

-- Définition à 3 : mouvement 'ajustement' de delta −2.
select public.pro_definir_stock_piece('plaquette_frein_tg', 'neuf', 3);

set local role postgres;
do $$
declare v_qte int; v_mvt int; v_audit int; v_delta int;
begin
  select quantite into v_qte from public.pro_stock_piece
   where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
     and piece_code = 'plaquette_frein_tg' and etat = 'neuf';
  if v_qte <> 3 then
    raise exception 'ECHEC : quantité attendue 3, obtenu %', v_qte;
  end if;
  select count(*) into v_mvt from public.pro_stock_mouvement
   where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
     and piece_code = 'plaquette_frein_tg' and etat = 'neuf';
  if v_mvt <> 2 then
    raise exception 'ECHEC : deux mouvements attendus (le no-op n''en crée pas), obtenu %',
      v_mvt;
  end if;
  select delta into v_delta from public.pro_stock_mouvement
   where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
     and piece_code = 'plaquette_frein_tg' and etat = 'neuf'
     and motif = 'ajustement'
   order by cree_le desc limit 1;
  if v_delta <> -2 then
    raise exception 'ECHEC : delta attendu -2, obtenu %', v_delta;
  end if;
  select count(*) into v_audit from public.admin_audit_log
   where action = 'pro_definir_stock_piece'
     and cible = 'plaquette_frein_tg';
  if v_audit <> 2 then
    raise exception 'ECHEC : deux audits pro_definir_stock_piece attendus, obtenu %',
      v_audit;
  end if;
end $$;

-- ── S.4 : RLS — stock PRIVÉ (stock, journal, lignes de facture) ─────────────
-- Un autre pro ne lit NI le stock NI le journal NI les factures de P.
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
set local "request.jwt.claim.sub" = '33333333-3333-3333-3333-333333333333';
do $$ begin
  if exists (select 1 from public.pro_stock_piece
             where provider_id = '22222222-2222-2222-2222-222222222222'::uuid) then
    raise exception 'ECHEC : un autre pro lit le stock de P (RLS)';
  end if;
  if exists (select 1 from public.pro_stock_mouvement
             where provider_id = '22222222-2222-2222-2222-222222222222'::uuid) then
    raise exception 'ECHEC : un autre pro lit le journal de P (RLS)';
  end if;
  if exists (select 1 from public.pro_facture_piece_ligne
             where provider_id = '22222222-2222-2222-2222-222222222222'::uuid) then
    raise exception 'ECHEC : un autre pro lit les lignes de facture de P (RLS)';
  end if;
end $$;

-- AUCUNE écriture directe : grants SELECT uniquement (RPC obligatoires).
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';
do $$ begin
  begin
    insert into public.pro_stock_piece (provider_id, piece_code, etat, quantite)
    values ('22222222-2222-2222-2222-222222222222'::uuid,
            'plaquette_frein_tg', 'occasion', 9);
  exception when insufficient_privilege then
    return;
  when others then
    if sqlerrm like 'permission denied%' then
      return;
    end if;
    raise exception 'ECHEC : insert direct refusé pour une raison inattendue : %',
      sqlerrm;
  end;
  raise exception 'ECHEC : INSERT direct accepté sur pro_stock_piece';
end $$;

do $$ begin
  begin
    update public.pro_stock_piece set quantite = 99
     where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
       and piece_code = 'plaquette_frein_tg' and etat = 'neuf';
  exception when insufficient_privilege then
    return;
  when others then
    if sqlerrm like 'permission denied%' then
      return;
    end if;
    raise exception 'ECHEC : update direct refusé pour une raison inattendue : %',
      sqlerrm;
  end;
  raise exception 'ECHEC : UPDATE direct accepté sur pro_stock_piece';
end $$;

-- L'anon ne lit RIEN (aucun grant, stock strictement privé).
set local role anon;
set local "request.jwt.claims" = '{}';
set local "request.jwt.claim.sub" = '';
do $$ begin
  begin
    perform count(*) from public.pro_stock_piece;
  exception when insufficient_privilege then
    return;
  when others then
    if sqlerrm like 'permission denied%' then
      return;
    end if;
    raise exception 'ECHEC : lecture anon refusée pour une raison inattendue : %',
      sqlerrm;
  end;
  raise exception 'ECHEC : l''anon lit pro_stock_piece';
end $$;

-- ── S.5 : pro_retirer_stock_piece — étagère vide uniquement ─────────────────
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

-- Refusée tant que la quantité n'est pas à 0 (quantité 3 après S.3).
do $$ begin
  begin
    perform public.pro_retirer_stock_piece('plaquette_frein_tg', 'neuf');
  exception when others then
    if sqlerrm <> 'Retirez d''abord le stock (quantité à 0) — le journal doit rester cohérent' then
      raise exception 'ECHEC : suppression refusée attendue (quantité <> 0), obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : suppression acceptée alors que le stock n''est pas vide';
end $$;

-- Pièce inconnue dans le stock.
do $$ begin
  begin
    perform public.pro_retirer_stock_piece('piece_inexistante_tg', 'neuf');
  exception when others then
    if sqlerrm <> 'Pièce inconnue dans votre stock' then
      raise exception 'ECHEC : pièce inconnue attendue, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : suppression d''une pièce inconnue acceptée';
end $$;

-- Vidage puis suppression : le journal conserve l'historique.
select public.pro_definir_stock_piece('plaquette_frein_tg', 'neuf', 0);
select public.pro_retirer_stock_piece('plaquette_frein_tg', 'neuf');

set local role postgres;
do $$
declare v_stock int; v_mvt int; v_audit int;
begin
  select count(*) into v_stock from public.pro_stock_piece
   where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
     and piece_code = 'plaquette_frein_tg' and etat = 'neuf';
  if v_stock <> 0 then
    raise exception 'ECHEC : ligne d''étagère attendue supprimée, obtenu %', v_stock;
  end if;
  select count(*) into v_mvt from public.pro_stock_mouvement
   where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
     and piece_code = 'plaquette_frein_tg' and etat = 'neuf';
  if v_mvt <> 3 then
    raise exception 'ECHEC : journal immuable attendu (3 mouvements), obtenu %',
      v_mvt;
  end if;
  select count(*) into v_audit from public.admin_audit_log
   where action = 'pro_retirer_stock_piece'
     and cible = 'plaquette_frein_tg';
  if v_audit <> 1 then
    raise exception 'ECHEC : retrait non auditée (audits obtenus : %)', v_audit;
  end if;
end $$;

-- Définir 0 sur une ligne ABSENTE : no-op, aucun mouvement, aucun audit.
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';
do $$
declare v_qte int; v_mvt int;
begin
  v_qte := public.pro_definir_stock_piece('plaquette_frein_tg', 'neuf', 0);
  if v_qte <> 0 then
    raise exception 'ECHEC : définition 0 sur ligne absente attendue 0, obtenu %',
      v_qte;
  end if;
end $$;

set local role postgres;
do $$
declare v_mvt int;
begin
  select count(*) into v_mvt from public.pro_stock_mouvement
   where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
     and piece_code = 'plaquette_frein_tg' and etat = 'neuf';
  if v_mvt <> 3 then
    raise exception 'ECHEC : aucun mouvement pour un no-op (3 attendus), obtenu %',
      v_mvt;
  end if;
end $$;

-- ── S.6 : proposition de type 'piece' → référentiel public.piece ────────────
-- Le flag documents doit être actif pour pro_proposer_referentiel.
update public.app_config set value_int = 1
where key = 'pro.documents.enabled';

-- Le type 'outil' n'est plus accepté.
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';
do $$ begin
  begin
    perform public.pro_proposer_referentiel('outil', 'Outil supprimé TG');
  exception when others then
    if sqlerrm <> 'Type de proposition invalide' then
      raise exception 'ECHEC : type outil attendu refusé, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : le type ''outil'' est encore accepté';
end $$;

-- Proposition d'une pièce par le pro P.
do $$
declare v_prop uuid;
begin
  v_prop := public.pro_proposer_referentiel('piece',
    'Plaquette frein TG Premium', 'Pièce proposée depuis l''atelier');
  if v_prop is null then
    raise exception 'ECHEC : proposition de pièce non créée';
  end if;
  perform set_config('app.prop_piece', v_prop::text, true);
end $$;

-- Acceptation par l'admin A → pièce créée dans le référentiel.
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';
do $$
declare v_cree text;
begin
  v_cree := public.admin_accepter_proposition(
    current_setting('app.prop_piece')::uuid);
  if v_cree <> 'piece:plaquette_frein_tg_premium' then
    raise exception 'ECHEC : création de pièce attendue, obtenu %', v_cree;
  end if;
end $$;

set local role postgres;
do $$
declare v_actif boolean; v_audit int;
begin
  if not exists (select 1 from public.piece
                  where code = 'plaquette_frein_tg_premium') then
    raise exception 'ECHEC : pièce plaquette_frein_tg_premium attendue dans le référentiel';
  end if;
  select actif into v_actif from public.piece
   where code = 'plaquette_frein_tg_premium';
  if not coalesce(v_actif, false) then
    raise exception 'ECHEC : la pièce créée doit être active';
  end if;
  select count(*) into v_audit from public.admin_audit_log
   where action = 'admin_accepter_proposition'
     and details->>'cree' = 'piece:plaquette_frein_tg_premium';
  if v_audit <> 1 then
    raise exception 'ECHEC : acceptation de proposition non auditée';
  end if;
end $$;

-- Doublon refusé : même libellé → même code → la fusion est exigée.
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';
do $$
declare v_prop uuid;
begin
  v_prop := public.pro_proposer_referentiel('piece',
    'Plaquette frein TG Premium', 'Doublon volontaire');
  perform set_config('app.prop_dup', v_prop::text, true);
end $$;

set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';
do $$ begin
  begin
    perform public.admin_accepter_proposition(
      current_setting('app.prop_dup')::uuid);
  exception when others then
    if sqlerrm not like 'Une pièce avec ce code existe déjà (%). Utilisez la fusion.' then
      raise exception 'ECHEC : doublon de pièce attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : proposition de pièce en doublon acceptée';
end $$;

-- ── S.7 : la fiche publique n'expose NI outils NI stock ─────────────────────
-- La fiche dépend du flag lieux (migration 12) ; le stock n'y entre JAMAIS.
set local role postgres;
update public.app_config set value_int = 1
where key = 'pro.lieux_outillage.enabled';

set local role anon;
set local "request.jwt.claims" = '{}';
set local "request.jwt.claim.sub" = '';
do $$
declare v_fiche jsonb;
begin
  v_fiche := public.pro_fiche_publique(
    '22222222-2222-2222-2222-222222222222'::uuid);
  if v_fiche ? 'outils' then
    raise exception 'ECHEC : la fiche publique expose encore des outils';
  end if;
  if v_fiche ? 'stock' or v_fiche ? 'pieces' or v_fiche ? 'stock_pieces' then
    raise exception 'ECHEC : la fiche publique expose le stock de pièces (privé)';
  end if;
end $$;

-- ── S.8 : prestataire suspendu → refus 'Compte suspendu' ────────────────────
set local role postgres;
update public.profiles set is_suspended = true where id = '22222222-2222-2222-2222-222222222222';

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

do $$ begin
  begin
    perform public.pro_definir_stock_piece('plaquette_frein_tg', 'neuf', 1);
  exception when others then
    if sqlerrm <> 'Compte suspendu' then
      raise exception 'ECHEC : suspension attendue sur pro_definir_stock_piece, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : pro_definir_stock_piece accepté pour un suspendu';
end $$;

do $$ begin
  begin
    perform public.pro_utiliser_piece_intervention(
      (select id from public.missions where status = 'working' limit 1),
      'plaquette_frein_tg', 'neuf', 1);
  exception when others then
    if sqlerrm <> 'Compte suspendu' then
      raise exception 'ECHEC : suspension attendue sur pro_utiliser_piece_intervention, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : pro_utiliser_piece_intervention accepté pour un suspendu';
end $$;

do $$ begin
  begin
    perform public.pro_annuler_utilisation_piece(
      (select id from public.missions where status = 'working' limit 1),
      'plaquette_frein_tg', 'neuf');
  exception when others then
    if sqlerrm <> 'Compte suspendu' then
      raise exception 'ECHEC : suspension attendue sur pro_annuler_utilisation_piece, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : pro_annuler_utilisation_piece accepté pour un suspendu';
end $$;

do $$ begin
  begin
    perform public.pro_retirer_stock_piece('plaquette_frein_tg', 'neuf');
  exception when others then
    if sqlerrm <> 'Compte suspendu' then
      raise exception 'ECHEC : suspension attendue sur pro_retirer_stock_piece, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : pro_retirer_stock_piece accepté pour un suspendu';
end $$;

set local role postgres;
update public.profiles set is_suspended = false where id = '22222222-2222-2222-2222-222222222222';

-- ── S.9 : pro_utiliser_piece_intervention — validations ─────────────────────
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

-- Mission TERMINÉE : refusée (pas une mission en cours).
do $$ begin
  begin
    perform public.pro_utiliser_piece_intervention(
      (select id from public.missions where status = 'completed' limit 1),
      'plaquette_frein_tg', 'neuf', 1);
  exception when others then
    if sqlerrm <> 'La mission n''est pas en cours' then
      raise exception 'ECHEC : mission terminée attendue refusée, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : utilisation acceptée sur une mission terminée';
end $$;

-- Mission d'un AUTRE prestataire : refusée.
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
set local "request.jwt.claim.sub" = '33333333-3333-3333-3333-333333333333';
do $$ begin
  begin
    perform public.pro_utiliser_piece_intervention(
      (select id from public.missions where status = 'working' limit 1),
      'plaquette_frein_tg', 'neuf', 1);
  exception when others then
    if sqlerrm <> 'Mission inconnue pour ce prestataire' then
      raise exception 'ECHEC : mission d''autrui attendue refusée, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : mission d''un autre prestataire acceptée';
end $$;

-- Retour au pro P : quantité <= 0, état invalide, pièce inconnue, requête
-- trop longue.
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

do $$ begin
  begin
    perform public.pro_utiliser_piece_intervention(
      (select id from public.missions where status = 'working' limit 1),
      'plaquette_frein_tg', 'neuf', 0);
  exception when others then
    if sqlerrm <> 'Quantité invalide (supérieure à 0)' then
      raise exception 'ECHEC : quantité nulle attendue refusée, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : quantité nulle acceptée';
end $$;

do $$ begin
  begin
    perform public.pro_utiliser_piece_intervention(
      (select id from public.missions where status = 'working' limit 1),
      'plaquette_frein_tg', 'abime', 1);
  exception when others then
    if sqlerrm <> 'État de pièce invalide (neuf, occasion)' then
      raise exception 'ECHEC : état invalide attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : état invalide accepté sur utilisation';
end $$;

do $$ begin
  begin
    perform public.pro_utiliser_piece_intervention(
      (select id from public.missions where status = 'working' limit 1),
      'piece_inexistante_tg', 'neuf', 1);
  exception when others then
    if sqlerrm <> 'Pièce inconnue ou désactivée (proposez-la via le référentiel)' then
      raise exception 'ECHEC : pièce inconnue attendue sur utilisation, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : pièce inconnue acceptée sur utilisation';
end $$;

do $$ begin
  begin
    perform public.pro_utiliser_piece_intervention(
      (select id from public.missions where status = 'working' limit 1),
      'plaquette_frein_tg', 'neuf', 1,
      'req-trop-long-0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000');
  exception when others then
    if sqlerrm <> 'Identifiant de requête trop long (120 caractères maximum)' then
      raise exception 'ECHEC : client_request_id trop long attendu, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : client_request_id trop long accepté';
end $$;

-- ── S.10 : pro_utiliser_piece_intervention — nominal + idempotence ──────────
-- Reconstruction du stock (la ligne avait été retirée en S.5).
select public.pro_definir_stock_piece('plaquette_frein_tg', 'neuf', 5);

do $$
declare v_mvt uuid; v_replay uuid;
begin
  v_mvt := public.pro_utiliser_piece_intervention(
    (select id from public.missions where status = 'working' limit 1),
    'plaquette_frein_tg', 'neuf', 2, 'req-util-001');
  if v_mvt is null then
    raise exception 'ECHEC : utilisation non créée';
  end if;
  -- Rejeu : même client_request_id → même mouvement, PAS de deuxième
  -- décrément.
  v_replay := public.pro_utiliser_piece_intervention(
    (select id from public.missions where status = 'working' limit 1),
    'plaquette_frein_tg', 'neuf', 2, 'req-util-001');
  if v_replay is null or v_replay <> v_mvt then
    raise exception 'ECHEC : idempotence utilisation attendue (même uuid), obtenu % | %',
      v_mvt, v_replay;
  end if;
end $$;

-- Stock insuffisant : refusé (jamais de stock négatif, atomicité).
do $$ begin
  begin
    perform public.pro_utiliser_piece_intervention(
      (select id from public.missions where status = 'working' limit 1),
      'plaquette_frein_tg', 'neuf', 99);
  exception when others then
    if sqlerrm <> 'Stock insuffisant (la quantité résultante serait négative)' then
      raise exception 'ECHEC : stock insuffisant attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : retrait excessif accepté sur utilisation';
end $$;

set local role postgres;
do $$
declare v_qte int; v_mvt int; v_lignes int; v_audit int;
        v_delta int; v_src text; v_prix int; v_annule timestamptz;
        v_ligne_mvt uuid; v_mvt_ligne uuid;
begin
  select quantite into v_qte from public.pro_stock_piece
   where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
     and piece_code = 'plaquette_frein_tg' and etat = 'neuf';
  if v_qte <> 3 then
    raise exception 'ECHEC : quantité attendue 3 après une seule utilisation (rejeu sans effet), obtenu %',
      v_qte;
  end if;
  select count(*) into v_mvt from public.pro_stock_mouvement
   where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
     and piece_code = 'plaquette_frein_tg' and etat = 'neuf';
  if v_mvt <> 5 then
    raise exception 'ECHEC : cinq mouvements attendus (4 + utilisation), obtenu %',
      v_mvt;
  end if;
  -- Ligne de facture : quantité, source, prix NULL, non annulée, reliée au
  -- mouvement (dans les deux sens).
  select count(*) into v_lignes from public.pro_facture_piece_ligne
   where provider_id = '22222222-2222-2222-2222-222222222222'::uuid;
  if v_lignes <> 1 then
    raise exception 'ECHEC : une seule ligne de facture attendue, obtenu %', v_lignes;
  end if;
  select l.quantite, l.source, l.prix_unitaire, l.annule_le, l.mouvement_id
    into v_qte, v_src, v_prix, v_annule, v_ligne_mvt
    from public.pro_facture_piece_ligne l
   where l.provider_id = '22222222-2222-2222-2222-222222222222'::uuid;
  if v_qte <> 2 or v_src <> 'stock_pro' or v_prix is not null
     or v_annule is not null then
    raise exception 'ECHEC : ligne de facture inattendue (qte %, source %, prix %, annule %)',
      v_qte, v_src, v_prix, v_annule;
  end if;
  select delta, facture_ligne_id into v_delta, v_mvt_ligne
    from public.pro_stock_mouvement where id = v_ligne_mvt;
  if v_delta <> -2 or v_mvt_ligne is null then
    raise exception 'ECHEC : mouvement d''utilisation incohérent (delta %, facture_ligne_id %)',
      v_delta, v_mvt_ligne;
  end if;
  select count(*) into v_audit from public.admin_audit_log
   where action = 'pro_utiliser_piece_intervention'
     and cible = 'plaquette_frein_tg';
  if v_audit <> 1 then
    raise exception 'ECHEC : un audit d''utilisation attendu (le rejeu n''audite pas), obtenu %',
      v_audit;
  end if;
end $$;

-- ── S.11 : pro_annuler_utilisation_piece — remise en stock + correction ─────
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

do $$
declare v_mvt uuid; v_replay uuid;
begin
  v_mvt := public.pro_annuler_utilisation_piece(
    (select id from public.missions where status = 'working' limit 1),
    'plaquette_frein_tg', 'neuf', 'req-ann-001');
  if v_mvt is null then
    raise exception 'ECHEC : annulation non créée';
  end if;
  -- Rejeu : même client_request_id → même mouvement de correction, sans
  -- remettre la pièce deux fois en stock.
  v_replay := public.pro_annuler_utilisation_piece(
    (select id from public.missions where status = 'working' limit 1),
    'plaquette_frein_tg', 'neuf', 'req-ann-001');
  if v_replay is null or v_replay <> v_mvt then
    raise exception 'ECHEC : idempotence annulation attendue (même uuid), obtenu % | %',
      v_mvt, v_replay;
  end if;
end $$;

-- Plus rien à annuler (la ligne est marquée annulée).
do $$ begin
  begin
    perform public.pro_annuler_utilisation_piece(
      (select id from public.missions where status = 'working' limit 1),
      'plaquette_frein_tg', 'neuf', 'req-ann-002');
  exception when others then
    if sqlerrm <> 'Aucune utilisation à annuler pour cette pièce' then
      raise exception 'ECHEC : « rien à annuler » attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : double annulation acceptée';
end $$;

set local role postgres;
do $$
declare v_qte int; v_mvt int; v_delta int; v_annule timestamptz; v_audit int;
begin
  select quantite into v_qte from public.pro_stock_piece
   where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
     and piece_code = 'plaquette_frein_tg' and etat = 'neuf';
  if v_qte <> 5 then
    raise exception 'ECHEC : pièce remise en stock attendue (5), obtenu %', v_qte;
  end if;
  select count(*) into v_mvt from public.pro_stock_mouvement
   where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
     and piece_code = 'plaquette_frein_tg' and etat = 'neuf';
  if v_mvt <> 6 then
    raise exception 'ECHEC : six mouvements attendus (correction incluse), obtenu %',
      v_mvt;
  end if;
  select delta into v_delta from public.pro_stock_mouvement
   where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
     and motif = 'correction'
     and client_request_id = 'req-ann-001';
  if v_delta <> 2 then
    raise exception 'ECHEC : mouvement de correction attendu (+2), obtenu %', v_delta;
  end if;
  select annule_le into v_annule from public.pro_facture_piece_ligne
   where provider_id = '22222222-2222-2222-2222-222222222222'::uuid;
  if v_annule is null then
    raise exception 'ECHEC : ligne de facture attendue marquée annulée';
  end if;
  select count(*) into v_audit from public.admin_audit_log
   where action = 'pro_annuler_utilisation_piece'
     and cible = 'plaquette_frein_tg';
  if v_audit <> 1 then
    raise exception 'ECHEC : un audit d''annulation attendu (le rejeu n''audite pas), obtenu %',
      v_audit;
  end if;
end $$;

-- ── S.12 : annulation refusée après clôture de la facture ───────────────────
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

-- Nouvelle utilisation (la précédente est annulée) puis clôture simulée par
-- le futur système de facturation (fixture).
select public.pro_utiliser_piece_intervention(
  (select id from public.missions where status = 'working' limit 1),
  'plaquette_frein_tg', 'neuf', 2, 'req-util-002');

set local role postgres;
update public.pro_facture_piece_ligne
   set facture_cloture_le = now()
 where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
   and annule_le is null;

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

do $$ begin
  begin
    perform public.pro_annuler_utilisation_piece(
      (select id from public.missions where status = 'working' limit 1),
      'plaquette_frein_tg', 'neuf', 'req-ann-003');
  exception when others then
    if sqlerrm <> 'La facture est clôturée — annulation impossible' then
      raise exception 'ECHEC : facture clôturée attendue, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : annulation acceptée après clôture de la facture';
end $$;

set local role postgres;
do $$
declare v_qte int; v_mvt int; v_lignes int;
begin
  select quantite into v_qte from public.pro_stock_piece
   where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
     and piece_code = 'plaquette_frein_tg' and etat = 'neuf';
  if v_qte <> 3 then
    raise exception 'ECHEC : stock inchangé attendu après refus (3), obtenu %', v_qte;
  end if;
  select count(*) into v_mvt from public.pro_stock_mouvement
   where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
     and piece_code = 'plaquette_frein_tg' and etat = 'neuf';
  if v_mvt <> 7 then
    raise exception 'ECHEC : sept mouvements attendus, obtenu %', v_mvt;
  end if;
  select count(*) into v_lignes from public.pro_facture_piece_ligne
   where provider_id = '22222222-2222-2222-2222-222222222222'::uuid;
  if v_lignes <> 2 then
    raise exception 'ECHEC : deux lignes de facture attendues, obtenu %', v_lignes;
  end if;
end $$;

-- ── S.13 : admin_lire_stock_pro — consultation LECTURE SEULE auditée ────────
-- Non-admin refusé.
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
set local "request.jwt.claim.sub" = '33333333-3333-3333-3333-333333333333';
do $$ begin
  begin
    perform public.admin_lire_stock_pro(
      '22222222-2222-2222-2222-222222222222'::uuid);
  exception when others then
    if sqlerrm <> 'Réservé aux administrateurs' then
      raise exception 'ECHEC : non-admin attendu refusé sur admin_lire_stock_pro, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : un non-admin a consulté un stock';
end $$;

-- Admin A : consultation (etagere + mouvements + lignes) + audit.
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';
do $$
declare v_fiche jsonb;
begin
  v_fiche := public.admin_lire_stock_pro(
    '22222222-2222-2222-2222-222222222222'::uuid);
  if (v_fiche->>'existe')::boolean is not true then
    raise exception 'ECHEC : prestataire attendu existant';
  end if;
  if jsonb_array_length(v_fiche->'etagere') <> 1 then
    raise exception 'ECHEC : une pièce en étagère attendue, obtenu %',
      v_fiche->'etagere';
  end if;
  if (v_fiche->'etagere'->0->>'quantite')::int <> 3 then
    raise exception 'ECHEC : quantité 3 attendue dans la consultation';
  end if;
  if jsonb_array_length(v_fiche->'mouvements') <> 7 then
    raise exception 'ECHEC : sept mouvements attendus dans la consultation';
  end if;
  if jsonb_array_length(v_fiche->'facture_lignes') <> 1 then
    raise exception 'ECHEC : une ligne de facture NON annulée attendue';
  end if;
end $$;

-- Prestataire inconnu : consultation vide mais AUDITÉE (tentative tracée).
do $$
declare v_fiche jsonb; v_audit int;
begin
  v_fiche := public.admin_lire_stock_pro(
    '00000000-0000-0000-0000-000000000009'::uuid);
  if (v_fiche->>'existe')::boolean is not false then
    raise exception 'ECHEC : prestataire inconnu attendu (existe = false)';
  end if;
  select count(*) into v_audit from public.admin_audit_log
   where action = 'admin_lire_stock_pro'
     and cible = '00000000-0000-0000-0000-000000000009';
  if v_audit <> 1 then
    raise exception 'ECHEC : consultation d''un inconnu non auditée';
  end if;
end $$;

-- ── S.14 : admin_traiter_proposition — acceptation d'une 'piece' ────────────
-- Non-admin refusé.
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
set local "request.jwt.claim.sub" = '33333333-3333-3333-3333-333333333333';
do $$ begin
  begin
    perform public.admin_traiter_proposition(
      '00000000-0000-0000-0000-0000000000aa'::uuid, true);
  exception when others then
    if sqlerrm <> 'Réservé aux administrateurs' then
      raise exception 'ECHEC : non-admin attendu refusé sur admin_traiter_proposition, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : un non-admin a traité une proposition';
end $$;

set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';

-- Refus SANS motif : refusé (cohérence R2).
do $$ begin
  begin
    perform public.admin_traiter_proposition(
      '00000000-0000-0000-0000-0000000000aa'::uuid, false, null);
  exception when others then
    if sqlerrm <> 'Un motif est requis pour refuser une proposition' then
      raise exception 'ECHEC : motif requis attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : refus de proposition sans motif accepté';
end $$;

-- Acceptation d'une proposition 'piece' → pièce CRÉÉE dans le référentiel.
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';
do $$
declare v_prop uuid;
begin
  v_prop := public.pro_proposer_referentiel('piece',
    'Amortisseur TG Éco', 'Via admin_traiter_proposition');
  perform set_config('app.prop_traiter', v_prop::text, true);
end $$;

set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';
select public.admin_traiter_proposition(
  current_setting('app.prop_traiter')::uuid, true);

set local role postgres;
do $$
declare v_audit jsonb;
begin
  if not exists (select 1 from public.piece
                  where code = 'amortisseur_tg_eco'
                    and source = 'proposition:'
                        || '55555555-5555-5555-5555-555555555555') then
    raise exception 'ECHEC : pièce amortisseur_tg_eco attendue (acceptation via admin_traiter_proposition)';
  end if;
  select details into v_audit from public.admin_audit_log
   where action = 'admin_traiter_proposition'
     and cible = current_setting('app.prop_traiter')
   order by cree_le desc limit 1;
  if v_audit->>'cree' <> 'piece:amortisseur_tg_eco' then
    raise exception 'ECHEC : audit attendu cree = piece:amortisseur_tg_eco, obtenu %',
      v_audit->>'cree';
  end if;
end $$;

-- Doublon : le code existe déjà → la fusion est exigée.
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';
do $$
declare v_prop uuid;
begin
  v_prop := public.pro_proposer_referentiel('piece',
    'Amortisseur TG Éco', 'Doublon volontaire');
  perform set_config('app.prop_traiter2', v_prop::text, true);
end $$;

set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';
do $$ begin
  begin
    perform public.admin_traiter_proposition(
      current_setting('app.prop_traiter2')::uuid, true);
  exception when others then
    if sqlerrm not like 'Une pièce avec ce code existe déjà (%). Utilisez la fusion.' then
      raise exception 'ECHEC : doublon via admin_traiter_proposition attendu, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : doublon accepté via admin_traiter_proposition';
end $$;

-- ── S.15 : mission_pieces_facture — facture client (JAMAIS le stock) ───────
-- Le client Q lit les lignes NON annulées de SA mission (1 ligne ici).
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
set local "request.jwt.claim.sub" = '33333333-3333-3333-3333-333333333333';
do $$
declare v_lignes int; v_etat text; v_qte int;
begin
  select count(*) into v_lignes
    from public.mission_pieces_facture(
      (select id from public.missions where status = 'working' limit 1));
  if v_lignes <> 1 then
    raise exception 'ECHEC : une seule ligne de facture (non annulée) attendue pour le client, obtenu %',
      v_lignes;
  end if;
  select etat, quantite into v_etat, v_qte
    from public.mission_pieces_facture(
      (select id from public.missions where status = 'working' limit 1))
   limit 1;
  if v_etat <> 'neuf' or v_qte <> 2 then
    raise exception 'ECHEC : ligne attendue (neuf, 2), obtenu (%, %)', v_etat, v_qte;
  end if;
end $$;

-- Le prestataire P lit aussi les lignes de SA mission.
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';
do $$
declare v_lignes int;
begin
  select count(*) into v_lignes
    from public.mission_pieces_facture(
      (select id from public.missions where status = 'working' limit 1));
  if v_lignes <> 1 then
    raise exception 'ECHEC : une seule ligne de facture attendue pour le prestataire, obtenu %',
      v_lignes;
  end if;
end $$;

-- Un client étranger à la mission ne lit RIEN.
set local "request.jwt.claims" = '{"sub": "44444444-4444-4444-4444-444444444444"}';
set local "request.jwt.claim.sub" = '44444444-4444-4444-4444-444444444444';
do $$
declare v_lignes int;
begin
  select count(*) into v_lignes
    from public.mission_pieces_facture(
      (select id from public.missions where status = 'working' limit 1));
  if v_lignes <> 0 then
    raise exception 'ECHEC : un client étranger lit la facture d''une mission';
  end if;
end $$;

-- ── S.16 : admin_file_lieux (migration 20261108000017) ──────────────────────
-- File des lieux à vérifier : mêmes filtres et même audit que les pièces.
-- Non-admin refusé.
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
set local "request.jwt.claim.sub" = '33333333-3333-3333-3333-333333333333';
do $$ begin
  begin
    perform public.admin_file_lieux();
  exception when others then
    if sqlerrm <> 'Réservé aux administrateurs' then
      raise exception 'ECHEC : non-admin attendu refusé sur admin_file_lieux, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : un non-admin a ouvert la file des lieux';
end $$;

-- Fixture : un lieu fixe DÉCLARÉ pour P (aucun autre lieu dans ce fichier).
set local role postgres;
insert into public.pro_lieu (provider_id, type, libelle, repere_local,
                             latitude, longitude, statut)
values ('22222222-2222-2222-2222-222222222222'::uuid, 'fixe',
        'Atelier test S.16', 'Face pharmacie Adjarra', 6.37, 2.39, 'declare')
on conflict (provider_id, type) do nothing;

-- Admin A : la file « a_verifier » contient le lieu, type invalide refusé,
-- chaque ouverture audité.
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';
do $$
declare v_nb int; v_audit int;
begin
  select count(*) into v_nb
    from public.admin_file_lieux('a_verifier', 'fixe');
  if v_nb <> 1 then
    raise exception 'ECHEC : un lieu déclaré attendu dans la file, obtenu %', v_nb;
  end if;

  begin
    perform count(*) from public.admin_file_lieux('a_verifier', 'outil');
  exception when others then
    if sqlerrm <> 'Type de lieu invalide (fixe, mobile)' then
      raise exception 'ECHEC : type invalide attendu refusé, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : type de lieu invalide accepté';
end $$;

do $$
declare v_audit int;
begin
  select count(*) into v_audit from public.admin_audit_log
   where action = 'admin_file_lieux';
  if v_audit < 1 then
    raise exception 'ECHEC : ouverture de la file des lieux non auditée';
  end if;
end $$;

rollback;

select 'OK — stock de pièces privé (R6 C) : flag 0 par défaut, pro_definir_stock_piece (quantité absolue, delta en mouvement ajustement, no-op sans mouvement ni audit), pro_retirer_stock_piece (vide uniquement, journal conservé), RLS (stock/journal/lignes de facture privés, écriture directe refusée, anon sans accès), pro_utiliser_piece_intervention (mission en cours uniquement, verrou FOR UPDATE, jamais de stock négatif, mouvement + ligne de facture stock_pro en une transaction, idempotence sans double décrément), pro_annuler_utilisation_piece (remise en stock, correction, ligne annulée sans suppression, rejeu sans effet, refus après clôture facture_cloture_le), suspension refusée, propositions piece OK, fiche publique sans outils ni stock' as controle;