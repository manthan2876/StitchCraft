import 'package:flutter_test/flutter_test.dart';
import 'package:stitchcraft/core/config/database_tables.dart';
import 'package:stitchcraft/core/config/sync_registry.dart';

void main() {
  group('StitchCraft v3 SyncRegistry', () {
    test('contains only v3 entities and excludes removed legacy tables', () {
      final keys = SyncRegistry.registry.keys.toSet();
      expect(
        keys,
        equals({
          'shops',
          'households',
          'customers',
          'garment_types',
          'measurements',
          'orders',
          'garments',
          'payments',
        }),
      );
      expect(keys.contains('expenses'), isFalse);
      expect(keys.contains('garment_photos'), isFalse);
      expect(keys.contains('garment_catalog'), isFalse);
      expect(keys.contains('repair_jobs'), isFalse);
    });

    test('sortMutations orders parents strictly before children', () {
      final unsorted = [
        {'entity_type': 'payments', 'created_at': '2026-01-01T00:00:01Z'},
        {'entity_type': 'garments', 'created_at': '2026-01-01T00:00:02Z'},
        {'entity_type': 'orders', 'created_at': '2026-01-01T00:00:03Z'},
        {'entity_type': 'measurements', 'created_at': '2026-01-01T00:00:04Z'},
        {'entity_type': 'customers', 'created_at': '2026-01-01T00:00:05Z'},
        {'entity_type': 'households', 'created_at': '2026-01-01T00:00:06Z'},
        {'entity_type': 'shops', 'created_at': '2026-01-01T00:00:07Z'},
      ];

      final ordered = SyncRegistry.sortMutations(unsorted)
          .map((m) => m['entity_type'])
          .toList();

      expect(
        ordered,
        equals([
          'shops',
          'households',
          'customers',
          'measurements',
          'orders',
          'garments',
          'payments',
        ]),
      );
    });
  });

  group('StitchCraft v3 SQLite Schema', () {
    test('createTableStatements defines all 9 v3 tables', () {
      final joined = createTableStatements.join('\n');
      for (final table in [
        'CREATE TABLE shops',
        'CREATE TABLE households',
        'CREATE TABLE customers',
        'CREATE TABLE garment_types',
        'CREATE TABLE measurements',
        'CREATE TABLE orders',
        'CREATE TABLE garments',
        'CREATE TABLE payments',
        'CREATE TABLE sync_mutations',
        'CREATE TABLE mutation_outbox',
        'CREATE TABLE shop_settings',
      ]) {
        expect(joined.contains(table), isTrue, reason: 'Missing $table');
      }
      expect(joined.contains('CREATE TABLE garment_photos'), isFalse);
      expect(joined.contains('CREATE TABLE repair_jobs'), isFalse);
      expect(joined.contains('CREATE TABLE expenses'), isFalse);
    });
  });
}
