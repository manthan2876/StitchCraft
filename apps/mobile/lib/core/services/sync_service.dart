import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:stitchcraft/core/config/api_config.dart';
import 'package:stitchcraft/core/config/sync_registry.dart';
import 'package:stitchcraft/core/services/auth_service.dart';
import 'package:stitchcraft/core/services/database_service.dart';
import 'package:stitchcraft/core/services/local_db_service.dart';

/// Clean v2 outbox-based SyncService matching /v1/sync/push & /v1/sync/changes.
class SyncService {
  final _localDb = LocalDatabaseService();
  final _authService = AuthService();

  static const _lastSeqKey = 'sync_last_seq_v2';
  static const _lastSyncTimeKey = 'lastSyncTime';

  static Timer? _autoSyncTimer;
  static bool _isSyncing = false;
  static final String _isolateHolderId =
      'iso-${DateTime.now().microsecondsSinceEpoch}-${identityHashCode(Object())}';

  /// Cross-isolate lease lock stored in SQLite so foreground UI and Workmanager
  /// background isolates never run syncAll() concurrently.
  Future<bool> _acquireCrossIsolateLock(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_lock (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        holder TEXT NOT NULL,
        expires_at INTEGER NOT NULL
      )
    ''');
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final expiresMs = nowMs + 120000; // 2-minute lease for stale-lock recovery
    return db.transaction((txn) async {
      final rows = await txn.query('sync_lock', where: 'id = 1', limit: 1);
      if (rows.isEmpty) {
        await txn.insert('sync_lock', {
          'id': 1,
          'holder': _isolateHolderId,
          'expires_at': expiresMs,
        });
        return true;
      }
      final currentHolder = (rows.first['holder'] ?? '').toString();
      final currentExpiry = (rows.first['expires_at'] as num?)?.toInt() ?? 0;
      if (currentHolder == _isolateHolderId || currentExpiry <= nowMs) {
        await txn.update(
          'sync_lock',
          {'holder': _isolateHolderId, 'expires_at': expiresMs},
          where: 'id = 1',
        );
        return true;
      }
      return false;
    });
  }

  Future<void> _releaseCrossIsolateLock(Database db) async {
    try {
      await db.delete(
        'sync_lock',
        where: 'id = 1 AND holder = ?',
        whereArgs: [_isolateHolderId],
      );
    } catch (_) {
      // Ignore lock cleanup errors during shutdown/logout.
    }
  }

  /// Schedules a debounced background sync whenever local data changes.
  /// Skips automatically if another sync is running, if there are no pending
  /// outbox mutations, or if unresolved conflicts need the tailor's attention.
  static void scheduleAutoSync({
    Duration delay = const Duration(milliseconds: 1500),
  }) {
    if (_isSyncing) return;
    _autoSyncTimer?.cancel();
    _autoSyncTimer = Timer(delay, () async {
      if (_isSyncing) return;
      final service = SyncService();
      try {
        final db = await service._localDb.database;
        if (db == null) return;
        final rows = await db.rawQuery('''
          SELECT
            SUM(CASE WHEN status = 'conflict' THEN 1 ELSE 0 END) AS conflicts,
            SUM(CASE WHEN status = 'pending' THEN 1 ELSE 0 END) AS pending
          FROM mutation_outbox
        ''');
        final conflicts = (rows.first['conflicts'] as num?)?.toInt() ?? 0;
        final pending = (rows.first['pending'] as num?)?.toInt() ?? 0;
        if (conflicts > 0 || pending == 0) return;

        await service.syncAll();
      } catch (e) {
        developer.log('Auto-sync skipped/deferred: $e', name: 'SyncService');
      }
    });
  }

  static String get baseUrl => ApiConfig.baseUrl;

  Future<String?> _getToken() => _authService.getToken();

  Future<Map<String, dynamic>> getSyncStatus() async {
    try {
      int pendingCount = 0;
      final db = await _localDb.database;
      if (db != null) {
        final rows = await db.rawQuery(
          "SELECT COUNT(*) AS cnt FROM mutation_outbox WHERE status IN ('pending', 'failed', 'conflict')",
        );
        pendingCount = (rows.first['cnt'] as num?)?.toInt() ?? 0;
      }

      final prefs = await SharedPreferences.getInstance();
      final lastSyncStr = prefs.getString(_lastSyncTimeKey);
      return {
        'pendingCount': pendingCount,
        'lastSyncTime':
            lastSyncStr != null ? DateTime.tryParse(lastSyncStr) : null,
      };
    } catch (e) {
      developer.log('getSyncStatus error: $e', name: 'SyncService');
      return {'pendingCount': 0, 'lastSyncTime': null};
    }
  }

  Future<Map<String, dynamic>> getDetailedSyncBreakdown() async {
    final pending = <Map<String, dynamic>>[];
    final failed = <Map<String, dynamic>>[];
    try {
      final db = await _localDb.database;
      if (db != null) {
        final rows = await db.query(
          'mutation_outbox',
          where: "status IN ('pending', 'failed', 'conflict')",
          orderBy: 'created_at ASC',
        );
        for (final row in rows) {
          final status = (row['status'] ?? '').toString();
          if (status == 'conflict' || status == 'failed') {
            failed.add(row);
          } else {
            pending.add(row);
          }
        }
      }
    } catch (e) {
      developer.log('getDetailedSyncBreakdown error: $e', name: 'SyncService');
    }
    return {
      'pendingCount': pending.length,
      'failedCount': failed.length,
      'pending': pending,
      'failed': failed,
    };
  }

  /// Re-queues all local records in dependency order (preserving UUIDs) so
  /// any missing parent household/customer/order created before the UUID fix
  /// is pushed cleanly to Supabase.
  Future<void> resyncAllLocalData() async {
    final db = await _localDb.database;
    if (db == null) return;
    final prefs = await SharedPreferences.getInstance();
    final shopId = prefs.getString('shopId') ?? '';
    final nowIso = DateTime.now().toUtc().toIso8601String();

    await db.transaction((txn) async {
      // Do NOT discard failed outbox items; keep them visible for retry/resolution.

      Future<void> queueTable(
        String table,
        Map<String, dynamic> Function(Map<String, dynamic>) toPayload, {
        bool includeDeleted = true,
      }) async {
        final rows = await txn.query(table);
        for (final row in rows) {
          final id = (row['id'] ?? '').toString();
          if (id.isEmpty) continue;
          final isDeleted = row['deleted_at'] != null &&
              row['deleted_at'].toString().isNotEmpty;
          if (isDeleted && !includeDeleted) continue;

          final existing = await txn.query(
            'mutation_outbox',
            where:
                "entity_type = ? AND entity_id = ? AND status IN ('pending', 'conflict')",
            whereArgs: [table, id],
            limit: 1,
          );
          if (existing.isNotEmpty) continue;

          final version = (row['version'] as num?)?.toInt() ?? 1;
          final op = isDeleted ? 'delete' : (version > 1 ? 'update' : 'create');
          final mutId = 'resync-$table-$id-$op-v$version';
          await txn.insert(
            'mutation_outbox',
            {
              'id': mutId,
              'shop_id': (row['shop_id'] ?? shopId).toString(),
              'entity_type': table,
              'entity_id': id,
              'operation': op,
              'payload': jsonEncode(isDeleted ? {'id': id} : toPayload(row)),
              'base_version': version,
              'client_mutation_id': mutId,
              'status': 'pending',
              'retry_count': 0,
              'created_at': nowIso,
              'updated_at': nowIso,
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }

      await queueTable('households', (r) => {
            'id': r['id'],
            'family_name': r['family_name'],
            'phone': r['phone'],
            'address': r['address'],
            'area': r['area'],
          });
      await queueTable('customers', (r) => {
            'id': r['id'],
            'household_id': r['household_id'],
            'name': r['name'],
            'phone': r['phone'],
            'email': r['email'],
            'address': r['address'],
            'notes': r['notes'],
          });
      await queueTable('garment_catalog', (r) => {
            'id': r['id'],
            'name': r['name'],
            'default_price_paise': r['default_price_paise'] ?? 0,
            'measurement_fields': r['measurement_fields_json'] is String
                ? jsonDecode(r['measurement_fields_json'] as String)
                : (r['measurement_fields_json'] ?? []),
            'sample_image_path': r['sample_image_path'],
          });
      await queueTable('orders', (r) => {
            'id': r['id'],
            'customer_id': r['customer_id'],
            'order_number': r['order_number'],
            'tag_no': r['tag_no'],
            'ordered_on': r['ordered_on'],
            'notes': r['notes'],
          });
      await queueTable('measurements', (r) => {
            'id': r['id'],
            'customer_id': r['customer_id'],
            'garment_type': r['garment_type'],
            'values': r['measurements_json'] is String
                ? jsonDecode(r['measurements_json'] as String)
                : (r['measurements_json'] ?? {}),
            'taken_on': r['taken_on'],
          });
      await queueTable('garments', (r) => {
            'id': r['id'],
            'order_id': r['order_id'],
            'tag_no': r['tag_no'],
            'garment_type': r['garment_type'],
            'due_date': r['due_date'],
            'status': r['status'],
            'urgent': (r['urgent'] as num?)?.toInt() == 1 || r['urgent'] == true,
            'price_paise': r['price_paise'] ?? 0,
            'lining_paise': r['lining_paise'] ?? 0,
            'has_sample': (r['has_sample'] as num?)?.toInt() == 1 || r['has_sample'] == true,
            'notes': r['notes'],
          });
      await queueTable('garment_photos', (r) => {
            'id': r['id'],
            'garment_id': r['garment_id'],
            'kind': r['kind'],
            'storage_path': r['storage_path'],
          });
      // Only resync payments whose parent order is still present (non-deleted)
      final activeOrders = await txn.query(
        'orders',
        columns: ['id'],
        where: 'deleted_at IS NULL',
      );
      final activeOrderIds =
          activeOrders.map((o) => (o['id'] ?? '').toString()).toSet();

      final paymentRows = await txn.query('payments');
      for (final row in paymentRows) {
        final id = (row['id'] ?? '').toString();
        final orderId = (row['order_id'] ?? '').toString();
        if (id.isEmpty || !activeOrderIds.contains(orderId)) continue;
        final existing = await txn.query(
          'mutation_outbox',
          where: "entity_type = ? AND entity_id = ? AND status = 'pending'",
          whereArgs: ['payments', id],
          limit: 1,
        );
        if (existing.isNotEmpty) continue;
        final mutId = 'resync-payments-$id';
        await txn.insert(
          'mutation_outbox',
          {
            'id': mutId,
            'shop_id': (row['shop_id'] ?? shopId).toString(),
            'entity_type': 'payments',
            'entity_id': id,
            'operation': 'create',
            'payload': jsonEncode({
              'id': row['id'],
              'order_id': row['order_id'],
              'kind': row['kind'],
              'amount_paise': row['amount_paise'],
              'method': row['method'],
              'paid_at': row['paid_at'],
            }),
            'base_version': 1,
            'client_mutation_id': mutId,
            'status': 'pending',
            'retry_count': 0,
            'created_at': nowIso,
            'updated_at': nowIso,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });

    await syncAll();
  }

  /// Pushes pending outbox mutations in dependency order, then pulls
  /// incremental changes from `/v1/sync/changes`.
  Future<void> syncAll() async {
    if (_isSyncing) return;
    final token = await _getToken();
    if (token == null || token.isEmpty) return;

    final db = await _localDb.database;
    bool acquiredDbLock = false;
    if (db != null) {
      acquiredDbLock = await _acquireCrossIsolateLock(db);
      if (!acquiredDbLock) {
        developer.log('Sync skipped: another isolate holds sync_lock', name: 'SyncService');
        return;
      }
    }

    _isSyncing = true;
    try {
      final headers = {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      };

      await _pushOutbox(headers);
      await _pullChanges(headers);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _lastSyncTimeKey,
        DateTime.now().toUtc().toIso8601String(),
      );
    } finally {
      _isSyncing = false;
      if (db != null && acquiredDbLock) {
        await _releaseCrossIsolateLock(db);
      }
    }
  }

  Future<void> _pushOutbox(Map<String, String> headers) async {
    final db = await _localDb.database;
    if (db == null) return;

    final activeHeaders = Map<String, String>.from(headers);
    bool triedRefresh = false;

    for (var batch = 0; batch < 20; batch++) {
      final pendingRows = await db.query(
        'mutation_outbox',
        where: "status = 'pending'",
        orderBy: 'created_at ASC',
        limit: 50,
      );
      if (pendingRows.isEmpty) return;

      final sorted = SyncRegistry.sortMutations(pendingRows);
      final payload = {
        'mutations': sorted.map((m) {
          Map<String, dynamic> body = {};
          try {
            final decoded = jsonDecode((m['payload'] ?? '{}').toString());
            if (decoded is Map) {
              body = Map<String, dynamic>.from(decoded);
            }
          } catch (_) {}
          return {
            'mutationId': m['client_mutation_id'] ?? m['id'],
            'entity': m['entity_type'],
            'entityId': m['entity_id'],
            'op': m['operation'],
            'baseVersion': (m['base_version'] as num?)?.toInt() ?? 1,
            'payload': body,
          };
        }).toList(),
      };

      var resp = await http
          .post(
            Uri.parse('$baseUrl/sync/push'),
            headers: activeHeaders,
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 20));

      if (resp.statusCode == 401 && !triedRefresh) {
        triedRefresh = true;
        final newToken = await _authService.refreshToken();
        if (newToken != null && newToken.isNotEmpty) {
          activeHeaders['Authorization'] = 'Bearer $newToken';
          resp = await http
              .post(
                Uri.parse('$baseUrl/sync/push'),
                headers: activeHeaders,
                body: jsonEncode(payload),
              )
              .timeout(const Duration(seconds: 20));
        }
      }

      debugPrint('[Sync] POST $baseUrl/sync/push (${sorted.length} items) -> ${resp.statusCode}');

      if (resp.statusCode != 200) {
        debugPrint('[Sync] push failed: ${resp.statusCode} ${resp.body}');
        return;
      }

      final decoded = jsonDecode(resp.body);
      final results = (decoded is Map &&
              decoded['data'] is Map &&
              decoded['data']['results'] is List)
          ? decoded['data']['results'] as List
          : const [];

      final nowIso = DateTime.now().toUtc().toIso8601String();
      var progressed = 0;
      for (final raw in results) {
        if (raw is! Map) continue;
        final mutId = (raw['clientMutationId'] ?? '').toString();
        final status = (raw['status'] ?? '').toString();
        final entity = (raw['entity'] ?? '').toString();
        final err = (raw['error'] ?? '').toString();
        debugPrint('[Sync] result $entity -> $status ${err.isNotEmpty ? "($err)" : ""}');
        if (mutId.isEmpty) continue;
        progressed++;

        if (status == 'applied' || status == 'duplicate') {
          await db.delete(
            'mutation_outbox',
            where: 'client_mutation_id = ?',
            whereArgs: [mutId],
          );
        } else if (status == 'conflict') {
          await db.update(
            'mutation_outbox',
            {
              'status': 'conflict',
              'last_error': (raw['error'] ?? 'Version conflict').toString(),
              'conflict_server_json': raw['serverRow'] != null
                  ? jsonEncode(raw['serverRow'])
                  : null,
              'updated_at': nowIso,
            },
            where: 'client_mutation_id = ?',
            whereArgs: [mutId],
          );
        } else {
          await db.rawUpdate(
            '''
            UPDATE mutation_outbox
            SET status = 'failed',
                retry_count = retry_count + 1,
                last_error = ?,
                updated_at = ?
            WHERE client_mutation_id = ?
            ''',
            [(raw['error'] ?? 'Sync rejected').toString(), nowIso, mutId],
          );
        }
      }

      if (pendingRows.length < 50 || progressed == 0) break;
    }
  }

  Future<void> _pullChanges(Map<String, String> headers) async {
    final db = await _localDb.database;
    if (db == null) return;

    final prefs = await SharedPreferences.getInstance();
    var since = prefs.getInt(_lastSeqKey) ?? 0;
    var hasMore = true;
    var appliedAny = false;

    while (hasMore) {
      final resp = await http
          .get(
            Uri.parse('$baseUrl/sync/changes?since=$since&limit=500'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 20));

      if (resp.statusCode != 200) {
        developer.log('sync/changes failed: ${resp.statusCode}',
            name: 'SyncService');
        break;
      }

      final decoded = jsonDecode(resp.body);
      final data = (decoded is Map && decoded['data'] is Map)
          ? decoded['data'] as Map
          : const {};
      final changes = data['changes'] is List ? data['changes'] as List : const [];
      final nextSeq = (data['nextSeq'] as num?)?.toInt() ?? since;
      hasMore = data['hasMore'] == true && nextSeq > since;

      if (changes.isNotEmpty) {
        // Protect records with active local pending/conflict edits from overwrite
        final localProtected = <String>{};
        final protectedRows = await db.query(
          'mutation_outbox',
          columns: ['entity_type', 'entity_id'],
          where: "status IN ('pending', 'conflict')",
        );
        for (final pr in protectedRows) {
          localProtected.add('${pr['entity_type']}:${pr['entity_id']}');
        }

        await db.transaction((txn) async {
          for (final raw in changes) {
            if (raw is! Map) continue;
            final entity = (raw['entity'] ?? '').toString();
            final entityId = (raw['entityId'] ?? '').toString();
            if (localProtected.contains('$entity:$entityId')) continue;
            final row = raw['row'];
            if (row is! Map) continue;
            final map = _mapServerRow(entity, Map<String, dynamic>.from(row));
            if (map == null) continue;
            try {
              // NEVER use ConflictAlgorithm.replace here: in SQLite with
              // PRAGMA foreign_keys = ON, REPLACE deletes the existing row first,
              // triggering ON DELETE CASCADE and wiping child orders/garments/payments!
              final rowId = (map['id'] ?? '').toString();
              final updatedCount = rowId.isNotEmpty
                  ? await txn.update(
                      entity,
                      map,
                      where: 'id = ?',
                      whereArgs: [rowId],
                    )
                  : 0;
              if (updatedCount == 0) {
                await txn.insert(entity, map);
              }
              appliedAny = true;
            } catch (e) {
              developer.log('Skip upsert $entity: $e', name: 'SyncService');
            }
          }
        });
      }

      since = nextSeq;
      await prefs.setInt(_lastSeqKey, since);
    }

    if (appliedAny) {
      DatabaseService.customerSignal.add(null);
      DatabaseService.orderSignal.add(null);
    }
  }

  Map<String, dynamic>? _mapServerRow(
    String entity,
    Map<String, dynamic> row,
  ) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    int? parseTs(dynamic v) {
      if (v == null) return null;
      if (v is num) return v.toInt();
      final dt = DateTime.tryParse(v.toString());
      return dt?.millisecondsSinceEpoch;
    }

    switch (entity) {
      case 'households':
        return {
          'id': row['id'],
          'shop_id': row['shop_id'],
          'family_name': row['family_name'],
          'phone': row['phone'],
          'address': row['address'],
          'area': row['area'],
          'version': (row['version'] as num?)?.toInt() ?? 1,
          'seq': (row['seq'] as num?)?.toInt() ?? 0,
          'sync_status': 0,
          'created_at': parseTs(row['created_at']) ?? nowMs,
          'updated_at': parseTs(row['updated_at']) ?? nowMs,
          'deleted_at': parseTs(row['deleted_at']),
        };
      case 'customers':
        return {
          'id': row['id'],
          'shop_id': row['shop_id'],
          'household_id': row['household_id'],
          'name': row['name'],
          'phone': row['phone'],
          'email': row['email'],
          'address': row['address'],
          'notes': row['notes'],
          'version': (row['version'] as num?)?.toInt() ?? 1,
          'seq': (row['seq'] as num?)?.toInt() ?? 0,
          'sync_status': 0,
          'created_at': parseTs(row['created_at']) ?? nowMs,
          'updated_at': parseTs(row['updated_at']) ?? nowMs,
          'deleted_at': parseTs(row['deleted_at']),
        };
      case 'measurements':
        return {
          'id': row['id'],
          'shop_id': row['shop_id'],
          'customer_id': row['customer_id'],
          'garment_type': row['garment_type'],
          'measurements_json': row['values'] is String
              ? row['values']
              : jsonEncode(row['values'] ?? {}),
          'taken_on': row['taken_on']?.toString(),
          'version': (row['version'] as num?)?.toInt() ?? 1,
          'seq': (row['seq'] as num?)?.toInt() ?? 0,
          'sync_status': 0,
          'created_at': parseTs(row['created_at']) ?? nowMs,
          'updated_at': parseTs(row['updated_at']) ?? nowMs,
          'deleted_at': parseTs(row['deleted_at']),
        };
      case 'garment_catalog':
        return {
          'id': row['id'],
          'shop_id': row['shop_id'],
          'name': row['name'],
          'default_price_paise':
              (row['default_price_paise'] as num?)?.toInt() ?? 0,
          'measurement_fields_json': row['measurement_fields'] is String
              ? row['measurement_fields']
              : jsonEncode(row['measurement_fields'] ?? []),
          'sample_image_path': row['sample_image_path'],
          'version': (row['version'] as num?)?.toInt() ?? 1,
          'seq': (row['seq'] as num?)?.toInt() ?? 0,
          'sync_status': 0,
          'created_at': parseTs(row['created_at']) ?? nowMs,
          'updated_at': parseTs(row['updated_at']) ?? nowMs,
          'deleted_at': parseTs(row['deleted_at']),
        };
      case 'orders':
        return {
          'id': row['id'],
          'shop_id': row['shop_id'],
          'customer_id': row['customer_id'],
          'order_number': row['order_number'],
          'tag_no': (row['tag_no'] as num?)?.toInt(),
          'ordered_on': (row['ordered_on'] ?? '').toString(),
          'total_paise': (row['total_paise'] as num?)?.toInt() ?? 0,
          'notes': row['notes'],
          'measurements_snapshot_json': row['measurements_snapshot'] != null
              ? jsonEncode(row['measurements_snapshot'])
              : null,
          'cancelled_at': parseTs(row['cancelled_at']),
          'cancel_resolution': row['cancel_resolution']?.toString(),
          'cancel_note': row['cancel_note']?.toString(),
          'version': (row['version'] as num?)?.toInt() ?? 1,
          'seq': (row['seq'] as num?)?.toInt() ?? 0,
          'sync_status': 0,
          'created_at': parseTs(row['created_at']) ?? nowMs,
          'updated_at': parseTs(row['updated_at']) ?? nowMs,
          'deleted_at': parseTs(row['deleted_at']),
        };
      case 'garments':
        return {
          'id': row['id'],
          'shop_id': row['shop_id'],
          'order_id': row['order_id'],
          'tag_no': (row['tag_no'] as num?)?.toInt() ?? 0,
          'garment_type': (row['garment_type'] ?? '').toString(),
          'due_date': (row['due_date'] ?? '').toString(),
          'status': (row['status'] ?? 'pending').toString(),
          'urgent': row['urgent'] == true || row['urgent'] == 1 ? 1 : 0,
          'price_paise': (row['price_paise'] as num?)?.toInt() ?? 0,
          'lining_paise': (row['lining_paise'] as num?)?.toInt() ?? 0,
          'alteration_count':
              (row['alteration_count'] as num?)?.toInt() ?? 0,
          'has_sample':
              row['has_sample'] == true || row['has_sample'] == 1 ? 1 : 0,
          'sample_returned_at': parseTs(row['sample_returned_at']),
          'delivered_at': parseTs(row['delivered_at']),
          'notes': row['notes'],
          'version': (row['version'] as num?)?.toInt() ?? 1,
          'seq': (row['seq'] as num?)?.toInt() ?? 0,
          'sync_status': 0,
          'created_at': parseTs(row['created_at']) ?? nowMs,
          'updated_at': parseTs(row['updated_at']) ?? nowMs,
          'deleted_at': parseTs(row['deleted_at']),
        };
      case 'garment_photos':
        return {
          'id': row['id'],
          'shop_id': row['shop_id'],
          'garment_id': row['garment_id'],
          'kind': (row['kind'] ?? 'sample').toString(),
          'storage_path': (row['storage_path'] ?? '').toString(),
          'version': (row['version'] as num?)?.toInt() ?? 1,
          'seq': (row['seq'] as num?)?.toInt() ?? 0,
          'sync_status': 0,
          'created_at': parseTs(row['created_at']) ?? nowMs,
          'updated_at': parseTs(row['updated_at']) ?? nowMs,
          'deleted_at': parseTs(row['deleted_at']),
        };
      case 'payments':
        return {
          'id': row['id'],
          'shop_id': row['shop_id'],
          'order_id': row['order_id'],
          'kind': (row['kind'] ?? 'payment').toString(),
          'amount_paise': (row['amount_paise'] as num?)?.toInt() ?? 0,
          'method': row['method']?.toString(),
          'paid_at': (row['paid_at'] ?? '').toString(),
          'reverses_id': row['reverses_id']?.toString(),
          'version': (row['version'] as num?)?.toInt() ?? 1,
          'seq': (row['seq'] as num?)?.toInt() ?? 0,
          'sync_status': 0,
          'created_at': parseTs(row['created_at']) ?? nowMs,
          'updated_at': parseTs(row['updated_at']) ?? nowMs,
        };
      default:
        return null;
    }
  }
}
