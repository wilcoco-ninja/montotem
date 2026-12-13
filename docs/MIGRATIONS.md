# Migrations Supabase

## Principe

- Chaque migration est un fichier numéroté dans `supabase/migrations/`
  (ex. `013_providers.sql`), appliqué une seule fois, dans l'ordre.
- Toutes les opérations PostgreSQL ciblent uniquement le projet distant
  `montotem` (`zyjivkpmgzucfiubhbsg`).
- Utiliser `supabase migration list --remote` pour l'inventaire et
  `supabase db push --remote --include-all` pour appliquer les migrations.
- `supabase start`, `supabase db reset` et toute connexion PostgreSQL locale
  sont interdits dans ce dépôt.
- Une migration appliquée n'est **jamais** modifiée : toute correction passe
  par une nouvelle migration.

## Contenu type d'une migration

1. Schéma (`create table`, `alter table`, index).
2. RLS (`enable row level security` + policies par rôle).
3. RPC `security definer` avec `set search_path = public` et vérification de
   rôle, pour toute écriture sensible.
4. Grants explicites (`revoke`/`grant`) pour `anon` et `authenticated`.

## Tests

- `supabase/tests/*.sql` : tests SQL (pgTAP) d'isolation RLS, de RPC et de
  rôles (admin, pro, driver, client).
- Exécution distante uniquement : SQL Editor Supabase ou psql avec un secret
  de connexion du projet distant. Ne jamais utiliser localhost/54322.
  ```bash
  supabase migration list --remote
  supabase db push --remote --include-all
  ```
- Exécution en CI : job `supabase` de `.github/workflows/ci.yml` (la CI
  échoue au moindre `not ok`).

## Critères avant toute nouvelle migration

- RLS activée sur les tables créées ou modifiées.
- Aucune fonction `security definer` exécutable par `anon` sans vérification.
- Index sur les colonnes de filtrage/jointure utilisées par le matching SOS
  et les courses ; aucune requête applicative sans `LIMIT`.

---

## Lot 1 « prod-hardening » — correspondance scripts SQL Editor → migrations versionnées

Toute la gouvernance du schéma doit passer par `supabase/migrations/` et le
projet distant lié `montotem`. Historiquement, une partie du schéma a été
construite en exécutant des scripts dans le SQL Editor de Supabase, sans passer
par des migrations versionnées. Ce document trace la conversion de ces scripts,
effectuée le 2026-12-02 (lot 1 « prod-hardening »).

Règles de conversion appliquées :

- seuls les objets **absents de toutes les migrations versionnées** sont
  convertis (jamais de `create or replace` d'une version antérieure à celle
  déjà versionnée, pour éviter toute régression) ;
- les conversions sont **idempotentes** (`if not exists`, `on conflict`,
  `create or replace`, `drop … if exists`) : les rejouer sur la base de
  production est un no-op ou rétablit l'état final attendu ;
- les fonctions dont une version **plus récente** existe déjà dans une
  migration ne sont PAS re-converties (le script source est supprimé comme
  « supersedé »).

## Migrations postérieures au lot 1

