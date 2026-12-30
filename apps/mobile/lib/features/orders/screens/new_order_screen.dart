import 'dart:convert';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:uuid/uuid.dart';
import 'package:stitchcraft/core/repositories/household_repository.dart';
import 'package:stitchcraft/core/services/database_service.dart';
import 'package:stitchcraft/core/services/device_contacts_service.dart';
import 'package:stitchcraft/core/services/local_db_service.dart';
import 'package:stitchcraft/core/theme/design_tokens.dart';
import 'package:stitchcraft/core/utils/currency_utils.dart';
import 'package:stitchcraft/core/utils/date_ist.dart';
import 'package:stitchcraft/core/widgets/primary_button.dart';

class _DraftGarment {
  String type;
  int quantity;
  int pricePaise;
  int liningPaise;
  bool urgent;
  String fabricNote;
  String? samplePhotoPath;

  _DraftGarment({
    required this.type,
    this.quantity = 1,
    this.pricePaise = 0,
    this.liningPaise = 0,
    this.urgent = false,
    this.fabricNote = '',
    this.samplePhotoPath,
  });

  int get lineTotalPaise => quantity * (pricePaise + liningPaise);

  Map<String, dynamic> toJson() => {
        'type': type,
        'quantity': quantity,
        'pricePaise': pricePaise,
        'liningPaise': liningPaise,
        'urgent': urgent,
        'fabricNote': fabricNote,
        'samplePhotoPath': samplePhotoPath,
      };

  factory _DraftGarment.fromJson(Map<String, dynamic> json) => _DraftGarment(
        type: (json['type'] ?? 'Blouse').toString(),
        quantity: ((json['quantity'] as num?)?.toInt() ?? 1).clamp(1, 50),
        pricePaise: (json['pricePaise'] as num?)?.toInt() ?? 0,
        liningPaise: (json['liningPaise'] as num?)?.toInt() ?? 0,
        urgent: json['urgent'] == true,
        fabricNote: (json['fabricNote'] ?? '').toString(),
        samplePhotoPath: json['samplePhotoPath']?.toString(),
      );
}

/// 3-step New Order screen per docs/StitchCraft mobile app build document.md (Section 5.4):
/// 1. Who   2. What   3. When and money
/// Saves draft automatically and persists strictly to local SQLite + mutation_outbox.
class NewOrderScreen extends StatefulWidget {
  const NewOrderScreen({super.key});

  @override
  State<NewOrderScreen> createState() => _NewOrderScreenState();
}

class _NewOrderScreenState extends State<NewOrderScreen> {
  static const _draftKey = 'new_order_draft_v2';
  static const _defaultTypes = [
    ('Blouse', 50000),
    ('Kurti', 45000),
    ('Suit', 80000),
    ('Lehenga', 150000),
    ('Shirt', 40000),
    ('Pant', 45000),
    ('Dress', 70000),
  ];

  final _localDb = LocalDatabaseService();
  final _householdRepo = HouseholdRepository();
  final _picker = ImagePicker();
  final _uuid = const Uuid();

  bool _isLoading = true;
  bool _isSaving = false;
  bool _didReadArgs = false;
  int _step = 0; // 0: Who, 1: What, 2: When & money

  String _shopId = '';
  int _dailyCapacity = 3;

  // Step 1: Who
  final _whoSearchCtrl = TextEditingController();
  final _newFamilyNameCtrl = TextEditingController();
  final _newPhoneCtrl = TextEditingController();
  List<Map<String, dynamic>> _members = [];
  String? _selectedCustomerId;
  String? _selectedCustomerName;
  String? _selectedHouseholdId;
  bool _showQuickAddFamily = false;

  // Step 2: What
  List<Map<String, dynamic>> _catalog = [];
  final List<_DraftGarment> _garments = [];

