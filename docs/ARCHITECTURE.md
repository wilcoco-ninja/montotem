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

## Séparation des routes par flavor

`AppRouter` est configuré une seule fois au démarrage avec les routes du flavor
lancé et ne contient aucun import de `lib/features`. Les tables de routes
importent leurs propres écrans ; les routes communes ne regroupent que les
écrans partagés nécessaires à ces applications.

- `lib/core/router/routes/shared_routes.dart` : routes communes.
- `client_routes.dart` : routes MonTotem.
- `driver_routes.dart` : routes MonTotem Driver.
- `pro_routes.dart` : routes MonTotem Pro.
- `admin_routes.dart` : routes de la console admin.

`lib/main.dart` ne référence que des contrats communs : chaque `main_*.dart`
injecte ses routes, handlers outbox, tâches de démarrage, providers et thème.
Le contrôle admin est également injecté depuis `main_admin.dart`; le bootstrap
ne contient donc ni RPC admin, ni services d'un autre flavor. `RouteGuard`
calcule ses portes publiques selon le flavor. Une URL non enregistrée dans le
routeur actif est laissée au `errorBuilder` et affiche « Page introuvable ».

L'architecture est contrôlée par le graphe transitif d'imports Dart et par les
bundles web :

```powershell
flutter test test/architecture_separation_test.dart
.\scripts\verifier_separation.ps1
```

Le vérificateur compile séparément les quatre points d'entrée et copie chaque
`build/web/main.dart.js` sous `build/verif_main_<flavor>.js`. Les marqueurs
interdits (RPC, types outbox et textes exclusifs aux autres applications) sont
justifiés en tête du script ; toute présence fait échouer la commande.

Commande de contrôle du bundle client (Android) :

```powershell
flutter build apk --release -t lib/main_client.dart --dart-define-from-file=env/staging.json
```

Le contrôle peut être complété par un grep sur l'APK dézippé ou sur les
symboles de débogage : aucun symbole ni texte propre à
`lib/features/admin/presentation` ne doit être présent dans le client.

## Backend (Supabase)

- `supabase/migrations/` : migrations SQL numérotées (schéma, RLS, RPC),
  appliquées uniquement sur le projet distant lié `montotem`
  (`zyjivkpmgzucfiubhbsg`) avec `supabase db push --remote --include-all`.
- `supabase/functions/` : Edge Functions (kkiapay-webhook, payment-verify,
  push-notify, send-push).
- `supabase/tests/` : tests SQL (RLS, RPC, isolation), exécutés uniquement
  sur une connexion distante autorisée. Aucun `supabase start`, Docker ou
  PostgreSQL local.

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
