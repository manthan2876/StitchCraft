import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'dart:developer' as developer;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stitchcraft/core/services/auth_service.dart';
import 'package:stitchcraft/core/services/local_db_service.dart';
import 'package:stitchcraft/core/services/database_service.dart';

class OrderRepository {
  final _authService = AuthService();
  final _localDb = LocalDatabaseService();

  Future<List<Map<String, dynamic>>> getOrders({String? status}) async {
    try {
      final token = await _authService.getToken();
      if (token != null) {
        final uri = Uri.parse('${AuthService.baseUrl}/orders').replace(
          queryParameters: {
            if (status != null && status != 'all') 'status': status,
          },
        );
        final response = await http.get(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ).timeout(const Duration(seconds: 10));

        if (response.statusCode == 200) {
          final decoded = json.decode(response.body);
          final dataMap = decoded is Map<String, dynamic>
              ? decoded['data'] as Map<String, dynamic>?
              : null;
          final list = dataMap != null ? dataMap['orders'] : decoded;
          if (list is List) {
            return list.cast<Map<String, dynamic>>();
          }
        }
      }
    } catch (e) {
      developer.log('OrderRepository.getOrders server note: $e', name: 'OrderRepository');
    }

    // Fallback to local SQLite cache
    final localOrders = await _localDb.getAllOrders();
    if (status != null && status != 'all') {
      return localOrders.where((o) => (o['status']?.toString().toLowerCase()) == status.toLowerCase()).toList();
    }
    return localOrders;
  }

