import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/core/offline/outbox_rpc_policy.dart';

void main() {
  group('classifyOutboxRpcError', () {
    test('consomme un avis déjà enregistré uniquement pour les RPC d’avis', () {
      expect(
        classifyOutboxRpcError(
          rpc: 'submit_review',
          code: 'P0001',
          message: 'AVIS_DEJA_DONNE',
        ),
        OutboxRpcErrorDisposition.alreadyApplied,
      );
      expect(
        classifyOutboxRpcError(
          rpc: 'submit_ride_review',
          code: 'P0001',
          message: 'AVIS_DEJA_DONNE',
        ),
        OutboxRpcErrorDisposition.alreadyApplied,
      );
      expect(
        classifyOutboxRpcError(
          rpc: 'send_mission_message',
          code: 'P0001',
          message: 'AVIS_DEJA_DONNE',
        ),
        OutboxRpcErrorDisposition.preserve,
      );
    });

    test('identifie un refus métier par RPC, code SQLSTATE et message', () {
      const refus = <(String, String, String)>[
        ('create_ride', 'P0001', 'COURSE_EN_COURS'),
        ('ride_action', 'P0001', 'STATUT_INVALIDE'),
        ('ride_confirm_otp', 'P0001', 'OTP_EXPIRE'),
        ('submit_ride_review', '22023', 'NOTE_INVALIDE'),
        ('create_mission', 'P0001', 'TROP_DE_DEMANDES'),
        ('mission_provider_action', 'P0001', 'FRAIS_NON_PAYES'),
        ('cancel_mission', 'P0001', 'STATUT_INVALIDE'),
        ('send_mission_message', '22023', 'MESSAGE_VIDE'),
        ('submit_review', 'P0001', 'STATUT_INVALIDE'),
        ('pro_enregistrer_document', 'P0001', 'Type de fichier non autorisé'),
        ('pro_definir_stock_piece', 'P0001', 'Quantité invalide'),
        ('pro_utiliser_piece_intervention', 'P0001', 'Stock insuffisant'),
        ('pro_soumettre_dossier', 'P0001', 'Confirmez d\'abord votre contact'),
      ];

      for (final (rpc, code, message) in refus) {
        expect(
          classifyOutboxRpcError(rpc: rpc, code: code, message: message),
          OutboxRpcErrorDisposition.businessRefusal,
          reason: '$rpc / $code / $message',
        );
      }
    });

    test('un code ou message non concordant n’est jamais un refus', () {
      expect(
        classifyOutboxRpcError(
          rpc: 'create_mission',
          code: 'PGRST202',
          message: 'TROP_DE_DEMANDES',
        ),
        OutboxRpcErrorDisposition.signature,
      );
      expect(
        classifyOutboxRpcError(
          rpc: 'create_mission',
          code: 'P0001',
          message: 'erreur inconnue',
        ),
        OutboxRpcErrorDisposition.preserve,
      );
    });

    test('classe session et signature tout en préservant les erreurs', () {
      for (final code in ['28000', 'PGRST301', 'PGRST302', 'PGRST303']) {
        expect(
          classifyOutboxRpcError(
            rpc: 'create_ride',
            code: code,
            message: 'échec',
          ),
          OutboxRpcErrorDisposition.session,
        );
      }
      for (final code in ['PGRST202', 'PGRST203']) {
        expect(
          classifyOutboxRpcError(
            rpc: 'create_ride',
            code: code,
            message: 'échec',
          ),
          OutboxRpcErrorDisposition.signature,
        );
      }
      for (final code in ['PGRST003', '08006', '40001', '53000', 'ZZ999']) {
        expect(
          classifyOutboxRpcError(
            rpc: 'create_ride',
            code: code,
            message: 'échec',
          ),
          OutboxRpcErrorDisposition.preserve,
        );
      }
    });
  });
}
