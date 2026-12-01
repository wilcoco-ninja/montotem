-- ============================================================================
-- MonTotem — TESTS : stock de pièces PRIVÉ du prestataire (R6 suite,
-- migrations 20261108000013 + 20261108000014).
--
-- Exécution (après migrations 20261108000005..14) :
--   supabase db query --remote --file supabase/tests/stock_pieces_test.sql
--
-- Couverture :
--   S.1  flag 'pro.profil_etendu.enabled' = 0 par défaut → toute écriture
--        refusée côté serveur (kill switch) ;
--   S.2  validations : état invalide, delta nul, motif invalide, pièce
--        inconnue ou désactivée, client_request_id trop long, mission
--        d'un autre prestataire refusée ;
--   S.3  ajustements : +5 → 5, retrait excessif refusé (stock jamais
--        négatif, atomicité), utilisation en intervention avec mission
--        du prestataire, journal immuable, audit ;
--   S.3b idempotence client_request_id : double appel → même mouvement,
--        une seule ligne, replay sans réapplication du delta ;
--   S.4  RLS : un autre pro ne lit PAS le stock de P ; écriture directe
--        impossible (grants SELECT uniquement) ; anon refusé ; le stock
--        n'apparaît nulle part en public (ni badges, ni matching — v1/v2
--        inchangées, non testées ici car elles ne lisent pas le stock) ;
--   S.5  suppression : refusée si quantité <> 0, refusée si pièce inconnue,
--        autorisée à 0 ; le journal conserve l'historique ;
--   S.6  proposition de type 'piece' acceptée → pièce créée dans le
--        référentiel public.piece + audit ; doublon refusé (fusion) ; le
--        type 'outil' n'est plus accepté ;
--   S.7  pro_fiche_publique (anon) : AUCUNE clé « outils » ni « stock » ;
--   S.8  prestataire suspendu : pro_stock_ajuster et pro_stock_supprimer
--        refusées ('Compte suspendu').
-- Tout se joue dans une transaction annulée : AUCUNE donnée persistée.
-- ============================================================================

\set A '11111111-1111-1111-1111-111111111111'
\set P '22222222-2222-2222-2222-222222222222'
\set Q '33333333-3333-3333-3333-333333333333'
\set PROP '55555555-5555-5555-5555-555555555555'

begin;

-- ── Fixtures (sous le rôle propriétaire : contourne RLS et grants) ──────────
set local role postgres;
set local search_path = public, extensions;

insert into auth.users (id, email, encrypted_password) values
  (:'A', 'admin-stock@test.local', 'x'),
  (:'P', 'pro-stock@test.local', 'x'),
  (:'Q', 'autre-pro-stock@test.local', 'x');

insert into public.profiles (id, role, phone) values
  (:'A', 'admin', '+22990000081'),
  (:'P', 'provider', '+22990000082'),
  (:'Q', 'provider', '+22990000083');

insert into public.providers (id, business_name, metier, provider_kind,
                              latitude, longitude, statut_validation,
                              disponible)
values (:'P', 'Atelier Stock Test', 'mecanicien', 'mecanicien',
        6.3703, 2.3912, 'approved', true),
       (:'Q', 'Atelier Voisin Test', 'mecanicien', 'mecanicien',
        6.3600, 2.4200, 'approved', true);

-- Référentiel pièces EXISTANT (migration 20261108000002) : une pièce active,
-- une désactivée (pour le refus).
insert into public.piece (code, libelle, types_vehicule, actif)
values ('plaquette_frein_tg', 'Plaquette frein TG',
        array['moto', 'tricycle'], true),
       ('bougie_morte_tg', 'Bougie retirée du référentiel TG',
        array['moto'], false)
on conflict (code) do nothing;

-- Mission du pro P (le client est Q) : rattachement d'une utilisation.
insert into public.missions (client_id, provider_id, vehicle_type, problem,
                             client_lat, client_lng, status)
values (:'Q', :'P', 'moto', 'Frein avant bruyant', 6.3700, 2.3900,
        'completed');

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
    perform public.pro_stock_ajuster('plaquette_frein_tg', 'neuf', 5);
  exception when others then
    if sqlerrm <> 'La fonctionnalité profil étendu est actuellement désactivée' then
      raise exception 'ECHEC : kill switch attendu sur pro_stock_ajuster, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : ajustement accepté alors que le flag est désactivé';
end $$;

do $$ begin
  begin
    perform public.pro_stock_supprimer('plaquette_frein_tg', 'neuf');
  exception when others then
    if sqlerrm <> 'La fonctionnalité profil étendu est actuellement désactivée' then
      raise exception 'ECHEC : kill switch attendu sur pro_stock_supprimer, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : suppression acceptée alors que le flag est désactivé';
end $$;

-- Activation (fixture, sous le rôle propriétaire).
set local role postgres;
update public.app_config set value_int = 1
where key = 'pro.profil_etendu.enabled';

