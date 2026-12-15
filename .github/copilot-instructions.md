# MonTotem : règles d'architecture

Applications Flutter : client, driver, pro, admin web. Backend : un seul projet Supabase, `montotem`, qui sert de production.

## Avant toute modification
- Lire les fichiers concernés et le schéma existant. Ne pas supposer qu'une table ou une RPC existe.
- Ne jamais lancer de stack Supabase, Docker ou PostgreSQL locale.
- Ne jamais pousser de migration ni exécuter de test SQL sur `montotem` sans mon accord explicite.
- Ne jamais écrire de secret dans le code, les exemples, les journaux ou les fichiers suivis par Git.
- Une correction par lot, avec ses tests.

## Lecture et recherche
- L'interface lit d'abord la base locale. Le réseau met à jour la base, qui met à jour l'interface.
- Aucun écran ne bloque son affichage sur un appel réseau.
- Recherche locale avec debounce de 150 à 300 ms ; index sur les clés de recherche.
- Synchronisation delta avec un curseur fondé sur `updated_at` fixé par le serveur (plus l'id en cas d'égalité), jamais sur l'horloge du téléphone.
- Les suppressions serveur sont propagées (`is_deleted`).
- Afficher la date de dernière mise à jour quand les données viennent du cache.
- Prévoir le web : `sqflite` seul ne le prend pas en charge. Passer par une interface de stockage.

## Outbox
- Chaque opération a un UUID servant de clé d'idempotence, vérifiée côté serveur par une contrainte unique.
- États : en attente, en cours, confirmée, échec définitif.
- Backoff exponentiel avec variation aléatoire ; pas de retry sur un refus métier ou de permission.
- Ne jamais vider ni réinitialiser la file en silence. En cas de corruption : la conserver, la signaler, informer l'utilisateur.
- L'interface distingue « enregistré sur le téléphone » de « confirmé par le serveur ».

## Jamais différé sans action de l'utilisateur
- Paiement, acceptation de mission, demande de course : exiger le réseau, ou demander confirmation avant renvoi.
- SOS : si l'envoi n'est pas confirmé, le dire clairement et proposer un appel téléphonique.
- Le statut d'un paiement vient uniquement du serveur (webhook vérifié).

## Performance (Android modeste)
- `const`, petits widgets, état ciblé, `ListView.builder` avec pagination.
- Images redimensionnées et en WebP, avec `memCacheWidth` / `memCacheHeight`.
- Libérer contrôleurs, timers, abonnements et canaux Realtime.
- Isolate uniquement pour un traitement dont DevTools a montré le coût.
- Mesurer en mode profile sur un vrai téléphone, avant et après.

## Sécurité
- Toute autorisation est vérifiée côté serveur (RLS, RPC). Chaque RPC admin vérifie sa permission précise, pas seulement `is_admin()`.
- Chaque nouvelle table a RLS activée et des tests négatifs.

## Bugs terrain
Chaque rapport contient : date et heure, modèle du téléphone, version Android et de l'app, écran, action exacte, état réseau, étape de mission ou de paiement. Aucune donnée personnelle inutile. Écrire un test qui reproduit le bug avant de le corriger.

## Fin de tâche
Lancer `flutter analyze` et `flutter test`. Si une commande ne peut pas s'exécuter, le dire ; ne jamais annoncer un succès non vérifié.
