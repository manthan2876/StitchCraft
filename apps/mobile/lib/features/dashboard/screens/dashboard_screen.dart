import 'dart:async';
import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stitchcraft/core/services/database_service.dart';
import 'package:stitchcraft/core/services/local_db_service.dart';
import 'package:stitchcraft/core/services/sync_service.dart';
import 'package:stitchcraft/core/theme/design_tokens.dart';
import 'package:stitchcraft/core/utils/currency_utils.dart';
import 'package:stitchcraft/core/utils/date_ist.dart';
import 'package:stitchcraft/core/widgets/status_badge.dart';
import 'package:stitchcraft/features/orders/screens/order_list_screen.dart';

/// Home screen per docs/StitchCraft mobile app build document.md (Section 5.2):
/// - Shop name, sync indicator, and Settings avatar at the top.
/// - Three counts: Late, Due today, Ready to hand over.
/// - Late and today's garments, each with one next-step button.
/// - Next 7 days capacity strip (days >= capacity marked "Full").
/// - One line for money to collect.
/// - Reads strictly from local encrypted SQLite; no charts on Home.
class DashboardScreen extends StatefulWidget {
  final bool isTab;
  const DashboardScreen({super.key, this.isTab = false});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DayLoad {
  final String iso;
  final String label;
  final int count;
  final bool isFull;

  const _DayLoad({
    required this.iso,
    required this.label,
    required this.count,
    required this.isFull,
  });
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _localDb = LocalDatabaseService();

  bool _isLoading = true;
  String _shopName = 'StitchCraft';
  int _dailyCapacity = 3;

  int _lateCount = 0;
  int _dueTodayCount = 0;
  int _readyCount = 0;
  int _moneyToCollectPaise = 0;

  int _pendingSyncCount = 0;
  int _conflictSyncCount = 0;

  List<Map<String, dynamic>> _actionGarments = [];
  List<_DayLoad> _next7Days = [];

  StreamSubscription<void>? _orderSub;

  @override
  void initState() {
    super.initState();
    _loadFromLocalDb();
    _orderSub = DatabaseService.orderSignal.stream.listen((_) {
      if (mounted) _loadFromLocalDb();
    });
  }

  @override
  void dispose() {
    _orderSub?.cancel();
    super.dispose();
  }

  Future<void> _loadFromLocalDb() async {
    final prefs = await SharedPreferences.getInstance();
    final shopName = prefs.getString('shopName') ?? 'StitchCraft';
    final capacity = (prefs.getInt('dailyCapacity') ?? 3).clamp(1, 50);
    final shopId = prefs.getString('shopId') ?? '';

    int lateCount = 0;
    int dueTodayCount = 0;
    int readyCount = 0;
    int moneyToCollectPaise = 0;
    int pendingSync = 0;
    int conflictSync = 0;
    final actionGarments = <Map<String, dynamic>>[];
    final dayCounts = <String, int>{};

    final todayIst = IstDate.nowIst();
    final todayIso = IstDate.formatIso(todayIst);

    try {
      final db = await _localDb.database;
      if (db != null) {
        // 1. Sync outbox counts (3 plain-word states)
        try {
          final outboxRows = await db.rawQuery('''
            SELECT status, COUNT(*) AS cnt
            FROM mutation_outbox
            WHERE status IN ('pending', 'failed', 'conflict')
            GROUP BY status
          ''');
          for (final r in outboxRows) {
            final status = (r['status'] ?? '').toString();
            final cnt = (r['cnt'] as num?)?.toInt() ?? 0;
            if (status == 'conflict' || status == 'failed') {
              conflictSync += cnt;
            } else {
              pendingSync += cnt;
            }
          }
        } catch (_) {}

        // 2. Active garments from local SQLite
        final garmentRows = await db.rawQuery('''
          SELECT
            g.id,
            g.order_id,
            g.type_name AS garment_type,
            g.due_date,
            g.status,
            g.urgent,
            g.alteration_count,
            o.order_no,
            c.name AS customer_name
          FROM garments g
          INNER JOIN orders o ON o.id = g.order_id
          LEFT JOIN customers c ON c.id = o.customer_id
          WHERE g.deleted_at IS NULL
            AND o.deleted_at IS NULL
            AND o.cancelled_at IS NULL
            AND g.status NOT IN ('delivered', 'cancelled')
            ${shopId.isNotEmpty ? 'AND g.shop_id = ?' : ''}
          ORDER BY g.due_date ASC, o.order_no ASC
        ''', shopId.isNotEmpty ? [shopId] : null);

        for (final g in garmentRows) {
          final due = (g['due_date'] ?? '').toString();
          final status = (g['status'] ?? 'pending').toString().toLowerCase();
          final cleanDue = due.length >= 10 ? due.substring(0, 10) : due;

          if (status == 'ready') {
            readyCount++;
          }
          final late = IstDate.isLate(cleanDue, status);
          final today = cleanDue == todayIso;
          if (late) lateCount++;
          if (today) dueTodayCount++;

          if (late || today) {
            actionGarments.add({...g, 'is_late': late});
          }
          if (cleanDue.isNotEmpty) {
            dayCounts[cleanDue] = (dayCounts[cleanDue] ?? 0) + 1;
          }
        }

        // 3. Total money to collect (paise, derived from orders - payments)
        try {
          final balRows = await db.rawQuery('''
            SELECT COALESCE(SUM(
              MAX(0, o.total_paise - COALESCE((
                SELECT SUM(CASE WHEN p.kind = 'refund' THEN -p.amount_paise ELSE p.amount_paise END)
                FROM payments p
                WHERE p.order_id = o.id
              ), 0))
            ), 0) AS owed_paise
            FROM orders o
            WHERE o.deleted_at IS NULL AND o.cancelled_at IS NULL
              ${shopId.isNotEmpty ? 'AND o.shop_id = ?' : ''}
          ''', shopId.isNotEmpty ? [shopId] : null);
          if (balRows.isNotEmpty) {
            moneyToCollectPaise =
                (balRows.first['owed_paise'] as num?)?.toInt() ?? 0;
          }
        } catch (_) {}
      }
    } catch (_) {}

    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final next7 = List.generate(7, (i) {
      final dt = todayIst.add(Duration(days: i));
      final iso = IstDate.formatIso(dt);
      final count = dayCounts[iso] ?? 0;
      return _DayLoad(
        iso: iso,
        label: i == 0 ? 'Today' : '${weekdays[dt.weekday - 1]} ${dt.day}',
        count: count,
        isFull: count >= capacity,
      );
    });

    if (!mounted) return;
    setState(() {
      _shopName = shopName;
      _dailyCapacity = capacity;
      _lateCount = lateCount;
      _dueTodayCount = dueTodayCount;
      _readyCount = readyCount;
      _moneyToCollectPaise = moneyToCollectPaise;
      _pendingSyncCount = pendingSync;
      _conflictSyncCount = conflictSync;
      _actionGarments = actionGarments;
      _next7Days = next7;
      _isLoading = false;
    });
  }

  String _nextStepStatus(String current) {
    switch (current.toLowerCase()) {
      case 'pending':
        return 'stitching';
      case 'stitching':
        return 'ready';
      case 'ready':
        return 'delivered';
      default:
        return current;
    }
  }

  String _nextStepLabel(String current) {
    switch (current.toLowerCase()) {
      case 'pending':
        return 'Start stitching';
      case 'stitching':
        return 'Mark ready';
      case 'ready':
        return 'Mark delivered';
      default:
        return 'Done';
    }
  }

  Future<void> _advanceGarment(Map<String, dynamic> garment) async {
    final id = (garment['id'] ?? '').toString();
    final currentStatus = (garment['status'] ?? 'pending').toString();
    final nextStatus = _nextStepStatus(currentStatus);
    if (id.isEmpty || nextStatus == currentStatus) return;

    final db = await _localDb.database;
    if (db != null) {
      final now = DateTime.now().millisecondsSinceEpoch;
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final currentVersion = (garment['version'] as num?)?.toInt() ?? 1;
      final shopId = (garment['shop_id'] ?? '').toString();
      final mutId = 'mut_garment_status_${id}_$now';

      await db.transaction((txn) async {
        await txn.update(
          'garments',
          {
            'status': nextStatus,
            if (nextStatus == 'delivered') 'delivered_at': now,
            'version': currentVersion + 1,
            'sync_status': 1,
            'updated_at': now,
          },
          where: 'id = ?',
          whereArgs: [id],
        );
        await txn.insert('mutation_outbox', {
          'id': mutId,
          'shop_id': shopId,
          'entity_type': 'garments',
          'entity_id': id,
          'operation': 'update',
          'payload': jsonEncode({
            'status': nextStatus,
            if (nextStatus == 'delivered') 'delivered_at': nowIso,
          }),
          'base_version': currentVersion,
          'client_mutation_id': mutId,
          'status': 'pending',
          'retry_count': 0,
          'created_at': nowIso,
          'updated_at': nowIso,
        });
      });
      DatabaseService.orderSignal.add(null);
      SyncService.scheduleAutoSync();
    }
    await _loadFromLocalDb();
  }

  void _openFilteredOrders(String title, String filter) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => OrderListScreen(title: title, statusFilter: filter),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final lateColor = isDark ? AppColors.darkLate : AppColors.late;
    final pendingColor = isDark ? AppColors.darkPending : AppColors.pending;
    final doneColor = isDark ? AppColors.darkDone : AppColors.done;

    final syncText = _conflictSyncCount > 0
        ? 'Needs your attention ($_conflictSyncCount)'
        : _pendingSyncCount > 0
            ? 'Waiting for internet ($_pendingSyncCount changes)'
            : 'Saved online';
    final syncColor = _conflictSyncCount > 0
        ? lateColor
        : _pendingSyncCount > 0
            ? pendingColor
            : doneColor;
    final syncIcon = _conflictSyncCount > 0
        ? Icons.error_outline
        : _pendingSyncCount > 0
            ? Icons.cloud_upload_outlined
            : Icons.cloud_done_outlined;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _shopName,
              style: theme.textTheme.headlineLarge,
              overflow: TextOverflow.ellipsis,
            ),
            InkWell(
              onTap: () => Navigator.pushNamed(context, '/sync_status'),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(syncIcon, size: 16, color: syncColor),
                  const SizedBox(width: 4),
                  Text(
                    syncText,
                    style: theme.textTheme.bodySmall?.copyWith(color: syncColor),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.small),
            child: IconButton(
              tooltip: 'Settings',
              onPressed: () => Navigator.pushNamed(context, '/shop_settings'),
              icon: CircleAvatar(
                radius: 18,
                backgroundColor: theme.colorScheme.primary,
                child: Icon(
                  Icons.person_outline,
                  color: theme.colorScheme.onPrimary,
                  size: 20,
                ),
              ),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          try {
            await SyncService().syncAll();
          } catch (_) {}
          await _loadFromLocalDb();
        },
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(AppSpacing.medium),
                children: [
                  // Three counts: Late, Due today, Ready to hand over
                  Row(
                    children: [
                      Expanded(
                        child: _CountTile(
                          label: 'Late',
                          count: _lateCount,
                          color: lateColor,
                          icon: Icons.schedule,
                          onTap: () => _openFilteredOrders('Late orders', 'late'),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.small),
                      Expanded(
                        child: _CountTile(
                          label: 'Due today',
                          count: _dueTodayCount,
                          color: pendingColor,
                          icon: Icons.today_outlined,
                          onTap: () =>
                              _openFilteredOrders('Due today', 'today'),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.small),
                      Expanded(
                        child: _CountTile(
                          label: 'Ready',
                          count: _readyCount,
                          color: doneColor,
                          icon: Icons.task_alt,
                          onTap: () =>
                              _openFilteredOrders('Ready to hand over', 'ready'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.medium),

                  // One line for money to collect
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.insideCard),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface,
                      borderRadius: BorderRadius.circular(AppRadii.card),
                      border: Border.all(color: theme.colorScheme.outline),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.account_balance_wallet_outlined,
                            color: _moneyToCollectPaise > 0
                                ? lateColor
                                : doneColor),
                        const SizedBox(width: AppSpacing.small),
                        Expanded(
                          child: Text(
                            'Money to collect',
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                        Text(
                          CurrencyUtils.formatINR(_moneyToCollectPaise / 100.0),
                          style: AppTypography.financialFigures.copyWith(
                            color: _moneyToCollectPaise > 0
                                ? lateColor
                                : doneColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.large),

                  // Late & today's garments with one next-step button each
                  Text(
                    'Today & late work',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: AppSpacing.small),
                  if (_actionGarments.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.medium),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surface,
                        borderRadius: BorderRadius.circular(AppRadii.card),
                        border: Border.all(color: theme.colorScheme.outline),
                      ),
                      child: Text(
                        'No garments due today or late.',
                        style: theme.textTheme.bodySmall,
                      ),
                    )
                  else
                    for (final g in _actionGarments) ...[
                      _GarmentActionRow(
                        garment: g,
                        actionLabel:
                            _nextStepLabel((g['status'] ?? 'pending').toString()),
                        onAction: () => _advanceGarment(g),
                      ),
                      const SizedBox(height: AppSpacing.small),
                    ],

                  const SizedBox(height: AppSpacing.large),

                  // Next 7 days capacity strip
                  Text(
                    'Next 7 days (capacity $_dailyCapacity/day)',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: AppSpacing.small),
                  SizedBox(
                    height: 88,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _next7Days.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(width: AppSpacing.small),
                      itemBuilder: (_, index) {
                        final day = _next7Days[index];
                        return Container(
                          width: 84,
                          padding: const EdgeInsets.all(AppSpacing.small),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surface,
                            borderRadius: BorderRadius.circular(AppRadii.card),
                            border: Border.all(
                              color: day.isFull
                                  ? lateColor
                                  : theme.colorScheme.outline,
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                day.label,
                                style: theme.textTheme.bodySmall,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${day.count}',
                                style: theme.textTheme.titleLarge?.copyWith(
                                  color: day.isFull ? lateColor : null,
                                ),
                              ),
                              if (day.isFull)
                                Text(
                                  'Full',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: lateColor,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _CountTile extends StatelessWidget {
  final String label;
  final int count;
  final Color color;
  final IconData icon;
  final VoidCallback onTap;

  const _CountTile({
    required this.label,
    required this.count,
    required this.color,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(AppRadii.card),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.card),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 88),
          padding: const EdgeInsets.all(AppSpacing.insideCard),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.card),
            border: Border.all(color: theme.colorScheme.outline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(icon, size: 16, color: color),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      label,
                      style: theme.textTheme.bodySmall?.copyWith(color: color),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '$count',
                style: theme.textTheme.headlineLarge?.copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GarmentActionRow extends StatelessWidget {
  final Map<String, dynamic> garment;
  final String actionLabel;
  final VoidCallback onAction;

  const _GarmentActionRow({
    required this.garment,
    required this.actionLabel,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = (garment['status'] ?? 'pending').toString();
    final isLate = garment['is_late'] == true;
    final orderNo = (garment['order_no'] as num?)?.toInt() ?? 0;
    final tag = orderNo > 0 ? 'ORD-${orderNo.toString().padLeft(4, '0')}' : '';
    final customer = (garment['customer_name'] ?? 'Customer').toString();
    final type = (garment['garment_type'] ?? garment['type_name'] ?? 'Garment').toString();
    final altCount = (garment['alteration_count'] as num?)?.toInt() ?? 0;
    final due = IstDate.formatIndianDisplay((garment['due_date'] ?? '').toString());

    return Container(
      padding: const EdgeInsets.all(AppSpacing.insideCard),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: theme.colorScheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '$type $tag • $customer',
                  style: theme.textTheme.bodyLarge
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              StatusBadge(status: status, isLate: isLate),
            ],
          ),
          const SizedBox(height: AppSpacing.xSmall),
          Row(
            children: [
              Expanded(
                child: Text(
                  altCount > 0
                      ? 'Due $due • Alteration #$altCount'
                      : 'Due $due',
                  style: theme.textTheme.bodySmall,
                ),
              ),
              ElevatedButton(
                onPressed: onAction,
                child: Text(actionLabel),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
