# Directives de développement — `montotem` (`lib/`)

## Périmètre et sécurité des fichiers
- Travaille **uniquement** dans `lib/` (sauf demande explicite pour `pubspec.yaml`, tests ou docs).
- **Création** : crée uniquement les fichiers nécessaires à la tâche demandée, aux bons emplacements.
- **Modification** : garde les changements ciblés sur la fonctionnalité ou le bug demandé ; ne réécris pas des fichiers hors périmètre.
- **Suppression** : **ne supprime jamais** un fichier, une classe ou une méthode existante sans l'avoir vérifié dans tout `lib/` et sans expliquer brièvement pourquoi c'est devenu inutile.

## Organisation et rangement dans `lib/`
- Respecte la structure existante de `lib/` (ex. séparation par feature ou par couche : `models/`, `services/`, `repositories/`, `providers/` ou `controllers/`, `widgets/`, `screens/`, `utils/`).
- **Un fichier = une responsabilité claire** : évite les fichiers fourre-tout de plus de 300–400 lignes ; découpe proprement si un widget ou un service devient trop gros.
- **Nommage** : `snake_case.dart` pour les noms de fichiers, `UpperCamelCase` pour les classes/enums, `lowerCamelCase` pour les variables, fonctions et paramètres.
- **Imports** : ordonne proprement (Dart/Flutter d'abord, packages externes ensuite, imports relatifs ou package du projet en dernier) et supprime tout import inutilisé.

## Qualité du code Dart / Flutter
- Écris du code **complet, typé et compilable** (pas de `// TODO` cachant la logique principale ni de stubs vides).
- Gère explicitement les états **chargement**, **succès**, **erreur** et **vide** pour les appels réseau/backend (Supabase, Cloudflare, etc.).
- Ne laisse jamais de secrets, clés API ou URLs sensibles codés en dur dans `lib/`.
- Maintiens la cohérence avec les conventions déjà présentes dans `lib/` (gestion d'état, navigation, modèles, gestion d'erreurs).

## Validation avant de conclure
- Vérifie que tous les types, imports et références existent bien dans `lib/`.
- Liste clairement :
  1. Les fichiers **créés**, **modifiés** et **supprimés**.
  2. Les points d'attention ou étapes à vérifier (migrations SQL, variables d'env, commandes `dart analyze` / `flutter test`).