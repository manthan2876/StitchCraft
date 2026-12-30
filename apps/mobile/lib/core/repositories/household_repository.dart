import 'dart:convert';
import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../models/household_model.dart';
import '../services/local_db_service.dart';

/// Offline-first repository for Families (households).
/// Screens read and write exclusively through SQLite here;
/// every write enqueues an idempotent outbox mutation for sync.
class HouseholdRepository {
  final LocalDatabaseService _localDb = LocalDatabaseService();
  final _uuid = const Uuid();

  Future<List<HouseholdModel>> listHouseholds({
    required String shopId,
    String? query,
  }) async {
    final db = await _localDb.database;
    if (db == null) return [];

    final rows = await db.rawQuery('''
      SELECT
        h.*,
        (
          SELECT COUNT(*)
          FROM customers c
          WHERE c.household_id = h.id AND c.deleted_at IS NULL
        ) AS member_count,
        COALESCE((
          SELECT SUM(
            MAX(0, o.total_paise - COALESCE((
              SELECT SUM(CASE WHEN p.kind = 'refund' THEN -p.amount_paise ELSE p.amount_paise END)
              FROM payments p
              WHERE p.order_id = o.id
            ), 0))
          )
          FROM customers c
          JOIN orders o ON o.customer_id = c.id AND o.deleted_at IS NULL AND o.cancelled_at IS NULL
          WHERE c.household_id = h.id AND c.deleted_at IS NULL
        ), 0) AS balance_paise
      FROM households h
      WHERE h.shop_id = ? AND h.deleted_at IS NULL
      ORDER BY h.family_name COLLATE NOCASE ASC
    ''', [shopId]);

    final list = rows.map(HouseholdModel.fromMap).toList();
    final q = query?.trim().toLowerCase() ?? '';
    if (q.isEmpty) return list;

    return list.where((h) {
      return h.familyName.toLowerCase().contains(q) ||
          (h.phone ?? '').toLowerCase().contains(q) ||
          (h.area ?? '').toLowerCase().contains(q);
    }).toList();
  }

  Future<HouseholdModel?> getHousehold(String id) async {
    final db = await _localDb.database;
    if (db == null) return null;
    final rows = await db.query(
      'households',
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return HouseholdModel.fromMap(rows.first);
  }

  Future<HouseholdModel> createHousehold({
    required String shopId,
    required String familyName,
    String? phone,
    String? address,
    String? area,
  }) async {
    final db = await _localDb.database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = _uuid.v4();
    final model = HouseholdModel(
      id: id,
      shopId: shopId,
      familyName: familyName.trim(),
      phone: phone?.trim().isEmpty == true ? null : phone?.trim(),
      address: address?.trim().isEmpty == true ? null : address?.trim(),
      area: area?.trim().isEmpty == true ? null : area?.trim(),
      createdAt: now,
      updatedAt: now,
    );

    if (db != null) {
      await db.transaction((txn) async {
        await txn.insert(
          'households',
          model.toDbMap(syncStatus: 1),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await _enqueueOutbox(
          txn,
          shopId: shopId,
          entityId: id,
          operation: 'create',
          payload: {
            'id': id,
            'family_name': model.familyName,
            'phone': model.phone,
            'address': model.address,
            'area': model.area,
          },
          baseVersion: 1,
        );
      });
    }
    return model;
  }

  Future<void> updateHousehold(HouseholdModel household) async {
    final db = await _localDb.database;
    if (db == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final updated = HouseholdModel(
      id: household.id,
      shopId: household.shopId,
      familyName: household.familyName,
      phone: household.phone,
      address: household.address,
      area: household.area,
      version: household.version,
      seq: household.seq,
      createdAt: household.createdAt,
      updatedAt: now,
    );

    await db.transaction((txn) async {
      await txn.update(
        'households',
        updated.toDbMap(syncStatus: 1),
        where: 'id = ?',
        whereArgs: [household.id],
      );
      await _enqueueOutbox(
        txn,
        shopId: household.shopId,
        entityId: household.id,
        operation: 'update',
        payload: {
          'family_name': updated.familyName,
          'phone': updated.phone,
          'address': updated.address,
          'area': updated.area,
        },
        baseVersion: household.version,
      );
    });
  }

  Future<void> deleteHousehold(HouseholdModel household) async {
    final db = await _localDb.database;
    if (db == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      await txn.update(
        'households',
        {
          'deleted_at': now,
          'sync_status': 1,
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [household.id],
      );
      await _enqueueOutbox(
        txn,
        shopId: household.shopId,
        entityId: household.id,
        operation: 'delete',
        payload: {'id': household.id},
        baseVersion: household.version,
      );
    });
  }

  Future<void> _enqueueOutbox(
    Transaction txn, {
    required String shopId,
    required String entityId,
    required String operation,
    required Map<String, dynamic> payload,
    required int baseVersion,
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final mutationId = _uuid.v4();
    await txn.insert('mutation_outbox', {
      'id': mutationId,
      'shop_id': shopId,
      'entity_type': 'households',
      'entity_id': entityId,
      'operation': operation,
      'payload': jsonEncode(payload),
      'base_version': baseVersion,
      'client_mutation_id': mutationId,
      'status': 'pending',
      'retry_count': 0,
      'created_at': nowIso,
      'updated_at': nowIso,
    });
  }
}