-- ── S.2 : validations d'entrée ──────────────────────────────────────────────
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

do $$ begin
  begin
    perform public.pro_stock_ajuster('plaquette_frein_tg', 'abime', 5);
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
    perform public.pro_stock_ajuster('plaquette_frein_tg', 'neuf', 0);
  exception when others then
    if sqlerrm <> 'Delta invalide (non nul)' then
      raise exception 'ECHEC : delta nul attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : delta nul accepté';
end $$;

do $$ begin
  begin
    perform public.pro_stock_ajuster('plaquette_frein_tg', 'neuf', 5,
                                     'inventaire');
  exception when others then
    if sqlerrm <> 'Motif invalide (ajustement, utilisation_intervention, correction)' then
      raise exception 'ECHEC : motif invalide attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : motif invalide accepté';
end $$;

do $$ begin
  begin
    perform public.pro_stock_ajuster('piece_inexistante_tg', 'neuf', 5);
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
    perform public.pro_stock_ajuster('bougie_morte_tg', 'neuf', 5);
  exception when others then
    if sqlerrm <> 'Pièce inconnue ou désactivée (proposez-la via le référentiel)' then
      raise exception 'ECHEC : pièce désactivée attendue, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : pièce désactivée acceptée';
end $$;

do $$ begin
  begin
    perform public.pro_stock_ajuster('plaquette_frein_tg', 'neuf', 5,
      'ajustement', null,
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

-- La mission d'un AUTRE prestataire est refusée (Q appelle avec la mission de P).
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
set local "request.jwt.claim.sub" = '33333333-3333-3333-3333-333333333333';
do $$ begin
  begin
    perform public.pro_stock_ajuster('plaquette_frein_tg', 'neuf', -1,
      'utilisation_intervention',
      (select id from public.missions
        where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
        limit 1));
  exception when others then
    if sqlerrm <> 'Mission inconnue pour ce prestataire' then
      raise exception 'ECHEC : mission d''autrui attendue refusée, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : mission d''un autre prestataire acceptée';
end $$;

-- ── S.3 : ajustements, stock jamais négatif, journal, audit ─────────────────
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

select public.pro_stock_ajuster('plaquette_frein_tg', 'neuf', 5, 'ajustement');

set local role postgres;
do $$
declare v_qte int;
begin
  select quantite into v_qte from public.pro_stock_piece
   where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
     and piece_code = 'plaquette_frein_tg' and etat = 'neuf';
  if v_qte <> 5 then
    raise exception 'ECHEC : quantité attendue 5, obtenu %', v_qte;
  end if;
end $$;

-- Retrait excessif refusé ; l'upsert est annulé (atomicité de l'appel).
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';
do $$ begin
  begin
    perform public.pro_stock_ajuster('plaquette_frein_tg', 'neuf', -8);
  exception when others then
    if sqlerrm <> 'Stock insuffisant (la quantité résultante serait négative)' then
      raise exception 'ECHEC : stock insuffisant attendu, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : retrait excessif accepté';
end $$;

set local role postgres;
do $$
declare v_qte int; v_mvt int;
begin
  select quantite into v_qte from public.pro_stock_piece
   where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
     and piece_code = 'plaquette_frein_tg' and etat = 'neuf';
  if v_qte <> 5 then
    raise exception 'ECHEC : quantité inchangée attendue après refus (5), obtenu %',
      v_qte;
  end if;
  select count(*) into v_mvt from public.pro_stock_mouvement
   where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
     and piece_code = 'plaquette_frein_tg' and etat = 'neuf';
  if v_mvt <> 1 then
    raise exception 'ECHEC : un seul mouvement attendu après le refus, obtenu %',
      v_mvt;
  end if;
end $$;

-- Utilisation en intervention (sans mission) : 5 − 2 = 3.
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';
select public.pro_stock_ajuster('plaquette_frein_tg', 'neuf', -2,
                                'utilisation_intervention');

-- Utilisation rattachée à SA mission : 3 − 1 = 2.
select public.pro_stock_ajuster('plaquette_frein_tg', 'neuf', -1,
                                'utilisation_intervention',
                                (select id from public.missions
                                  where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
                                  limit 1));

set local role postgres;
do $$
declare v_qte int; v_mvt int; v_audit int;
begin
  select quantite into v_qte from public.pro_stock_piece
   where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
     and piece_code = 'plaquette_frein_tg' and etat = 'neuf';
  if v_qte <> 2 then
    raise exception 'ECHEC : quantité attendue 2, obtenu %', v_qte;
  end if;
  select count(*) into v_mvt from public.pro_stock_mouvement
   where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
     and piece_code = 'plaquette_frein_tg' and etat = 'neuf';
  if v_mvt <> 3 then
    raise exception 'ECHEC : trois mouvements attendus, obtenu %', v_mvt;
  end if;
  select count(*) into v_audit from public.admin_audit_log
   where action = 'pro_stock_ajuster'
     and cible = 'plaquette_frein_tg';
  if v_audit <> 3 then
    raise exception 'ECHEC : trois audits pro_stock_ajuster attendus, obtenu %',
      v_audit;
  end if;
