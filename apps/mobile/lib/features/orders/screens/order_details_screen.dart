import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:stitchcraft/core/config/app_env.dart';
import 'package:stitchcraft/core/services/auth_service.dart';
import 'package:stitchcraft/core/services/database_service.dart';
import 'package:stitchcraft/core/services/local_db_service.dart';
import 'package:stitchcraft/core/services/sync_service.dart';
import 'package:stitchcraft/core/services/whatsapp_service.dart';
import 'package:stitchcraft/core/theme/design_tokens.dart';
import 'package:stitchcraft/core/utils/currency_utils.dart';
import 'package:stitchcraft/core/utils/date_ist.dart';
import 'package:stitchcraft/core/widgets/primary_button.dart';
import 'package:stitchcraft/core/widgets/status_badge.dart';

/// Order details screen per docs/StitchCraft mobile app build document.md (Section 5.5):
/// - Person, family, order number and balance.
/// - One card per garment: tag, due date, status, price, Maap photo viewer/upload,
///   notes, and next-step button.
/// - When ready, offer a WhatsApp message.
/// - Secondary actions: Record payment and Share invoice (public link via WhatsApp).
/// - Menu: Alteration, Cancel order, Delete.
/// - Reads and writes exclusively through local encrypted SQLite.
class OrderDetailsScreen extends StatefulWidget {
  const OrderDetailsScreen({super.key});

  @override
  State<OrderDetailsScreen> createState() => _OrderDetailsScreenState();
}

class _OrderDetailsScreenState extends State<OrderDetailsScreen> {
  final _localDb = LocalDatabaseService();
  final _authService = AuthService();
  final _picker = ImagePicker();
  final _uuid = const Uuid();