  // Step 3: When & money
  String _dueDateIso = IstDate.formatIso(
    IstDate.nowIst().add(const Duration(days: 7)),
  );
  Map<String, int> _dayLoad = {};
  final _advanceCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  String _paymentMethod = 'cash';
  String? _error;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didReadArgs) return;
    _didReadArgs = true;
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map) {
      if (args['householdId'] != null) {
        _selectedHouseholdId = args['householdId'].toString();
      }
      if (args['customerId'] != null) {
        _selectedCustomerId = args['customerId'].toString();
      }
    }
  }

  @override
  void dispose() {
    _whoSearchCtrl.dispose();
    _newFamilyNameCtrl.dispose();
    _newPhoneCtrl.dispose();
    _advanceCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    final prefs = await SharedPreferences.getInstance();
    final shopId = prefs.getString('shopId') ?? '';
    final capacity = (prefs.getInt('dailyCapacity') ?? 3).clamp(1, 50);

    final members = <Map<String, dynamic>>[];
    final catalog = <Map<String, dynamic>>[];
    final dayLoad = <String, int>{};

    final db = await _localDb.database;
    if (db != null) {
      members.addAll(
        await db.rawQuery('''
          SELECT
            c.id,
            c.name,
            COALESCE(c.phone, h.phone, '') AS phone,
            c.household_id,
            COALESCE(h.family_name, c.name) AS family_name,
            COALESCE(h.area, '') AS area
          FROM customers c
          LEFT JOIN households h ON h.id = c.household_id
          WHERE c.deleted_at IS NULL
          ORDER BY COALESCE(h.family_name, c.name) COLLATE NOCASE ASC, c.name ASC
        '''),
      );

      catalog.addAll(
        await db.query(
          'garment_catalog',
          where: 'deleted_at IS NULL',
          orderBy: 'name COLLATE NOCASE ASC',
        ),
      );

      final loadRows = await db.rawQuery('''
        SELECT substr(due_date, 1, 10) AS d, COUNT(*) AS cnt
        FROM garments
        WHERE deleted_at IS NULL AND status NOT IN ('delivered', 'cancelled')
        GROUP BY substr(due_date, 1, 10)
      ''');
      for (final r in loadRows) {
        final d = (r['d'] ?? '').toString();
        if (d.isNotEmpty) {
          dayLoad[d] = (r['cnt'] as num?)?.toInt() ?? 0;
        }
      }

      // Restore draft if no explicit customer was passed
      if (_selectedCustomerId == null) {
        final draftRows = await db.query(
          'shop_settings',
          where: 'key = ?',
          whereArgs: [_draftKey],
          limit: 1,
        );
        if (draftRows.isNotEmpty) {
          try {
            final decoded = jsonDecode(
              (draftRows.first['value'] ?? '{}').toString(),
            );
            if (decoded is Map<String, dynamic>) {
              _selectedCustomerId = decoded['customerId']?.toString();
              _selectedCustomerName = decoded['customerName']?.toString();
              _dueDateIso = (decoded['dueDate'] ?? _dueDateIso).toString();
              _notesCtrl.text = (decoded['notes'] ?? '').toString();
              _advanceCtrl.text = (decoded['advance'] ?? '').toString();
              _paymentMethod = (decoded['method'] ?? 'cash').toString();
              final gList = decoded['garments'];
              if (gList is List) {
                _garments
                  ..clear()
                  ..addAll(
                    gList.whereType<Map>().map(
                          (e) => _DraftGarment.fromJson(
                            Map<String, dynamic>.from(e),
                          ),
                        ),
                  );
              }
            }
          } catch (_) {}
        }
      }
    }

    if (_selectedCustomerId != null && _selectedCustomerName == null) {
      for (final m in members) {
        if (m['id'].toString() == _selectedCustomerId) {
          _selectedCustomerName = m['name'].toString();
          _selectedHouseholdId ??= m['household_id']?.toString();
          break;
        }
      }
    }

    if (!mounted) return;
    setState(() {
      _shopId = shopId;
      _dailyCapacity = capacity;
      _members = members;
      _catalog = catalog;
      _dayLoad = dayLoad;
      _isLoading = false;
    });
  }

  Future<void> _saveDraft() async {
    final db = await _localDb.database;
    if (db == null) return;
    final payload = jsonEncode({
      'customerId': _selectedCustomerId,
      'customerName': _selectedCustomerName,
      'dueDate': _dueDateIso,
      'notes': _notesCtrl.text,
      'advance': _advanceCtrl.text,
      'method': _paymentMethod,
      'garments': _garments.map((g) => g.toJson()).toList(),
    });
    await db.insert(
      'shop_settings',
      {
        'key': _draftKey,
        'value': payload,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> _clearDraft() async {
    final db = await _localDb.database;
    if (db == null) return;
    await db.delete('shop_settings', where: 'key = ?', whereArgs: [_draftKey]);
  }

  int get _totalPaise =>
      _garments.fold<int>(0, (sum, g) => sum + g.lineTotalPaise);

  int get _advancePaise {
    final rupees = double.tryParse(_advanceCtrl.text.trim()) ?? 0;
    return (rupees * 100).round();
  }

  Future<void> _createQuickFamilyAndMember() async {
    final name = _newFamilyNameCtrl.text.trim();
    if (name.length < 2) {
      setState(() => _error = 'Enter a family/customer name');
      return;
    }
    final phone = _newPhoneCtrl.text.trim();
    final household = await _householdRepo.createHousehold(
      shopId: _shopId,
      familyName: name,
      phone: phone,
    );

    final db = await _localDb.database;
    final custId = _uuid.v4();
    if (db != null) {
      final now = DateTime.now().millisecondsSinceEpoch;
      final nowIso = DateTime.now().toUtc().toIso8601String();
      await db.transaction((txn) async {
        await txn.insert('customers', {
          'id': custId,
          'shop_id': _shopId,
          'household_id': household.id,
          'name': name,
          'phone': phone.isEmpty ? null : phone,
          'version': 1,
          'seq': 0,
          'sync_status': 1,
          'created_at': now,
          'updated_at': now,
        });
        final mutId = _uuid.v4();
        await txn.insert('mutation_outbox', {
          'id': mutId,
          'shop_id': _shopId,
          'entity_type': 'customers',
          'entity_id': custId,
          'operation': 'create',
          'payload': jsonEncode({
            'id': custId,
            'household_id': household.id,
            'name': name,
            'phone': phone.isEmpty ? null : phone,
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

    setState(() {
      _members.insert(0, {
        'id': custId,
        'name': name,
        'phone': phone,
        'household_id': household.id,
        'family_name': name,
      });
      _selectedCustomerId = custId;
      _selectedCustomerName = name;
      _selectedHouseholdId = household.id;
      _showQuickAddFamily = false;
      _error = null;
      _step = 1;
    });
    await _saveDraft();
  }

  Future<void> _repeatLastOrder() async {
    if (_selectedCustomerId == null) return;
    final db = await _localDb.database;
    if (db == null) return;
    final lastOrders = await db.query(
      'orders',
      where: 'customer_id = ? AND deleted_at IS NULL',
      whereArgs: [_selectedCustomerId],
      orderBy: 'created_at DESC',
      limit: 1,
    );
    if (lastOrders.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No previous order found')),
        );
      }
      return;
    }
    final lastGarments = await db.query(
      'garments',
      where: 'order_id = ? AND deleted_at IS NULL',
      whereArgs: [lastOrders.first['id']],
    );
    if (lastGarments.isEmpty) return;

    setState(() {
      _garments
        ..clear()
        ..addAll(lastGarments.map((g) => _DraftGarment(
              type: (g['garment_type'] ?? 'Blouse').toString(),
              quantity: 1,
              pricePaise: (g['price_paise'] as num?)?.toInt() ?? 0,
              liningPaise: (g['lining_paise'] as num?)?.toInt() ?? 0,
              urgent: (g['urgent'] as num?)?.toInt() == 1,
              fabricNote: (g['notes'] ?? '').toString(),
            )));
    });
    await _saveDraft();
  }

  Future<void> _pickSamplePhoto(_DraftGarment garment) async {
    final file = await _picker.pickImage(
      source: ImageSource.camera,
      imageQuality: 75,
    );
    if (file == null) return;
    setState(() => garment.samplePhotoPath = file.path);
    await _saveDraft();
  }

  Future<void> _saveOrder() async {
    if (_selectedCustomerId == null) {
      setState(() {
        _step = 0;
        _error = 'Pick a customer first';
      });
      return;
    }
    if (_garments.isEmpty) {
      setState(() {
        _step = 1;
        _error = 'Add at least one garment';
      });
      return;
    }
    final total = _totalPaise;
    final advance = _advancePaise;
    if (advance < 0 || advance > total) {
      setState(() => _error = 'Advance cannot be more than the total');
      return;
    }

    setState(() {
      _isSaving = true;
      _error = null;
    });

    try {
      final db = await _localDb.database;
      if (db != null) {
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        final nowIso = DateTime.now().toUtc().toIso8601String();
        final todayIso = IstDate.todayIso();
        final orderId = _uuid.v4();

        await db.transaction((txn) async {
          // Next sequential order number per shop
          final cntRows = await txn.rawQuery(
            'SELECT COUNT(*) AS cnt FROM orders WHERE shop_id = ?',
            [_shopId],
          );
          final nextSeq = ((cntRows.first['cnt'] as num?)?.toInt() ?? 0) + 1;
          final orderNumber = 'ORD-${nextSeq.toString().padLeft(4, '0')}';

          // Next free tag base number
          final tagRows = await txn.rawQuery(
            "SELECT COALESCE(MAX(tag_no), 0) AS max_tag FROM garments WHERE status NOT IN ('delivered', 'cancelled') AND deleted_at IS NULL",
          );
          var nextTag = ((tagRows.first['max_tag'] as num?)?.toInt() ?? 0) + 1;

          await txn.insert('orders', {
            'id': orderId,
            'shop_id': _shopId,
            'customer_id': _selectedCustomerId,
            'order_number': orderNumber,
            'tag_no': nextTag,
            'ordered_on': todayIso,
            'total_paise': total,
            'notes': _notesCtrl.text.trim().isEmpty
                ? null
                : _notesCtrl.text.trim(),
            'version': 1,
            'seq': 0,
            'sync_status': 1,
            'created_at': nowMs,
            'updated_at': nowMs,
          });

          // Enqueue order FIRST (garments/payments depend on order_id)
          final orderMutId = _uuid.v4();
          await txn.insert('mutation_outbox', {
            'id': orderMutId,
            'shop_id': _shopId,
            'entity_type': 'orders',
            'entity_id': orderId,
            'operation': 'create',
            'payload': jsonEncode({
              'id': orderId,
              'order_number': orderNumber,
              'tag_no': nextTag,
              'customer_id': _selectedCustomerId,
              'ordered_on': todayIso,
              'total_paise': total,
              'notes': _notesCtrl.text.trim().isEmpty
                  ? null
                  : _notesCtrl.text.trim(),
            }),
            'base_version': 1,
            'client_mutation_id': orderMutId,
            'status': 'pending',
            'retry_count': 0,
            'created_at': nowIso,
            'updated_at': nowIso,
          });

          // Each physical piece gets its own garment record, unique tag, and outbox entry
          for (final g in _garments) {
            for (var q = 0; q < g.quantity; q++) {
              final gId = _uuid.v4();
              final tagNo = nextTag++;
              final gNote = g.fabricNote.trim().isEmpty
                  ? null
                  : g.fabricNote.trim();
              await txn.insert('garments', {
                'id': gId,
                'shop_id': _shopId,
                'order_id': orderId,
                'tag_no': tagNo,
                'garment_type': g.type,
                'due_date': _dueDateIso,
                'status': 'pending',
                'urgent': g.urgent ? 1 : 0,
                'price_paise': g.pricePaise,
                'lining_paise': g.liningPaise,
                'alteration_count': 0,
                'has_sample': g.samplePhotoPath != null ? 1 : 0,
                'notes': gNote,
                'version': 1,
                'seq': 0,
                'sync_status': 1,
                'created_at': nowMs,
                'updated_at': nowMs,
              });

              final gMutId = _uuid.v4();
              await txn.insert('mutation_outbox', {
                'id': gMutId,
                'shop_id': _shopId,
                'entity_type': 'garments',
                'entity_id': gId,
                'operation': 'create',
                'payload': jsonEncode({
                  'id': gId,
                  'order_id': orderId,
                  'tag_no': tagNo,
                  'garment_type': g.type,
                  'due_date': _dueDateIso,
                  'status': 'pending',
                  'urgent': g.urgent,
                  'price_paise': g.pricePaise,
                  'lining_paise': g.liningPaise,
                  'has_sample': g.samplePhotoPath != null,
                  'notes': gNote,
                }),
                'base_version': 1,
                'client_mutation_id': gMutId,
                'status': 'pending',
                'retry_count': 0,
                'created_at': nowIso,
                'updated_at': nowIso,
              });

              if (g.samplePhotoPath != null) {
                final photoId = _uuid.v4();
                final pMutId = 'mut_photo_$photoId';
                await txn.insert('garment_photos', {
                  'id': photoId,
                  'shop_id': _shopId,
                  'garment_id': gId,
                  'kind': 'sample',
                  'storage_path': g.samplePhotoPath!,
                  'local_path': g.samplePhotoPath!,
                  'version': 1,
                  'seq': 0,
                  'sync_status': 1,
                  'created_at': nowMs,
                  'updated_at': nowMs,
                });
                await txn.insert('mutation_outbox', {
                  'id': pMutId,
                  'shop_id': _shopId,
                  'entity_type': 'garment_photos',
                  'entity_id': photoId,
                  'operation': 'create',
                  'payload': jsonEncode({
                    'id': photoId,
                    'garment_id': gId,
                    'kind': 'sample',
                    'storage_path': g.samplePhotoPath!,
                  }),
                  'base_version': 1,
                  'client_mutation_id': pMutId,
                  'status': 'pending',
                  'retry_count': 0,
                  'created_at': nowIso,
                  'updated_at': nowIso,
                });
              }
            }
          }

          if (advance > 0) {
            final payId = _uuid.v4();
            final paidAt = '${todayIso}T${nowIso.substring(11)}';
            await txn.insert('payments', {
              'id': payId,
              'shop_id': _shopId,
              'order_id': orderId,
              'kind': 'advance',
              'amount_paise': advance,
              'method': _paymentMethod,
              'paid_at': paidAt,
              'version': 1,
              'seq': 0,
              'sync_status': 1,
              'created_at': nowMs,
              'updated_at': nowMs,
            });

            final pMutId = _uuid.v4();
            await txn.insert('mutation_outbox', {
              'id': pMutId,
              'shop_id': _shopId,
              'entity_type': 'payments',
              'entity_id': payId,
              'operation': 'create',
              'payload': jsonEncode({
                'id': payId,
                'order_id': orderId,
                'kind': 'advance',
                'amount_paise': advance,
                'method': _paymentMethod,
                'paid_at': paidAt,
              }),
              'base_version': 1,
              'client_mutation_id': pMutId,
              'status': 'pending',
              'retry_count': 0,
              'created_at': nowIso,
              'updated_at': nowIso,
            });
          }
        });

        await _clearDraft();
        DatabaseService.orderSignal.add(null);
      }

      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final lateColor = isDark ? AppColors.darkLate : AppColors.late;
    final pendingColor = isDark ? AppColors.darkPending : AppColors.pending;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(
          _step == 0
              ? 'New order (1/3) Who'
              : _step == 1
                  ? 'New order (2/3) What'
                  : 'New order (3/3) When & money',
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (_step > 0) {
              setState(() => _step--);
            } else {
              Navigator.pop(context);
            }
          },
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(AppSpacing.medium),
                    child: _step == 0
                        ? _buildStepWho(theme)
                        : _step == 1
                            ? _buildStepWhat(theme, pendingColor)
                            : _buildStepWhenMoney(theme, lateColor),
                  ),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.medium,
                      vertical: AppSpacing.xSmall,
                    ),
                    child: Text(
                      _error!,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: lateColor),
                    ),
                  ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.medium),
                    child: PrimaryButton(
                      text: _step == 0
                          ? 'Next: What'
                          : _step == 1
                              ? 'Next: When & money'
                              : 'Save order',
                      isLoading: _isSaving,
                      onPressed: _isSaving
                          ? null
                          : () {
                              if (_step == 0) {
                                if (_selectedCustomerId == null) {
                                  setState(
                                      () => _error = 'Pick a person first');
                                  return;
                                }
                                setState(() {
                                  _error = null;
                                  _step = 1;
                                });
                              } else if (_step == 1) {
                                if (_garments.isEmpty) {
                                  setState(() =>
                                      _error = 'Tap a garment to add it');
                                  return;
                                }
                                setState(() {
                                  _error = null;
                                  _step = 2;
                                });
                              } else {
                                _saveOrder();
                              }
                            },
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildStepWho(ThemeData theme) {
    final q = _whoSearchCtrl.text.trim().toLowerCase();
    final filtered = _members.where((m) {
      if (q.isEmpty) return true;
      return (m['name'] ?? '').toString().toLowerCase().contains(q) ||
          (m['family_name'] ?? '').toString().toLowerCase().contains(q) ||
          (m['phone'] ?? '').toString().contains(q);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _whoSearchCtrl,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            hintText: 'Search family, person or phone',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        const SizedBox(height: AppSpacing.small),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => setState(
                    () => _showQuickAddFamily = !_showQuickAddFamily),
                icon: const Icon(Icons.person_add_outlined),
                label: const Text('New family'),
              ),
            ),
            const SizedBox(width: AppSpacing.small),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () async {
                  final picked = await DeviceContactsService().pickContact(context);
                  if (picked != null) {
                    setState(() {
                      _showQuickAddFamily = true;
                      _newFamilyNameCtrl.text = picked.fullName;
                      _newPhoneCtrl.text = picked.phoneNumber;
                    });
                  }
                },
                icon: const Icon(Icons.contacts_outlined),
                label: const Text('Import contact'),
              ),
            ),
          ],
        ),
        if (_showQuickAddFamily) ...[
          const SizedBox(height: AppSpacing.insideCard),
          Container(
            padding: const EdgeInsets.all(AppSpacing.insideCard),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(AppRadii.card),
              border: Border.all(color: theme.colorScheme.outline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _newFamilyNameCtrl,
                  decoration: const InputDecoration(labelText: 'Name *'),
                ),
                const SizedBox(height: AppSpacing.small),
                TextField(
                  controller: _newPhoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'Phone'),
                ),
                const SizedBox(height: AppSpacing.small),
                ElevatedButton(
                  onPressed: _createQuickFamilyAndMember,
                  child: const Text('Add & continue'),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.medium),
        for (final m in filtered) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.small),
            child: Material(
              color: theme.colorScheme.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadii.card),
                side: BorderSide(
                  color: _selectedCustomerId == m['id'].toString()
                      ? theme.colorScheme.primary
                      : theme.colorScheme.outline,
                  width: _selectedCustomerId == m['id'].toString() ? 2 : 1,
                ),
              ),
              child: ListTile(
                title: Text((m['name'] ?? '').toString()),
                subtitle: Text(
                  '${m['family_name'] ?? ''} ${m['phone'] != null && m['phone'].toString().isNotEmpty ? '• ${m['phone']}' : ''}',
                ),
                trailing: _selectedCustomerId == m['id'].toString()
                    ? Icon(Icons.check_circle, color: theme.colorScheme.primary)
                    : null,
                onTap: () {
                  setState(() {
                    _selectedCustomerId = m['id'].toString();
                    _selectedCustomerName = m['name'].toString();
                    _selectedHouseholdId = m['household_id']?.toString();
                    _error = null;
                  });
                  _saveDraft();
                },
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildStepWhat(ThemeData theme, Color pendingColor) {
    final chips = _catalog.isNotEmpty
        ? _catalog
            .map((c) => (
                  (c['name'] ?? '').toString(),
                  (c['default_price_paise'] as num?)?.toInt() ?? 0,
                ))
            .toList()
        : _defaultTypes;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'For ${_selectedCustomerName ?? 'Customer'}',
                style: theme.textTheme.titleMedium,
              ),
            ),
            TextButton.icon(
              onPressed: _repeatLastOrder,
              icon: const Icon(Icons.replay),
              label: const Text('Repeat last order'),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.small),
        Wrap(
          spacing: AppSpacing.small,
          runSpacing: AppSpacing.small,
          children: [
            for (final item in chips)
              ActionChip(
                label: Text(
                  '${item.$1} • ${CurrencyUtils.formatINR(item.$2 / 100.0)}',
                ),
                onPressed: () {
                  setState(() {
                    _garments.add(_DraftGarment(
                      type: item.$1,
                      pricePaise: item.$2,
                    ));
                  });
                  _saveDraft();
                },
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.medium),
        if (_garments.isEmpty)
          Text(
            'Tap any garment above to add it to this order.',
            style: theme.textTheme.bodySmall,
          )
        else
          for (var i = 0; i < _garments.length; i++) ...[
            _buildGarmentEditor(theme, _garments[i], i, pendingColor),
            const SizedBox(height: AppSpacing.small),
          ],
      ],
    );
  }

  Widget _buildGarmentEditor(
    ThemeData theme,
    _DraftGarment g,
    int index,
    Color pendingColor,
  ) {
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
                  g.type,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () {
                  setState(() => _garments.removeAt(index));
                  _saveDraft();
                },
              ),
            ],
          ),
          Row(
            children: [
              const Text('Qty: '),
              IconButton(
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: g.quantity > 1
                    ? () {
                        setState(() => g.quantity--);
                        _saveDraft();
                      }
                    : null,
              ),
              Text('${g.quantity}', style: theme.textTheme.titleMedium),
              IconButton(
                icon: const Icon(Icons.add_circle_outline),
                onPressed: () {
                  setState(() => g.quantity++);
                  _saveDraft();
                },
              ),
              const Spacer(),
              Text(
                CurrencyUtils.formatINR(g.lineTotalPaise / 100.0),
                style: AppTypography.financialFigures,
              ),
            ],
          ),
          Row(
            children: [
              FilterChip(
                label: const Text('Urgent'),
                selected: g.urgent,
                onSelected: (v) {
                  setState(() => g.urgent = v);
                  _saveDraft();
                },
              ),
              const SizedBox(width: AppSpacing.small),
              OutlinedButton.icon(
                onPressed: () => _pickSamplePhoto(g),
                icon: const Icon(Icons.camera_alt_outlined),
                label: Text(
                  g.samplePhotoPath == null ? 'Sample photo' : 'Photo added',
                ),
              ),
            ],
          ),
          if (g.samplePhotoPath == null) ...[
            const SizedBox(height: AppSpacing.xSmall),
            Text(
              'Photo missing (you can add it later)',
              style: theme.textTheme.bodySmall?.copyWith(color: pendingColor),
            ),
          ],
          const SizedBox(height: AppSpacing.small),
          TextFormField(
            key: ValueKey('garment_note_${index}_${g.type}'),
            initialValue: g.fabricNote,
            maxLines: 2,
            minLines: 1,
            onChanged: (value) {
              g.fabricNote = value;
              _saveDraft();
            },
            decoration: const InputDecoration(
              labelText: 'Fabric / garment note',
              hintText: 'e.g. Boat neck, elbow sleeves, piping color',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepWhenMoney(ThemeData theme, Color lateColor) {
    final todayIst = IstDate.nowIst();
    final dayOptions = List.generate(14, (i) {
      final dt = todayIst.add(Duration(days: i));
      final iso = IstDate.formatIso(dt);
      final count = _dayLoad[iso] ?? 0;
      return (iso, '${dt.day}/${dt.month}', count, count >= _dailyCapacity);
    });
    final selectedLoad = _dayLoad[_dueDateIso] ?? 0;
    final selectedIsFull = selectedLoad >= _dailyCapacity;
    final remainingPaise = (_totalPaise - _advancePaise).clamp(0, _totalPaise);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Pick due date', style: theme.textTheme.titleMedium),
        const SizedBox(height: AppSpacing.small),
        SizedBox(
          height: 76,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: dayOptions.length,
            separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.small),
            itemBuilder: (_, idx) {
              final opt = dayOptions[idx];
              final isSelected = opt.$1 == _dueDateIso;
              return InkWell(
                borderRadius: BorderRadius.circular(AppRadii.card),
                onTap: () {
                  setState(() => _dueDateIso = opt.$1);
                  _saveDraft();
                },
                child: Container(
                  width: 72,
                  padding: const EdgeInsets.all(AppSpacing.small),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    borderRadius: BorderRadius.circular(AppRadii.card),
                    border: Border.all(
                      color: isSelected
                          ? theme.colorScheme.primary
                          : opt.$4
                              ? lateColor
                              : theme.colorScheme.outline,
                      width: isSelected ? 2 : 1,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(opt.$2, style: theme.textTheme.bodySmall),
                      Text(
                        opt.$4 ? 'Full' : '${opt.$3}/$_dailyCapacity',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: opt.$4 ? lateColor : null,
                          fontWeight: opt.$4 ? FontWeight.w600 : null,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        if (selectedIsFull) ...[
          const SizedBox(height: AppSpacing.small),
          Text(
            'This day is full ($_dailyCapacity garments). You can still save.',
            style: theme.textTheme.bodySmall?.copyWith(color: lateColor),
          ),
        ],
        const SizedBox(height: AppSpacing.large),
        Container(
          padding: const EdgeInsets.all(AppSpacing.insideCard),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(AppRadii.card),
            border: Border.all(color: theme.colorScheme.outline),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Total', style: theme.textTheme.titleMedium),
              Text(
                CurrencyUtils.formatINR(_totalPaise / 100.0),
                style: AppTypography.financialFigures.copyWith(fontSize: 20),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.medium),
        TextField(
          controller: _advanceCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) {
            setState(() {});
            _saveDraft();
          },
          decoration: const InputDecoration(
            labelText: 'Advance paid (₹)',
            hintText: '0',
          ),
        ),
        const SizedBox(height: AppSpacing.small),
        Row(
          children: [
            Expanded(
              child: ChoiceChip(
                label: const Text('Cash'),
                selected: _paymentMethod == 'cash',
                onSelected: (_) {
                  setState(() => _paymentMethod = 'cash');
                  _saveDraft();
                },
              ),
            ),
            const SizedBox(width: AppSpacing.small),
            Expanded(
              child: ChoiceChip(
                label: const Text('UPI'),
                selected: _paymentMethod == 'upi',
                onSelected: (_) {
                  setState(() => _paymentMethod = 'upi');
                  _saveDraft();
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.insideCard),
        Text(
          'Balance after advance: ${CurrencyUtils.formatINR(remainingPaise / 100.0)}',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: AppSpacing.medium),
        TextField(
          controller: _notesCtrl,
          maxLines: 2,
          onChanged: (_) => _saveDraft(),
          decoration: const InputDecoration(
            labelText: 'Order notes (optional)',
          ),
        ),
      ],
    );
  }
}
