# Étape 0 — État des lieux KKiaPay (audit lecture seule)

Périmètre : tous les usages de KKiaPay dans `lib/` (recherche `kkiapay`, `KKiaPay`,
`confirm_mission_payment`, `.rpc('confirm_mission_payment')`).

## Fichiers concernés

| Fichier | Rôle |
|---|---|
| `lib/core/config/api_config.dart` | Clé publique `KKIAPAY_PUBLIC_KEY` lue dans `assets/.env`, flag sandbox `KKIAPAY_SANDBOX` (défaut true), validation de configuration au démarrage. |
| `lib/features/payment/data/payment_service.dart` | Intégration du SDK `kkiapay_flutter_sdk` : validation des entrées (montant > 0, téléphone béninois `229XXXXXXXX`/`22901XXXXXXXX`), normalisation du numéro, ouverture du widget KKiaPay (`Navigator.push`), gestion des statuts (`PAYMENT_SUCCESS`, `PAYMENT_CANCELLED`, `PAYMENT_INIT`, `PENDING_PAYMENT`), wrapper `payer()` retournant un `PaymentResult`. |
| `lib/features/payment/presentation/payment_screen.dart` | Écran routé `/payment` (app_router.dart:343) : formulaire montant/nom/téléphone, appel `lancerPaiement`, snackbars succès/échec. |
| `lib/features/requests/data/mission_service.dart` | Confirmation de paiement de mission via RPC (voir ci-dessous). |
| `lib/features/wallet/data/wallet_service.dart` | Commentaire référençant `apply_travel_commission` « appelée par confirm_mission_payment » (chaîne commission côté serveur). |

## Comment le paiement est lancé

- **Un seul point d'entrée du SDK** : `PaymentService.lancerPaiement()` (et son
  wrapper `payer()`), appelé uniquement par `PaymentScreen` (`/payment`).
- Le SDK est configuré : `paymentMethods: ['momo', 'card']`, `countries: ['BJ']`,
  thème `#226D68`, sandbox depuis l'environnement.
- La référence (facultative, transmise à KKiaPay dans le champ `data`) vaut
  `reference` du serveur ou `MONTOTEM-<millis>` générée localement. Le commentaire
  du code évoque la RPC `create_payment_intent` pour cette référence — cette RPC
  **n'existe pas dans le dépôt**.
- Le montant vient d'un champ **saisi librement par l'utilisateur** : l'écran
  `/payment` n'est relié à aucune mission ni course.

## Comment le résultat est confirmé

- **Le SDK ne confirme rien côté serveur** : le callback `PAYMENT_SUCCESS` ne
  déclenche qu'une snackbar locale (`PaymentScreen.onSuccess`).
- **Missions** : le flux réel passe par les RPC —
  `declare_mission_payment` (le client déclare, le montant est calculé serveur,
  `mission_payment_sheet.dart:101`) → prestataire **confirme** via
  `confirm_mission_payment` (`mission_payments_card.dart:130`, appelée aussi
  dans `mission_service.dart:346`) ou **refuse** via `reject_mission_payment`
  (`mission_payments_card.dart:167`) ; suivi temps réel par le canal
  `mission-pay-<id>` (`ecouterPaiements`). La confirmation déclenche côté
  serveur `apply_travel_commission` (double ledger + wallet).
- **SOS** : `sos_payer_intervention(p_id, p_methode)` — méthodes
  cash / MTN MoMo / Moov Money / Celtiis Cash (`sos_cycle.dart:89`) ; le
  paiement Mobile Money est **déclaré** au serveur, sans passer par le SDK.

## Écarts relevés (à traiter aux étapes suivantes)

1. **L'écran `/payment` est orphelin** : aucune navigation de l'app ne pousse
   `/payment` (seuls le router et le garde le mentionnent).
2. **`create_payment_intent` absente du dépôt** : la référence serveur
   évoquée en commentaire n'est pas versionnée.
3. **Aucun rapprochement serveur du `transactionId`** : le succès signalé par
   le SDK n'est jamais vérifié côté Supabase (pas de webhook/Edge Function
   visible) — le vrai cycle paiement passe par la déclaration/confirmation
   prestataire.
4. Le paiement KKiaPay (SDK) et les paiements missions/SOS (RPC) sont deux
   mondes distincts : le SDK n'est branché sur aucun parcours métier.
