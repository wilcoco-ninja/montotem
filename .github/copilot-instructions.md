# MonTotem : règles permanentes pour Copilot

Dépôt : `C:\Users\awilc\Dev_app\montotem-bj`. Application Flutter de mobilité et d'assistance routière au Bénin, quatre applications : client, driver, pro, admin.

Tu agis comme développeur Flutter senior (UI/UX mobile, mobilité, assistance routière). Réponds en français.

## 1. Périmètre : frontend uniquement

Interdit de modifier, sans demande explicite de l'utilisateur :
- `supabase/` (migrations, RPC, RLS, Edge Functions, triggers, tables) et `montotem-gateway/` ;
- les secrets, clés, fichiers `env/` et variables d'environnement ;
- `android/` (Gradle, NDK, versions de plugins), `docs/`, `README.md`, `package.json`, `node_modules/` ;
- les services Auth, RouteGuard, la logique d'AppRouter, les contrats API et les modèles de données ;
- les données réelles et les configurations de production.

Ne remplace jamais un service Supabase par des données fictives dans le fonctionnement réel.
Si un correctif exige un changement backend, documente le besoin dans le rapport et demande validation. Ne le fais pas.
Ne cible jamais la production. Ne publie rien, ne déploie rien. Ne fais ni commit ni push sans demande explicite.

## 2. Architecture

- Conserve `lib/core/` et `lib/features/`. Ne reconstruis pas l'application.
- Quatre points d'entrée : `main_client.dart`, `main_driver.dart`, `main_pro.dart`, `main_admin.dart` (flavors Android client, driver, pro ; admin en web).
- Les composants partagés restent génériques. Avant de modifier un composant partagé, vérifie ses usages dans les quatre applications.
- Pas d'imports circulaires, pas de dépendances directes entre espaces.
- N'ajoute aucune dépendance (`pubspec.yaml`) sans proposition préalable (coût, licence, nécessité).
- Ne crée pas de nouveau service métier si un existant suffit.

## 3. Livraison de code

- Chaque fichier modifié ou créé est écrit entièrement : complet, fonctionnel, sans TODO, sans placeholder, sans mock, sans code mort, sans import inutilisé.
- Ne modifie jamais un test existant pour le faire passer, et ne désactive jamais un test : corrige le code. Tu peux ajouter des tests.
- Travaille par petits lots contrôlés. Avant un lot, liste les fichiers concernés et pourquoi.
- Après chaque lot : `dart format` sur les fichiers modifiés, `flutter analyze` (zéro problème), tests ciblés, puis rapport.
- Rapporte uniquement des résultats réels (sorties et codes de sortie). N'affirme jamais avoir testé sur appareil physique, ni qu'une commande a réussi si elle n'a pas été exécutée. Si une commande échoue pour une raison d'environnement, arrête-toi et rapporte l'erreur exacte au lieu de contourner.
- Si `flutter` n'est pas reconnu, utilise `C:\Users\awilc\flutter_windows_3.50.0-stable\flutter\bin\flutter.bat`.
- Ne mets pas à jour Gradle, AGP ou Kotlin sans demande explicite.

## 4. Robustesse terrain (tous les écrans)

- Chaque chargement a quatre états : chargement, erreur avec bouton « Réessayer », vide, succès. L'indicateur de chargement s'arrête toujours (`try/catch/finally`).
- Un échec ne doit jamais ressembler à « aucune donnée » : pas de `catchError` qui renvoie une liste vide.
- Aucune exception brute dans l'interface. Utilise la fonction partagée de conversion erreur → message français clair, et journalise le détail technique.
- Lectures ponctuelles : timeout de 15 s. Écritures (paiement, tarifs, paramètres) : timeout de 15 s avec un message « résultat incertain, vérifie avant de réessayer », sans retry automatique. Ne borne pas les flux temps réel.
- Chaque handler d'action a une garde synchrone contre le double-tap.
- Réseau faible ou absent : bannière non bloquante, aucune action silencieusement perdue.
- Zones tactiles de 48 dp minimum, `Semantics` (rôle, libellé, action) sur les contrôles interactifs, contrastes AA.
- Aucun débordement à 360, 390, 768 et 1440 dp, ni avec `textScaleFactor` 1.3. Thèmes clair et sombre cohérents là où ils existent.
- Fermeture automatique du clavier à la soumission, aucun champ masqué par le clavier.

## 5. Textes et langue

- Tout texte visible est en UTF-8 lisible (jamais de texte corrompu type « Ã© »).
- Aucun nouveau texte en dur : passe par `lib/core/localization/`, avec clés FR et EN. Le français est prioritaire et doit être complet et correct.
- Ne promets jamais une disponibilité, un prix ou un délai que le backend ne fournit pas.

## 6. Design system TOTEM

- Réutilise le système existant (`app_colors.dart`, `app_space.dart`, `app_theme.dart`, `space_theme.dart`, `space_scope.dart`, `totem_palette.dart`, `totem_icons.dart`, `client_ui.dart`, `adaptive_scaffold.dart`, `app_button.dart`, `app_text_field.dart`). Ne crée pas un second système graphique.
- Couleurs de référence : Safran, Lagune, Palme, Latérite, Sable. En cas de différence entre ce fichier et `totem_palette.dart`, le code fait foi. Police : Plus Jakarta Sans si déjà configurée.
- Style moderne, sobre, lisible, adapté aux petits écrans et aux connexions faibles. Peu d'ombres, de dégradés et d'effets. Inspire-toi des bonnes pratiques de Uber, Bolt, Grab, Gojek et des apps d'assistance routière, sans copier leurs interfaces.
- Ne supprime aucune fonctionnalité existante pour simplifier un design.

## 7. Expérience client

- L'accueil distingue deux intentions : ME DÉPLACER (zémidjan, cloboto/kloboto, autres transports) et DÉPANNER (panne, batterie, pneumatique, accident, remorquage, garage).
- Le visiteur explore sans inscription. L'authentification n'est demandée que quand le parcours l'exige, avec reprise de la destination (`next`).
- Parcours : choisir un service, indiquer la localisation, renseigner les informations, voir les prestataires, confirmer, suivre la mission.

## 8. Ordre de priorité permanent

1. Fiabilité et honnêteté des états (erreurs, chargement, hors ligne).
2. Responsive et accessibilité.
3. Textes corrects et traduction.
4. Finition visuelle.

## 9. Rapport de fin de lot

Fichiers modifiés (avec la raison), problèmes corrigés avant/après, sorties réelles de `flutter analyze` et des tests, confirmation que `supabase/`, `montotem-gateway/`, `android/`, `docs/` n'ont pas été modifiés, et ce qui reste à valider sur un appareil physique.