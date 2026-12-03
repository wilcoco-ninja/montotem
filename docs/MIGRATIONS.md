# Migrations Supabase

## Principe

- Chaque migration est un fichier numéroté dans `supabase/migrations/`
  (ex. `013_providers.sql`), appliqué une seule fois, dans l'ordre.
- `supabase db push` applique les migrations manquantes sur l'environnement
  distant ; `supabase db reset` reconstruit une base locale neuve
  (migrations + `supabase/seed.sql`).
- Une migration appliquée n'est **jamais** modifiée : toute correction passe
  par une nouvelle migration.

## Contenu type d'une migration

1. Schéma (`create table`, `alter table`, index).
2. RLS (`enable row level security` + policies par rôle).
3. RPC `security definer` avec `set search_path = public` et vérification de
   rôle, pour toute écriture sensible.
4. Grants explicites (`revoke`/`grant`) pour `anon` et `authenticated`.

## Tests

- `supabase/tests/*.sql` : tests SQL (pgTAP) d'isolation RLS, de RPC et de
  rôles (admin, pro, driver, client).
- Exécution locale :
  ```bash
  supabase db reset
  for f in supabase/tests/*.sql; do psql -h localhost -p 54322 -U postgres -d postgres -f "$f"; done
  ```
- Exécution en CI : job `supabase` de `.github/workflows/ci.yml` (la CI
  échoue au moindre `not ok`).

## Critères avant toute nouvelle migration

- RLS activée sur les tables créées ou modifiées.
- Aucune fonction `security definer` exécutable par `anon` sans vérification.
- Index sur les colonnes de filtrage/jointure utilisées par le matching SOS
  et les courses ; aucune requête applicative sans `LIMIT`.
