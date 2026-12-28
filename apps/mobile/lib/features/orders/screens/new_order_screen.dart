import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stitchcraft/core/localization/app_localizations_extension.dart';
import 'package:stitchcraft/core/repositories/customer_repository.dart';
import 'package:stitchcraft/core/repositories/order_repository.dart';
import 'package:stitchcraft/core/services/auth_service.dart';
import 'package:stitchcraft/core/services/database_service.dart';
import 'package:stitchcraft/core/services/local_db_service.dart';
import 'package:stitchcraft/core/services/notification_service.dart';
import 'package:stitchcraft/core/services/whatsapp_service.dart';
import 'package:stitchcraft/core/theme/app_theme.dart';
import 'package:stitchcraft/core/theme/design_tokens.dart';
import 'package:stitchcraft/core/utils/currency_utils.dart';
import 'package:stitchcraft/core/utils/phone_utils.dart';
import 'package:stitchcraft/core/widgets/custom_app_bar.dart';
import 'package:stitchcraft/core/widgets/neo_card.dart';
import 'package:uuid/uuid.dart';

class _OrderLineItem {
  final String id;
  String apparelType;
  int quantity = 1;
  final TextEditingController priceCtrl;
  final TextEditingController fabricCtrl;
  bool needsAster = false;
  final TextEditingController asterPriceCtrl;

  _OrderLineItem({
    required this.id,
    this.apparelType = 'Blouse',
    String price = '',
    String fabric = '',
    String asterPrice = '',
  }) : priceCtrl = TextEditingController(text: price),
       fabricCtrl = TextEditingController(text: fabric),
       asterPriceCtrl = TextEditingController(text: asterPrice);

  void dispose() {
    priceCtrl.dispose();
    fabricCtrl.dispose();
    asterPriceCtrl.dispose();
  }
}

/// Unified single-page Order Creation screen matching the web flow (`NewOrder.jsx`).
/// Built offline-first: reads/writes encrypted SQLite & mutation_outbox first,
/// then opportunistically syncs with the `/v1` API when online.
class NewOrderScreen extends StatefulWidget {
  const NewOrderScreen({super.key});

  @override
  State<NewOrderScreen> createState() => _NewOrderScreenState();
}

class _NewOrderScreenState extends State<NewOrderScreen> {
  final _localDb = LocalDatabaseService();
  final _authService = AuthService();
  final _picker = ImagePicker();

  static const List<String> _defaultGarmentTypes = [
    'Blouse',
    'Kurti',
    'Lehenga',
    'Suit',
    'Shirt',
    'Pant',
    'Dress',
  ];

  bool _isBootstrapping = true;
  bool _isSubmitting = false;
  bool _didReadArgs = false;

  // Client Settings
  String _custMode = 'select'; // 'select' | 'new'
  List<Map<String, dynamic>> _customers = [];
  String? _selectedCustomerId;
  final _newCustNameCtrl = TextEditingController();
  final _newCustPhoneCtrl = TextEditingController();

  // Catalog & Garments
  List<Map<String, dynamic>> _catalogItems = [];
  final List<_OrderLineItem> _items = [];

  // Delivery & Payment
  DateTime _deliveryDate = DateTime.now().add(const Duration(days: 7));
  final _totalAmountCtrl = TextEditingController();
  final _advancePaidCtrl = TextEditingController();

  // Measurement / Maap
  String _measurementType = 'Maap'; // 'Maap' | 'Measurements'
  String? _maapPhotoPath;
  String? _maapPhotoError;
  final Map<String, TextEditingController> _measurementCtrls = {};
  final _notesCtrl = TextEditingController();

  // Validation
  String? _submitError;
  Map<String, String> _fieldErrors = {};