| Migration | Contenu | Écrans / code concernés |
| --- | --- | --- |
| `20261204000001_admin_postes_tour_controle` | Socle admin complet : postes (contrainte `admin_roles.level` à 5 niveaux, RPC `admin_attribuer_poste` / `admin_modifier_poste` / `admin_retirer_poste` super_admin-only avec garde-fous anti-lockout), sous-tables mission (`mission_events`, `mission_payments`, `mission_messages`), `provider_reports` + RLS lecture admin, RPC `admin_finance_summary` / `admin_resolve_report` / `admin_dashboard_stats` (041), table `admin_audit_log` + déclencheurs d'audit (F-24) | `admin_roles_screen.dart` (réécrit sur le vrai schéma `admin_roles`), Tour de Contrôle (finance, signalements, détail mission) |
| `20261204000002_app_config_socle` | Socle app_config : table + RLS/policies 063, RPC `admin_set_config` (drop surcharges + recréation), semis idempotent des 18 clés (11 tarifs courses/déplacement/SOS, `cash_credit_limit_fcfa`, `wallet_block_threshold_fcfa`, 3 commissions, `nuit_debut_heure`/`nuit_fin_heure`) — `on conflict do nothing`, jamais d'écrasement | `admin_tariffs_screen.dart` (Tarifs & prix), `admin_finance_screen.dart` (Finance & commission), `admin_parametres_screen.dart`, `main.dart` (protocole nuit) |
| `20261204000003_recharge_automatique` | Migration historique : recharge automatique déclarative par seuil ; son crédit sans confirmation serveur est désactivé par `20261210000001_financial_credit_hardening` | Ancien parcours `submit_wallet_topup`, retiré de l'interface |
| `20261210000001_financial_credit_hardening` | Verrouille `admin_credit_wallet` (aucun EXECUTE pour `PUBLIC`/`anon`/`authenticated`, garde serveur, `service_role` autorisé) ; désactive les déclarations manuelles comme source de crédit et bloque l'approbation admin des demandes historiques ; conserve les crédits Moneroo confirmés serveur et ajoute l'idempotence de son RPC d'initiation avec compatibilité de l'ancienne Edge Function ; révoque les écritures applicatives sur `ledger_entries` et retire sa policy INSERT | `provider_wallet_screen.dart` et `wallet_service.dart` (recharge Moneroo seulement), `admin_topups_screen.dart` (refus des anciennes demandes uniquement), vérification SQL `supabase/scripts/verify_financial_hardening.sql` |
| `20261205000001_ride_payment_lifecycle` | Cycle de vie paiement des courses (Lot A1) : machine à états stricte `accepted → en_route_pickup → in_progress → awaiting_payment → completed` (+ `cancelled`, `disputed`) avec migration des données (`arrived`→`en_route_pickup`, `verifying`→`awaiting_payment`) ; colonnes `fare_quoted`, `destination_arrived_at`, `paid_method` (cash\|momo), `momo_payment_id`/`momo_paid_at`, `driver_confirmed_paid_at`/`client_confirmed_paid_at` ; `ride_action` recalé (`en_route` nouveau, `complete`→`awaiting_payment`), `ride_confirm_otp` opère depuis `awaiting_payment` (code correct = double confirmation), `ride_build_json`/`rides_guard_one_active`/`update_ride_provider_position`/`create_ride` alignés ; clôture automatique `clore_ride_si_paye` (double confirmation OU grâce app_config `paiement_grace_min` après `momo_paid_at`) ; RPC `driver_mark_arrived`, `driver_confirm_payment`, `client_confirm_payment` | `ride_model.dart` (fromValue : nouveaux statuts mappés), `machine_etats.dart` (depuisCourse), UI paiement dédiée : lot suivant |
| `20261205000002_ride_payment_hotfix_cron` | Hotfix Lot A1 appliqué sur production (la version d'origine de `20261205000001` y a été poussée avant correction) : `ride_action` sans référence à `fin_abonnement` (colonne supprimée par 056), suppression de la surcharge `create_ride` à 9 arguments (prix client), `ride_confirm_otp` sans notification dupliquée, `clore_ride_si_paye` idempotent (notification unique), `cloturer_courses_paiement()` et `purger_courses_attente_paiement(p_heures)`, jobs pg_cron `montotem_ride_paiement_cloture` et `montotem_ride_paiement_purge` (*/2 min) | Aucun changement Dart |


## Correctif sécurité préparé (non appliqué)

`20261211000001_scheduled_rpc_access_hardening.sql` retire EXECUTE des rôles
`PUBLIC`, `anon` et `authenticated` sur les RPC d'automatisation
`expire_unpaid_missions`, `purge_old_notifications` et
`sync_provider_sos_profile(uuid)` si elle existe. Le propriétaire PostgreSQL
des jobs planifiés et `service_role` restent autorisés. Aucune migration n'a
été appliquée à la production pour ce correctif.

`20261211000002_dynamic_admin_rbac.sql` ajoute un catalogue fermé de
permissions et des postes configurables par le super-administrateur, puis
restreint les anciens points d'entrée non migrés au super-administrateur.
Finance reçoit initialement les deux permissions de plafonds wallet et
Validator les permissions de lecture/revue des documents. La configuration
est limitée aux 15 clés inscrites au catalogue; Storage et les RPC KYC
vérifient les permissions côté serveur. Les modules non associés à une
permission restent masqués aux postes limités. Aucun de ces correctifs n'a été
appliqué à la production.

Après application contrôlée en environnement cible, les scripts
`supabase/scripts/verify_scheduled_rpc_acl.sql`,
`supabase/scripts/verify_financial_hardening.sql` et
`supabase/scripts/verify_dynamic_admin_rbac.sql` effectuent des vérifications
en lecture seule.

## Dérogation 2026-12-05

`20261205000001_ride_payment_lifecycle.sql` a été modifié en place dans le
dépôt après application en production (version d'origine poussée). L'état
du projet distant est convergé par `20261205000002_ride_payment_hotfix_cron.sql`,
qui est idempotent. Ne plus jamais éditer une migration déjà poussée : cas
`20261205000002` créé vide puis rechargé en production, à ne pas reproduire.

## Correspondance scripts F-18 → F-31

| Script source (supprimé) | Destination | Note |
|---|---|---|
| `F-18_coffres_etoiles.sql` | `20261107000004_f18_depenser_etoiles.sql` | RPC `depenser_etoiles`, appelée par `lib/features/fun/data/fun_service.dart` — absente de toutes les migrations. |
| `F-19_tarifs_deplacement.sql` | Supersedé | Fonctions `create_ride`, `provider_kind_from_metier`, `sos_match_providers` déjà versionnées dans `037_fn_rides.sql`, `061_rides_tarif_serveur.sql`, `20261108000027_rides_tracking.sql`, `20261108000003_referentiel_metiers.sql`, `20261108000007_sos_match_v2.sql`. |
| `F-20_deplacement_atelier.sql` | Supersedé | `create_mission` → `034_fn_missions.sql` ; `provider_public_catalog` → `031_fn_provider_catalog.sql`. |
| `F-21_pannes_transmission_journal.sql` | `20261109000001_f21_journal_pannes.sql` | Pannes COURROIE_CASSEE/CHAINE_CASSEE + matrice, table `sos_pannes_journal`, RPC `sos_journaliser_panne` (appelée par `lib/features/sos/data/sos_service.dart`). La RPC `sos_demander_intervention` n'est PAS re-convertie : version corrigée déjà dans `20260416000001_sos_cycle_complet.sql`. |
| `F-22_sos_pannes_complet_metiers.sql` | Supersedé | `sos_categories_from_types` → `20261108000001` ; `sync_provider_sos_profile` → `20261108000003` ; `sos_match_providers` → `20261108000007` ; `set_provider_catalog` → `031_fn_provider_catalog.sql` / `14_catalog_priced_missions.sql`. |
| `F-23_mecanique_complete_metiers_experts.sql` | Supersedé | `provider_kind_from_metier`, `sync_provider_sos_profile` → `20261108000003_referentiel_metiers.sql`. |
| `F-24_rbac_audit_admin.sql` | `20261107000003_f24_journal_audit_admin.sql` | Table `admin_audit_log` + RPC `journaliser_action_admin` + déclencheurs d'audit + contrainte `provider_kind` à 10 kinds. Placée AVANT la série r6/r7 (qui insère dans `admin_audit_log`). |
| `F-25_fonctions_missions_manquantes.sql` | Supersedé | Les 7 fonctions (`cancel_mission`, `log_mission_event`, `mission_build_json`, `mission_provider_action`, `mission_to_json`, `my_missions`, `update_provider_position`) → `034_fn_missions.sql`. |
| `F-26_socle_multi_pays.sql` | `20261107000005_f26f27f30_socle_multi_pays.sql` | Fusion de l'état final F-26 + F-27 + F-30 (voir ci-dessous). |
| `F-27_schema_multi_pays_postgis.sql` | `20261107000005_f26f27f30_socle_multi_pays.sql` | Superset autonome (devises, zones, pays_config, villes PostGIS, colonnes zone/currency, supervision_capacite). Sa version « record » de `devise_pays`/`stamp_zone_devise` n'est pas reprise : remplacée par le correctif F-30. |
| `F-28_verrou_profiles_escalade.sql` | `20261107000006_f28_verrou_profiles.sql` | Correctif de sécurité critique : GRANT UPDATE par colonnes sur `profiles` + déclencheur garde-fou (role/is_suspended/star_points protégés). |
| `F-29_documents_urls_courtes.sql` | `20261109000002_f29_documents_chemins.sql` | Conversion one-off des URL signées longue durée en chemins Storage (no-op après première application). La convention (URL signées 5-15 min) est portée par `20261108000004/05/06/08`. |
| `F-30_correctif_stamp_zone_devise.sql` | `20261107000005_f26f27f30_socle_multi_pays.sql` | `devise_pays_v2()` typée + déclencheur rebasé dessus, fusionnés dans la migration socle. |
| `F-31_fermeture_anon.sql` | `20261109000003_f31_fermeture_anon.sql` | Default-deny : revoke public/anon sur toutes les fonctions security definer + liste blanche. Adaptation : grants de la liste blanche conditionnés (`to_regprocedure`) tant que `providers_map_public()` n'est pas versionnée (voir actions manuelles). |
| `F-32_divertissement_verification.sql` | `20261124000001_f32_sondages_verification.sql` | Sondages communautaires (tables + RPC) repris tels quels ; colonnes `otp_code`/`otp_expires_at` + trigger conservés ; `ride_build_json` FUSIONNÉ : version OTP de fin de course de `20261123000001` (table `ride_otp`, cohérente avec `ride_confirm_otp`) + clés de vérification `provider_photo`/`provider_plaque`. La version « colonnes » de F-32 n'est pas reprise : appliquée après script16, elle aurait cassé le flux « Terminer la course » sur base reconstruite. |
| `script16.sql` (historique, supprimé) | `20261123000001_script16_course_otp.sql` | Fin de course par code OTP : table `ride_otp`, statut `verifying`, `ride_action('complete')`, `ride_confirm_otp`, `ride_build_json` (exposition du code), `rides_guard_one_active`. Tout le flux était absent des migrations alors que l'app l'appelle (`ride_confirm_otp`, `ride_action`). |

## Fichiers conservés dans supabase/scripts/ et supabase/tests/

- `supabase/scripts/audit_grants.sql` — outil de diagnostic des grants,
  référencé par la migration `062_grants_moindre_privilege.sql`.
- `supabase/scripts/verify_financial_hardening.sql` — vérification post-migration
  en lecture seule des grants financiers, de la policy du grand livre et des RPC Moneroo.
- `supabase/scripts/verify_scheduled_rpc_acl.sql` — vérification post-migration
  en lecture seule des privilèges des RPC planifiés et du job d'expiration.
- `supabase/tests/rls_isolation_test.sql` — suite de référence RLS/isolation
  (section F-31 incluse) à exécuter contre la base après changement de policies.
- `supabase/tests/sos_match_v2_test.sql` — suite de référence du matching SOS.
- `supabase/tests/stock_pieces_test.sql` — suite de référence stock/pièces.
- `supabase/seed.sql` — volontairement vide, référencé par `config.toml` ;
  les référentiels sont peuplés par les migrations versionnées.

La CI échoue si un fichier de `supabase/scripts/` ou `supabase/tests/` n'est
référencé nulle part dans le dépôt (job `hygiene-supabase`).

## Actions manuelles requises

1. **`providers_map_public()`** — cette RPC (carte visiteur, appelée par
   `lib/features/auth/data/matching_service.dart`) n'existe que dans la base de
   production : sa définition n'est dans aucun script ni migration du dépôt.
   L'extraire puis la versionner :
   ```sql
   select pg_get_functiondef('public.providers_map_public()'::regprocedure);
   ```
   à exécuter dans le SQL Editor, puis créer une migration avec le résultat.
   D'ici là, la migration F-31 l'exclut proprement de la liste blanche sur une
   base reconstruite (`to_regprocedure`).
2. **Application des nouvelles migrations** : comme elles s'insèrent avant la
   dernière migration distante, utiliser
   `supabase db push --remote --include-all`.
3. Vérifier après push que le flux « Terminer la course » (statut `verifying`
   + code OTP) fonctionne sur un parcours réel : la migration
   `20261123000001` rétablit la version OTP de `ride_action`/`ride_build_json`,
   que la migration r7-tracking (`20261108000027`) ne connaît pas.
4. **Base de production** : elle a actuellement la version « colonnes » de
   `ride_build_json` (F-32, code affiché ≠ code vérifié par
   `ride_confirm_otp`). Réexécuter `20261124000001_f32_sondages_verification.sql`
   dans le SQL Editor (idempotent) pour appliquer la version fusionnée :
   flux OTP cohérent + clés `provider_photo`/`provider_plaque` conservées.
