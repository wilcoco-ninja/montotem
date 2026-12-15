# Backend — audit statique Supabase

## Périmètre et comparaison live

Revue statique des migrations SQL locales, des fonctions Edge, et des appels
backend observés dans le code client. L'ordre ci-dessous est l'ordre des noms
de fichiers, regroupés par domaine; ce n'est **pas** une preuve de l'ordre
d'application ni de leur état de déploiement. La base n'a pas été interrogée
et aucune migration n'a été exécutée.

`docs/audit/inventaire_live.md` n'a pas été trouvé dans le dépôt au moment de
la revue (l'absence d'un fichier ne fournit pas de ligne source à citer). La
comparaison live et les écarts locaux/live sont donc **NON VÉRIFIÉS**; l'absence
de ce document ne prouve pas qu'il n'existe aucun écart.

## Migrations locales, dans l'ordre des fichiers

### Fondations, schéma applicatif et premières fonctions

| Fichier | Objets / changement repéré |
|---|---|
| [001_setup_extensions.sql:L8-L11](../../supabase/migrations/001_setup_extensions.sql#L8) | Extensions PostGIS, pg_cron, pg_net, pgcrypto. |
| [002_setup_helpers.sql:L10-L22](../../supabase/migrations/002_setup_helpers.sql#L10) | `haversine_km`, `set_updated_at`. |
| [003_setup_app_config.sql:L10-L16](../../supabase/migrations/003_setup_app_config.sql#L10) | `app_config`. |
| [01_schema_init_profiles_and_admin_roles.sql:L18-L42](../../supabase/migrations/01_schema_init_profiles_and_admin_roles.sql#L18) | `profiles`, `admin_roles`. |
| [010_profiles_admin.sql:L13-L60](../../supabase/migrations/010_profiles_admin.sql#L13) | Tables de profils/postes, `is_admin`, `is_super_admin`, trigger de profil. |
| [011_notifications.sql:L12-L69](../../supabase/migrations/011_notifications.sql#L12) | `notifications` et fonctions de notification utilisateur/admin. |
| [012_payment_emergency.sql:L12-L79](../../supabase/migrations/012_payment_emergency.sql#L12) | `payment_settings`, `emergency_numbers`, lecture des numéros d'urgence. |
| [013_providers.sql:L12-L159](../../supabase/migrations/013_providers.sql#L12) | `providers`, fonctions et triggers de localisation/type. |
| [014_provider_catalog.sql:L12-L59](../../supabase/migrations/014_provider_catalog.sql#L12) | `provider_skills`, `provider_catalog_items`, contrôle du catalogue. |
| [015_wallets_topups.sql:L12-L110](../../supabase/migrations/015_wallets_topups.sql#L12) | Wallets, transactions et demandes de recharge. |
| [016_missions.sql:L13-L128](../../supabase/migrations/016_missions.sql#L13) | Missions, étapes, événements, paiements, messages, avis, étoiles. |
| [017_rides.sql:L11-L55](../../supabase/migrations/017_rides.sql#L11) | `rides` et trigger `updated_at`. |
| [018_provider_reports.sql:L10-L23](../../supabase/migrations/018_provider_reports.sql#L10) | `provider_reports`. |
| [019_commission_rules.sql:L12-L71](../../supabase/migrations/019_commission_rules.sql#L12) | `commission_rules` et lecture/résolution de taux. |
| [02_payment_settings_config.sql:L5](../../supabase/migrations/02_payment_settings_config.sql#L5) | Insère/réconcilie les réglages de paiement; valeurs non reproduites. |
| [020_vehicles_maintenance.sql:L9-L27](../../supabase/migrations/020_vehicles_maintenance.sql#L9) | `vehicles`, `maintenance_rules`. |
| [03_emergency_data_updates.sql:L9-L20](../../supabase/migrations/03_emergency_data_updates.sql#L9) | Recrée/met à jour `emergency_numbers`. |
| [030_fn_registration.sql:L10-L135](../../supabase/migrations/030_fn_registration.sql#L10) | `register_profile` et ACL. |
| [031_fn_provider_catalog.sql:L11-L55](../../supabase/migrations/031_fn_provider_catalog.sql#L11) | Catalogue public prestataire et écriture du catalogue. |
| [032_fn_provider_identity_momo.sql:L11-L91](../../supabase/migrations/032_fn_provider_identity_momo.sql#L11) | Upload identité, identité et Mobile Money prestataire. |
| [033_fn_provider_skills.sql:L10-L36](../../supabase/migrations/033_fn_provider_skills.sql#L10) | Ajout/retrait de compétences. |
| [034_fn_missions.sql:L13-L425](../../supabase/migrations/034_fn_missions.sql#L13) | Création, actions, liste/détail, position et annulation de mission. |
| [035_fn_mission_payments.sql:L11-L149](../../supabase/migrations/035_fn_mission_payments.sql#L11) | Déclaration, confirmation, rejet de paiement de mission. |
| [036_fn_mission_messages_reviews.sql:L11-L99](../../supabase/migrations/036_fn_mission_messages_reviews.sql#L11) | Messages, avis, signalements prestataire. |
| [037_fn_rides.sql:L11-L334](../../supabase/migrations/037_fn_rides.sql#L11) | Création, actions, détail et liste des courses. |
| [038_fn_rides_tracking.sql:L12-L80](../../supabase/migrations/038_fn_rides_tracking.sql#L12) | Position conducteur et courses proches. |
| [039_fn_commissions.sql:L11-L117](../../supabase/migrations/039_fn_commissions.sql#L11) | Commissions courses/interventions, blocage wallet et trigger course. |
| [04_test_notifications.sql:L9-L35](../../supabase/migrations/04_test_notifications.sql#L9) | Déclarations de table/fonctions de notification; aucun test exécuté. |
| [040_fn_wallet_topups.sql:L11-L144](../../supabase/migrations/040_fn_wallet_topups.sql#L11) | Déclaration de recharge, crédit et décision admin; ACL explicites. |
| [041_fn_admin_stats.sql:L12-L145](../../supabase/migrations/041_fn_admin_stats.sql#L12) | Statistiques, statut prestataire, résolution de signalements. |
| [042_fn_admin_rides.sql:L10-L36](../../supabase/migrations/042_fn_admin_rides.sql#L10) | Liste et annulation admin des courses. |
| [043_fn_admin_commission.sql:L10-L137](../../supabase/migrations/043_fn_admin_commission.sql#L10) | RPC liste/ajout/suppression/synthèse commissions. |
| [044_fn_earnings_summaries.sql:L10-L183](../../supabase/migrations/044_fn_earnings_summaries.sql#L10) | Synthèses gains prestataire et revenus admin. |
| [045_fn_sos_nearest.sql:L11-L118](../../supabase/migrations/045_fn_sos_nearest.sql#L11) | Fonctions de proximité, limites carte et véhicules. |
| [046_fn_push_dispatch.sql:L12-L47](../../supabase/migrations/046_fn_push_dispatch.sql#L12) | `internal_settings`, dispatch push et trigger. |
| [047_driver_separation.sql:L11-L27](../../supabase/migrations/047_driver_separation.sql#L11) | Champs profil et inscription conducteur. |
| [048_app_config_tariffs.sql:L10](../../supabase/migrations/048_app_config_tariffs.sql#L10) | Insère des réglages de tarifs; valeurs non reproduites. |

### RLS, stockage, temps réel et révisions du schéma

| Fichier | Objets / changement repéré |
|---|---|
| [05_missions_and_travel_fees.sql:L22-L205](../../supabase/migrations/05_missions_and_travel_fees.sql#L22) | Révisions profils/prestataires/missions, frais de trajet et fonctions associées. |
| [050_rls_policies.sql:L10-L165](../../supabase/migrations/050_rls_policies.sql#L10) | Active RLS et pose les policies du noyau; détail ci-dessous. |
| [051_storage_policies.sql:L9-L48](../../supabase/migrations/051_storage_policies.sql#L9) | Policies `storage.objects` pour IDs de bucket `avatars` et `documents`; ne crée pas ces buckets. |
| [052_realtime_publication.sql:L10-L20](../../supabase/migrations/052_realtime_publication.sql#L10) | Publication `supabase_realtime` sur tables de notifications, missions, courses, wallet et prestataires. |
| [053_devises_zones.sql:L20-L95](../../supabase/migrations/053_devises_zones.sql#L20) | Référentiels devises/zones et fonctions monétaires. |
| [054_double_ledger.sql:L30-L224](../../supabase/migrations/054_double_ledger.sql#L30) | Champs de double solde, `ledger_entries`, immutabilité et miroir des transactions. |
| [055_commission_devise.sql:L40-L387](../../supabase/migrations/055_commission_devise.sql#L40) | Commission fixe/min/max, dette cash, limites, paiement de commission et solde double ledger. |
| [056_drop_subscription.sql:L13](../../supabase/migrations/056_drop_subscription.sql#L13) | Révision du schéma prestataire lors du retrait des abonnements. |
| [057_set_provider_availability.sql:L11-L80](../../supabase/migrations/057_set_provider_availability.sql#L11) | Révisions des synthèses de revenus/gains. |
| [058_admin_earnings.sql:L10-L161](../../supabase/migrations/058_admin_earnings.sql#L10) | Revenus/gains admin et fonctions de commissions. |
| [06_missions_travel_and_prank_control.sql:L7-L77](../../supabase/migrations/06_missions_travel_and_prank_control.sql#L7) | Indicateurs mission, paiement trajet et anti-abus. |
| [060_cron_jobs.sql:L9-L56](../../supabase/migrations/060_cron_jobs.sql#L9) | Expiration de missions et purge notifications. |
| [061_rides_tarif_serveur.sql:L41-L280](../../supabase/migrations/061_rides_tarif_serveur.sql#L41) | Révisions serveur des tarifs/actions ride et ACL. |
| [062_grants_moindre_privilege.sql:L33-L40](../../supabase/migrations/062_grants_moindre_privilege.sql#L33) | Retire les écritures client sur `subscription_plans` et `ledger_entries`. |
| [063_app_config_rls_admin_rpc.sql:L46-L105](../../supabase/migrations/063_app_config_rls_admin_rpc.sql#L46) | RLS `app_config`, `admin_set_config`, disponibilité prestataire. |
| [064_avis_etoiles.sql:L23-L408](../../supabase/migrations/064_avis_etoiles.sql#L23) | Avis course, étoiles et révisions des fonctions associées. |
| [065_supprimer_mon_compte.sql:L30](../../supabase/migrations/065_supprimer_mon_compte.sql#L30) | RPC de suppression du compte. |
| [066_search_path_pg_temp.sql:L25-L77](../../supabase/migrations/066_search_path_pg_temp.sql#L25) | Durcissement `search_path` de fonctions éligibles. |
| [07_rides_wallets_postgis.sql:L14-L569](../../supabase/migrations/07_rides_wallets_postgis.sql#L14) | Reprise de structures/fonctions historiques autour des profils, wallets, courses et PostGIS. |
| [08_providers_catalog_rls.sql:L13-L687](../../supabase/migrations/08_providers_catalog_rls.sql#L13) | RLS providers/catalogue et fonctions d'inscription, catalogue, localisation. |
| [09_missions_payments_reviews.sql:L2-L94](../../supabase/migrations/09_missions_payments_reviews.sql#L2) | Remplace les actions mission et modifie les données mission/prestataire. |
| [099_verify_all.sql:L84-L113](../../supabase/migrations/099_verify_all.sql#L84) | Requêtes de vérification écrites dans le fichier; ce n'est pas une preuve d'exécution ou d'état live. |
| [10_subscriptions_identity_admin.sql:L18-L383](../../supabase/migrations/10_subscriptions_identity_admin.sql#L18) | Abonnements, appareils, identité, policies et RPC. |
| [12_storage_push_realtime.sql:L41-L158](../../supabase/migrations/12_storage_push_realtime.sql#L41) | Policies de stockage, push et publication realtime. |
| [13_providers_nearest.sql:L12](../../supabase/migrations/13_providers_nearest.sql#L12) | Fonction de proximité prestataires. |
| [14_catalog_priced_missions.sql:L199-L675](../../supabase/migrations/14_catalog_priced_missions.sql#L199) | Missions tarifées, catalogue, paiement, notifications et fonctions. |
| [15_ride_tariffs.sql:L9](../../supabase/migrations/15_ride_tariffs.sql#L9) | Insère des tarifs course dans `app_config`; valeurs non reproduites. |
| [16_transport_providers.sql:L14-L113](../../supabase/migrations/16_transport_providers.sql#L14) | Fonctions carte et garde de type prestataire pour mission. |
| [17_driver_location_admin_rides.sql:L10-L96](../../supabase/migrations/17_driver_location_admin_rides.sql#L10) | Position conducteur et RPC courses admin. |
| [18_apply_momo_commission.sql:L60-L175](../../supabase/migrations/18_apply_momo_commission.sql#L60) | Révisions commissions Mobile Money et blocage wallet. |
| [19_admin_rpc_missing.sql:L9-L306](../../supabase/migrations/19_admin_rpc_missing.sql#L9) | Fonctions admin/notifications, demandes et wallet. |

### SOS, dossiers professionnels, contrôle admin et dernières évolutions

| Fichier | Objets / changement repéré |
|---|---|
| [20260415000001_sos_panne_module.sql:L25-L725](../../supabase/migrations/20260415000001_sos_panne_module.sql#L25) | Référentiels/interventions SOS, RPC et policies. |
| [20260416000000_realtime_sos_publication.sql:L24](../../supabase/migrations/20260416000000_realtime_sos_publication.sql#L24) | Ajoute `sos_interventions` à realtime. |
| [20260416000001_sos_cycle_complet.sql:L26-L451](../../supabase/migrations/20260416000001_sos_cycle_complet.sql#L26) | Cycle SOS, événements/avis et RPC. |
| [20260416000002_recharges_moneroo.sql:L44-L245](../../supabase/migrations/20260416000002_recharges_moneroo.sql#L44) | `moneroo_payments`; fonctions d'intention, confirmation et échec. |
| [20261106_apply_travel_commission.sql:L10-L75](../../supabase/migrations/20261106_apply_travel_commission.sql#L10) | Révise commission trajet et confirmation de paiement mission. |
| [20261107000001_atelier_etagere.sql:L49-L378](../../supabase/migrations/20261107000001_atelier_etagere.sql#L49) | Ateliers, pièces, stock, stations et RPC. |
| [20261107000002_atelier_consommation_mission.sql:L40-L172](../../supabase/migrations/20261107000002_atelier_consommation_mission.sql#L40) | Pièces consommées par mission et RPC associées. |
| [20261107000003_f24_journal_audit_admin.sql:L40-L186](../../supabase/migrations/20261107000003_f24_journal_audit_admin.sql#L40) | Journal admin, fonction d'écriture et triggers d'audit. |
| [20261107000004_f18_depenser_etoiles.sql:L9](../../supabase/migrations/20261107000004_f18_depenser_etoiles.sql#L9) | Fonction de dépense d'étoiles. |
| [20261107000005_f26f27f30_socle_multi_pays.sql:L30-L485](../../supabase/migrations/20261107000005_f26f27f30_socle_multi_pays.sql#L30) | Devises/zones/pays/villes, colonnes et triggers de contexte pays, RPC. |
| [20261107000006_f28_verrou_profiles.sql:L25-L58](../../supabase/migrations/20261107000006_f28_verrou_profiles.sql#L25) | Garde sur champs sensibles du profil et trigger. |
| [20261108000000_admin_audit_log.sql:L29-L80](../../supabase/migrations/20261108000000_admin_audit_log.sql#L29) | Journal admin, lecture RLS, RPC d'écriture. |
| [20261108000001_referentiel_vehicules.sql:L110-L241](../../supabase/migrations/20261108000001_referentiel_vehicules.sql#L110) | Référentiels véhicules et triggers d'audit; altérations SOS. |
| [20261108000002_referentiel_pieces.sql:L28-L160](../../supabase/migrations/20261108000002_referentiel_pieces.sql#L28) | Familles/pièces/pannes et audit. |
| [20261108000003_referentiel_metiers.sql:L24-L143](../../supabase/migrations/20261108000003_referentiel_metiers.sql#L24) | Métiers/compétences et altérations SOS. |
| [20261108000004_referentiel_justificatifs.sql:L20-L45](../../supabase/migrations/20261108000004_referentiel_justificatifs.sql#L20) | Types de justificatifs et trigger d'audit. |
| [20261108000005_pro_documents_socle.sql:L86-L278](../../supabase/migrations/20261108000005_pro_documents_socle.sql#L86) | Documents/compétences/tests/propositions, bucket privé et policies. |
| [20261108000006_pro_documents_rpc.sql:L29-L529](../../supabase/migrations/20261108000006_pro_documents_rpc.sql#L29) | RPC de dossiers pro, compétences, propositions et validation admin. |
| [20261108000007_sos_match_v2.sql:L47-L178](../../supabase/migrations/20261108000007_sos_match_v2.sql#L47) | Mode de matching SOS et badges. |
| [20261108000008_admin_partenaires.sql:L35-L285](../../supabase/migrations/20261108000008_admin_partenaires.sql#L35) | RPC d'administration partenaires/référentiels. |
| [20261108000009_lieux_outillage.sql:L60-L695](../../supabase/migrations/20261108000009_lieux_outillage.sql#L60) | Lieux/outils, policies et RPC. |
| [20261108000010_lieux_outillage_rpc.sql:L34-L386](../../supabase/migrations/20261108000010_lieux_outillage_rpc.sql#L34) | Garde et RPC des lieux/outils. |
| [20261108000011_lieux_outillage_admin_rpc.sql:L30-L81](../../supabase/migrations/20261108000011_lieux_outillage_admin_rpc.sql#L30) | RPC admin lieux/outils. |
| [20261108000012_lieux_outillage_fiche_publique.sql:L40](../../supabase/migrations/20261108000012_lieux_outillage_fiche_publique.sql#L40) | Fiche publique prestataire. |
| [20261108000013_r6_correction_outillage.sql:L49-L343](../../supabase/migrations/20261108000013_r6_correction_outillage.sql#L49) | Corrections de garde de profil, fiche publique et propositions. |
| [20261108000014_r6_stock_pieces.sql:L32-L195](../../supabase/migrations/20261108000014_r6_stock_pieces.sql#L32) | Stock/mouvements de pièces, ajustement/suppression. |
| [20261108000015_r6_rpc_stock_facture.sql:L38-L309](../../supabase/migrations/20261108000015_r6_rpc_stock_facture.sql#L38) | Lignes de facture pièces et RPC stock/usage/annulation. |
| [20261108000016_r6_admin_stock.sql:L34-L184](../../supabase/migrations/20261108000016_r6_admin_stock.sql#L34) | RPC admin stock/propositions/factures. |
| [20261108000017_r6_admin_file_lieux.sql:L19](../../supabase/migrations/20261108000017_r6_admin_file_lieux.sql#L19) | RPC de file admin des lieux. |
| [20261108000018_r7_compte_etat.sql:L115-L637](../../supabase/migrations/20261108000018_r7_compte_etat.sql#L115) | État/historique compte pro, machine à états, triggers et transitions. |
| [20261108000019_r7_confirmation_contact.sql:L64-L282](../../supabase/migrations/20261108000019_r7_confirmation_contact.sql#L64) | Tentatives contact et RPC de confirmation OTP. |
| [20261108000020_r7_precontroles.sql:L53-L298](../../supabase/migrations/20261108000020_r7_precontroles.sql#L53) | Champs de pré-contrôle/scan et RPC de soumission/validation. |
| [20261108000021_r7_file_verif.sql:L47-L578](../../supabase/migrations/20261108000021_r7_file_verif.sql#L47) | Claims de vérification, double validation, RPC admin. |
| [20261108000022_r7_visibilite.sql:L47-L516](../../supabase/migrations/20261108000022_r7_visibilite.sql#L47) | Visibilité/compatibilité pro et matching SOS. |
| [20261108000023_r7_admin_mfa.sql:L72-L751](../../supabase/migrations/20261108000023_r7_admin_mfa.sql#L72) | Helpers MFA, rôles staff, demandes et RPC admin sensibles. |
| [20261108000024_r7_audit_append_only.sql:L40-L170](../../supabase/migrations/20261108000024_r7_audit_append_only.sql#L40) | Append-only audit admin, alertes et détection d'anomalies. |
| [20261108000025_r7_purge_identite.sql:L60-L147](../../supabase/migrations/20261108000025_r7_purge_identite.sql#L60) | RPC et job de purge d'identité. |
| [20261108000026_wallet_topups.sql:L13-L220](../../supabase/migrations/20261108000026_wallet_topups.sql#L13) | Table/policy recharges, RPC et ajout realtime. |
| [20261108000027_rides_tracking.sql:L13-L352](../../supabase/migrations/20261108000027_rides_tracking.sql#L13) | Localisation ride et fonctions JSON/liste/détail/action/création. |
| [20261108000028_cron_jobs.sql:L9-L28](../../supabase/migrations/20261108000028_cron_jobs.sql#L9) | Planification expiry missions et rétention notifications. |
| [20261108000029_earnings_and_revenue_summaries.sql:L7-L197](../../supabase/migrations/20261108000029_earnings_and_revenue_summaries.sql#L7) | Révisions des synthèses revenus/gains. |
| [20261108000030_remove_subscription.sql:L8-L18](../../supabase/migrations/20261108000030_remove_subscription.sql#L8) | Nettoyage/retrait abonnements. |
| [20261108000031_commission_idempotence.sql:L9](../../supabase/migrations/20261108000031_commission_idempotence.sql#L9) | Index unique d'idempotence commission ride. |
| [20261108000032_extend_wallet_transaction_kinds.sql:L7-L10](../../supabase/migrations/20261108000032_extend_wallet_transaction_kinds.sql#L7) | Extension des types de transaction wallet. |
| [20261109000001_f21_journal_pannes.sql:L49-L80](../../supabase/migrations/20261109000001_f21_journal_pannes.sql#L49) | Journal panne SOS et RPC. |
| [20261109000002_f29_documents_chemins.sql:L21-L30](../../supabase/migrations/20261109000002_f29_documents_chemins.sql#L21) | Correction de chemins documents; valeurs non reproduites. |
| [20261109000003_f31_fermeture_anon.sql:L22-L55](../../supabase/migrations/20261109000003_f31_fermeture_anon.sql#L22) | Révocation dynamique des fonctions `SECURITY DEFINER` de `PUBLIC, anon`, puis allowlist publique nommée. |
| [20261123000001_script16_course_otp.sql:L27-L428](../../supabase/migrations/20261123000001_script16_course_otp.sql#L27) | OTP course et garde d'une course active. |
| [20261124000001_f32_sondages_verification.sql:L31-L250](../../supabase/migrations/20261124000001_f32_sondages_verification.sql#L31) | Sondages/votes et OTP course. |
| [20261203000001_rides_nearby_coords.sql:L17](../../supabase/migrations/20261203000001_rides_nearby_coords.sql#L17) | Révision `rides_nearby`. |
| [20261203000002_admin_sos_config_sondages.sql:L34-L127](../../supabase/migrations/20261203000002_admin_sos_config_sondages.sql#L34) | Policies SOS/admin et RPC sondage. |
| [20261203000003_fun_sondage_socle.sql:L31-L147](../../supabase/migrations/20261203000003_fun_sondage_socle.sql#L31) | Tables/fonctions socle sondage. |
| [20261204000001_admin_postes_tour_controle.sql:L36-L508](../../supabase/migrations/20261204000001_admin_postes_tour_controle.sql#L36) | Postes admin, fonctions, policies Tour de Contrôle et audit. |
| [20261204000002_app_config_socle.sql:L29-L108](../../supabase/migrations/20261204000002_app_config_socle.sql#L29) | RLS, schéma et RPC de configuration admin. |
| [20261204000003_recharge_automatique.sql:L8-L139](../../supabase/migrations/20261204000003_recharge_automatique.sql#L8) | Seuil auto par devise et révision de déclaration recharge. |
| [20261205000001_ride_payment_lifecycle.sql:L65-L873](../../supabase/migrations/20261205000001_ride_payment_lifecycle.sql#L65) | Champs de paiement ride, cycle de paiement/OTP/clôture et trigger. |
| [20261205000002_ride_payment_hotfix_cron.sql:L31-L610](../../supabase/migrations/20261205000002_ride_payment_hotfix_cron.sql#L31) | Correctifs RPC ride/OTP/paiement et jobs clôture/purge. |
| [20261208000002_ride_otp_hardening.sql:L7-L29](../../supabase/migrations/20261208000002_ride_otp_hardening.sql#L7) | RLS, privilèges et contraintes `ride_otp`. |
| [20261209000001_providers_map_public.sql:L7-L40](../../supabase/migrations/20261209000001_providers_map_public.sql#L7) | RPC carte publique prestataires et grants. |
| [20261209000002_revoke_public_selected_admin_rpc.sql:L3-L20](../../supabase/migrations/20261209000002_revoke_public_selected_admin_rpc.sql#L3) | Révocation puis grants authentifiés sur RPC admin nommées. |
| [20261209000003_admin_roles_mfa_hardening.sql:L10-L591](../../supabase/migrations/20261209000003_admin_roles_mfa_hardening.sql#L10) | Durcissement MFA/postes et policies admin. |
| [20261209000004_public_provider_data_hardening.sql:L28-L431](../../supabase/migrations/20261209000004_public_provider_data_hardening.sql#L28) | Sépare RPC publiques/internes et revoit grants prestataires/SOS/admin. |

## Tables principales et colonnes clés

Cette sélection documente les colonnes utiles aux flux et contrôles cités ici;
ce n'est pas une transcription intégrale de tout le schéma.

| Table | Colonnes clés constatées dans les définitions locales |
|---|---|
| `app_config` | `key`, `value_int`, `value_json`, `note`, `updated_at` ([003_setup_app_config.sql:L10-L16](../../supabase/migrations/003_setup_app_config.sql#L10)). |
| `profiles` | `id`, `role`, nom/prénom/téléphone/email, état d'inscription, points, pays, suspension, horodatages ([010_profiles_admin.sql:L13-L28](../../supabase/migrations/010_profiles_admin.sql#L13)). |
| `admin_roles` | `user_id`, `level`, `granted_by`, `created_at`; contrainte ultérieure sur cinq niveaux ([010_profiles_admin.sql:L31-L37](../../supabase/migrations/010_profiles_admin.sql#L31), [20261204000001_admin_postes_tour_controle.sql:L34-L41](../../supabase/migrations/20261204000001_admin_postes_tour_controle.sql#L34)). |
| `providers` | `id`, `business_name`, `metier`, `provider_kind`, structure/taille; définition et champs évoluent ([013_providers.sql:L12-L30](../../supabase/migrations/013_providers.sql#L12)). |
| `missions` / `mission_payments` | Identifiants client/prestataire, véhicule, description/problème, statut, frais/total/paiement; paiement lié par `mission_id`, `kind`, montant, opérateur, référence et états de confirmation/rejet ([016_missions.sql:L13-L31](../../supabase/migrations/016_missions.sql#L13), [016_missions.sql:L80-L94](../../supabase/migrations/016_missions.sql#L80)). |
| `rides` | Client/prestataire, type/statut, coordonnées départ/arrivée, distance, tarif, méthode de paiement; champs de confirmation ajoutés par la suite ([017_rides.sql:L11-L29](../../supabase/migrations/017_rides.sql#L11), [20261205000001_ride_payment_lifecycle.sql:L65-L71](../../supabase/migrations/20261205000001_ride_payment_lifecycle.sql#L65)). |
| `notifications` | Destinataire, `admins_only`, type/titre/corps, payload, lecture, date ([011_notifications.sql:L12-L27](../../supabase/migrations/011_notifications.sql#L12)). |
| `device_tokens` | Jeton, propriétaire utilisateur, plateforme iOS/Android, dernière mise à jour ([10_subscriptions_identity_admin.sql:L91-L99](../../supabase/migrations/10_subscriptions_identity_admin.sql#L91)). |
| `wallets` / `wallet_transactions` | Propriétaire prestataire, solde FCFA, blocage; transactions typées, montant, solde après, référence/auteur/date; colonnes double ledger ajoutées plus tard ([015_wallets_topups.sql:L12-L40](../../supabase/migrations/015_wallets_topups.sql#L12), [054_double_ledger.sql:L30-L35](../../supabase/migrations/054_double_ledger.sql#L30)). |
| `wallet_topup_requests` | Prestataire, montant, opérateur, téléphone, référence transaction, statut, motif/relecteur et dates ([015_wallets_topups.sql:L92-L110](../../supabase/migrations/015_wallets_topups.sql#L92)). |
| `ledger_entries` | Devise, type, montant signé en unité mineure, soldes payable/dette après mouvement, idempotence, référence, note, date ([054_double_ledger.sql:L46-L62](../../supabase/migrations/054_double_ledger.sql#L46)). |
| `commission_rules` | Catégorie de service, type prestataire/véhicule, taux, actif; montants fixes et bornes ajoutés après ([019_commission_rules.sql:L12-L36](../../supabase/migrations/019_commission_rules.sql#L12), [055_commission_devise.sql:L40-L43](../../supabase/migrations/055_commission_devise.sql#L40)). |
| `moneroo_payments` | Référence, compte, montant/devise, identifiant et URL Moneroo, état, réponse brute et dates ([20260416000002_recharges_moneroo.sql:L44-L62](../../supabase/migrations/20260416000002_recharges_moneroo.sql#L44)). |
| `admin_audit_log` | Identité admin nullable, action, cible, détails JSON et horodatage ([20261108000000_admin_audit_log.sql:L29-L43](../../supabase/migrations/20261108000000_admin_audit_log.sql#L29)). |
| `pro_document` / `pro_competence` / `pro_test_pratique` | Prestataire, type/chemin/MIME/taille/statut/validation/expiration; niveaux déclarés/validés et résultats d'essais ([20261108000005_pro_documents_socle.sql:L97-L108,113-L137,139-L155](../../supabase/migrations/20261108000005_pro_documents_socle.sql#L97)). |
| `staff_role` / `staff_role_demande` | Rôle spécialisé, actif, attribution; demandes d'accès avec action, demandeur/validateur, expiration et statut ([20261108000023_r7_admin_mfa.sql:L456-L498](../../supabase/migrations/20261108000023_r7_admin_mfa.sql#L456)). |

D'autres tables métier sont listées dans les migrations au-dessus, notamment
`sos_interventions`, `ride_otp`, tables d'atelier/stock, sondages, référentiels
de lieux/outils et `admin_alerte` ([20260415000001_sos_panne_module.sql:L25-L393](../../supabase/migrations/20260415000001_sos_panne_module.sql#L25),
[20261123000001_script16_course_otp.sql:L27-L33](../../supabase/migrations/20261123000001_script16_course_otp.sql#L27),
[20261107000001_atelier_etagere.sql:L49-L102](../../supabase/migrations/20261107000001_atelier_etagere.sql#L49),
[20261124000001_f32_sondages_verification.sql:L31-L55](../../supabase/migrations/20261124000001_f32_sondages_verification.sql#L31),
[20261108000009_lieux_outillage.sql:L60-L114](../../supabase/migrations/20261108000009_lieux_outillage.sql#L60),
[20261108000024_r7_audit_append_only.sql:L63-L75](../../supabase/migrations/20261108000024_r7_audit_append_only.sql#L63)).

## RLS et policies par table

Les policies ci-dessous sont des déclarations locales dans plusieurs migrations
qui se remplacent parfois. Elles ne prouvent pas l'état RLS ni les prédicats
effectifs du projet déployé. Le noyau `050_rls_policies.sql` définit les
policies suivantes :

| Table | Policies et condition essentielle déclarée |
|---|---|
| `profiles` | `profiles_select`: propriétaire ou admin; `profiles_update_own`: propriétaire ([050_rls_policies.sql:L34-L40](../../supabase/migrations/050_rls_policies.sql#L34)). |
| `admin_roles` | Ancienne `admin_roles_select`: `is_admin`; remplacée dans la migration de durcissement par lecture complète avec `admin_peut_gerer_postes()` et lecture propre par utilisateur admin ([050_rls_policies.sql:L42-L45](../../supabase/migrations/050_rls_policies.sql#L42), [20261209000003_admin_roles_mfa_hardening.sql:L584-L596](../../supabase/migrations/20261209000003_admin_roles_mfa_hardening.sql#L584)). |
| `notifications` | `notifications_select` et `notifications_mark_read`: destinataire, ou notification admin pour admin ([050_rls_policies.sql:L47-L56](../../supabase/migrations/050_rls_policies.sql#L47)). |
| `payment_settings` / `emergency_numbers` | Lecture authentifiée des réglages actifs ou admin; numéros d'urgence en lecture `anon, authenticated` ([050_rls_policies.sql:L59-L67](../../supabase/migrations/050_rls_policies.sql#L59)). |
| `providers` / `provider_skills` / `provider_catalog_items` | Lecture propriétaire/admin; update provider seulement propriétaire dans le noyau ([050_rls_policies.sql:L69-L83](../../supabase/migrations/050_rls_policies.sql#L69)). |
| `wallets` / `wallet_transactions` / `wallet_topup_requests` | Lecture propriétaire du wallet ou admin ([050_rls_policies.sql:L85-L96](../../supabase/migrations/050_rls_policies.sql#L85)); la migration récente retire l'écriture directe client sur les demandes ([20261108000026_wallet_topups.sql:L47-L53](../../supabase/migrations/20261108000026_wallet_topups.sql#L47)). |
| `missions` | Lecture client/prestataire impliqué ou admin ([050_rls_policies.sql:L98-L103](../../supabase/migrations/050_rls_policies.sql#L98)). |
| `mission_items` / `mission_payments` / `mission_messages` | Lecture par lien avec mission accessible/participants selon policies de base ([050_rls_policies.sql:L105-L132](../../supabase/migrations/050_rls_policies.sql#L105)). |
| `mission_events` / `provider_reports` / `commission_rules` | Policies noyau en lecture admin ([050_rls_policies.sql:L114-L158](../../supabase/migrations/050_rls_policies.sql#L114)); la Tour de Contrôle ajoute des lectures admin pour événements, paiements, messages et rapports ([20261204000001_admin_postes_tour_controle.sql:L282-L299](../../supabase/migrations/20261204000001_admin_postes_tour_controle.sql#L282)). |
| `mission_reviews` / `star_points_ledger` / `rides` | Lecture des participants, avec `is_admin` selon table ([050_rls_policies.sql:L133-L148](../../supabase/migrations/050_rls_policies.sql#L133)). |
| `vehicles` / `maintenance_rules` | `v_own` pour propriétaire; `m_own` via véhicule du propriétaire ([050_rls_policies.sql:L160-L167](../../supabase/migrations/050_rls_policies.sql#L160)). |
| `app_config` | Lecture de tous les authentifiés; insert/update par `is_admin` dans les policies déclarées ([063_app_config_rls_admin_rpc.sql:L46-L62](../../supabase/migrations/063_app_config_rls_admin_rpc.sql#L46), reprise [20261204000002_app_config_socle.sql:L42-L56](../../supabase/migrations/20261204000002_app_config_socle.sql#L42)). |
| `ledger_entries` | `ledger_lecture_proprio` pour propriétaire/admin; policy d'insert est déclarée mais les privilèges client d'écriture sont ensuite retirés ([054_double_ledger.sql:L88-L102](../../supabase/migrations/054_double_ledger.sql#L88), [062_grants_moindre_privilege.sql:L33-L40](../../supabase/migrations/062_grants_moindre_privilege.sql#L33)). |
| `admin_audit_log` / `admin_alerte` | Lecture `is_admin`; journal sans écriture directe déclarée, alertes lisibles par admin ([20261108000000_admin_audit_log.sql:L45-L52](../../supabase/migrations/20261108000000_admin_audit_log.sql#L45), [20261108000024_r7_audit_append_only.sql:L77-L84](../../supabase/migrations/20261108000024_r7_audit_append_only.sql#L77)). |
| `pro_metier` / `pro_competence` / `pro_document` / `pro_test_pratique` / `proposition_referentiel` | Lecture propriétaire ou admin (proposition par proposant/admin) ([20261108000005_pro_documents_socle.sql:L198-L222](../../supabase/migrations/20261108000005_pro_documents_socle.sql#L198)). |
| `staff_role` / `staff_role_demande` | Lecture de son rôle/demande ou admin ([20261108000023_r7_admin_mfa.sql:L469-L511](../../supabase/migrations/20261108000023_r7_admin_mfa.sql#L469)). |
| `subscription_plans` / `subscription_requests` | Plans actifs lisibles par authentifiés (ou admin); écritures plan admin; demande lisible par propriétaire/admin ([10_subscriptions_identity_admin.sql:L127-L156](../../supabase/migrations/10_subscriptions_identity_admin.sql#L127)). |
| `device_tokens` | RLS activée et privilèges directs authentifiés révoqués; les migrations exposent `register_device_token` comme RPC authentifiée ([10_subscriptions_identity_admin.sql:L91-L99, L125-L166, L420-L422](../../supabase/migrations/10_subscriptions_identity_admin.sql#L91)). |
| `storage.objects` | Anciennes policies `avatars`/`documents`: propriétaire écrit, lecture propriétaire/admin ([051_storage_policies.sql:L24-L48](../../supabase/migrations/051_storage_policies.sql#L24)); bucket `pro-documents`: policies dédiées d'upload/lecture/édition/suppression ([20261108000005_pro_documents_socle.sql:L253-L278](../../supabase/migrations/20261108000005_pro_documents_socle.sql#L253)). |
| Référentiels SOS (`sos_niveaux_securite`, `sos_vehicules`, `sos_habilitations`, `sos_competences`, `sos_services`, `sos_pannes`, relations panne) | Policies de lecture déclarées; `sos_interventions` a insertion/lecture propriétaire, lecture prestataire et ajout lecture admin; `provider_skill_codes` propriétaire/admin, plus lecture publique des codes validés ([20260415000001_sos_panne_module.sql:L663-L727](../../supabase/migrations/20260415000001_sos_panne_module.sql#L663), [20261203000002_admin_sos_config_sondages.sql:L33-L36](../../supabase/migrations/20261203000002_admin_sos_config_sondages.sql#L33)). |
| `outil_type` / `pro_lieu` / `pro_outillage` | Lecture authentifiée du référentiel outils; lieu/outillage du propriétaire ou admin ([20261108000009_lieux_outillage.sql:L139-L169](../../supabase/migrations/20261108000009_lieux_outillage.sql#L139)). |
| `pro_stock_piece` / `pro_stock_mouvement` / `pro_facture_piece_ligne` | Lecture propriétaire ou admin ([20261108000014_r6_stock_pieces.sql:L80-L97](../../supabase/migrations/20261108000014_r6_stock_pieces.sql#L80), [20261108000015_r6_rpc_stock_facture.sql:L68-L77](../../supabase/migrations/20261108000015_r6_rpc_stock_facture.sql#L68)). |
| `fun_sondage` / `fun_sondage_option` / `fun_sondage_vote` | Lecture sondage actif ou admin; option admin selon policy d'administration; RLS activée sur vote sans accès table direct, vote par RPC ([20261203000002_admin_sos_config_sondages.sql:L48-L58](../../supabase/migrations/20261203000002_admin_sos_config_sondages.sql#L48), [20261203000003_fun_sondage_socle.sql:L60-L74](../../supabase/migrations/20261203000003_fun_sondage_socle.sql#L60)). |
| `sos_reviews` / `ride_otp` | Policies spécialisées de lecture SOS; RLS/permissions et contraintes OTP durcies ([20260416000001_sos_cycle_complet.sql:L174-L180](../../supabase/migrations/20260416000001_sos_cycle_complet.sql#L174), [20261208000002_ride_otp_hardening.sql:L7-L29](../../supabase/migrations/20261208000002_ride_otp_hardening.sql#L7)). |

### RPC et droits d'exécution déclarés

Les droits ci-après sont ceux exprimés par les migrations, pas un relevé des
ACL live. `GRANT EXECUTE TO authenticated` donne le droit d'appeler une fonction
à une session authentifiée; la vérification d'identité/role métier doit aussi
être lue dans son corps.

| Appelant / rôle | RPC / portée constatée |
|---|---|
| `anon` et `authenticated` | Certaines fonctions de lecture carte/SOS ont initialement des grants publics ([045_fn_sos_nearest.sql:L58-L60, L100-L118](../../supabase/migrations/045_fn_sos_nearest.sql#L58)); fermeture dynamique `PUBLIC, anon` et allowlist dans `20261109000003_f31_fermeture_anon.sql:L22-L55`, suivie du durcissement carte/prestataire dans `20261209000001_providers_map_public.sql:L7-L40` et `20261209000004_public_provider_data_hardening.sql:L28-L250`. |
| Utilisateurs authentifiés | RPC de missions/courses/paiements sont révoquées de `PUBLIC, anon` et accordées à `authenticated` dans les migrations de fonctions ([034_fn_missions.sql:L196-L199, L346-L347, L370-L371, L391-L392, L419-L421, L461-L462](../../supabase/migrations/034_fn_missions.sql#L196), [035_fn_mission_payments.sql:L81-L149](../../supabase/migrations/035_fn_mission_payments.sql#L81), [037_fn_rides.sql:L174-L176, L288-L289, L309-L310, L333-L334](../../supabase/migrations/037_fn_rides.sql#L174)). |
| Admin quelconque (`is_admin`) | `admin_dashboard_stats`, `admin_finance_summary`, `admin_resolve_report` sont exécutables par `authenticated`; leurs corps vérifient `is_admin()` ([20261204000001_admin_postes_tour_controle.sql:L308-L337, L339-L429](../../supabase/migrations/20261204000001_admin_postes_tour_controle.sql#L308)). RPC commission et configuration admin accordées à `authenticated`, avec garde `is_admin()` ([043_fn_admin_commission.sql:L12-L17, L29-L96, L98-L137](../../supabase/migrations/043_fn_admin_commission.sql#L12), [063_app_config_rls_admin_rpc.sql:L71-L100](../../supabase/migrations/063_app_config_rls_admin_rpc.sql#L71)). `admin_review_wallet_topup` a le même garde et son exécution est accordée à `authenticated` ([20261108000026_wallet_topups.sql:L139-L155, L201-L215](../../supabase/migrations/20261108000026_wallet_topups.sql#L139)). |
| `super_admin` renforcé | Les RPC d'attribution/modification/retrait de poste sont accordées à `authenticated`, mais le corps exige super-admin; la dernière migration ajoute AAL2 et une ré-authentification TOTP récente ([20261204000001_admin_postes_tour_controle.sql:L67-L84, L206-L215](../../supabase/migrations/20261204000001_admin_postes_tour_controle.sql#L67), [20261209000003_admin_roles_mfa_hardening.sql:L10-L55, L560-L593](../../supabase/migrations/20261209000003_admin_roles_mfa_hardening.sql#L10)). |
| Admin authentifié / dossiers partenaires | RPC de documents et file accordées à `authenticated`, gardées par `admin_peut_partenaires()`; son corps teste `is_admin()` et le kill switch MFA/AAL2, sans prédicat `staff_role`/`admin_roles.level` dans ce helper. L'ouverture de document exige en plus une ré-auth récente; validations sensibles suivent les contrôles de double validation ([20261108000023_r7_admin_mfa.sql:L142-L159, L165-L198, L200-L311, L724-L798](../../supabase/migrations/20261108000023_r7_admin_mfa.sql#L142)). La policy finale de `admin_roles` ne donne la liste globale qu'au helper de super-admin renforcé ([20261209000003_admin_roles_mfa_hardening.sql:L584-L596](../../supabase/migrations/20261209000003_admin_roles_mfa_hardening.sql#L584)). |
| `service_role` | RPC de confirmation/échec Moneroo ([20260416000002_recharges_moneroo.sql:L201-L245](../../supabase/migrations/20260416000002_recharges_moneroo.sql#L201)) et pré-contrôle documents ([20261108000020_r7_precontroles.sql:L175-L177](../../supabase/migrations/20261108000020_r7_precontroles.sql#L175)). |

### MFA serveur admin

La migration R7 introduit le kill switch `admin.mfa.exige` avec un état initial
désactivé; `admin_peut_partenaires()` vérifie `is_admin()` et n'exige AAL2 que
si ce réglage est activé ([20261108000023_r7_admin_mfa.sql:L58-L64,
L142-L159](../../supabase/migrations/20261108000023_r7_admin_mfa.sql#L58)).
La configuration live n'est pas consultée. En revanche, la gestion des postes
dans la migration finale exige super-admin, AAL2 et ré-authentification récente
indépendamment du kill switch global ([20261209000003_admin_roles_mfa_hardening.sql:L10-L55,
L560-L582](../../supabase/migrations/20261209000003_admin_roles_mfa_hardening.sql#L10));
l'ouverture d'un justificatif exige une ré-authentification récente
([20261108000023_r7_admin_mfa.sql:L165-L198](../../supabase/migrations/20261108000023_r7_admin_mfa.sql#L165)).

**Séparation des postes admin :** `admin_roles.level` nomme les postes de
l'interface, mais les RPC finance, recharges, commissions, rapports et le helper
des RPC partenaires cités ci-dessus contrôlent `is_admin()` (avec les autres
contrôles indiqués) et non un niveau `finance`, `validator`, `supervisor` ou
`support`. La fonction locale `is_admin()` accepte un profil
`role='admin'` ou une ligne `admin_roles`; l'ajout d'un poste positionne aussi
le profil en admin ([20261204000001_admin_postes_tour_controle.sql:L44-L58,
L114-L121](../../supabase/migrations/20261204000001_admin_postes_tour_controle.sql#L44)).
Ainsi, la restriction de ces écrans par poste dans l'application est une
restriction d'interface, pas une autorisation RPC par niveau dans ces corps
SQL ([admin_dashboard_screen.dart:L129-L157](../../lib/features/admin/presentation/admin_dashboard_screen.dart#L129),
[20261204000001_admin_postes_tour_controle.sql:L308-L315,
L339-L350](../../supabase/migrations/20261204000001_admin_postes_tour_controle.sql#L308)).
Les rôles `staff_role` (p. ex. vérificateur/responsable partenaires) sont un
autre modèle que `admin_roles.level` ([20261108000023_r7_admin_mfa.sql:L456-L464](../../supabase/migrations/20261108000023_r7_admin_mfa.sql#L456)).

## Triggers, tâches planifiées et Realtime

- **Triggers** : profils/prestataires/missions/courses `updated_at`, création et
  blocage de wallet ([010_profiles_admin.sql:L60](../../supabase/migrations/010_profiles_admin.sql#L60),
  [013_providers.sql:L117-L159](../../supabase/migrations/013_providers.sql#L117),
  [015_wallets_topups.sql:L56-L87](../../supabase/migrations/015_wallets_topups.sql#L56),
  [016_missions.sql:L51](../../supabase/migrations/016_missions.sql#L51),
  [017_rides.sql:L55](../../supabase/migrations/017_rides.sql#L55));
  commissions et miroir ledger ([039_fn_commissions.sql:L52](../../supabase/migrations/039_fn_commissions.sql#L52),
  [054_double_ledger.sql:L79-L88, L217-L219](../../supabase/migrations/054_double_ledger.sql#L79),
  [055_commission_devise.sql:L387](../../supabase/migrations/055_commission_devise.sql#L387));
  dispatch push et notification de paiement mission ([046_fn_push_dispatch.sql:L47](../../supabase/migrations/046_fn_push_dispatch.sql#L47),
  [14_catalog_priced_missions.sql:L535](../../supabase/migrations/14_catalog_priced_missions.sql#L535));
  multi-pays, audit et détection d'anomalies ([20261107000005_f26f27f30_socle_multi_pays.sql:L429-L444](../../supabase/migrations/20261107000005_f26f27f30_socle_multi_pays.sql#L429),
  [20261107000003_f24_journal_audit_admin.sql:L122-L186](../../supabase/migrations/20261107000003_f24_journal_audit_admin.sql#L122),
  [20261108000024_r7_audit_append_only.sql:L40-L54, L169-L172](../../supabase/migrations/20261108000024_r7_audit_append_only.sql#L40));
  garde course active/OTP ([20261123000001_script16_course_otp.sql:L428](../../supabase/migrations/20261123000001_script16_course_otp.sql#L428),
  [20261124000001_f32_sondages_verification.sql:L230](../../supabase/migrations/20261124000001_f32_sondages_verification.sql#L230),
  [20261205000001_ride_payment_lifecycle.sql:L551](../../supabase/migrations/20261205000001_ride_payment_lifecycle.sql#L551)).
- **Cron déclaré** : `montotem_expire_missions` toutes les deux minutes et
  `montotem_purge_notifications` chaque jour ([060_cron_jobs.sql:L54-L56](../../supabase/migrations/060_cron_jobs.sql#L54),
  reprise [20261108000028_cron_jobs.sql:L12-L25](../../supabase/migrations/20261108000028_cron_jobs.sql#L12));
  `montotem_purge_identite` ([20261108000025_r7_purge_identite.sql:L145-L147](../../supabase/migrations/20261108000025_r7_purge_identite.sql#L145));
  `montotem_ride_paiement_cloture` et `montotem_ride_paiement_purge` toutes
  les deux minutes ([20261205000002_ride_payment_hotfix_cron.sql:L605-L610](../../supabase/migrations/20261205000002_ride_payment_hotfix_cron.sql#L605)).
  Ce sont des instructions `pg_cron`, pas une preuve que les jobs sont installés.
- **Realtime** : publication initiale pour notifications, missions/messages,
  paiements/avis, rides, wallets/top-ups, providers, rapports et étoiles
  ([052_realtime_publication.sql:L10-L20](../../supabase/migrations/052_realtime_publication.sql#L10));
  SOS interventions ([20260416000000_realtime_sos_publication.sql:L24](../../supabase/migrations/20260416000000_realtime_sos_publication.sql#L24))
  et demandes de recharge ([20261108000026_wallet_topups.sql:L217-L223](../../supabase/migrations/20261108000026_wallet_topups.sql#L217)).

## Stockage et buckets

Les policies historiques font référence aux buckets `avatars` et `documents`
mais ces migrations ne les créent pas ([051_storage_policies.sql:L24-L48](../../supabase/migrations/051_storage_policies.sql#L24),
[12_storage_push_realtime.sql:L41-L76](../../supabase/migrations/12_storage_push_realtime.sql#L41)).
La migration dossiers pro crée/configure `pro-documents` et ses quatre policies
sur `storage.objects` ([20261108000005_pro_documents_socle.sql:L230-L278](../../supabase/migrations/20261108000005_pro_documents_socle.sql#L230)).
La présence des buckets dans le projet live est **NON VÉRIFIÉE**.

## Fonctions Edge et webhooks

Les points d'entrée Edge trouvés dans les fonctions listées sont :

| Fonction | Flux constaté |
|---|---|
| `moneroo-initiate-recharge` | POST utilisateur authentifié, montant/idempotency validés puis RPC `initier_recharge_moneroo`; initialise ensuite le checkout Moneroo et rattache l'identifiant au paiement ([index.ts:L9-L59](../../supabase/functions/moneroo-initiate-recharge/index.ts#L9), [index.ts:L128-L170](../../supabase/functions/moneroo-initiate-recharge/index.ts#L128)). L'API externe et la clé sont lues par le code partagé; les valeurs ne sont pas incluses ([moneroo.ts:L1-L2, L52-L56, L156-L180](../../supabase/functions/_shared/moneroo.ts#L1)). |
| `moneroo-webhook` | Valide HMAC du corps avec l'en-tête de signature, re-vérifie le paiement auprès de l'API Moneroo, compare référence/devise et appelle les RPC de confirmation/échec; un webhook ne crédite donc pas directement le wallet ([index.ts:L16-L29, L50-L57](../../supabase/functions/moneroo-webhook/index.ts#L16), [index.ts:L62-L145](../../supabase/functions/moneroo-webhook/index.ts#L62), [moneroo.ts:L93-L106, L136-L153](../../supabase/functions/_shared/moneroo.ts#L93)). |
| `pro-document-precheck` | JWT utilisateur, vérifie que le document appartient à l'appelant, télécharge `pro-documents`, vérifie taille/signature fichier, calcule empreinte et appelle `pro_precontrole_document` ([index.ts:L83-L105, L121-L166](../../supabase/functions/pro-document-precheck/index.ts#L83)). Aucun moteur antivirus n'est appelé; `scan_en_attente` est posé ([index.ts:L14-L16, L142-L159](../../supabase/functions/pro-document-precheck/index.ts#L14)). |
| `push-notify` | Déclenchement documenté sur insertion `public.notifications`; vérifie l'en-tête secret de webhook, choisit destinataire(s), lit les jetons et envoie à FCM ([index.ts:L1-L2, L137-L165](../../supabase/functions/push-notify/index.ts#L1), [index.ts:L97-L115](../../supabase/functions/push-notify/index.ts#L97)). |
| `send-push` | Endpoint POST interne, secret lu dans `internal_settings`, lit la notification et les jetons appareils, envoie à FCM et retire les jetons invalides ([index.ts:L54-L68, L229-L270](../../supabase/functions/send-push/index.ts#L54), [index.ts:L287-L312](../../supabase/functions/send-push/index.ts#L287)). |

Les fonctions push utilisent une identité de service FCM; les variables
d'environnement et secrets sont cités uniquement par leur nom dans le code,
leurs valeurs ne sont pas affichées ([push-notify/index.ts:L20-L24](../../supabase/functions/push-notify/index.ts#L20),
[send-push/index.ts:L21-L24](../../supabase/functions/send-push/index.ts#L21)).
Les valeurs/configurations réellement déployées, la configuration globale
`verify_jwt` des fonctions, ainsi que l'état des hooks externes sont
**NON VÉRIFIÉS**.

## Flux d'argent : wallets, ledger, commissions et recharges

1. **Double solde / grand livre** — `wallets` conserve notamment le solde
   historique et les colonnes `payable_balance`, `cash_commission_debt`,
   `credit_limit`; `ledger_entries` enregistre devise, type, mouvement signé
   et soldes après mouvement. Un trigger miroir alimente le ledger à partir
   de `wallet_transactions`; triggers bloquent UPDATE/DELETE du ledger
   ([054_double_ledger.sql:L30-L35, L46-L88, L145-L224](../../supabase/migrations/054_double_ledger.sql#L30)).
   L'écriture client sur le ledger est ensuite révoquée ([062_grants_moindre_privilege.sql:L33-L40](../../supabase/migrations/062_grants_moindre_privilege.sql#L33)).
2. **Commissions** — l'ancien flux applique des commissions aux courses et
   frais de déplacement via fonctions/triggers ([039_fn_commissions.sql:L11-L59](../../supabase/migrations/039_fn_commissions.sql#L11)).
   Le modèle devises ajoute limites, commission cash/MoMo/trajet et le RPC
   `payer_commission_cash`, avec idempotence et grand livre
   ([055_commission_devise.sql:L65-L100, L238-L319](../../supabase/migrations/055_commission_devise.sql#L65)).
   La confirmation de paiement de mission invoque la commission de trajet
   ([20261106_apply_travel_commission.sql:L10-L75](../../supabase/migrations/20261106_apply_travel_commission.sql#L10)).
3. **Recharge déclarée (Mobile Money manuel)** — la déclaration passe par
   `submit_wallet_topup`; `wallet_topup_requests` porte la demande et
   `admin_review_wallet_topup` la valide/refuse avec contrôle `is_admin`, puis
   crédite par fonction dédiée ([20261108000026_wallet_topups.sql:L13-L26,
   L58-L134, L139-L215](../../supabase/migrations/20261108000026_wallet_topups.sql#L13)).
   Une migration ultérieure fait varier l'approbation automatique par seuil
   `recharge_auto_min_<DEVISE>` ([20261204000003_recharge_automatique.sql:L8-L11,
   L37-L53, L120-L139](../../supabase/migrations/20261204000003_recharge_automatique.sql#L8)).
4. **Recharge Moneroo** — `initier_recharge_moneroo` crée l'intention et
   applique l'idempotence côté SQL; la fonction Edge ouvre le checkout. Le
   webhook HMAC re-vérifie la transaction auprès de Moneroo, compare les
   références/montants/devise et utilise les RPC de confirmation ou d'échec;
   le crédit final se fait dans le chemin SQL de confirmation
   ([20260416000002_recharges_moneroo.sql:L44-L59, L84-L245](../../supabase/migrations/20260416000002_recharges_moneroo.sql#L44),
   [moneroo-initiate-recharge/index.ts:L29-L59](../../supabase/functions/moneroo-initiate-recharge/index.ts#L29),
   [moneroo-webhook/index.ts:L50-L145](../../supabase/functions/moneroo-webhook/index.ts#L50)).
5. **Écarts de contrat admin** — le client appelle `admin_ajuster_ledger` et
   `admin_financial_reconciliation` ([admin_finance_service.dart:L105-L117,
   L291-L329](../../lib/features/admin/data/admin_finance_service.dart#L105)).
   Aucune définition de ces deux noms n'a été retrouvée dans les migrations
   locales inventoriées ci-dessus; leur disponibilité ailleurs ou en production est
   **NON VÉRIFIÉE**. La définition documentée `admin_finance_summary` n'est pas
   le même nom que `admin_financial_reconciliation` ([20261204000001_admin_postes_tour_controle.sql:L339-L398](../../supabase/migrations/20261204000001_admin_postes_tour_controle.sql#L339)).

## À analyser / NON VÉRIFIÉ

- Inventaire live absent : migrations appliquées, ordre d'application,
  schéma/données, privilèges/policies effectifs, jobs cron actifs et
  publications présentes.
- Configuration externe réellement déployée (Moneroo, FCM, variables Edge,
  hook URL/signature); aucune valeur de clé ou secret n'est reproduite.
- Le comportement réel des webhooks et notifications, l'exécution des
  migrations et des tâches planifiées, et le rapprochement des montants en
  production.
- La présence des fonctions admin signalées comme références côté client mais
  absentes des définitions locales, hors des migrations inspectées.
