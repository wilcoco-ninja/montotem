-- ============================================================================
-- MONTOTEM — 20261108000018 : R7 A — États du compte prestataire
-- (machine à états sécurisée, flag 'pro.onboarding_v2.enabled' = 0 par défaut).
--
-- Principe R7 : inscription ≠ vérification ≠ visibilité. La vérification est
-- ASYNCHRONE : un afflux d'inscriptions crée une file d'attente, jamais un
-- blocage. Aucune décision de sécurité côté client : tout est imposé par le
-- serveur (RLS, RPC security definer, triggers).
--
-- Contenu :
--   1. app_config : flag 'pro.onboarding_v2.enabled' = 0, délai de traitement
--      affiché 72 h, visibilité « déclaré » limitée au niveau 1 (VALIDÉ),
--      limite de re-soumissions 3 (VALIDÉ), délai entre deux re-soumissions
--      7 jours (défaut PROPOSÉ — validation humaine) ;
--   2. pro_onboarding_flag() / pro_onboarding_garde() : kill switch + garde
--      commune (auth.uid(), prestataire existant, refus d'un prestataire
--      suspendu via profiles.is_suspended — convention 034/062) ;
--   3. tables pro_compte_etat + pro_compte_etat_histo, RLS dès la création
--      (lecture propriétaire + admin, AUCUNE écriture directe — RPC only) ;
--   4. TRIGGER de machine à états : seules les transitions autorisées passent,
--      toute transition interdite lève une exception FR ; chaque transition
--      écrit une ligne d'historique (ancien, nouveau, acteur, rôle, motif,
--      date). Le prestataire ne peut jamais dépasser « dossier_soumis » ;
--   5. trigger d'initialisation AFTER INSERT sur providers (nouveaux
--      prestataires : « inscrit », ou « contact_confirme » si leur téléphone
--      ou email est déjà confirmé dans auth.users) + BACKFILL idempotent des
--      prestataires existants (personne n'est mis à « vérifié » ; invisible
--      tant que le flag vaut 0) ;
--   6. pro_soumettre_dossier : RPC prestataire (contact_confirme →
--      dossier_soumis, idempotence client_request_id) ;
--   7. RPC admin (admin_peut_partenaires, audit admin_audit_log) :
--      admin_passer_en_verification, admin_verifier_compte,
--      admin_refuser_compte(motif obligatoire), admin_ressoumettre_apres_refus
--      (refuse → contact_confirme, limite + délai en app_config),
--      admin_reouvrir_dossier (refuse → en_verification : EXCEPTION, motif
--      obligatoire — la fraude passe par suspendu, pas par refuse),
--      admin_suspendre_compte (depuis tout état, motif obligatoire),
--      admin_reactiver_compte (état choisi par l'admin, état antérieur
--      proposé par défaut, motif obligatoire ; retour direct à « vérifié »
--      interdit : seconde validation exigée via en_verification).
--
-- Transitions autorisées (machine à états) :
--   inscrit → contact_confirme → dossier_soumis → en_verification
--     → verifie | refuse
--   refuse → contact_confirme (re-soumission, limitée) | en_verification
--     (exception admin, motif obligatoire)
--   tout état → suspendu (admin)
--   suspendu → inscrit | contact_confirme | dossier_soumis |
--     en_verification | refuse (choix admin ; JAMAIS verifie directement)
-- ============================================================================
begin;
set local search_path = public, extensions;

-- -----------------------------------------------------------------------------
-- 1. app_config — toutes les valeurs sont modifiables à chaud, rien n'est codé
--    en dur dans les fonctions.
-- -----------------------------------------------------------------------------
insert into public.app_config (key, value_int, note) values
  ('pro.onboarding_v2.enabled', 0,
   'R7 — inscription, vérification et visibilité du prestataire (0 = désactivé)'),
  ('pro.onboarding.delai_traitement_h', 72,
   'R7 — délai de traitement d''un dossier AFFICHÉ au prestataire (heures)'),
  ('pro.onboarding.visibilite_declare_niveau_max', 1,
   'R7 — la visibilité « déclaré » n''est autorisée que pour les pannes de niveau ≤ cette valeur'),
  ('pro.onboarding.ressoumissions_max', 3,
   'R7 — nombre maximum de re-soumissions après un refus de dossier'),
  ('pro.onboarding.ressoumission_delai_jours', 7,
   'R7 — délai d''attente minimum entre deux re-soumissions après refus (défaut PROPOSÉ, validation humaine)')
