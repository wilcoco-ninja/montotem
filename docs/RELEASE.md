# Release MONTOTEM

## Versioning

- Version déclarée dans `pubspec.yaml` (`version: x.y.z+n`) ;
  `n` (versionCode Android) doit augmenter à chaque publication.
- Mise à jour forcée : l'application compare sa version à la version minimale
  supportée lue côté serveur (config Supabase) et affiche un écran bloquant si
  elle est trop ancienne.

## Signature Android

- `android/key.properties` (hors dépôt, gitigné) contient :
  `storeFile`, `storePassword`, `keyAlias`, `keyPassword`.
- Le keystore `.jks` vit **uniquement** sur la machine de release et dans un
  coffre-fort de secours ; jamais dans Git, jamais dans l'APK.
- `android/app/build.gradle.kts` lit `key.properties` s'il existe, sinon
  retombe sur la clé debug (builds CI/dev). L'APK publié utilise toujours la
  vraie clé.

## Build release

```bash
flutter pub get
flutter build apk --release -t lib/main_client.dart   # et driver / pro / admin
```

En CI, le job `apk` produit un APK release en artefact à chaque push `main`
et chaque PR (signature debug en CI).

## Checklist avant publication

- [ ] `flutter analyze` : 0 issue ; `flutter test` : 100 % vert ; CI verte.
- [ ] Migrations appliquées uniquement sur `montotem`
      (`zyjivkpmgzucfiubhbsg`) avec
      `supabase db push --remote --include-all`.
- [ ] Aucun secret dans le dépôt ni dans l'APK (scan CI + contrôle manuel).
- [ ] Variables publiques injectées via `--dart-define`; aucun fichier `.env`
      dans `assets/`, aucun secret dans le bundle.
- [ ] Prise de photo testée Android + iOS, permissions refusées gérées.
- [ ] Crash reporting actif, sans données personnelles.
