import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:stitchcraft/core/services/auth_service.dart';
import 'package:stitchcraft/core/services/database_service.dart';
import 'package:stitchcraft/core/services/local_db_service.dart';
import 'package:stitchcraft/core/services/whatsapp_service.dart';
import 'package:stitchcraft/core/theme/app_theme.dart';
import 'package:stitchcraft/core/utils/currency_utils.dart';
import 'package:stitchcraft/core/widgets/custom_app_bar.dart';
import 'package:stitchcraft/core/widgets/neo_card.dart';
import 'package:stitchcraft/core/widgets/record_payment_sheet.dart';
import 'package:stitchcraft/core/localization/app_localizations_extension.dart';

class KhataScreen extends StatefulWidget {
  final int initialTabIndex;
  final bool isTab;
  const KhataScreen({super.key, this.initialTabIndex = 0, this.isTab = false});

  @override
  State<KhataScreen> createState() => _KhataScreenState();
}

class _KhataScreenState extends State<KhataScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _localDb = LocalDatabaseService();
  final _searchController = TextEditingController();

  bool _isLoading = true;
  bool _isOffline = false;
  String _searchQuery = '';

  double _totalBilled = 0;
  double _totalCollected = 0;
  double _totalPending = 0;

  List<Map<String, dynamic>> _pendingOrders = [];
  List<Map<String, dynamic>> _paymentHistory = [];
  StreamSubscription<void>? _orderSub;

  @override
  void initState() {
    super.initState();
    final safeIndex = widget.initialTabIndex.clamp(0, 1);
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: safeIndex,
    );
    _loadData();
    _orderSub = DatabaseService.orderSignal.stream.listen((_) {
      if (mounted) _loadData();
    });
  }

  @override
  void dispose() {
    _orderSub?.cancel();
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    if (mounted) setState(() => _isLoading = true);

    try {
      final token = await AuthService().getToken();
      if (token != null && token.isNotEmpty) {
        final headers = {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        };

        final responses = await Future.wait([
          http
              .get(Uri.parse('${AuthService.baseUrl}/orders'), headers: headers)
              .timeout(const Duration(seconds: 10)),
          http
              .get(Uri.parse('${AuthService.baseUrl}/customers'),
                  headers: headers)
              .timeout(const Duration(seconds: 10)),
          http
              .get(Uri.parse('${AuthService.baseUrl}/balances?limit=200'),
                  headers: headers)
              .timeout(const Duration(seconds: 10)),
          http
              .get(Uri.parse('${AuthService.baseUrl}/payments'),
                  headers: headers)
              .timeout(const Duration(seconds: 10)),
        ]);

        if (responses[0].statusCode == 200 &&
            responses[2].statusCode == 200) {
          final ordersDec = json.decode(responses[0].body);
          final ordersRaw = (ordersDec is Map &&
                  ordersDec['data'] is Map &&
                  ordersDec['data']['orders'] is List)
              ? ordersDec['data']['orders'] as List
              : const [];

          final Map<String, Map<String, dynamic>> orderById = {};
          for (final o in ordersRaw) {
            if (o is Map && o['id'] != null) {
              orderById[o['id'].toString()] = Map<String, dynamic>.from(o);
            }
          }

          final Map<String, Map<String, dynamic>> customerById = {};
          if (responses[1].statusCode == 200) {
            final custDec = json.decode(responses[1].body);
            final custRaw = (custDec is Map &&
                    custDec['data'] is Map &&
                    custDec['data']['customers'] is List)
                ? custDec['data']['customers'] as List
                : const [];
            for (final c in custRaw) {
              if (c is Map && c['id'] != null) {
                customerById[c['id'].toString()] =
                    Map<String, dynamic>.from(c);
              }
            }
          }

          final balDec = json.decode(responses[2].body);
          final balRaw = (balDec is Map &&
                  balDec['data'] is Map &&
                  balDec['data']['balances'] is List)
              ? balDec['data']['balances'] as List
              : const [];

          double billedPaise = 0;
          double paidPaise = 0;
          double pendingPaise = 0;
          final List<Map<String, dynamic>> pending = [];

          for (final b in balRaw) {
            if (b is! Map) continue;
            final oid = (b['order_id'] ?? '').toString();
            final order = orderById[oid];
            if (order == null) continue; // skip deleted orders

            final totalP = (b['total_paise'] as num?)?.toDouble() ??
                (order['total_paise'] as num?)?.toDouble() ??
                0.0;
            final balP = (b['balance_paise'] as num?)?.toDouble() ?? 0.0;
            final pP = (totalP - balP).clamp(0.0, totalP);

            billedPaise += totalP;
            paidPaise += pP;
            if (balP > 0) pendingPaise += balP;

            final custId = (order['customer_id'] ?? '').toString();
            final cust = customerById[custId];
            final tagNo = order['tag_no'] ?? order['tagNo'];
            final tagStr = tagNo != null
                ? '#$tagNo'
                : 'ORD-${oid.length >= 6 ? oid.substring(0, 6).toUpperCase() : oid.toUpperCase()}';

            if (balP > 0) {
              pending.add({
                'id': oid,
                'order_tag': tagStr,
                'tag_no': tagNo,
                'customer_id': custId,
                'customer_name': (cust?['name'] ?? 'Customer').toString(),
                'customer_phone': (cust?['phone'] ?? '').toString(),
                'ordered_on': (order['ordered_on'] ?? order['created_at'] ?? '')
                    .toString(),
                'total_amount': totalP / 100.0,
                'paid_amount': pP / 100.0,
                'balance_amount': balP / 100.0,
              });
            }
          }

          pending.sort((a, b) => ((b['balance_amount'] as num).toDouble())
              .compareTo((a['balance_amount'] as num).toDouble()));

          final List<Map<String, dynamic>> history = [];
          if (responses[3].statusCode == 200) {
            final payDec = json.decode(responses[3].body);
            final payRaw = (payDec is Map &&
                    payDec['data'] is Map &&
                    payDec['data']['payments'] is List)
                ? payDec['data']['payments'] as List
                : const [];
            for (final p in payRaw) {
              if (p is! Map) continue;
              final oid = (p['order_id'] ?? '').toString();
              final order = orderById[oid];
              if (order == null) continue;
              final custId = (order['customer_id'] ?? '').toString();
              final cust = customerById[custId];
              final tagNo = order['tag_no'] ?? order['tagNo'];
              final tagStr = tagNo != null ? '#$tagNo' : '';
              final kind = (p['kind'] ?? 'payment').toString().toLowerCase();
              final amt = ((p['amount_paise'] as num?)?.toDouble() ?? 0.0) / 100.0;
              history.add({
                'id': (p['id'] ?? '').toString(),
                'order_id': oid,
                'order_tag': tagStr,
                'customer_name': (cust?['name'] ?? 'Customer').toString(),
                'amount': amt,
                'kind': kind,
                'method': (p['method'] ?? 'cash').toString().toUpperCase(),
                'date': (p['paid_at'] ?? p['created_at'] ?? '').toString(),
              });
            }
          }

          if (mounted) {
            setState(() {
              _isOffline = false;
              _totalBilled = billedPaise / 100.0;
              _totalCollected = paidPaise / 100.0;
              _totalPending = pendingPaise / 100.0;
              _pendingOrders = pending;
              _paymentHistory = history;
              _isLoading = false;
            });
          }

          // Persist fresh data to local SQLite cache in background (never overwriting pending edits)
          try {
            final prefs = await SharedPreferences.getInstance();
            final shopId = prefs.getString('shopId');
            final nowMs = DateTime.now().millisecondsSinceEpoch;

            for (final c in customerById.values) {
              final cid = (c['id'] ?? '').toString();
              if (cid.isEmpty) continue;
              if (await _localDb.hasPendingMutation('customers', cid)) continue;
              await _localDb.insertRecord('customers', {
                'id': cid,
                'name': (c['name'] ?? 'Customer').toString(),
                'phone': (c['phone'] ?? '').toString(),
                'email': (c['email'] ?? '').toString(),
                'shop_id': shopId,
                'sync_status': 0,
                'updated_at': nowMs,
              }, fromRepository: true);
            }

            for (final b in balRaw) {
              if (b is! Map) continue;
              final oid = (b['order_id'] ?? '').toString();
              final order = orderById[oid];
              if (order == null) continue;
              if (await _localDb.hasPendingMutation('orders', oid)) continue;
              final totalP = (b['total_paise'] as num?)?.toDouble() ??
                  (order['total_paise'] as num?)?.toDouble() ??
                  0.0;
              final balP = (b['balance_paise'] as num?)?.toDouble() ?? 0.0;
              final pP = (totalP - balP).clamp(0.0, totalP);
              final custId = (order['customer_id'] ?? '').toString();
              final cust = customerById[custId];
              final rawDate =
                  (order['ordered_on'] ?? order['created_at'])?.toString();
              final orderDateMs = rawDate != null
                  ? (DateTime.tryParse(rawDate)?.millisecondsSinceEpoch ??
                      nowMs)
                  : nowMs;
              final rawTag = order['tag_no'] ?? order['tagNo'];
              final parsedTag = rawTag is int
                  ? rawTag
                  : (rawTag != null ? int.tryParse(rawTag.toString()) : null);
              await _localDb.insertRecord('orders', {
                'id': oid,
                'customer_id': custId,
                'customer_name': (cust?['name'] ?? 'Customer').toString(),
                'order_date': orderDateMs,
                'due_date': orderDateMs,
                'status': (order['status'] ?? 'pending').toString(),
                'total_amount': totalP / 100.0,
                'advance_amount': pP / 100.0,
                'tag_no': ?parsedTag,
                'shop_id': shopId,
                'sync_status': 0,
                'updated_at': nowMs,
              }, fromRepository: true);
            }

            for (final h in history) {
              final pid = (h['id'] ?? '').toString();
              final oid = (h['order_id'] ?? '').toString();
              if (pid.isEmpty || oid.isEmpty) continue;
              // Guard foreign key constraint: only cache payment if its parent order exists locally
              final localOrder = await _localDb.getRecordById('orders', oid);
              if (localOrder == null) continue;
              final dateStr = (h['date'] ?? '').toString();
              final dateMs = DateTime.tryParse(dateStr)?.millisecondsSinceEpoch ??
                  nowMs;
              await _localDb.insertRecord('order_payments', {
                'id': pid,
                'order_id': oid,
                'amount': (h['amount'] as num?)?.toDouble() ?? 0.0,
                'payment_method': (h['method'] ?? 'CASH').toString(),
                'date': dateMs,
                'shop_id': shopId,
                'sync_status': 0,
                'updated_at': nowMs,
              }, fromRepository: true);
            }
          } catch (cacheErr) {
            debugPrint('Payments local cache write note: $cacheErr');
          }
          return;
        }
      }
    } catch (e) {
      debugPrint('Payments live fetch fallback: $e');
    }

    // Offline fallback from SQLite cache
    try {
      final prefs = await SharedPreferences.getInstance();
      final shopId = prefs.getString('shopId');
      final orders = await _localDb.getAllOrders(shopId: shopId);
      final localPayments = await _localDb.getAllPayments(shopId: shopId);
      double billed = 0;
      double collected = 0;
      double pendingSum = 0;
      final List<Map<String, dynamic>> pending = [];
      final Map<String, Map<String, dynamic>> localOrderById = {};

      for (final o in orders) {
        final oid = (o['id'] ?? '').toString();
        if (oid.isNotEmpty) localOrderById[oid] = o;
        final status = (o['status'] ?? '').toString().toLowerCase();
        if (status == 'cancelled') continue;
        final total = (o['total_amount'] as num?)?.toDouble() ?? 0.0;
        final paid = (o['advance_amount'] as num?)?.toDouble() ?? 0.0;
        final bal = (total - paid).clamp(0.0, double.infinity);
        billed += total;
        collected += paid;
        if (bal > 0.01) {
          pendingSum += bal;
          final localTag = o['tag_no'];
          pending.add({
            'id': oid,
            'tag_no': localTag,
            'order_tag': localTag != null
                ? '#$localTag'
                : (oid.length >= 6
                    ? '#${oid.substring(0, 6).toUpperCase()}'
                    : oid),
            'customer_name': (o['customer_name'] ?? 'Customer').toString(),
            'customer_phone': '',
            'total_amount': total,
            'paid_amount': paid,
            'balance_amount': bal,
          });
        }
      }

      final List<Map<String, dynamic>> localHistory = [];
      for (final p in localPayments) {
        final oid = (p['order_id'] ?? '').toString();
        final order = localOrderById[oid];
        final localTag = order?['tag_no'];
        final dateVal = p['date'];
        final dateIso = dateVal is int
            ? DateTime.fromMillisecondsSinceEpoch(dateVal).toIso8601String()
            : (dateVal?.toString() ?? '');
        localHistory.add({
          'id': (p['id'] ?? '').toString(),
          'order_id': oid,
          'order_tag': localTag != null
              ? '#$localTag'
              : (oid.length >= 6
                  ? '#${oid.substring(0, 6).toUpperCase()}'
                  : ''),
          'customer_name':
              (order?['customer_name'] ?? 'Customer').toString(),
          'amount': (p['amount'] as num?)?.toDouble() ?? 0.0,
          'kind': 'payment',
          'method': (p['payment_method'] ?? 'CASH').toString().toUpperCase(),
          'date': dateIso,
          'sync_status': p['sync_status'] ?? 0,
        });
      }

      if (mounted) {
        setState(() {
          _isOffline = true;
          _totalBilled = billed;
          _totalCollected = collected;
          _totalPending = pendingSum;
          _pendingOrders = pending;
          _paymentHistory = localHistory;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('Payments local fallback error: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _collectPayment(Map<String, dynamic> item) async {
    final orderId = (item['id'] ?? '').toString();
    final customerName = (item['customer_name'] ?? 'Customer').toString();
    final balance = (item['balance_amount'] as num?)?.toDouble() ?? 0.0;
    if (orderId.isEmpty || balance <= 0) return;

    final result = await showModalBottomSheet<PaymentResult>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => RecordPaymentSheet(
        customerName: '$customerName (${item['order_tag']})',
        balance: balance,
      ),
    );

    if (result == null || result.amount <= 0) return;
    if (!mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    final normalizedMethod = result.method.trim().toLowerCase() == 'online'
        ? 'upi'
        : result.method.trim().toLowerCase();
    final amountPaise = (result.amount * 100).round();
    final idemKey = 'pay_${orderId}_${DateTime.now().millisecondsSinceEpoch}';

    try {
      final token = await AuthService().getToken();
      if (token == null || token.isEmpty) {
        throw Exception('Please sign in again to record payments.');
      }

      final response = await http
          .post(
            Uri.parse('${AuthService.baseUrl}/orders/$orderId/payments'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
              'Idempotency-Key': idemKey,
            },
            body: json.encode({
              'kind': 'payment',
              'amountPaise': amountPaise,
              'method': normalizedMethod,
            }),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode != 200 && response.statusCode != 201) {
        String msg = 'Failed to record payment (${response.statusCode})';
        try {
          final err = json.decode(response.body);
          msg = err['error']?['message'] ?? err['message'] ?? msg;
        } catch (_) {}
        throw Exception(msg);
      }

      // Mirror into local cache for instant consistency across screens
      try {
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        final prefs = await SharedPreferences.getInstance();
        final shopId = prefs.getString('shopId');
        await _localDb.insertPayment({
          'id': const Uuid().v4(),
          'order_id': orderId,
          'amount': result.amount,
          'payment_method': normalizedMethod,
          'date': nowMs,
          'shop_id': shopId,
          'sync_status': 0,
          'updated_at': nowMs,
        });
        DatabaseService.orderSignal.add(null);
      } catch (_) {}

      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Collected ${CurrencyUtils.formatINR(result.amount)} from $customerName!',
          ),
          backgroundColor: AppTheme.trustGreen,
        ),
      );
      await _loadData();
    } on TimeoutException {
      await _queueOfflinePayment(
        orderId: orderId,
        customerName: customerName,
        amount: result.amount,
        amountPaise: amountPaise,
        normalizedMethod: normalizedMethod,
        idemKey: idemKey,
        messenger: messenger,
      );
    } on SocketException {
      await _queueOfflinePayment(
        orderId: orderId,
        customerName: customerName,
        amount: result.amount,
        amountPaise: amountPaise,
        normalizedMethod: normalizedMethod,
        idemKey: idemKey,
        messenger: messenger,
      );
    } on http.ClientException {
      await _queueOfflinePayment(
        orderId: orderId,
        customerName: customerName,
        amount: result.amount,
        amountPaise: amountPaise,
        normalizedMethod: normalizedMethod,
        idemKey: idemKey,
        messenger: messenger,
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: AppTheme.alertRed,
        ),
      );
    }
  }

  Future<void> _queueOfflinePayment({
    required String orderId,
    required String customerName,
    required double amount,
    required int amountPaise,
    required String normalizedMethod,
    required String idemKey,
    required ScaffoldMessengerState messenger,
  }) async {
    try {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final prefs = await SharedPreferences.getInstance();
      final shopId = prefs.getString('shopId') ?? '';

      await _localDb.executeAtomicMutation(
        shopId: shopId,
        entityType: 'orders',
        entityId: orderId,
        operation: 'payment',
        entityData: {
          'id': const Uuid().v4(),
          'order_id': orderId,
          'amount': amount,
          'payment_method': normalizedMethod,
          'date': nowMs,
          'shop_id': shopId,
          'sync_status': 1,
          'updated_at': nowMs,
        },
        payload: {
          'kind': 'payment',
          'amountPaise': amountPaise,
          'method': normalizedMethod,
        },
        clientMutationId: idemKey,
      );

      final existingOrder = await _localDb.getRecordById('orders', orderId);
      if (existingOrder != null) {
        final currentPaid =
            (existingOrder['advance_amount'] as num?)?.toDouble() ?? 0.0;
        await _localDb.updateRecord(
          'orders',
          orderId,
          {'advance_amount': currentPaid + amount, 'updated_at': nowMs},
          fromRepository: true,
        );
      }

      DatabaseService.orderSignal.add(null);

      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Offline: Saved ${CurrencyUtils.formatINR(amount)} for $customerName. It will sync when you are back online.',
          ),
          backgroundColor: AppTheme.warmAmber,
        ),
      );
      await _loadData();
    } catch (queueError) {
      debugPrint('Failed to queue offline payment: $queueError');
      messenger.showSnackBar(
        SnackBar(
          content: const Text(
            'No internet connection. Please reconnect and try again.',
          ),
          backgroundColor: AppTheme.alertRed,
        ),
      );
    }
  }

  List<Map<String, dynamic>> get _filteredPending {
    if (_searchQuery.trim().isEmpty) return _pendingOrders;
    final q = _searchQuery.trim().toLowerCase();
    return _pendingOrders.where((o) {
      final name = (o['customer_name'] ?? '').toString().toLowerCase();
      final tag = (o['order_tag'] ?? '').toString().toLowerCase();
      final id = (o['id'] ?? '').toString().toLowerCase();
      return name.contains(q) || tag.contains(q) || id.contains(q);
    }).toList();
  }

  List<Map<String, dynamic>> get _filteredHistory {
    if (_searchQuery.trim().isEmpty) return _paymentHistory;
    final q = _searchQuery.trim().toLowerCase();
    return _paymentHistory.where((p) {
      final name = (p['customer_name'] ?? '').toString().toLowerCase();
      final tag = (p['order_tag'] ?? '').toString().toLowerCase();
      final method = (p['method'] ?? '').toString().toLowerCase();
      return name.contains(q) || tag.contains(q) || method.contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: CustomAppBar(
        title: context.loc.payments,
        automaticallyImplyLeading: !widget.isTab,
        bottom: TabBar(
          controller: _tabController,
          labelColor: theme.colorScheme.primary,
          indicatorColor: theme.colorScheme.primary,
          unselectedLabelColor: theme.colorScheme.onSurfaceVariant,
          tabs: [
            Tab(text: 'To Collect (${_pendingOrders.length})'),
            Tab(text: 'History (${_paymentHistory.length})'),
          ],
        ),
      ),
      body: Column(
        children: [
          // Summary Strip
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                _summaryTile(
                  theme,
                  'To Collect',
                  CurrencyUtils.formatINR(_totalPending, showDecimals: false),
                  AppTheme.alertRed,
                ),
                const SizedBox(width: 8),
                _summaryTile(
                  theme,
                  'Collected',
                  CurrencyUtils.formatINR(_totalCollected, showDecimals: false),
                  AppTheme.trustGreen,
                ),
                const SizedBox(width: 8),
                _summaryTile(
                  theme,
                  'Total',
                  CurrencyUtils.formatINR(_totalBilled, showDecimals: false),
                  AppTheme.brandPurple,
                ),
              ],
            ),
          ),

          if (_isOffline)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppTheme.safetyOrange.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Text(
                  'Offline — showing cached balances. Pull to refresh when online.',
                  style: TextStyle(fontSize: 11, color: AppTheme.safetyOrange),
                ),
              ),
            ),

          // Search
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
            child: TextField(
              controller: _searchController,
              onChanged: (v) => setState(() => _searchQuery = v),
              decoration: InputDecoration(
                hintText: 'Search by #tag, customer, or method...',
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                    : null,
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),

          // Tabs
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : TabBarView(
                    controller: _tabController,
                    children: [
                      _buildPendingTab(theme),
                      _buildHistoryTab(theme),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _summaryTile(
    ThemeData theme,
    String label,
    String value,
    Color accent,
  ) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: theme.cardTheme.color ?? AppTheme.darkCard,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: accent.withValues(alpha: 0.25),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w700,
                color: AppTheme.darkGrey,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: accent,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPendingTab(ThemeData theme) {
    final items = _filteredPending;
    return RefreshIndicator(
      onRefresh: _loadData,
      color: AppTheme.brandPurple,
      child: items.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [
                SizedBox(height: 80),
                Icon(Icons.check_circle_outline,
                    size: 56, color: AppTheme.trustGreen),
                SizedBox(height: 12),
                Center(
                  child: Text(
                    'All caught up! No pending balances.',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                ),
              ],
            )
          : ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                16,
                4,
                16,
                widget.isTab ? 96 : 24,
              ),
              itemCount: items.length,
              itemBuilder: (context, idx) {
                final item = items[idx];
                final total = (item['total_amount'] as num).toDouble();
                final paid = (item['paid_amount'] as num).toDouble();
                final bal = (item['balance_amount'] as num).toDouble();
                final ratio = total > 0 ? (paid / total).clamp(0.0, 1.0) : 0.0;
                final phone = (item['customer_phone'] ?? '').toString();

                return NeoCard(
                  onTap: () async {
                    await Navigator.pushNamed(
                      context,
                      '/order_details',
                      arguments: item['id'],
                    );
                    _loadData();
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: AppTheme.brandPurple
                                    .withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                item['order_tag'].toString(),
                                style: const TextStyle(
                                  color: AppTheme.brandPurple,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                item['customer_name'].toString(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            Text(
                              CurrencyUtils.formatINR(bal, showDecimals: false),
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                                color: AppTheme.alertRed,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: ratio,
                            minHeight: 6,
                            backgroundColor:
                                theme.colorScheme.outline.withValues(alpha: 0.2),
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              AppTheme.trustGreen,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Paid ${CurrencyUtils.formatINR(paid, showDecimals: false)} of ${CurrencyUtils.formatINR(total, showDecimals: false)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppTheme.darkGrey,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: () => _collectPayment(item),
                                icon: const Icon(Icons.payments_outlined,
                                    size: 18),
                                label: const Text('Collect Payment'),
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppTheme.trustGreen,
                                  foregroundColor: Colors.white,
                                  minimumSize: const Size(0, 42),
                                ),
                              ),
                            ),
                            if (phone.trim().isNotEmpty) ...[
                              const SizedBox(width: 8),
                              IconButton.outlined(
                                tooltip: 'WhatsApp Reminder',
                                onPressed: () async {
                                  final lang =
                                      Localizations.localeOf(context)
                                          .languageCode;
                                  final msg = WhatsAppService
                                      .buildPaymentReminderMessage(
                                    customerName:
                                        item['customer_name'].toString(),
                                    orderId: item['order_tag'].toString(),
                                    balanceAmount: bal,
                                    languageCode: lang,
                                  );
                                  await WhatsAppService().openWhatsApp(
                                    phoneNumber: phone,
                                    message: msg,
                                  );
                                },
                                icon: const Icon(Icons.chat_outlined,
                                    color: AppTheme.trustGreen, size: 20),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }

  Widget _buildHistoryTab(ThemeData theme) {
    final items = _filteredHistory;
    return RefreshIndicator(
      onRefresh: _loadData,
      color: AppTheme.brandPurple,
      child: items.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [
                SizedBox(height: 80),
                Icon(Icons.receipt_long_outlined,
                    size: 56, color: AppTheme.darkGrey),
                SizedBox(height: 12),
                Center(
                  child: Text(
                    'No payments recorded yet.',
                    style: TextStyle(color: AppTheme.darkGrey),
                  ),
                ),
              ],
            )
          : ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                16,
                4,
                16,
                widget.isTab ? 96 : 24,
              ),
              itemCount: items.length,
              itemBuilder: (context, idx) {
                final p = items[idx];
                final isRefund = p['kind'] == 'refund';
                final dt = DateTime.tryParse(p['date'].toString());
                final dateStr = dt != null
                    ? DateFormat('dd MMM, hh:mm a').format(dt.toLocal())
                    : '';
                return NeoCard(
                  onTap: () async {
                    await Navigator.pushNamed(
                      context,
                      '/order_details',
                      arguments: p['order_id'],
                    );
                    _loadData();
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: (isRefund
                                  ? AppTheme.alertRed
                                  : AppTheme.trustGreen)
                              .withValues(alpha: 0.14),
                          child: Icon(
                            isRefund ? Icons.undo : Icons.arrow_downward,
                            color: isRefund
                                ? AppTheme.alertRed
                                : AppTheme.trustGreen,
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${p['customer_name']} ${p['order_tag']}'
                                    .trim(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${p['method']}${dateStr.isNotEmpty ? ' • $dateStr' : ''}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppTheme.darkGrey,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          '${isRefund ? '-' : '+'}${CurrencyUtils.formatINR((p['amount'] as num).toDouble(), showDecimals: false)}',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: isRefund
                                ? AppTheme.alertRed
                                : AppTheme.trustGreen,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