end $$;

-- ── S.3b : idempotence par client_request_id ────────────────────────────────
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';
do $$
declare v1 uuid; v2 uuid;
begin
  v1 := public.pro_stock_ajuster('plaquette_frein_tg', 'neuf', 1,
                                 'correction', null, 'req-stock-001');
  v2 := public.pro_stock_ajuster('plaquette_frein_tg', 'neuf', 1,
                                 'correction', null, 'req-stock-001');
  if v1 is null or v2 is null or v1 <> v2 then
    raise exception 'ECHEC : idempotence stock attendue (même uuid), obtenu % | %',
      v1, v2;
  end if;
end $$;

set local role postgres;
do $$
declare v_lignes int; v_qte int;
begin
  select count(*) into v_lignes from public.pro_stock_mouvement
   where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
     and client_request_id = 'req-stock-001';
  if v_lignes <> 1 then
    raise exception 'ECHEC : une seule ligne de mouvement attendue pour req-stock-001, obtenu %',
      v_lignes;
  end if;
  select quantite into v_qte from public.pro_stock_piece
   where provider_id = '22222222-2222-2222-2222-222222222222'::uuid
     and piece_code = 'plaquette_frein_tg' and etat = 'neuf';
  if v_qte <> 3 then
    raise exception 'ECHEC : le replay ne doit pas réappliquer le delta (quantité attendue 3), obtenu %',
      v_qte;
  end if;
end $$;

-- ── S.4 : RLS — stock PRIVÉ ─────────────────────────────────────────────────
-- Un autre pro ne lit NI le stock NI le journal de P.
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

-- ── S.5 : suppression d'une ligne d'étagère ─────────────────────────────────
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

-- Refusée tant que la quantité n'est pas à 0 (quantité 3 après S.3b).
do $$ begin
  begin
    perform public.pro_stock_supprimer('plaquette_frein_tg', 'neuf');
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
    perform public.pro_stock_supprimer('piece_inexistante_tg', 'neuf');
  exception when others then
    if sqlerrm <> 'Pièce inconnue dans votre stock' then
      raise exception 'ECHEC : pièce inconnue attendue, obtenu %', sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : suppression d''une pièce inconnue acceptée';
end $$;

-- Vidage puis suppression : le journal conserve l'historique.
select public.pro_stock_ajuster('plaquette_frein_tg', 'neuf', -3, 'correction');
select public.pro_stock_supprimer('plaquette_frein_tg', 'neuf');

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
  if v_mvt <> 5 then
    raise exception 'ECHEC : journal immuable attendu (5 mouvements), obtenu %',
      v_mvt;
  end if;
  select count(*) into v_audit from public.admin_audit_log
   where action = 'pro_stock_supprimer'
     and cible = 'plaquette_frein_tg';
  if v_audit <> 1 then
    raise exception 'ECHEC : suppression non auditée (audits obtenus : %)', v_audit;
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
update public.profiles set is_suspended = true where id = :'P';

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

do $$ begin
  begin
    perform public.pro_stock_ajuster('plaquette_frein_tg', 'neuf', 1);
  exception when others then
    if sqlerrm <> 'Compte suspendu' then
      raise exception 'ECHEC : suspension attendue sur pro_stock_ajuster, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : pro_stock_ajuster accepté pour un suspendu';
end $$;

do $$ begin
  begin
    perform public.pro_stock_supprimer('plaquette_frein_tg', 'neuf');
  exception when others then
    if sqlerrm <> 'Compte suspendu' then
      raise exception 'ECHEC : suspension attendue sur pro_stock_supprimer, obtenu %',
        sqlerrm;
    end if;
    return;
  end;
  raise exception 'ECHEC : pro_stock_supprimer accepté pour un suspendu';
end $$;

set local role postgres;
update public.profiles set is_suspended = false where id = :'P';

rollback;

\echo 'OK — stock de pièces privé : flag 0 par défaut (profil étendu), validations (état/delta/motif/pièce inconnue ou désactivée/client_request_id trop long/mission d''autrui), ajustements (+5, retrait excessif refusé avec atomicité, utilisation_intervention avec mission propre), journal immuable + audit, idempotence client_request_id (replay sans réapplication), RLS (autre pro refusé, INSERT/UPDATE directs refusés — RPC obligatoires, anon sans accès), suppression (refusée si quantité <> 0 ou pièce inconnue, autorisée à 0, historique conservé), proposition de type piece acceptée (référentiel + audit, doublon refusé, outil retiré), fiche publique SANS outils ni stock, prestataire suspendu refusé'
