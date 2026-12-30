/* lib/core/config/sync_registry.dart */

/// Policies governing entity synchronization semantics (StitchCraft v2)
enum SyncPolicy {
  versionedRecord,
  versionedChild,
  immutableEvent,
}

/// Registry entry per v2 entity matching /v1/sync/push & /v1/sync/changes
class SyncRegistryEntry {
  final String entityType;
  final String localTableName;
  final String cloudCollectionName;
  final String primaryKey;
  final String tenantKey;
  final int priority;
  final List<String> dependencies;
  final SyncPolicy policy;
  final List<String> supportedOperations;

  const SyncRegistryEntry({
    required this.entityType,
    required this.localTableName,
    required this.cloudCollectionName,
    required this.primaryKey,
    required this.tenantKey,
    required this.priority,
    required this.dependencies,
    required this.policy,
    required this.supportedOperations,
  });
}

/// Central Sync Registry specifying upload precedence and dependencies:
/// shop -> households -> customers -> measurements / garment_catalog
/// -> orders -> garments -> garment_photos / payments
class SyncRegistry {
  static const Map<String, SyncRegistryEntry> registry = {
    'shop': SyncRegistryEntry(
      entityType: 'shop',
      localTableName: 'shop',
      cloudCollectionName: 'shops',
      primaryKey: 'id',
      tenantKey: 'id',
      priority: 1,
      dependencies: [],
      policy: SyncPolicy.versionedRecord,
      supportedOperations: ['read'],
    ),
    'households': SyncRegistryEntry(
      entityType: 'households',
      localTableName: 'households',
      cloudCollectionName: 'households',
      primaryKey: 'id',
      tenantKey: 'shop_id',
      priority: 2,
      dependencies: ['shop'],
      policy: SyncPolicy.versionedRecord,
      supportedOperations: ['create', 'update', 'delete'],
    ),
    'customers': SyncRegistryEntry(
      entityType: 'customers',
      localTableName: 'customers',
      cloudCollectionName: 'customers',
      primaryKey: 'id',
      tenantKey: 'shop_id',
      priority: 3,
      dependencies: ['households'],
      policy: SyncPolicy.versionedRecord,
      supportedOperations: ['create', 'update', 'delete'],
    ),
    'measurements': SyncRegistryEntry(
      entityType: 'measurements',
      localTableName: 'measurements',
      cloudCollectionName: 'measurements',
      primaryKey: 'id',
      tenantKey: 'shop_id',
      priority: 4,
      dependencies: ['customers'],
      policy: SyncPolicy.versionedChild,
      supportedOperations: ['create', 'update', 'delete'],
    ),
    'garment_catalog': SyncRegistryEntry(
      entityType: 'garment_catalog',
      localTableName: 'garment_catalog',
      cloudCollectionName: 'garment_catalog',
      primaryKey: 'id',
      tenantKey: 'shop_id',
      priority: 4,
      dependencies: ['shop'],
      policy: SyncPolicy.versionedRecord,
      supportedOperations: ['create', 'update', 'delete'],
    ),
    'orders': SyncRegistryEntry(
      entityType: 'orders',
      localTableName: 'orders',
      cloudCollectionName: 'orders',
      primaryKey: 'id',
      tenantKey: 'shop_id',
      priority: 5,
      dependencies: ['customers'],
      policy: SyncPolicy.versionedRecord,
      supportedOperations: ['create', 'update', 'delete'],
    ),
    'garments': SyncRegistryEntry(
      entityType: 'garments',
      localTableName: 'garments',
      cloudCollectionName: 'garments',
      primaryKey: 'id',
      tenantKey: 'shop_id',
      priority: 6,
      dependencies: ['orders'],
      policy: SyncPolicy.versionedChild,
      supportedOperations: ['create', 'update', 'delete'],
    ),
    'garment_photos': SyncRegistryEntry(
      entityType: 'garment_photos',
      localTableName: 'garment_photos',
      cloudCollectionName: 'garment_photos',
      primaryKey: 'id',
      tenantKey: 'shop_id',
      priority: 7,
      dependencies: ['garments'],
      policy: SyncPolicy.versionedChild,
      supportedOperations: ['create', 'delete'],
    ),
    'payments': SyncRegistryEntry(
      entityType: 'payments',
      localTableName: 'payments',
      cloudCollectionName: 'payments',
      primaryKey: 'id',
      tenantKey: 'shop_id',
      priority: 7,
      dependencies: ['orders'],
      policy: SyncPolicy.immutableEvent,
      supportedOperations: ['create'],
    ),
  };

  /// Get numerical priority for upload order (1 = highest)
  static int getPriority(String entityType) {
    final entry = registry[entityType.toLowerCase().trim()];
    return entry?.priority ?? 99;
  }

  /// Sort mutations by strict upload order precedence
  static List<Map<String, dynamic>> sortMutations(
    List<Map<String, dynamic>> mutations,
  ) {
    final sorted = List<Map<String, dynamic>>.from(mutations);
    sorted.sort((a, b) {
      final typeA = (a['entity_type'] ?? a['table_name'] ?? '').toString();
      final typeB = (b['entity_type'] ?? b['table_name'] ?? '').toString();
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
