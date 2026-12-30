import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:stitchcraft/core/services/database_service.dart';
import 'package:stitchcraft/core/services/local_db_service.dart';
import 'package:stitchcraft/core/services/sync_service.dart';
import 'package:stitchcraft/core/theme/design_tokens.dart';
import 'package:stitchcraft/core/utils/currency_utils.dart';
import 'package:stitchcraft/core/utils/date_ist.dart';
import 'package:stitchcraft/core/widgets/status_badge.dart';

/// Orders list screen per docs/StitchCraft mobile app build document.md (Section 5.3):
/// - Search by family, person, phone or tag number.
/// - Filters: Open, Late, Today, Ready, Delivered.
/// - Each row shows person & family, garments, due date, status badge and balance.
/// - Sort open orders by due date, oldest first.
/// - Reads strictly from local encrypted SQLite.
class OrderListScreen extends StatefulWidget {
  final String title;
  final String statusFilter;
  final bool isTab;

  const OrderListScreen({
    super.key,
    this.title = 'Orders',
    this.statusFilter = 'open',
    this.isTab = false,
  });

  @override
  State<OrderListScreen> createState() => _OrderListScreenState();
}

class _OrderListScreenState extends State<OrderListScreen> {
  final _localDb = LocalDatabaseService();
  final _searchCtrl = TextEditingController();

  bool _isLoading = true;
  late String _selectedFilter;
  List<Map<String, dynamic>> _orders = [];
  StreamSubscription<void>? _orderSub;

  static const _filters = [
    ('open', 'Open'),
    ('late', 'Late'),
    ('today', 'Today'),
    ('ready', 'Ready'),
    ('delivered', 'Delivered'),
  ];

  @override
  void initState() {
    super.initState();
    _selectedFilter = _normalizeFilter(widget.statusFilter);
    _loadOrders();
    _orderSub = DatabaseService.orderSignal.stream.listen((_) {
      if (mounted) _loadOrders();
    });
  }

  @override
  void dispose() {
    _orderSub?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  String _normalizeFilter(String raw) {
    final s = raw.toLowerCase();
    if (s == 'late' || s == 'today' || s == 'ready' || s == 'delivered') {
      return s;
    }
    return 'open';
  }

  Future<void> _loadOrders() async {
    final rows = <Map<String, dynamic>>[];
    try {
      final db = await _localDb.database;
      if (db != null) {
        final result = await db.rawQuery('''
          SELECT
            o.id,
            o.order_no,
            o.cancelled_at,
            c.name AS customer_name,
            COALESCE(h.family_name, c.name) AS family_name,
            COALESCE(c.phone, h.phone, '') AS phone,
            COALESCE((
              SELECT SUM(g.price_paise + g.lining_paise)
              FROM garments g
              WHERE g.order_id = o.id AND g.deleted_at IS NULL AND g.status <> 'cancelled'
            ), 0) AS total_paise,
            MAX(0, COALESCE((
              SELECT SUM(g.price_paise + g.lining_paise)
              FROM garments g
              WHERE g.order_id = o.id AND g.deleted_at IS NULL AND g.status <> 'cancelled'
            ), 0) - COALESCE((
              SELECT SUM(CASE WHEN p.kind = 'refund' THEN -p.amount_paise ELSE p.amount_paise END)
              FROM payments p
              WHERE p.order_id = o.id
            ), 0)) AS balance_paise,
            (
              SELECT GROUP_CONCAT(g.garment_type, ', ')
              FROM garments g
              WHERE g.order_id = o.id AND g.deleted_at IS NULL
            ) AS garments_summary,
            (
              SELECT MIN(g.due_date)
              FROM garments g
              WHERE g.order_id = o.id AND g.deleted_at IS NULL AND g.status != 'cancelled'
            ) AS earliest_due,
            (
              SELECT g.status
              FROM garments g
              WHERE g.order_id = o.id AND g.deleted_at IS NULL AND g.status != 'cancelled'
              ORDER BY CASE g.status
                WHEN 'pending' THEN 1
                WHEN 'stitching' THEN 2
                WHEN 'ready' THEN 3
                WHEN 'delivered' THEN 4
                ELSE 5
              END ASC
              LIMIT 1
            ) AS order_status
          FROM orders o
          JOIN customers c ON c.id = o.customer_id
          LEFT JOIN households h ON h.id = c.household_id
          WHERE o.deleted_at IS NULL AND o.cancelled_at IS NULL
        ''');

        rows.addAll(result);
      }
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _orders = rows;
      _isLoading = false;
    });
  }

