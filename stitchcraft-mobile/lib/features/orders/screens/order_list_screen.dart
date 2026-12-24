import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:stitchcraft/core/theme/app_theme.dart';
import 'package:stitchcraft/core/theme/design_tokens.dart';
import 'package:stitchcraft/core/widgets/neo_card.dart';
import 'package:stitchcraft/core/services/local_db_service.dart';
import 'package:stitchcraft/core/services/auth_service.dart';
import 'package:http/http.dart' as http;
import 'package:stitchcraft/core/widgets/custom_app_bar.dart';
import 'package:stitchcraft/core/localization/app_localizations_extension.dart';
import 'package:stitchcraft/core/utils/currency_utils.dart';
import 'package:stitchcraft/core/widgets/state_views.dart';

class OrderListScreen extends StatefulWidget {
  final String title;
  final String statusFilter;

  final bool isTab;

  const OrderListScreen({
    super.key,
    this.title = 'Orders',
    this.statusFilter = 'all',
    this.isTab = false,
  });

  @override
  State<OrderListScreen> createState() => _OrderListScreenState();
}

class _OrderListScreenState extends State<OrderListScreen> {
  final _localDb = LocalDatabaseService();
  List<Map<String, dynamic>> _allOrders = [];
  List<Map<String, dynamic>> _filteredOrders = [];
  bool _isLoading = false;
  String _searchQuery = '';
  String _selectedStatusTab = 'All';

  @override
  void initState() {
    super.initState();
    _selectedStatusTab = _getInitialStatusTab(widget.statusFilter);
    _loadOrders();
  }

  static const List<String> _allStatusTabs = [
    'All',
    'Due Today',
    'Late',
    'Pending',
    'Unpaid',
    'Incoming',
    'Measuring',
    'Cutting',
    'Stitching',
    'Checking',
    'Ready',
    'Delivered',
    'Cancelled',
  ];

  static const List<String> _quickStatusTabs = [
    'All',
    'Due Today',
    'Late',
    'Pending',
    'Unpaid',
  ];

  String _getInitialStatusTab(String filter) {
    if (filter.isEmpty || filter.toLowerCase() == 'all') return 'All';
    if (filter.toLowerCase() == 'pending') return 'Pending';
    if (filter.toLowerCase() == 'due_today') return 'Due Today';
    if (filter.toLowerCase() == 'late') return 'Late';
    if (filter.toLowerCase() == 'unpaid') return 'Unpaid';
    final match =
        [
          'All',
          'Due Today',
          'Late',
          'Pending',
          'Unpaid',
          'Incoming',
          'Measuring',
          'Cutting',
          'Stitching',
          'Checking',
          'Ready',
          'Delivered',
          'Cancelled',
        ].firstWhere(
          (element) => element.toLowerCase() == filter.toLowerCase(),
          orElse: () => 'All',
        );
    return match;
  }

