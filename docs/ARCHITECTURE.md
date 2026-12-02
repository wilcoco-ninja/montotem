# Architecture MONTOTEM

## Vue d'ensemble

MonTotem est une application Flutter d'assistance et de dépannage routier au
Bénin. Le backend est **Supabase uniquement** : PostgreSQL (schéma + RPC +
RLS), Storage et Edge Functions. Aucun backend maison.

## Frontend (Flutter)

- `lib/main.dart` : bootstrap commun aux 4 flavors.
- `lib/main_client.dart`, `main_driver.dart`, `main_pro.dart`,
  `main_admin.dart` : points d'entrée par espace (automobiliste, zem/tricycle,
  travailleur express, opérateur).
- `lib/core/` : config (`api_config.dart`), flavors, router GoRouter avec
  redirections strictes par rôle, thèmes par espace, services (Dio/OSRM,
  météo), outbox hors-ligne Hive, notifications FCM, widgets partagés.
- `lib/features/<domaine>/{data,domain,presentation}` : accès Supabase
  (RPC uniquement) dans `data`, entités dans `domain`, écrans sans logique
  d'accès base dans `presentation`.

## Backend (Supabase)

- `supabase/migrations/` : migrations SQL numérotées (schéma, RLS, RPC),
  appliquées dans l'ordre par `supabase db push`.
- `supabase/functions/` : Edge Functions (kkiapay-webhook, payment-verify,
  push-notify, send-push).
- `supabase/tests/` : tests SQL (RLS, RPC, isolation), exécutés en CI sur une
  base Supabase locale.

## Règles transverses

- Le client Flutter n'écrit jamais directement une course, un tarif ou une
  donnée sensible : tout passe par des RPC `security definer`
  (`set search_path = public`, vérification de rôle).
- RLS activée sur toutes les tables ; chaque compte ne lit et ne modifie que
  ses propres données.
- Les secrets serveur vivent dans les Edge Functions (Supabase secrets) et le
  dashboard Supabase, jamais dans le dépôt ni dans le bundle.
- Les actions critiques (course, statut, avis, annulation) passent par
  l'outbox Hive (`core/offline/outbox_service.dart`) avec clé idempotente.

## Gateway (`montotem-gateway/`)

Gateway SvelteKit/TypeScript déployée sur Cloudflare Workers (voir
`wrangler.jsonc`), vérifiée en CI par `svelte-check`.
