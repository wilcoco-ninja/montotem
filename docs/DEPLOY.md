# Déploiement Android par flavor

Les flavors Android sont `client`, `driver` et `pro`. Chaque flavor possède :

- son `applicationId` ;
- son nom applicatif ;
- son schéma OAuth propre ;
- son point d'entrée Dart ;
- son fichier Firebase `google-services.json`.

## Firebase

Placez les trois fichiers fournis par Firebase à ces emplacements exacts :

```text
android/app/src/client/google-services.json
android/app/src/driver/google-services.json
android/app/src/pro/google-services.json
```

Chaque fichier doit correspondre à l'`applicationId` du flavor. Ces fichiers sont ignorés par Git. Ne jamais ajouter de clé, certificat ou fichier de signature au dépôt.

## Variables d'environnement

Les scripts utilisent `env/staging.json`. Ce fichier est ignoré par Git. Pour une autre environnement, passez explicitement un fichier JSON compatible à `flutter build`.

## APK

```powershell
./scripts/build_apk.ps1 -Flavor client
./scripts/build_apk.ps1 -Flavor driver
./scripts/build_apk.ps1 -Flavor pro
```

## AAB

```powershell
./scripts/build_aab.ps1 -Flavor client
./scripts/build_aab.ps1 -Flavor driver
./scripts/build_aab.ps1 -Flavor pro
```

Les scripts utilisent les points d'entrée suivants :

| Flavor | Point d'entrée |
| --- | --- |
| `client` | `lib/main_client.dart` |
| `driver` | `lib/main_driver.dart` |
| `pro` | `lib/main_pro.dart` |

## Signature release

La signature release reste configurée via `android/key.properties` et les fichiers de clé hors dépôt. Aucun certificat ni clé n'est créé par ces scripts.
