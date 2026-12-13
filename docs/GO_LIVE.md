# Checklist de mise en production MonTotem

Cette checklist doit être complétée et jointe au ticket de release. Une case
ne se coche qu'avec une preuve (lien CI, capture expurgée, journal ou approbation).
Les valeurs secrètes, données personnelles et coordonnées réelles ne doivent pas
être copiées dans ce document.

## 1. Sécurité et accès

- [ ] Revue des changements, migrations, fonctions `SECURITY DEFINER`, grants
  `PUBLIC`/`anon` et politiques Storage terminée.
- [ ] Les clés service-role, paiement et webhook sont uniquement dans les
  secrets Supabase/CI; aucune n'est dans Git, Flutter, les logs ou le bundle Web.
- [ ] Les apps clientes n'embarquent que l'URL Supabase et la clé publishable.
- [ ] URLs de redirection Auth, domaines autorisés, CORS, SMTP et limites OTP
  vérifiés pour les domaines de production.
- [ ] Buckets contenant des documents ou pièces KYC privés; URLs signées courtes
  et chemins de stockage vérifiés.
- [ ] RPC d'écriture refusent `anon`, valident `auth.uid()` et vérifient la
  propriété/participation côté serveur.
- [ ] Les RPC publiques de lecture ont une sortie minimale, sans identité,
  téléphone ni coordonnées précises injustifiées.
- [ ] Test d'absence de secrets et revue des dépendances terminés.

## 2. Paiements et rapprochement

- [ ] Fournisseurs de paiement configurés avec les clés de production dans le
  coffre de secrets; clés sandbox absentes du profil de production.
- [ ] Un paiement de bout en bout a été validé en sandbox : succès, refus,
  expiration, montant invalide, signature webhook et rejeu idempotent.
- [ ] Aucun test ne déclenche de paiement réel, recharge réelle ou remboursement
  réel.
- [ ] Kill switches paiement, seuils, devises, frais et limites validés par le
  responsable financier.
- [ ] Montants reçus, montants crédités, commissions et remboursements se
  rapprochent dans les journaux; procédure d'écart documentée.
- [ ] Alertes de webhook invalide, retardé ou rejoué testées.

## 3. RLS et données

- [ ] RLS activée et policies relues pour profils, prestataires, missions,
  courses, portefeuilles, paiements, messages, documents et tables d'audit.
- [ ] Tests d'isolation client/client, client/prestataire, pays/périmètre et
  anon exécutés avec des identités de test.
- [ ] Aucun rôle final ne peut écrire directement dans les tables financières
  ou de workflow lorsque l'écriture doit passer par une RPC.
- [ ] Résultats des RPC visiteur testés : prestataires visibles et vérifiés,
  position arrondie, liste plafonnée, aucune identité/contact non nécessaire.
- [ ] RLS des tables et objets Storage vérifiée depuis un JWT utilisateur réel,
  pas seulement depuis le SQL Editor en rôle propriétaire.
- [ ] Rétention, anonymisation/suppression et accès aux journaux contrôlés.

## 4. MFA et comptes privilégiés

- [ ] MFA TOTP/AAL2 activée pour tous les comptes administrateurs et postes
  privilégiés; enrôlement vérifié avant l'activation du contrôle obligatoire.
- [ ] Réauthentification récente exigée pour les opérations d'administration
  sensibles.
- [ ] Au moins deux comptes super-admin de secours contrôlés, nommément attribués
  et protégés; aucun compte bootstrap implicite.
- [ ] Révocation d'un poste, refus d'auto-promotion et protection du dernier
  super-admin vérifiés.
- [ ] Procédure de récupération MFA et de révocation d'un compte compromis
  testée sans contourner les contrôles d'audit.

## 5. Sauvegardes et reprise

- [ ] Rétention des sauvegardes et PITR conformes à l'objectif RPO/RTO approuvé.
- [ ] Restauration récente testée dans un environnement isolé, sans écraser
  staging ni production.
- [ ] Sauvegardes chiffrées; accès limité et journalisé; clés de récupération
  stockées séparément.
