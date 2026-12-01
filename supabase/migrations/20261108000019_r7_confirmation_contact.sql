-- ============================================================================
-- MONTOTEM — 20261108000019 : R7 B — Confirmation du contact (email ou SMS)
-- derrière le flag 'pro.onboarding_v2.enabled' (= 0 par défaut).
--
-- PRINCIPE : la confirmation du contact prouve l'ACCÈS au numéro ou à l'email,
-- PAS l'identité — elle ne donne aucun badge et n'augmente aucune visibilité.
--
-- OTP NATIF SUPABASE AUTH (aucun système de code maison) :
--   - l'application utilise signInWithOtp (SMS, WhatsApp ou email) puis
--     verifyOTP — déjà branchées dans quick_auth_service.dart ;
--   - le code n'est JAMAIS stocké chez nous (géré et hashé par Supabase
--     Auth) : la comparaison à temps constant est de facto garantie côté
--     Supabase, et aucun code ne peut fuiter de la base MonTotem ;
--   - l'expiration (10 min) et la fréquence d'envoi natives se règlent au
--     Dashboard Supabase (Authentication) — les clés app_config ci-dessous
--     les DOCUMENTENT et pilotent notre couche anti-abus SQL.
--
-- Couche anti-abus SQL (maîtrise du coût SMS) :
--   - pro_inscription_tentative : HASHES UNIQUEMENT (HMAC-SHA-256 via
--     pgcrypto — pgcrypto est activé depuis la migration 001). Aucune donnée
--     en clair, jamais dans les logs ;
--   - pro_noter_tentative_otp : appelé par l'app AVANT chaque envoi natif et
--     après chaque essai de vérification ; applique le délai minimum entre
--     deux renvois, les plafonds par jour (identifiant / appareil / IP) et
--     le blocage temporaire après trop d'échecs. Accessible à anon car le
--     flux d'inscription est PRÉ-authentification (grant explicite, fonction
--     security definer à search_path épinglé) ;
--   - pro_confirmer_contact : appelé APRÈS un verifyOTP natif réussi ; lit le
--     contact confirmé dans auth.users (JAMAIS fourni par le client),
--     enregistre la tentative et pose la transition
--     inscrit → contact_confirme via la machine à états (migration
--     20261108000018) ;
--   - messages d'erreur GÉNÉRIQUES : aucune énumération de comptes existants ;
--   - ip_hash est RÉSERVÉ (PostgREST n'expose pas l'IP du client à SQL) : la
--     colonne existe, restera à null jusqu'à une future Edge Function.
-- ============================================================================
begin;
set local search_path = public, extensions;

-- -----------------------------------------------------------------------------
-- 1. app_config — règles anti-abus et délais (modifiables à chaud).
-- -----------------------------------------------------------------------------
insert into public.app_config (key, value_int, note) values
  ('pro.onboarding.otp.expiration_s', 600,
   'R7 B — expiration du code OTP : 10 minutes (DOCUMENTÉ — réglé aussi au Dashboard Supabase Auth)'),
  ('pro.onboarding.otp.essais_max', 5,
   'R7 B — nombre d''essais de vérification maximum avant blocage temporaire'),
  ('pro.onboarding.otp.blocage_min', 15,
   'R7 B — durée du blocage temporaire après trop d''essais (minutes)'),
  ('pro.onboarding.otp.renvoi_delai_s', 60,
   'R7 B — délai minimum entre deux envois de code (secondes)'),
  ('pro.onboarding.otp.plafond_jour_identifiant', 10,
   'R7 B — plafond d''envois/jour par numéro ou email (maîtrise du coût SMS)'),
  ('pro.onboarding.otp.plafond_jour_appareil', 20,
   'R7 B — plafond d''envois/jour par appareil'),
  ('pro.onboarding.otp.plafond_jour_ip', 30,
   'R7 B — plafond d''envois/jour par IP (actif quand ip_hash est alimenté — réservé Edge Function)')
on conflict (key) do nothing;

-- -----------------------------------------------------------------------------
-- 2. pro_inscription_tentative — détection des inscriptions de masse.
--    HASHES UNIQUEMENT (HMAC-SHA-256) : identifiant, appareil, IP.
-- -----------------------------------------------------------------------------
create table if not exists public.pro_inscription_tentative (
  id                bigint generated always as identity primary key,
  identifiant_hash  text not null,
  appareil_hash     text,
  ip_hash           text,
  type              text not null check (type in ('envoi', 'verification')),
  canal             text check (canal in ('sms', 'whatsapp', 'email')),
  resultat          text not null
                    check (resultat in ('succes', 'echec', 'refuse_quota',
                                        'blocage')),
  cree_le           timestamptz not null default now()
);

