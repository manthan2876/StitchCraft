import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:stitchcraft/core/theme/app_theme.dart';
import 'package:stitchcraft/core/theme/design_tokens.dart';
import 'package:stitchcraft/core/services/sync_service.dart';
import 'package:stitchcraft/core/widgets/custom_app_bar.dart';
import 'package:stitchcraft/core/widgets/neo_card.dart';
import 'package:stitchcraft/core/widgets/state_views.dart';
import 'package:stitchcraft/core/localization/app_localizations_extension.dart';

class SyncStatusScreen extends StatefulWidget {
  const SyncStatusScreen({super.key});

  @override
  State<SyncStatusScreen> createState() => _SyncStatusScreenState();
}

class _SyncStatusScreenState extends State<SyncStatusScreen> {
  final SyncService _syncService = SyncService();

  bool _isLoading = true;
  bool _isSyncing = false;
  bool _isOnline = false;
  String _syncProgressMessage = '';
  int _totalPending = 0;
  int _conflictCount = 0;
  Map<String, int> _pendingByTable = {
    'orders': 0,
    'customers': 0,
    'measurements': 0,
    'inventory': 0,
    'order_payments': 0,
    'expenses': 0,
    'inventory_movements': 0,
  };
  List<Map<String, dynamic>> _failedRecords = [];
  DateTime? _lastSyncTime;
  String? _syncError;

  @override
  void initState() {
    super.initState();
    _loadSyncDetails();
  }

  Future<void> _loadSyncDetails() async {
    setState(() => _isLoading = true);
    final data = await _syncService.getDetailedSyncBreakdown();
    final isOnline = await _checkConnectivity();
    if (!mounted) return;

    setState(() {
      _totalPending = data['totalPending'] as int? ?? 0;
      _conflictCount = data['conflictCount'] as int? ?? 0;
      _pendingByTable = Map<String, int>.from(
        data['pendingByTable'] as Map? ?? {},
      );
      _failedRecords = List<Map<String, dynamic>>.from(
        data['failedRecords'] as List? ?? [],
      );
      _lastSyncTime = data['lastSyncTime'] as DateTime?;
      _isOnline = isOnline;
      _isLoading = false;
    });
  }

  Future<bool> _checkConnectivity() async {
    try {
      final lookup = await InternetAddress.lookup(
        'google.com',
      ).timeout(const Duration(seconds: 2));
      return lookup.isNotEmpty && lookup.first.rawAddress.isNotEmpty;
    } on SocketException {
      return false;
    } on TimeoutException {
      return false;
    }
  }