- [ ] Procédures de restauration des fichiers Storage, secrets et configuration
  documentées avec leurs responsables.

## 6. Supervision et exploitation

- [ ] Alertes disponibilité/API, erreurs 5xx, latence, échecs Auth, croissance DB,
  jobs cron, erreurs Edge Functions et retards de paiements activées.
- [ ] Logs Supabase et rapports de crash vérifiés sans tokens, secrets, téléphone
  ou coordonnées précises.
- [ ] Seuils et destinataires d'astreinte définis; une alerte de test a été reçue.
- [ ] Kill switches et procédure de désactivation d'un parcours défaillant
  accessibles aux responsables autorisés.
- [ ] Plan de rollback applicatif et de correction SQL approuvé; aucune migration
  destructive sans sauvegarde et procédure de restauration.

## 7. Légal, confidentialité et support

- [ ] Conditions d'utilisation, politique de confidentialité et consentements
  publiés et relus pour les territoires servis.
- [ ] Bases légales, finalités, durées de conservation, droits des personnes et
  procédure de suppression/export documentés.
- [ ] Contrats de traitement et responsabilités des prestataires (paiement,
  SMS, cartographie, hébergement) validés.
- [ ] Mentions relatives aux paiements, frais, remboursements et réclamations
  visibles dans les parcours concernés.
- [ ] Parcours SOS/urgence clairement présenté comme un service applicatif et
  non comme un remplacement des services publics d'urgence.
- [ ] Canal support, procédure d'incident et réponses aux demandes de
  confidentialité prêts pour le lancement.

## 8. Validation de release

- [ ] Les migrations prévues ont été appliquées et vérifiées sur staging par la
  procédure de déploiement approuvée; le script de régression ne pousse aucune
  migration.
- [ ] `flutter analyze`, `flutter test`, les builds release des flavors publiés
  et la CI sont verts.
- [ ] Parcours inscription/OTP, reprise d'action, permissions refusées et
  déconnexion ont été validés sur les plateformes ciblées.
- [ ] Signatures, versions, notes de release, variables d'environnement et
  artefacts approuvés.
- [ ] Responsable produit, sécurité, paiements et exploitation ont donné leur
  feu vert.

## Régression SQL sur staging

Le runner ne lie pas le projet, n'applique aucune migration et refuse la
référence de production `zyjivkpmgzucfiubhbsg`. Il exige que le projet lié et
`MONTOTEM_STAGING_PROJECT_REF` correspondent à la référence staging fournie.
Les suites existantes créent des fixtures dans une transaction et terminent par
`ROLLBACK`; elles doivent néanmoins être lancées uniquement sur un staging
jetable, sans intégrations configurées pour envoyer des paiements ou messages
réels.

1. Définir `MONTOTEM_STAGING_PROJECT_REF` avec la référence staging, jamais celle
   de production.
2. Lier localement la CLI à staging (cette commande ne pousse pas de migration) :
   ```powershell
   supabase link --project-ref $env:MONTOTEM_STAGING_PROJECT_REF --yes
   ```
3. Vérifier visuellement que `supabase\.temp\project-ref` contient bien cette
   référence staging.
4. Depuis la racine du dépôt, lancer explicitement :
   ```powershell
   .\supabase\scripts\run_staging_regression.ps1 `
     -StagingProjectRef $env:MONTOTEM_STAGING_PROJECT_REF `
     -ConfirmStagingWrites
   ```

Le runner exécute, une par une, les suites référencées dans
`supabase\scripts\run_staging_regression.ps1` via `supabase db query --remote`.
Il vérifie avant chaque appel que le fichier est transactionnel (`BEGIN`,
`ROLLBACK`, aucun `COMMIT`). Au premier échec, il s'arrête. Il ne cible jamais
la production et n'exécute ni `db push`, ni `migration up`, ni `db reset`.

**Interdit :** ne pas modifier la référence staging pour contourner un refus du
runner; ne pas lancer ces suites depuis une session SQL liée à la production.