  Future<void> _loadOrders() async {
    setState(() => _isLoading = true);
    try {
      var list = await _localDb.getAllOrders();

      if (list.isEmpty) {
        final token = await AuthService().getToken();
        if (token != null) {
          final response = await http.get(
            Uri.parse('${AuthService.baseUrl}/orders'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
          );
          if (response.statusCode == 200) {
            final List<dynamic> remoteData = json.decode(response.body);
            for (final rawRecord in remoteData) {
              final Map<String, dynamic> remoteRecord =
                  Map<String, dynamic>.from(rawRecord);
              final String id = remoteRecord['_id'] ?? remoteRecord['id'] ?? '';
              if (id.isEmpty) continue;

              final Map<String, dynamic> sqliteRecord = {
                'id': id,
                'customer_id': remoteRecord['customer'] is Map
                    ? remoteRecord['customer']['_id']
                    : remoteRecord['customer'] ?? '',
                'customer_name':
                    remoteRecord['customerName'] ?? 'Walk-in Customer',
                'order_date': remoteRecord['date'] != null
                    ? DateTime.parse(
                        remoteRecord['date'].toString(),
                      ).millisecondsSinceEpoch
                    : DateTime.now().millisecondsSinceEpoch,
                'due_date': remoteRecord['deliveryDate'] != null
                    ? DateTime.parse(
                        remoteRecord['deliveryDate'].toString(),
                      ).millisecondsSinceEpoch
                    : DateTime.now().millisecondsSinceEpoch,
                'status': remoteRecord['status'] ?? 'pending',
                'total_amount':
                    (remoteRecord['price'] as num?)?.toDouble() ?? 0.0,
                'description': remoteRecord['fabric'] ?? '',
                'sync_status': 0,
                'updated_at': DateTime.now().millisecondsSinceEpoch,
              };
              final hasPending = await _localDb.hasPendingMutation(
                'orders',
                id,
              );
              if (!hasPending) {
                await _localDb.insertRecord(
                  'orders',
                  sqliteRecord,
                  fromRepository: true,
                );
              }
            }
            list = await _localDb.getAllOrders();
          }
        }
      }

      setState(() {
        _allOrders = list;
        _applyFilters();
      });
    } catch (e) {
      debugPrint("Error loading orders: $e");
    } finally {
      setState(() => _isLoading = false);
    }
  }

  void _applyFilters() {
    List<Map<String, dynamic>> result = _allOrders;

    // 1. Status Filter
    result = result
        .where((o) => _matchesStatus(o, _selectedStatusTab))
        .toList();

    // 2. Search Query Filter
    if (_searchQuery.isNotEmpty) {
      result = result.where((o) {
        final name = (o['customer_name'] ?? '').toString().toLowerCase();
        final id = (o['id'] ?? '').toString().toLowerCase();
        return name.contains(_searchQuery.toLowerCase()) ||
            id.contains(_searchQuery.toLowerCase());
      }).toList();
    }

    setState(() {
      _filteredOrders = result;
    });
  }

  bool _matchesStatus(Map<String, dynamic> order, String tab) {
    if (tab == 'All') return true;

    if (tab == 'Due Today') {
      final now = DateTime.now();
      final startOfToday = DateTime(now.year, now.month, now.day);
      final status = (order['status'] ?? '').toString().toLowerCase();
      if (status == 'delivered' || status == 'cancelled') return false;
      final due = _parseDate(order['due_date']);
      return due != null &&
          due.year == startOfToday.year &&
          due.month == startOfToday.month &&
          due.day == startOfToday.day;
    }

    if (tab == 'Late') {
      final now = DateTime.now();
      final startOfToday = DateTime(now.year, now.month, now.day);
      final status = (order['status'] ?? '').toString().toLowerCase();
      if (status == 'delivered' || status == 'cancelled') return false;
      final due = _parseDate(order['due_date']);
      return due != null && due.isBefore(startOfToday);
    }

    if (tab == 'Unpaid') {
      final total =
          (order['total_amount'] as num?)?.toDouble() ??
          (order['price'] as num?)?.toDouble() ??
          0.0;
      final advance = (order['advance_amount'] as num?)?.toDouble() ?? 0.0;
      return (total - advance) > 0;
    }

    if (tab == 'Pending') {
      final status = (order['status'] ?? '').toString().toLowerCase();
      return status != 'delivered' && status != 'cancelled';
    }

    final status = (order['status'] ?? '').toString().toLowerCase();
    return status == tab.toLowerCase();
  }

  int _statusCount(String tab) {
    return _allOrders.where((o) => _matchesStatus(o, tab)).length;
  }

  String _formatOrderDate(DateTime? date) {
    if (date == null) return 'No due date';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final base = '${date.day} ${months[date.month - 1]}';
    return date.year == DateTime.now().year ? base : '$base ${date.year}';
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  Widget _orderTag({required String idStr, required ThemeData theme}) {
    final label = idStr.isEmpty
        ? 'Order'
        : idStr.length > 14
        ? idStr.substring(0, 14)
        : idStr;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        border: Border.all(color: theme.colorScheme.outline),
      ),
      child: Text(
        'Order #$label',
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  DateTime? _parseDate(Object? value) {
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    if (value == null) return null;
    return DateTime.tryParse(value.toString());
  }

  Future<void> _openFilterSheet() async {
    final initialTab = _selectedStatusTab;
    String tempTab = initialTab;

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Filter by status',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                        TextButton(
                          onPressed: () => setSheetState(() => tempTab = 'All'),
                          child: const Text('Clear'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: 8,
                            crossAxisSpacing: 8,
                          ),
                      itemCount: _allStatusTabs.length,
                      itemBuilder: (context, index) {
                        final tab = _allStatusTabs[index];
                        final isSelected = tempTab == tab;
                        final count = _statusCount(tab);
                        return InkWell(
                          onTap: () => setSheetState(() => tempTab = tab),
                          borderRadius: BorderRadius.circular(AppRadii.pill),
                          child: Container(
                            height: 48,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? Theme.of(context).colorScheme.primary
                                        .withValues(alpha: 0.12)
                                  : Theme.of(context).colorScheme.surface,
                              borderRadius: BorderRadius.circular(
                                AppRadii.pill,
                              ),
                              border: Border.all(
                                color: isSelected
                                    ? Theme.of(context).colorScheme.primary
                                    : Theme.of(context).colorScheme.outline,
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    tab == 'All'
                                        ? '${context.loc.all} ($count)'
                                        : '$tab ($count)',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelMedium
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                ),
                                if (isSelected)
                                  Icon(
                                    Icons.check,
                                    size: 18,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.primary,
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () {
                          Navigator.pop(sheetContext);
                          setState(() => _selectedStatusTab = tempTab);
                          _applyFilters();
                        },
                        child: const Text('Apply'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: CustomAppBar(
        title: widget.title,
        automaticallyImplyLeading: !widget.isTab,
      ),
      body: Column(
        children: [
          // Sticky Search bar and Tabs Filter
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: TextField(
              onChanged: (val) {
                setState(() {
                  _searchQuery = val;
                });
                _applyFilters();
              },
              style: TextStyle(color: theme.colorScheme.onSurface),
              decoration: const InputDecoration(
                labelText: 'Search Orders...',
                prefixIcon: Icon(Icons.search),
              ),
            ),
          ),

          // Quick status filters; all remaining statuses live in the filter sheet.
          Container(
            height: 64,
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                ..._quickStatusTabs.map((tab) {
                  final isSelected = _selectedStatusTab == tab;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8.0),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        setState(() {
                          _selectedStatusTab = tab;
                        });
                        _applyFilters();
                      },
                      child: Container(
                        height: 48,
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? theme.colorScheme.primary
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(AppRadii.pill),
                          border: Border.all(
                            color: isSelected
                                ? Colors.transparent
                                : theme.colorScheme.outline,
                          ),
                        ),
                        child: Text(
                          tab == 'All'
                              ? '${context.loc.all} (${_statusCount(tab)})'
                              : '$tab (${_statusCount(tab)})',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: isSelected
                                ? theme.colorScheme.onPrimary
                                : theme.colorScheme.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 2,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  );
                }),
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: InkWell(
                    onTap: _openFilterSheet,
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                    child: Container(
                      height: 48,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surface,
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                        border: Border.all(color: theme.colorScheme.outline),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.tune,
                            size: 18,
                            color: theme.colorScheme.onSurface,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Filters',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: theme.colorScheme.onSurface,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _filteredOrders.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.receipt_long_outlined,
                            size: 56,
                            color: AppTheme.brandPurple.withValues(alpha: 0.7),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _searchQuery.isEmpty && _selectedStatusTab == 'All'
                                ? 'No orders yet'
                                : context.loc.no_orders_found,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _searchQuery.isEmpty && _selectedStatusTab == 'All'
                                ? 'Create your first order to start tracking work.'
                                : 'Try clearing the search or status filter.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: AppTheme.darkGrey,
                            ),
                          ),
                          const SizedBox(height: 18),
                          if (_searchQuery.isEmpty &&
                              _selectedStatusTab == 'All')
                            FilledButton.icon(
                              onPressed: () => Navigator.pushNamed(
                                context,
                                '/create_order_customer',
                              ),
                              icon: const Icon(Icons.add),
                              label: const Text('Create new order'),
                            )
                          else
                            TextButton(
                              onPressed: () {
                                setState(() {
                                  _searchQuery = '';
                                  _selectedStatusTab = 'All';
                                });
                                _applyFilters();
                              },
                              child: const Text('Clear filters'),
                            ),
                        ],
                      ),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh:
                        _loadOrders, // This calls your existing loading logic
                    color: AppTheme.brandPurple,
                    child: ListView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(
                        16,
                        0,
                        16,
                        widget.isTab ? 96 : 24,
                      ),
                      itemCount: _filteredOrders.length,
                      itemBuilder: (context, index) {
                        final order = _filteredOrders[index];
                        final String idStr =
                            order['id']
                                ?.toString()
                                .split('-')
                                .first
                                .toUpperCase() ??
                            '';
                        final String nameStr =
                            order['customer_name'] ?? 'Walk-in Customer';
                        final double amount =
                            (order['total_amount'] as num?)?.toDouble() ?? 0.0;
                        final double paid =
                            (order['advance_amount'] as num?)?.toDouble() ??
                            0.0;
                        final double balance = (amount - paid).clamp(
                          0,
                          double.infinity,
                        );
                        final String status = order['status'] ?? 'pending';
                        final dueDate = _parseDate(order['due_date']);
                        final dueText = _formatOrderDate(dueDate);
                        final isOverdue =
                            dueDate != null &&
                            dueDate.isBefore(DateTime.now()) &&
                            !_isSameDay(dueDate, DateTime.now()) &&
                            ![
                              'delivered',
                              'cancelled',
                            ].contains(status.toLowerCase());
                        final isPendingSync = (order['sync_status'] ?? 0) != 0;
                        final rawGarment =
                            (order['garment_type'] ??
                                    order['description'] ??
                                    '')
                                .toString();
                        final garmentText = rawGarment.isEmpty
                            ? 'Order'
                            : rawGarment;

                        return NeoCard(
                          onTap: () async {
                            await Navigator.pushNamed(
                              context,
                              '/order_details',
                              arguments: order['id'] ?? '',
                            );
                            _loadOrders();
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        nameStr,
                                        style: theme.textTheme.titleMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.bold,
                                            ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    StatusBadge(status: status, compact: true),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        garmentText,
                                        style: theme.textTheme.bodyMedium,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    _orderTag(idStr: idStr, theme: theme),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  '$dueText • '
                                  'Balance ${CurrencyUtils.formatINR(balance, showDecimals: false)}'
                                  '${isOverdue ? ' • Late' : ''}',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (isPendingSync) ...[
                                  const SizedBox(height: 8),
                                  const PendingChip(compact: true),
                                ],
                              ],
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