  Future<Map<String, dynamic>?> getOrderById(String orderId) async {
    try {
      final token = await _authService.getToken();
      if (token != null) {
        final response = await http.get(
          Uri.parse('${AuthService.baseUrl}/orders/$orderId'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ).timeout(const Duration(seconds: 8));

        if (response.statusCode == 200) {
          final decoded = json.decode(response.body) as Map<String, dynamic>;
          return (decoded['data'] ?? decoded) as Map<String, dynamic>;
        }
      }
    } catch (e) {
      developer.log('OrderRepository.getOrderById server note: $e', name: 'OrderRepository');
    }

    // Fallback to local record
    return await _localDb.getRecordById('orders', orderId);
  }

  /// Create order with durable local outbox write (Phase 2, 6.1 & 6.2)
  Future<String> createOrder(Map<String, dynamic> orderData) async {
    final prefs = await SharedPreferences.getInstance();
    final shopId = prefs.getString('shopId') ?? orderData['shop_id']?.toString() ?? '';
    final orderId = orderData['id']?.toString() ?? 'ord_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(999999)}';
    final now = DateTime.now().millisecondsSinceEpoch;

    final entityData = Map<String, dynamic>.from(orderData);
    entityData['id'] = orderId;
    entityData['shop_id'] = shopId;
    entityData['version'] = 1;
    entityData['sync_status'] = 1;
    entityData['updated_at'] = now;

    final payload = Map<String, dynamic>.from(orderData);
    payload['id'] = orderId;
    payload['shopId'] = shopId;
    payload['idempotencyKey'] = 'order_$orderId';

    final mutationId = await _localDb.executeAtomicMutation(
      shopId: shopId,
      entityType: 'orders',
      entityId: orderId,
      operation: 'create',
      entityData: entityData,
      payload: payload,
      clientMutationId: 'order_$orderId',
    );

    DatabaseService.orderSignal.add(null);

    // Opportunistic push if online
    final token = await _authService.getToken();
    if (token != null && token.isNotEmpty) {
      try {
        final response = await http.post(
          Uri.parse('${AuthService.baseUrl}/orders'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
            'Idempotency-Key': 'order_$orderId',
          },
          body: json.encode(payload),
        ).timeout(const Duration(seconds: 8));

        if (response.statusCode == 200 || response.statusCode == 201) {
          await _localDb.markMutationSuccess(mutationId);
          await _localDb.updateSyncStatus('orders', orderId, 0);
        }
      } catch (e) {
        developer.log('Order create offline, queued in outbox: $e', name: 'OrderRepository');
      }
    }

    return orderId;
  }

  /// Update order with optimistic concurrency versioning (Phase 2, 6.3)
  Future<void> updateOrder(
    String orderId,
    Map<String, dynamic> updates, {
    int? baseVersion,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final shopId = prefs.getString('shopId') ?? '';
    final existing = await _localDb.getRecordById('orders', orderId);
    final currentVersion = baseVersion ?? (existing?['version'] as int?) ?? 1;

    final entityData = Map<String, dynamic>.from(existing ?? {});
    entityData.addAll(updates);
    entityData['id'] = orderId;
    entityData['version'] = currentVersion + 1;
    entityData['updated_at'] = DateTime.now().millisecondsSinceEpoch;

    final payload = Map<String, dynamic>.from(updates);
    payload['base_version'] = currentVersion;
    payload['shopId'] = shopId;
    final idemKey = 'mut_ord_upd_${orderId}_${DateTime.now().millisecondsSinceEpoch}';
    payload['clientMutationId'] = idemKey;

    final mutationId = await _localDb.executeAtomicMutation(
      shopId: shopId,
      entityType: 'orders',
      entityId: orderId,
      operation: 'update',
      entityData: entityData,
      payload: payload,
      baseVersion: currentVersion,
      clientMutationId: idemKey,
    );

    DatabaseService.orderSignal.add(null);

    // Opportunistic push
    final token = await _authService.getToken();
    if (token != null && token.isNotEmpty) {
      try {
        final patchBody = <String, dynamic>{
          'version': currentVersion,
          if (updates['customerId'] != null) 'customerId': updates['customerId'],
          if (updates['totalPaise'] != null) 'totalPaise': updates['totalPaise'],
          if (updates.containsKey('notes')) 'notes': updates['notes'],
        };
        final response = await http.patch(
          Uri.parse('${AuthService.baseUrl}/orders/$orderId'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
            'Idempotency-Key': idemKey,
          },
          body: json.encode(patchBody),
        ).timeout(const Duration(seconds: 8));

        if (response.statusCode == 200) {
          await _localDb.markMutationSuccess(mutationId);
          await _localDb.updateSyncStatus('orders', orderId, 0);
        } else if (response.statusCode == 409) {
          await _localDb.markMutationConflict(mutationId, 'Conflict: concurrent modification');
        }
      } catch (e) {
        developer.log('Order update offline, queued in outbox: $e', name: 'OrderRepository');
      }
    }
  }

  /// Update order status across all garments in the order (matches /v1 architecture).
  Future<Map<String, dynamic>> updateOrderStatus(
    String orderId,
    String newStatus, {
    int? baseVersion,
    bool allowCredit = false,
    String? creditReason,
  }) async {
    final normalizedStatus = newStatus.toLowerCase() == 'incoming' ||
            newStatus.toLowerCase() == 'measuring' ||
            newStatus.toLowerCase() == 'cutting' ||
            newStatus.toLowerCase() == 'checking'
        ? 'pending'
        : newStatus.toLowerCase();

    final prefs = await SharedPreferences.getInstance();
    final shopId = prefs.getString('shopId') ?? '';
    final existing = await _localDb.getRecordById('orders', orderId);
    final currentVersion = baseVersion ?? (existing?['version'] as int?) ?? 1;

    final entityData = Map<String, dynamic>.from(existing ?? {});
    entityData['status'] = normalizedStatus;
    entityData['id'] = orderId;
    entityData['version'] = currentVersion + 1;
    entityData['updated_at'] = DateTime.now().millisecondsSinceEpoch;

    final updates = <String, dynamic>{
      'status': normalizedStatus,
      if (allowCredit) 'allowCredit': true,
      if (creditReason != null && creditReason.isNotEmpty) 'creditReason': creditReason,
    };

    // Persist locally first
    await _localDb.executeAtomicMutation(
      shopId: shopId,
      entityType: 'orders',
      entityId: orderId,
      operation: 'update',
      entityData: entityData,
      payload: {...updates, 'base_version': currentVersion, 'shopId': shopId},
      baseVersion: currentVersion,
      clientMutationId: 'mut_ord_status_${orderId}_${DateTime.now().millisecondsSinceEpoch}',
    );
    DatabaseService.orderSignal.add(null);

    // Push status to every garment in the order via /v1/garments/:id
    final token = await _authService.getToken();
    if (token != null && token.isNotEmpty) {
      try {
        final detail = await getOrderById(orderId);
        final garments = detail?['garments'];
        if (garments is List && garments.isNotEmpty) {
          for (final g in garments) {
            if (g is Map && g['id'] != null) {
              await http.patch(
                Uri.parse('${AuthService.baseUrl}/garments/${g['id']}'),
                headers: {
                  'Content-Type': 'application/json',
                  'Authorization': 'Bearer $token',
                },
                body: json.encode({
                  'status': normalizedStatus,
                  'version': (g['version'] as num?)?.toInt() ?? 1,
                }),
              ).timeout(const Duration(seconds: 8));
            }
          }
          await _localDb.updateSyncStatus('orders', orderId, 0);
        }
      } catch (e) {
        developer.log('Status update sync note: $e', name: 'OrderRepository');
      }
    }

    final updated = await _localDb.getRecordById('orders', orderId);
    return updated ?? {'id': orderId, 'status': normalizedStatus};
  }

  /// Update delivery deadline across all garments in the order (YYYY-MM-DD).
  Future<void> updateOrderDueDate(String orderId, DateTime dueDate) async {
    final token = await _authService.getToken();
    if (token == null || token.isEmpty) return;
    final dateStr =
        '${dueDate.year.toString().padLeft(4, '0')}-${dueDate.month.toString().padLeft(2, '0')}-${dueDate.day.toString().padLeft(2, '0')}';

    final detail = await getOrderById(orderId);
    final garments = detail?['garments'];
    if (garments is! List) return;

    for (final g in garments) {
      if (g is Map && g['id'] != null) {
        await http.patch(
          Uri.parse('${AuthService.baseUrl}/garments/${g['id']}'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: json.encode({
            'dueDate': dateStr,
            'version': (g['version'] as num?)?.toInt() ?? 1,
          }),
        ).timeout(const Duration(seconds: 8));
      }
    }
  }

  /// Revoke active public invoice share link for an order.
  Future<bool> revokeShareLink(String orderId) async {
    final token = await _authService.getToken();
    if (token == null || token.isEmpty) return false;
    final response = await http.delete(
      Uri.parse('${AuthService.baseUrl}/orders/$orderId/share-link'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
    ).timeout(const Duration(seconds: 8));
    return response.statusCode == 200 || response.statusCode == 204;
  }

  /// Upsert the single combined 'profile' measurement record for a customer.
  Future<void> upsertCustomerProfileMeasurement(
    String customerId,
    Map<String, dynamic> values,
  ) async {
    final token = await _authService.getToken();
    if (token == null || token.isEmpty) return;
    final cleaned = <String, dynamic>{};
    values.forEach((k, v) {
      if (v != null && v.toString().trim().isNotEmpty) {
        cleaned[k] = v;
      }
    });
    if (cleaned.isEmpty) return;

    final listRes = await http.get(
      Uri.parse('${AuthService.baseUrl}/customers/$customerId/measurements'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
    ).timeout(const Duration(seconds: 8));

    Map<String, dynamic>? existingProfile;
    if (listRes.statusCode == 200) {
      final decoded = json.decode(listRes.body);
      final data = decoded is Map ? (decoded['data'] ?? decoded) : null;
      final list = data is Map ? data['measurements'] : null;
      if (list is List) {
        for (final row in list) {
          if (row is Map && row['garment_type']?.toString().toLowerCase() == 'profile') {
            existingProfile = Map<String, dynamic>.from(row);
            break;
          }
        }
      }
    }

    final todayStr = DateTime.now().toIso8601String().substring(0, 10);
    if (existingProfile != null && existingProfile['id'] != null) {
      final merged = <String, dynamic>{};
      if (existingProfile['values'] is Map) {
        merged.addAll(Map<String, dynamic>.from(existingProfile['values'] as Map));
      }
      merged.addAll(cleaned);
      await http.patch(
        Uri.parse('${AuthService.baseUrl}/measurements/${existingProfile['id']}'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: json.encode({
          'garmentType': 'profile',
          'values': merged,
          'takenOn': todayStr,
          'version': (existingProfile['version'] as num?)?.toInt() ?? 1,
        }),
      ).timeout(const Duration(seconds: 8));
    } else {
      await http.post(
        Uri.parse('${AuthService.baseUrl}/customers/$customerId/measurements'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: json.encode({
          'garmentType': 'profile',
          'values': cleaned,
          'takenOn': todayStr,
        }),
      ).timeout(const Duration(seconds: 8));
    }
  }

  /// Record order payment atomically into order_payments & mutation outbox
  Future<void> recordPayment(
    String orderId,
    double amount,
    String method, {
    String? clientMutationId,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final shopId = prefs.getString('shopId') ?? '';
    final normalizedMethod = method.toLowerCase() == 'online' || method.toLowerCase() == 'upi'
        ? 'UPI'
        : (method.toLowerCase() == 'cash' ? 'Cash' : method);

    final now = DateTime.now().millisecondsSinceEpoch;
    final idemKey = clientMutationId ?? 'pay_${orderId}_$now';

    final amountPaise = (amount * 100).round();
    final v1Method = normalizedMethod.toLowerCase();
    final paymentPayload = {
      'kind': 'payment',
      'amountPaise': amountPaise,
      'method': v1Method,
    };

    final paymentEntity = {
      'id': 'pay_loc_$now',
      'order_id': orderId,
      'amount': amount,
      'payment_method': normalizedMethod,
      'date': now,
      'shop_id': shopId,
      'sync_status': 1,
      'updated_at': now,
    };

    // Atomic transaction: record payment and outbox row
    final mutationId = await _localDb.executeAtomicMutation(
      shopId: shopId,
      entityType: 'orders',
      entityId: orderId,
      operation: 'payment',
      entityData: paymentEntity,
      payload: paymentPayload,
      clientMutationId: idemKey,
    );

    // Update advance_amount on local order
    final existingOrder = await _localDb.getRecordById('orders', orderId);
    if (existingOrder != null) {
      final currentPaid = (existingOrder['advance_amount'] as num?)?.toDouble() ?? 0.0;
      await _localDb.updateRecord(
        'orders',
        orderId,
        {'advance_amount': currentPaid + amount, 'updated_at': now},
        fromRepository: true,
      );
    }

    DatabaseService.orderSignal.add(null);

    // Opportunistic push
    final token = await _authService.getToken();
    if (token != null && token.isNotEmpty) {
      try {
        final v1PaymentBody = {
          'kind': 'payment',
          'amountPaise': (amount * 100).round(),
          'method': normalizedMethod.toLowerCase(),
        };
        final response = await http.post(
          Uri.parse('${AuthService.baseUrl}/orders/$orderId/payments'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
            'Idempotency-Key': idemKey,
          },
          body: json.encode(v1PaymentBody),
        ).timeout(const Duration(seconds: 8));

        if (response.statusCode == 200 || response.statusCode == 201) {
          await _localDb.markMutationSuccess(mutationId);
          await _localDb.updateSyncStatus('order_payments', paymentEntity['id'] as String, 0);
        } else if (response.statusCode == 409) {
          await _localDb.markMutationConflict(mutationId, 'Payment conflict: duplicate transaction');
        }
      } catch (e) {
        developer.log('Payment offline, queued in outbox: $e', name: 'OrderRepository');
      }
    }
  }

  Future<void> addOrderNote(String orderId, String noteText) async {
    final trimmed = noteText.trim();
    if (trimmed.isEmpty) return;

    final prefs = await SharedPreferences.getInstance();
    final shopId = prefs.getString('shopId') ?? '';
    final existing = await _localDb.getRecordById('orders', orderId);
    final version = (existing?['version'] as int?) ?? 1;
    final existingNotes = existing?['notes']?.toString() ?? '';
    final combinedNotes =
        existingNotes.isEmpty ? trimmed : '$existingNotes\n$trimmed';
    final now = DateTime.now().millisecondsSinceEpoch;

    final entityData = Map<String, dynamic>.from(existing ?? {'id': orderId});
    entityData['id'] = orderId;
    entityData['notes'] = combinedNotes;
    entityData['version'] = version + 1;
    entityData['sync_status'] = 1;
    entityData['updated_at'] = now;

    final mutationId = await _localDb.executeAtomicMutation(
      shopId: shopId,
      entityType: 'orders',
      entityId: orderId,
      operation: 'update',
      entityData: entityData,
      payload: {'notes': combinedNotes},
      baseVersion: version,
      clientMutationId: 'mut_note_${orderId}_$now',
    );
    DatabaseService.orderSignal.add(null);

    final token = await _authService.getToken();
    if (token == null || token.isEmpty) return;

    try {
      final response = await http.patch(
        Uri.parse('${AuthService.baseUrl}/orders/$orderId'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: json.encode({'notes': combinedNotes, 'version': version}),
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200 || response.statusCode == 201) {
        await _localDb.markMutationSuccess(mutationId);
        await _localDb.updateSyncStatus('orders', orderId, 0);
      } else if (response.statusCode == 409) {
        await _localDb.markMutationConflict(mutationId, 'Order note version conflict');
      }
    } catch (e) {
      developer.log('Order note offline, queued in outbox: $e', name: 'OrderRepository');
    }
  }
}