on conflict (key) do nothing;

-- -----------------------------------------------------------------------------
-- 2. Flag et garde commune.
-- -----------------------------------------------------------------------------
create or replace function public.pro_onboarding_flag()
returns boolean
language sql
stable
security definer
set search_path = public, extensions
as $func$
  select coalesce((select c.value_int from public.app_config c
                    where c.key = 'pro.onboarding_v2.enabled'), 0) = 1;
$func$;

create or replace function public.pro_onboarding_garde()
returns uuid
language plpgsql
stable
security definer
set search_path = public, extensions
as $func$
declare v_uid uuid := auth.uid();
begin
  if not public.pro_onboarding_flag() then
    raise exception 'La fonctionnalité est actuellement désactivée';
  end if;
  if v_uid is null then
    raise exception 'Non connecté';
  end if;
  if not exists (select 1 from public.providers pr where pr.id = v_uid) then
    raise exception 'Réservé aux prestataires';
  end if;
  -- Prestataire suspendu : aucun mouvement (convention 034_fn_missions).
  if exists (select 1 from public.profiles pf
             where pf.id = v_uid and pf.is_suspended) then
    raise exception 'Compte suspendu';
  end if;
  return v_uid;
end;
$func$;

-- -----------------------------------------------------------------------------
-- 3. Tables (RLS dès la création, écriture RPC-only).
-- -----------------------------------------------------------------------------
create table if not exists public.pro_compte_etat (
  provider_id       uuid primary key references public.profiles(id)
                    on delete cascade,
  etat              text not null
                    check (etat in ('inscrit', 'contact_confirme',
                                    'dossier_soumis', 'en_verification',
                                    'verifie', 'suspendu', 'refuse')),
  maj_le            timestamptz not null default now(),
  maj_par           uuid references public.profiles(id),
  client_request_id text
);

create table if not exists public.pro_compte_etat_histo (
  id           bigint generated always as identity primary key,
  provider_id  uuid not null references public.profiles(id) on delete cascade,
  ancien_etat  text,
  nouveau_etat text not null,
  acteur       uuid references public.profiles(id),
  acteur_role  text not null default 'systeme'
               check (acteur_role in ('prestataire', 'admin', 'systeme')),
  motif        text,
  cree_le      timestamptz not null default now()
);

create index if not exists pro_compte_etat_histo_provider_idx
  on public.pro_compte_etat_histo (provider_id, cree_le desc);

alter table public.pro_compte_etat enable row level security;
alter table public.pro_compte_etat_histo enable row level security;

-- Lecture : le prestataire voit SON état, l'admin voit tout.
-- Aucune politique d'écriture : INSERT/UPDATE/DELETE directs refusés
-- (seules les RPC security definer écrivent).
drop policy if exists pro_compte_etat_lecture on public.pro_compte_etat;
create policy pro_compte_etat_lecture on public.pro_compte_etat
  for select to authenticated
  using (provider_id = auth.uid() or public.is_admin());

drop policy if exists pro_compte_etat_histo_lecture on public.pro_compte_etat_histo;
create policy pro_compte_etat_histo_lecture on public.pro_compte_etat_histo
  for select to authenticated
  using (provider_id = auth.uid() or public.is_admin());

revoke all on public.pro_compte_etat from public, anon, authenticated;
revoke all on public.pro_compte_etat_histo from public, anon, authenticated;
grant select on public.pro_compte_etat to authenticated;
grant select on public.pro_compte_etat_histo to authenticated;

-- Idempotence par requête client (convention 20261108000010).
create unique index if not exists uq_pro_compte_etat_client_request
  on public.pro_compte_etat (provider_id, client_request_id)
  where client_request_id is not null;

-- -----------------------------------------------------------------------------
-- 4. TRIGGER de machine à états — toute transition interdite lève une
--    exception ; chaque transition écrit une ligne d'historique. Le motif est
--    transmis par les RPC via set_config('app.motif_transition', ..., true).
-- -----------------------------------------------------------------------------
create or replace function public.pro_compte_etat_machine()
returns trigger
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_acteur uuid := auth.uid();
  v_role   text;
  v_motif  text := nullif(btrim(coalesce(current_setting('app.motif_transition', true), '')), '');
