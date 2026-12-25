import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/features/provider/data/pro_documents_service.dart';

void main() {
  group('ProDocumentsService.estDoublonStockage', () {
    test('ne reconnaît que le conflit de chemin déjà présent', () {
      expect(
        ProDocumentsService.estDoublonStockage(
          statusCode: '409',
          error: 'Duplicate',
          message: 'The resource already exists',
        ),
        isTrue,
      );
      expect(
        ProDocumentsService.estDoublonStockage(
          statusCode: '403',
          error: 'Unauthorized',
          message: 'The resource already exists',
        ),
        isFalse,
      );
      expect(
        ProDocumentsService.estDoublonStockage(
          statusCode: '503',
          error: 'Service Unavailable',
          message: 'The resource already exists',
        ),
        isFalse,
      );
      expect(
        ProDocumentsService.estDoublonStockage(
          statusCode: '409',
          error: 'Conflict',
          message: 'Request could not be completed',
        ),
        isFalse,
      );
    });
  });
}