  List<Map<String, dynamic>> get _filteredOrders {
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = _orders.where((o) {
      final status = (o['order_status'] ?? 'pending').toString().toLowerCase();
      final due = (o['earliest_due'] ?? '').toString();
      final isLate = IstDate.isLate(due, status);
      final isToday = IstDate.isToday(due);

      bool matchesFilter = true;
      switch (_selectedFilter) {
        case 'open':
          matchesFilter = status != 'delivered' && status != 'cancelled';
          break;
        case 'late':
          matchesFilter = isLate;
          break;
        case 'today':
          matchesFilter = isToday && status != 'delivered';
          break;
        case 'ready':
          matchesFilter = status == 'ready';
          break;
        case 'delivered':
          matchesFilter = status == 'delivered';
          break;
      }
      if (!matchesFilter) return false;

      if (q.isEmpty) return true;
      final person = (o['customer_name'] ?? '').toString().toLowerCase();
      final family = (o['family_name'] ?? '').toString().toLowerCase();
      final phone = (o['phone'] ?? '').toString().toLowerCase();
      final orderNoInt = (o['order_no'] as num?)?.toInt() ?? 0;
      final orderNo = orderNoInt > 0
          ? 'ord-${orderNoInt.toString().padLeft(4, '0')}'
          : '';
      return person.contains(q) ||
          family.contains(q) ||
          phone.contains(q) ||
          orderNo.contains(q);
    }).toList();

    // Sort open orders by due date oldest first
    filtered.sort((a, b) {
      final dueA = (a['earliest_due'] ?? '9999-99-99').toString();
      final dueB = (b['earliest_due'] ?? '9999-99-99').toString();
      if (_selectedFilter == 'delivered') {
        return dueB.compareTo(dueA);
      }
      return dueA.compareTo(dueB);
    });
    return filtered;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final lateColor = isDark ? AppColors.darkLate : AppColors.late;
    final doneColor = isDark ? AppColors.darkDone : AppColors.done;
    final list = _filteredOrders;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        automaticallyImplyLeading: !widget.isTab,
        title: Text(widget.title),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.medium,
              AppSpacing.small,
              AppSpacing.medium,
              AppSpacing.small,
            ),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: 'Search family, person, phone or tag',
                prefixIcon: Icon(Icons.search),
              ),
            ),
          ),
          SizedBox(
            height: 48,
            child: ListView.separated(
              padding:
                  const EdgeInsets.symmetric(horizontal: AppSpacing.medium),
              scrollDirection: Axis.horizontal,
              itemCount: _filters.length,
              separatorBuilder: (_, _) =>
                  const SizedBox(width: AppSpacing.small),
              itemBuilder: (_, index) {
                final f = _filters[index];
                final selected = _selectedFilter == f.$1;
                return ChoiceChip(
                  label: Text(f.$2),
                  selected: selected,
                  onSelected: (_) => setState(() => _selectedFilter = f.$1),
                );
              },
            ),
          ),
          const SizedBox(height: AppSpacing.small),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : list.isEmpty
                    ? Center(
                        child: Text(
                          'No matching orders.',
                          style: theme.textTheme.bodySmall,
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: () async {
                          try {
                            await SyncService().syncAll();
                          } catch (_) {}
                          await _loadOrders();
                        },
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.medium,
                            0,
                            AppSpacing.medium,
                            AppSpacing.large,
                          ),
                          itemCount: list.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: AppSpacing.small),
                          itemBuilder: (_, index) {
                            final o = list[index];
                            final status =
                                (o['order_status'] ?? 'pending').toString();
                            final due = (o['earliest_due'] ?? '').toString();
                            final isLate = IstDate.isLate(due, status);
                            final bal =
                                (o['balance_paise'] as num?)?.toInt() ?? 0;
                            final garments =
                                (o['garments_summary'] ?? 'Garment').toString();
                            final person =
                                (o['customer_name'] ?? 'Customer').toString();
                            final family =
                                (o['family_name'] ?? '').toString();
                            final title = family.isNotEmpty && family != person
                                ? '$person ($family)'
                                : person;

                            return Material(
                              color: theme.colorScheme.surface,
                              borderRadius:
                                  BorderRadius.circular(AppRadii.card),
                              child: InkWell(
                                borderRadius:
                                    BorderRadius.circular(AppRadii.card),
                                onTap: () => Navigator.pushNamed(
                                  context,
                                  '/order_details',
                                  arguments: o['id'].toString(),
                                ),
                                child: Container(
                                  padding: const EdgeInsets.all(
                                      AppSpacing.insideCard),
                                  decoration: BoxDecoration(
                                    borderRadius:
                                        BorderRadius.circular(AppRadii.card),
                                    border: Border.all(
                                        color: theme.colorScheme.outline),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              title,
                                              style: theme.textTheme.bodyLarge
                                                  ?.copyWith(
                                                      fontWeight:
                                                          FontWeight.w600),
                                            ),
                                          ),
                                          StatusBadge(
                                            status: status,
                                            isLate: isLate,
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        garments,
                                        style: theme.textTheme.bodySmall,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const SizedBox(height: 4),
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(
                                            due.isNotEmpty
                                                ? 'Due ${IstDate.formatIndianDisplay(due)}'
                                                : '${o['order_number'] ?? 'Order'}',
                                            style: theme.textTheme.bodySmall,
                                          ),
                                          Text(
                                            bal > 0
                                                ? CurrencyUtils.formatINR(
                                                    bal / 100.0)
                                                : 'Paid',
                                            style: AppTypography
                                                .financialFigures
                                                .copyWith(
                                              color: bal > 0
                                                  ? lateColor
                                                  : doneColor,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}
