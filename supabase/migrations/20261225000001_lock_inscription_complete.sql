-- Lot 1a : seul le code serveur d'inscription peut modifier
-- profiles.inscription_complete. Aucun profil existant n'est modifié.
begin;

revoke update on table public.profiles
  from public, anon, authenticated;

revoke update (inscription_complete) on table public.profiles
  from public, anon, authenticated;

-- Conserve les champs modifiables directement selon le verrou F-28,
-- sans réaccorder inscription_complete.
grant update (
  first_name,
  last_name,
  phone,
  email,
  photo_profil_url,
  country_code
) on table public.profiles to authenticated;

commit;