begin
  -- Pas un changement d'état : rien à valider ni à journaliser.
  if new.etat = old.etat then
    return new;
  end if;

  if v_acteur is null then
    v_role := 'systeme';
  elsif public.admin_peut_partenaires() then
    v_role := 'admin';
  else
    v_role := 'prestataire';
  end if;

  -- Le prestataire ne peut JAMAIS dépasser « dossier_soumis » lui-même.
  if v_role = 'prestataire' then
    if not ((old.etat = 'inscrit' and new.etat = 'contact_confirme')
            or (old.etat = 'contact_confirme' and new.etat = 'dossier_soumis')) then
      raise exception 'Transition d''état non autorisée pour un prestataire';
    end if;
  else
    -- Admin ou système : matrice complète de la machine à états.
    if not (
         (old.etat = 'inscrit'          and new.etat in ('contact_confirme'))
      or (old.etat = 'contact_confirme' and new.etat in ('dossier_soumis'))
      or (old.etat = 'dossier_soumis'   and new.etat in ('en_verification'))
      or (old.etat = 'en_verification'  and new.etat in ('verifie', 'refuse'))
      or (new.etat = 'suspendu'         and old.etat <> 'suspendu')
      or (old.etat = 'refuse'           and new.etat in ('contact_confirme',
                                                       'en_verification'))
      or (old.etat = 'suspendu' and new.etat in ('inscrit', 'contact_confirme',
                                                 'dossier_soumis',
                                                 'en_verification', 'refuse'))
    ) then
      raise exception 'Transition d''état non autorisée (% vers %)',
        old.etat, new.etat;
    end if;
  end if;

  -- Historique systématique : ancien, nouveau, acteur, rôle, motif, date.
  insert into public.pro_compte_etat_histo
    (provider_id, ancien_etat, nouveau_etat, acteur, acteur_role, motif)
  values
    (old.provider_id, old.etat, new.etat, v_acteur, v_role, v_motif);

  new.maj_le  := now();
  new.maj_par := v_acteur;
  return new;
end;
$func$;

drop trigger if exists trg_pro_compte_etat_machine on public.pro_compte_etat;
create trigger trg_pro_compte_etat_machine
  before update on public.pro_compte_etat
  for each row execute function public.pro_compte_etat_machine();

-- -----------------------------------------------------------------------------
-- 5. Initialisation : tout NOUVEAU prestataire démarre à « inscrit » (ou
--    « contact_confirme » si son téléphone/email est déjà confirmé dans
--    auth.users). Personne n'est jamais initialisé à « vérifié ».
-- -----------------------------------------------------------------------------
create or replace function public.pro_compte_etat_init()
returns trigger
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_confirme boolean := false;
begin
  select coalesce(u.phone_confirmed_at is not null
                  or u.email_confirmed_at is not null, false)
    into v_confirme
    from auth.users u where u.id = new.id;

  insert into public.pro_compte_etat (provider_id, etat, maj_par)
  values (new.id,
          case when v_confirme then 'contact_confirme' else 'inscrit' end,
          null)
  on conflict (provider_id) do nothing;

  insert into public.pro_compte_etat_histo
    (provider_id, ancien_etat, nouveau_etat, acteur, acteur_role, motif)
  select new.id, null,
         case when v_confirme then 'contact_confirme' else 'inscrit' end,
         null, 'systeme', 'Initialisation de l''état du compte'
   where not exists (select 1 from public.pro_compte_etat_histo h
                      where h.provider_id = new.id);

  return new;
end;
$func$;

drop trigger if exists trg_pro_compte_etat_init on public.providers;
create trigger trg_pro_compte_etat_init
  after insert on public.providers
  for each row execute function public.pro_compte_etat_init();

-- Backfill IDEMPOTENT des prestataires existants (état « inscrit », ou
-- « contact_confirme » si contact déjà confirmé — jamais « vérifié »).
insert into public.pro_compte_etat (provider_id, etat)
select p.id,
       case when u.phone_confirmed_at is not null
                 or u.email_confirmed_at is not null
            then 'contact_confirme' else 'inscrit' end
  from public.providers p
  left join auth.users u on u.id = p.id
on conflict (provider_id) do nothing;

insert into public.pro_compte_etat_histo
  (provider_id, ancien_etat, nouveau_etat, acteur, acteur_role, motif)
select e.provider_id, null, e.etat, null, 'systeme',
       'Initialisation R7 (backfill migration)'
  from public.pro_compte_etat e
 where not exists (select 1 from public.pro_compte_etat_histo h
                    where h.provider_id = e.provider_id);

