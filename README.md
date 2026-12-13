
# MonTotem

Application Flutter d'assistance et de dépannage routier au Bénin (SOS panne,
courses zémidjan/cloboto/kloboto, wallet Mobile Money, avis, notifications).
Backend : **Supabase uniquement** (PostgreSQL + RPC + RLS + Storage + Edge
Functions). Aucun backend Django ou API maison.

## Documentation

- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) : structure, règles transverses
  (RPC, RLS, outbox), gateway.
- [docs/MIGRATIONS.md](docs/MIGRATIONS.md) : règles d'écriture et d'application
  des migrations Supabase, tests SQL.
- [docs/RELEASE.md](docs/RELEASE.md) : versioning, signature Android
  (`key.properties` hors dépôt), build release, checklist de publication.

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
  emergency_numbers.json Numéros d'urgence locaux
  images/                Ressources graphiques
```

## Variables de build

L'application ne charge plus aucun fichier `.env` dans ses assets. Les seules
valeurs Supabase nécessaires au client sont injectées au build avec
`--dart-define` :

```powershell
flutter run -d chrome -t lib/main_client.dart `
  --dart-define=SUPABASE_URL=https://PROJECT.supabase.co `
  --dart-define=SUPABASE_PUBLISHABLE_KEY=PUBLIC_KEY
```

Remplacez les deux valeurs d'exemple par l'URL et la clé publishable du projet.
Sans ces options, l'application affiche « Configuration Supabase absente ».

| Variable | Rôle | Publique ? |
| --- | --- | --- |
| `SUPABASE_URL` | URL du projet Supabase | Oui |
| `SUPABASE_PUBLISHABLE_KEY` | Clé publishable Supabase (RLS active) | Oui |
| `SUPABASE_ANON_KEY` | Ancien nom accepté pour compatibilité | Oui |
| `GOOGLE_LOGIN_ENABLED` | Active/désactive le bouton Google au build | Oui |

Les secrets serveur (Moneroo, webhook, service role, SMTP) restent uniquement
dans les Supabase Secrets ou les variables d'environnement du serveur.

## Migrations Supabase

Toutes les opérations base de données sont limitées au projet distant lié
`montotem` (`zyjivkpmgzucfiubhbsg`). Ne jamais utiliser une stack Docker,
PostgreSQL local, `supabase start` ou `supabase db reset`.

```bash
supabase migration list --remote
supabase db push --remote --include-all
```

## Configuration SMTP (e-mails de confirmation)

Les e-mails d'inscription (code OTP à 6 chiffres) partent via **Brevo**
(plan gratuit, 300 e-mails/jour). Les valeurs non sensibles sont dans
`.env.example` ; la clé SMTP (`SUPABASE_SMTP_PASS`) ne doit **jamais** être
committée : elle vit uniquement dans le `.env` local et dans le dashboard
Supabase hébergé.

- Host : `smtp-relay.brevo.com` (port 587, STARTTLS) ;
- User : identifiant SMTP Brevo (voir `.env.example`) ;
- Pass : clé générée dans Brevo → Paramètres → SMTP et API ;
- Expéditeur temporaire de test : `wadam982@gmail.com` (adresse Gmail,
  validée dans Brevo), en attendant l'acquisition du domaine `montotem.bj`.
  Quand le domaine sera acheté : créer l'expéditeur `no-reply@montotem.bj`,
  authentifier le domaine dans Brevo (SPF, DKIM, DMARC) puis basculer
  `SUPABASE_SMTP_ADMIN_EMAIL` (local) et l'expéditeur du dashboard hébergé.

Deux endroits à configurer, avec les mêmes valeurs :

1. **Configuration Supabase distante** : Authentication → Emails → SMTP Settings
   dans le projet `montotem` (`zyjivkpmgzucfiubhbsg`) (le
   `config.toml` ne configure pas le projet cloud). Y copier aussi le template
   de confirmation (`supabase/templates/confirmation_email.html`, code
   `{{ .Token }}` en français), l'expiration OTP (10 min) et la fréquence de
   renvoi (60 s). Authentification → URL Configuration : Site URL
   `https://montotem.vercel.app` + redirect URLs (dont le deep link mobile
   `io.montotem.bj://login-callback/`).

