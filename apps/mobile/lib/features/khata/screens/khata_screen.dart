import 'dart:async';
import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:stitchcraft/core/services/database_service.dart';
import 'package:stitchcraft/core/services/local_db_service.dart';
import 'package:stitchcraft/core/services/sync_service.dart';
import 'package:stitchcraft/core/services/whatsapp_service.dart';
import 'package:stitchcraft/core/theme/design_tokens.dart';
import 'package:stitchcraft/core/utils/currency_utils.dart';
import 'package:stitchcraft/core/utils/date_ist.dart';
import 'package:stitchcraft/core/widgets/primary_button.dart';

/// Money screen per docs/StitchCraft mobile app build document.md (Section 5.7):
/// - To collect: families/orders with a balance, with Collect and Remind buttons.
/// - History: every payment and refund grouped by day with a daily total.
/// - Summary: collected today, this week, and this month.
/// - Reads and writes exclusively through local encrypted SQLite.
class KhataScreen extends StatefulWidget {
  final int initialTabIndex;
  final bool isTab;
  const KhataScreen({super.key, this.initialTabIndex = 0, this.isTab = false});

  @override
  State<KhataScreen> createState() => _KhataScreenState();
}

class _KhataScreenState extends State<KhataScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _localDb = LocalDatabaseService();
  final _uuid = const Uuid();

  bool _isLoading = true;
  String _shopId = '';

  int _todayPaise = 0;
  int _weekPaise = 0;
  int _monthPaise = 0;

  List<Map<String, dynamic>> _toCollect = [];
  Map<String, List<Map<String, dynamic>>> _historyByDay = {};
  Map<String, int> _dailyTotalsPaise = {};

  StreamSubscription<void>? _orderSub;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 2),
    );
    _loadFromLocalDb();
    _orderSub = DatabaseService.orderSignal.stream.listen((_) {
      if (mounted) _loadFromLocalDb();
    });
  }

  @override
  void dispose() {
    _orderSub?.cancel();
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadFromLocalDb() async {
    final prefs = await SharedPreferences.getInstance();
    final shopId = prefs.getString('shopId') ?? '';

    final toCollect = <Map<String, dynamic>>[];
    final historyByDay = <String, List<Map<String, dynamic>>>{};
    final dailyTotals = <String, int>{};

    int todayPaise = 0;
    int weekPaise = 0;
    int monthPaise = 0;

    final nowIst = IstDate.nowIst();
    final todayIso = IstDate.formatIso(nowIst);
    final weekStartIso =
        IstDate.formatIso(nowIst.subtract(Duration(days: nowIst.weekday - 1)));
    final monthPrefix = todayIso.substring(0, 7); // YYYY-MM

    try {
      final db = await _localDb.database;
      if (db != null) {
        // 1. Orders with positive balance (derived strictly from orders - payments)
        final owedRows = await db.rawQuery('''
          SELECT
            o.id AS order_id,
            o.order_number,
            o.total_paise,
            c.name AS customer_name,
            COALESCE(h.family_name, c.name) AS family_name,
            COALESCE(c.phone, h.phone, '') AS phone,
            MAX(0, o.total_paise - COALESCE((
              SELECT SUM(CASE WHEN p.kind = 'refund' THEN -p.amount_paise ELSE p.amount_paise END)
              FROM payments p
              WHERE p.order_id = o.id
            ), 0)) AS balance_paise
          FROM orders o
          JOIN customers c ON c.id = o.customer_id
          LEFT JOIN households h ON h.id = c.household_id
          WHERE o.deleted_at IS NULL
            AND o.cancelled_at IS NULL
            ${shopId.isNotEmpty ? 'AND o.shop_id = ?' : ''}
          ORDER BY o.ordered_on ASC
        ''', shopId.isNotEmpty ? [shopId] : null);

        for (final row in owedRows) {
          final bal = (row['balance_paise'] as num?)?.toInt() ?? 0;
          if (bal > 0) {
            toCollect.add(row);
          }
        }

        // 2. Payment history grouped by IST day (exclude deleted orders)
        final payRows = await db.rawQuery('''
          SELECT
            p.*,
            o.order_number,
            c.name AS customer_name,
            COALESCE(h.family_name, c.name) AS family_name
          FROM payments p
          INNER JOIN orders o ON o.id = p.order_id AND o.deleted_at IS NULL
          LEFT JOIN customers c ON c.id = o.customer_id
          LEFT JOIN households h ON h.id = c.household_id
          ${shopId.isNotEmpty ? 'WHERE p.shop_id = ?' : ''}
          ORDER BY p.paid_at DESC
        ''', shopId.isNotEmpty ? [shopId] : null);

        for (final p in payRows) {
          final rawPaidAt = (p['paid_at'] ?? '').toString();
          String dayIso = todayIso;
          if (rawPaidAt.length >= 10) {
            dayIso = rawPaidAt.substring(0, 10);
          }
          final amount = (p['amount_paise'] as num?)?.toInt() ?? 0;
          final isRefund = (p['kind'] ?? '').toString().toLowerCase() == 'refund';
          final signed = isRefund ? -amount : amount;

          historyByDay.putIfAbsent(dayIso, () => []).add(p);
          dailyTotals[dayIso] = (dailyTotals[dayIso] ?? 0) + signed;

          if (dayIso == todayIso) todayPaise += signed;
          if (dayIso.compareTo(weekStartIso) >= 0) weekPaise += signed;
          if (dayIso.startsWith(monthPrefix)) monthPaise += signed;
        }
      }
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _shopId = shopId;
      _toCollect = toCollect;
      _historyByDay = historyByDay;
      _dailyTotalsPaise = dailyTotals;
      _todayPaise = todayPaise;
      _weekPaise = weekPaise;
      _monthPaise = monthPaise;
      _isLoading = false;
    });
  }

  Future<void> _showCollectSheet(Map<String, dynamic> row) async {
    final orderId = (row['order_id'] ?? '').toString();
    final balancePaise = (row['balance_paise'] as num?)?.toInt() ?? 0;
    final familyName = (row['family_name'] ?? 'Customer').toString();
    final amountCtrl = TextEditingController(
      text: (balancePaise / 100.0).toStringAsFixed(balancePaise % 100 == 0 ? 0 : 2),
    );
    String method = 'cash';
    String? errorText;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Padding(
              padding: EdgeInsets.only(
                left: AppSpacing.medium,
                right: AppSpacing.medium,
                top: AppSpacing.medium,
                bottom:
                    MediaQuery.of(ctx).viewInsets.bottom + AppSpacing.medium,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Collect from $familyName',
                    style: Theme.of(ctx).textTheme.titleMedium,
                  ),
                  const SizedBox(height: AppSpacing.xSmall),
                  Text(
                    'Balance: ${CurrencyUtils.formatINR(balancePaise / 100.0)}',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: AppSpacing.medium),
                  TextField(
                    controller: amountCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Amount (₹)',
                      errorText: errorText,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.insideCard),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: const Text('Cash'),
                          selected: method == 'cash',
                          onSelected: (_) =>
                              setSheetState(() => method = 'cash'),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.small),
                      Expanded(
                        child: ChoiceChip(
                          label: const Text('UPI'),
                          selected: method == 'upi',
                          onSelected: (_) =>
                              setSheetState(() => method = 'upi'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.medium),
                  PrimaryButton(
                    text: 'Record payment',
                    onPressed: () async {
                      final rupees =
                          double.tryParse(amountCtrl.text.trim()) ?? 0;
                      final paise = (rupees * 100).round();
                      if (paise <= 0) {
                        setSheetState(
                            () => errorText = 'Enter an amount above 0');
                        return;
                      }
                      if (paise > balancePaise) {
                        setSheetState(() =>
                            errorText = 'Amount cannot be more than balance');
                        return;
                      }

                      final db = await _localDb.database;
                      if (db != null) {
                        final nowMs = DateTime.now().millisecondsSinceEpoch;
                        final nowIso = DateTime.now().toUtc().toIso8601String();
                        final paidDayIso = IstDate.todayIso();
                        final id = _uuid.v4();
                        final shopId = _shopId.isNotEmpty ? _shopId : '';

                        await db.transaction((txn) async {
                          await txn.insert('payments', {
                            'id': id,
                            'shop_id': shopId,
                            'order_id': orderId,
                            'kind': 'payment',
                            'amount_paise': paise,
                            'method': method,
                            'paid_at': '${paidDayIso}T${nowIso.substring(11)}',
                            'version': 1,
                            'seq': 0,
                            'sync_status': 1,
                            'created_at': nowMs,
                            'updated_at': nowMs,
                          });
                          final mutId = _uuid.v4();
                          await txn.insert('mutation_outbox', {
                            'id': mutId,
                            'shop_id': shopId,
                            'entity_type': 'payments',
                            'entity_id': id,
                            'operation': 'create',
                            'payload': jsonEncode({
                              'id': id,
                              'order_id': orderId,
                              'kind': 'payment',
                              'amount_paise': paise,
                              'method': method,
                              'paid_at': '${paidDayIso}T${nowIso.substring(11)}',
                            }),
                            'base_version': 1,
                            'client_mutation_id': mutId,
                            'status': 'pending',
                            'retry_count': 0,
                            'created_at': nowIso,
                            'updated_at': nowIso,
                          });
                        });
                        DatabaseService.orderSignal.add(null);
                      }
                      if (ctx.mounted) Navigator.pop(ctx, true);
                    },
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    Future.delayed(const Duration(milliseconds: 400), () {
      amountCtrl.dispose();
    });
    if (saved == true && mounted) {
      await _loadFromLocalDb();
    }
  }

  Future<void> _remindWhatsApp(Map<String, dynamic> row) async {
    final phone = (row['phone'] ?? '').toString();
    if (phone.isEmpty) return;
    final familyName = (row['family_name'] ?? 'Customer').toString();
    final bal = (row['balance_paise'] as num?)?.toInt() ?? 0;
    final orderNo = (row['order_number'] ?? '').toString();
    await WhatsAppService().openWhatsApp(
      phoneNumber: phone,
      message:
          'Namaste $familyName, pending balance for $orderNo is ${CurrencyUtils.formatINR(bal / 100.0)}. Thank you!',
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final lateColor = isDark ? AppColors.darkLate : AppColors.late;
    final doneColor = isDark ? AppColors.darkDone : AppColors.done;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        automaticallyImplyLeading: !widget.isTab,
        title: const Text('Money'),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: 'To collect'),
            Tab(text: 'History'),
            Tab(text: 'Summary'),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabController,
              children: [
                // 1. To collect
                _toCollect.isEmpty
                    ? Center(
                        child: Text(
                          'All caught up. No pending balances.',
                          style: theme.textTheme.bodySmall,
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: () async {
                          try {
                            await SyncService().syncAll();
                          } catch (_) {}
                          await _loadFromLocalDb();
                        },
                        child: ListView.separated(
                          padding: const EdgeInsets.all(AppSpacing.medium),
                          itemCount: _toCollect.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: AppSpacing.small),
                          itemBuilder: (_, index) {
                            final row = _toCollect[index];
                            final bal =
                                (row['balance_paise'] as num?)?.toInt() ?? 0;
                            final phone = (row['phone'] ?? '').toString();
                            return Container(
                              padding:
                                  const EdgeInsets.all(AppSpacing.insideCard),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surface,
                                borderRadius:
                                    BorderRadius.circular(AppRadii.card),
                                border: Border.all(
                                    color: theme.colorScheme.outline),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '${row['family_name'] ?? 'Customer'}',
                                          style: theme.textTheme.bodyLarge
                                              ?.copyWith(
                                                  fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                      Text(
                                        CurrencyUtils.formatINR(bal / 100.0),
                                        style: AppTypography.financialFigures
                                            .copyWith(color: lateColor),
                                      ),
                                    ],
                                  ),
                                  Text(
                                    '${row['customer_name'] ?? ''} • ${row['order_number'] ?? 'Order'}',
                                    style: theme.textTheme.bodySmall,
                                  ),
                                  const SizedBox(height: AppSpacing.small),
                                  Row(
                                    children: [
                                      if (phone.isNotEmpty) ...[
                                        OutlinedButton.icon(
                                          onPressed: () => _remindWhatsApp(row),
                                          icon:
                                              const Icon(Icons.chat_outlined),
                                          label: const Text('Remind'),
                                        ),
                                        const SizedBox(width: AppSpacing.small),
                                      ],
                                      Expanded(
                                        child: ElevatedButton(
                                          onPressed: () =>
                                              _showCollectSheet(row),
                                          child: const Text('Collect'),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),

                // 2. History grouped by day
                _historyByDay.isEmpty
                    ? Center(
                        child: Text(
                          'No payments recorded yet.',
                          style: theme.textTheme.bodySmall,
                        ),
                      )
                    : ListView(
                        padding: const EdgeInsets.all(AppSpacing.medium),
                        children: [
                          for (final entry in _historyByDay.entries) ...[
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  IstDate.formatIndianDisplay(entry.key),
                                  style: theme.textTheme.titleMedium,
                                ),
                                Text(
                                  CurrencyUtils.formatINR(
                                    (_dailyTotalsPaise[entry.key] ?? 0) / 100.0,
                                  ),
                                  style: AppTypography.financialFigures
                                      .copyWith(color: doneColor),
                                ),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.small),
                            for (final p in entry.value) ...[
                              Container(
                                margin: const EdgeInsets.only(
                                    bottom: AppSpacing.small),
                                padding: const EdgeInsets.all(
                                    AppSpacing.insideCard),
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.surface,
                                  borderRadius:
                                      BorderRadius.circular(AppRadii.card),
                                  border: Border.all(
                                      color: theme.colorScheme.outline),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${p['family_name'] ?? 'Customer'}',
                                            style: theme.textTheme.bodyLarge,
                                          ),
                                          Text(
                                            '${(p['method'] ?? 'cash').toString().toUpperCase()} • ${p['order_number'] ?? 'Order'}',
                                            style: theme.textTheme.bodySmall,
                                          ),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      '${(p['kind'] ?? '').toString() == 'refund' ? '-' : '+'}${CurrencyUtils.formatINR(((p['amount_paise'] as num?)?.toInt() ?? 0) / 100.0)}',
                                      style: AppTypography.financialFigures
                                          .copyWith(
                                        color:
                                            (p['kind'] ?? '').toString() ==
                                                    'refund'
                                                ? lateColor
                                                : doneColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: AppSpacing.medium),
                          ],
                        ],
                      ),

                // 3. Summary (today, this week, this month)
                ListView(
                  padding: const EdgeInsets.all(AppSpacing.medium),
                  children: [
                    _SummaryRow(
                      label: 'Collected today',
                      amountPaise: _todayPaise,
                      color: doneColor,
                    ),
                    const SizedBox(height: AppSpacing.small),
                    _SummaryRow(
                      label: 'Collected this week',
                      amountPaise: _weekPaise,
                      color: doneColor,
                    ),
                    const SizedBox(height: AppSpacing.small),
                    _SummaryRow(
                      label: 'Collected this month',
                      amountPaise: _monthPaise,
                      color: doneColor,
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  final String label;
  final int amountPaise;
  final Color color;

  const _SummaryRow({
    required this.label,
    required this.amountPaise,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.medium),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: theme.colorScheme.outline),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: theme.textTheme.bodyLarge),
          Text(
            CurrencyUtils.formatINR(amountPaise / 100.0),
            style: AppTypography.financialFigures.copyWith(color: color),
          ),
        ],
      ),
    );
  }
}