-- -----------------------------------------------------------------------------
-- 6. RPC prestataire : soumission du dossier (contact_confirme →
--    dossier_soumis). C'est le SEUL état que le prestataire pose lui-même.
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
-- 7. RPC admin — permission admin_peut_partenaires(), audit admin_audit_log,
--    flag kill switch. Un helper interne porte la transition + l'audit.
-- -----------------------------------------------------------------------------
create or replace function public.pro_onboarding_admin_transition(
  p_provider_id uuid,
  p_attendus    text[],
  p_nouvel      text,
  p_action      text,
  p_motif       text default null
)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_etat text;
begin
  if not public.pro_onboarding_flag() then
    raise exception 'La fonctionnalité est actuellement désactivée';
  end if;
  if not public.admin_peut_partenaires() then
    raise exception 'Réservé aux administrateurs';
  end if;
  if p_provider_id is null then
    raise exception 'Prestataire inconnu';
  end if;

  select etat into v_etat from public.pro_compte_etat
   where provider_id = p_provider_id;
  if v_etat is null then
    raise exception 'Aucun dossier d''inscription pour ce prestataire';
  end if;
  if not (v_etat = any (p_attendus)) then
    raise exception 'Transition impossible depuis l''état actuel du dossier (%)',
      v_etat;
  end if;

  perform set_config('app.motif_transition',
                     coalesce(nullif(btrim(coalesce(p_motif, '')), ''),
                              p_action),
                     true);
  update public.pro_compte_etat
     set etat = p_nouvel
   where provider_id = p_provider_id;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (auth.uid(), p_action, p_provider_id::text,
          jsonb_build_object('ancien_etat', v_etat,
                             'nouvel_etat', p_nouvel,
                             'motif', p_motif));
  return p_nouvel;
end;
$func$;

revoke all on function public.pro_onboarding_admin_transition(
  uuid, text[], text, text, text) from public, anon, authenticated;

-- 7a. dossier_soumis → en_verification.
create or replace function public.admin_passer_en_verification(
  p_provider_id uuid
)
returns text
language sql
security definer
set search_path = public, extensions
as $func$
  select public.pro_onboarding_admin_transition(
    p_provider_id, array['dossier_soumis'], 'en_verification',
    'admin_passer_en_verification', null);
$func$;

-- 7b. en_verification → verifie.
create or replace function public.admin_verifier_compte(
  p_provider_id uuid,
  p_motif       text default null
)
returns text
language sql
security definer
set search_path = public, extensions
as $func$
  select public.pro_onboarding_admin_transition(
    p_provider_id, array['en_verification'], 'verifie',
    'admin_verifier_compte', p_motif);
$func$;

-- 7c. en_verification → refuse (motif OBLIGATOIRE).
create or replace function public.admin_refuser_compte(
  p_provider_id uuid,
  p_motif       text
)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $func$
begin
  if p_motif is null or btrim(p_motif) = '' then
    raise exception 'Un motif de refus est obligatoire';
  end if;
  return public.pro_onboarding_admin_transition(
    p_provider_id, array['en_verification'], 'refuse',
    'admin_refuser_compte', btrim(p_motif));
end;
$func$;

-- 7d. refuse → contact_confirme : re-soumission d'un dossier corrigé.
--     Limite (3 par défaut) et délai d'attente entre deux re-soumissions
--     lus dans app_config.
create or replace function public.admin_ressoumettre_apres_refus(
  p_provider_id uuid,
  p_motif       text default null
)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_max      integer := coalesce((select value_int from public.app_config
                                   where key = 'pro.onboarding.ressoumissions_max'), 3);
  v_delai    integer := coalesce((select value_int from public.app_config
                                   where key = 'pro.onboarding.ressoumission_delai_jours'), 7);
  v_nb       integer;
  v_derniere timestamptz;
begin
  select count(*), max(cree_le) into v_nb, v_derniere
    from public.pro_compte_etat_histo
   where provider_id = p_provider_id
     and ancien_etat = 'refuse' and nouveau_etat = 'contact_confirme';

  if v_nb >= v_max then
    raise exception 'Nombre maximum de re-soumissions atteint (%)', v_max;
  end if;
  if v_derniere is not null
     and now() < v_derniere + make_interval(days => v_delai) then
    raise exception 'Veuillez patienter (%) avant de soumettre à nouveau ce dossier',
      v_delai || ' jours';
  end if;

  return public.pro_onboarding_admin_transition(
    p_provider_id, array['refuse'], 'contact_confirme',
    'admin_ressoumettre_apres_refus', p_motif);
end;
$func$;