  @override
  void initState() {
    super.initState();
    _items.add(_OrderLineItem(id: 'item_1', apparelType: 'Blouse'));
    _loadInitialData();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didReadArgs) return;
    _didReadArgs = true;
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map) {
      final passedCust = args['customer'];
      final passedCustId = (args['customerId'] ??
              (passedCust is Map ? (passedCust['id'] ?? passedCust['_id']) : null))
          ?.toString();
      if (passedCustId != null && passedCustId.isNotEmpty) {
        _custMode = 'select';
        _selectedCustomerId = passedCustId;
        _preloadCustomerMeasurements(passedCustId);
      }
      final passedMeas = args['measurements'];
      if (passedMeas is Map) {
        _applyMeasurementValues(Map<String, dynamic>.from(passedMeas));
      }
    }
  }

  @override
  void dispose() {
    _newCustNameCtrl.dispose();
    _newCustPhoneCtrl.dispose();
    _totalAmountCtrl.dispose();
    _advancePaidCtrl.dispose();
    _notesCtrl.dispose();
    for (final it in _items) {
      it.dispose();
    }
    for (final c in _measurementCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    final prefs = await SharedPreferences.getInstance();
    final shopId = prefs.getString('shopId');

    // 1. Load cached customers immediately (offline-first)
    try {
      final localCusts = await _localDb.getAllCustomers(shopId: shopId);
      if (mounted) {
        setState(() {
          _customers = _dedupeCustomers(localCusts);
          if (_selectedCustomerId == null && _customers.isNotEmpty) {
            _selectedCustomerId =
                (_customers.first['id'] ?? _customers.first['_id']).toString();
          }
        });
        if (_selectedCustomerId != null) {
          _preloadCustomerMeasurements(_selectedCustomerId!);
        }
      }
    } catch (e) {
      developer.log('Local customers load note: $e', name: 'NewOrderScreen');
    }

    // 2. Load cached garment catalog immediately
    try {
      final cachedCatalog = prefs.getString('cached_garment_catalog');
      if (cachedCatalog != null && cachedCatalog.isNotEmpty) {
        final list = (json.decode(cachedCatalog) as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        if (list.isNotEmpty && mounted) {
          _applyCatalog(list);
        }
      }
    } catch (_) {}

    if (mounted) setState(() => _isBootstrapping = false);

    // 3. Opportunistically refresh customers + catalog from /v1
    try {
      final token = await _authService.getToken();
      if (token == null || token.isEmpty) return;
      final headers = {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      };

      final results = await Future.wait([
        http
            .get(Uri.parse('${AuthService.baseUrl}/customers'), headers: headers)
            .timeout(const Duration(seconds: 8))
            .catchError((_) => http.Response('', 0)),
        http
            .get(
              Uri.parse('${AuthService.baseUrl}/garment-catalog'),
              headers: headers,
            )
            .timeout(const Duration(seconds: 8))
            .catchError((_) => http.Response('', 0)),
      ]);

      if (results[0].statusCode == 200) {
        final decoded = json.decode(results[0].body);
        final rawList = (decoded is Map &&
                decoded['data'] is Map &&
                decoded['data']['customers'] is List)
            ? decoded['data']['customers'] as List
            : const [];
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        final mapped = <Map<String, dynamic>>[];
        for (final raw in rawList) {
          if (raw is! Map) continue;
          final id = (raw['id'] ?? raw['_id'] ?? '').toString();
          if (id.isEmpty) continue;
          final rec = {
            'id': id,
            'name': (raw['name'] ?? 'Customer').toString(),
            'phone': (raw['phone'] ?? '').toString(),
            'email': (raw['email'] ?? '').toString(),
            'shop_id': shopId,
            'sync_status': 0,
            'updated_at': nowMs,
          };
          mapped.add(rec);
          if (!await _localDb.hasPendingMutation('customers', id)) {
            await _localDb.insertRecord('customers', rec, fromRepository: true);
          }
        }
        if (mounted && mapped.isNotEmpty) {
          final merged = await _localDb.getAllCustomers(shopId: shopId);
          setState(() {
            _customers = _dedupeCustomers(merged);
            if (_selectedCustomerId == null && _customers.isNotEmpty) {
              _selectedCustomerId =
                  (_customers.first['id'] ?? _customers.first['_id']).toString();
            }
          });
        }
      }

      if (results[1].statusCode == 200) {
        final decoded = json.decode(results[1].body);
        final rawItems = (decoded is Map &&
                decoded['data'] is Map &&
                decoded['data']['items'] is List)
            ? decoded['data']['items'] as List
            : const [];
        final list = rawItems
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        if (list.isNotEmpty) {
          await prefs.setString('cached_garment_catalog', json.encode(list));
          if (mounted) _applyCatalog(list);
        }
      }
    } catch (e) {
      developer.log('NewOrder remote refresh note: $e', name: 'NewOrderScreen');
    }
  }

  void _applyCatalog(List<Map<String, dynamic>> list) {
    setState(() {
      _catalogItems = list;
      if (_items.isNotEmpty && _items.first.priceCtrl.text.trim().isEmpty) {
        final first = list.first;
        final name = (first['name'] ?? 'Blouse').toString();
        final defaultPaise = (first['default_price_paise'] as num?)?.toDouble();
        _items.first.apparelType = name;
        if (defaultPaise != null && defaultPaise > 0) {
          final priceStr = (defaultPaise / 100).toStringAsFixed(0);
          _items.first.priceCtrl.text = priceStr;
          if (_totalAmountCtrl.text.trim().isEmpty) {
            _totalAmountCtrl.text = priceStr;
          }
        }
      }
    });
  }

  List<Map<String, dynamic>> _dedupeCustomers(List<Map<String, dynamic>> list) {
    final seenIds = <String>{};
    final out = <Map<String, dynamic>>[];
    for (final c in list) {
      final id = (c['id'] ?? c['_id'] ?? '').toString();
      if (id.isEmpty || seenIds.add(id)) {
        out.add(c);
      }
    }
    return out;
  }

  List<String> get _garmentOptions {
    if (_catalogItems.isNotEmpty) {
      final names = _catalogItems
          .map((c) => (c['name'] ?? '').toString().trim())
          .where((n) => n.isNotEmpty)
          .toList();
      if (names.isNotEmpty) return names;
    }
    return _defaultGarmentTypes;
  }

  double? _catalogPriceFor(String garmentName) {
    for (final c in _catalogItems) {
      if ((c['name'] ?? '').toString().toLowerCase() ==
          garmentName.toLowerCase()) {
        final p = (c['default_price_paise'] as num?)?.toDouble();
        if (p != null && p > 0) return p / 100.0;
      }
    }
    return null;
  }

  Future<void> _preloadCustomerMeasurements(String customerId) async {
    // 1. Local SQLite first
    try {
      final localRecords = await _localDb.getMeasurementsByCustomer(customerId);
      for (final rec in localRecords.reversed) {
        final rawJson = rec['measurements_json']?.toString();
        if (rawJson != null && rawJson.isNotEmpty) {
          final decoded = json.decode(rawJson);
          if (decoded is Map) {
            _applyMeasurementValues(Map<String, dynamic>.from(decoded));
          }
        }
      }
    } catch (_) {}

    // 2. Refresh from server if online
    try {
      final token = await _authService.getToken();
      if (token == null || token.isEmpty) return;
      final res = await http
          .get(
            Uri.parse(
              '${AuthService.baseUrl}/customers/$customerId/measurements',
            ),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final decoded = json.decode(res.body);
        final list = (decoded is Map &&
                decoded['data'] is Map &&
                decoded['data']['measurements'] is List)
            ? decoded['data']['measurements'] as List
            : const [];
        for (final rec in list.reversed) {
          if (rec is Map && rec['values'] is Map) {
            _applyMeasurementValues(
              Map<String, dynamic>.from(rec['values'] as Map),
            );
          }
        }
      }
    } catch (_) {}
  }

  void _applyMeasurementValues(Map<String, dynamic> values) {
    if (!mounted) return;
    setState(() {
      values.forEach((key, val) {
        final str = val?.toString().trim() ?? '';
        if (str.isEmpty) return;
        if (key == 'notes') {
          if (_notesCtrl.text.trim().isEmpty) _notesCtrl.text = str;
          return;
        }
        final ctrl = _measurementCtrls.putIfAbsent(
          key,
          () => TextEditingController(),
        );
        if (ctrl.text.trim().isEmpty) {
          ctrl.text = str;
        }
      });
    });
  }

  List<String> _defaultFieldsForType(String typeName) {
    final lower = typeName.toLowerCase();
    if (lower == 'blouse') {
      return [
        'chest',
        'waist',
        'hips',
        'shoulder',
        'sleeves',
        'frontNeck',
        'backNeck',
        'length',
      ];
    }
    if (lower == 'lehenga') {
      return [
        'chest',
        'waist',
        'hips',
        'shoulder',
        'sleeves',
        'lehengaLength',
        'choliLength',
        'length',
      ];
    }
    if (lower == 'pants' || lower == 'pant') {
      return ['waist', 'hips', 'inseam', 'thigh', 'rise', 'bottom', 'length'];
    }
    if (lower == 'suit') {
      return [
        'chest',
        'waist',
        'hips',
        'shoulder',
        'sleeves',
        'neck',
        'inseam',
        'length',
      ];
    }
    return ['chest', 'waist', 'hips', 'shoulder', 'sleeves', 'neck', 'length'];
  }

  List<String> get _activeMeasurementFields {
    final fields = <String>[];
    final seen = <String>{};
    for (final it in _items) {
      final typeName = it.apparelType.trim();
      if (typeName.isEmpty) continue;
      List<String> itemFields = [];
      for (final c in _catalogItems) {
        if ((c['name'] ?? '').toString().toLowerCase() ==
                typeName.toLowerCase() &&
            c['measurement_fields'] is List) {
          itemFields = (c['measurement_fields'] as List)
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList();
          break;
        }
      }
      if (itemFields.isEmpty) {
        itemFields = _defaultFieldsForType(typeName);
      }
      for (final f in itemFields) {
        if (seen.add(f)) fields.add(f);
      }
    }
    return fields.isEmpty ? _defaultFieldsForType('blouse') : fields;
  }

  String _formatFieldLabel(String key) {
    final spaced = key.replaceAllMapped(
      RegExp(r'([A-Z])'),
      (m) => ' ${m.group(1)}',
    );
    return spaced.isNotEmpty
        ? '${spaced[0].toUpperCase()}${spaced.substring(1)}'
        : key;
  }

  void _recalculateTotal() {
    double sum = 0;
    for (final it in _items) {
      final price = double.tryParse(it.priceCtrl.text.trim()) ?? 0;
      final lining = it.needsAster
          ? (double.tryParse(it.asterPriceCtrl.text.trim()) ?? 0)
          : 0;
      sum += (price * it.quantity) + lining;
    }
    if (sum > 0) {
      _totalAmountCtrl.text = sum % 1 == 0
          ? sum.toInt().toString()
          : sum.toStringAsFixed(2);
    }
    setState(() {});
  }

  void _addItem() {
    final defaultType = _garmentOptions.first;
    final defaultPrice = _catalogPriceFor(defaultType);
    setState(() {
      _items.add(
        _OrderLineItem(
          id: 'item_${DateTime.now().millisecondsSinceEpoch}_${_items.length}',
          apparelType: defaultType,
          price: defaultPrice != null ? defaultPrice.toStringAsFixed(0) : '',
        ),
      );
    });
    _recalculateTotal();
  }

  void _removeItem(_OrderLineItem item) {
    if (_items.length <= 1) return;
    setState(() {
      _items.remove(item);
      item.dispose();
    });
    _recalculateTotal();
  }

  double get _calculatedDue {
    final total = double.tryParse(_totalAmountCtrl.text.trim()) ?? 0;
    final adv = double.tryParse(_advancePaidCtrl.text.trim()) ?? 0;
    return total - adv;
  }

  Future<void> _pickPhoto(ImageSource source) async {
    try {
      final picked = await _picker.pickImage(
        source: source,
        imageQuality: 80,
        maxWidth: 1600,
      );
      if (picked == null) return;
      setState(() {
        _maapPhotoPath = picked.path;
        _maapPhotoError = null;
      });
    } catch (e) {
      developer.log('Photo pick error: $e', name: 'NewOrderScreen');
    }
  }

  Future<void> _selectDeliveryDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _deliveryDate,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365 * 2)),
    );
    if (picked != null) {
      setState(() => _deliveryDate = picked);
    }
  }

  Future<void> _openCustomerPicker() async {
    final searchCtrl = TextEditingController();
    final chosen = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final q = searchCtrl.text.trim().toLowerCase();
            final filtered = q.isEmpty
                ? _customers
                : _customers.where((c) {
                    final n = (c['name'] ?? '').toString().toLowerCase();
                    final ph = (c['phone'] ?? '').toString().toLowerCase();
                    return n.contains(q) || ph.contains(q);
                  }).toList();
            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.7,
              minChildSize: 0.4,
              maxChildSize: 0.92,
              builder: (_, scrollCtrl) => Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  16,
                  16,
                  MediaQuery.of(ctx).viewInsets.bottom + 16,
                ),
                child: Column(
                  children: [
                    Text(
                      'Select Customer',
                      style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: searchCtrl,
                      onChanged: (_) => setSheetState(() {}),
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        hintText: 'Search by name or phone...',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppRadii.control),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: filtered.isEmpty
                          ? const Center(
                              child: Text('No matching customers found.'),
                            )
                          : ListView.separated(
                              controller: scrollCtrl,
                              itemCount: filtered.length,
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 1),
                              itemBuilder: (_, i) {
                                final c = filtered[i];
                                final cid =
                                    (c['id'] ?? c['_id'] ?? '').toString();
                                final isSelected = cid == _selectedCustomerId;
                                return ListTile(
                                  leading: CircleAvatar(
                                    child: Text(
                                      (c['name'] ?? 'C')
                                          .toString()
                                          .characters
                                          .first
                                          .toUpperCase(),
                                    ),
                                  ),
                                  title: Text(
                                    (c['name'] ?? 'Customer').toString(),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle:
                                      Text((c['phone'] ?? '').toString()),
                                  trailing: isSelected
                                      ? const Icon(
                                          Icons.check_circle,
                                          color: AppTheme.trustGreen,
                                        )
                                      : null,
                                  onTap: () => Navigator.pop(ctx, c),
                                );
                              },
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
    searchCtrl.dispose();

    if (chosen != null) {
      final cid = (chosen['id'] ?? chosen['_id'] ?? '').toString();
      setState(() {
        _selectedCustomerId = cid;
        _fieldErrors.remove('selectedCustomerId');
      });
      _preloadCustomerMeasurements(cid);
    }
  }

  Future<String?> _uploadPhotoOnline(String localPath) async {
    try {
      final token = await _authService.getToken();
      if (token == null || token.isEmpty) return null;
      final Uint8List bytes;
      if (kIsWeb) {
        final r = await http.get(Uri.parse(localPath));
        bytes = r.bodyBytes;
      } else {
        final f = File(localPath);
        if (!await f.exists()) return null;
        bytes = await f.readAsBytes();
      }
      if (bytes.isEmpty || bytes.length > 10 * 1024 * 1024) return null;

      final fileName =
          '${DateTime.now().millisecondsSinceEpoch}_${p.basename(localPath)}';
      final urlRes = await http
          .post(
            Uri.parse('${AuthService.baseUrl}/uploads'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: json.encode({
              'bucketName': 'maap-images',
              'fileName': fileName,
              'mimeType': 'image/jpeg',
              'fileSize': bytes.length,
              'entityType': 'orders',
            }),
          )
          .timeout(const Duration(seconds: 10));

      if (urlRes.statusCode != 200 && urlRes.statusCode != 201) return null;
      final urlData = json.decode(urlRes.body) as Map<String, dynamic>;
      final signedUrl = urlData['signedUrl'] as String?;
      final storagePath =
          (urlData['path'] ?? urlData['storagePath'] ?? fileName).toString();
      if (signedUrl == null || signedUrl.isEmpty) return null;

      final putRes = await http
          .put(
            Uri.parse(signedUrl),
            headers: {'Content-Type': 'image/jpeg'},
            body: bytes,
          )
          .timeout(const Duration(seconds: 20));
      if (putRes.statusCode == 200 || putRes.statusCode == 201) {
        return storagePath;
      }
      return null;
    } catch (e) {
      developer.log('Photo upload deferred offline: $e', name: 'NewOrderScreen');
      return null;
    }
  }

  Future<void> _queueOfflinePhoto({
    required String originalPath,
    required String orderId,
    String? garmentId,
  }) async {
    if (kIsWeb || originalPath.isEmpty) return;
    try {
      final src = File(originalPath);
      if (!await src.exists()) return;
      final docsDir = await getApplicationDocumentsDirectory();
      final photosDir = Directory(p.join(docsDir.path, 'offline_photos'));
      if (!await photosDir.exists()) {
        await photosDir.create(recursive: true);
      }
      final fileName =
          '${DateTime.now().millisecondsSinceEpoch}_${p.basename(originalPath)}';
      final destPath = p.join(photosDir.path, fileName);
      await src.copy(destPath);

      final prefs = await SharedPreferences.getInstance();
      final shopId = prefs.getString('shopId') ?? '';
      await _localDb.enqueueMutation(
        shopId: shopId,
        tableName: 'garment_photos',
        recordId: orderId,
        action: 'upload_photo',
        payload: {
          'localPath': destPath,
          'bucketName': 'maap-images',
          'fileName': fileName,
          'orderId': orderId,
          if (garmentId != null && garmentId.isNotEmpty) 'garmentId': garmentId,
          'kind': 'sample',
        },
        idempotencyKey: 'photo_${orderId}_sample_${const Uuid().v4()}',
      );
    } catch (e) {
      developer.log('Queue offline photo note: $e', name: 'NewOrderScreen');
    }
  }

  Future<void> _handleSubmit() async {
    if (_isSubmitting) return;
    final errs = <String, String>{};

    String customerName = 'Customer';
    String customerPhone = '';
    String customerId = _selectedCustomerId ?? '';

    if (_custMode == 'new') {
      final name = _newCustNameCtrl.text.trim();
      final phone = PhoneUtils.sanitizePhoneNumber(_newCustPhoneCtrl.text);
      if (name.length < 2) {
        errs['newCustName'] = 'Customer name must be at least 2 characters.';
      }
      if (_newCustPhoneCtrl.text.trim().isNotEmpty && phone.length < 10) {
        errs['newCustPhone'] = 'Enter a valid 10-digit phone number.';
      }
      customerName = name;
      customerPhone = phone;
    } else {
      if (customerId.isEmpty) {
        errs['selectedCustomerId'] = 'Please select a customer.';
      } else {
        final match = _customers.firstWhere(
          (c) => (c['id'] ?? c['_id']).toString() == customerId,
          orElse: () => <String, dynamic>{},
        );
        customerName = (match['name'] ?? 'Customer').toString();
        customerPhone = (match['phone'] ?? '').toString();
      }
    }

    final total = double.tryParse(_totalAmountCtrl.text.trim()) ?? 0;
    if (total <= 0) {
      errs['totalAmount'] = 'Total order value must be greater than ₹0.';
    }

    final advance = double.tryParse(_advancePaidCtrl.text.trim()) ?? 0;
    if (advance < 0 || advance > total) {
      errs['advancePaid'] = 'Advance must be between ₹0 and ₹${total.toStringAsFixed(0)}.';
    }

    if (_measurementType == 'Maap' && (_maapPhotoPath == null || _maapPhotoPath!.isEmpty)) {
      errs['maapPhoto'] = 'Please take or upload a Maap photo.';
      _maapPhotoError = errs['maapPhoto'];
    }

    if (errs.isNotEmpty) {
      setState(() {
        _fieldErrors = errs;
        _submitError = 'Please fix the highlighted fields.';
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _submitError = null;
      _fieldErrors = {};
    });

    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);

    try {
      final prefs = await SharedPreferences.getInstance();
      final shopId = prefs.getString('shopId') ?? '';
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final localOrderId = const Uuid().v4();

      // 1. If new customer, create locally first (offline-first)
      if (_custMode == 'new') {
        customerId = 'cust_$nowMs';
        final cleanPhone = customerPhone.isNotEmpty ? customerPhone : '0000000000';
        try {
          await CustomerRepository().createCustomer(
            name: customerName,
            phone: cleanPhone,
            customerId: customerId,
          );
        } catch (_) {
          await _localDb.insertRecord('customers', {
            'id': customerId,
            'name': customerName,
            'phone': customerPhone,
            'shop_id': shopId,
            'sync_status': 1,
            'updated_at': nowMs,
          }, fromRepository: true);
        }
      }

      // Collect measurements
      final measurementValues = <String, dynamic>{};
      if (_measurementType == 'Measurements') {
        for (final f in _activeMeasurementFields) {
          final v = _measurementCtrls[f]?.text.trim() ?? '';
          if (v.isNotEmpty) measurementValues[f] = v;
        }
      }
      final notes = _notesCtrl.text.trim();
      if (notes.isNotEmpty) measurementValues['notes'] = notes;

      final distinctTypes = _items
          .map((e) => e.apparelType.trim())
          .where((e) => e.isNotEmpty)
          .toSet()
          .toList();
      final itemTypesStr = distinctTypes.join(', ');
      final anyLining = _items.any((e) => e.needsAster);
      final totalLining = _items.fold<double>(
        0,
        (sum, e) =>
            sum +
            (e.needsAster
                ? (double.tryParse(e.asterPriceCtrl.text.trim()) ?? 0)
                : 0),
      );

      // 2. Write Order atomically to local SQLite first
      await _localDb.insertRecord('orders', {
        'id': localOrderId,
        'customer_id': customerId,
        'customer_name': customerName,
        'order_date': nowMs,
        'due_date': _deliveryDate.millisecondsSinceEpoch,
        'status': 'pending',
        'total_amount': total,
        'advance_amount': advance,
        'description': notes,
        'item_types': itemTypesStr,
        'fabric_photo_url': _maapPhotoPath ?? '',
        'astar_required': anyLining ? 1 : 0,
        'astar_cost': totalLining,
        'shop_id': shopId,
        'sync_status': 1,
        'updated_at': nowMs,
      }, fromRepository: true);

      if (advance > 0) {
        await _localDb.insertRecord('order_payments', {
          'id': const Uuid().v4(),
          'order_id': localOrderId,
          'amount': advance,
          'payment_method': 'cash',
          'date': nowMs,
          'shop_id': shopId,
          'sync_status': 1,
          'updated_at': nowMs,
        }, fromRepository: true);
      }

      if (_measurementType == 'Measurements' && measurementValues.isNotEmpty) {
        await _localDb.insertMeasurement({
          'id': '${customerId}_profile',
          'customer_id': customerId,
          'order_id': localOrderId,
          'item_type': 'profile',
          'garment_type': 'profile',
          'measurements_json': json.encode(measurementValues),
          'measurement_date': nowMs,
          'shop_id': shopId,
          'sync_status': 1,
          'updated_at': nowMs,
        });
      }

      DatabaseService.orderSignal.add(null);

      // Schedule local due reminder
      try {
        await NotificationService().scheduleOrderDueReminders(
          orderId: localOrderId,
          customerName: customerName,
          garmentType: distinctTypes.isNotEmpty ? distinctTypes.first : 'Garment',
          dueDate: _deliveryDate,
        );
      } catch (_) {}

      // 3. Opportunistically sync with /v1 API
      bool synced = false;
      String? primaryGarmentId;
      String? uploadedPath;
      String? confirmedTag;

      try {
        final token = await _authService.getToken();
        if (token != null && token.isNotEmpty) {
          final headers = {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          };

          if (_measurementType == 'Maap' && _maapPhotoPath != null) {
            uploadedPath = await _uploadPhotoOnline(_maapPhotoPath!);
          }

          final dueDateStr = DateFormat('yyyy-MM-dd').format(_deliveryDate);
          final orderPayload = {
            'idempotencyKey': 'order_$localOrderId',
            'customerId': _custMode == 'select' ? customerId : null,
            'newCustomer': _custMode == 'new'
                ? {
                    'name': customerName,
                    'phone': customerPhone.isNotEmpty ? customerPhone : null,
                  }
                : null,
            'advancePaise': (advance * 100).round(),
            'method': 'cash',
            'notes': notes.isNotEmpty ? notes : null,
            'measurementsSnapshot':
                _measurementType == 'Measurements' &&
                        measurementValues.isNotEmpty
                    ? {
                        'garmentType':
                            distinctTypes.map((e) => e.toLowerCase()).join(', '),
                        'garmentTypes':
                            distinctTypes.map((e) => e.toLowerCase()).toList(),
                        'values': measurementValues,
                      }
                    : null,
            'garments': _items.map((it) {
              final unitPrice = double.tryParse(it.priceCtrl.text.trim()) ??
                  (_items.length == 1 ? total : 0);
              final liningPrice = it.needsAster
                  ? (double.tryParse(it.asterPriceCtrl.text.trim()) ?? 0)
                  : 0;
              return {
                'type': it.apparelType.trim().toLowerCase(),
                'dueDate': dueDateStr,
                'status': 'pending',
                'urgent': false,
                'pricePaise': (unitPrice * it.quantity * 100).round(),
                'liningPaise': (liningPrice * 100).round(),
                'hasSample': _measurementType == 'Maap',
                'notes': it.fabricCtrl.text.trim().isNotEmpty
                    ? it.fabricCtrl.text.trim()
                    : null,
              };
            }).toList(),
          };

          final orderRes = await http
              .post(
                Uri.parse('${AuthService.baseUrl}/orders'),
                headers: {...headers, 'Idempotency-Key': 'order_$localOrderId'},
                body: json.encode(orderPayload),
              )
              .timeout(const Duration(seconds: 10));

          if (orderRes.statusCode == 200 || orderRes.statusCode == 201) {
            synced = true;
            final decoded = json.decode(orderRes.body);
            final data = decoded is Map ? (decoded['data'] ?? decoded) : null;
            final orderObj = data is Map && data['order'] is Map
                ? data['order'] as Map
                : (data is Map ? data : null);
            final remoteId = (orderObj?['id'] ?? orderObj?['_id'])?.toString();
            final garments = data is Map && data['garments'] is List
                ? data['garments'] as List
                : const [];
            primaryGarmentId = garments.isNotEmpty && garments.first is Map
                ? garments.first['id']?.toString()
                : null;

            final effectiveId = remoteId ?? localOrderId;
            if (remoteId != null && remoteId != localOrderId) {
              await _localDb.updateRecordId('orders', localOrderId, remoteId);
            }
            final remoteTagNo = orderObj?['tag_no'] ?? orderObj?['tagNo'];
            if (remoteTagNo != null) {
              confirmedTag = '#$remoteTagNo';
              await _localDb.updateRecord(
                'orders',
                effectiveId,
                {
                  'tag_no': remoteTagNo is int
                      ? remoteTagNo
                      : int.tryParse(remoteTagNo.toString()),
                  'sync_status': 0,
                  'updated_at': DateTime.now().millisecondsSinceEpoch,
                },
                fromRepository: true,
              );
            } else {
              await _localDb.updateSyncStatus('orders', effectiveId, 0);
            }

            if (uploadedPath != null && primaryGarmentId != null) {
              try {
                await http
                    .post(
                      Uri.parse(
                        '${AuthService.baseUrl}/garments/$primaryGarmentId/photos',
                      ),
                      headers: headers,
                      body: json.encode({
                        'path': uploadedPath,
                        'kind': 'sample',
                      }),
                    )
                    .timeout(const Duration(seconds: 8));
              } catch (_) {}
            }

            if (_measurementType == 'Measurements' &&
                measurementValues.isNotEmpty) {
              final targetCustId =
                  orderObj?['customer_id']?.toString() ?? customerId;
              if (targetCustId.isNotEmpty) {
                try {
                  await OrderRepository().upsertCustomerProfileMeasurement(
                    targetCustId,
                    measurementValues,
                  );
                } catch (_) {}
              }
            }
          }
        }
      } catch (netErr) {
        developer.log(
          'Order saved offline (will sync later): $netErr',
          name: 'NewOrderScreen',
        );
      }

      // Queue Maap photo if it wasn't uploaded online
      if (_measurementType == 'Maap' &&
          _maapPhotoPath != null &&
          uploadedPath == null) {
        await _queueOfflinePhoto(
          originalPath: _maapPhotoPath!,
          orderId: localOrderId,
          garmentId: primaryGarmentId,
        );
      }

      if (mounted) {
        await showModalBottomSheet<void>(
          context: context,
          isDismissible: false,
          enableDrag: false,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          builder: (sheetCtx) {
            final theme = Theme.of(sheetCtx);
            final due = (total - advance).clamp(0.0, double.infinity);
            final tagLabel = confirmedTag ?? 'Pending sync';
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      synced ? Icons.check_circle : Icons.cloud_upload_outlined,
                      size: 52,
                      color: synced ? AppTheme.trustGreen : AppTheme.warmAmber,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      synced
                          ? context.loc.order_placed
                          : context.loc.saved_offline,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '$customerName • $tagLabel\n'
                      'Total: ${CurrencyUtils.formatINR(total, showDecimals: false)}'
                      '${due > 0 ? ' • Due: ${CurrencyUtils.formatINR(due, showDecimals: false)}' : ' • Paid'}',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 20),
                    if (customerPhone.trim().isNotEmpty) ...[
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.chat_outlined),
                          label: Text(context.loc.send_whatsapp_confirmation),
                          onPressed: () {
                            WhatsAppService().sendOrderUpdate(
                              customerPhone,
                              tagLabel,
                              'Confirmed',
                              customerName: customerName,
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () => Navigator.pop(sheetCtx),
                        child: const Text('Done'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      } else {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              synced
                  ? 'Order placed and synced successfully!'
                  : 'Offline: Order saved locally and will sync automatically.',
            ),
            backgroundColor: synced ? AppTheme.trustGreen : AppTheme.warmAmber,
          ),
        );
      }
      nav.popUntil(ModalRoute.withName('/home'));
    } catch (e) {
      developer.log('Create order failed: $e', name: 'NewOrderScreen');
      if (mounted) {
        setState(() => _submitError = 'Could not save order: $e');
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selectedCust = _customers.firstWhere(
      (c) => (c['id'] ?? c['_id']).toString() == _selectedCustomerId,
      orElse: () => <String, dynamic>{},
    );

    return Scaffold(
      appBar: const CustomAppBar(title: 'New Order'),
      body: _isBootstrapping
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // ── 1. Client Settings ──
                  NeoCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.loc.client_settings,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Select existing or create a new client profile',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: _ModeTab(
                                label: context.loc.existing_client,
                                selected: _custMode == 'select',
                                onTap: () =>
                                    setState(() => _custMode = 'select'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _ModeTab(
                                label: context.loc.new_profile,
                                selected: _custMode == 'new',
                                onTap: () => setState(() => _custMode = 'new'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        if (_custMode == 'select') ...[
                          InkWell(
                            borderRadius: BorderRadius.circular(
                              AppRadii.control,
                            ),
                            onTap: _openCustomerPicker,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 14,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(
                                  AppRadii.control,
                                ),
                                border: Border.all(
                                  color: _fieldErrors
                                          .containsKey('selectedCustomerId')
                                      ? AppTheme.alertRed
                                      : theme.dividerColor,
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.person_outline, size: 20),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      selectedCust.isNotEmpty
                                          ? '${selectedCust['name']}${(selectedCust['phone'] ?? '').toString().isNotEmpty ? ' • ${selectedCust['phone']}' : ''}'
                                          : 'Select customer...',
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            fontWeight: selectedCust.isNotEmpty
                                                ? FontWeight.w600
                                                : FontWeight.normal,
                                          ),
                                    ),
                                  ),
                                  const Icon(Icons.keyboard_arrow_down),
                                ],
                              ),
                            ),
                          ),
                          if (_fieldErrors['selectedCustomerId'] != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                _fieldErrors['selectedCustomerId']!,
                                style: const TextStyle(
                                  color: AppTheme.alertRed,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                        ] else ...[
                          TextField(
                            controller: _newCustNameCtrl,
                            textCapitalization: TextCapitalization.words,
                            decoration: InputDecoration(
                              labelText: 'Customer Name *',
                              hintText: 'e.g. Anand Sharma',
                              errorText: _fieldErrors['newCustName'],
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(
                                  AppRadii.control,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _newCustPhoneCtrl,
                            keyboardType: TextInputType.phone,
                            decoration: InputDecoration(
                              labelText: 'Contact Phone',
                              hintText: 'e.g. 9876543210',
                              errorText: _fieldErrors['newCustPhone'],
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(
                                  AppRadii.control,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),

                  // ── 2. Garments in Order ──
                  NeoCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              context.loc.garments_in_order,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            TextButton.icon(
                              onPressed: _addItem,
                              icon: const Icon(Icons.add, size: 18),
                              label: Text(context.loc.add_garment),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ..._items.asMap().entries.map((entry) {
                          final idx = entry.key;
                          final item = entry.value;
                          final options = _garmentOptions;
                          final safeValue = options.contains(item.apparelType)
                              ? item.apparelType
                              : options.first;
                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainerLowest,
                              borderRadius: BorderRadius.circular(
                                AppRadii.control,
                              ),
                              border: Border.all(color: theme.dividerColor),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      'ITEM #${idx + 1}',
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.bold,
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                    ),
                                    if (_items.length > 1)
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () => _removeItem(item),
                                        icon: const Icon(
                                          Icons.close,
                                          size: 18,
                                          color: AppTheme.alertRed,
                                        ),
                                      ),
                                  ],
                                ),
                                DropdownButtonFormField<String>(
                                  initialValue: safeValue,
                                  decoration: InputDecoration(
                                    labelText: 'Garment Type',
                                    isDense: true,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(
                                        AppRadii.control,
                                      ),
                                    ),
                                  ),
                                  items: options
                                      .map(
                                        (g) => DropdownMenuItem(
                                          value: g,
                                          child: Text(g),
                                        ),
                                      )
                                      .toList(),
                                  onChanged: (val) {
                                    if (val == null) return;
                                    setState(() {
                                      item.apparelType = val;
                                      final catPrice = _catalogPriceFor(val);
                                      if (catPrice != null) {
                                        item.priceCtrl.text =
                                            catPrice.toStringAsFixed(0);
                                      }
                                    });
                                    _recalculateTotal();
                                  },
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    SizedBox(
                                      width: 84,
                                      child: DropdownButtonFormField<int>(
                                        initialValue: item.quantity,
                                        decoration: InputDecoration(
                                          labelText: 'Qty',
                                          isDense: true,
                                          border: OutlineInputBorder(
                                            borderRadius: BorderRadius.circular(
                                              AppRadii.control,
                                            ),
                                          ),
                                        ),
                                        items: List.generate(10, (i) => i + 1)
                                            .map(
                                              (q) => DropdownMenuItem(
                                                value: q,
                                                child: Text('$q'),
                                              ),
                                            )
                                            .toList(),
                                        onChanged: (q) {
                                          if (q == null) return;
                                          item.quantity = q;
                                          _recalculateTotal();
                                        },
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: TextField(
                                        controller: item.priceCtrl,
                                        keyboardType:
                                            const TextInputType.numberWithOptions(
                                              decimal: true,
                                            ),
                                        onChanged: (_) => _recalculateTotal(),
                                        decoration: InputDecoration(
                                          labelText: 'Price (₹)',
                                          isDense: true,
                                          border: OutlineInputBorder(
                                            borderRadius: BorderRadius.circular(
                                              AppRadii.control,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  controller: item.fabricCtrl,
                                  decoration: InputDecoration(
                                    labelText: 'Fabric details (optional)',
                                    isDense: true,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(
                                        AppRadii.control,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text(
                                      'Lining Needed (Astar)',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Switch(
                                      value: item.needsAster,
                                      onChanged: (val) {
                                        setState(() {
                                          item.needsAster = val;
                                          if (!val) {
                                            item.asterPriceCtrl.clear();
                                          }
                                        });
                                        _recalculateTotal();
                                      },
                                    ),
                                  ],
                                ),
                                if (item.needsAster)
                                  TextField(
                                    controller: item.asterPriceCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    onChanged: (_) => _recalculateTotal(),
                                    decoration: InputDecoration(
                                      labelText: 'Lining Charge (₹)',
                                      hintText: 'e.g. 150',
                                      isDense: true,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(
                                          AppRadii.control,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          );
                        }),
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),

                  // ── 3. Delivery & Payment ──
                  NeoCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.loc.delivery_and_payment,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          children: [3, 7, 14].map((days) {
                            final candidate = DateTime.now().add(
                              Duration(days: days),
                            );
                            final isSelected =
                                _deliveryDate.year == candidate.year &&
                                _deliveryDate.month == candidate.month &&
                                _deliveryDate.day == candidate.day;
                            return ChoiceChip(
                              label: Text('+$days days'),
                              selected: isSelected,
                              onSelected: (_) {
                                setState(() => _deliveryDate = candidate);
                              },
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 10),
                        InkWell(
                          onTap: _selectDeliveryDate,
                          borderRadius: BorderRadius.circular(AppRadii.control),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 14,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(
                                AppRadii.control,
                              ),
                              border: Border.all(color: theme.dividerColor),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.calendar_today, size: 18),
                                const SizedBox(width: 10),
                                Text(
                                  'Delivery: ${DateFormat('dd MMM yyyy').format(_deliveryDate)}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const Spacer(),
                                const Text(
                                  'Change',
                                  style: TextStyle(
                                    color: AppTheme.brandPurple,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _totalAmountCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                onChanged: (_) => setState(() {}),
                                decoration: InputDecoration(
                                  labelText: 'Total Value (₹) *',
                                  errorText: _fieldErrors['totalAmount'],
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(
                                      AppRadii.control,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextField(
                                controller: _advancePaidCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                onChanged: (_) => setState(() {}),
                                decoration: InputDecoration(
                                  labelText: 'Advance Paid (₹)',
                                  errorText: _fieldErrors['advancePaid'],
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(
                                      AppRadii.control,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerLowest,
                            borderRadius: BorderRadius.circular(
                              AppRadii.control,
                            ),
                            border: Border.all(color: theme.dividerColor),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                context.loc.remaining_dues,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                CurrencyUtils.formatINR(
                                  _calculatedDue.clamp(0, double.infinity),
                                  showDecimals: false,
                                ),
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                  color: _calculatedDue > 0
                                      ? AppTheme.alertRed
                                      : AppTheme.trustGreen,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),

                  // ── 4. Measurement / Maap ──
                  NeoCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Measurement / Maap',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Choose how measurements are handled for this order',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: _ModeCard(
                                title: 'Maap',
                                subtitle: 'Photo of sample cloth',
                                icon: Icons.camera_alt_outlined,
                                selected: _measurementType == 'Maap',
                                onTap: () => setState(() {
                                  _measurementType = 'Maap';
                                  _maapPhotoError = null;
                                }),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _ModeCard(
                                title: 'Measurements',
                                subtitle: 'Standard body numbers',
                                icon: Icons.straighten,
                                selected: _measurementType == 'Measurements',
                                onTap: () => setState(() {
                                  _measurementType = 'Measurements';
                                  _maapPhotoError = null;
                                }),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        if (_measurementType == 'Maap') ...[
                          if (_maapPhotoPath != null)
                            Stack(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: kIsWeb
                                      ? Image.network(
                                          _maapPhotoPath!,
                                          height: 200,
                                          width: double.infinity,
                                          fit: BoxFit.cover,
                                        )
                                      : Image.file(
                                          File(_maapPhotoPath!),
                                          height: 200,
                                          width: double.infinity,
                                          fit: BoxFit.cover,
                                        ),
                                ),
                                Positioned(
                                  top: 8,
                                  right: 8,
                                  child: CircleAvatar(
                                    backgroundColor: Colors.black54,
                                    child: IconButton(
                                      icon: const Icon(
                                        Icons.close,
                                        color: Colors.white,
                                      ),
                                      onPressed: () => setState(
                                        () => _maapPhotoPath = null,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            )
                          else
                            Container(
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: _maapPhotoError != null
                                      ? AppTheme.alertRed
                                      : theme.dividerColor,
                                ),
                              ),
                              child: Column(
                                children: [
                                  const Icon(
                                    Icons.camera_alt_outlined,
                                    size: 36,
                                  ),
                                  const SizedBox(height: 8),
                                  const Text(
                                    'Maap Photo Required *',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: FilledButton.icon(
                                          onPressed: () =>
                                              _pickPhoto(ImageSource.camera),
                                          icon: const Icon(Icons.camera_alt),
                                          label: const Text('Take Photo'),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: OutlinedButton.icon(
                                          onPressed: () =>
                                              _pickPhoto(ImageSource.gallery),
                                          icon: const Icon(Icons.photo_library),
                                          label: const Text('Gallery'),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          if (_maapPhotoError != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                _maapPhotoError!,
                                style: const TextStyle(
                                  color: AppTheme.alertRed,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                        ] else ...[
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: _activeMeasurementFields.map((field) {
                              final ctrl = _measurementCtrls.putIfAbsent(
                                field,
                                () => TextEditingController(),
                              );
                              return SizedBox(
                                width:
                                    (MediaQuery.of(context).size.width - 74) /
                                    2,
                                child: TextField(
                                  controller: ctrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  decoration: InputDecoration(
                                    labelText: _formatFieldLabel(field),
                                    isDense: true,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(
                                        AppRadii.control,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ],
                        const SizedBox(height: 12),
                        TextField(
                          controller: _notesCtrl,
                          maxLines: 2,
                          decoration: InputDecoration(
                            labelText: 'Notes / Special Instructions',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(
                                AppRadii.control,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 18),

                  if (_submitError != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(
                        _submitError!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppTheme.alertRed,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),

                  SizedBox(
                    height: 52,
                    child: FilledButton.icon(
                      onPressed: _isSubmitting ? null : _handleSubmit,
                      icon: _isSubmitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.check_circle_outline),
                      label: Text(
                        _isSubmitting
                            ? 'Saving...'
                            : context.loc.create_order_lock_ledger,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _ModeTab extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ModeTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? theme.colorScheme.primary
              : theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: selected
                ? theme.colorScheme.onPrimary
                : theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _ModeCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _ModeCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected
              ? theme.colorScheme.primary.withValues(alpha: 0.1)
              : theme.colorScheme.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? theme.colorScheme.primary : theme.dividerColor,
            width: selected ? 2 : 1,
          ),
        ),
        child: Column(
          children: [
            Icon(
              icon,
              color: selected
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 6),
            Text(
              title,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: selected
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
