import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:stitchcraft/core/config/app_env.dart';
import 'package:stitchcraft/core/theme/app_theme.dart';
import 'package:stitchcraft/core/widgets/neo_card.dart';
import 'package:stitchcraft/core/services/auth_service.dart';
import 'package:stitchcraft/core/services/database_service.dart';
import 'package:stitchcraft/core/services/local_db_service.dart';
import 'package:stitchcraft/core/repositories/order_repository.dart';
import 'package:stitchcraft/core/utils/currency_utils.dart';
import 'package:stitchcraft/core/widgets/state_views.dart';
import 'package:stitchcraft/core/widgets/record_payment_sheet.dart';
import 'package:stitchcraft/core/services/notification_service.dart';
import 'package:stitchcraft/core/services/whatsapp_service.dart';
import 'package:http/http.dart' as http;
import 'dart:developer' as developer;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _InventoryChargeItem {
  final String itemName;
  final double quantity;
  final String unit;
  final double rate;
  final double totalCharge;

  _InventoryChargeItem({
    required this.itemName,
    required this.quantity,
    required this.unit,
    required this.rate,
    required this.totalCharge,
  });
}

class OrderDetailsScreen extends StatefulWidget {
  const OrderDetailsScreen({super.key});

  @override
  State<OrderDetailsScreen> createState() => _OrderDetailsScreenState();
}

class _OrderDetailsScreenState extends State<OrderDetailsScreen> {
  final _authService = AuthService();
  final _localDb = LocalDatabaseService();
  bool _isLoading = false;
  Map<String, dynamic>? _order;
  final _noteController = TextEditingController();
  String? _resolvedMaapUrl;
  String? _resolvedFabricUrl;
  String? _currentShopId;

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _resolveUrls() async {
    if (_order == null) return;
    final maapPath = _order!['maapImageUrl'] as String?;
    final fabricPath = _order!['fabricImageUrl'] as String?;
    final token = await _authService.getToken();
    if (token == null) return;

    if (maapPath != null && maapPath.isNotEmpty) {
      try {
        final encodedPath = Uri.encodeComponent(maapPath);
        final response = await http.get(
          Uri.parse(
            '${AuthService.baseUrl}/upload/view-url/maap-images/$encodedPath',
          ),
          headers: {'Authorization': 'Bearer $token'},
        );
        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          setState(() {
            _resolvedMaapUrl = data['signedUrl'] as String?;
          });
        }
      } catch (e) {
        developer.log("Error loading maap view url: $e");
      }
    }

