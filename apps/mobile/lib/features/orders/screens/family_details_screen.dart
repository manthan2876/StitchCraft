import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';
import 'package:stitchcraft/core/models/household_model.dart';
import 'package:stitchcraft/core/repositories/household_repository.dart';
import 'package:stitchcraft/core/services/database_service.dart';
import 'package:stitchcraft/core/services/local_db_service.dart';
import 'package:stitchcraft/core/services/whatsapp_service.dart';
import 'package:stitchcraft/core/theme/design_tokens.dart';
import 'package:stitchcraft/core/utils/currency_utils.dart';
import 'package:stitchcraft/core/utils/date_ist.dart';
import 'package:stitchcraft/core/widgets/primary_button.dart';

/// Family page per docs/StitchCraft mobile app build document.md (Section 5.6):
/// Call, WhatsApp, total balance, members, order history, and one New order button.
class FamilyDetailsScreen extends StatefulWidget {
  final String householdId;
  const FamilyDetailsScreen({super.key, required this.householdId});

  @override
  State<FamilyDetailsScreen> createState() => _FamilyDetailsScreenState();
}

class _FamilyDetailsScreenState extends State<FamilyDetailsScreen> {
  final _repo = HouseholdRepository();
  final _localDb = LocalDatabaseService();
  final _uuid = const Uuid();

  bool _isLoading = true;
  HouseholdModel? _household;
  List<Map<String, dynamic>> _members = [];
  List<Map<String, dynamic>> _orders = [];
  int _balancePaise = 0;

  @override
  void initState() {
    super.initState();
    _loadFamily();
  }

  Future<void> _loadFamily() async {
    final household = await _repo.getHousehold(widget.householdId);
    final members = <Map<String, dynamic>>[];
    final orders = <Map<String, dynamic>>[];
    int balancePaise = 0;

    final db = await _localDb.database;
    if (db != null) {
      members.addAll(
        await db.query(
          'customers',
          where: 'household_id = ? AND deleted_at IS NULL',
          whereArgs: [widget.householdId],
          orderBy: 'name COLLATE NOCASE ASC',
        ),
      );

      final orderRows = await db.rawQuery('''
        SELECT
          o.*,
          c.name AS customer_name,
          MAX(0, o.total_paise - COALESCE((
            SELECT SUM(CASE WHEN p.kind = 'refund' THEN -p.amount_paise ELSE p.amount_paise END)
            FROM payments p
            WHERE p.order_id = o.id
          ), 0)) AS balance_paise
        FROM orders o
        JOIN customers c ON c.id = o.customer_id
        WHERE c.household_id = ? AND o.deleted_at IS NULL AND c.deleted_at IS NULL
        ORDER BY o.ordered_on DESC, o.created_at DESC
        LIMIT 50
      ''', [widget.householdId]);

      orders.addAll(orderRows);
      for (final o in orderRows) {
        if (o['cancelled_at'] == null) {
          balancePaise += (o['balance_paise'] as num?)?.toInt() ?? 0;
        }
      }
    }

    if (!mounted) return;
    setState(() {
      _household = household;
      _members = members;
      _orders = orders;
      _balancePaise = balancePaise;
      _isLoading = false;
    });
  }