  bool _isLoading = true;
  bool _isSharingInvoice = false;
  String? _orderId;
  String _shopId = '';
  String _shopName = 'StitchCraft';
  Map<String, dynamic>? _order;
  List<Map<String, dynamic>> _garments = [];
  Map<String, List<Map<String, dynamic>>> _photosByGarment = {};
  List<Map<String, dynamic>> _payments = [];
  int _balancePaise = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_orderId == null) {
      final arg = ModalRoute.of(context)?.settings.arguments;
      if (arg is String && arg.isNotEmpty) {
        _orderId = arg;
        _loadOrder();
      } else if (arg is Map && arg['id'] != null) {
        _orderId = arg['id'].toString();
        _loadOrder();
      }
    }
  }

  Future<void> _loadOrder() async {
    if (_orderId == null) return;
    final prefs = await SharedPreferences.getInstance();
    final shopId = prefs.getString('shopId') ?? '';
    final shopName = prefs.getString('shopName') ?? 'StitchCraft';

    Map<String, dynamic>? order;
    final garments = <Map<String, dynamic>>[];
    final photosByGarment = <String, List<Map<String, dynamic>>>{};
    final payments = <Map<String, dynamic>>[];
    int paidPaise = 0;

    try {
      final db = await _localDb.database;
      if (db != null) {
        final orderRows = await db.rawQuery('''
          SELECT
            o.*,
            c.name AS customer_name,
            COALESCE(c.phone, h.phone, '') AS phone,
            COALESCE(h.family_name, c.name) AS family_name
          FROM orders o
          LEFT JOIN customers c ON c.id = o.customer_id
          LEFT JOIN households h ON h.id = c.household_id
          WHERE o.id = ? AND o.deleted_at IS NULL
          LIMIT 1
        ''', [_orderId]);

        if (orderRows.isNotEmpty) {
          order = orderRows.first;
          garments.addAll(
            await db.query(
              'garments',
              where: 'order_id = ? AND deleted_at IS NULL',
              whereArgs: [_orderId],
              orderBy: 'tag_no ASC',
            ),
          );

          // Load Maap/sample photos for each garment
          for (final g in garments) {
            final gId = (g['id'] ?? '').toString();
            if (gId.isEmpty) continue;
            final photoRows = await db.query(
              'garment_photos',
              where: 'garment_id = ? AND deleted_at IS NULL',
              whereArgs: [gId],
              orderBy: 'created_at DESC',
            );
            if (photoRows.isNotEmpty) {
              photosByGarment[gId] = photoRows;
            }
          }

          payments.addAll(
            await db.query(
              'payments',
              where: 'order_id = ?',
              whereArgs: [_orderId],
              orderBy: 'paid_at DESC',
            ),
          );
          for (final p in payments) {
            final amt = (p['amount_paise'] as num?)?.toInt() ?? 0;
            final isRefund =
                (p['kind'] ?? '').toString().toLowerCase() == 'refund';
            paidPaise += isRefund ? -amt : amt;
          }
        }
      }
    } catch (_) {}

    final totalPaise = (order?['total_paise'] as num?)?.toInt() ?? 0;
    final balancePaise = (totalPaise - paidPaise).clamp(0, totalPaise);

    if (!mounted) return;
    setState(() {
      _shopId = shopId;
      _shopName = shopName;
      _order = order;
      _garments = garments;
      _photosByGarment = photosByGarment;
      _payments = payments;
      _balancePaise = balancePaise;
      _isLoading = false;
    });
  }

  String _nextStepStatus(String status) {
    switch (status.toLowerCase()) {
      case 'pending':
        return 'stitching';
      case 'stitching':
        return 'ready';
      case 'ready':
        return 'delivered';
      default:
        return status;
    }
  }

  String _nextStepLabel(String status) {
    switch (status.toLowerCase()) {
      case 'pending':
        return 'Start stitching';
      case 'stitching':
        return 'Mark ready';
      case 'ready':
        return 'Mark delivered';
      default:
        return 'Delivered';
    }
  }

  Future<void> _advanceGarment(Map<String, dynamic> garment) async {
    final id = (garment['id'] ?? '').toString();
    final current = (garment['status'] ?? 'pending').toString();
    final next = _nextStepStatus(current);
    if (id.isEmpty || next == current) return;

    final db = await _localDb.database;
    if (db == null) return;
    final currentVersion = (garment['version'] as num?)?.toInt() ?? 1;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final nowIso = DateTime.now().toUtc().toIso8601String();
    await db.transaction((txn) async {
      await txn.update(
        'garments',
        {
          'status': next,
          if (next == 'delivered') 'delivered_at': nowMs,
          'version': currentVersion + 1,
          'sync_status': 1,
          'updated_at': nowMs,
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      final mutId = _uuid.v4();
      await txn.insert('mutation_outbox', {
        'id': mutId,
        'shop_id': _shopId,
        'entity_type': 'garments',
        'entity_id': id,
        'operation': 'update',
        'payload': jsonEncode({
          'status': next,
          if (next == 'delivered') 'delivered_at': nowIso,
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
    await _loadOrder();
  }

  Future<void> _addMaapPhoto(Map<String, dynamic> garment) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('Take photo'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;

    final file = await _picker.pickImage(source: source, imageQuality: 75);
    if (file == null) return;

    final gId = (garment['id'] ?? '').toString();
    final db = await _localDb.database;
    if (db == null || gId.isEmpty) return;

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final photoId = _uuid.v4();

    await db.transaction((txn) async {
      await txn.insert('garment_photos', {
        'id': photoId,
        'shop_id': _shopId,
        'garment_id': gId,
        'kind': 'sample',
        'storage_path': file.path,
        'local_path': file.path,
        'version': 1,
        'seq': 0,
        'sync_status': 1,
        'created_at': nowMs,
        'updated_at': nowMs,
      });
      await txn.update(
        'garments',
        {'has_sample': 1, 'sync_status': 1, 'updated_at': nowMs},
        where: 'id = ?',
        whereArgs: [gId],
      );
      final mutId = _uuid.v4();
      await txn.insert('mutation_outbox', {
        'id': mutId,
        'shop_id': _shopId,
        'entity_type': 'garment_photos',
        'entity_id': photoId,
        'operation': 'create',
        'payload': jsonEncode({
          'id': photoId,
          'garment_id': gId,
          'kind': 'sample',
          'storage_path': file.path,
        }),
        'base_version': 1,
        'client_mutation_id': mutId,
        'status': 'pending',
        'retry_count': 0,
        'created_at': nowIso,
        'updated_at': nowIso,
      });
    });

    await _loadOrder();
  }

  void _openPhotoViewer(String path) {
    final isRemote = path.startsWith('http://') || path.startsWith('https://');
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(AppSpacing.medium),
        backgroundColor: Colors.black,
        child: Stack(
          children: [
            SizedBox(
              width: double.infinity,
              height: MediaQuery.of(ctx).size.height * 0.72,
              child: InteractiveViewer(
                minScale: 1,
                maxScale: 4,
                child: Center(
                  child: isRemote
                      ? Image.network(
                          path,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) => const Text(
                            'Could not load photo',
                            style: TextStyle(color: Colors.white),
                          ),
                        )
                      : Image.file(
                          File(path),
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) => const Text(
                            'Photo file not found on this phone',
                            style: TextStyle(color: Colors.white),
                          ),
                        ),
                ),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white, size: 28),
                onPressed: () => Navigator.pop(ctx),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String? _resolvePhotoPath(Map<String, dynamic> photo) {
    final local = (photo['local_path'] ?? '').toString().trim();
    if (local.isNotEmpty && File(local).existsSync()) return local;
    final storage = (photo['storage_path'] ?? '').toString().trim();
    if (storage.isEmpty) return null;
    if (storage.startsWith('http://') || storage.startsWith('https://')) {
      return storage;
    }
    if (File(storage).existsSync()) return storage;
    return null;
  }

  Future<void> _shareInvoiceOnWhatsApp() async {
    if (_order == null || _orderId == null) return;
    if (_garments.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Add at least one garment before sharing an invoice'),
        ),
      );
      return;
    }
    final phone = (_order!['phone'] ?? '').toString().trim();
    if (phone.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No phone number saved for this customer'),
        ),
      );
      return;
    }

    setState(() => _isSharingInvoice = true);
    try {
      final token = await _authService.getToken();
      if (token == null || token.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Sign in and go online to create an invoice link'),
            ),
          );
        }
        return;
      }

      final resp = await http
          .post(
            Uri.parse('${AuthService.baseUrl}/orders/$_orderId/share-link'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 12));

      if (resp.statusCode != 200 && resp.statusCode != 201) {
        final msg = resp.statusCode == 404
            ? 'Sync this order online first to create a public invoice link'
            : 'Could not create invoice link. Check your internet connection.';
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(msg)),
          );
        }
        return;
      }

      final decoded = jsonDecode(resp.body);
      final data = (decoded is Map && decoded['data'] is Map)
          ? decoded['data'] as Map
          : const {};
      var publicUrl = (data['url'] ?? '').toString().trim();
      final shareToken = (data['token'] ?? '').toString().trim();
      if ((publicUrl.isEmpty || publicUrl.startsWith('/')) &&
          shareToken.isNotEmpty) {
        final base = AppEnv.webInvoiceUrl.trim().replaceAll(RegExp(r'/$'), '');
        if (base.isNotEmpty) {
          publicUrl = '$base/invoice/$shareToken';
        }
      }

      if (publicUrl.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Invoice link URL is not configured yet'),
            ),
          );
        }
        return;
      }

      final customer = (_order!['customer_name'] ?? 'Customer').toString();
      final orderNo = (_order!['order_number'] ?? 'Order').toString();
      final totalPaise = (_order!['total_paise'] as num?)?.toInt() ?? 0;
      final balanceLine = _balancePaise > 0
          ? 'Balance due: ${CurrencyUtils.formatINR(_balancePaise / 100.0)}'
          : 'Status: Paid';

      final message = [
        'Namaste $customer,',
        'Here is your invoice from $_shopName for $orderNo.',
        'Total: ${CurrencyUtils.formatINR(totalPaise / 100.0)}',
        balanceLine,
        'View invoice: $publicUrl',
      ].join('\n');

      await WhatsAppService().openWhatsApp(
        phoneNumber: phone,
        message: message,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not share invoice link. Try again online.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSharingInvoice = false);
    }
  }

  Future<void> _recordPaymentSheet() async {
    if (_order == null || _balancePaise <= 0) return;
    final amountCtrl = TextEditingController(
      text: (_balancePaise / 100.0)
          .toStringAsFixed(_balancePaise % 100 == 0 ? 0 : 2),
    );
    String method = 'cash';
    String? errorText;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) => Padding(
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
                Text(
                  'Record payment',
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
                const SizedBox(height: AppSpacing.xSmall),
                Text(
                  'Balance: ${CurrencyUtils.formatINR(_balancePaise / 100.0)}',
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
                        onSelected: (_) => setSheetState(() => method = 'upi'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.medium),
                PrimaryButton(
                  text: 'Save payment',
                  onPressed: () async {
                    final rupees = double.tryParse(amountCtrl.text.trim()) ?? 0;
                    final paise = (rupees * 100).round();
                    if (paise <= 0) {
                      setSheetState(() => errorText = 'Enter an amount > 0');
                      return;
                    }
                    if (paise > _balancePaise) {
                      setSheetState(() =>
                          errorText = 'Amount cannot be more than balance');
                      return;
                    }

                    final db = await _localDb.database;
                    if (db != null) {
                      final nowMs = DateTime.now().millisecondsSinceEpoch;
                      final nowIso = DateTime.now().toUtc().toIso8601String();
                      final dayIso = IstDate.todayIso();
                      final id = _uuid.v4();
                      await db.transaction((txn) async {
                        await txn.insert('payments', {
                          'id': id,
                          'shop_id': _shopId,
                          'order_id': _orderId,
                          'kind': 'payment',
                          'amount_paise': paise,
                          'method': method,
                          'paid_at': '${dayIso}T${nowIso.substring(11)}',
                          'version': 1,
                          'seq': 0,
                          'sync_status': 1,
                          'created_at': nowMs,
                          'updated_at': nowMs,
                        });
                        final mutId = _uuid.v4();
                        await txn.insert('mutation_outbox', {
                          'id': mutId,
                          'shop_id': _shopId,
                          'entity_type': 'payments',
                          'entity_id': id,
                          'operation': 'create',
                          'payload': jsonEncode({
                            'id': id,
                            'order_id': _orderId,
                            'kind': 'payment',
                            'amount_paise': paise,
                            'method': method,
                            'paid_at': '${dayIso}T${nowIso.substring(11)}',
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
          ),
        );
      },
    );

    Future.delayed(const Duration(milliseconds: 400), () {
      amountCtrl.dispose();
    });
    if (saved == true) await _loadOrder();
  }

  Future<void> _sendReadyWhatsApp() async {
    if (_order == null) return;
    final phone = (_order!['phone'] ?? '').toString();
    if (phone.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('No phone number saved for this customer')),
      );
      return;
    }
    final name = (_order!['customer_name'] ?? 'Customer').toString();
    final orderNo = (_order!['order_number'] ?? 'Order').toString();
    final balText = _balancePaise > 0
        ? ' Pending balance: ${CurrencyUtils.formatINR(_balancePaise / 100.0)}.'
        : '';
    await WhatsAppService().openWhatsApp(
      phoneNumber: phone,
      message: 'Namaste $name, your order $orderNo is ready for pickup!$balText',
    );
  }

  Future<void> _showEditOrderSheet() async {
    if (_order == null || _orderId == null) return;

    final notesCtrl = TextEditingController(
      text: (_order!['notes'] ?? '').toString(),
    );
    final garmentDrafts = _garments.map((g) {
      final pricePaise = (g['price_paise'] as num?)?.toInt() ?? 0;
      final liningPaise = (g['lining_paise'] as num?)?.toInt() ?? 0;
      return {
        'id': (g['id'] ?? '').toString(),
        'version': (g['version'] as num?)?.toInt() ?? 1,
        'type': (g['garment_type'] ?? 'Garment').toString(),
        'tag_no': g['tag_no'],
        'due_date': (g['due_date'] ?? IstDate.todayIso()).toString(),
        'urgent': (g['urgent'] as num?)?.toInt() == 1 || g['urgent'] == true,
        'priceCtrl': TextEditingController(
          text: (pricePaise / 100.0)
              .toStringAsFixed(pricePaise % 100 == 0 ? 0 : 2),
        ),
        'liningCtrl': TextEditingController(
          text: (liningPaise / 100.0)
              .toStringAsFixed(liningPaise % 100 == 0 ? 0 : 2),
        ),
        'noteCtrl': TextEditingController(
          text: (g['notes'] ?? '').toString(),
        ),
      };
    }).toList();

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
          return ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.88,
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.medium,
                AppSpacing.medium,
                AppSpacing.medium,
                bottomInset + AppSpacing.medium,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Edit order',
                        style: Theme.of(ctx).textTheme.titleMedium,
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(ctx, false),
                      ),
                    ],
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            controller: notesCtrl,
                            maxLines: 2,
                            decoration: const InputDecoration(
                              labelText: 'Order notes',
                            ),
                          ),
                          const SizedBox(height: AppSpacing.medium),
                          for (final d in garmentDrafts) ...[
                            Container(
                              margin: const EdgeInsets.only(
                                  bottom: AppSpacing.small),
                              padding:
                                  const EdgeInsets.all(AppSpacing.insideCard),
                              decoration: BoxDecoration(
                                color: Theme.of(ctx).colorScheme.surface,
                                borderRadius:
                                    BorderRadius.circular(AppRadii.card),
                                border: Border.all(
                                    color: Theme.of(ctx).colorScheme.outline),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${d['type']} • Tag #${d['tag_no'] ?? '-'}',
                                    style: Theme.of(ctx)
                                        .textTheme
                                        .bodyLarge
                                        ?.copyWith(
                                            fontWeight: FontWeight.w600),
                                  ),
                                  const SizedBox(height: AppSpacing.small),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: TextField(
                                          controller: d['priceCtrl']
                                              as TextEditingController,
                                          keyboardType: const TextInputType
                                              .numberWithOptions(decimal: true),
                                          decoration: const InputDecoration(
                                            labelText: 'Price (₹)',
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: AppSpacing.small),
                                      Expanded(
                                        child: TextField(
                                          controller: d['liningCtrl']
                                              as TextEditingController,
                                          keyboardType: const TextInputType
                                              .numberWithOptions(decimal: true),
                                          decoration: const InputDecoration(
                                            labelText: 'Lining (₹)',
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: AppSpacing.small),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: OutlinedButton.icon(
                                          icon: const Icon(
                                              Icons.calendar_today_outlined,
                                              size: 16),
                                          label: Text(
                                            'Due ${IstDate.formatIndianDisplay(d['due_date'] as String)}',
                                          ),
                                          onPressed: () async {
                                            final current = DateTime.tryParse(
                                                    d['due_date'] as String) ??
                                                DateTime.now();
                                            final picked = await showDatePicker(
                                              context: ctx,
                                              initialDate: current,
                                              firstDate: DateTime.now()
                                                  .subtract(const Duration(
                                                      days: 365)),
                                              lastDate: DateTime.now().add(
                                                  const Duration(days: 365)),
                                            );
                                            if (picked != null) {
                                              setSheetState(() {
                                                d['due_date'] =
                                                    IstDate.formatIso(picked);
                                              });
                                            }
                                          },
                                        ),
                                      ),
                                      const SizedBox(width: AppSpacing.small),
                                      FilterChip(
                                        label: const Text('Urgent'),
                                        selected: d['urgent'] == true,
                                        onSelected: (v) => setSheetState(
                                            () => d['urgent'] = v),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: AppSpacing.small),
                                  TextField(
                                    controller:
                                        d['noteCtrl'] as TextEditingController,
                                    decoration: const InputDecoration(
                                      labelText: 'Fabric / garment note',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.medium),
                  PrimaryButton(
                    text: 'Save changes',
                    onPressed: () async {
                      final db = await _localDb.database;
                      if (db == null) return;
                      final nowMs = DateTime.now().millisecondsSinceEpoch;
                      final nowIso = DateTime.now().toUtc().toIso8601String();
                      final newNotes = notesCtrl.text.trim();
                      int newTotalPaise = 0;

                      await db.transaction((txn) async {
                        for (final d in garmentDrafts) {
                          final gId = d['id'] as String;
                          final priceRupees = double.tryParse(
                                (d['priceCtrl'] as TextEditingController)
                                    .text
                                    .trim(),
                              ) ??
                              0;
                          final liningRupees = double.tryParse(
                                (d['liningCtrl'] as TextEditingController)
                                    .text
                                    .trim(),
                              ) ??
                              0;
                          final pricePaise = (priceRupees * 100).round();
                          final liningPaise = (liningRupees * 100).round();
                          final dueDate = d['due_date'] as String;
                          final urgent = d['urgent'] == true;
                          final gNote =
                              (d['noteCtrl'] as TextEditingController)
                                  .text
                                  .trim();

                          newTotalPaise += pricePaise + liningPaise;

                          await txn.update(
                            'garments',
                            {
                              'price_paise': pricePaise < 0 ? 0 : pricePaise,
                              'lining_paise':
                                  liningPaise < 0 ? 0 : liningPaise,
                              'due_date': dueDate,
                              'urgent': urgent ? 1 : 0,
                              'notes': gNote.isEmpty ? null : gNote,
                              'sync_status': 1,
                              'updated_at': nowMs,
                            },
                            where: 'id = ?',
                            whereArgs: [gId],
                          );

                          final gMutId = _uuid.v4();
                          await txn.insert('mutation_outbox', {
                            'id': gMutId,
                            'shop_id': _shopId,
                            'entity_type': 'garments',
                            'entity_id': gId,
                            'operation': 'update',
                            'payload': jsonEncode({
                              'price_paise': pricePaise < 0 ? 0 : pricePaise,
                              'lining_paise':
                                  liningPaise < 0 ? 0 : liningPaise,
                              'due_date': dueDate,
                              'urgent': urgent,
                              'notes': gNote.isEmpty ? null : gNote,
                            }),
                            'base_version': d['version'] as int,
                            'client_mutation_id': gMutId,
                            'status': 'pending',
                            'retry_count': 0,
                            'created_at': nowIso,
                            'updated_at': nowIso,
                          });
                        }

                        await txn.update(
                          'orders',
                          {
                            'total_paise': newTotalPaise,
                            'notes': newNotes.isEmpty ? null : newNotes,
                            'sync_status': 1,
                            'updated_at': nowMs,
                          },
                          where: 'id = ?',
                          whereArgs: [_orderId],
                        );

                        final oMutId = _uuid.v4();
                        await txn.insert('mutation_outbox', {
                          'id': oMutId,
                          'shop_id': _shopId,
                          'entity_type': 'orders',
                          'entity_id': _orderId,
                          'operation': 'update',
                          'payload': jsonEncode({
                            'total_paise': newTotalPaise,
                            'notes': newNotes.isEmpty ? null : newNotes,
                          }),
                          'base_version':
                              (_order!['version'] as num?)?.toInt() ?? 1,
                          'client_mutation_id': oMutId,
                          'status': 'pending',
                          'retry_count': 0,
                          'created_at': nowIso,
                          'updated_at': nowIso,
                        });
                      });

                      DatabaseService.orderSignal.add(null);
                      if (ctx.mounted) Navigator.pop(ctx, true);
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    Future.delayed(const Duration(milliseconds: 400), () {
      notesCtrl.dispose();
      for (final d in garmentDrafts) {
        (d['priceCtrl'] as TextEditingController).dispose();
        (d['liningCtrl'] as TextEditingController).dispose();
        (d['noteCtrl'] as TextEditingController).dispose();
      }
    });

    if (saved == true) await _loadOrder();
  }

  Future<void> _confirmCancelOrDelete({required bool delete}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(delete ? 'Delete order?' : 'Cancel order?'),
        content: Text(
          delete
              ? 'This order will be hidden and can be recovered later.'
              : 'All open garments in this order will be marked cancelled.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('No'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(delete ? 'Delete' : 'Cancel order'),
          ),
        ],
      ),
    );
    if (ok != true || _orderId == null) return;

    final db = await _localDb.database;
    if (db != null) {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final orderVersion = (_order?['version'] as num?)?.toInt() ?? 1;

      await db.transaction((txn) async {
        if (delete) {
          await txn.update(
            'orders',
            {'deleted_at': nowMs, 'sync_status': 1, 'updated_at': nowMs},
            where: 'id = ?',
            whereArgs: [_orderId],
          );
          await txn.update(
            'garments',
            {'deleted_at': nowMs, 'sync_status': 1, 'updated_at': nowMs},
            where: 'order_id = ?',
            whereArgs: [_orderId],
          );
          final oMutId = _uuid.v4();
          await txn.insert('mutation_outbox', {
            'id': oMutId,
            'shop_id': _shopId,
            'entity_type': 'orders',
            'entity_id': _orderId,
            'operation': 'delete',
            'payload': jsonEncode({'id': _orderId}),
            'base_version': orderVersion,
            'client_mutation_id': oMutId,
            'status': 'pending',
            'retry_count': 0,
            'created_at': nowIso,
            'updated_at': nowIso,
          });
          for (final g in _garments) {
            final gId = (g['id'] ?? '').toString();
            if (gId.isEmpty) continue;
            final gMutId = _uuid.v4();
            await txn.insert('mutation_outbox', {
              'id': gMutId,
              'shop_id': _shopId,
              'entity_type': 'garments',
              'entity_id': gId,
              'operation': 'delete',
              'payload': jsonEncode({'id': gId}),
              'base_version': (g['version'] as num?)?.toInt() ?? 1,
              'client_mutation_id': gMutId,
              'status': 'pending',
              'retry_count': 0,
              'created_at': nowIso,
              'updated_at': nowIso,
            });
          }
        } else {
          await txn.update(
            'orders',
            {'cancelled_at': nowMs, 'sync_status': 1, 'updated_at': nowMs},
            where: 'id = ?',
            whereArgs: [_orderId],
          );
          await txn.update(
            'garments',
            {'status': 'cancelled', 'sync_status': 1, 'updated_at': nowMs},
            where: "order_id = ? AND status IN ('pending', 'stitching', 'ready')",
            whereArgs: [_orderId],
          );
          final oMutId = _uuid.v4();
          await txn.insert('mutation_outbox', {
            'id': oMutId,
            'shop_id': _shopId,
            'entity_type': 'orders',
            'entity_id': _orderId,
            'operation': 'update',
            'payload': jsonEncode({'cancelled_at': nowIso}),
            'base_version': orderVersion,
            'client_mutation_id': oMutId,
            'status': 'pending',
            'retry_count': 0,
            'created_at': nowIso,
            'updated_at': nowIso,
          });
          for (final g in _garments) {
            final st = (g['status'] ?? '').toString().toLowerCase();
            if (st != 'pending' && st != 'stitching' && st != 'ready') continue;
            final gId = (g['id'] ?? '').toString();
            if (gId.isEmpty) continue;
            final gMutId = _uuid.v4();
            await txn.insert('mutation_outbox', {
              'id': gMutId,
              'shop_id': _shopId,
              'entity_type': 'garments',
              'entity_id': gId,
              'operation': 'update',
              'payload': jsonEncode({'status': 'cancelled'}),
              'base_version': (g['version'] as num?)?.toInt() ?? 1,
              'client_mutation_id': gMutId,
              'status': 'pending',
              'retry_count': 0,
              'created_at': nowIso,
              'updated_at': nowIso,
            });
          }
        }
      });
      DatabaseService.orderSignal.add(null);
    }
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _alterGarment(Map<String, dynamic> garment) async {
    final nowIst = IstDate.nowIst();
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(nowIst.year, nowIst.month, nowIst.day),
      firstDate: DateTime(nowIst.year, nowIst.month, nowIst.day),
      lastDate: DateTime(nowIst.year + 1, nowIst.month, nowIst.day),
      helpText: 'Select alteration due date',
    );
    if (picked == null || !mounted) return;
    final newDue = IstDate.formatIso(picked);
    final db = await _localDb.database;
    if (db == null) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final gId = (garment['id'] ?? '').toString();
    final currentStatus = (garment['status'] ?? 'pending').toString().toLowerCase();
    final nextStatus = currentStatus == 'delivered' ? 'stitching' : 'pending';
    final currentVersion = (garment['version'] as num?)?.toInt() ?? 1;
    final count = ((garment['alteration_count'] as num?)?.toInt() ?? 0) + 1;
    await db.transaction((txn) async {
      await txn.update(
        'garments',
        {
          'status': nextStatus,
          'due_date': newDue,
          'alteration_count': count,
          'version': currentVersion + 1,
          'sync_status': 1,
          'updated_at': nowMs,
        },
        where: 'id = ?',
        whereArgs: [gId],
      );
      final mutId = _uuid.v4();
      await txn.insert('mutation_outbox', {
        'id': mutId,
        'shop_id': _shopId,
        'entity_type': 'garments',
        'entity_id': gId,
        'operation': 'update',
        'payload': jsonEncode({
          'status': nextStatus,
          'due_date': newDue,
          'alteration_count': count,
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
    await _loadOrder();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final lateColor = isDark ? AppColors.darkLate : AppColors.late;
    final doneColor = isDark ? AppColors.darkDone : AppColors.done;

    if (_isLoading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Order')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (_order == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Order')),
        body: const Center(child: Text('Order not found on this phone')),
      );
    }

    final o = _order!;
    final orderNo = (o['order_number'] ?? 'Order').toString();
    final customer = (o['customer_name'] ?? 'Customer').toString();
    final family = (o['family_name'] ?? '').toString();
    final totalPaise = (o['total_paise'] as num?)?.toInt() ?? 0;
    final anyReady = _garments.any(
      (g) => (g['status'] ?? '').toString().toLowerCase() == 'ready',
    );

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(orderNo),
        actions: [
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'edit') {
                _showEditOrderSheet();
              } else if (value == 'cancel') {
                _confirmCancelOrDelete(delete: false);
              } else if (value == 'delete') {
                _confirmCancelOrDelete(delete: true);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'edit', child: Text('Edit order')),
              PopupMenuItem(value: 'cancel', child: Text('Cancel order')),
              PopupMenuItem(value: 'delete', child: Text('Delete order')),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.medium),
        children: [
          // Header card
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
                  family.isNotEmpty && family != customer
                      ? '$customer ($family)'
                      : customer,
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: AppSpacing.small),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Total', style: theme.textTheme.bodyMedium),
                    Text(
                      CurrencyUtils.formatINR(totalPaise / 100.0),
                      style: AppTypography.financialFigures,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Balance', style: theme.textTheme.bodyMedium),
                    Text(
                      CurrencyUtils.formatINR(_balancePaise / 100.0),
                      style: AppTypography.financialFigures.copyWith(
                        color: _balancePaise > 0 ? lateColor : doneColor,
                      ),
                    ),
                  ],
                ),
                if (o['notes'] != null &&
                    o['notes'].toString().trim().isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.small),
                  Text(
                    o['notes'].toString(),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.medium),

          // Secondary actions: Record payment & Share invoice via WhatsApp
          Wrap(
            spacing: AppSpacing.small,
            runSpacing: AppSpacing.small,
            children: [
              if (_balancePaise > 0)
                OutlinedButton.icon(
                  onPressed: _recordPaymentSheet,
                  icon: const Icon(Icons.payments_outlined),
                  label: const Text('Record payment'),
                ),
              OutlinedButton.icon(
                onPressed: _isSharingInvoice ? null : _shareInvoiceOnWhatsApp,
                icon: _isSharingInvoice
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.receipt_long_outlined),
                label: const Text('Share invoice'),
              ),
              if (anyReady)
                OutlinedButton.icon(
                  onPressed: _sendReadyWhatsApp,
                  icon: const Icon(Icons.chat_outlined),
                  label: const Text('WhatsApp ready'),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.large),

          // One card per physical garment
          Text('Garments (${_garments.length})',
              style: theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacing.small),
          for (final g in _garments) ...[
            _buildGarmentCard(theme, g),
            const SizedBox(height: AppSpacing.small),
          ],

          if (_payments.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.large),
            Text('Payments', style: theme.textTheme.titleMedium),
            const SizedBox(height: AppSpacing.small),
            for (final p in _payments) ...[
              Container(
                margin: const EdgeInsets.only(bottom: AppSpacing.small),
                padding: const EdgeInsets.all(AppSpacing.insideCard),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface,
                  borderRadius: BorderRadius.circular(AppRadii.card),
                  border: Border.all(color: theme.colorScheme.outline),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${(p['method'] ?? 'cash').toString().toUpperCase()} • ${IstDate.formatIndianDisplay((p['paid_at'] ?? '').toString())}',
                      style: theme.textTheme.bodyMedium,
                    ),
                    Text(
                      CurrencyUtils.formatINR(
                        ((p['amount_paise'] as num?)?.toInt() ?? 0) / 100.0,
                      ),
                      style: AppTypography.financialFigures
                          .copyWith(color: doneColor),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildGarmentCard(ThemeData theme, Map<String, dynamic> g) {
    final gId = (g['id'] ?? '').toString();
    final status = (g['status'] ?? 'pending').toString();
    final due = (g['due_date'] ?? '').toString();
    final isLate = IstDate.isLate(due, status);
    final price = ((g['price_paise'] as num?)?.toInt() ?? 0) +
        ((g['lining_paise'] as num?)?.toInt() ?? 0);
    final isDone = status.toLowerCase() == 'delivered' ||
        status.toLowerCase() == 'cancelled';
    final photos = _photosByGarment[gId] ?? const [];
    final altCount = (g['alteration_count'] as num?)?.toInt() ?? 0;
    final deliveredAtMs = (g['delivered_at'] as num?)?.toInt();
    final isDark = theme.brightness == Brightness.dark;
    final pendingColor = isDark ? AppColors.darkPending : AppColors.pending;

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
                  '${g['garment_type'] ?? 'Garment'} • Tag #${g['tag_no'] ?? '-'}',
                  style: theme.textTheme.bodyLarge
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              StatusBadge(status: status, isLate: isLate),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Due ${IstDate.formatIndianDisplay(due)} • ${CurrencyUtils.formatINR(price / 100.0)}',
            style: theme.textTheme.bodySmall,
          ),
          if (altCount > 0) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: pendingColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(AppRadii.pill),
                border: Border.all(color: pendingColor.withValues(alpha: 0.5)),
              ),
              child: Text(
                'Alteration #$altCount${deliveredAtMs != null ? ' • Previously delivered' : ''}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: pendingColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          if (g['notes'] != null && g['notes'].toString().trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(g['notes'].toString(), style: theme.textTheme.bodySmall),
          ],
          const SizedBox(height: AppSpacing.small),

          // Maap / sample photo section
          if (photos.isNotEmpty) ...[
            SizedBox(
              height: 88,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: photos.length + 1,
                separatorBuilder: (_, _) =>
                    const SizedBox(width: AppSpacing.small),
                itemBuilder: (_, idx) {
                  if (idx == photos.length) {
                    return InkWell(
                      borderRadius: BorderRadius.circular(AppRadii.control),
                      onTap: () => _addMaapPhoto(g),
                      child: Container(
                        width: 80,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(AppRadii.control),
                          border: Border.all(color: theme.colorScheme.outline),
                        ),
                        child: const Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.add_a_photo_outlined),
                            SizedBox(height: 4),
                            Text('Add', style: TextStyle(fontSize: 14)),
                          ],
                        ),
                      ),
                    );
                  }
                  final resolved = _resolvePhotoPath(photos[idx]);
                  final isRemote = resolved != null &&
                      (resolved.startsWith('http://') ||
                          resolved.startsWith('https://'));
                  return InkWell(
                    borderRadius: BorderRadius.circular(AppRadii.control),
                    onTap: resolved != null
                        ? () => _openPhotoViewer(resolved)
                        : null,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadii.control),
                      child: Container(
                        width: 88,
                        height: 88,
                        decoration: BoxDecoration(
                          border: Border.all(color: theme.colorScheme.outline),
                        ),
                        child: resolved == null
                            ? const Center(
                                child: Icon(Icons.broken_image_outlined),
                              )
                            : isRemote
                                ? Image.network(resolved, fit: BoxFit.cover)
                                : Image.file(
                                    File(resolved),
                                    fit: BoxFit.cover,
                                  ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ] else ...[
            Row(
              children: [
                Text(
                  'Maap photo missing',
                  style:
                      theme.textTheme.bodySmall?.copyWith(color: pendingColor),
                ),
                const SizedBox(width: AppSpacing.small),
                TextButton.icon(
                  onPressed: () => _addMaapPhoto(g),
                  icon: const Icon(Icons.camera_alt_outlined, size: 18),
                  label: const Text('Add photo'),
                ),
              ],
            ),
          ],

          const SizedBox(height: AppSpacing.small),
          Row(
            children: [
              if (!isDone)
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => _advanceGarment(g),
                    child: Text(_nextStepLabel(status)),
                  ),
                ),
              if (status.toLowerCase() == 'delivered')
                TextButton.icon(
                  onPressed: () => _alterGarment(g),
                  icon: const Icon(Icons.build_outlined),
                  label: const Text('Alteration'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
