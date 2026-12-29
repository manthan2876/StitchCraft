import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:stitchcraft/core/services/local_db_service.dart';
import 'package:stitchcraft/core/services/sync_service.dart';
import 'package:stitchcraft/core/theme/design_tokens.dart';
import 'package:stitchcraft/core/utils/currency_utils.dart';
import 'package:stitchcraft/core/widgets/primary_button.dart';

/// Offline-first Garment Catalogue (rate card) screen.
/// Reads/writes local encrypted SQLite (`garment_catalog`) and queues outbox
/// mutations with auto-sync.
class GarmentCatalogScreen extends StatefulWidget {
  const GarmentCatalogScreen({super.key});

  @override
  State<GarmentCatalogScreen> createState() => _GarmentCatalogScreenState();
}

class _GarmentCatalogScreenState extends State<GarmentCatalogScreen> {
  final _localDb = LocalDatabaseService();
  final _uuid = const Uuid();

  bool _isLoading = true;
  String _shopId = '';
  List<Map<String, dynamic>> _items = [];

  @override
  void initState() {
    super.initState();
    _loadItems();
  }

  Future<void> _loadItems() async {
    final prefs = await SharedPreferences.getInstance();
    final shopId = prefs.getString('shopId') ?? '';
    final items = <Map<String, dynamic>>[];

    try {
      final db = await _localDb.database;
      if (db != null) {
        items.addAll(
          await db.query(
            'garment_catalog',
            where: shopId.isNotEmpty
                ? 'shop_id = ? AND deleted_at IS NULL'
                : 'deleted_at IS NULL',
            whereArgs: shopId.isNotEmpty ? [shopId] : null,
            orderBy: 'name COLLATE NOCASE ASC',
          ),
        );
      }
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _shopId = shopId;
      _items = items;
      _isLoading = false;
    });
  }

  List<String> _parseFields(dynamic raw) {
    if (raw == null) return const [];
    try {
      final decoded = raw is String ? jsonDecode(raw) : raw;
      if (decoded is List) {
        return decoded
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<void> _showItemSheet([Map<String, dynamic>? existing]) async {
    final isEdit = existing != null;
    final pricePaiseInit =
        (existing?['default_price_paise'] as num?)?.toInt() ?? 0;
    final nameCtrl = TextEditingController(
      text: (existing?['name'] ?? '').toString(),
    );
    final priceCtrl = TextEditingController(
      text: isEdit
          ? (pricePaiseInit / 100.0)
              .toStringAsFixed(pricePaiseInit % 100 == 0 ? 0 : 2)
          : '',
    );
    final fieldsCtrl = TextEditingController(
      text: _parseFields(existing?['measurement_fields_json']).join(', '),
    );
    String? errorText;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.only(
            left: AppSpacing.medium,
            right: AppSpacing.medium,
            top: AppSpacing.medium,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + AppSpacing.medium,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  isEdit ? 'Edit garment' : 'Add garment',
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
                const SizedBox(height: AppSpacing.medium),
                TextField(
                  controller: nameCtrl,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: 'Garment name *',
                    hintText: 'e.g. Blouse, Kurti, Suit',
                    errorText: errorText,
                  ),
                ),
                const SizedBox(height: AppSpacing.insideCard),
                TextField(
                  controller: priceCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Default stitching price (₹)',
                    hintText: 'e.g. 500',
                  ),
                ),
                const SizedBox(height: AppSpacing.insideCard),
                TextField(
                  controller: fieldsCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Measurement fields (comma separated)',
                    hintText: 'e.g. Length, Chest, Waist, Shoulder',
                  ),
                ),
                const SizedBox(height: AppSpacing.medium),
                PrimaryButton(
                  text: isEdit ? 'Save changes' : 'Add garment',
                  onPressed: () async {
                    final name = nameCtrl.text.trim();
                    if (name.isEmpty) {
                      setSheetState(() => errorText = 'Enter a garment name');
                      return;
                    }
                    final priceRupees =
                        double.tryParse(priceCtrl.text.trim()) ?? 0;
                    final pricePaise =
                        priceRupees < 0 ? 0 : (priceRupees * 100).round();
                    final fields = fieldsCtrl.text
                        .split(',')
                        .map((e) => e.trim())
                        .where((e) => e.isNotEmpty)
                        .toList();

                    final db = await _localDb.database;
                    if (db != null) {
                      final nowMs = DateTime.now().millisecondsSinceEpoch;
                      final nowIso = DateTime.now().toUtc().toIso8601String();
                      final id =
                          isEdit ? existing['id'].toString() : _uuid.v4();
                      final baseVersion =
                          (existing?['version'] as num?)?.toInt() ?? 1;

                      await db.transaction((txn) async {
                        if (isEdit) {
                          await txn.update(
                            'garment_catalog',
                            {
                              'name': name,
                              'default_price_paise': pricePaise,
                              'measurement_fields_json': jsonEncode(fields),
                              'sync_status': 1,
                              'updated_at': nowMs,
                            },
                            where: 'id = ?',
                            whereArgs: [id],
                          );
                        } else {
                          await txn.insert('garment_catalog', {
                            'id': id,
                            'shop_id': _shopId,
                            'name': name,
                            'default_price_paise': pricePaise,
                            'measurement_fields_json': jsonEncode(fields),
                            'version': 1,
                            'seq': 0,
                            'sync_status': 1,
                            'created_at': nowMs,
                            'updated_at': nowMs,
                          });
                        }

                        final mutId = _uuid.v4();
                        await txn.insert('mutation_outbox', {
                          'id': mutId,
                          'shop_id': _shopId,
                          'entity_type': 'garment_catalog',
                          'entity_id': id,
                          'operation': isEdit ? 'update' : 'create',
                          'payload': jsonEncode({
                            if (!isEdit) 'id': id,
                            'name': name,
                            'default_price_paise': pricePaise,
                            'measurement_fields': fields,
                          }),
                          'base_version': baseVersion,
                          'client_mutation_id': mutId,
                          'status': 'pending',
                          'retry_count': 0,
                          'created_at': nowIso,
                          'updated_at': nowIso,
                        });
                      });
                      SyncService.scheduleAutoSync();
                    }

                    if (ctx.mounted) Navigator.pop(ctx, true);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );

    Future.delayed(const Duration(milliseconds: 400), () {
      nameCtrl.dispose();
      priceCtrl.dispose();
      fieldsCtrl.dispose();
    });

    if (saved == true) await _loadItems();
  }

  Future<void> _confirmDelete(Map<String, dynamic> item) async {
    final name = (item['name'] ?? 'this garment').toString();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete garment?'),
        content: Text('Remove "$name" from your garment catalogue?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('No'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    final id = item['id'].toString();
    final db = await _localDb.database;
    if (db == null) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    await db.transaction((txn) async {
      await txn.update(
        'garment_catalog',
        {'deleted_at': nowMs, 'sync_status': 1, 'updated_at': nowMs},
        where: 'id = ?',
        whereArgs: [id],
      );
      final mutId = _uuid.v4();
      await txn.insert('mutation_outbox', {
        'id': mutId,
        'shop_id': _shopId,
        'entity_type': 'garment_catalog',
        'entity_id': id,
        'operation': 'delete',
        'payload': jsonEncode({'id': id}),
        'base_version': (item['version'] as num?)?.toInt() ?? 1,
        'client_mutation_id': mutId,
        'status': 'pending',
        'retry_count': 0,
        'created_at': nowIso,
        'updated_at': nowIso,
      });
    });

    SyncService.scheduleAutoSync();
    await _loadItems();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text('Garment catalogue'),
        actions: [
          IconButton(
            tooltip: 'Add garment',
            icon: const Icon(Icons.add),
            onPressed: () => _showItemSheet(),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _items.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.large),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'No custom garments yet',
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: AppSpacing.small),
                        Text(
                          'Add your stitching rates so prices fill in automatically on new orders.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: AppSpacing.medium),
                        PrimaryButton(
                          text: 'Add garment',
                          onPressed: () => _showItemSheet(),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(AppSpacing.medium),
                  itemCount: _items.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppSpacing.small),
                  itemBuilder: (_, index) {
                    final item = _items[index];
                    final pricePaise =
                        (item['default_price_paise'] as num?)?.toInt() ?? 0;
                    final fields = _parseFields(item['measurement_fields_json']);
                    return Material(
                      color: theme.colorScheme.surface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadii.card),
                        side: BorderSide(color: theme.colorScheme.outline),
                      ),
                      child: ListTile(
                        title: Text(
                          (item['name'] ?? '').toString(),
                          style: theme.textTheme.bodyLarge
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          fields.isNotEmpty
                              ? '${CurrencyUtils.formatINR(pricePaise / 100.0)} • ${fields.join(', ')}'
                              : CurrencyUtils.formatINR(pricePaise / 100.0),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Edit garment',
                              icon: const Icon(Icons.edit_outlined),
                              onPressed: () => _showItemSheet(item),
                            ),
                            IconButton(
                              tooltip: 'Delete garment',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => _confirmDelete(item),
                            ),
                          ],
                        ),
                        onTap: () => _showItemSheet(item),
                      ),
                    );
                  },
                ),
    );
  }
}
