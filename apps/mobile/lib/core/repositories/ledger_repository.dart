/* lib/core/repositories/ledger_repository.dart */
import 'package:stitchcraft/core/services/local_db_service.dart';

/// Pure v3 read-only ledger helper over append-only `payments` (payment | refund).
/// Legacy v2 expenses were removed in StitchCraft v3.
class LedgerRepository {
  static final LedgerRepository _instance = LedgerRepository._internal();
  factory LedgerRepository() => _instance;
  LedgerRepository._internal();

  final LocalDatabaseService _localDb = LocalDatabaseService();

  Future<List<Map<String, dynamic>>> getPaymentsForOrder(String orderId) async {
    final db = await _localDb.database;
    if (db == null) return [];
    return db.query(
      'payments',
      where: 'order_id = ?',
      whereArgs: [orderId],
      orderBy: 'paid_at DESC',
    );
  }
}