  Future<void> _handleManualSync() async {
    if (_isSyncing) return;

    setState(() {
      _isSyncing = true;
      _syncProgressMessage = 'Initializing cloud sync...';
    });

    try {
      await _syncService.syncAll(
        onProgress: (table, current, total) {
          if (mounted) {
            setState(() {
              _syncProgressMessage = 'Syncing $table ($current/$total)...';
            });
          }
        },
      );

      if (mounted) {
        setState(() => _syncError = null);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.loc.sync_success),
            backgroundColor: AppTheme.done,
          ),
        );
      }
    } catch (e, st) {
      developer.log(
        'Manual sync failed: $e',
        name: 'SyncStatusScreen',
        error: e,
        stackTrace: st,
      );
      final rawMsg = e
          .toString()
          .replaceFirst('Bad state: ', '')
          .replaceFirst('StateError: ', '')
          .trim();
      final displayMsg = rawMsg.isNotEmpty
          ? rawMsg
          : 'Some changes could not be uploaded. Your local data is safe.';
      if (mounted) {
        setState(() => _syncError = displayMsg);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(displayMsg),
            backgroundColor: AppTheme.alertRed,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSyncing = false;
          _syncProgressMessage = '';
        });
        await _loadSyncDetails();
      }
    }
  }

  String _formatLastSync(BuildContext context, DateTime? time) {
    if (time == null) return context.loc.never_synced;
    final now = DateTime.now();
    final difference = now.difference(time);

    if (difference.inMinutes < 1) {
      return context.loc.just_now;
    } else if (difference.inMinutes < 60) {
      return '${difference.inMinutes}m ago';
    } else if (difference.inHours < 24) {
      return '${difference.inHours}h ago';
    } else {
      return '${time.day}/${time.month}/${time.year} at ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    }
  }

  String _statusKey(BuildContext context) {
    if (_syncError != null || _failedRecords.isNotEmpty || _conflictCount > 0) {
      return 'error';
    }
    if (!_isOnline) {
      return 'offline';
    }
    if (_totalPending > 0 || _lastSyncTime == null) {
      return 'pending';
    }
    return 'synced';
  }

  Color _statusColor(BuildContext context) {
    switch (_statusKey(context)) {
      case 'error':
        return AppTheme.alertRed;
      case 'offline':
        return AppTheme.late;
      case 'pending':
        return AppTheme.warmAmber;
      case 'synced':
        return AppTheme.done;
      default:
        return themePrimary(context);
    }
  }

  Color themePrimary(BuildContext context) {
    return Theme.of(context).colorScheme.primary;
  }

  String _statusMessage(BuildContext context) {
    if (_syncError != null) return _syncError!;
    if (_conflictCount > 0) {
      return '$_conflictCount sync conflicts need attention';
    }
    if (_failedRecords.isNotEmpty) {
      return '${_failedRecords.length} records require attention';
    }
    if (!_isOnline) {
      return _totalPending > 0
          ? '$_totalPending changes waiting to sync · Offline'
          : 'Offline · Reconnect to check sync status';
    }
    if (_totalPending > 0) {
      return '$_totalPending ${context.loc.pending_local_changes}';
    }
    if (_lastSyncTime == null) return 'Never synced';
    return context.loc.all_changes_synced;
  }

  IconData _statusIcon(BuildContext context) {
    switch (_statusKey(context)) {
      case 'error':
        return Icons.error_outline;
      case 'offline':
        return Icons.cloud_off;
      case 'pending':
        return Icons.cloud_upload;
      case 'synced':
        return Icons.cloud_done;
      default:
        return Icons.info_outline;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final statusKey = _statusKey(context);
    final statusColor = _statusColor(context);

    return Scaffold(
      appBar: CustomAppBar(title: context.loc.sync_offline_status),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Status Header Card
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(AppRadii.card),
                      border: Border.all(
                        color: statusColor.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Column(
                      children: [
                        Icon(
                          _statusIcon(context),
                          size: 48,
                          color: statusColor,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _statusMessage(context),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${context.loc.last_sync}: ${_formatLastSync(context, _lastSyncTime)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (_isSyncing) ...[
                          const SizedBox(height: 16),
                          LinearProgressIndicator(
                            valueColor: AlwaysStoppedAnimation<Color>(statusColor),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _syncProgressMessage,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontStyle: FontStyle.italic,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),

                  // Big Manual Sync Button
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _isSyncing ? null : _handleManualSync,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: statusKey == 'error'
                            ? AppTheme.alertRed
                            : theme.colorScheme.primary,
                        foregroundColor:
                            statusKey == 'error' ? Colors.white : theme.colorScheme.onPrimary,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: _isSyncing
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.sync),
                      label: Text(
                        _isSyncing
                            ? context.loc.syncing
                            : context.loc.sync_now_cloud,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 28),

                  // Pending Items Breakdown
                  Text(
                    context.loc.local_queue_breakdown,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),

                  _buildQueueTile(
                    icon: Icons.content_cut,
                    label: context.loc.orders,
                    count: _pendingByTable['orders'] ?? 0,
                  ),
                  const SizedBox(height: 8),
                  _buildQueueTile(
                    icon: Icons.people,
                    label: context.loc.customers,
                    count: _pendingByTable['customers'] ?? 0,
                  ),
                  const SizedBox(height: 8),
                  _buildQueueTile(
                    icon: Icons.straighten,
                    label: 'Measurements',
                    count: _pendingByTable['measurements'] ?? 0,
                  ),
                  const SizedBox(height: 8),
                  _buildQueueTile(
                    icon: Icons.inventory_2,
                    label: context.loc.inventory_materials,
                    count: _pendingByTable['inventory'] ?? 0,
                  ),
                  const SizedBox(height: 8),
                  _buildQueueTile(
                    icon: Icons.payments,
                    label: 'Payments',
                    count: _pendingByTable['order_payments'] ?? 0,
                  ),
                  const SizedBox(height: 8),
                  _buildQueueTile(
                    icon: Icons.receipt_long,
                    label: context.loc.expenses_khata,
                    count: _pendingByTable['expenses'] ?? 0,
                  ),
                  const SizedBox(height: 8),
                  _buildQueueTile(
                    icon: Icons.history,
                    label: 'Stock Movements',
                    count: _pendingByTable['inventory_movements'] ?? 0,
                  ),

                  // Failed Records Section
                  if (_failedRecords.isNotEmpty) ...[
                    const SizedBox(height: 28),
                    Row(
                      children: [
                        Icon(
                          Icons.error_outline,
                          color: AppTheme.alertRed,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${context.loc.failed_records} (${_failedRecords.length})',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: AppTheme.alertRed,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ..._failedRecords.map(
                      (rec) => NeoCard(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          title: Text(
                            rec['title'] ?? 'Record',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                          subtitle: Text(
                            'Table: ${rec['table']} • ID: ${rec['id']}',
                          ),
                          trailing: StatusBadge(
                            status: 'failed',
                            compact: true,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _buildQueueTile({
    required IconData icon,
    required String label,
    required int count,
  }) {
    final hasPending = count > 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: themeCardColor(context),
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: themeBorderColor(context)),
      ),
      child: Row(
        children: [
          Icon(
            icon,
            size: 22,
            color: themePrimary(context),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: hasPending
                  ? AppTheme.late.withValues(alpha: 0.15)
                  : AppTheme.done.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(AppRadii.control),
            ),
            child: Text(
              hasPending ? '$count ${context.loc.pending}' : context.loc.synced,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: hasPending ? AppTheme.late : AppTheme.done,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Color themeCardColor(BuildContext context) {
    return Theme.of(context).cardColor;
  }

  Color themeBorderColor(BuildContext context) {
    return Theme.of(context).dividerColor;
  }
}
