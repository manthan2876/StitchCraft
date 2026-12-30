import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:stitchcraft/core/services/local_db_service.dart';
import 'package:stitchcraft/core/services/sync_service.dart';
import 'package:stitchcraft/core/theme/design_tokens.dart';
import 'package:stitchcraft/core/widgets/primary_button.dart';

/// Sync status screen per docs/StitchCraft mobile app build document.md (Section 5.9):
/// - Three states only: Saved online, Waiting for internet (n changes), Needs your attention (n).
/// - Plain words only: never show table names or raw record IDs.
class SyncStatusScreen extends StatefulWidget {
  const SyncStatusScreen({super.key});

  @override
  State<SyncStatusScreen> createState() => _SyncStatusScreenState();
}

class _SyncStatusScreenState extends State<SyncStatusScreen> {
  final _localDb = LocalDatabaseService();
  final _syncService = SyncService();

  bool _isLoading = true;
  bool _isSyncing = false;
  int _waitingCount = 0;
  List<Map<String, dynamic>> _attentionItems = [];

  @override
  void initState() {
    super.initState();
    _loadStatus();
  }

  Future<void> _loadStatus() async {
    int waiting = 0;
    final attention = <Map<String, dynamic>>[];

    try {
      final db = await _localDb.database;
      if (db != null) {
        final rows = await db.query(
          'mutation_outbox',
          where: "status IN ('pending', 'failed', 'conflict')",
          orderBy: 'created_at ASC',
        );
        for (final row in rows) {
          final status = (row['status'] ?? '').toString();
          if (status == 'conflict' || status == 'failed') {
            attention.add(row);
          } else {
            waiting++;
          }
        }
      }
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _waitingCount = waiting;
      _attentionItems = attention;
      _isLoading = false;
    });
  }

  Future<void> _syncNow() async {
    setState(() => _isSyncing = true);
    try {
      await _syncService.syncAll();
    } catch (_) {
      // Errors will surface cleanly via attention items below.
    } finally {
      if (mounted) {
        setState(() => _isSyncing = false);
        await _loadStatus();
      }
    }
  }

  Future<void> _resyncAll() async {
    setState(() => _isSyncing = true);
    try {
      await _syncService.resyncAllLocalData();
    } catch (_) {
    } finally {
      if (mounted) {
        setState(() => _isSyncing = false);
        await _loadStatus();
      }
    }
  }

  String _plainLabel(String? entityType) {
    switch ((entityType ?? '').toLowerCase()) {
      case 'households':
        return 'Family';
      case 'customers':
        return 'Customer';
      case 'measurements':
        return 'Measurements';
      case 'garment_catalog':
        return 'Garment rate';
      case 'orders':
        return 'Order';
      case 'garments':
        return 'Garment';
      case 'garment_photos':
        return 'Photo';
      case 'payments':
        return 'Payment';
      case 'expenses':
        return 'Expense';
      default:
        return 'Shop item';
    }
  }

  String _summaryText(String? jsonStr) {
    if (jsonStr == null || jsonStr.isEmpty) return 'No details';
    try {
      final decoded = jsonDecode(jsonStr);
      if (decoded is Map) {
        final parts = <String>[];
        for (final key in [
          'family_name',
          'name',
          'garment_type',
          'due_date',
          'status',
          'phone',
          'area',
          'notes',
        ]) {
          final val = decoded[key];
          if (val != null && val.toString().trim().isNotEmpty) {
            parts.add(val.toString().trim());
          }
        }
        if (parts.isNotEmpty) return parts.join(' • ');
      }
    } catch (_) {}
    return 'Saved details';
  }

  Future<void> _resolveKeepLocal(Map<String, dynamic> item) async {
    final db = await _localDb.database;
    if (db == null) return;
    int? serverVersion;
    final rawServer = item['conflict_server_json'];
    if (rawServer is String && rawServer.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawServer);
        if (decoded is Map && decoded['version'] is num) {
          serverVersion = (decoded['version'] as num).toInt();
        }
      } catch (_) {}
    }
    await db.update(
      'mutation_outbox',
      {
        'status': 'pending',
        'retry_count': 0,
        'last_error': null,
        'base_version': ?serverVersion,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [item['id']],
    );
    await _loadStatus();
  }

  Future<void> _resolveUseOnline(Map<String, dynamic> item) async {
    final db = await _localDb.database;
    if (db == null) return;
    await db.delete(
      'mutation_outbox',
      where: 'id = ?',
      whereArgs: [item['id']],
    );
    await _loadStatus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final doneColor = isDark ? AppColors.darkDone : AppColors.done;
    final pendingColor = isDark ? AppColors.darkPending : AppColors.pending;
    final lateColor = isDark ? AppColors.darkLate : AppColors.late;

    final hasAttention = _attentionItems.isNotEmpty;
    final hasWaiting = _waitingCount > 0;

    final headline = hasAttention
        ? 'Needs your attention (${_attentionItems.length})'
        : hasWaiting
            ? 'Waiting for internet ($_waitingCount changes)'
            : 'Saved online';
    final stateColor = hasAttention
        ? lateColor
        : hasWaiting
            ? pendingColor
            : doneColor;
    final stateIcon = hasAttention
        ? Icons.error_outline
        : hasWaiting
            ? Icons.cloud_upload_outlined
            : Icons.cloud_done_outlined;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(title: const Text('Sync')),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(AppSpacing.medium),
              children: [
                Container(
                  padding: const EdgeInsets.all(AppSpacing.medium),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    borderRadius: BorderRadius.circular(AppRadii.card),
                    border: Border.all(color: stateColor),
                  ),
                  child: Row(
                    children: [
                      Icon(stateIcon, size: 32, color: stateColor),
                      const SizedBox(width: AppSpacing.insideCard),
                      Expanded(
                        child: Text(
                          headline,
                          style: theme.textTheme.titleMedium
                              ?.copyWith(color: stateColor),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.medium),
                PrimaryButton(
                  text: 'Try syncing now',
                  isLoading: _isSyncing,
                  onPressed: _isSyncing ? null : _syncNow,
                ),
                const SizedBox(height: AppSpacing.small),
                OutlinedButton(
                  onPressed: _isSyncing ? null : _resyncAll,
                  child: const Text('Push all local data'),
                ),
                if (hasAttention) ...[
                  const SizedBox(height: AppSpacing.large),
                  Text(
                    'Please choose which version to keep',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: AppSpacing.small),
                  for (final item in _attentionItems) ...[
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.insideCard),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surface,
                        borderRadius: BorderRadius.circular(AppRadii.card),
                        border: Border.all(color: theme.colorScheme.outline),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _plainLabel(item['entity_type']?.toString()),
                            style: theme.textTheme.bodyLarge
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: AppSpacing.small),
                          Text(
                            'On this phone: ${_summaryText(item['payload']?.toString())}',
                            style: theme.textTheme.bodySmall,
                          ),
                          if (item['conflict_server_json'] != null) ...[
                            const SizedBox(height: AppSpacing.xSmall),
                            Text(
                              'Saved online: ${_summaryText(item['conflict_server_json']?.toString())}',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                          if (item['last_error'] != null &&
                              item['last_error'].toString().trim().isNotEmpty) ...[
                            const SizedBox(height: AppSpacing.xSmall),
                            Text(
                              'Reason: ${item['last_error']}',
                              style: theme.textTheme.bodySmall
                                  ?.copyWith(color: lateColor),
                            ),
                          ],
                          const SizedBox(height: AppSpacing.insideCard),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: () => _resolveUseOnline(item),
                                  child: const Text('Keep online'),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.small),
                              Expanded(
                                child: ElevatedButton(
                                  onPressed: () => _resolveKeepLocal(item),
                                  child: const Text('Keep mine'),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.small),
                  ],
                ],
              ],
            ),
    );
  }
}