La confirmation par téléphone (SMS OTP) reste prête côté application
(`QuickAuthService`, `OtpChannel.sms`) pour la phase 2 : il suffira d'activer
un fournisseur SMS (Twilio ou Vonage) dans le dashboard Supabase, sans changer
le code.

## Attribuer le premier rôle admin

Aucun compte admin n'est codé en dur dans les migrations (ni UUID ni e-mail :
un `INSERT` avec un UUID fixe échouerait en clé étrangère sur un environnement
neuf où `auth.users` est encore vide). Après avoir créé votre compte via
l'application, exécutez dans le SQL Editor du dashboard Supabase :

```sql
insert into public.profiles (id, role, inscription_complete, email)
select id, 'admin', true, email
  from auth.users where email = 'VOTRE_EMAIL'
on conflict (id) do update
  set role = 'admin', inscription_complete = true;

insert into public.admin_roles (user_id, level)
select id, 'super_admin' from public.profiles where email = 'VOTRE_EMAIL'
on conflict (user_id) do update set level = 'super_admin';
```

Le projet de production actuel a déjà son admin attribué : cette procédure ne
concerne que les environnements neufs (staging, reconstruction).

## Lancement par flavor

Chaque espace démarre directement dans son parcours grâce à son point
d'entrée dédié :

Les options `--dart-define` de la section précédente sont requises pour chaque
commande `flutter run` et `flutter build`.

```powershell
flutter pub get

# Client (automobiliste, Chrome)
flutter run -d chrome -t lib/main_client.dart `
  --dart-define=SUPABASE_URL=https://PROJECT.supabase.co `
  --dart-define=SUPABASE_PUBLISHABLE_KEY=PUBLIC_KEY

# Conducteur (zem / tricycle)
flutter run -t lib/main_driver.dart `
  --dart-define=SUPABASE_URL=https://PROJECT.supabase.co `
  --dart-define=SUPABASE_PUBLISHABLE_KEY=PUBLIC_KEY

# Prestataire (travailleur express)
flutter run -t lib/main_pro.dart `
  --dart-define=SUPABASE_URL=https://PROJECT.supabase.co `
  --dart-define=SUPABASE_PUBLISHABLE_KEY=PUBLIC_KEY

# Admin (opérateur)
flutter run -t lib/main_admin.dart `
  --dart-define=SUPABASE_URL=https://PROJECT.supabase.co `
  --dart-define=SUPABASE_PUBLISHABLE_KEY=PUBLIC_KEY
```

Si l'attachement Chrome/Edge échoue dans DWDS sur `WebkitDebugger.enable`,
le mode serveur permet de lancer l'application sans l'attachement du débogueur
du navigateur :

```powershell
flutter run -d web-server -t lib/main_client.dart --web-port=8080 `
  --dart-define=SUPABASE_URL=https://PROJECT.supabase.co `
  --dart-define=SUPABASE_PUBLISHABLE_KEY=PUBLIC_KEY
```

Ouvrez ensuite `http://localhost:8080` dans le navigateur.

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
- Tests SQL d'isolation (lancement local, voir en-tête de chaque fichier) :
  `supabase/tests/rls_isolation_test.sql` (isolation inter-comptes),
  `supabase/tests/sos_match_v2_test.sql` (matching SOS),
  `supabase/tests/stock_pieces_test.sql` (stock),
  `supabase/tests/ledger_wallet_kyc_test.sql` (grand livre, wallets,
  documents KYC, suppression de compte).

## Hors-ligne

Les actions critiques (création de course/mission, changement de statut, avis,
annulation) passent par l'outbox Hive (`core/offline/outbox_service.dart`) :
elles sont mises en file avant l'appel réseau, rejouées automatiquement au
retour de la connexion, avec clé idempotente par action.
