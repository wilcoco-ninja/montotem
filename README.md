# MonTotem

Application Flutter d'assistance et de dépannage routier au Bénin (SOS panne,
courses zémidjan/cloboto/kloboto, wallet Mobile Money, avis, notifications).
Backend : **Supabase uniquement** (PostgreSQL + RPC + RLS + Storage + Edge
Functions). Aucun backend Django ou API maison.

## Structure du projet

```
lib/
  main.dart              Point d'entrée commun (bootstrap du flavor)
  main_client.dart       Flavor client (automobiliste)
  main_driver.dart       Flavor conducteur (zem/tricycle)
  main_pro.dart          Flavor prestataire (travailleur express)
  main_admin.dart        Flavor admin (opérateur)
  core/
    flavor/              Définition des 4 flavors (AppFlavor)
    router/              GoRouter + redirections strictes par rôle
    theme/               AppTheme, SpaceTheme (un thème par espace)
    services/            Services partagés (Dio/OSRM, météo, routing…)
    offline/             Outbox Hive (actions hors-ligne idempotentes)
    notifications/       Push FCM + notifications locales
    widgets/             Widgets partagés (SosAppBarButton, SoftCard…)
    map/                 Carte flutter_map, clustering, chip météo
  features/
    <domaine>/
      data/              Accès Supabase (RPC uniquement) + modèles
      domain/            Entités métier
      presentation/      Écrans et widgets (aucune logique d'accès BD)

supabase/
  migrations/            Migrations SQL versionnées (schéma + RLS + RPC)
  functions/             Edge Functions (kkiapay-webhook, payment-verify,
                         push-notify, send-push)
  config.toml            Configuration locale Supabase

assets/
  .env                   Variables d'environnement (clés PUBLIQUES uniquement)
  emergency_numbers.json Numéros d'urgence locaux
  images/                Ressources graphiques
```

## Variables d'environnement

Copier `.env.example` vers `assets/.env` :

```bash
cp .env.example assets/.env
```

| Variable | Rôle | Publique ? |
| --- | --- | --- |
| `SUPABASE_URL` | URL du projet Supabase | Oui |
| `SUPABASE_ANON_KEY` | Clé anon/publishable Supabase (RLS active) | Oui |
| `KKIAPAY_PUBLIC_KEY` | Clé publique SDK KKiaPay | Oui |
| `KKIAPAY_SANDBOX` | `true` en test, `false` en production | Oui |
| `GOOGLE_LOGIN_ENABLED` | Active/désactive le bouton Google sans recompiler | Oui |

`assets/.env` est embarqué dans le bundle : **jamais** de `service_role`, de clé
secrète KKiaPay ou d'identifiant R2 dedans. Les secrets serveur vivent dans les
Edge Functions (Supabase secrets) et la configuration Supabase, pas dans le
dépôt.

## Lancement par flavor

Chaque espace démarre directement dans son parcours grâce à son point
d'entrée dédié :

```bash
flutter pub get

# Client (automobiliste)
flutter run -t lib/main_client.dart

# Conducteur (zem / tricycle)
flutter run -t lib/main_driver.dart

# Prestataire (travailleur express)
flutter run -t lib/main_pro.dart

# Admin (opérateur)
flutter run -t lib/main_admin.dart
```

Pour générer un APK par flavor :

```bash
flutter build apk -t lib/main_client.dart
flutter build apk -t lib/main_driver.dart
flutter build apk -t lib/main_pro.dart
flutter build apk -t lib/main_admin.dart
```

## Qualité et tests

```bash
flutter analyze      # 0 erreur exigée avant tout commit
flutter test         # tests unitaires et widget
dart format lib test # formatage avant commit
```

## Base de données

- Migrations dans `supabase/migrations/` (numérotées, appliquées dans l'ordre).
- Toute écriture sensible passe par des RPC `security definer`
  (`set search_path = public`, vérification de rôle) — le client n'insère
  jamais directement une course ou un tarif.
- RLS activée sur toutes les tables : chaque compte ne lit et ne modifie que
  ses propres données.
- Accès base côté Flutter **uniquement via RPC** (voir migration 050).

## Hors-ligne

Les actions critiques (création de course/mission, changement de statut, avis,
annulation) passent par l'outbox Hive (`core/offline/outbox_service.dart`) :
elles sont mises en file avant l'appel réseau, rejouées automatiquement au
retour de la connexion, avec clé idempotente par action.
