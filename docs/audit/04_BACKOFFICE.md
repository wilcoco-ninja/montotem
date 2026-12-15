# Back-office — audit statique

## Périmètre

Ce relevé décrit les routes, les contrôles d'interface et les services admin
présents dans le dépôt. Les postes visibles dans l'interface ne constituent
pas, à eux seuls, une preuve de l'autorisation effective côté serveur; celle-ci
est décrite à partir des migrations locales dans
[`03_BACKEND.md`](./03_BACKEND.md). Aucun accès à une base ou test d'un compte
admin n'a été effectué.

## Écrans admin

Les routes admin explicites sont définies dans `admin_routes.dart`
([lignes 28–136](../../lib/core/router/routes/admin_routes.dart#L28-L136)).
Elles couvrent :

| Écran / domaine | Fonctions visibles dans le code |
|---|---|
| Connexion et MFA | `/admin/login`, `/admin/mfa`; connexion par compte et étape MFA avant la console ([admin_routes.dart:29–36](../../lib/core/router/routes/admin_routes.dart#L29-L36), [admin_login_screen.dart:119–181](../../lib/features/admin/presentation/admin_login_screen.dart#L119-L181)). |
| Dashboard | KPIs, notifications, accès aux modules et activité récente; le service de contrôle écoute notamment les missions ([admin_dashboard_screen.dart:160–188, 369–443](../../lib/features/admin/presentation/admin_dashboard_screen.dart#L160-L188)). |
| Tour de Contrôle | Onglets Opérations, Carte, Finances et Signalements; missions live, carte et vues finance/signalements ([admin_control_tower_screen.dart:147–167, 209–219, 323–328](../../lib/features/admin/presentation/admin_control_tower_screen.dart#L147-L167)). |
| Prestataires et partenaires | Liste/état des prestataires, file de pièces et lieux, compétences/métiers, propositions et stock ([admin_routes.dart:54–79](../../lib/core/router/routes/admin_routes.dart#L54-L79), [admin_partenaires_service.dart:379–500](../../lib/features/admin/data/admin_partenaires_service.dart#L379-L500)). |
| Opérations et notifications | Utilisateurs, courses, tracking, SOS, signalements, classement et écran de notifications admin ([admin_routes.dart:50–97, 103–123](../../lib/core/router/routes/admin_routes.dart#L50-L97)). |
| Finance | Revenus, demandes de recharge, réglages financiers et grand livre ([admin_routes.dart:81–83, 128–135](../../lib/core/router/routes/admin_routes.dart#L81-L83)). |
| Référentiels et paramètres | Tarifs, paramètres système/opérationnels, rôles et postes ([admin_routes.dart:99–118, 124–135](../../lib/core/router/routes/admin_routes.dart#L99-L118)). |

Les routes métier sont enveloppées dans `AdminSessionGarde`; le routeur commun
réserve `/admin/*` au flavor admin et vérifie rôle, état d'inscription et
`is_admin` ([admin_routes.dart:37–57](../../lib/core/router/routes/admin_routes.dart#L37-L57),
[route_guard.dart:241–248](../../lib/core/router/route_guard.dart#L241-L248)).
La garde de session admin prévoit une déconnexion après inactivité, avec une
durée configurable et un défaut déclaré de 15 minutes
([admin_session_garde.dart:1–9](../../lib/features/admin/presentation/admin_session_garde.dart#L1-L9)).

## Postes et capacités affichées

La page « Équipe Administrative & Postes » reconnaît `super_admin`, `finance`,
`validator`, `supervisor` et `support`; les postes sont chargés depuis
`admin_roles` et affichés à côté des comptes admin
([admin_roles_screen.dart:14–24, 32–39, 80–113](../../lib/features/admin/presentation/admin_roles_screen.dart#L14-L24)).
La page présente ces périmètres :

| Poste | Modules que le dashboard rend visibles | Capacité décrite par l'écran de postes |
|---|---|---|
| `super_admin` | Tous les modules (`_peut` retourne vrai) ([admin_dashboard_screen.dart:129–157](../../lib/features/admin/presentation/admin_dashboard_screen.dart#L129-L157)). | Accès total, paramètres, gestion des postes, révocation et audit ([admin_roles_screen.dart:275–288, 836–868](../../lib/features/admin/presentation/admin_roles_screen.dart#L275-L288)). |
| `finance` | Revenus, recharges, finance, classement, utilisateurs et signalements ([admin_dashboard_screen.dart:132–140](../../lib/features/admin/presentation/admin_dashboard_screen.dart#L132-L140)). | Valider les recharges Mobile Money, ajuster le grand livre et piloter les commissions ([admin_roles_screen.dart:275–285, 846–850](../../lib/features/admin/presentation/admin_roles_screen.dart#L275-L285)). |
| `validator` | Prestataires, utilisateurs et signalements ([admin_dashboard_screen.dart:141–145](../../lib/features/admin/presentation/admin_dashboard_screen.dart#L141-L145)). | Approuver ou rejeter les dossiers d'identité prestataires (KYC) ([admin_roles_screen.dart:280–281, 852–855](../../lib/features/admin/presentation/admin_roles_screen.dart#L280-L281)). |
| `supervisor` | Tour de contrôle, tracking, signalements, courses, SOS, classement et utilisateurs ([admin_dashboard_screen.dart:146–154](../../lib/features/admin/presentation/admin_dashboard_screen.dart#L146-L154)). | Superviser missions live, carte, SOS et capacité ([admin_roles_screen.dart:282–283, 858–861](../../lib/features/admin/presentation/admin_roles_screen.dart#L282-L283)). |
| `support` | Signalements et utilisateurs ([admin_dashboard_screen.dart:155](../../lib/features/admin/presentation/admin_dashboard_screen.dart#L155)). | Traiter les litiges et signalements client/prestataire ([admin_roles_screen.dart:284–285, 864–868](../../lib/features/admin/presentation/admin_roles_screen.dart#L284-L285)). |
| Admin sans poste formel | L'écran le traite comme bootstrap/super admin si `profiles.role` vaut `admin`; sans niveau reconnu, le filtre d'interface retourne aussi `true` ([admin_dashboard_screen.dart:105–127, 129–157](../../lib/features/admin/presentation/admin_dashboard_screen.dart#L105-L127)). | Le libellé de la page rôles décrit « accès console minimal »; l'écart de libellé avec le fallback du dashboard est une question à vérifier côté serveur ([admin_roles_screen.dart:266–288](../../lib/features/admin/presentation/admin_roles_screen.dart#L266-L288)). |

**Limite importante :** `_peut` filtre surtout les tuiles/actions du dashboard.
En cas d'erreur de chargement du poste, le code conserve l'écran sans
filtrage; un niveau inconnu tombe également sur `true`
([admin_dashboard_screen.dart:77–80, 124–157](../../lib/features/admin/presentation/admin_dashboard_screen.dart#L77-L80)).
Les routes individuelles sont, elles, enveloppées par `AdminSessionGarde`,
tandis que la garde commune valide le flavor et le statut `is_admin`, sans
contrôle de poste visible à cet endroit
([admin_routes.dart:37–57](../../lib/core/router/routes/admin_routes.dart#L37-L57),
[route_guard.dart:241–248](../../lib/core/router/route_guard.dart#L241-L248)).
Une navigation directe vers une route enregistrée ne passe donc, dans ces
gardes, que les contrôles d'espace admin/session; l'autorisation propre au
poste pour cette route ou ses données n'y est pas démontrée.
Son application par RPC/RLS est **NON VÉRIFIÉE** ici.
Ce comportement d'interface ne démontre pas qu'un utilisateur puisse appeler
les RPC correspondantes : leurs gardes et grants SQL sont les références
d'autorisation effectives, détaillées dans le rapport backend
([admin_roles_screen.dart:21–24](../../lib/features/admin/presentation/admin_roles_screen.dart#L21-L24)).
Le résultat réel des tentatives par poste est **NON VÉRIFIÉ**.

## MFA et gestion des comptes admin

La connexion vérifie que le profil a le rôle `admin` et l'inscription complète,
puis dirige vers l'enrôlement MFA ou le dashboard selon la présence d'un facteur
TOTP vérifié et l'état AAL2
([admin_login_screen.dart:72–95, 155–181](../../lib/features/admin/presentation/admin_login_screen.dart#L72-L95)).
Le service admin utilise l'API MFA Supabase pour l'enrôlement, le premier code
et la re-vérification TOTP ([admin_mfa_service.dart:51–75,
91–137, 188–204](../../lib/features/admin/data/admin_mfa_service.dart#L51-L75)).
L'écran guide l'enrôlement par QR/URI et la ré-vérification
([admin_mfa_enrolement_screen.dart:1–12](../../lib/features/admin/presentation/admin_mfa_enrolement_screen.dart#L1-L12)).
Le code précise que les codes de secours ne font pas partie de cette
implémentation et que la procédure de réinitialisation relève d'un
`super_admin` ([admin_mfa_service.dart:1–11](../../lib/features/admin/data/admin_mfa_service.dart#L1-L11)).
La migration locale R7 prévoit toutefois un kill switch serveur MFA initialement
désactivé pour les RPC partenaires, tandis que la gestion des postes exige
toujours AAL2 et une ré-authentification récente; son état live est
**NON VÉRIFIÉ** ([20261108000023_r7_admin_mfa.sql:58–64,
142–159](../../supabase/migrations/20261108000023_r7_admin_mfa.sql#L58),
[20261209000003_admin_roles_mfa_hardening.sql:10–55,
560–582](../../supabase/migrations/20261209000003_admin_roles_mfa_hardening.sql#L10)).

La page Rôles permet d'attribuer, modifier ou retirer un poste via les RPC
`admin_attribuer_poste`, `admin_modifier_poste` et `admin_retirer_poste`;
les opérations passent par un contrôle step-up destiné au super admin
([admin_roles_screen.dart:21–24, 213–223, 327–448, 450–658](../../lib/features/admin/presentation/admin_roles_screen.dart#L21-L24)).
L'interface empêche l'auto-révocation et le retrait du dernier
`super_admin` ([admin_roles_screen.dart:598–618, 1100–1104](../../lib/features/admin/presentation/admin_roles_screen.dart#L598-L618)).
La protection côté base doit être lue dans les migrations locales; ces
contrôles UI ne la remplacent pas ([admin_roles_screen.dart:21–24](../../lib/features/admin/presentation/admin_roles_screen.dart#L21-L24)).

## Journal d'audit

La page des postes lit `admin_audit_log` et affiche les changements de rôles
les plus récents ([admin_roles_screen.dart:130–163](../../lib/features/admin/presentation/admin_roles_screen.dart#L130-L163)).
Le commentaire de la page associe les attributions/modifications/retraits
aux événements `ROLE_ADMIN_*` ([admin_roles_screen.dart:21–24](../../lib/features/admin/presentation/admin_roles_screen.dart#L21-L24)).
Le service partenaires annonce l'audit serveur des RPC et de chaque ouverture
de justificatif; le lien signé du document est de durée courte
([admin_partenaires_service.dart:6–13, 470–485](../../lib/features/admin/data/admin_partenaires_service.dart#L6-L13)).
Les ajustements du grand livre et les décisions de recharge déclenchent
`journaliser_action_admin` côté client après l'appel métier
([admin_finance_service.dart:291–322, 334–349](../../lib/features/admin/data/admin_finance_service.dart#L291-L322),
[admin_topup_service.dart:38–61](../../lib/features/admin/data/admin_topup_service.dart#L38-L61)).
La sémantique d'append-only, les déclencheurs et les garanties réelles sont
à confirmer dans les migrations locales du rapport backend; aucune ligne
d'audit en production n'a été consultée.

## Vérification des prestataires

L'écran prestataires donne accès aux dossiers en attente et aux commandes
approuver/rejeter; son service utilise `admin_set_provider_status`
([admin_providers_screen.dart:201–239, 695–729](../../lib/features/admin/presentation/admin_providers_screen.dart#L201-L239),
[admin_service.dart:185–200](../../lib/features/admin/data/admin_service.dart#L185-L200)).
Le service partenaires couvre la file de documents, prise/prolongation/libération
de vérification, validation/refus de documents, compétences/métiers, tests
pratiques et lieux ([admin_partenaires_service.dart:379–433,
473–520, 554–577, 739–770](../../lib/features/admin/data/admin_partenaires_service.dart#L379-L433)).
L'ouverture d'un justificatif est demandée via une RPC d'audit, puis l'URL
signée du bucket privé est créée côté client
([admin_partenaires_service.dart:470–485](../../lib/features/admin/data/admin_partenaires_service.dart#L470-L485)).
Le pré-contrôle Edge vérifie la propriété du document, télécharge depuis le
bucket `pro-documents`, contrôle le fichier et appelle la RPC de pré-contrôle
([pro-document-precheck/index.ts:83–104, 121–156](../../supabase/functions/pro-document-precheck/index.ts#L83-L104)).
Le branchement à un antivirus externe n'est pas attesté par les sources lues;
le code documente un état `scan_en_attente` dans l'attente de cette intégration
([pro-document-precheck/index.ts:142–153](../../supabase/functions/pro-document-precheck/index.ts#L142-L153)).

## Opérations financières dans le back-office

- **Recharges wallet** — écran de demandes, détail et actions valider/refuser;
  le service appelle `admin_review_wallet_topup`, puis journalise la décision
  ([admin_topups_screen.dart:232–246, 401–415](../../lib/features/admin/presentation/admin_topups_screen.dart#L232-L246),
  [admin_topup_service.dart:10–26, 33–61](../../lib/features/admin/data/admin_topup_service.dart#L10-L26)).
- **Grand livre** — consultation des dernières écritures et ajustement
  crédit/débit (types `ajustement` ou `remboursement`) via
  `admin_ajuster_ledger`, avec `client_request_id` et journal d'action
  ([admin_finance_service.dart:248–272, 291–329](../../lib/features/admin/data/admin_finance_service.dart#L248)).
  Aucune définition de cette RPC n'a été retrouvée dans les migrations
  locales; sa disponibilité côté serveur est **NON VÉRIFIÉE**
  ([03_BACKEND.md](./03_BACKEND.md#flux-dargent-wallets-ledger-commissions-et-recharges)).
- **Commissions** — consultation/synthèse et ajout, modification ou suppression
  de règles par les RPC `admin_*_commission_rule`
  ([admin_finance_service.dart:47–73, 93–103, 120–166](../../lib/features/admin/data/admin_finance_service.dart#L47-L73)).
- **Configuration finance** — lecture des paramètres et écriture privilégiée
  via `admin_set_config`; le code contient aussi un repli vers un `upsert`
  direct si cette RPC est absente. Le commentaire client dit que `app_config`
  n'a pas de RLS, mais les migrations locales déclarent des policies de lecture
  authentifiée et d'écriture `is_admin`; l'état effectif reste
  **NON VÉRIFIÉ** ([admin_finance_service.dart:197–225](../../lib/features/admin/data/admin_finance_service.dart#L197),
  [063_app_config_rls_admin_rpc.sql:46–62](../../supabase/migrations/063_app_config_rls_admin_rpc.sql#L46),
  [20261204000002_app_config_socle.sql:42–56](../../supabase/migrations/20261204000002_app_config_socle.sql#L42)).
- **Réconciliation et revenus** — le service appelle
  `admin_financial_reconciliation` et `admin_revenue_summary`; seule la seconde
  a une définition dans les migrations locales, la première est **NON VÉRIFIÉE**
  ([admin_finance_service.dart:105–117](../../lib/features/admin/data/admin_finance_service.dart#L105-L117),
  [admin_revenue_service.dart:82–96](../../lib/features/admin/data/admin_revenue_service.dart#L82-L96)).

## À ne pas confondre avec l'autorité serveur

Les actions admin s'appuient sur les RPC métier dans les services et routes
ci-dessus; la garde d'écran et les modules visibles ne prouvent pas à eux seuls
les limites SQL réellement appliquées
([route_guard.dart:241–248](../../lib/core/router/route_guard.dart#L241-L248),
[admin_topup_service.dart:38–61](../../lib/features/admin/data/admin_topup_service.dart#L38-L61)).
Les permissions de chaque poste seront donc décrites comme « périmètre UI
constaté » tant que les fonctions/grants correspondants ou un inventaire de
production ne les confirment pas.

**Constat SQL local pour plusieurs opérations sensibles :** les RPC admin
`admin_review_wallet_topup`, les RPC de règles de commission,
`admin_finance_summary` et `admin_resolve_report` accordent l'exécution à
`authenticated` et vérifient `is_admin()`, sans vérifier un `admin_roles.level`
dans les fonctions citées ([20261108000026_wallet_topups.sql:139–155,
201–215](../../supabase/migrations/20261108000026_wallet_topups.sql#L139),
[043_fn_admin_commission.sql:12–17, 29–96](../../supabase/migrations/043_fn_admin_commission.sql#L12),
[20261204000001_admin_postes_tour_controle.sql:308–315,
337–350, 398–429](../../supabase/migrations/20261204000001_admin_postes_tour_controle.sql#L308)).
La même migration définit `is_admin()` à partir d'un profil admin ou d'une
ligne de rôle admin ([20261204000001_admin_postes_tour_controle.sql:44–58,
114–121](../../supabase/migrations/20261204000001_admin_postes_tour_controle.sql#L44)).
Pour ces RPC précises, le SQL local n'établit donc pas la séparation de tâches
affichée par le dashboard. Le statut réel en production reste **NON VÉRIFIÉ**.

## NON VÉRIFIÉ

- Les autorisations effectives de chaque poste contre une base déployée et
  l'état actuel des comptes/affectations.
- L'exécution du MFA, les expirations de session, les étapes de réauthentification
  et les règles de reset dans un environnement réel.
- L'exhaustivité, l'immutabilité effective et la rétention des journaux d'audit
  en production.
- La disponibilité de l'antivirus, du contrôle manuel des dossiers et des
  fournisseurs de paiement; aucune valeur secrète ou configuration privée n'a
  été examinée.
