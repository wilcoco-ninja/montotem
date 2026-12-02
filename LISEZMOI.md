# LISEZMOI

Ce fichier remplaçait une ancienne procédure d'installation (zip « MONTOTEM
14 », `tool/apply_patches.dart`, `PATCHES.md`) qui n'existe plus.

Toute la documentation à jour est dans [README.md](README.md) :

- structure du projet et des flavors (`main_client.dart`, `main_driver.dart`,
  `main_pro.dart`, `main_admin.dart`) ;
- variables d'environnement (`.env.example` → `assets/.env`) ;
- lancement, qualité (`flutter analyze` / `flutter test` / `dart format`) ;
- base de données : migrations versionnées dans `supabase/migrations/`
  (appliquées dans l'ordre par `supabase db push`), RLS, RPC ;
- mode hors-ligne (outbox Hive).