    if (fabricPath != null && fabricPath.isNotEmpty) {
      try {
        final encodedPath = Uri.encodeComponent(fabricPath);
        final response = await http.get(
          Uri.parse(
            '${AuthService.baseUrl}/upload/view-url/maap-images/$encodedPath',
          ),
          headers: {'Authorization': 'Bearer $token'},
        );
        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          setState(() {
            _resolvedFabricUrl = data['signedUrl'] as String?;
          });
        }
      } catch (e) {
        developer.log("Error loading fabric view url: $e");
      }
    }
  }

  // Status options matching /v1 Order/Garment stages
  final List<String> _statuses = [
    'Pending',
    'Stitching',
    'Ready',
    'Delivered',
    'Cancelled',
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_order == null) {
      final orderId = ModalRoute.of(context)!.settings.arguments as String;
      _loadOrderDetails(orderId);
    }
  }

  Future<void> _loadOrderDetails(String orderId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _currentShopId = prefs.getString('shopId');
    } catch (_) {}

    // 1. Try loading from local database first for instant load
    try {
      final localOrder = await _localDb.getRecordById('orders', orderId);
      if (localOrder != null) {
        final liningItems = await _localDb.getLiningItemsByOrder(orderId);
        if (mounted) {
          setState(() {
            _order = _mapSqliteOrderToBackend(
              localOrder,
              liningItems: liningItems,
            );
          });
        }
      }
    } catch (e) {
      developer.log("Error loading local order details: $e");
    }

    setState(() => _isLoading = _order == null);
    try {
      final token = await _authService.getToken();
      final response = await http.get(
        Uri.parse('${AuthService.baseUrl}/orders/$orderId'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 8));

      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        final payload = decoded is Map<String, dynamic>
            ? (decoded['data'] is Map<String, dynamic>
                ? decoded['data'] as Map<String, dynamic>
                : decoded)
            : <String, dynamic>{};
        if (payload['order'] is Map<String, dynamic>) {
          final orderObj = Map<String, dynamic>.from(payload['order'] as Map);
          final garments = (payload['garments'] is List)
              ? (payload['garments'] as List)
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList()
              : <Map<String, dynamic>>[];
          final payments = (payload['payments'] is List)
              ? (payload['payments'] as List)
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList()
              : <Map<String, dynamic>>[];
          final photos = (payload['photos'] is List)
              ? (payload['photos'] as List)
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList()
              : <Map<String, dynamic>>[];
          final primary = garments.isNotEmpty ? garments.first : null;
          final rawStatus = (primary?['status'] ?? orderObj['status'] ?? 'pending').toString();
          final displayStatus = rawStatus.isNotEmpty
              ? '${rawStatus[0].toUpperCase()}${rawStatus.substring(1).toLowerCase()}'
              : 'Pending';
          final totalPaise = (orderObj['total_paise'] as num?)?.toDouble() ?? 0.0;
          final balancePaise = (payload['balancePaise'] as num?)?.toDouble() ?? totalPaise;
          final paidPaise = (totalPaise - balancePaise).clamp(0.0, totalPaise);
          final resolvedTag = orderObj['tag_no'] ?? orderObj['tagNo'] ?? primary?['tag_no'];
          final orderIdStr = (orderObj['id'] ?? orderId).toString();
          final primaryPhoto = photos.firstWhere(
            (p) => (p['signedUrl'] ?? p['storage_path'] ?? '').toString().isNotEmpty,
            orElse: () => <String, dynamic>{},
          );
          final hasSample = primary?['has_sample'] == true || primaryPhoto.isNotEmpty;
          final measurementsSnapshot = orderObj['measurements_snapshot'] ?? orderObj['measurementsSnapshot'];
          final rawNotesVal = orderObj['notes'];
          final List<Map<String, dynamic>> normalizedNotes = rawNotesVal is List
              ? rawNotesVal
                  .map((n) => n is Map
                      ? Map<String, dynamic>.from(n)
                      : <String, dynamic>{'text': n.toString()})
                  .toList()
              : (rawNotesVal is String && rawNotesVal.trim().isNotEmpty
                  ? rawNotesVal
                      .split('\n')
                      .where((line) => line.trim().isNotEmpty)
                      .map((line) => <String, dynamic>{
                            'text': line.trim(),
                            'date': (orderObj['updated_at'] ?? orderObj['created_at'])?.toString(),
                          })
                      .toList()
                  : <Map<String, dynamic>>[]);

          final resolvedGarmentType = garments.length > 1
              ? garments.map((g) => (g['garment_type'] ?? 'Garment').toString()).join(', ')
              : (primary?['garment_type'] ?? 'Garment').toString();
          final totalLiningPaise = garments.fold<double>(
            0.0,
            (sum, g) => sum + ((g['lining_paise'] as num?)?.toDouble() ?? 0.0),
          );

          // Fetch customer name/phone if not already included in /v1/orders/:id
          String resolvedCustName = 'Customer';
          String resolvedCustPhone = '';
          final custId = (orderObj['customer_id'] ?? '').toString();
          if (custId.isNotEmpty) {
            try {
              final cRes = await http.get(
                Uri.parse('${AuthService.baseUrl}/customers/$custId'),
                headers: {
                  'Content-Type': 'application/json',
                  'Authorization': 'Bearer $token',
                },
              ).timeout(const Duration(seconds: 6));
              if (cRes.statusCode == 200) {
                final cDec = json.decode(cRes.body);
                final cObj = (cDec is Map && cDec['data'] is Map && cDec['data']['customer'] is Map)
                    ? cDec['data']['customer'] as Map
                    : null;
                if (cObj != null) {
                  resolvedCustName = (cObj['name'] ?? 'Customer').toString();
                  resolvedCustPhone = (cObj['phone'] ?? '').toString();
                }
              }
            } catch (_) {}
          }

          setState(() {
            _order = {
              ...orderObj,
              'notes': normalizedNotes,
              '_id': orderIdStr,
              'id': orderIdStr,
              'tagNo': resolvedTag,
              'orderId': resolvedTag != null ? '#$resolvedTag' : 'ORD-${orderIdStr.substring(0, orderIdStr.length < 6 ? orderIdStr.length : 6).toUpperCase()}',
              'customerName': resolvedCustName,
              'customerPhone': resolvedCustPhone,
              'status': displayStatus,
              'apparelType': resolvedGarmentType,
              'garmentType': resolvedGarmentType,
              'fabric': (primary?['notes'] ?? '').toString(),
              'needsAster': totalLiningPaise > 0,
              'liningAmount': totalLiningPaise / 100.0,
              'deliveryDate': (primary?['due_date'] ?? orderObj['ordered_on'])?.toString(),
              'price': totalPaise / 100.0,
              'totalPaise': totalPaise.round(),
              'balancePaise': balancePaise.round(),
              'hasActiveShareLink': payload['hasActiveShareLink'] == true,
              'measurementType': hasSample ? 'Maap' : 'Measurements',
              'measurements': measurementsSnapshot is Map
                  ? (measurementsSnapshot['values'] is Map
                      ? Map<String, dynamic>.from(measurementsSnapshot['values'] as Map)
                      : Map<String, dynamic>.from(measurementsSnapshot))
                  : null,
              'measurementsSnapshot': measurementsSnapshot,
              'maapImageUrl': primaryPhoto['storage_path']?.toString(),
              'garments': garments,
              'items': garments.map((g) => {
                'id': g['id'],
                'name': (g['garment_type'] ?? 'Garment').toString(),
                'status': (g['status'] ?? 'pending').toString(),
                'notes': (g['notes'] ?? '').toString(),
                'price': ((g['price_paise'] as num?)?.toDouble() ?? 0.0) / 100.0,
                'liningAmount': ((g['lining_paise'] as num?)?.toDouble() ?? 0.0) / 100.0,
              }).toList(),
              'photos': photos,
              'payment': {
                'totalAmount': totalPaise / 100.0,
                'paidAmount': paidPaise / 100.0,
                'balanceAmount': balancePaise / 100.0,
              },
              'transactions': payments.map((p) => {
                '_id': p['id'],
                'amount': ((p['amount_paise'] as num?)?.toDouble() ?? 0.0) / 100.0,
                'paymentType': (p['method'] ?? 'cash').toString(),
                'type': p['kind'] == 'refund' ? 'Refund' : 'Payment',
                'date': (p['paid_at'] ?? p['created_at'])?.toString(),
              }).toList(),
            };
          });
          if (primaryPhoto['signedUrl'] != null && primaryPhoto['signedUrl'].toString().isNotEmpty) {
            setState(() => _resolvedMaapUrl = primaryPhoto['signedUrl'].toString());
          } else {
            await _resolveUrls();
          }
        } else {
          setState(() {
            _order = payload;
          });
          await _resolveUrls();
        }
      } else {
        if (_order == null) {
          throw Exception(
            'Failed to load order details (Status: ${response.statusCode}, Body: ${response.body})',
          );
        }
      }
    } catch (e) {
      developer.log("Error loading order details from server: $e");
      if (_order == null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error loading details: $e'),
            backgroundColor: AppTheme.alertRed,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _updateStatus(String newStatus) async {
    if (_order == null) return;
    final orderId = _order!['_id'] ?? _order!['id'];

    String? creditReason;
    if (newStatus == 'Delivered') {
      final balance = _balanceAmount;

      if (balance > 0.01) {
        final reasonController = TextEditingController(
          text: 'Customer promised to settle by next visit',
        );
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Deliver with Unpaid Balance?'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'This order has an outstanding balance of ${CurrencyUtils.formatINR(balance)}.\n\nTo confirm delivery on credit (Udhar), please provide an audit reason:',
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: reasonController,
                  decoration: const InputDecoration(
                    labelText: 'Credit Approval Reason',
                    hintText:
                        'e.g. Regular customer, promised payment tomorrow',
                    border: OutlineInputBorder(),
                  ),
                  maxLines: 2,
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.warmAmber,
                  foregroundColor: Colors.white,
                ),
                onPressed: () {
                  if (reasonController.text.trim().isEmpty) {
                    return;
                  }
                  creditReason = reasonController.text.trim();
                  Navigator.pop(ctx, true);
                },
                child: const Text('Confirm Delivery on Credit'),
              ),
            ],
          ),
        );
        if (confirmed != true ||
            creditReason == null ||
            creditReason!.isEmpty) {
          if (mounted &&
              confirmed == true &&
              (creditReason == null || creditReason!.isEmpty)) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'A reason is required to approve delivery on credit (Udhar).',
                ),
                backgroundColor: AppTheme.warmAmber,
              ),
            );
          }
          return;
        }
      }
    }

    if (!mounted) return;
    setState(() => _isLoading = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await OrderRepository().updateOrderStatus(
        orderId.toString(),
        newStatus,
        allowCredit: creditReason != null,
        creditReason: creditReason,
      );

      if (newStatus == 'Delivered' || newStatus == 'Cancelled') {
        NotificationService().cancelOrderDueReminders(orderId.toString());
      }

      final isJobFromOtherShop = _isPartnerJobFromOtherShop;
      final notificationMsg =
          (isJobFromOtherShop &&
              (newStatus == 'Ready' || newStatus == 'Delivered'))
          ? 'Status updated to $newStatus! Main tailor notified via push notification.'
          : 'Status updated to $newStatus';

      messenger.showSnackBar(
        SnackBar(
          content: Text(notificationMsg),
          backgroundColor: AppTheme.trustGreen,
        ),
      );
      _loadOrderDetails(orderId.toString());
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Error: $e'),
          backgroundColor: AppTheme.alertRed,
        ),
      );
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _addNote() async {
    final noteText = _noteController.text.trim();
    if (noteText.isEmpty || _order == null) return;
    final orderId = _order!['_id'] ?? _order!['id'];

    final messenger = ScaffoldMessenger.of(context);
    try {
      final token = await _authService.getToken();
      final response = await http
          .post(
            Uri.parse('${AuthService.baseUrl}/orders/$orderId/notes'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: json.encode({'text': noteText}),
          )
          .timeout(const Duration(seconds: 8));

      if (response.statusCode == 200 || response.statusCode == 201) {
        _noteController.clear();
        _loadOrderDetails(orderId);
      } else {
        throw Exception(
          json.decode(response.body)['message'] ?? 'Failed to add note',
        );
      }
    } catch (e) {
      // Save note locally when offline
      try {
        final existing = await _localDb.getRecordById('orders', orderId.toString());
        final currentDesc = (existing?['description'] ?? '').toString();
        final updatedDesc = currentDesc.isEmpty ? noteText : '$currentDesc\n$noteText';
        await OrderRepository().updateOrder(orderId.toString(), {
          'description': updatedDesc,
          'notes': updatedDesc,
        });
        _noteController.clear();
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Offline: Note saved locally and queued for sync'),
            backgroundColor: AppTheme.warmAmber,
          ),
        );
        _loadOrderDetails(orderId.toString());
      } catch (localErr) {
        messenger.showSnackBar(
          SnackBar(
            content: Text('Error adding note: $localErr'),
            backgroundColor: AppTheme.alertRed,
          ),
        );
        if (mounted) {
          setState(() => _isLoading = false);
        }
      }
    }
  }

  Future<void> _recordPayment() async {
    if (_order == null) return;
    final orderId = (_order!['_id'] ?? _order!['id'] ?? '').toString();
    final customerName =
        _order!['customer_name'] ?? _order!['customer']?['name'] ?? 'Customer';
    final balance = _balanceAmount;

    final result = await showModalBottomSheet<PaymentResult>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => RecordPaymentSheet(
        customerName: customerName.toString(),
        balance: balance,
      ),
    );

    if (result == null || result.amount <= 0) return;

    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final token = await _authService.getToken();
      final normalizedMethod =
          result.method.toLowerCase() == 'online' ||
              result.method.toLowerCase() == 'upi'
          ? 'UPI'
          : (result.method.toLowerCase() == 'cash' ? 'Cash' : result.method);

      if (token != null) {
        try {
          final res = await http
              .post(
                Uri.parse('${AuthService.baseUrl}/orders/$orderId/payments'),
                headers: {
                  'Content-Type': 'application/json',
                  'Authorization': 'Bearer $token',
                },
                body: json.encode({
                  'amount': result.amount,
                  'paymentType': normalizedMethod,
                }),
              )
              .timeout(const Duration(seconds: 10));

          if (res.statusCode != 200 && res.statusCode != 201) {
            final errBody = json.decode(res.body);
            developer.log(
              'Remote payment recording note: ${errBody['message']}',
            );
          }
        } catch (netErr) {
          developer.log('Remote payment network note (will sync): $netErr');
        }
      }

      try {
        await OrderRepository().recordPayment(
          orderId,
          result.amount,
          result.method,
        );
      } catch (localErr) {
        developer.log('Payment recording note: $localErr');
      }

      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'Payment of ${CurrencyUtils.formatINR(result.amount)} recorded!',
            ),
            backgroundColor: AppTheme.trustGreen,
          ),
        );
        _loadOrderDetails(orderId);
      }
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text('Error recording payment: $e'),
            backgroundColor: AppTheme.alertRed,
          ),
        );
      }
    }
  }

  Future<void> _editOrder() async {
    if (_order == null) return;

    final initialPrice = (_order!['price'] as num?)?.toDouble() ?? 0.0;
    final initialDueDate = _order!['deliveryDate'] != null
        ? (DateTime.tryParse(_order!['deliveryDate']) ?? DateTime.now())
        : DateTime.now();

    final result = await showModalBottomSheet<_EditOrderResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.darkCard,
      builder: (context) => _EditOrderBottomSheet(
        initialPrice: initialPrice,
        initialDueDate: initialDueDate,
      ),
    );

    if (result == null) return;

    final price = result.price;
    final dueDate = result.dueDate;
    final orderId = _order!['_id'] ?? _order!['id'];

    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _isLoading = true);
    try {
      await OrderRepository().updateOrderDueDate(orderId.toString(), dueDate);
      await OrderRepository().updateOrder(orderId.toString(), {
        'total_amount': price,
        'totalPaise': (price * 100).round(),
      });
      final token = await _authService.getToken();
      final version = (_order?['version'] as num?)?.toInt() ?? 1;
      try {
        await http
            .patch(
              Uri.parse('${AuthService.baseUrl}/orders/$orderId'),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $token',
              },
              body: json.encode({
                'totalPaise': (price * 100).round(),
                'version': version,
              }),
            )
            .timeout(const Duration(seconds: 8));
      } catch (netErr) {
        developer.log(
          'Offline order update queued locally: $netErr',
          name: 'OrderDetailsScreen',
        );
      }

      messenger.showSnackBar(
        const SnackBar(
          content: Text('Order updated successfully'),
          backgroundColor: AppTheme.trustGreen,
        ),
      );
      _loadOrderDetails(orderId.toString());
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Error updating order: $e'),
          backgroundColor: AppTheme.alertRed,
        ),
      );
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _deleteOrder() async {
    if (_order == null) return;
    final orderId = _order!['_id'] ?? _order!['id'];

    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.darkCard,
        title: const Text(
          'Delete Order',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        content: const Text(
          'Are you sure you want to delete this order? This action cannot be undone.',
          style: TextStyle(color: AppTheme.darkGrey),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel', style: TextStyle(color: Colors.white)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              'Delete',
              style: TextStyle(
                color: AppTheme.alertRed,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    setState(() => _isLoading = true);
    try {
      final token = await _authService.getToken();
      bool deletedRemotely = false;
      try {
        final response = await http
            .delete(
              Uri.parse('${AuthService.baseUrl}/orders/$orderId'),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $token',
              },
            )
            .timeout(const Duration(seconds: 8));
        deletedRemotely =
            response.statusCode == 200 || response.statusCode == 204 || response.statusCode == 404;
      } catch (netErr) {
        developer.log(
          'Offline delete queued locally: $netErr',
          name: 'OrderDetailsScreen',
        );
      }

      if (deletedRemotely) {
        await _localDb.deleteOrder(orderId.toString());
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Order deleted successfully'),
            backgroundColor: AppTheme.trustGreen,
          ),
        );
      } else {
        await _localDb.updateRecord(
          'orders',
          orderId.toString(),
          {'sync_status': 2, 'updated_at': DateTime.now().millisecondsSinceEpoch},
          fromRepository: true,
        );
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Offline: Order marked for deletion and will sync later'),
            backgroundColor: AppTheme.warmAmber,
          ),
        );
      }
      DatabaseService.orderSignal.add(null);
      nav.pop(); // Go back to orders list
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Error deleting order: $e'),
          backgroundColor: AppTheme.alertRed,
        ),
      );
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<String> _resolvePublicInvoiceUrl(String orderId) async {
    final existingToken = (_order?['shareToken'] ?? _order?['share_token'] ?? '')
        .toString()
        .trim();
    if (existingToken.isNotEmpty) {
      return '${AppEnv.webInvoiceUrl}/invoice/share/$existingToken';
    }

    if (orderId.trim().isEmpty) return '';

    final cacheKey = 'share_link_$orderId';
    try {
      final prefs = await SharedPreferences.getInstance();
      final cachedRaw = prefs.getString(cacheKey);
      if (cachedRaw != null && cachedRaw.isNotEmpty) {
        final cached = json.decode(cachedRaw);
        if (cached is Map) {
          final cachedUrl = (cached['url'] ?? '').toString().trim();
          final cachedToken = (cached['token'] ?? '').toString().trim();
          final expiresAtRaw = (cached['expiresAt'] ?? '').toString().trim();
          final expiresAt = expiresAtRaw.isNotEmpty
              ? DateTime.tryParse(expiresAtRaw)
              : null;
          final isExpired =
              expiresAt != null && expiresAt.isBefore(DateTime.now());
          if (!isExpired && cachedUrl.isNotEmpty) {
            if (_order != null && cachedToken.isNotEmpty) {
              _order!['shareToken'] = cachedToken;
            }
            return cachedUrl;
          }
          if (isExpired) {
            await prefs.remove(cacheKey);
          }
        }
      }
    } catch (e) {
      developer.log('Could not read cached share link: $e');
    }

    try {
      final token = await _authService.getToken();
      if (token == null || token.isEmpty) return '';

      final response = await http
          .post(
            Uri.parse('${AuthService.baseUrl}/orders/$orderId/share-link'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: '{}',
          )
          .timeout(const Duration(seconds: 12));

      if (response.statusCode == 200 || response.statusCode == 201) {
        final decoded = json.decode(response.body);
        final data = decoded is Map ? (decoded['data'] ?? decoded) : null;
        if (data is Map) {
          final shareToken = (data['token'] ?? '').toString().trim();
          final shareLinkObj = data['shareLink'];
          final expiresAt = shareLinkObj is Map
              ? (shareLinkObj['expires_at'] ?? '').toString().trim()
              : '';
          final resolvedUrl = shareToken.isNotEmpty
              ? '${AppEnv.webInvoiceUrl}/invoice/share/$shareToken'
              : (data['url'] ?? '').toString().trim();

          if (resolvedUrl.isNotEmpty) {
            if (_order != null && shareToken.isNotEmpty) {
              _order!['shareToken'] = shareToken;
            }
            try {
              final prefs = await SharedPreferences.getInstance();
              await prefs.setString(
                cacheKey,
                json.encode({
                  'url': resolvedUrl,
                  'token': shareToken,
                  'expiresAt': expiresAt,
                }),
              );
            } catch (_) {}
            return resolvedUrl;
          }
        }
      }
    } catch (e) {
      developer.log('Could not generate public invoice share link: $e');
    }
    return '';
  }

  Future<void> _sendWhatsAppStatusUpdate() async {
    if (_order == null) return;
    final String customerName = _order!['customerName'] ?? 'Customer';
    final String customerPhone =
        _order!['customerPhone'] ?? _order!['customer']?['phone'] ?? '';
    final String orderId = (_order!['_id'] ?? _order!['id'] ?? '').toString();
    final String status = (_order!['status'] ?? 'Pending').toString();
    final String languageCode = Localizations.localeOf(context).languageCode;

    if (customerPhone.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No phone number linked to this customer'),
          backgroundColor: AppTheme.alertRed,
        ),
      );
      return;
    }

    final String invoiceUrl = await _resolvePublicInvoiceUrl(orderId);
    if (!mounted) return;

    final launched = await WhatsAppService().sendOrderUpdate(
      customerPhone,
      orderId,
      status,
      customerName: customerName,
      invoiceUrl: invoiceUrl,
      languageCode: languageCode,
    );

    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not open WhatsApp. Please check the phone number and ensure WhatsApp is installed.',
          ),
          backgroundColor: AppTheme.alertRed,
        ),
      );
    }
  }

  void _openInvoiceShare() {
    if (_order == null) return;
    final orderId = _order!['_id'] ?? _order!['id'] ?? '';
    Navigator.pushNamed(context, '/invoice_details', arguments: orderId);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final String title = _order != null ? 'Order details' : 'Loading...';

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(title),
        actions: _order != null
            ? [
                if (!_isPartnerJobFromOtherShop) ...[
                  IconButton(
                    icon: const Icon(Icons.edit_outlined, color: Colors.white),
                    onPressed: _editOrder,
                    tooltip: 'Edit Order',
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.delete_outline,
                      color: AppTheme.alertRed,
                    ),
                    onPressed: _deleteOrder,
                    tooltip: 'Delete Order',
                  ),
                ],
                PopupMenuButton<String>(
                  color: AppTheme.darkCard,
                  onSelected: _updateStatus,
                  itemBuilder: (context) {
                    return _statuses.map((status) {
                      return PopupMenuItem<String>(
                        value: status,
                        child: Text(
                          status,
                          style: TextStyle(
                            color: _order!['status'] == status
                                ? AppTheme.brandPurple
                                : Colors.white,
                            fontWeight: _order!['status'] == status
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                      );
                    }).toList();
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Center(
                      child: Text(
                        (_order!['status'] ?? 'Incoming')
                            .toString()
                            .toUpperCase(),
                        style: const TextStyle(
                          color: AppTheme.brandPurple,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
              ]
            : null,
      ),
      body: _isLoading && _order == null
          ? const Center(child: CircularProgressIndicator())
          : _order == null
          ? const Center(
              child: Text(
                'Failed to load order',
                style: TextStyle(color: Colors.white),
              ),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header Client Info NeoCard
                  NeoCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_isPartnerJobFromOtherShop) ...[
                          Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.brandPurple.withValues(
                                alpha: 0.15,
                              ),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: AppTheme.brandPurple.withValues(
                                  alpha: 0.3,
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.handshake_outlined,
                                  color: AppTheme.brandPurple,
                                  size: 16,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Outsourced Job from: ${_order!['originShopName'] ?? _order!['origin_shop_name'] ?? 'Partner Tailor'}',
                                    style: const TextStyle(
                                      color: AppTheme.brandPurple,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  if (_order!['orderId'] != null &&
                                      _order!['orderId'].toString().isNotEmpty) ...[
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppTheme.brandPurple.withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        _order!['orderId'].toString(),
                                        style: const TextStyle(
                                          color: AppTheme.brandPurple,
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                  Expanded(
                                    child: Text(
                                      (_order!['customerName'] ?? 'Customer').toString(),
                                      style: theme.textTheme.titleMedium?.copyWith(
                                        fontWeight: FontWeight.bold,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: _getStatusColor(
                                  _order!['status'] ?? 'pending',
                                ).withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                (_order!['status'] ?? 'Pending').toUpperCase(),
                                style: TextStyle(
                                  color: _getStatusColor(
                                    _order!['status'] ?? 'pending',
                                  ),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const Divider(color: Colors.white10, height: 24),
                        _infoRow(
                          'Garment Category',
                          (_order!['garmentType'] ??
                                  _order!['apparelType'] ??
                                  'Garment')
                              .toString(),
                        ),
                        if ((_order!['fabric'] ?? '').toString().trim().isNotEmpty)
                          _infoRow(
                            'Fabric / Note',
                            _order!['fabric'].toString(),
                          ),
                        if (_order!['needsAster'] == true)
                          _infoRow(
                            'Lining / Aster',
                            _order!['liningAmount'] != null
                                ? CurrencyUtils.formatINR(
                                    (_order!['liningAmount'] as num).toDouble(),
                                  )
                                : 'Yes',
                          ),
                        _infoRow(
                          'Due Date',
                          (() {
                            final raw = _order!['deliveryDate']?.toString();
                            final dt = raw != null ? DateTime.tryParse(raw) : null;
                            return dt != null
                                ? DateFormat('dd MMM yyyy').format(dt)
                                : 'N/A';
                          })(),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Booked Garments Breakdown (multi-garment + per-garment notes)
                  if (_order!['items'] is List &&
                      (_order!['items'] as List).isNotEmpty) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Booked Garments',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.onSurface,
                            fontSize: 16,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.brandPurple.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '${(_order!['items'] as List).length} ${(_order!['items'] as List).length == 1 ? 'Garment' : 'Garments'}',
                            style: const TextStyle(
                              color: AppTheme.brandPurple,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    NeoCard(
                      child: Column(
                        children: (_order!['items'] as List)
                            .whereType<Map>()
                            .toList()
                            .asMap()
                            .entries
                            .map((entry) {
                          final idx = entry.key;
                          final it = entry.value;
                          final gName = (it['name'] ?? 'Garment').toString();
                          final gNote = (it['notes'] ?? '').toString().trim();
                          final gPrice = (it['price'] as num?)?.toDouble() ?? 0.0;
                          final gLining = (it['liningAmount'] as num?)?.toDouble() ?? 0.0;
                          return Column(
                            children: [
                              if (idx > 0)
                                const Divider(color: Colors.white10, height: 16),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${idx + 1}. ${gName[0].toUpperCase()}${gName.substring(1)}',
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: theme.colorScheme.onSurface,
                                            fontSize: 14,
                                          ),
                                        ),
                                        if (gNote.isNotEmpty) ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            'Note: $gNote',
                                            style: const TextStyle(
                                              color: AppTheme.darkGrey,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ],
                                        if (gLining > 0) ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            'Lining: ${CurrencyUtils.formatINR(gLining)}',
                                            style: const TextStyle(
                                              color: AppTheme.brandPurple,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  Text(
                                    CurrencyUtils.formatINR(gPrice + gLining),
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: theme.colorScheme.onSurface,
                                      fontSize: 14,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Interactive Production Stage Stepper
                  _buildProductionStepper(theme),
                  const SizedBox(height: 16),

                  // Quick Action Bar (Call, WhatsApp, Invoice)
                  _buildQuickActionBar(theme),
                  const SizedBox(height: 16),

                  // Measurements details if present
                  if (_order!['measurements'] != null) ...[
                    Text(
                      'Measurements Snapshot',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.onSurface,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 8),
                    NeoCard(
                      child: Wrap(
                        spacing: 24,
                        runSpacing: 12,
                        children: _buildMeasurementChips(
                          _order!['measurements'],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Captured Images Section
                  if ((_resolvedMaapUrl != null &&
                          _resolvedMaapUrl!.isNotEmpty) ||
                      (_resolvedFabricUrl != null &&
                          _resolvedFabricUrl!.isNotEmpty)) ...[
                    Text(
                      'Captured Photos',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.onSurface,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 8),
                    NeoCard(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            if (_resolvedMaapUrl != null &&
                                _resolvedMaapUrl!.isNotEmpty) ...[
                              _buildPhotoCard(
                                'Sample (Namuna)',
                                _resolvedMaapUrl!,
                              ),
                              const SizedBox(width: 16),
                            ],
                            if (_resolvedFabricUrl != null &&
                                _resolvedFabricUrl!.isNotEmpty)
                              _buildPhotoCard(
                                'Fabric Specimen',
                                _resolvedFabricUrl!,
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Invoices & Payments summary
                  if (_isPartnerJobFromOtherShop) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Outsourcing Financial Terms',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.onSurface,
                            fontSize: 16,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.trustGreen.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'Agreed B2B Rate',
                            style: TextStyle(
                              color: AppTheme.trustGreen,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    NeoCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _infoRow(
                            'Agreed Stitching Charge',
                            CurrencyUtils.formatINR(
                              (_order!['delegatedCost'] ??
                                      _order!['delegated_cost'] ??
                                      _order!['price'] ??
                                      0.0 as num)
                                  .toDouble(),
                            ),
                          ),
                          const Divider(color: Colors.white10, height: 20),
                          _infoRow(
                            'Payable by Main Tailor',
                            (_order!['originShopName'] ??
                                    _order!['origin_shop_name'] ??
                                    'Originating Tailor')
                                .toString(),
                          ),
                          _infoRow(
                            'B2B Payment Settlement',
                            'Direct Settlement with Origin Tailor',
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ] else ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Financial Summary',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.onSurface,
                            fontSize: 16,
                          ),
                        ),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            foregroundColor: AppTheme.brandPurple,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                          ),
                          onPressed: _openInvoiceShare,
                          icon: const Icon(Icons.receipt_long, size: 16),
                          label: const Text(
                            'View Invoice',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    NeoCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // 1. Stitching Service Charge
                          _infoRow(
                            'Stitching Charge',
                            CurrencyUtils.formatINR(_stitchingBasePrice),
                          ),

                          // 2. Inventory Material Additions (if any, matching invoice)
                          if (_inventoryCharges.isNotEmpty) ...[
                            const Divider(color: Colors.white10, height: 20),
                            Row(
                              children: [
                                Icon(
                                  Icons.inventory_2_outlined,
                                  size: 15,
                                  color: theme.colorScheme.primary,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'INVENTORY CHARGES INCLUDED:',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: theme.colorScheme.primary,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            ..._inventoryCharges.map(
                              (inv) => Container(
                                margin: const EdgeInsets.only(bottom: 6),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.brandPurple.withValues(
                                    alpha: 0.08,
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: AppTheme.brandPurple.withValues(
                                      alpha: 0.2,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  inv.itemName,
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.w600,
                                                    fontSize: 13,
                                                  ),
                                                ),
                                              ),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: AppTheme.trustGreen
                                                      .withValues(alpha: 0.15),
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                ),
                                                child: const Text(
                                                  'From Stock',
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.bold,
                                                    color: AppTheme.trustGreen,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${inv.quantity} ${inv.unit} @ ${CurrencyUtils.formatINR(inv.rate, showDecimals: false)}/${inv.unit}',
                                            style: const TextStyle(
                                              color: AppTheme.darkGrey,
                                              fontSize: 11,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '+${CurrencyUtils.formatINR(inv.totalCharge)}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: AppTheme.trustGreen,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (_totalInventoryCharges > 0)
                              Padding(
                                padding: const EdgeInsets.only(
                                  top: 4,
                                  bottom: 2,
                                ),
                                child: _infoRow(
                                  'Total Inventory Added',
                                  '+${CurrencyUtils.formatINR(_totalInventoryCharges)}',
                                ),
                              ),
                          ],

                          const Divider(color: Colors.white10, height: 20),

                          // 3. Total Bill Amount (Invoice Total)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Total Amount (Invoice)',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: theme.colorScheme.onSurface,
                                  fontSize: 15,
                                ),
                              ),
                              Text(
                                CurrencyUtils.formatINR(_effectiveBillTotal),
                                style: TextStyle(
                                  color: theme.colorScheme.onSurface,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 17,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),

                          // 4. Paid Amount
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'Total Paid',
                                style: TextStyle(color: AppTheme.darkGrey),
                              ),
                              Text(
                                CurrencyUtils.formatINR(_paidAmount),
                                style: const TextStyle(
                                  color: AppTheme.trustGreen,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),

                          // 5. Balance Due
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                _balanceAmount <= 0.01
                                    ? 'Balance (Fully Paid)'
                                    : 'Balance Due',
                                style: TextStyle(
                                  color: theme.colorScheme.onSurface,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                CurrencyUtils.formatINR(_balanceAmount),
                                style: TextStyle(
                                  color: _balanceAmount <= 0.01
                                      ? AppTheme.trustGreen
                                      : AppTheme.alertRed,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 17,
                                ),
                              ),
                            ],
                          ),

                          // 6. Record Payment Action
                          if (_balanceAmount > 0.01) ...[
                            const Divider(color: Colors.white10, height: 24),
                            Center(
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppTheme.brandPurple,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                    vertical: 10,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                onPressed: _recordPayment,
                                icon: const Icon(
                                  Icons.payment,
                                  color: Colors.white,
                                  size: 18,
                                ),
                                label: const Text(
                                  'Record Payment',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Notes Timeline Mapped from Backend
                  Text(
                    'Order Notes Timeline',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.onSurface,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 8),
                  NeoCard(
                    child: Builder(
                      builder: (context) {
                        final rawNotes = _order!['notes'];
                        final List<Map<String, dynamic>> notesList = rawNotes is List
                            ? rawNotes
                                .map((n) => n is Map
                                    ? Map<String, dynamic>.from(n)
                                    : <String, dynamic>{'text': n.toString()})
                                .toList()
                            : (rawNotes is String && rawNotes.trim().isNotEmpty
                                ? rawNotes
                                    .split('\n')
                                    .where((line) => line.trim().isNotEmpty)
                                    .map((line) => <String, dynamic>{'text': line.trim()})
                                    .toList()
                                : <Map<String, dynamic>>[]);

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (notesList.isEmpty)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 8),
                                child: Text(
                                  'No notes or timeline events recorded.',
                                  style: TextStyle(color: AppTheme.darkGrey),
                                ),
                              )
                            else
                              ListView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: notesList.length,
                                itemBuilder: (context, index) {
                                  final note = notesList[index];
                                  final parsedDate = note['date'] != null
                                      ? DateTime.tryParse(note['date'].toString())
                                      : null;
                                  final dateStr = parsedDate != null
                                      ? DateFormat('dd MMM, hh:mm a').format(parsedDate)
                                      : '';
                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 8.0,
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(
                                      Icons.circle,
                                      size: 10,
                                      color: AppTheme.brandPurple,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            note['text'] ?? '',
                                            style: TextStyle(
                                              color:
                                                  theme.colorScheme.onSurface,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            dateStr,
                                            style: const TextStyle(
                                              color: AppTheme.darkGrey,
                                              fontSize: 11,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        const Divider(color: Colors.white10, height: 24),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _noteController,
                                style: TextStyle(
                                  color: theme.colorScheme.onSurface,
                                ),
                                decoration: const InputDecoration(
                                  hintText:
                                      'Add instruction or timeline note...',
                                  hintStyle: TextStyle(
                                    color: AppTheme.darkGrey,
                                  ),
                                  border: InputBorder.none,
                                ),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.send,
                                color: AppTheme.brandPurple,
                              ),
                              onPressed: _addNote,
                            ),
                          ],
                        ),
                      ],
                    );
                      },
                    ),
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
      bottomNavigationBar: _order == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: _buildPrimaryNextStageButton(theme),
              ),
            ),
    );
  }

  Widget _buildPrimaryNextStageButton(ThemeData theme) {
    final currentStatus = (_order!['status'] ?? 'Pending').toString();
    final stages = [
      'Pending',
      'Stitching',
      'Ready',
      'Delivered',
    ];
    final currentIndex = stages.indexWhere(
      (s) => s.toLowerCase() == currentStatus.toLowerCase(),
    );
    final nextStage = (currentIndex >= 0 && currentIndex < stages.length - 1)
        ? stages[currentIndex + 1]
        : null;

    if (nextStage == null) {
      return Container(
        height: 52,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppTheme.trustGreen.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.trustGreen.withValues(alpha: 0.3)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.check_circle,
              color: AppTheme.trustGreen,
              size: 22,
            ),
            const SizedBox(width: 8),
            Text(
              currentStatus.toLowerCase() == 'delivered'
                  ? 'Order Delivered & Complete'
                  : 'Order $currentStatus',
              style: const TextStyle(
                color: AppTheme.trustGreen,
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
          ],
        ),
      );
    }

    final isReadyNext = nextStage == 'Ready';
    final isDeliveredNext = nextStage == 'Delivered';

    return PrimaryNextAction(
      label: isDeliveredNext
          ? 'Mark Delivered'
          : isReadyNext
          ? 'Mark Ready for Pickup'
          : 'Move to $nextStage',
      icon: isDeliveredNext
          ? Icons.task_alt
          : isReadyNext
          ? Icons.check_circle_outline
          : Icons.arrow_forward_rounded,
      backgroundColor: isDeliveredNext
          ? AppTheme.trustGreen
          : AppTheme.brandPurple,
      isLoading: _isLoading,
      onPressed: () => _updateStatus(nextStage),
    );
  }

  Widget _buildProductionStepper(ThemeData theme) {
    final currentStatus = (_order!['status'] ?? 'Pending').toString();
    final stages = [
      'Pending',
      'Stitching',
      'Ready',
      'Delivered',
    ];
    final currentIndex = stages.indexWhere(
      (s) => s.toLowerCase() == currentStatus.toLowerCase(),
    );

    return NeoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Production Progress',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                'Tap stage to update',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppTheme.darkGrey,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: stages.asMap().entries.map((entry) {
                final index = entry.key;
                final stage = entry.value;
                final isCurrent =
                    currentIndex == index || (currentIndex == -1 && index == 0);
                final isPassed = currentIndex >= 0 && index < currentIndex;

                return GestureDetector(
                  onTap: () async {
                    final confirm = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        backgroundColor: theme.cardTheme.color,
                        title: Text(
                          'Advance to $stage?',
                          style: TextStyle(color: theme.colorScheme.onSurface),
                        ),
                        content: Text('Update order status to $stage?'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('Update'),
                          ),
                        ],
                      ),
                    );
                    if (confirm == true) {
                      _updateStatus(stage);
                    }
                  },
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: isCurrent
                              ? AppTheme.brandPurple
                              : isPassed
                              ? AppTheme.trustGreen.withValues(alpha: 0.15)
                              : theme.cardColor,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isCurrent
                                ? AppTheme.brandPurple
                                : isPassed
                                ? AppTheme.trustGreen
                                : AppTheme.darkGrey.withValues(alpha: 0.3),
                            width: isCurrent ? 2 : 1,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (isPassed)
                              const Icon(
                                Icons.check,
                                size: 14,
                                color: AppTheme.trustGreen,
                              )
                            else if (isCurrent)
                              const Icon(
                                Icons.radio_button_checked,
                                size: 12,
                                color: Colors.white,
                              ),
                            if (isPassed || isCurrent) const SizedBox(width: 4),
                            Text(
                              stage,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: isCurrent
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                                color: isCurrent
                                    ? Colors.white
                                    : isPassed
                                    ? AppTheme.trustGreen
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (index < stages.length - 1)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: Icon(
                            Icons.chevron_right,
                            size: 14,
                            color: isPassed
                                ? AppTheme.trustGreen
                                : AppTheme.darkGrey.withValues(alpha: 0.4),
                          ),
                        ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  bool get _isPartnerJobFromOtherShop {
    if (_order?['isPartnerJob'] == true ||
        _order?['isOutsourcedToMe'] == true) {
      return true;
    }
    final origin = _order?['originShopName'] ?? _order?['origin_shop_name'];
    final delegatedTo =
        _order?['delegatedToShopId'] ?? _order?['delegated_to_shop_id'];
    if (origin != null && origin.toString().trim().isNotEmpty) {
      if (_currentShopId != null &&
          delegatedTo != null &&
          delegatedTo.toString() == _currentShopId) {
        return true;
      }
    }
    return false;
  }

  List<_InventoryChargeItem> _getInventoryCharges(Map<String, dynamic> order) {
    final List<_InventoryChargeItem> items = [];

    final bool needsAster =
        order['needsAster'] == true || order['astar_required'] == 1;
    final double asterQty = (order['asterQuantity'] as num?)?.toDouble() ?? 0.0;
    final double asterPrice =
        (order['asterSellingPrice'] as num?)?.toDouble() ?? 0.0;
    final double astarCost =
        (order['astar_cost'] as num?)?.toDouble() ??
        (order['material_cost'] as num?)?.toDouble() ??
        0.0;

    String itemName = 'Lining / Aster Material';
    if (order['asterInventoryItem'] is Map) {
      itemName =
          order['asterInventoryItem']['itemName'] ??
          order['asterInventoryItem']['name'] ??
          itemName;
    } else if (order['asterItemName'] is String &&
        (order['asterItemName'] as String).isNotEmpty) {
      itemName = order['asterItemName'] as String;
    } else if (order['astar_source'] is String &&
        (order['astar_source'] as String).isNotEmpty &&
        order['astar_source'] != 'Customer') {
      itemName = order['astar_source'] as String;
    }

    String unit = 'm';
    if (order['asterInventoryItem'] is Map &&
        order['asterInventoryItem']['unit'] != null) {
      unit = order['asterInventoryItem']['unit'].toString();
    }

    if (needsAster) {
      final double total = asterQty > 0 && asterPrice > 0
          ? (asterQty * asterPrice)
          : (astarCost > 0 ? astarCost : 0.0);

      if (total > 0 || asterQty > 0) {
        items.add(
          _InventoryChargeItem(
            itemName: itemName,
            quantity: asterQty > 0 ? asterQty : 1.0,
            unit: unit,
            rate: asterPrice > 0 ? asterPrice : (total > 0 ? total : 0.0),
            totalCharge: total,
          ),
        );
      }
    }

    // Check sub-items in multi-item orders
    if (order['items'] is List) {
      for (final it in (order['items'] as List)) {
        if (it is Map &&
            (it['needsAster'] == true || it['astar_required'] == 1)) {
          final q = (it['asterQuantity'] as num?)?.toDouble() ?? 0.0;
          final p = (it['asterSellingPrice'] as num?)?.toDouble() ?? 0.0;
          final name =
              (it['asterItemName'] ??
                      it['liningName'] ??
                      'Lining (${it['name'] ?? it['apparelType'] ?? 'Item'})')
                  .toString();
          if (q > 0 || p > 0) {
            items.add(
              _InventoryChargeItem(
                itemName: name,
                quantity: q > 0 ? q : 1.0,
                unit: 'm',
                rate: p,
                totalCharge: q * p,
              ),
            );
          }
        }
      }
    }

    return items;
  }

  List<_InventoryChargeItem> get _inventoryCharges =>
      _order != null ? _getInventoryCharges(_order!) : const [];

  double get _totalInventoryCharges =>
      _inventoryCharges.fold(0.0, (sum, i) => sum + i.totalCharge);

  double get _rawOrderPrice {
    if (_order == null) return 0.0;
    return (_order!['price'] as num?)?.toDouble() ??
        (_order!['total_amount'] as num?)?.toDouble() ??
        0.0;
  }

  double get _stitchingBasePrice {
    if (_order == null) return 0.0;
    final raw = _rawOrderPrice;
    final totalInv = _totalInventoryCharges;
    final bool hasExplicitAster =
        _order!['needsAster'] == true &&
        _order!['asterQuantity'] != null &&
        _order!['asterSellingPrice'] != null;

    if (hasExplicitAster) {
      return raw;
    }
    return (raw > totalInv && totalInv > 0) ? raw - totalInv : raw;
  }

  double get _effectiveBillTotal {
    if (_order == null) return 0.0;
    if (_order!['payment'] is Map &&
        _order!['payment']['totalAmount'] != null) {
      final t = (_order!['payment']['totalAmount'] as num).toDouble();
      if (t > 0) return t;
    }
    return _stitchingBasePrice + _totalInventoryCharges;
  }

  double get _paidAmount {
    if (_order == null) return 0.0;
    return (_order!['payment']?['paidAmount'] as num?)?.toDouble() ??
        (_order!['advance_amount'] as num?)?.toDouble() ??
        (_order!['advancePaid'] as num?)?.toDouble() ??
        0.0;
  }

  double get _balanceAmount {
    return (_effectiveBillTotal - _paidAmount).clamp(0.0, double.infinity);
  }

  Widget _buildQuickActionBar(ThemeData theme) {
    if (_isPartnerJobFromOtherShop) {
      final originPhone =
          (_order!['originPhone'] ?? _order!['origin_phone'] ?? '').toString();
      final originShop =
          (_order!['originShopName'] ??
                  _order!['origin_shop_name'] ??
                  'Partner Tailor')
              .toString();

      return NeoCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.handshake_outlined,
                  color: AppTheme.brandPurple,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Text(
                  'Partner Tailor Actions',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            if ((_order!['delegatedCost'] ?? _order!['delegated_cost']) !=
                    null &&
                ((_order!['delegatedCost'] ?? _order!['delegated_cost'])
                        as num) >
                    0) ...[
              const SizedBox(height: 6),
              Text(
                'Agreed Outsourced Rate: ₹${_order!['delegatedCost'] ?? _order!['delegated_cost']}',
                style: const TextStyle(
                  color: AppTheme.trustGreen,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              'This order was outsourced from $originShop. Customer contact details and customer quick actions are restricted to protect merchant privacy.',
              style: const TextStyle(color: AppTheme.darkGrey, fontSize: 12),
            ),
            if (originPhone.isNotEmpty) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.brandPurple,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () async {
                    final uri = Uri.parse('tel:$originPhone');
                    if (await canLaunchUrl(uri)) await launchUrl(uri);
                  },
                  icon: const Icon(Icons.phone, size: 18, color: Colors.white),
                  label: Text(
                    'Call Origin Tailor ($originShop)',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    }

    final customerPhone =
        (_order!['customerPhone'] ?? _order!['customer']?['phone'] ?? '')
            .toString();
    final hasPhone = customerPhone.isNotEmpty;

    return NeoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Quick Actions',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (hasPhone) ...[
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor:
                          theme.colorScheme.surfaceContainerHighest,
                      foregroundColor: theme.colorScheme.onSurface,
                      padding: const EdgeInsets.symmetric(
                        vertical: 12,
                        horizontal: 4,
                      ),
                    ),
                    onPressed: () async {
                      final uri = Uri.parse('tel:$customerPhone');
                      if (await canLaunchUrl(uri)) await launchUrl(uri);
                    },
                    icon: const Icon(
                      Icons.phone,
                      size: 16,
                      color: AppTheme.brandPurple,
                    ),
                    label: const Text(
                      'Call',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF25D366),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      vertical: 12,
                      horizontal: 4,
                    ),
                  ),
                  onPressed: _sendWhatsAppStatusUpdate,
                  icon: const Icon(Icons.chat, size: 16, color: Colors.white),
                  label: const Text(
                    'WhatsApp',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 11.5,
                      letterSpacing: -0.2,
                    ),
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.brandPurple,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      vertical: 12,
                      horizontal: 4,
                    ),
                  ),
                  onPressed: _openInvoiceShare,
                  icon: const Icon(
                    Icons.receipt_long,
                    size: 16,
                    color: Colors.white,
                  ),
                  label: const Text(
                    'Invoice',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: AppTheme.darkGrey)),
          Text(
            value,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildMeasurementChips(Map<String, dynamic> measurements) {
    final chips = <Widget>[];

    void processMap(Map<dynamic, dynamic> map, {String prefix = ''}) {
      map.forEach((key, val) {
        if (val is Map) {
          processMap(val, prefix: '${key.toString().toUpperCase()} ');
        } else if (val != null && val is num && val > 0) {
          chips.add(
            Chip(
              backgroundColor: AppTheme.lightGrey,
              label: Text(
                '$prefix${key.toString().toUpperCase()}: $val"',
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
          );
        }
      });
    }

    processMap(measurements);

    if (chips.isEmpty) {
      chips.add(
        const Text(
          'No measurement values saved',
          style: TextStyle(color: AppTheme.darkGrey),
        ),
      );
    }
    return chips;
  }

  Color _getStatusColor(String status) {
    final s = status.toLowerCase();
    if (s.contains('pending') || s.contains('incoming')) {
      return AppTheme.safetyOrange;
    } else if (s.contains('progress') ||
        s.contains('stitching') ||
        s.contains('cutting') ||
        s.contains('measuring')) {
      return AppTheme.brandPurple;
    } else if (s.contains('ready') ||
        s.contains('completed') ||
        s.contains('checking')) {
      return AppTheme.trustGreen;
    } else if (s.contains('delivered')) {
      return AppTheme.brandPurple;
    }
    return AppTheme.darkGrey;
  }

  Widget _buildPhotoCard(String title, String url) {
    return GestureDetector(
      onTap: () {
        showDialog(
          context: context,
          builder: (ctx) => Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.all(12),
            child: Stack(
              children: [
                Center(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: InteractiveViewer(
                      panEnabled: true,
                      minScale: 0.8,
                      maxScale: 4.0,
                      child: Image.network(url, fit: BoxFit.contain),
                    ),
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: CircleAvatar(
                    backgroundColor: Colors.black54,
                    child: IconButton(
                      icon: const Icon(Icons.close, color: Colors.white),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: AppTheme.darkGrey,
              fontSize: 12,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: 180,
              height: 180,
              color: Colors.white.withValues(alpha: 0.05),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.network(
                    url,
                    fit: BoxFit.cover,
                    loadingBuilder: (context, child, loadingProgress) {
                      if (loadingProgress == null) return child;
                      return const Center(child: CircularProgressIndicator());
                    },
                    errorBuilder: (context, error, stackTrace) {
                      return const Center(
                        child: Icon(
                          Icons.broken_image_outlined,
                          color: AppTheme.alertRed,
                          size: 36,
                        ),
                      );
                    },
                  ),
                  Positioned(
                    bottom: 6,
                    right: 6,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(
                        Icons.zoom_in,
                        color: Colors.white,
                        size: 18,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Map<String, dynamic> _mapSqliteOrderToBackend(
    Map<String, dynamic> m, {
    List<Map<String, dynamic>> liningItems = const [],
  }) {
    final Map<String, dynamic> data = {};
    data['_id'] = m['id'];
    data['id'] = m['id'];
    data['customerName'] = m['customer_name'] ?? 'Walk-in Customer';

    // Resolve customer object
    data['customer'] = {
      '_id': m['customer_id'] ?? '',
      'id': m['customer_id'] ?? '',
      'name': m['customer_name'] ?? 'Walk-in Customer',
    };

    // Status
    data['status'] = m['status'] ?? 'Incoming';

    // Price
    data['price'] = (m['total_amount'] as num?)?.toDouble() ?? 0.0;
    data['total_amount'] = data['price'];
    data['advance_amount'] = (m['advance_amount'] as num?)?.toDouble() ?? 0.0;
    data['advancePaid'] = data['advance_amount'];

    // Lining & Aster inventory fields from SQLite
    data['astar_required'] = m['astar_required'];
    data['astar_source'] = m['astar_source'];
    data['astar_cost'] = (m['astar_cost'] as num?)?.toDouble() ?? 0.0;
    data['material_cost'] = (m['material_cost'] as num?)?.toDouble() ?? 0.0;

    double inventoryTotal = 0.0;
    if (liningItems.isNotEmpty) {
      final firstLining = liningItems.first;
      data['needsAster'] = true;
      final q = (firstLining['quantity'] as num?)?.toDouble() ?? 1.0;
      final p = (firstLining['unit_price'] as num?)?.toDouble() ?? 0.0;
      data['asterQuantity'] = q;
      data['asterSellingPrice'] = p;
      data['asterItemName'] = firstLining['material_type'] ?? 'Lining Stock';
      inventoryTotal = q * p;
    } else if (m['astar_required'] == 1 || (m['astar_cost'] as num? ?? 0) > 0) {
      data['needsAster'] = true;
      data['asterQuantity'] = 1.0;
      data['asterSellingPrice'] = (m['astar_cost'] as num?)?.toDouble() ?? 0.0;
      data['asterItemName'] =
          (m['astar_source'] != null && m['astar_source'] != 'Customer')
          ? m['astar_source']
          : 'Lining Material';
      inventoryTotal = data['asterSellingPrice'];
    }

    final rawPrice = (m['total_amount'] as num?)?.toDouble() ?? 0.0;
    final totalBill = rawPrice + inventoryTotal;
    final advancePaid = (m['advance_amount'] as num?)?.toDouble() ?? 0.0;

    // Payment mock including inventory costs
    data['payment'] = {
      'totalAmount': totalBill,
      'paidAmount': advancePaid,
      'balanceAmount': (totalBill - advancePaid).clamp(0.0, double.infinity),
    };

    // Default empty lists for relation population
    data['assignedKarigar'] = null;
    data['assignedMachine'] = null;
    data['asterInventoryItem'] = null;
    data['notes'] = [];

    // Outsourcing / Delegation fields
    data['delegatedToShopId'] = m['delegated_to_shop_id'];
    data['delegatedToShopName'] = m['delegated_to_shop_name'];
    data['delegatedToPhone'] = m['delegated_to_phone'];
    data['delegationStatus'] = m['delegation_status'];
    data['delegatedNotes'] = m['delegated_notes'];
    data['originShopName'] = m['origin_shop_name'];
    data['originPhone'] = m['origin_phone'];
    data['delegatedCost'] = (m['delegated_cost'] as num?)?.toDouble() ?? 0.0;
    data['delegated_cost'] = data['delegatedCost'];

    // Try to parse style attributes
    if (m['style_attributes_json'] != null) {
      try {
        data['styleAttributes'] = jsonDecode(m['style_attributes_json']);
      } catch (e) {
        data['styleAttributes'] = {};
      }
    }

    return data;
  }
}

class _EditOrderResult {
  final double price;
  final DateTime dueDate;

  const _EditOrderResult({required this.price, required this.dueDate});
}

class _EditOrderBottomSheet extends StatefulWidget {
  final double initialPrice;
  final DateTime initialDueDate;

  const _EditOrderBottomSheet({
    required this.initialPrice,
    required this.initialDueDate,
  });

  @override
  State<_EditOrderBottomSheet> createState() => _EditOrderBottomSheetState();
}

class _EditOrderBottomSheetState extends State<_EditOrderBottomSheet> {
  late final TextEditingController _priceController;
  late DateTime _dueDate;

  @override
  void initState() {
    super.initState();
    _priceController = TextEditingController(
      text: widget.initialPrice > 0
          ? widget.initialPrice.toStringAsFixed(0)
          : '0',
    );
    _dueDate = widget.initialDueDate;
  }

  @override
  void dispose() {
    _priceController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Edit Order Details',
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),

            // Price
            TextField(
              controller: _priceController,
              keyboardType: TextInputType.number,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(labelText: 'Total Price (₹)'),
            ),
            const SizedBox(height: 12),

            // Due Date Selector
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Delivery Date',
                style: TextStyle(color: AppTheme.darkGrey, fontSize: 12),
              ),
              subtitle: Text(
                DateFormat('dd MMMM yyyy (EEEE)').format(_dueDate),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
              trailing: const Icon(
                Icons.calendar_today,
                color: AppTheme.brandPurple,
              ),
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _dueDate,
                  firstDate: DateTime.now().subtract(const Duration(days: 365)),
                  lastDate: DateTime.now().add(const Duration(days: 365)),
                );
                if (picked != null) {
                  setState(() => _dueDate = picked);
                }
              },
            ),
            const SizedBox(height: 24),

            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.brandPurple,
              ),
              onPressed: () {
                final parsed = double.tryParse(_priceController.text) ?? 0.0;
                Navigator.pop(
                  context,
                  _EditOrderResult(price: parsed, dueDate: _dueDate),
                );
              },
              child: const Text(
                'Save Changes',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
