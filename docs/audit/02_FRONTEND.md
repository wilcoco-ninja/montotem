# Frontend — audit statique

## Méthode et limites

Revue des routes, services, dépendances, tests présents et points transverses.
Les affirmations ci-dessous décrivent les sources, sans exécution ni test
manuel. Chaque constat technique est accompagné de ses références et lignes.

## Fonctionnalités et écrans

| Fonctionnalité / flavor | Écrans et services repérés | État, persistance et limites observables |
|---|---|---|
| Authentification partagée | Routes confidentialité, téléphone, OTP, inscription rapide, mot de passe et OTP email dans les routes partagées ([shared_routes.dart:13–55](../../lib/core/router/routes/shared_routes.dart#L13-L55)); accès auth/profil dans `AuthService` ([auth_service.dart:38–43](../../lib/features/auth/data/auth_service.dart#L38-L43)). | La gestion de session est Supabase; le routeur rafraîchit son état sur les événements d'authentification ([app_router.dart:186–205](../../lib/core/router/app_router.dart#L186-L205)). La persistance de session utilise `flutter_secure_storage` ([session_securisee.dart:12–29, 31–48](../../lib/core/storage/session_securisee.dart#L12-L29)). |
| Client — carte, demandes et courses | Accueil carte/racine, matching, formulaire de course, historique/suivi, profil, demandes de dépannage, paiement et assistant panne ([client_routes.dart:24–105](../../lib/core/router/routes/client_routes.dart#L24-L105)). Services rides et missions; les créations de courses et actions mission sont exposées par leurs services de données ([ride_service.dart:23–57](../../lib/features/rides/data/ride_service.dart#L23-L57), [mission_service.dart:18–43](../../lib/features/requests/data/mission_service.dart#L18-L43)). | Le service mission utilise Supabase RPC et Realtime ([mission_service.dart:39–43, 535–568](../../lib/features/requests/data/mission_service.dart#L39-L43)). Le cache de mission lit `LocalCache` par clé de mission ([mission_cache_test.dart:50–67](../../test/features/requests/mission_cache_test.dart#L50-L67)). Créations course/mission, actions, confirmations, messages et avis possèdent des handlers d'outbox ([main.dart:257–273](../../lib/main.dart#L257-L273)). |
| Driver | Connexion, inscription conducteur/transport, accueil, profil, liste et détail des courses ([driver_routes.dart:11–38](../../lib/core/router/routes/driver_routes.dart#L11-L38)). `DriverService` lit les données conducteur, publie disponibilité et position par RPC, et charge les courses ([driver_service.dart:74–85, 122–142, 194–201](../../lib/features/driver/data/driver_service.dart#L74-L85)). | La localisation est envoyée au serveur via `update_driver_location` ([driver_service.dart:138–142](../../lib/features/driver/data/driver_service.dart#L138-L142)). Cache/outbox dédié aux écrans driver : **NON VÉRIFIÉ**; le bootstrap rattache l'outbox au service de course, pas directement à `DriverService` ([main.dart:257–273](../../lib/main.dart#L257-L273)). |
| Pro — inscription et gestion d'activité | Inscription dépannage/classique, shell/accueil, catalogue, compétences, métiers, lieu, justificatifs, identité, dossier, missions, atelier, stock, gains, wallet, SOS et courses ([pro_routes.dart:24–104](../../lib/core/router/routes/pro_routes.dart#L24-L104)). | Services pro existent pour compte, documents, catalogue, stock, gains et identité; l'inscription/dossier expose une soumission hors ligne par outbox ([pro_compte_service.dart:349–399](../../lib/features/provider/data/pro_compte_service.dart#L349-L399)); les documents précisent la mise en file idempotente ([pro_documents_service.dart:18–33](../../lib/features/provider/data/pro_documents_service.dart#L18-L33)). Les handlers document, stock et dossier sont raccordés au bootstrap ([main.dart:274–298](../../lib/main.dart#L274-L298)). |
| Admin | Connexion et MFA; dashboard, tour de contrôle, users, providers, partenaires, stock, revenu, tracking, leaderboard, notifications, paramètres, SOS, tarifs, rapports, rides, rôles, recharges et finance ([admin_routes.dart:28–136](../../lib/core/router/routes/admin_routes.dart#L28-L136)). `AdminService` appelle les RPC du tableau de bord, interroge les entités et souscrit aux notifications ([admin_service.dart:9–18, 196–230](../../lib/features/admin/data/admin_service.dart#L9-L18)). | Les routes métier sont enveloppées dans `AdminSessionGarde` et la garde commune exige flavor admin, rôle admin et vérification `is_admin` ([admin_routes.dart:37–57](../../lib/core/router/routes/admin_routes.dart#L37-L57), [route_guard.dart:241–248](../../lib/core/router/route_guard.dart#L241-L248)). Cache local/outbox admin : **NON VÉRIFIÉ**; les étapes d'initialisation de cache/outbox sont conditionnées à `!isAdmin` ([main.dart:250–299](../../lib/main.dart#L250-L299)). |
| Urgences et SOS (client/driver) | `/sos`, suivi d'intervention, services d'urgence, itinéraire d'urgence et kit de survie ([urgence_routes.dart:11–40](../../lib/core/router/routes/urgence_routes.dart#L11-L40)); dépôt de numéros et lieux d'urgence ([main.dart:193–216](../../lib/main.dart#L193-L216)). | Numéros fournis par asset, mis en cache en SharedPreferences et rechargés par RPC ([emergency_numbers_repository.dart:59–83, 149–157](../../lib/features/emergency/data/emergency_numbers_repository.dart#L59-L83)). L'accueil startup conserve une valeur locale par défaut si la lecture échoue ou dépasse son délai ([main.dart:193–216](../../lib/main.dart#L193-L216)). |
| Wallet et paiements | Écrans paiement côté client et wallet prestataire ([client_routes.dart:96](../../lib/core/router/routes/client_routes.dart#L96), [pro_routes.dart:79–82](../../lib/core/router/routes/pro_routes.dart#L79-L82)); `PaymentGatewayRegistry` ne lie ici que Moneroo au pays BJ ([main.dart:354–360](../../lib/main.dart#L354-L360)). | L'initiation appelle l'Edge Function; le statut est relu dans `moneroo_payments` ([moneroo_paiements_api.dart:34–82](../../lib/core/payments/moneroo_paiements_api.dart#L34-L82)). Le client ouvre le checkout puis sonde le serveur ([moneroo_gateway.dart:64–101](../../lib/core/payments/moneroo_gateway.dart#L64-L101)). Paiement initiable/confirmable hors ligne : **NON VÉRIFIÉ**; pas de parcours complet de paiement exécuté. |

## Composition, état et routage

Les entrées par flavor partagent `lib/main.dart` mais passent chacune leur
propre collection de routes
([main_client.dart:1–8](../../lib/main_client.dart#L1-L8),
[main_driver.dart:1–8](../../lib/main_driver.dart#L1-L8),
[main_pro.dart:1–6](../../lib/main_pro.dart#L1-L6),
[main_admin.dart:1–11](../../lib/main_admin.dart#L1-L11)).
Le routeur initialise le client à `/` et les autres flavors à leur porte, puis
construit une instance GoRouter unique
([app_router.dart:28–55](../../lib/core/router/app_router.dart#L28-L55)).
La garde isole les chemins et contrôle rôle, inscription complète et
vérification de compte ([route_guard.dart:95–152, 229–271](../../lib/core/router/route_guard.dart#L95-L152)).

Les providers de haut niveau exposent `AccessibilityController`,
`PowerModeController`, `WeatherProvider` et `PaymentGatewayRegistry`
([main.dart:345–364](../../lib/main.dart#L345-L364)). Les flux temps réel
mission/course sont souscrits par les services métier Supabase
([mission_service.dart:535–568](../../lib/features/requests/data/mission_service.dart#L535-L568),
[ride_service.dart:366–398](../../lib/features/rides/data/ride_service.dart#L366-L398)).
L'état local de chaque écran et les transitions de chargement/erreur n'ont pas
été cartographiés exhaustivement : **NON VÉRIFIÉ**.

## Cache local et mode déconnecté

- `LocalCache` est une boîte Hive chiffrée, réservée aux données de l'utilisateur
  courant; elle doit être vidée à la déconnexion ([local_cache.dart:7–11,
  23–47, 87–105](../../lib/core/storage/local_cache.dart#L7-L11)).
- Les tuiles de carte sont gardées sur disque hors Web, avec une limite de
  nettoyage annoncée de 150 MiB; cache en lecture d'abord, puis requête réseau
  si absent ([tuiles_osm.dart:34–58, 61–83, 166–177, 209–227](../../lib/core/map/tuiles_osm.dart#L34-L58)).
- L'outbox est une boîte Hive chiffrée; absence de réseau bloque le rejeu,
  retour du réseau le déclenche, délai progressif et six échecs plafonnent les
  tentatives automatiques ([outbox_service.dart:36–42, 58–83,
  183–219, 282–308](../../lib/core/offline/outbox_service.dart#L36-L42)).
  Les actions prises en charge au démarrage sont énumérées dans
  `main.dart` ([lignes 257–298](../../lib/main.dart#L257-L298)).
- Le bandeau d'outbox s'affiche quand des actions attendent; il indique leur
  reprise après retour du réseau ([bandeau_hors_ligne.dart:28–51,
  69–97](../../lib/core/widgets/bandeau_hors_ligne.dart#L28-L51)).
- Le cache de mission prévoit la relecture d'un objet encodé et le test vérifie
  les données, les données invalides et l'absence de cache
  ([mission_cache_test.dart:50–91](../../test/features/requests/mission_cache_test.dart#L50-L91)).

**Comportement réseau lent ou coupé :**

- Supabase est initialisé avec un délai de huit secondes; en cas d'erreur le
  bootstrap conserve une erreur de démarrage
  ([main.dart:169–190](../../lib/main.dart#L169-L190)). Une utilisation
  complète sans réseau dès l'ouverture n'est donc pas établie : **NON VÉRIFIÉ**.
- La vérification du profil et l'appel de rôle admin expirent après quatre
  secondes; une vérification impossible aboutit à l'état indisponible et garde
  fermées les routes protégées ([app_router.dart:92–115, 118–155,
  167–174](../../lib/core/router/app_router.dart#L92-L115)).
- Les tuiles ont des délais de connexion/réception de huit/douze secondes;
  tuiles déjà mises en cache réutilisables hors réseau, et une tuile absente
  devient transparente si le téléchargement échoue
  ([tuiles_osm.dart:21–27, 209–227](../../lib/core/map/tuiles_osm.dart#L21-L27)).
- Les numéros d'urgence sont aussi chargés depuis un asset et mis en cache
  localement ([emergency_numbers_repository.dart:59–83](../../lib/features/emergency/data/emergency_numbers_repository.dart#L59-L83)).
- Le trajet de secours en ligne droite est déclaré pour OSRM indisponible; son
  comportement exact sur appareil/réseau faible n'a pas été testé
  ([carte_config.dart:22–25](../../lib/core/map/carte_config.dart#L22-L25)).

## Thème, accessibilité et dépendances

Le thème change en fonction de l'espace de la route; client suit le réglage
système, et l'admin est forcé au mode sombre dans `MaterialApp.router`
([main.dart:417–435](../../lib/main.dart#L417-L435)). `SpaceTheme` est testé
pour quatre thèmes distincts, variantes clair/sombre et contrastes déclarés
AAA ([space_theme_test.dart:30–85](../../test/core/theme/space_theme_test.dart#L30-L85)).
Le contrôleur d'accessibilité propose trois tailles (1,0 / 1,25 / 1,5) et
persiste le choix via SharedPreferences ([accessibility_controller.dart:5–12,
20–42](../../lib/core/accessibility/accessibility_controller.dart#L5-L12)).
La taille de texte appliquée est bornée via `MediaQuery`
([main.dart:426–449](../../lib/main.dart#L426-L449)); les tests de thème
vérifient également une hauteur de bouton de 52 à 58 dp
([space_theme_test.dart:145–167](../../test/core/theme/space_theme_test.dart#L145-L167)).

| Catégorie de dépendances Flutter | Déclarations |
|---|---|
| État, navigation, HTTP, backend | Provider, GoRouter, Dio, Supabase Flutter ([pubspec.yaml:16–26](../../pubspec.yaml#L16-L26)) |
| Cartes, position, téléphone | flutter_map, geolocator, latlong2, boussole, format téléphone, URL launcher ([pubspec.yaml:31–39](../../pubspec.yaml#L31-L39)) |
| Stockage/hors ligne/sécurité | Hive, SharedPreferences, connectivity_plus, path_provider, flutter_secure_storage ([pubspec.yaml:48–53](../../pubspec.yaml#L48-L53)) |
| Push, documents, images et médias | Firebase Core/Messaging, notifications locales, image picker, permissions, file picker, cache image et ML Kit ([pubspec.yaml:68–84](../../pubspec.yaml#L68-L84)) |

Ces déclarations concernent le manifeste Flutter commun
([pubspec.yaml:10–97](../../pubspec.yaml#L10-L97)); la liste effective par
plateforme et les dépendances transitives ne sont pas auditées ici. Les
contrôles lecteur d'écran, labels sémantiques de tous les écrans, navigation
clavier, grossissement sur appareils réels et essais avec technologies
d'assistance sont **NON VÉRIFIÉS**.

## Tests présents dans le dépôt

Exemples de tests statiques existants, sans exécution lors de cette mission :

- Isolation des flavors et routes autorisées
  ([route_guard_isolation_test.dart:9–44](../../test/core/router/route_guard_isolation_test.dart#L9-L44)).
- Rejeu d'outbox, refus serveur, coupure réseau et absence de doublon
  ([outbox_service_test.dart:39–109](../../test/core/offline/outbox_service_test.dart#L39-L109)).
- Cache d'une mission et données absentes/corrompues
  ([mission_cache_test.dart:50–91](../../test/features/requests/mission_cache_test.dart#L50-L91)).
- Thèmes et contraste
  ([space_theme_test.dart:30–85](../../test/core/theme/space_theme_test.dart#L30-L85)).
- Bandeau hors ligne masqué/visible selon l'outbox
  ([bandeau_hors_ligne_test.dart:26–67](../../test/core/widgets/bandeau_hors_ligne_test.dart#L26-L67)).
- Tarification, GPS adaptatif, protocole de nuit et parcours Moneroo ont aussi
  des tests dédiés ([gps_adaptatif_test.dart:4–55](../../test/core/map/gps_adaptatif_test.dart#L4-L55),
  [protocole_nuit_test.dart:5–65](../../test/core/safety/protocole_nuit_test.dart#L5-L65)).

La couverture fonctionnelle totale et la réussite des tests actuels sont
**NON VÉRIFIÉES**.

## Taille et éléments non analysés

- **NON VÉRIFIÉ** — tailles installées des quatre applications, APK, bundle
  JavaScript et coûts de chargement; aucune compilation ni mesure n'a été faite.
  Les quatre flavors utilisent le bootstrap Flutter commun
  ([main.dart:46–55](../../lib/main.dart#L46-L55)).
- **NON VÉRIFIÉ** — rendu visuel, performances réelles, réseau lent simulé,
  mode hors ligne intégral, flux de notifications sur appareils et expérience
  d'accessibilité avec lecteur d'écran.
- **NON VÉRIFIÉ** — état des services externes, versions déployées, secrets et
  valeurs de configuration; aucun secret n'a été consulté ni reproduit.
- Le contenu de `.vscode/mcp.json` a été exclu de la lecture afin de ne pas
  risquer d'exposer des identifiants; l'inventaire de ses serveurs/outils est
  donc **NON VÉRIFIÉ**.
