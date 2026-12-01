-- ============================================================================
-- MONTOTEM — 20261108000016 : R6 suite (D + F) — RPC ADMIN du stock de pièces
-- PRIVÉ et lecture client des lignes de facture.
--
-- 1. admin_lire_stock_pro(provider_id) : CONSULTATION EN LECTURE SEULE du
--    stock privé d'un prestataire (étagère, 50 derniers mouvements, lignes de
--    facture non annulées). Permission via admin_peut_partenaires() (point
--    unique R5). CHAQUE ouverture est auditée (admin_audit_log) — y compris
--    les consultations d'un prestataire inconnu (tentative tracée).
--    Aucune écriture : l'admin CONSULTE, il ne modifie jamais le stock.
-- 2. admin_traiter_proposition : l'ACCEPTATION d'une proposition de type
--    'piece' crée désormais la pièce dans la liste de pièces MonTotem
--    (public.piece, source 'proposition:<id>', active) ; un doublon de code
--    est refusé avec renvoi vers la fusion (admin_fusionner_proposition
--    accepte déjà 'piece' depuis la migration 20261108000013). La permission
--    passe de is_admin() à admin_peut_partenaires() (point D, point unique de
--    bascule future vers les rôles du personnel). Les autres types restent
--    inchangés (trancher la proposition ; l'écriture référentiel reste un
--    geste admin distinct pour metier/competence/diplome/vehicule).
-- 3. mission_pieces_facture(mission_id) : lecture DÉRIVÉE des lignes de
--    facture « pièces » d'une mission, réservée au CLIENT de la mission et
--    à son prestataire (l'admin lit déjà via RLS). Renvoie piece_code,
--    libellé, état neuf/occasion, quantité, source — JAMAIS le stock du pro,
--    jamais de prix (règle de tarification non décidée). Les lignes annulées
--    (annule_le) sont exclues : elles ne sont plus sur la facture.
-- ============================================================================
begin;
set local search_path = public, extensions;

-- -----------------------------------------------------------------------------
-- 1. admin_lire_stock_pro — consultation LECTURE SEULE, auditée à chaque
--    ouverture.
-- -----------------------------------------------------------------------------
create or replace function public.admin_lire_stock_pro(p_provider_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $func$
declare
  v_uid      uuid := auth.uid();
  v_etagere  jsonb;
  v_mouvs    jsonb;
  v_lignes   jsonb;
  v_nom      text;
begin
  if not public.admin_peut_partenaires() then
    raise exception 'Réservé aux administrateurs';
  end if;

  select business_name into v_nom from public.providers where id = p_provider_id;

  select coalesce(jsonb_agg(jsonb_build_object(
             'piece_code', s.piece_code,
             'libelle', pc.libelle,
             'famille_code', pc.famille_code,
             'etat', s.etat,
             'quantite', s.quantite,
             'mis_a_jour_le', s.mis_a_jour_le)
           order by pc.libelle, s.etat), '[]'::jsonb)
    into v_etagere
    from public.pro_stock_piece s
    join public.piece pc on pc.code = s.piece_code
   where s.provider_id = p_provider_id;

  select coalesce(jsonb_agg(jsonb_build_object(
             'id', m.id, 'piece_code', m.piece_code, 'etat', m.etat,
             'delta', m.delta, 'motif', m.motif, 'mission_id', m.mission_id,
             'client_request_id', m.client_request_id, 'cree_le', m.cree_le)
           order by m.cree_le desc), '[]'::jsonb)
    into v_mouvs
    from (select * from public.pro_stock_mouvement
           where provider_id = p_provider_id
           order by cree_le desc limit 50) m;

  select coalesce(jsonb_agg(jsonb_build_object(
             'id', l.id, 'mission_id', l.mission_id, 'piece_code', l.piece_code,
             'etat', l.etat, 'quantite', l.quantite, 'source', l.source,
             'annule_le', l.annule_le, 'cree_le', l.cree_le)
           order by l.cree_le desc), '[]'::jsonb)
    into v_lignes
    from public.pro_facture_piece_ligne l
   where l.provider_id = p_provider_id
     and l.annule_le is null;

  -- CHAQUE ouverture est auditée (point D) — même prestataire inconnu.
  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'admin_lire_stock_pro', p_provider_id::text,
          jsonb_build_object('existe', v_nom is not null,
                             'nb_pieces', jsonb_array_length(v_etagere),
                             'nb_mouvements', jsonb_array_length(v_mouvs),
                             'nb_lignes_facture', jsonb_array_length(v_lignes)));

  return jsonb_build_object(
    'provider_id', p_provider_id,
    'existe', v_nom is not null,
    'etagere', v_etagere,
    'mouvements', v_mouvs,
    'facture_lignes', v_lignes,
    'genere_le', now());
end;
$func$;

revoke all on function public.admin_lire_stock_pro(uuid) from public, anon;
grant execute on function public.admin_lire_stock_pro(uuid) to authenticated;

-- -----------------------------------------------------------------------------
-- 2. admin_traiter_proposition — l'acceptation d'une proposition 'piece'
--    crée la pièce dans public.piece ; permission via admin_peut_partenaires.
-- -----------------------------------------------------------------------------
create or replace function public.admin_traiter_proposition(
  p_proposition_id uuid,
  p_acceptee       boolean,
  p_motif          text default null
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_uid   uuid := auth.uid();
  v_type  text;
  v_lib   text;
  v_code  text;
  v_cree  text := null;
begin
  if not public.admin_peut_partenaires() then
    raise exception 'Réservé aux administrateurs';
  end if;
  if not p_acceptee and coalesce(btrim(p_motif), '') = '' then
    raise exception 'Un motif est requis pour refuser une proposition';
  end if;

  select type, libelle into v_type, v_lib
    from public.proposition_referentiel
   where id = p_proposition_id and statut = 'en_attente';
  if v_type is null then
    raise exception 'Proposition inconnue ou déjà traitée';
  end if;

  if p_acceptee and v_type = 'piece' then
    -- Création dans la liste de pièces MonTotem (point D) ; doublon refusé,
    -- la fusion avec alias reste possible (admin_fusionner_proposition).
    v_code := public.admin_slug_referentiel(v_lib);
    insert into public.piece (code, libelle, source, actif)
    values (v_code, v_lib, 'proposition:' || p_proposition_id::text, true)
    on conflict (code) do nothing;
    if not found then
      raise exception 'Une pièce avec ce code existe déjà (%). Utilisez la fusion.', v_code;
    end if;
    v_cree := 'piece:' || v_code;
  end if;

  update public.proposition_referentiel
     set statut      = case when p_acceptee then 'acceptee' else 'refusee' end,
         traitee_par = v_uid,
         traitee_le  = now(),
         motif_refus = case when p_acceptee then null else p_motif end
   where id = p_proposition_id
     and statut = 'en_attente';
  if not found then
    raise exception 'Proposition inconnue ou déjà traitée';
  end if;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'admin_traiter_proposition', p_proposition_id::text,
          jsonb_build_object('acceptee', p_acceptee, 'motif', p_motif,
                             'type', v_type, 'cree', v_cree));
end;
$func$;

revoke all on function public.admin_traiter_proposition(uuid, boolean, text)
  from public, anon;
grant execute on function public.admin_traiter_proposition(uuid, boolean, text)
  to authenticated;

-- -----------------------------------------------------------------------------
-- 3. mission_pieces_facture — lignes de facture « pièces » d'une mission,
--    pour le CLIENT et le prestataire de la mission (facture uniquement :
--    AUCUN stock, AUCUN prix tant que la règle n'est pas décidée).
-- -----------------------------------------------------------------------------
create or replace function public.mission_pieces_facture(p_mission_id uuid)
returns table (
  piece_code   text,
  libelle      text,
  etat         text,
  quantite     integer,
  source       text,
  annule_le    timestamptz,
  utilise_le   timestamptz
)
language sql
stable
security definer
set search_path = public, extensions
as $func$
  select l.piece_code,
         pc.libelle,
         l.etat,
         l.quantite,
         l.source,
         l.annule_le,
         l.cree_le
    from public.pro_facture_piece_ligne l
    join public.missions m on m.id = l.mission_id
    join public.piece pc on pc.code = l.piece_code
   where l.mission_id = p_mission_id
     and (m.client_id = auth.uid() or m.provider_id = auth.uid())
   order by l.cree_le;
$func$;

revoke all on function public.mission_pieces_facture(uuid) from public, anon;
grant execute on function public.mission_pieces_facture(uuid)
  to authenticated;

commit;
