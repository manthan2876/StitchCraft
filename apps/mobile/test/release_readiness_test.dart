import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Offline-first & release-readiness invariants', () {
    test('SyncService uses cross-isolate SQLite sync_lock and preserves failed/tombstoned rows', () {
      final src = File('lib/core/services/sync_service.dart').readAsStringSync();
      expect(src.contains('CREATE TABLE IF NOT EXISTS sync_lock'), isTrue);
      expect(src.contains('_acquireCrossIsolateLock'), isTrue);
      expect(src.contains('_releaseCrossIsolateLock'), isTrue);
      expect(src.contains("txn.delete('mutation_outbox', where: \"status = 'failed'\")"), isFalse);
      expect(src.contains("queueTable('measurements'"), isTrue);
      expect(src.contains("queueTable('garment_types'"), isTrue);
      expect(src.contains("queueTable('garment_photos'"), isFalse);
      expect(src.contains("isDeleted ? 'delete' : (version > 1 ? 'update' : 'create')"), isTrue);
    });

    test('AuthService checks unsynced outbox before wiping local data on logout', () {
      final src = File('lib/core/services/auth_service.dart').readAsStringSync();
      expect(src.contains('getPendingUnsyncedCount()'), isTrue);
      expect(src.contains('UNSYNCED_CHANGES:'), isTrue);
      expect(src.contains('LocalDatabaseService().database'), isTrue);
    });

    test('ProfileService calls /upload/view-url with query params', () {
      final src = File('lib/core/services/profile_service.dart').readAsStringSync();
      expect(src.contains('/upload/view-url?bucket=profile-images&path='), isTrue);
      expect(src.contains('/upload/view-url/profile-images/'), isFalse);
    });

    test('CustomerRepository sends householdId and omits measurements from POST/PATCH /customers', () {
      final src = File('lib/core/repositories/customer_repository.dart').readAsStringSync();
      expect(src.contains("'householdId': householdId"), isTrue);
      expect(src.contains("'measurements': ?measurements"), isFalse);
    });
  });
}
