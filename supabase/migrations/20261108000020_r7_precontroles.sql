-- =============================================================================
-- MONTOTEM — 20261108000020 : R7 point C — PRÉ-CONTRÔLES AUTOMATIQUES DES
-- JUSTIFICATIFS (avant toute lecture humaine).
--
-- Principe : AUCUNE confiance dans le type MIME ni dans le nom de fichier
-- envoyés par le client. Les contrôles réels (extension ↔ MIME ↔ premiers
-- octets, taille, quota) sont refaits côté serveur :
--   - la RPC pro_enregistrer_document (migration 06) vérifie déjà l'extension
--     ↔ MIME déclaré, la taille et le quota depuis app_config ;
--   - cette migration ajoute la VÉRIFICATION DES PREMIERS OCTETS (magic
--     bytes) + l'EMPREINTE SHA-256, exécutées par l'Edge Function
--     `pro-document-precheck` à l'enregistrement d'un justificatif, via la
--     RPC pro_precontrole_document (service_role uniquement).
-- Le statut 'en_verification' n'est posé qu'APRÈS passage du pré-contrôle.
--
-- Interface antivirus PRÉVUE (statut scan_*) mais AUCUN fournisseur
-- implémenté sans accord explicite : app_config 'pro.documents.antivirus.active'
-- = 0 ; tant qu'il vaut 1 sans moteur branché, la validation admin est
-- bloquée (le bouton Valider est désactivé côté app tant que scan <> 'scan_ok').
--
-- Empreinte SHA-256 : détecte le MÊME fichier soumis par plusieurs comptes ;
-- le doublon est SIGNALÉ à l'admin (doublon_signale + audit) SANS blocage
-- automatique.
--
-- Dossier incomplet / document expiré : renvoi AUTOMATIQUE au prestataire
-- avec motif (via pro_soumettre_dossier modifiée — même signature), sans
-- mobiliser un vérificateur.
--
-- ADDITIF : alter table ... add column if not exists ; create or replace
-- function (signatures conservées, sauf admin_valider_document qui est
-- recréée à l'identique avec la porte antivirus). Aucune donnée détruite.
-- =============================================================================

begin;
set local search_path = public, extensions;

-- -----------------------------------------------------------------------------
-- 1. app_config (idempotent, on conflict do nothing)
-- -----------------------------------------------------------------------------
insert into public.app_config (key, value_int, value_json, note) values
  ('pro.documents.precontrole.enabled', 0, null,
   'R7-C : pré-contrôle automatique (magic bytes + empreinte) à l''enregistrement d''un justificatif. 0 = coupé (l''Edge Function refuse de tourner). Activer APRÈS déploiement de l''Edge Function pro-document-precheck.'),
  ('pro.documents.antivirus.active', 0, null,
   'R7-C : interface antivirus PRÉVUE, aucun fournisseur implémenté (accord requis). Quand la clé vaut 1, la validation admin exige scan_statut = scan_ok.'),
  ('pro.onboarding.types_requis', null,
   '[]'::jsonb,
   'R7-C : codes justificatif_type exigés pour un dossier complet (JSON array, ex. ["cni"]). DÉFAUT [] : aucun code inventé — le référentiel justificatif_type n''est PAS seedé, l''admin le complète. Vide = aucune exigence.')
on conflict (key) do nothing;

-- -----------------------------------------------------------------------------
-- 2. Colonnes additives sur pro_document
-- -----------------------------------------------------------------------------
alter table public.pro_document
  add column if not exists empreinte        text,
  add column if not exists doublon_signale  boolean not null default false,
  add column if not exists precontrole_le   timestamptz,
  add column if not exists precontrole_ecarts jsonb,
  add column if not exists scan_statut      text not null default 'scan_non_requis'
      check (scan_statut in
        ('scan_non_requis', 'scan_en_attente', 'scan_ok', 'scan_refuse')),
  add column if not exists scan_le          timestamptz,
  add column if not exists scan_moteur      text;

create index if not exists pro_document_empreinte_idx
  on public.pro_document (empreinte) where empreinte is not null;

-- -----------------------------------------------------------------------------
-- 3. RPC pro_precontrole_document — appelée par l'Edge Function
--    (service_role UNIQUEMENT : le pré-contrôle n'est JAMAIS déclenchable
--    par le client, qui pourrait sinon marquer son propre dossier
--    'en_verification').
--
--    p_ecarts : liste des écarts détectés par la fonction (chaque élément
--    {controle, detail}). Non vide → refus automatique avec message
--    générique (aucun détail technique exposé au prestataire).
--
--    p_scan_statut : 'scan_en_attente' | 'scan_ok' | 'scan_refuse' (null =
--    inchangé — aucun moteur branché pour l'instant).
-- -----------------------------------------------------------------------------
create or replace function public.pro_precontrole_document(
  p_document_id uuid,
  p_empreinte   text default null,
  p_ecarts      jsonb default null,
  p_scan_statut text default null,
  p_scan_moteur text default null
)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_doc       public.pro_document;
  v_doublons  int;
begin
  -- Kill switch : tant que le pré-contrôle est coupé, aucune écriture.
  if coalesce((select c.value_int from public.app_config c
               where c.key = 'pro.documents.precontrole.enabled'), 0) <> 1 then
    raise exception 'Pré-contrôle désactivé';
  end if;

  if p_scan_statut is not null
     and p_scan_statut not in ('scan_en_attente', 'scan_ok', 'scan_refuse') then
    raise exception 'Statut de scan invalide';
  end if;

  select * into v_doc from public.pro_document d where d.id = p_document_id;
  if not found then
    raise exception 'Document inconnu';
  end if;

  -- Empreinte : format hex SHA-256 (64 caractères) si fournie.
  if p_empreinte is not null
     and p_empreinte !~ '^[0-9a-f]{64}$' then
    raise exception 'Empreinte invalide';
  end if;

  -- ÉCART → refus automatique, message générique (motif conservé pour
  -- l'admin dans precontrole_ecarts, jamais affiché au prestataire).
  if p_ecarts is not null and jsonb_typeof(p_ecarts) = 'array'
     and jsonb_array_length(p_ecarts) > 0 then
    update public.pro_document
       set statut = 'refuse',
           motif_refus = 'Document non conforme : renvoyez un fichier '
                       || 'lisible (photo nette ou PDF).',
           precontrole_le = now(),
           precontrole_ecarts = p_ecarts,
           updated_at = now()
     where id = p_document_id;
    insert into public.admin_audit_log (admin_id, action, cible, details)
    values (null, 'precontrole_refus', p_document_id::text,
            jsonb_build_object('provider_id', v_doc.provider_id,
                               'ecarts', p_ecarts));
    return 'refuse';
  end if;

  -- PASSE → statut 'en_verification' + empreinte.
  update public.pro_document
     set empreinte        = coalesce(p_empreinte, empreinte),
         precontrole_le   = now(),
         scan_statut      = coalesce(p_scan_statut, scan_statut),
         scan_le          = case when p_scan_statut is null
                                 then scan_le else now() end,
         scan_moteur      = coalesce(p_scan_moteur, scan_moteur),
         statut           = 'en_verification',
         updated_at       = now()
   where id = p_document_id;

  -- Doublon : le MÊME fichier (même empreinte) soumis par d'AUTRES comptes
  -- → signalé à l'admin (SANS blocage automatique).
  select count(*) into v_doublons
    from public.pro_document d2
   where d2.empreinte = coalesce(p_empreinte, v_doc.empreinte)
     and d2.provider_id <> v_doc.provider_id;
  if v_doublons > 0 then
    update public.pro_document
       set doublon_signale = true
     where id = p_document_id;
    insert into public.admin_audit_log (admin_id, action, cible, details)
    values (null, 'precontrole_doublon', p_document_id::text,
            jsonb_build_object('provider_id', v_doc.provider_id,
                               'empreinte', coalesce(p_empreinte, v_doc.empreinte),
                               'autres_comptes', v_doublons));
  end if;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (null, 'precontrole_passe', p_document_id::text,
          jsonb_build_object('provider_id', v_doc.provider_id,
                             'scan_statut',
                             coalesce(p_scan_statut, v_doc.scan_statut)));
  return 'en_verification';
end;
$func$;

revoke all on function public.pro_precontrole_document(uuid, text, jsonb, text, text)
  from public, anon, authenticated;
grant execute on function public.pro_precontrole_document(uuid, text, jsonb, text, text)
  to service_role;

-- -----------------------------------------------------------------------------
-- 4. pro_soumettre_dossier — recréée À L'IDENTIQUE (même signature) avec le
--    pré-contrôle du dossier : document expiré (date déclarée) et dossier
--    incomplet → renvoi AUTOMATIQUE au prestataire avec motif, sans
--    mobiliser un vérificateur.
-- -----------------------------------------------------------------------------
create or replace function public.pro_soumettre_dossier(
  p_client_request_id text default null
)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_uid  uuid := public.pro_onboarding_garde();
  v_req  text;
  v_etat text;
  v_manquants jsonb;
  v_expires int;
begin
  if p_client_request_id is not null and btrim(p_client_request_id) <> '' then
    if length(btrim(p_client_request_id)) > 120 then
      raise exception 'Identifiant de requête trop long (120 caractères maximum)';
    end if;
    v_req := btrim(p_client_request_id);
  end if;

  -- Idempotence : une requête déjà traitée renvoie l'état courant SANS
  -- nouvelle transition (replay réseau, outbox, double-clic).
  if v_req is not null then
    select etat into v_etat from public.pro_compte_etat
     where provider_id = v_uid and client_request_id = v_req;
    if v_etat is not null then
      return v_etat;
    end if;
  end if;

  select etat into v_etat from public.pro_compte_etat
   where provider_id = v_uid;
  if v_etat is null then
    raise exception 'Aucun dossier d''inscription trouvé — inscrivez-vous d''abord';
  end if;

  if v_etat in ('dossier_soumis', 'en_verification', 'verifie') then
    return v_etat;  -- déjà soumis (ou au-delà) : idempotent, sans effet
  end if;
  if v_etat = 'inscrit' then
    raise exception 'Confirmez d''abord votre contact (email ou téléphone)';
  end if;
  if v_etat = 'suspendu' then
    raise exception 'Compte suspendu';
  end if;
  if v_etat = 'refuse' then
    raise exception 'Votre dossier a été refusé — attendez la décision du service partenaires';
  end if;

  -- ── PRÉ-CONTRÔLE DU DOSSIER (R7-C) — uniquement quand activé ─────────────
  if coalesce((select c.value_int from public.app_config c
               where c.key = 'pro.documents.precontrole.enabled'), 0) = 1 then

    -- a) Documents expirés (date déclarée posée à la validation) : renvoyés
    --    automatiquement au prestataire (statut 'expire'), soumission bloquée.
    update public.pro_document
       set statut = 'expire',
           motif_refus = 'Document expiré : envoyez un document à jour.',
           updated_at = now()
     where provider_id = v_uid
       and expire_le is not null
       and expire_le < now()
       and statut in ('soumis', 'en_verification', 'valide');
    get diagnostics v_expires = row_count;
    if v_expires > 0 then
      raise exception 'Un de vos documents est expiré : envoyez-le à jour avant de soumettre votre dossier';
    end if;

    -- b) Dossier incomplet : types exigés (app_config, défaut [] — aucun
    --    code inventé) absents du dossier → renvoi automatique avec motif.
    select coalesce(
      jsonb_agg(to_jsonb(t.code) order by t.code), '[]'::jsonb)
      into v_manquants
    from jsonb_array_elements_text(
           coalesce((select c.value_json from public.app_config c
                     where c.key = 'pro.onboarding.types_requis'),
                    '[]'::jsonb)) as t(code)
    where not exists (
      select 1 from public.pro_document d
       where d.provider_id = v_uid
         and d.type_code = t.code
         and d.statut in ('soumis', 'en_verification', 'valide'));
    if jsonb_array_length(v_manquants) > 0 then
      raise exception 'Dossier incomplet : il manque le(s) justificatif(s) suivant(s) : %',
        (select string_agg(value #>> '{}', ', ')
           from jsonb_array_elements(v_manquants));
    end if;
  end if;

  perform set_config('app.motif_transition',
                     'Dossier soumis par le prestataire', true);
  update public.pro_compte_etat
     set etat = 'dossier_soumis',
         client_request_id = coalesce(v_req, client_request_id)
   where provider_id = v_uid;
  return 'dossier_soumis';
end;
$func$;

revoke all on function public.pro_soumettre_dossier(text) from public, anon;
grant execute on function public.pro_soumettre_dossier(text) to authenticated;

-- -----------------------------------------------------------------------------
-- 5. admin_valider_document — recréée À L'IDENTIQUE (même signature) avec la
--    porte antivirus : quand app_config 'pro.documents.antivirus.active' = 1,
--    la validation exige scan_statut = 'scan_ok' (le bouton Valider est
--    désactivé côté app tant que le scan n'est pas OK).
--    (La double validation et le conflit d'intérêt sont ajoutés au point D,
--    migration 20261108000021.)
-- -----------------------------------------------------------------------------
create or replace function public.admin_valider_document(
  p_document_id uuid,
  p_statut      text,
  p_motif_refus text default null,
  p_expire_le   timestamptz default null
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare v_uid uuid := auth.uid();
declare v_scan text;
begin
  if not public.is_admin() then
    raise exception 'Réservé aux administrateurs';
  end if;
  if p_statut not in ('en_verification', 'valide', 'refuse', 'expire') then
    raise exception 'Statut invalide';
  end if;
  if p_statut = 'refuse' and coalesce(btrim(p_motif_refus), '') = '' then
    raise exception 'Un motif est requis pour refuser un document';
  end if;

  -- Porte antivirus (R7-C) : interface prévue, aucun fournisseur sans accord.
  if p_statut = 'valide'
     and coalesce((select c.value_int from public.app_config c
                   where c.key = 'pro.documents.antivirus.active'), 0) = 1 then
    select scan_statut into v_scan
      from public.pro_document where id = p_document_id;
    if v_scan is distinct from 'scan_ok' then
      raise exception 'Scan antivirus requis avant validation (statut actuel : %)',
        coalesce(v_scan, 'inconnu');
    end if;
  end if;

  update public.pro_document
     set statut      = p_statut,
         verifie_par = v_uid,
         verifie_le  = now(),
         motif_refus = p_motif_refus,
         expire_le   = p_expire_le,
         updated_at  = now()
   where id = p_document_id;
  if not found then
    raise exception 'Document inconnu';
  end if;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'admin_valider_document', p_document_id::text,
          jsonb_build_object('statut', p_statut, 'motif', p_motif_refus));
end;
$func$;

revoke all on function public.admin_valider_document(uuid, text, text, timestamptz)
  from public, anon;
grant execute on function public.admin_valider_document(uuid, text, text, timestamptz)
  to authenticated;

commit;
