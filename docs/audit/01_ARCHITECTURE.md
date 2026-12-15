# Architecture — audit statique

## Périmètre et méthode

Ce relevé est fondé sur les sources et manifestes présents dans le dépôt. Il
décrit le code, pas l'état des services déployés ni un comportement observé en
exécution. Aucune commande de base de données, application ni suite de tests
n'a été exécutée; aucune configuration contenant des secrets n'a été consultée.

## Applications et entrées

| Application | Entrée Flutter | Routes composées |
|---|---|---|
| Client — MonTotem | `lib/main_client.dart` : `AppFlavor.client`, routes communes, urgence et client ([lignes 1–8](../../lib/main_client.dart#L1-L8)) | Carte/racine, authentification client, courses, dépannage et paiements ([client_routes.dart:24–105](../../lib/core/router/routes/client_routes.dart#L24-L105)) |
| Driver — MonTotem Driver | `lib/main_driver.dart` : `AppFlavor.driver`, routes communes, urgence et driver ([lignes 1–8](../../lib/main_driver.dart#L1-L8)) | Connexion/onboarding conducteur, accueil, profil et courses ([driver_routes.dart:11–38](../../lib/core/router/routes/driver_routes.dart#L11-L38)) |
| Pro — MonTotem Pro | `lib/main_pro.dart` : `AppFlavor.pro`, routes communes et pro ([lignes 1–6](../../lib/main_pro.dart#L1-L6)) | Onboarding, espace prestataire, missions, portefeuille, SOS et courses ([pro_routes.dart:24–104](../../lib/core/router/routes/pro_routes.dart#L24-L104)) |
| Admin — MonTotem Admin | `lib/main_admin.dart` : `AppFlavor.admin`, routes communes et admin; le commentaire indique le lancement web ([lignes 1–11](../../lib/main_admin.dart#L1-L11)) | Connexion/MFA, console, utilisateurs, prestataires, finance, SOS, etc. ([admin_routes.dart:28–136](../../lib/core/router/routes/admin_routes.dart#L28-L136)) |

Les quatre entrées appellent le bootstrap commun. Celui-ci fixe le flavor et
configure les routes avant le lancement de l'application
([main.dart:46–55](../../lib/main.dart#L46-L55)). Le routeur construit un
`GoRouter` à partir de cette seule liste, choisit la route initiale selon le
flavor, puis applique la redirection de garde
([app_router.dart:28–55](../../lib/core/router/app_router.dart#L28-L55)).

Un service web auxiliaire séparé du quatuor Flutter est présent : le projet
`montotem-gateway` se déclare comme Worker Cloudflare dans `wrangler.jsonc`
([lignes 5–16](../../montotem-gateway/wrangler.jsonc#L5-L16)); il possède
notamment une route HTTP de lecture de documents KYC via Supabase Storage
([+server.ts:37–87](../../montotem-gateway/src/routes/api/v1/kyc-document/%5Bfilename%5D/+server.ts#L37-L87)).

## Composants externes et responsabilités observées

- **Supabase** — le client Flutter dépend de `supabase_flutter`
  ([pubspec.yaml:25–26](../../pubspec.yaml#L25-L26)); les flavors non-admin
  initialisent Supabase avec la clé publique fournie au démarrage
  ([main.dart:148–180](../../lib/main.dart#L148-L180)). Authentification,
  profil et rôles sont consommés par `AuthService` et le routeur
  ([auth_service.dart:38–43](../../lib/features/auth/data/auth_service.dart#L38-L43),
  [app_router.dart:92–105](../../lib/core/router/app_router.dart#L92-L105)).
  Les sources utilisent aussi RPC, Storage et Realtime, par exemple pour les
  missions/courses et les documents
  ([mission_service.dart:18–43](../../lib/features/requests/data/mission_service.dart#L18-L43),
  [pro_documents_service.dart:666–702](../../lib/features/provider/data/pro_documents_service.dart#L666-L702)).
- **Moneroo** — la fonction Edge `moneroo-initiate-recharge` appelle le
  fournisseur partagé et renvoie une référence et une URL de checkout
  ([index.ts:128–130, 180–185](../../supabase/functions/moneroo-initiate-recharge/index.ts#L128-L130)).
  L'intégration serveur cible l'API Moneroo
  ([_shared/moneroo.ts:1–10](../../supabase/functions/_shared/moneroo.ts#L1-L10)).
  Le client ouvre le checkout puis interroge le statut côté serveur
  ([moneroo_gateway.dart:23–31, 64–101](../../lib/core/payments/moneroo_gateway.dart#L23-L31)).
  La fonction webhook vérifie la signature, relit la transaction auprès de
  Moneroo, puis appelle la confirmation côté Supabase
  ([moneroo-webhook/index.ts:25–28, 50–58, 127–145](../../supabase/functions/moneroo-webhook/index.ts#L25-L28)).
- **Firebase / FCM et push** — les dépendances Firebase Messaging et
  notifications locales sont déclarées dans Flutter
  ([pubspec.yaml:68–72](../../pubspec.yaml#L68-L72)). Le service client combine
  FCM et Supabase Realtime au premier plan
  ([push_service.dart:29–39](../../lib/core/notifications/push_service.dart#L29-L39));
  les fonctions `push-notify`/`send-push` livrent les notifications par FCM
  ([push-notify/index.ts:1–12, 108–120](../../supabase/functions/push-notify/index.ts#L1-L12),
  [send-push/index.ts:19–34](../../supabase/functions/send-push/index.ts#L19-L34)).
- **Cartographie** — `flutter_map`, `latlong2` et `geolocator` figurent dans
  les dépendances ([pubspec.yaml:31–35](../../pubspec.yaml#L31-L35)).
  Les tuiles raster proviennent d'OpenStreetMap; la console a une URL de
  tuiles sombres CARTO et le routage utilise OSRM
  ([carte_config.dart:8–25](../../lib/core/map/carte_config.dart#L8-L25)).
  La couche Flutter lit d'abord le cache disque et utilise des délais réseau
  ([tuiles_osm.dart:21–27, 166–177, 209–227](../../lib/core/map/tuiles_osm.dart#L21-L27)).

## Flux principaux

```text
Entrée flavor ──> bootstrap ──> liste de routes dédiée ──> GoRouter + garde
   (main_*.dart)       (main.dart)                         (AppRouter)
```

Le câblage de l'entrée, l'ordre de bootstrap et le routeur à liste de routes
configurée sont attestés par les sources citées ci-dessus
([main_client.dart:1–8](../../lib/main_client.dart#L1-L8),
[main.dart:46–55](../../lib/main.dart#L46-L55),
[app_router.dart:28–55](../../lib/core/router/app_router.dart#L28-L55)).

```text
Client ──auth/profil──> Supabase
Client ──création course / mission──> RPC Supabase
       └── sans réseau avant appel ──> outbox Hive ──retour réseau──> rejeu
Conducteur ──position──> RPC Supabase
Client ──checkout──> Moneroo
       └── retour de statut <── Supabase <── webhook Moneroo vérifié
```

L'authentification est servie par Supabase
([auth_service.dart:38–43, 276–314](../../lib/features/auth/data/auth_service.dart#L38-L43)).
Le service course documente les appels serveur et met une création en file
lorsque le réseau est absent
([ride_service.dart:23–57](../../lib/features/rides/data/ride_service.dart#L23-L57));
le bootstrap branche les handlers et démarre l'outbox
([main.dart:250–299](../../lib/main.dart#L250-L299)). Le service conducteur
publie la position via RPC
([driver_service.dart:138–142](../../lib/features/driver/data/driver_service.dart#L138-L142)).
Le checkout et le statut Moneroo passent par le client et le serveur
([moneroo_gateway.dart:23–31, 64–101](../../lib/core/payments/moneroo_gateway.dart#L23-L31),
[moneroo_paiements_api.dart:34–82](../../lib/core/payments/moneroo_paiements_api.dart#L34-L82)).

```text
Écran carte ──> tuiles OSM ──> cache disque (mobile)
                           └── cache manquant ──> requête OSM
Itinéraire ──> OSRM ──si indisponible──> segment en ligne droite (déclaré)
```

Les URLs et le fallback de routage sont déclarés dans
`CarteConfig` ([carte_config.dart:14–25](../../lib/core/map/carte_config.dart#L14-L25)).
Le cache des tuiles, son plafond et l'utilisation en lecture d'abord sont
implémentés dans `tuiles_osm.dart`
([lignes 34–44, 166–177, 209–227](../../lib/core/map/tuiles_osm.dart#L34-L44)).

```text
Ligne notifications Supabase ──> Realtime ──> notification locale (app active)
                              └──> Edge Function ──> FCM ──> appareil
```

Le service Flutter souscrit au flux Realtime et initialise FCM en arrière-plan
([push_service.dart:61–79, 106–123, 141–160](../../lib/core/notifications/push_service.dart#L61-L79));
le handler Edge envoie au service FCM
([push-notify/index.ts:108–120](../../supabase/functions/push-notify/index.ts#L108-L120)).

## Isolation et résilience transverses

La garde maintient des listes blanches de routes par flavor et des règles
d'accès par rôle; elle réserve notamment `/admin/*` à un compte admin reconnu
([route_guard.dart:95–152, 241–271](../../lib/core/router/route_guard.dart#L95-L152)).
Le routeur lit le profil avec un délai de quatre secondes et dirige vers un
écran d'indisponibilité si cette vérification échoue
([app_router.dart:92–115, 146–155](../../lib/core/router/app_router.dart#L92-L115)).

L'outbox chiffre sa boîte Hive, réessaie les erreurs réseau avec délai
exponentiel et plafonne les tentatives automatiques à six
([outbox_service.dart:36–42, 58–83, 201–219](../../lib/core/offline/outbox_service.dart#L36-L42)).
Les routes de mission/course, certains documents et actions de profil pro sont
enregistrés comme handlers au bootstrap
([main.dart:257–299](../../lib/main.dart#L257-L299)).

**Point à vérifier en exécution :** le bootstrap saute `Supabase.initialize`
pour le flavor admin ([main.dart:169–180](../../lib/main.dart#L169-L180)),
alors que la redirection du routeur accède sans condition au client Supabase
([app_router.dart:63–79](../../lib/core/router/app_router.dart#L63-L79)).
Le résultat concret dépend du contexte d'exécution et n'a pas été vérifié.

## Limites de vérification

- **NON VÉRIFIÉ** — tailles d'APK, d'archives web, mémoire/CPU et latence réelle :
  aucune mesure ni compilation n'a été faite; les dépendances décrites sont
  celles déclarées par le manifeste
  ([pubspec.yaml:10–97](../../pubspec.yaml#L10-L97)).
- **NON VÉRIFIÉ** — état des projets Supabase, règles RLS effectives, secrets
  déployés, projets Firebase, endpoints tiers joignables et configuration de
  production : les sources locales ne prouvent pas leur état opérationnel.
- **NON VÉRIFIÉ** — contenu de `.vscode/mcp.json` et fichiers de configuration
  susceptibles de contenir des identifiants; leurs valeurs n'ont pas été
  consultées ni reproduites.
