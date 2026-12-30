/* lib/core/config/sync_registry.dart */

/// Hybrid sync policies matching apply_sync_mutation() RPC in stitchcraft_v3.
enum SyncPolicy {
  lww,          // Server-ordered LWW partial-field updates
  keyMerge,     // JSONB key-merge (measurements.data)
  versionCheck, // Optimistic base_version + status transition checks
  appendOnly,   // Append-only idempotent rows (payments)
}

/// Registry entry per v3 entity matching /v1/sync/push & /v1/sync/changes.
class SyncRegistryEntry {
  final String entityType;
  final String localTableName;
  final int priority;
  final List<String> dependencies;
  final SyncPolicy policy;
  final List<String> supportedOperations;

  const SyncRegistryEntry({
    required this.entityType,
    required this.localTableName,
    required this.priority,
    required this.dependencies,
    required this.policy,
    required this.supportedOperations,
  });
}

/// Strict parent-first upload order:
/// 1: shops -> 2: households -> 3: customers -> 4: garment_types / measurements
/// -> 5: orders -> 6: garments -> 7: payments
class SyncRegistry {
  static const Map<String, SyncRegistryEntry> registry = {
    'shops': SyncRegistryEntry(
      entityType: 'shops',
      localTableName: 'shops',
      priority: 1,
      dependencies: [],
      policy: SyncPolicy.lww,
      supportedOperations: ['update'],
    ),
    'households': SyncRegistryEntry(
      entityType: 'households',
      localTableName: 'households',
      priority: 2,
      dependencies: ['shops'],
      policy: SyncPolicy.lww,
      supportedOperations: ['create', 'update', 'delete'],
    ),
    'customers': SyncRegistryEntry(
      entityType: 'customers',
      localTableName: 'customers',
      priority: 3,
      dependencies: ['households'],
      policy: SyncPolicy.lww,
      supportedOperations: ['create', 'update', 'delete'],
    ),
    'garment_types': SyncRegistryEntry(
      entityType: 'garment_types',
      localTableName: 'garment_types',
      priority: 4,
      dependencies: ['shops'],
      policy: SyncPolicy.lww,
      supportedOperations: ['create', 'update', 'delete'],
    ),
    'measurements': SyncRegistryEntry(
      entityType: 'measurements',
      localTableName: 'measurements',
      priority: 4,
      dependencies: ['customers'],
      policy: SyncPolicy.keyMerge,
      supportedOperations: ['create', 'update', 'delete'],
    ),
    'orders': SyncRegistryEntry(
      entityType: 'orders',
      localTableName: 'orders',
      priority: 5,
      dependencies: ['customers'],
      policy: SyncPolicy.versionCheck,
      supportedOperations: ['create', 'update', 'cancel', 'delete'],
    ),
    'garments': SyncRegistryEntry(
      entityType: 'garments',
      localTableName: 'garments',
      priority: 6,
      dependencies: ['orders'],
      policy: SyncPolicy.versionCheck,
      supportedOperations: ['create', 'update', 'alteration', 'delete'],
    ),
    'payments': SyncRegistryEntry(
      entityType: 'payments',
      localTableName: 'payments',
      priority: 7,
      dependencies: ['orders'],
      policy: SyncPolicy.appendOnly,
      supportedOperations: ['create'],
    ),
  };

  /// Get numerical priority for upload order (1 = highest / parent first).
  static int getPriority(String entityType) {
    final entry = registry[entityType.toLowerCase().trim()];
    return entry?.priority ?? 99;
  }

  /// Sort mutations by strict parent-first precedence, then created_at ascending.
  static List<Map<String, dynamic>> sortMutations(
    List<Map<String, dynamic>> mutations,
  ) {
    final sorted = List<Map<String, dynamic>>.from(mutations);
    sorted.sort((a, b) {
      final typeA = (a['entity_type'] ?? a['entity'] ?? a['table_name'] ?? '').toString();
      final typeB = (b['entity_type'] ?? b['entity'] ?? b['table_name'] ?? '').toString();
      final pA = getPriority(typeA);
      final pB = getPriority(typeB);
      if (pA != pB) return pA.compareTo(pB);
      final tA = a['created_at']?.toString() ?? '';
      final tB = b['created_at']?.toString() ?? '';
      return tA.compareTo(tB);
    });
    return sorted;
  }
}