create index if not exists pro_inscription_tentative_identifiant_idx
  on public.pro_inscription_tentative (identifiant_hash, cree_le desc);
create index if not exists pro_inscription_tentative_appareil_idx
  on public.pro_inscription_tentative (appareil_hash, cree_le desc)
  where appareil_hash is not null;
create index if not exists pro_inscription_tentative_ip_idx
  on public.pro_inscription_tentative (ip_hash, cree_le desc)
  where ip_hash is not null;

alter table public.pro_inscription_tentative enable row level security;

-- Lecture réservée à l'admin (les hashes ne servent qu'à l'analyse anti-abus).
-- Aucune politique d'écriture : RPC only.
drop policy if exists pro_inscription_tentative_lecture_admin
  on public.pro_inscription_tentative;
create policy pro_inscription_tentative_lecture_admin
  on public.pro_inscription_tentative
  for select to authenticated
  using (public.is_admin());

revoke all on public.pro_inscription_tentative from public, anon, authenticated;
grant select on public.pro_inscription_tentative to authenticated;

-- -----------------------------------------------------------------------------
-- 3. Hash HMAC-SHA-256 (pgcrypto). La clé est une constante du corps de
--    fonction (source lisible uniquement par le propriétaire/admin de la base,
--    jamais exposée par l'API PostgREST) : un hash seul est inexploitable
--    sans la clé. Aucune donnée en clair n'est stockée ni journalisée.
-- -----------------------------------------------------------------------------
create or replace function public.pro_hash_r7(p_valeur text)
returns text
language sql
immutable
set search_path = public, extensions
as $func$
  select encode(
    hmac(convert_to(coalesce(p_valeur, ''), 'UTF8'),
         convert_to('montotem-r7-anti-abus-2026', 'UTF8'),
         'sha256'),
    'hex');
$func$;

revoke all on function public.pro_hash_r7(text) from public, anon;
grant execute on function public.pro_hash_r7(text) to authenticated;

-- -----------------------------------------------------------------------------
-- 4. Normalisation du contact (téléphone E.164 / email minuscule) — la valeur
--    normalisée n'est utilisée que transient, JAMAIS stockée ni journalisée.
-- -----------------------------------------------------------------------------
create or replace function public.pro_norm_contact_r7(
  p_identifiant text,
  p_canal       text
)
returns text
language sql
immutable
set search_path = public, extensions
as $func$
  select case
    when p_canal in ('sms', 'whatsapp') then
      case
        when nullif(btrim(coalesce(p_identifiant, '')), '') is null then ''
        when left(regexp_replace(btrim(p_identifiant), '[^+0-9]', '', 'g'), 1) = '+'
          then regexp_replace(btrim(p_identifiant), '[^+0-9]', '', 'g')
        else '+' || regexp_replace(btrim(p_identifiant), '[^+0-9]', '', 'g')
      end
    else lower(btrim(coalesce(p_identifiant, '')))
  end;
$func$;

revoke all on function public.pro_norm_contact_r7(text, text)
  from public, anon;
grant execute on function public.pro_norm_contact_r7(text, text)
  to authenticated;

-- -----------------------------------------------------------------------------
-- 5. pro_noter_tentative_otp — appelé AVANT chaque envoi natif (type 'envoi',
--    l'app ne doit envoyer que si la fonction retourne true) et après chaque
--    essai de vérification (type 'verification'). Applique :
--      - le blocage temporaire après trop d'échecs de vérification ;
--      - le délai minimum entre deux renvois ;
--      - les plafonds par jour : identifiant, appareil, IP (si alimenté).
--    Messages GÉNÉRIQUES (aucune énumération de comptes).
-- -----------------------------------------------------------------------------
create or replace function public.pro_noter_tentative_otp(
  p_identifiant   text,
  p_type          text,
  p_canal         text,
  p_resultat      text,
  p_appareil_hash text default null
)
returns boolean
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_uid         uuid := auth.uid();
  v_ident       text := public.pro_norm_contact_r7(p_identifiant, p_canal);
  v_idh         text;
  v_app         text;
  v_essais_max  integer := coalesce((select value_int from public.app_config
                                     where key = 'pro.onboarding.otp.essais_max'), 5);
  v_blocage_min integer := coalesce((select value_int from public.app_config
                                     where key = 'pro.onboarding.otp.blocage_min'), 15);
  v_renvoi_s    integer := coalesce((select value_int from public.app_config
                                     where key = 'pro.onboarding.otp.renvoi_delai_s'), 60);
  v_pl_ident    integer := coalesce((select value_int from public.app_config
                                     where key = 'pro.onboarding.otp.plafond_jour_identifiant'), 10);
  v_pl_app      integer := coalesce((select value_int from public.app_config
                                     where key = 'pro.onboarding.otp.plafond_jour_appareil'), 20);
  v_pl_ip       integer := coalesce((select value_int from public.app_config
                                     where key = 'pro.onboarding.otp.plafond_jour_ip'), 30);
  v_nb          integer;
  v_dernier     timestamptz;
begin
  if p_type not in ('envoi', 'verification')
     or p_canal not in ('sms', 'whatsapp', 'email')
     or p_resultat not in ('succes', 'echec') then
    raise exception 'Demande invalide';
  end if;
  if v_ident = '' then
    raise exception 'Contact manquant';
  end if;

  v_idh := public.pro_hash_r7(v_ident);
  v_app := case when nullif(btrim(coalesce(p_appareil_hash, '')), '') is null
                then null
                else public.pro_hash_r7(btrim(p_appareil_hash)) end;

  -- Blocage temporaire : trop d'échecs de vérification récents.
  select count(*), max(cree_le) into v_nb, v_dernier
    from public.pro_inscription_tentative
   where identifiant_hash = v_idh
     and type = 'verification' and resultat = 'echec'
     and cree_le > now() - interval '24 hours';
  if v_nb >= v_essais_max and v_dernier is not null
     and now() < v_dernier + make_interval(mins => v_blocage_min) then
    insert into public.pro_inscription_tentative
      (identifiant_hash, appareil_hash, ip_hash, type, canal, resultat)
    values (v_idh, v_app, null, p_type, p_canal, 'blocage');
    raise exception 'Trop de tentatives. Réessayez plus tard.';
  end if;

  if p_type = 'envoi' then
    -- Délai minimum entre deux renvois.
    select max(cree_le) into v_dernier
      from public.pro_inscription_tentative
     where identifiant_hash = v_idh and type = 'envoi';
    if v_dernier is not null
       and now() < v_dernier + make_interval(secs => v_renvoi_s) then
      insert into public.pro_inscription_tentative
        (identifiant_hash, appareil_hash, ip_hash, type, canal, resultat)
      values (v_idh, v_app, null, 'envoi', p_canal, 'refuse_quota');
      raise exception 'Patientez un instant avant de demander un nouveau code.';
    end if;

    -- Plafond / jour par identifiant.
    select count(*) into v_nb
      from public.pro_inscription_tentative
     where identifiant_hash = v_idh and type = 'envoi'
       and cree_le >= date_trunc('day', now());
    if v_nb >= v_pl_ident then
      insert into public.pro_inscription_tentative
        (identifiant_hash, appareil_hash, ip_hash, type, canal, resultat)
      values (v_idh, v_app, null, 'envoi', p_canal, 'refuse_quota');
      raise exception 'Trop de tentatives aujourd''hui. Réessayez demain.';
    end if;

    -- Plafond / jour par appareil.
    if v_app is not null then
      select count(*) into v_nb
        from public.pro_inscription_tentative
       where appareil_hash = v_app and type = 'envoi'
         and cree_le >= date_trunc('day', now());
      if v_nb >= v_pl_app then
        insert into public.pro_inscription_tentative
          (identifiant_hash, appareil_hash, ip_hash, type, canal, resultat)
        values (v_idh, v_app, null, 'envoi', p_canal, 'refuse_quota');
        raise exception 'Trop de tentatives aujourd''hui. Réessayez demain.';
      end if;
    end if;

    -- Plafond / jour par IP : préparé (colonne ip_hash réservée à une future
    -- Edge Function ; PostgREST n'expose pas l'IP du client à SQL).
  end if;

  insert into public.pro_inscription_tentative
    (identifiant_hash, appareil_hash, ip_hash, type, canal, resultat)
  values (v_idh, v_app, null, p_type, p_canal, p_resultat);

  return true;
end;
$func$;

revoke all on function public.pro_noter_tentative_otp(text, text, text, text, text)
  from public;
grant execute on function public.pro_noter_tentative_otp(text, text, text, text, text)
  to anon, authenticated;

-- -----------------------------------------------------------------------------
-- 6. pro_confirmer_contact — appelé APRÈS un verifyOTP natif réussi. Le
--    contact confirmé est LU DANS auth.users (jamais fourni par le client).
--    Pose la transition inscrit → contact_confirme (machine à états R7 A).
-- -----------------------------------------------------------------------------
create or replace function public.pro_confirmer_contact(
  p_canal             text,
  p_client_request_id text default null
)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_uid   uuid := public.pro_onboarding_garde();
  v_req   text;
  v_etat  text;
  v_ident text;
  v_confirme boolean;
begin
  if p_canal not in ('sms', 'whatsapp', 'email') then
    raise exception 'Canal de confirmation invalide (sms, whatsapp, email)';
  end if;

  if p_client_request_id is not null and btrim(p_client_request_id) <> '' then
    if length(btrim(p_client_request_id)) > 120 then
      raise exception 'Identifiant de requête trop long (120 caractères maximum)';
    end if;
    v_req := btrim(p_client_request_id);
  end if;

  -- Idempotence : requête déjà traitée → état courant, sans transition.
  if v_req is not null then
    select etat into v_etat from public.pro_compte_etat
     where provider_id = v_uid and client_request_id = v_req;
    if v_etat is not null then
      return v_etat;
    end if;
  end if;

  -- Le contact est lu côté serveur dans auth.users (jamais fourni par le
  -- client). Aucune énumération : un contact absent ou non confirmé produit
  -- le MÊME message générique.
  select case
           when p_canal in ('sms', 'whatsapp') then
             public.pro_norm_contact_r7(u.phone, 'sms')
           else lower(btrim(coalesce(u.email, '')))
         end,
         case
           when p_canal in ('sms', 'whatsapp') then u.phone_confirmed_at is not null
           else u.email_confirmed_at is not null
         end
    into v_ident, v_confirme
    from auth.users u where u.id = v_uid;

  if v_ident is null or v_ident = '' or not coalesce(v_confirme, false) then
    -- Tentative enregistrée (hashes uniquement) puis message générique.
    insert into public.pro_inscription_tentative
      (identifiant_hash, appareil_hash, ip_hash, type, canal, resultat)
    values (public.pro_hash_r7(coalesce(v_ident, '')), null, null,
            'verification', p_canal, 'echec');
    raise exception 'Contact non confirmé. Demandez un nouveau code.';
  end if;

  -- Plafond / jour par identifiant (maîtrise du coût, anti-abus).
  if (select count(*) from public.pro_inscription_tentative
       where identifiant_hash = public.pro_hash_r7(v_ident)
         and type = 'verification'
         and cree_le >= date_trunc('day', now()))
      > coalesce((select value_int from public.app_config
                  where key = 'pro.onboarding.otp.plafond_jour_identifiant'), 10) * 3 then
    raise exception 'Trop de tentatives aujourd''hui. Réessayez demain.';
  end if;

  insert into public.pro_inscription_tentative
    (identifiant_hash, appareil_hash, ip_hash, type, canal, resultat)
  values (public.pro_hash_r7(v_ident), null, null,
          'verification', p_canal, 'succes');

  select etat into v_etat from public.pro_compte_etat
   where provider_id = v_uid;
  if v_etat is null then
    raise exception 'Aucun dossier d''inscription trouvé — inscrivez-vous d''abord';
  end if;

  -- Déjà confirmé (ou au-delà) : idempotent, sans transition.
  if v_etat in ('contact_confirme', 'dossier_soumis', 'en_verification',
                'verifie') then
    return v_etat;
  end if;
  if v_etat = 'suspendu' then
    raise exception 'Compte suspendu';
  end if;
  if v_etat = 'refuse' then
    raise exception 'Votre dossier a été refusé — attendez la décision du service partenaires';
  end if;

  -- inscrit → contact_confirme : transition autorisée au prestataire
  -- (validée par le trigger de la machine à états, migration 20261108000018).
  perform set_config('app.motif_transition',
                     'Contact confirmé par code (' || p_canal || ')', true);
  update public.pro_compte_etat
     set etat = 'contact_confirme',
         client_request_id = coalesce(v_req, client_request_id)
   where provider_id = v_uid;
  return 'contact_confirme';
end;
$func$;

revoke all on function public.pro_confirmer_contact(text, text)
  from public, anon;
grant execute on function public.pro_confirmer_contact(text, text)
  to authenticated;

commit;
