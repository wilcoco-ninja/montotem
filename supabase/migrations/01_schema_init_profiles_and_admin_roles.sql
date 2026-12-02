-- 1. Créer la table profiles si elle n'existe pas
CREATE TABLE IF NOT EXISTS public.profiles (
  id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  email TEXT,
  created_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

-- 2. Créer la table admin_roles si elle n'existe pas
CREATE TABLE IF NOT EXISTS public.admin_roles (
  user_id UUID PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  level TEXT NOT NULL
);

-- L'attribution du premier rôle admin est faite manuellement, après création
-- du compte dans l'application (procédure dans le README : « Attribuer le
-- premier rôle admin »). Aucune donnée personnelle n'est codée en dur ici : un
-- INSERT avec un UUID fixe échouerait en clé étrangère sur un environnement
-- neuf (auth.users vide à ce stade).