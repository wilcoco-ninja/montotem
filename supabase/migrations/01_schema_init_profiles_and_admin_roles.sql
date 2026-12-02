-- =============================================================================
-- 01 — Création initiale de profiles et admin_roles (définition COMPLÈTE)
--
-- Cette migration porte la version 1 et s'exécute donc AVANT 05, 07 et 010,
-- qui font aussi `create table if not exists` : sur un environnement neuf,
-- c'est cette définition qui fait foi. Elle doit rester le surensemble
-- exact des définitions ultérieures (sinon les colonnes manquantes cassent
-- les migrations suivantes : 030_fn_registration, 041, 047…).
--
-- L'attribution du premier rôle admin est faite manuellement, après création
-- du compte dans l'application (procédure dans le README : « Attribuer le
-- premier rôle admin »). Aucune donnée personnelle n'est codée en dur ici :
-- un INSERT avec un UUID fixe échouerait en clé étrangère sur un
-- environnement neuf (auth.users vide à ce stade).
-- =============================================================================

-- 1. Profils utilisateurs (définition complète, alignée sur 010 + 07)
CREATE TABLE IF NOT EXISTS public.profiles (
  id                   UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  role                 TEXT NOT NULL DEFAULT 'client',
  first_name           TEXT,
  last_name            TEXT,
  phone                TEXT,
  email                TEXT,
  photo_profil_url     TEXT,
  inscription_complete BOOLEAN NOT NULL DEFAULT FALSE,
  star_points          INTEGER NOT NULL DEFAULT 0 CHECK (star_points >= 0),
  country_code         TEXT NOT NULL DEFAULT 'BJ',
  is_suspended         BOOLEAN NOT NULL DEFAULT FALSE,
  created_at           TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at           TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT profiles_role_check CHECK (role IN ('client', 'provider', 'admin'))
);

-- 2. Rôles administrateur (définition complète, alignée sur 010)
CREATE TABLE IF NOT EXISTS public.admin_roles (
  user_id    UUID PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  level      TEXT NOT NULL DEFAULT 'support'
             CHECK (level IN ('super_admin', 'finance', 'support', 'moderator')),
  granted_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
