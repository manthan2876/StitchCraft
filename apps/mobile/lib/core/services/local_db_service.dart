import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:path/path.dart' as p;
import 'dart:developer' as developer;
import '../config/database_tables.dart';

class LocalDatabaseService {
  static final LocalDatabaseService _instance =
      LocalDatabaseService._internal();
  static Database? _database;
  static Completer<Database>? _dbOpenCompleter;
  static final Map<String, List<Map<String, dynamic>>> _webDb = {};

  static const _secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );
  static const String _dbKeyStorageKey = 'stitchcraft_sqlcipher_key_v1';
  static const String _legacyCommittedKey = 'stitchcraft_secure_key_2026';

  LocalDatabaseService._internal();

  factory LocalDatabaseService() => _instance;

  Future<void> _initWebDb() async {
    final tables = [
      'users',
      'customers',
      'measurements',
      'orders',
      'expenses',
      'repair_jobs',
      'lining_items',
      'gallery_items',
      'inventory',
      'inventory_movements',
      'order_payments',
      'mutation_outbox',
    ];
    for (final table in tables) {
      _webDb.putIfAbsent(table, () => []);
    }
  }

  Future<Database?> get database async {
    if (kIsWeb) {
      await _initWebDb();
      return null;
    }
    if (_database != null && _database!.isOpen) return _database!;
    if (_dbOpenCompleter != null) return await _dbOpenCompleter!.future;

    _dbOpenCompleter = Completer<Database>();
    try {
      _database = await _initDatabase();
      _dbOpenCompleter!.complete(_database);
      return _database!;
    } catch (e, stack) {
      _dbOpenCompleter!.completeError(e, stack);
      _database = null;
      rethrow;
    } finally {
      _dbOpenCompleter = null;
    }
  }

  Future<String> _getOrGenerateDatabaseKey() async {
    var key = await _secureStorage.read(key: _dbKeyStorageKey);
    if (key != null && key.isNotEmpty) {
      return key;
    }

    // Generate a 256-bit cryptographically secure random key
    final randomBytes = List<int>.generate(
      32,
      (_) => Random.secure().nextInt(256),
    );
    key = base64UrlEncode(randomBytes);
    await _secureStorage.write(key: _dbKeyStorageKey, value: key);
    return key;
  }

  static const int _dbVersion = 1;

  Future<Database> _initDatabase() async {
    final path = p.join(await getDatabasesPath(), 'stitchcraft_v2.db');
    final secureKey = await _getOrGenerateDatabaseKey();

    try {
      final db = await openDatabase(
        path,
        password: secureKey,
        version: _dbVersion, // Clean v2 schema: households, garment_catalog, paise-only ints
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
      );
      await _ensureAllRequiredColumns(db);
      return db;
    } catch (e) {
      final errStr = e.toString().toLowerCase();
      final isDecryptionError =
          errStr.contains('not a database') ||
          errStr.contains('code 26') ||
          errStr.contains('file is not a database') ||
          errStr.contains('hmac check failed');

      if (!isDecryptionError) {
        developer.log(
          'Database open failed with non-decryption error: $e',
          name: 'LocalDatabaseService',
          error: e,
        );
        rethrow;
      }

      // Database may have been encrypted with the legacy committed key
      try {
        final legacyDb = await openDatabase(
          path,
          password: _legacyCommittedKey,
        );
        await legacyDb.rawQuery("PRAGMA rekey = '$secureKey';");
        await legacyDb.close();
        developer.log(
          'Successfully re-keyed database to hardware-backed key',
          name: 'LocalDatabaseService',
        );

        final recoveredDb = await openDatabase(
          path,
          password: secureKey,
          version: _dbVersion,
          onCreate: _onCreate,
          onUpgrade: _onUpgrade,
          onConfigure: (db) async {
            await db.execute('PRAGMA foreign_keys = ON');
          },
        );
        await _ensureAllRequiredColumns(recoveredDb);
        return recoveredDb;
      } catch (migrationErr) {
        developer.log(
          'Could not open or migrate the local database: $migrationErr',
          name: 'LocalDatabaseService',
          error: migrationErr,
        );
        throw StateError(
          'Local database recovery failed. Existing data was preserved.',
        );
      }
    }
  }

  Future<void> _safeExecute(Database db, String statement) async {
    try {
      await db.execute(statement);
    } catch (e) {
      final msg = e.toString().toLowerCase();
      if (msg.contains('duplicate column name') ||
          msg.contains('already exists')) {
        developer.log(
          'Notice: migration statement skipped ($e)',
          name: 'LocalDatabaseService',
        );
        return;
      }
      rethrow;
    }
  }

  Future<void> _ensureColumnExists(
    Database db,
    String table,
    String column,
    String definition,
  ) async {
    try {
      final columns = await db.rawQuery('PRAGMA table_info($table)');
      final hasColumn = columns.any(
        (col) => col['name']?.toString().toLowerCase() == column.toLowerCase(),
      );
      if (!hasColumn) {
        await db.execute('ALTER TABLE $table ADD COLUMN $column $definition');
      }
    } catch (e) {
      final msg = e.toString().toLowerCase();
      if (msg.contains('duplicate column name')) {
        return;
      }
      developer.log(
        'Error ensuring column $table.$column: $e',
        name: 'LocalDatabaseService',
      );
    }
  }

  Future<void> _ensureAllRequiredColumns(Database db) async {
    try {
      // 1. Ensure core v2 tables exist for upgraded installs
      await db.execute('''
        CREATE TABLE IF NOT EXISTS users (
          id TEXT PRIMARY KEY,
          name TEXT NOT NULL,
          phone TEXT NOT NULL,
          role TEXT NOT NULL,
          shop_id TEXT,
          sync_status INTEGER NOT NULL DEFAULT 1,
          updated_at INTEGER NOT NULL
        )
      ''');

      await db.execute('''
        CREATE TABLE IF NOT EXISTS households (
          id TEXT PRIMARY KEY,
          shop_id TEXT NOT NULL,
          family_name TEXT NOT NULL,
          phone TEXT,
          address TEXT,
          area TEXT,
          version INTEGER NOT NULL DEFAULT 1,
          seq INTEGER NOT NULL DEFAULT 0,
          sync_status INTEGER NOT NULL DEFAULT 1,
          created_at INTEGER NOT NULL DEFAULT 0,
          updated_at INTEGER NOT NULL DEFAULT 0,
          deleted_at INTEGER
        )
      ''');

      await db.execute('''
        CREATE TABLE IF NOT EXISTS garment_catalog (
          id TEXT PRIMARY KEY,
          shop_id TEXT NOT NULL,
          name TEXT NOT NULL,
          default_price_paise INTEGER NOT NULL DEFAULT 0,
          measurement_fields_json TEXT NOT NULL DEFAULT '[]',
          sample_image_path TEXT,
          version INTEGER NOT NULL DEFAULT 1,
          seq INTEGER NOT NULL DEFAULT 0,
          sync_status INTEGER NOT NULL DEFAULT 1,
          created_at INTEGER NOT NULL DEFAULT 0,
          updated_at INTEGER NOT NULL DEFAULT 0,
          deleted_at INTEGER
        )
      ''');

      await db.execute('''
        CREATE TABLE IF NOT EXISTS payments (
          id TEXT PRIMARY KEY,
          shop_id TEXT NOT NULL,
          order_id TEXT NOT NULL,
          kind TEXT NOT NULL DEFAULT 'payment',
          amount_paise INTEGER NOT NULL,
          method TEXT,
          paid_at TEXT NOT NULL,
          reverses_id TEXT,
          version INTEGER NOT NULL DEFAULT 1,
          seq INTEGER NOT NULL DEFAULT 0,
          sync_status INTEGER NOT NULL DEFAULT 1,
          created_at INTEGER NOT NULL DEFAULT 0,
          updated_at INTEGER NOT NULL DEFAULT 0
        )
      ''');

      await db.execute('''
        CREATE TABLE IF NOT EXISTS garments (
          id TEXT PRIMARY KEY,
          shop_id TEXT NOT NULL,
          order_id TEXT NOT NULL,
          tag_no INTEGER NOT NULL DEFAULT 0,
          garment_type TEXT NOT NULL DEFAULT '',
          due_date TEXT NOT NULL DEFAULT '',
          status TEXT NOT NULL DEFAULT 'pending',
          urgent INTEGER NOT NULL DEFAULT 0,
          price_paise INTEGER NOT NULL DEFAULT 0,
          lining_paise INTEGER NOT NULL DEFAULT 0,
          alteration_count INTEGER NOT NULL DEFAULT 0,
          has_sample INTEGER NOT NULL DEFAULT 0,
          sample_returned_at INTEGER,
          delivered_at INTEGER,
          notes TEXT,
          version INTEGER NOT NULL DEFAULT 1,
          seq INTEGER NOT NULL DEFAULT 0,
          sync_status INTEGER NOT NULL DEFAULT 1,
          created_at INTEGER NOT NULL DEFAULT 0,
          updated_at INTEGER NOT NULL DEFAULT 0,
          deleted_at INTEGER
        )
      ''');

      await db.execute('''
        CREATE TABLE IF NOT EXISTS garment_photos (
          id TEXT PRIMARY KEY,
          shop_id TEXT NOT NULL,
          garment_id TEXT NOT NULL,
          kind TEXT NOT NULL,
          storage_path TEXT NOT NULL,
          local_path TEXT,
          version INTEGER NOT NULL DEFAULT 1,
          seq INTEGER NOT NULL DEFAULT 0,
          sync_status INTEGER NOT NULL DEFAULT 1,
          created_at INTEGER NOT NULL DEFAULT 0,
          updated_at INTEGER NOT NULL DEFAULT 0,
          deleted_at INTEGER
        )
      ''');

      await db.execute('''
        CREATE TABLE IF NOT EXISTS mutation_outbox (
          id TEXT PRIMARY KEY,
          shop_id TEXT NOT NULL,
          entity_type TEXT NOT NULL,
          entity_id TEXT NOT NULL,
          operation TEXT NOT NULL,
          payload TEXT NOT NULL,
          base_version INTEGER NOT NULL DEFAULT 1,
          client_mutation_id TEXT NOT NULL UNIQUE,
          status TEXT NOT NULL DEFAULT 'pending',
          retry_count INTEGER NOT NULL DEFAULT 0,
          last_error TEXT,
          conflict_server_json TEXT,
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL
        )
      ''');

      // 2. Ensure v2 columns on customers
      await _ensureColumnExists(db, 'customers', 'shop_id', 'TEXT');
      await _ensureColumnExists(db, 'customers', 'household_id', 'TEXT');
      await _ensureColumnExists(db, 'customers', 'address', 'TEXT');
      await _ensureColumnExists(db, 'customers', 'notes', 'TEXT');
      await _ensureColumnExists(db, 'customers', 'version', 'INTEGER DEFAULT 1');
      await _ensureColumnExists(db, 'customers', 'seq', 'INTEGER DEFAULT 0');
      await _ensureColumnExists(db, 'customers', 'created_at', 'INTEGER DEFAULT 0');
      await _ensureColumnExists(db, 'customers', 'deleted_at', 'INTEGER');

      // 3. Ensure v2 columns on orders (including cancelled_at, order_number, total_paise)
      await _ensureColumnExists(db, 'orders', 'shop_id', 'TEXT');
      await _ensureColumnExists(db, 'orders', 'order_number', 'TEXT');
      await _ensureColumnExists(db, 'orders', 'tag_no', 'INTEGER');
      await _ensureColumnExists(db, 'orders', 'ordered_on', 'TEXT');
      await _ensureColumnExists(db, 'orders', 'total_paise', 'INTEGER DEFAULT 0');
      await _ensureColumnExists(db, 'orders', 'notes', 'TEXT');
      await _ensureColumnExists(db, 'orders', 'measurements_snapshot_json', 'TEXT');
      await _ensureColumnExists(db, 'orders', 'cancelled_at', 'INTEGER');
      await _ensureColumnExists(db, 'orders', 'cancel_resolution', 'TEXT');
      await _ensureColumnExists(db, 'orders', 'cancel_note', 'TEXT');
      await _ensureColumnExists(db, 'orders', 'version', 'INTEGER DEFAULT 1');
      await _ensureColumnExists(db, 'orders', 'seq', 'INTEGER DEFAULT 0');
      await _ensureColumnExists(db, 'orders', 'created_at', 'INTEGER DEFAULT 0');
      await _ensureColumnExists(db, 'orders', 'deleted_at', 'INTEGER');

      // 4. Ensure v2 columns on garments
      await _ensureColumnExists(db, 'garments', 'notes', 'TEXT');
      await _ensureColumnExists(db, 'garments', 'version', 'INTEGER DEFAULT 1');
      await _ensureColumnExists(db, 'garments', 'seq', 'INTEGER DEFAULT 0');
      await _ensureColumnExists(db, 'garments', 'created_at', 'INTEGER DEFAULT 0');
      await _ensureColumnExists(db, 'garments', 'deleted_at', 'INTEGER');

      // 5. Ensure v2 columns on measurements
      await _ensureColumnExists(db, 'measurements', 'shop_id', 'TEXT');
      await _ensureColumnExists(db, 'measurements', 'garment_type', 'TEXT');
      await _ensureColumnExists(db, 'measurements', 'taken_on', 'TEXT');
      await _ensureColumnExists(db, 'measurements', 'version', 'INTEGER DEFAULT 1');
      await _ensureColumnExists(db, 'measurements', 'seq', 'INTEGER DEFAULT 0');
      await _ensureColumnExists(db, 'measurements', 'created_at', 'INTEGER DEFAULT 0');
      await _ensureColumnExists(db, 'measurements', 'deleted_at', 'INTEGER');

      // 6. Ensure v2 columns on garment_photos
      await _ensureColumnExists(db, 'garment_photos', 'local_path', 'TEXT');
      await _ensureColumnExists(db, 'garment_photos', 'version', 'INTEGER DEFAULT 1');
      await _ensureColumnExists(db, 'garment_photos', 'seq', 'INTEGER DEFAULT 0');
      await _ensureColumnExists(db, 'garment_photos', 'created_at', 'INTEGER DEFAULT 0');
      await _ensureColumnExists(db, 'garment_photos', 'deleted_at', 'INTEGER');

      // 7. Ensure mutation_outbox schema columns
      await _ensureColumnExists(db, 'mutation_outbox', 'shop_id', 'TEXT');
      await _ensureColumnExists(db, 'mutation_outbox', 'entity_type', 'TEXT');
      await _ensureColumnExists(db, 'mutation_outbox', 'entity_id', 'TEXT');
      await _ensureColumnExists(db, 'mutation_outbox', 'operation', 'TEXT');
      await _ensureColumnExists(db, 'mutation_outbox', 'client_mutation_id', 'TEXT');
      await _ensureColumnExists(db, 'mutation_outbox', 'retry_count', 'INTEGER DEFAULT 0');
      await _ensureColumnExists(db, 'mutation_outbox', 'conflict_server_json', 'TEXT');
    } catch (e) {
      developer.log(
        'Warning: _ensureAllRequiredColumns encountered an error: $e',
        name: 'LocalDatabaseService',
        error: e,
      );
    }
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    developer.log(
      'Upgrading database from version $oldVersion to $newVersion...',
      name: 'LocalDatabaseService',
    );
    if (oldVersion < 5) {
      await _ensureColumnExists(db, 'orders', 'fabric_photo_url', 'TEXT');
    }
    if (oldVersion < 6) {
      await _ensureColumnExists(
        db,
        'expenses',
        'type',
        "TEXT DEFAULT 'expense'",
      );
    }
    if (oldVersion < 8) {
      await _ensureAllRequiredColumns(db);
    }
    for (int version = oldVersion + 1; version <= newVersion; version++) {
      final statements = upgradeTableStatements[version];
      if (statements != null) {
        for (final statement in statements) {
          await _safeExecute(db, statement);
        }
      }
    }
    developer.log(
      'Database upgraded successfully',
      name: 'LocalDatabaseService',
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    developer.log(
      'Creating local database tables...',
      name: 'LocalDatabaseService',
    );
    for (final statement in createTableStatements) {
      await db.execute(statement);
    }
    developer.log(
      'Database tables created successfully',
      name: 'LocalDatabaseService',
    );
  }

  static bool enforceRepositoryWritePath = false;

  static void _reportWritePathViolation(String operation, String table) {
    if (table != 'mutation_outbox' && table != 'shop_settings') {
      developer.log(
        '[WritePathInstrumentation] Direct $operation on table "$table" invoked outside repository write path.',
        name: 'LocalDatabaseService',
      );
      if (enforceRepositoryWritePath) {
        assert(
          false,
          'Direct write to "$table" outside repository write path is disallowed.',
        );
      }
    }
  }

  // ============== GENERIC CRUD HELPERS ==============
  Future<void> insertRecord(
    String table,
    Map<String, dynamic> data, {
    bool fromRepository = false,
  }) async {
    if (!fromRepository) _reportWritePathViolation('insert', table);
    if (kIsWeb) {
      await _initWebDb();
      final list = _webDb[table]!;
      final id = data['id'] ?? '';

      list.removeWhere((item) => item['id'] == id);
      list.add(Map<String, dynamic>.from(data));
      return;
    }
    final db = await database;
    try {
      await db!.insert(
        table,
        data,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (e) {
      final msg = e.toString().toLowerCase();
      if (msg.contains('no such column') ||
          msg.contains('has no column named')) {
        await _ensureAllRequiredColumns(db!);
        await db.insert(
          table,
          data,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        return;
      }
      rethrow;
    }
  }

  Future<void> updateRecord(
    String table,
    String id,
    Map<String, dynamic> data, {
    String idColumn = 'id',
    bool fromRepository = false,
  }) async {
    if (!fromRepository) _reportWritePathViolation('update', table);
    if (kIsWeb) {
      await _initWebDb();
      final list = _webDb[table]!;
      for (int i = 0; i < list.length; i++) {
        if (list[i][idColumn] == id) {
          final updated = Map<String, dynamic>.from(list[i]);
          updated.addAll(data);
          list[i] = updated;
          break;
        }
      }
      return;
    }
    final db = await database;
    try {
      await db!.update(table, data, where: '$idColumn = ?', whereArgs: [id]);
    } catch (e) {
      final msg = e.toString().toLowerCase();
      if (msg.contains('no such column') ||
          msg.contains('has no column named')) {
        await _ensureAllRequiredColumns(db!);
        await db.update(table, data, where: '$idColumn = ?', whereArgs: [id]);
        return;
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>?> getRecordById(
    String table,
    String id, {
    String idColumn = 'id',
  }) async {
    if (kIsWeb) {
      await _initWebDb();
      final list = _webDb[table]!;
      final match = list.where((item) => item[idColumn] == id);
      return match.isNotEmpty ? match.first : null;
    }
    final db = await database;
    final results = await db!.query(
      table,
      where: '$idColumn = ?',
      whereArgs: [id],
    );
    return results.isNotEmpty ? results.first : null;
  }

  Future<List<Map<String, dynamic>>> getRecords(
    String table, {
    String? where,
    List<Object?>? whereArgs,
    String? orderBy,
  }) async {
    if (kIsWeb) {
      await _initWebDb();
      final list = _webDb[table]!;
      var filtered = list.where((item) => item['sync_status'] != 2).toList();

      if (where != null && whereArgs != null && whereArgs.isNotEmpty) {
        if (where.contains('customer_id = ?')) {
          final customerId = whereArgs[0];
          filtered = filtered
              .where((item) => item['customer_id'] == customerId)
              .toList();
        } else if (where.contains('order_id = ?')) {
          final orderId = whereArgs[0];
          filtered = filtered
              .where((item) => item['order_id'] == orderId)
              .toList();
        }
      }
      return filtered;
    }
    final db = await database;
    final baseWhere = 'sync_status != 2';
    final resolvedWhere = where != null ? '$baseWhere AND ($where)' : baseWhere;
    try {
      return await db!.query(
        table,
        where: resolvedWhere,
        whereArgs: whereArgs,
        orderBy: orderBy,
      );
    } catch (e) {
      final msg = e.toString().toLowerCase();
      if (msg.contains('no such column')) {
        await _ensureAllRequiredColumns(db!);
        return await db.query(
          table,
          where: resolvedWhere,
          whereArgs: whereArgs,
          orderBy: orderBy,
        );
      }
      rethrow;
    }
  }

  Future<void> softDeleteRecord(
    String table,
    String id, {
    String idColumn = 'id',
  }) async {
    if (kIsWeb) {
      await _initWebDb();
      final list = _webDb[table]!;
      for (int i = 0; i < list.length; i++) {
        if (list[i][idColumn] == id) {
          final updated = Map<String, dynamic>.from(list[i]);
          updated['sync_status'] = 2;
          list[i] = updated;
          break;
        }
      }
      return;
    }
    final db = await database;
    await db!.update(
      table,
      {'sync_status': 2},
      where: '$idColumn = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteRecordPermanently(
    String table,
    String id, {
    String idColumn = 'id',
  }) async {
    if (kIsWeb) {
      await _initWebDb();
      _webDb[table]!.removeWhere((item) => item[idColumn] == id);
      return;
    }
    final db = await database;
    await db!.delete(table, where: '$idColumn = ?', whereArgs: [id]);
  }

  // ============== USER CRUD ==============
  Future<void> insertUser(Map<String, dynamic> user) =>
      insertRecord('users', user);
  Future<Map<String, dynamic>?> getUser(String id) =>
      getRecordById('users', id);
  Future<Map<String, dynamic>?> getUserByPhone(String phone) =>
      getRecordById('users', phone, idColumn: 'phone');

  // ============== CUSTOMER CRUD ==============
  Future<void> insertCustomer(Map<String, dynamic> customer) =>
      insertRecord('customers', customer);
  Future<List<Map<String, dynamic>>> getCustomers({String? shopId}) {
    if (shopId != null && shopId.isNotEmpty) {
      return getRecords(
        'customers',
        where: 'shop_id IS NULL OR shop_id = \'\' OR shop_id = ?',
        whereArgs: [shopId],
      );
    }
    return getRecords('customers');
  }

  Future<List<Map<String, dynamic>>> getAllCustomers({String? shopId}) =>
      getCustomers(shopId: shopId);
  Future<Map<String, dynamic>?> getCustomer(String id) =>
      getRecordById('customers', id);

  Future<void> updateSyncStatus(String table, String id, int status) async {
    if (kIsWeb) {
      await _initWebDb();
      final list = _webDb[table]!;
      for (int i = 0; i < list.length; i++) {
        if (list[i]['id'] == id) {
          final updated = Map<String, dynamic>.from(list[i]);
          updated['sync_status'] = status;
          list[i] = updated;
          break;
        }
      }
      return;
    }
    final db = await database;
    await db!.update(
      table,
      {'sync_status': status},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // ============== MEASUREMENT CRUD ==============
  Future<void> insertMeasurement(Map<String, dynamic> measurement) =>
      insertRecord('measurements', measurement);
  Future<List<Map<String, dynamic>>> getMeasurementsByCustomer(
    String customerId,
  ) => getRecords(
    'measurements',
    where: 'customer_id = ?',
    whereArgs: [customerId],
  );

  // ============== ORDER CRUD ==============
  Future<void> insertOrder(Map<String, dynamic> order) =>
      insertRecord('orders', order);

  Future<List<Map<String, dynamic>>> getAllOrders({String? shopId}) async {
    if (kIsWeb) {
      await _initWebDb();
      var orders = List<Map<String, dynamic>>.from(
        _webDb['orders']!.where((r) => r['sync_status'] != 2),
      );
      if (shopId != null && shopId.isNotEmpty) {
        orders = orders
            .where(
              (o) =>
                  o['shop_id'] == null ||
                  o['shop_id'].toString().isEmpty ||
                  o['shop_id'].toString() == shopId ||
                  o['delegated_to_shop_id']?.toString() == shopId,
            )
            .toList();
      }
      for (int i = 0; i < orders.length; i++) {
        final custId = orders[i]['customer_id'];
        final cust = _webDb['customers']?.firstWhere(
          (c) => c['id'] == custId,
          orElse: () => <String, dynamic>{},
        );
        if (cust != null && cust['phone'] != null) {
          final enriched = Map<String, dynamic>.from(orders[i]);
          enriched['phone'] = cust['phone'];
          orders[i] = enriched;
        }
      }
      return orders;
    }
    final db = await database;
    try {
      final String whereClause;
      final List<dynamic> whereArgs;
      if (shopId != null && shopId.isNotEmpty) {
        whereClause =
            'WHERE orders.deleted_at IS NULL AND orders.sync_status != 2 AND orders.shop_id = ?';
        whereArgs = [shopId];
      } else {
        whereClause =
            'WHERE orders.deleted_at IS NULL AND orders.sync_status != 2';
        whereArgs = [];
      }
      final results = await db!.rawQuery('''
        SELECT
          orders.*,
          customers.name AS customer_name,
          customers.phone AS customer_phone
        FROM orders
        LEFT JOIN customers ON orders.customer_id = customers.id
        $whereClause
        ORDER BY orders.ordered_on DESC, orders.created_at DESC
      ''', whereArgs);
      return results.map((row) {
        final map = Map<String, dynamic>.from(row);
        if (map['phone'] == null || (map['phone'] as String).isEmpty) {
          map['phone'] = map['customer_phone'] ?? '';
        }
        return map;
      }).toList();
    } catch (e) {
      return getRecords('orders', orderBy: 'ordered_on DESC, created_at DESC');
    }
  }

  Future<void> deleteOrder(String id) => deleteRecordPermanently('orders', id);

  // ============== EXPENSE & INCOME CRUD ==============
  Future<void> insertExpense(Map<String, dynamic> expense) =>
      insertRecord('expenses', expense);
  Future<List<Map<String, dynamic>>> getAllExpenses({String? shopId}) {
    if (shopId != null && shopId.isNotEmpty) {
      return getRecords(
        'expenses',
        where: 'shop_id IS NULL OR shop_id = \'\' OR shop_id = ?',
        whereArgs: [shopId],
        orderBy: 'date DESC',
      );
    }
    return getRecords('expenses', orderBy: 'date DESC');
  }

  Future<void> deleteExpense(String id) => softDeleteRecord('expenses', id);
  Future<void> insertIncome(Map<String, dynamic> income) {
    income['type'] = 'income';
    return insertRecord('expenses', income);
  }

  Future<void> deleteIncome(String id) => softDeleteRecord('expenses', id);

  // ============== REPAIR JOBS CRUD ==============
  Future<void> insertRepairJob(Map<String, dynamic> job) =>
      insertRecord('repair_jobs', job);
  Future<List<Map<String, dynamic>>> getAllRepairJobs({String? shopId}) {
    if (shopId != null && shopId.isNotEmpty) {
      return getRecords(
        'repair_jobs',
        where: 'shop_id IS NULL OR shop_id = \'\' OR shop_id = ?',
        whereArgs: [shopId],
        orderBy: 'created_date DESC',
      );
    }
    return getRecords('repair_jobs', orderBy: 'created_date DESC');
  }

  Future<void> deleteRepairJob(String id) =>
      softDeleteRecord('repair_jobs', id);

  // ============== LINING ITEMS CRUD ==============
  Future<void> insertLiningItem(Map<String, dynamic> item) =>
      insertRecord('lining_items', item);
  Future<List<Map<String, dynamic>>> getLiningItemsByOrder(String orderId) =>
      getRecords('lining_items', where: 'order_id = ?', whereArgs: [orderId]);
  Future<void> deleteLiningItem(String id) =>
      softDeleteRecord('lining_items', id);

  // ============== GALLERY ITEMS CRUD ==============
  Future<void> insertGalleryItem(Map<String, dynamic> item) =>
      insertRecord('gallery_items', item);
  Future<List<Map<String, dynamic>>> getAllGalleryItems({String? shopId}) {
    if (shopId != null && shopId.isNotEmpty) {
      return getRecords(
        'gallery_items',
        where: 'shop_id IS NULL OR shop_id = \'\' OR shop_id = ?',
        whereArgs: [shopId],
        orderBy: 'updated_at DESC',
      );
    }
    return getRecords('gallery_items', orderBy: 'updated_at DESC');
  }

  Future<void> deleteGalleryItem(String id) =>
      softDeleteRecord('gallery_items', id);

  // ============== INVENTORY CRUD ==============
  Future<List<Map<String, dynamic>>> getAllInventory({String? shopId}) {
    if (shopId != null && shopId.isNotEmpty) {
      return getRecords(
        'inventory',
        where: 'shop_id IS NULL OR shop_id = \'\' OR shop_id = ?',
        whereArgs: [shopId],
      );
    }
    return getRecords('inventory');
  }

  // ============== ORDER PAYMENTS CRUD ==============
  Future<void> insertPayment(Map<String, dynamic> payment) =>
      insertRecord('order_payments', payment);
  Future<List<Map<String, dynamic>>> getAllPayments({String? shopId}) async {
    if (kIsWeb) {
      await _initWebDb();
      var payments = List<Map<String, dynamic>>.from(
        _webDb['order_payments']!.where((r) => r['sync_status'] != 2),
      );
      if (shopId != null && shopId.isNotEmpty) {
        payments = payments
            .where(
              (p) =>
                  p['shop_id'] == null ||
                  p['shop_id'].toString().isEmpty ||
                  p['shop_id'].toString() == shopId,
            )
            .toList();
      }
      return payments;
    }
    final db = await database;
    try {
      if (shopId != null && shopId.isNotEmpty) {
        return await db!.query(
          'order_payments',
          where:
              'sync_status != 2 AND (shop_id IS NULL OR shop_id = \'\' OR shop_id = ?)',
          whereArgs: [shopId],
          orderBy: 'date DESC',
        );
      }
      return await db!.query(
        'order_payments',
        where: 'sync_status != 2',
        orderBy: 'date DESC',
      );
    } catch (_) {
      return getRecords('order_payments', orderBy: 'date DESC');
    }
  }

  Future<List<Map<String, dynamic>>> getPaymentsByOrder(String orderId) =>
      getRecords('order_payments', where: 'order_id = ?', whereArgs: [orderId]);
  Future<void> deletePayment(String id) =>
      deleteRecordPermanently('order_payments', id);

  /// Clears all local table data to guarantee complete isolation across tailor accounts
  Future<void> clearAllData() async {
    if (kIsWeb) {
      await _initWebDb();
      for (final key in _webDb.keys) {
        _webDb[key]?.clear();
      }
      return;
    }
    final db = await database;
    if (db == null) return;
    final tables = [
      'orders',
      'order_payments',
      'payments',
      'expenses',
      'customers',
      'households',
      'garment_catalog',
      'measurements',
      'inventory',
      'repair_jobs',
      'lining_items',
      'gallery_items',
      'users',
      'shop',
      'shop_settings',
      'garments',
      'garment_photos',
      'notifications',
      'mutation_outbox',
      'sync_lock',
    ];
    for (final table in tables) {
      try {
        await db.delete(table);
      } catch (_) {}
    }
  }

  // ============== SYNC HELPERS ==============
  Future<List<Map<String, dynamic>>> getUnsyncedRecords(String table) async {
    if (kIsWeb) {
      await _initWebDb();
      final list = _webDb[table]!;
      return list.where((item) => item['sync_status'] != 0).toList();
    }
    final db = await database;
    return await db!.query(table, where: 'sync_status != 0');
  }

  Future<void> updateRecordId(String table, String oldId, String newId) async {
    if (kIsWeb) {
      await _initWebDb();
      final list = _webDb[table]!;
      for (int i = 0; i < list.length; i++) {
        if (list[i]['id'] == oldId) {
          final updated = Map<String, dynamic>.from(list[i]);
          updated['id'] = newId;
          updated['sync_status'] = 0;
          list[i] = updated;
          break;
        }
      }
      if (table == 'orders') {
        if (_webDb['measurements'] != null) {
          for (final m in _webDb['measurements']!) {
            if (m['order_id'] == oldId) {
              m['order_id'] = newId;
            }
          }
        }
      } else if (table == 'customers') {
        if (_webDb['measurements'] != null) {
          for (final m in _webDb['measurements']!) {
            if (m['customer_id'] == oldId) {
              m['customer_id'] = newId;
            }
          }
        }
        if (_webDb['orders'] != null) {
          for (final o in _webDb['orders']!) {
            if (o['customer_id'] == oldId) {
              o['customer_id'] = newId;
            }
          }
        }
      }
      return;
    }
    final db = await database;
    await db!.transaction((txn) async {
      await txn.update(
        table,
        {'id': newId, 'sync_status': 0},
        where: 'id = ?',
        whereArgs: [oldId],
      );
      if (table == 'orders') {
        await txn.update(
          'measurements',
          {'order_id': newId},
          where: 'order_id = ?',
          whereArgs: [oldId],
        );
      } else if (table == 'customers') {
        await txn.update(
          'measurements',
          {'customer_id': newId},
          where: 'customer_id = ?',
          whereArgs: [oldId],
        );
        await txn.update(
          'orders',
          {'customer_id': newId},
          where: 'customer_id = ?',
          whereArgs: [oldId],
        );
      }
    });
  }

  // ---------------------------------------------------------
  // Mutation Outbox & Durable Sync Methods (Phase 2, 6.2)
  // ---------------------------------------------------------

  /// Atomically write an entity mutation and its durable outbox entry in one SQLite transaction
  Future<String> executeAtomicMutation({
    required String shopId,
    required String entityType,
    required String entityId,
    required String operation, // 'create', 'update', 'delete', 'payment'
    required Map<String, dynamic> entityData,
    required Map<String, dynamic> payload,
    int? baseVersion,
    String? clientMutationId,
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final mutationId =
        clientMutationId ?? 'mut_${nowMs}_${Random().nextInt(999999)}';

    final effectiveBaseVersion =
        baseVersion ?? (entityData['version'] as int?) ?? 1;

    final outboxData = {
      'id': mutationId,
      'shop_id': shopId,
      'entity_type': entityType,
      'entity_id': entityId,
      'operation': operation,
      'payload': json.encode(payload),
      'base_version': effectiveBaseVersion,
      'client_mutation_id': mutationId,
      'status': 'pending',
      'retry_count': 0,
      'last_error': null,
      'created_at': nowIso,
      'updated_at': nowIso,
      // Backward compatibility aliases
      'table_name': entityType,
      'record_id': entityId,
      'action': operation,
      'idempotency_key': mutationId,
      'attempts': 0,
      'max_attempts': 5,
      'next_retry': nowMs,
      'conflict_state': 'none',
    };

    if (kIsWeb) {
      await _initWebDb();
      _webDb.putIfAbsent(entityType, () => []);
      final list = _webDb[entityType]!;

      if (operation == 'delete') {
        for (final item in list) {
          if (item['id'] == entityId) {
            item['sync_status'] = 2;
            item['updated_at'] = nowMs;
          }
        }
      } else if (operation == 'update') {
        for (int i = 0; i < list.length; i++) {
          if (list[i]['id'] == entityId) {
            final updated = Map<String, dynamic>.from(list[i]);
            updated.addAll(entityData);
            updated['version'] = ((list[i]['version'] as int?) ?? 1) + 1;
            updated['sync_status'] = 1;
            updated['updated_at'] = nowMs;
            list[i] = updated;
            break;
          }
        }
      } else {
        list.removeWhere((item) => item['id'] == entityId);
        final toInsert = Map<String, dynamic>.from(entityData);
        toInsert['id'] = entityId;
        toInsert['shop_id'] = shopId;
        toInsert['version'] = toInsert['version'] ?? 1;
        toInsert['sync_status'] = 1;
        toInsert['updated_at'] = nowMs;
        list.add(toInsert);
      }

      _webDb.putIfAbsent('mutation_outbox', () => []);
      _webDb['mutation_outbox']!.add(outboxData);
      return mutationId;
    }

    final db = await database;
    if (db == null) throw StateError('Database not initialized');

    // Execute atomic SQLite transaction
    await db.transaction((txn) async {
      if (operation == 'delete') {
        await txn.update(
          entityType,
          {'sync_status': 2, 'updated_at': nowMs},
          where: 'id = ?',
          whereArgs: [entityId],
        );
      } else if (operation == 'update') {
        final currentVersion = (entityData['version'] as int?) ?? 1;
        final toUpdate = Map<String, dynamic>.from(entityData);
        toUpdate['version'] = currentVersion + 1;
        toUpdate['sync_status'] = 1;
        toUpdate['updated_at'] = nowMs;
        await txn.update(
          entityType,
          toUpdate,
          where: 'id = ?',
          whereArgs: [entityId],
        );
      } else if (operation == 'payment') {
        await txn.insert(
          'order_payments',
          entityData,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      } else {
        final toInsert = Map<String, dynamic>.from(entityData);
        toInsert['version'] = toInsert['version'] ?? 1;
        toInsert['sync_status'] = 1;
        toInsert['updated_at'] = nowMs;
        await txn.insert(
          entityType,
          toInsert,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      // Outbox row insert within the same atomic transaction
      await txn.insert(
        'mutation_outbox',
        outboxData,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });

    return mutationId;
  }

  /// Check whether an entity has any unresolved local mutations
  Future<bool> hasPendingMutation(String table, String recordId) async {
    if (kIsWeb) {
      return (_webDb['mutation_outbox'] ?? []).any(
        (m) =>
            ((m['table_name'] == table || m['entity_type'] == table) &&
                (m['record_id'] == recordId || m['entity_id'] == recordId)) &&
            (m['status'] == 'pending' ||
                m['status'] == 'processing' ||
                m['status'] == 'conflict' ||
                m['status'] == 'failed'),
      );
    }
    final db = await database;
    if (db == null) return false;
    final results = await db.query(
      'mutation_outbox',
      where:
          '(table_name = ? OR entity_type = ?) AND (record_id = ? OR entity_id = ?) AND status IN (?, ?, ?, ?)',
      whereArgs: [
        table,
        table,
        recordId,
        recordId,
        'pending',
        'processing',
        'conflict',
        'failed',
      ],
      limit: 1,
    );
    return results.isNotEmpty;
  }

  /// Recover in-flight mutations if app crashed or was killed during sync (restart-safe)
  Future<void> recoverInFlightMutations() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (kIsWeb) {
      final list = _webDb['mutation_outbox'] ?? [];
      for (final m in list) {
        if (m['status'] == 'processing') {
          m['status'] = 'pending';
          m['updated_at'] = now;
        }
      }
      return;
    }
    final db = await database;
    if (db != null) {
      await db.update(
        'mutation_outbox',
        {'status': 'pending', 'updated_at': now},
        where: 'status = ?',
        whereArgs: ['processing'],
      );
    }
  }

  /// Mark mutation as currently in-flight processing
  Future<void> markMutationProcessing(String mutationId) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (kIsWeb) {
      final list = _webDb['mutation_outbox'] ?? [];
      for (final m in list) {
        if (m['id'] == mutationId || m['client_mutation_id'] == mutationId) {
          m['status'] = 'processing';
          m['updated_at'] = now;
        }
      }
      return;
    }
    final db = await database;
    if (db != null) {
      await db.update(
        'mutation_outbox',
        {'status': 'processing', 'updated_at': now},
        where: 'id = ? OR client_mutation_id = ?',
        whereArgs: [mutationId, mutationId],
      );
    }
  }

  /// Enqueue an operation in the mutation outbox (legacy helper)
  Future<String> enqueueMutation({
    required String tableName,
    required String recordId,
    required String action,
    required Map<String, dynamic> payload,
    String? idempotencyKey,
    String? shopId,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final mutationId = 'mut_${Random().nextInt(99999999)}_$now';
    final effectiveIdemKey = idempotencyKey ?? 'idem_$mutationId';

    final data = {
      'id': mutationId,
      'shop_id': shopId ?? '',
      'entity_type': tableName,
      'entity_id': recordId,
      'operation': action,
      'payload': json.encode(payload),
      'base_version': 1,
      'client_mutation_id': effectiveIdemKey,
      'status': 'pending',
      'retry_count': 0,
      'last_error': null,
      'created_at': nowIso,
      'updated_at': nowIso,
      'table_name': tableName,
      'record_id': recordId,
      'action': action,
      'idempotency_key': effectiveIdemKey,
      'attempts': 0,
      'max_attempts': 5,
      'next_retry': now,
      'conflict_state': 'none',
    };

    if (kIsWeb) {
      _webDb.putIfAbsent('mutation_outbox', () => []);
      _webDb['mutation_outbox']!.add(data);
      return mutationId;
    }

    final db = await database;
    if (db != null) {
      await db.insert(
        'mutation_outbox',
        data,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    return mutationId;
  }

  /// Get pending mutations grouped by dependency order (Phase 2, 6.4)
  Future<List<Map<String, dynamic>>> getPendingMutations() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    List<Map<String, dynamic>> pending;

    if (kIsWeb) {
      pending = (_webDb['mutation_outbox'] ?? [])
          .where(
            (m) =>
                m['status'] == 'pending' &&
                ((m['next_retry'] as num?)?.toInt() ?? 0) <= now,
          )
          .toList();
    } else {
      final db = await database;
      if (db == null) return [];
      pending = await db.query(
        'mutation_outbox',
        where: 'status = ? AND (next_retry IS NULL OR next_retry <= ?)',
        whereArgs: ['pending', now],
        orderBy: 'created_at ASC',
      );
    }

    // Sort by dependency priority: customers -> inventory -> orders -> payments -> expenses
    int getPriority(Map<String, dynamic> m) {
      final type = (m['entity_type'] ?? m['table_name'] ?? '')
          .toString()
          .toLowerCase();
      final action = (m['operation'] ?? m['action'] ?? '')
          .toString()
          .toLowerCase();
      if (action == 'payment') return 4;
      if (type.contains('cust')) return 1;
      if (type.contains('inv')) return 2;
      if (type.contains('ord')) return 3;
      if (type.contains('pay')) return 4;
      if (type.contains('exp')) return 5;
      return 6;
    }

    final sorted = List<Map<String, dynamic>>.from(pending);
    sorted.sort((a, b) {
      final prioA = getPriority(a);
      final prioB = getPriority(b);
      if (prioA != prioB) return prioA.compareTo(prioB);
      final createdA = a['created_at']?.toString() ?? '';
      final createdB = b['created_at']?.toString() ?? '';
      return createdA.compareTo(createdB);
    });

    return sorted;
  }

  /// Mark mutation as completed successfully
  Future<void> markMutationSuccess(String mutationId) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    if (kIsWeb) {
      final list = _webDb['mutation_outbox'] ?? [];
      for (final m in list) {
        if (m['id'] == mutationId || m['client_mutation_id'] == mutationId) {
          m['status'] = 'synced';
          m['updated_at'] = nowIso;
        }
      }
      return;
    }
    final db = await database;
    if (db != null) {
      await db.update(
        'mutation_outbox',
        {'status': 'synced', 'updated_at': nowIso},
        where: 'id = ? OR client_mutation_id = ?',
        whereArgs: [mutationId, mutationId],
      );
    }
  }

  /// Mark mutation conflict (HTTP 409) preserving record for diagnosis and resolution
  Future<void> markMutationConflict(
    String mutationId,
    String error, {
    Map<String, dynamic>? serverData,
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    if (kIsWeb) {
      final list = _webDb['mutation_outbox'] ?? [];
      for (final m in list) {
        if (m['id'] == mutationId || m['client_mutation_id'] == mutationId) {
          m['status'] = 'conflict';
          m['conflict_state'] = 'conflict';
          m['last_error'] = error;
          m['updated_at'] = nowIso;
        }
      }
      return;
    }
    final db = await database;
    if (db != null) {
      await db.update(
        'mutation_outbox',
        {
          'status': 'conflict',
          'conflict_state': 'conflict',
          'last_error': error,
          'updated_at': nowIso,
        },
        where: 'id = ? OR client_mutation_id = ?',
        whereArgs: [mutationId, mutationId],
      );
    }
  }

  /// Mark mutation failure with exponential backoff and terminal state tracking
  Future<void> markMutationFailure(
    String mutationId,
    String error, {
    bool conflict = false,
    bool terminal = false,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final nowIso = DateTime.now().toUtc().toIso8601String();
    if (kIsWeb) {
      final list = _webDb['mutation_outbox'] ?? [];
      for (final m in list) {
        if (m['id'] == mutationId || m['client_mutation_id'] == mutationId) {
          final attempts =
              ((m['attempts'] as int?) ?? (m['retry_count'] as int?) ?? 0) + 1;
          final maxAttempts = (m['max_attempts'] as int?) ?? 5;
          final isTerminal = terminal || attempts >= maxAttempts;
          // Exponential backoff with jitter (Phase 2, 6.4)
          final delaySec = min(
            pow(2, attempts).toInt() * 3 + Random().nextInt(3),
            3600,
          );
          m['attempts'] = attempts;
          m['retry_count'] = attempts;
          m['last_error'] = error;
          m['conflict_state'] = conflict
              ? 'conflict'
              : (m['conflict_state'] ?? 'none');
          m['status'] = conflict
              ? 'conflict'
              : (isTerminal ? 'failed' : 'pending');
          m['next_retry'] = now + (delaySec * 1000);
          m['updated_at'] = nowIso;
        }
      }
      return;
    }

    final db = await database;
    if (db == null) return;

    final records = await db.query(
      'mutation_outbox',
      where: 'id = ? OR client_mutation_id = ?',
      whereArgs: [mutationId, mutationId],
    );
    if (records.isEmpty) return;

    final record = records.first;
    final attempts =
        ((record['attempts'] as int?) ?? (record['retry_count'] as int?) ?? 0) +
        1;
    final maxAttempts = (record['max_attempts'] as int?) ?? 5;
    final isTerminal = terminal || attempts >= maxAttempts;
    final delaySec = min(
      pow(2, attempts).toInt() * 3 + Random().nextInt(3),
      3600,
    );

    await db.update(
      'mutation_outbox',
      {
        'attempts': attempts,
        'retry_count': attempts,
        'last_error': error,
        'conflict_state': conflict
            ? 'conflict'
            : (record['conflict_state'] ?? 'none'),
        'status': conflict ? 'conflict' : (isTerminal ? 'failed' : 'pending'),
        'next_retry': now + (delaySec * 1000),
        'updated_at': nowIso,
      },
      where: 'id = ? OR client_mutation_id = ?',
      whereArgs: [mutationId, mutationId],
    );
  }

  /// Get failed or conflicted mutations for sync screen diagnostics
  Future<List<Map<String, dynamic>>> getFailedMutations() async {
    if (kIsWeb) {
      return (_webDb['mutation_outbox'] ?? [])
          .where(
            (m) => m['status'] == 'failed' || m['conflict_state'] == 'conflict',
          )
          .toList();
    }
    final db = await database;
    if (db == null) return [];
    return await db.query(
      'mutation_outbox',
      where: 'status = ? OR conflict_state = ?',
      whereArgs: ['failed', 'conflict'],
      orderBy: 'updated_at DESC',
    );
  }
}