  Future<void> _callPhone(String phone) async {
    final clean = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (clean.isEmpty) return;
    final uri = Uri(scheme: 'tel', path: clean);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  Future<void> _openWhatsApp(String phone, String name) async {
    final balanceText = _balancePaise > 0
        ? ' Your pending balance is ${CurrencyUtils.formatINR(_balancePaise / 100.0)}.'
        : '';
    await WhatsAppService().openWhatsApp(
      phoneNumber: phone,
      message: 'Namaste $name,$balanceText',
    );
  }

  Future<void> _showEditFamilySheet() async {
    final h = _household;
    if (h == null) return;
    final nameCtrl = TextEditingController(text: h.familyName);
    final phoneCtrl = TextEditingController(text: h.phone ?? '');
    final areaCtrl = TextEditingController(text: h.area ?? '');
    final addressCtrl = TextEditingController(text: h.address ?? '');

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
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
              Text('Edit family', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: AppSpacing.medium),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Family name *'),
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: AppSpacing.insideCard),
              TextField(
                controller: phoneCtrl,
                decoration: const InputDecoration(labelText: 'Phone number'),
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: AppSpacing.insideCard),
              TextField(
                controller: areaCtrl,
                decoration: const InputDecoration(labelText: 'Area'),
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: AppSpacing.insideCard),
              TextField(
                controller: addressCtrl,
                decoration: const InputDecoration(labelText: 'Address'),
                maxLines: 2,
              ),
              const SizedBox(height: AppSpacing.medium),
              PrimaryButton(
                text: 'Save changes',
                onPressed: () async {
                  final name = nameCtrl.text.trim();
                  if (name.length < 2) return;
                  final phone = phoneCtrl.text.trim();
                  final area = areaCtrl.text.trim();
                  final address = addressCtrl.text.trim();
                  await _repo.updateHousehold(
                    HouseholdModel(
                      id: h.id,
                      shopId: h.shopId,
                      familyName: name,
                      phone: phone.isEmpty ? null : phone,
                      area: area.isEmpty ? null : area,
                      address: address.isEmpty ? null : address,
                      version: h.version,
                      seq: h.seq,
                      createdAt: h.createdAt,
                      updatedAt: DateTime.now().millisecondsSinceEpoch,
                    ),
                  );
                  DatabaseService.customerSignal.add(null);
                  if (ctx.mounted) Navigator.pop(ctx, true);
                },
              ),
            ],
          ),
        ),
      ),
    );

    Future.delayed(const Duration(milliseconds: 400), () {
      nameCtrl.dispose();
      phoneCtrl.dispose();
      areaCtrl.dispose();
      addressCtrl.dispose();
    });
    if (saved == true) await _loadFamily();
  }

  Future<void> _showEditMemberSheet(Map<String, dynamic> member) async {
    final id = (member['id'] ?? '').toString();
    if (id.isEmpty) return;
    final nameCtrl =
        TextEditingController(text: (member['name'] ?? '').toString());
    final phoneCtrl =
        TextEditingController(text: (member['phone'] ?? '').toString());

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          left: AppSpacing.medium,
          right: AppSpacing.medium,
          top: AppSpacing.medium,
          bottom: MediaQuery.of(ctx).viewInsets.bottom + AppSpacing.medium,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Edit member', style: Theme.of(ctx).textTheme.titleMedium),
            const SizedBox(height: AppSpacing.medium),
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'Member name *'),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: AppSpacing.insideCard),
            TextField(
              controller: phoneCtrl,
              decoration: const InputDecoration(
                labelText: 'Own phone (optional)',
              ),
              keyboardType: TextInputType.phone,
            ),
            const SizedBox(height: AppSpacing.medium),
            PrimaryButton(
              text: 'Save changes',
              onPressed: () async {
                final name = nameCtrl.text.trim();
                if (name.length < 2) return;
                final phone = phoneCtrl.text.trim();
                final db = await _localDb.database;
                if (db != null) {
                  final nowMs = DateTime.now().millisecondsSinceEpoch;
                  final nowIso = DateTime.now().toUtc().toIso8601String();
                  final shopId = _household?.shopId ?? '';
                  await db.transaction((txn) async {
                    await txn.update(
                      'customers',
                      {
                        'name': name,
                        'phone': phone.isEmpty ? null : phone,
                        'sync_status': 1,
                        'updated_at': nowMs,
                      },
                      where: 'id = ?',
                      whereArgs: [id],
                    );
                    final mutId = _uuid.v4();
                    await txn.insert('mutation_outbox', {
                      'id': mutId,
                      'shop_id': shopId,
                      'entity_type': 'customers',
                      'entity_id': id,
                      'operation': 'update',
                      'payload': jsonEncode({
                        'name': name,
                        'phone': phone.isEmpty ? null : phone,
                      }),
                      'base_version': (member['version'] as num?)?.toInt() ?? 1,
                      'client_mutation_id': mutId,
                      'status': 'pending',
                      'retry_count': 0,
                      'created_at': nowIso,
                      'updated_at': nowIso,
                    });
                  });
                  DatabaseService.customerSignal.add(null);
                  DatabaseService.orderSignal.add(null);
                }
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
            ),
          ],
        ),
      ),
    );

    Future.delayed(const Duration(milliseconds: 400), () {
      nameCtrl.dispose();
      phoneCtrl.dispose();
    });
    if (saved == true) await _loadFamily();
  }

  Future<void> _confirmDeleteFamily() async {
    final h = _household;
    if (h == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete family?'),
        content: Text(
          'Remove ${h.familyName}? Past records can be recovered later.',
        ),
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

    await _repo.deleteHousehold(h);
    DatabaseService.customerSignal.add(null);
    DatabaseService.orderSignal.add(null);
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _confirmDeleteMember(Map<String, dynamic> member) async {
    final id = (member['id'] ?? '').toString();
    final name = (member['name'] ?? 'this member').toString();
    if (id.isEmpty) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete member?'),
        content: Text(
          'Remove $name from this family? Past records can be recovered later.',
        ),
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

    final db = await _localDb.database;
    if (db == null) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final shopId = _household?.shopId ?? '';
    await db.transaction((txn) async {
      await txn.update(
        'customers',
        {'deleted_at': nowMs, 'sync_status': 1, 'updated_at': nowMs},
        where: 'id = ?',
        whereArgs: [id],
      );
      final mutId = _uuid.v4();
      await txn.insert('mutation_outbox', {
        'id': mutId,
        'shop_id': shopId,
        'entity_type': 'customers',
        'entity_id': id,
        'operation': 'delete',
        'payload': jsonEncode({'id': id}),
        'base_version': (member['version'] as num?)?.toInt() ?? 1,
        'client_mutation_id': mutId,
        'status': 'pending',
        'retry_count': 0,
        'created_at': nowIso,
        'updated_at': nowIso,
      });
    });

    DatabaseService.customerSignal.add(null);
    DatabaseService.orderSignal.add(null);
    await _loadFamily();
  }

  Future<void> _showAddMemberSheet() async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();

    final added = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.only(
            left: AppSpacing.medium,
            right: AppSpacing.medium,
            top: AppSpacing.medium,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + AppSpacing.medium,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Add family member', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: AppSpacing.medium),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Member name *'),
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: AppSpacing.insideCard),
              TextField(
                controller: phoneCtrl,
                decoration: const InputDecoration(
                  labelText: 'Own phone (optional)',
                ),
                keyboardType: TextInputType.phone,
              ),
              const SizedBox(height: AppSpacing.medium),
              PrimaryButton(
                text: 'Save member',
                onPressed: () async {
                  final name = nameCtrl.text.trim();
                  if (name.length < 2) return;
                  final prefs = await SharedPreferences.getInstance();
                  final shopId = _household?.shopId ?? prefs.getString('shopId') ?? '';
                  final db = await _localDb.database;
                  if (db != null) {
                    final now = DateTime.now().millisecondsSinceEpoch;
                    final nowIso = DateTime.now().toUtc().toIso8601String();
                    final id = _uuid.v4();
                    final phone = phoneCtrl.text.trim().isEmpty
                        ? null
                        : phoneCtrl.text.trim();
                    await db.transaction((txn) async {
                      await txn.insert(
                        'customers',
                        {
                          'id': id,
                          'shop_id': shopId,
                          'household_id': widget.householdId,
                          'name': name,
                          'phone': phone,
                          'version': 1,
                          'seq': 0,
                          'sync_status': 1,
                          'created_at': now,
                          'updated_at': now,
                        },
                        conflictAlgorithm: ConflictAlgorithm.replace,
                      );
                      final mutId = _uuid.v4();
                      await txn.insert('mutation_outbox', {
                        'id': mutId,
                        'shop_id': shopId,
                        'entity_type': 'customers',
                        'entity_id': id,
                        'operation': 'create',
                        'payload': jsonEncode({
                          'id': id,
                          'household_id': widget.householdId,
                          'name': name,
                          'phone': phone,
                        }),
                        'base_version': 1,
                        'client_mutation_id': mutId,
                        'status': 'pending',
                        'retry_count': 0,
                        'created_at': nowIso,
                        'updated_at': nowIso,
                      });
                    });
                    DatabaseService.customerSignal.add(null);
                  }
                  if (ctx.mounted) Navigator.pop(ctx, true);
                },
              ),
            ],
          ),
        );
      },
    );

    Future.delayed(const Duration(milliseconds: 400), () {
      nameCtrl.dispose();
      phoneCtrl.dispose();
    });
    if (added == true) {
      await _loadFamily();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final lateColor = isDark ? AppColors.darkLate : AppColors.late;
    final doneColor = isDark ? AppColors.darkDone : AppColors.done;
    final h = _household;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(h?.familyName ?? 'Family'),
        actions: [
          if (h != null)
            PopupMenuButton<String>(
              onSelected: (value) {
                if (value == 'edit') {
                  _showEditFamilySheet();
                } else if (value == 'delete') {
                  _confirmDeleteFamily();
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'edit',
                  child: Text('Edit family'),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Text('Delete family'),
                ),
              ],
            ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : h == null
              ? const Center(child: Text('Family not found'))
              : ListView(
                  padding: const EdgeInsets.all(AppSpacing.medium),
                  children: [
                    // Balance & contact card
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
                          if (h.area != null && h.area!.isNotEmpty)
                            Text(h.area!, style: theme.textTheme.bodySmall),
                          if (h.phone != null && h.phone!.isNotEmpty)
                            Text(h.phone!, style: theme.textTheme.bodyMedium),
                          const SizedBox(height: AppSpacing.small),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Total balance',
                                  style: theme.textTheme.bodyMedium,
                                ),
                              ),
                              Text(
                                CurrencyUtils.formatINR(_balancePaise / 100.0),
                                style: AppTypography.financialFigures.copyWith(
                                  color: _balancePaise > 0
                                      ? lateColor
                                      : doneColor,
                                ),
                              ),
                            ],
                          ),
                          if (h.phone != null && h.phone!.isNotEmpty) ...[
                            const SizedBox(height: AppSpacing.insideCard),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: () => _callPhone(h.phone!),
                                    icon: const Icon(Icons.call_outlined),
                                    label: const Text('Call'),
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.small),
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: () => _openWhatsApp(
                                        h.phone!, h.familyName),
                                    icon: const Icon(Icons.chat_outlined),
                                    label: const Text('WhatsApp'),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.medium),
                    PrimaryButton(
                      text: 'New order',
                      onPressed: () => Navigator.pushNamed(
                        context,
                        '/create_order',
                        arguments: {
                          'householdId': h.id,
                          if (_members.isNotEmpty)
                            'customerId': _members.first['id'],
                        },
                      ),
                    ),
                    const SizedBox(height: AppSpacing.large),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Members', style: theme.textTheme.titleMedium),
                        TextButton.icon(
                          onPressed: _showAddMemberSheet,
                          icon: const Icon(Icons.person_add_alt_1_outlined),
                          label: const Text('Add member'),
                        ),
                      ],
                    ),
                    if (_members.isEmpty)
                      Text(
                        'No members added yet.',
                        style: theme.textTheme.bodySmall,
                      )
                    else
                      for (final m in _members) ...[
                        Padding(
                          padding:
                              const EdgeInsets.only(bottom: AppSpacing.small),
                          child: Material(
                            color: theme.colorScheme.surface,
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(AppRadii.card),
                              side:
                                  BorderSide(color: theme.colorScheme.outline),
                            ),
                            child: ListTile(
                              title: Text((m['name'] ?? '').toString()),
                              subtitle: m['phone'] != null
                                  ? Text(m['phone'].toString())
                                  : null,
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'Edit member',
                                    icon: const Icon(Icons.edit_outlined),
                                    onPressed: () => _showEditMemberSheet(m),
                                  ),
                                  IconButton(
                                    tooltip: 'Delete member',
                                    icon: const Icon(Icons.delete_outline),
                                    onPressed: () => _confirmDeleteMember(m),
                                  ),
                                  const Icon(Icons.chevron_right),
                                ],
                              ),
                              onTap: () => Navigator.pushNamed(
                                context,
                                '/customer_details',
                                arguments: m['id'].toString(),
                              ),
                            ),
                          ),
                        ),
                      ],
                    const SizedBox(height: AppSpacing.large),
                    Text('Order history', style: theme.textTheme.titleMedium),
                    const SizedBox(height: AppSpacing.small),
                    if (_orders.isEmpty)
                      Text(
                        'No orders yet for this family.',
                        style: theme.textTheme.bodySmall,
                      )
                    else
                      for (final o in _orders) ...[
                        Padding(
                          padding:
                              const EdgeInsets.only(bottom: AppSpacing.small),
                          child: Material(
                            color: theme.colorScheme.surface,
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(AppRadii.card),
                              side:
                                  BorderSide(color: theme.colorScheme.outline),
                            ),
                            child: ListTile(
                              title: Text(
                                '${o['order_number'] ?? 'Order'} • ${o['customer_name'] ?? ''}',
                              ),
                              subtitle: Text(
                                IstDate.formatIndianDisplay(
                                    (o['ordered_on'] ?? '').toString()),
                              ),
                              trailing: Text(
                                CurrencyUtils.formatINR(
                                  ((o['balance_paise'] as num?)?.toInt() ?? 0) /
                                      100.0,
                                ),
                                style: AppTypography.financialFigures,
                              ),
                              onTap: () => Navigator.pushNamed(
                                context,
                                '/order_details',
                                arguments: o['id'].toString(),
                              ),
                            ),
                          ),
                        ),
                      ],
                  ],
                ),
    );
  }
}