-- 7e. refuse → en_verification : EXCEPTION (réouverture directe), motif
--     OBLIGATOIRE. La fraude passe par « suspendu », pas par « refuse ».
create or replace function public.admin_reouvrir_dossier(
  p_provider_id uuid,
  p_motif       text
)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $func$
begin
  if p_motif is null or btrim(p_motif) = '' then
    raise exception 'Un motif est obligatoire pour rouvrir un dossier refusé';
  end if;
  return public.pro_onboarding_admin_transition(
    p_provider_id, array['refuse'], 'en_verification',
    'admin_reouvrir_dossier', btrim(p_motif));
end;
$func$;

-- 7f. tout état → suspendu (motif OBLIGATOIRE, audit).
create or replace function public.admin_suspendre_compte(
  p_provider_id uuid,
  p_motif       text
)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $func$
begin
  if p_motif is null or btrim(p_motif) = '' then
    raise exception 'Un motif de suspension est obligatoire';
  end if;
  return public.pro_onboarding_admin_transition(
    p_provider_id,
    array['inscrit', 'contact_confirme', 'dossier_soumis',
          'en_verification', 'verifie', 'refuse'],
    'suspendu', 'admin_suspendre_compte', btrim(p_motif));
end;
$func$;

-- 7g. suspendu → état choisi par l'admin (l'état antérieur à la suspension
--     est proposé par défaut). Motif OBLIGATOIRE, audité. Retour DIRECT à
--     « vérifié » INTERDIT : seconde validation exigée (repassez par
--     en_verification puis admin_verifier_compte).
create or replace function public.admin_reactiver_compte(
  p_provider_id uuid,
  p_etat_cible  text default null,
  -- défaut null requis par PostgreSQL (paramètre APRÈS un paramètre à
  -- valeur par défaut) ; le motif reste OBLIGATOIRE — le contrôle runtime
  -- ci-dessous refuse toute réactivation sans motif.
  p_motif       text default null
)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_cible text;
begin
  if p_motif is null or btrim(p_motif) = '' then
    raise exception 'Un motif de réactivation est obligatoire';
  end if;

  v_cible := coalesce(nullif(btrim(coalesce(p_etat_cible, '')), ''),
                      (select h.ancien_etat
                         from public.pro_compte_etat_histo h
                        where h.provider_id = p_provider_id
                          and h.nouveau_etat = 'suspendu'
                        order by h.cree_le desc
                        limit 1));

  if v_cible is null or v_cible not in
     ('inscrit', 'contact_confirme', 'dossier_soumis',
      'en_verification', 'verifie', 'refuse') then
    raise exception 'État cible invalide';
  end if;
  if v_cible = 'verifie' then
    raise exception 'Pour revenir à « vérifié », repassez par la vérification du dossier (en_verification) — seconde validation exigée';
  end if;

  return public.pro_onboarding_admin_transition(
    p_provider_id, array['suspendu'], v_cible,
    'admin_reactiver_compte', btrim(p_motif));
end;
$func$;

revoke all on function public.admin_passer_en_verification(uuid)
  from public, anon;
revoke all on function public.admin_verifier_compte(uuid, text)
  from public, anon;
revoke all on function public.admin_refuser_compte(uuid, text)
  from public, anon;
revoke all on function public.admin_ressoumettre_apres_refus(uuid, text)
  from public, anon;
revoke all on function public.admin_reouvrir_dossier(uuid, text)
  from public, anon;
revoke all on function public.admin_suspendre_compte(uuid, text)
  from public, anon;
revoke all on function public.admin_reactiver_compte(uuid, text, text)
  from public, anon;

grant execute on function public.admin_passer_en_verification(uuid)
  to authenticated;
grant execute on function public.admin_verifier_compte(uuid, text)
  to authenticated;
grant execute on function public.admin_refuser_compte(uuid, text)
  to authenticated;
grant execute on function public.admin_ressoumettre_apres_refus(uuid, text)
  to authenticated;
grant execute on function public.admin_reouvrir_dossier(uuid, text)
  to authenticated;
grant execute on function public.admin_suspendre_compte(uuid, text)
  to authenticated;
grant execute on function public.admin_reactiver_compte(uuid, text, text)
  to authenticated;

revoke all on function public.pro_onboarding_flag() from public, anon;
revoke all on function public.pro_onboarding_garde() from public, anon;
grant execute on function public.pro_onboarding_flag() to authenticated;
grant execute on function public.pro_onboarding_garde() to authenticated;

commit;
