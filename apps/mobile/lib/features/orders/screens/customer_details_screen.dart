import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:stitchcraft/core/theme/app_theme.dart';
import 'package:stitchcraft/core/widgets/neo_card.dart';
import 'package:stitchcraft/core/services/auth_service.dart';
import 'package:stitchcraft/core/services/local_db_service.dart';
import 'package:stitchcraft/core/services/whatsapp_service.dart';
import 'package:stitchcraft/core/utils/phone_utils.dart';
import 'package:stitchcraft/core/widgets/state_views.dart';
import 'package:stitchcraft/features/orders/widgets/add_measurements_bottom_sheet.dart';
import 'package:http/http.dart' as http;
import 'dart:developer' as developer;
import 'package:intl/intl.dart';

class CustomerDetailsScreen extends StatefulWidget {
  const CustomerDetailsScreen({super.key});

  @override
  State<CustomerDetailsScreen> createState() => _CustomerDetailsScreenState();
}

class _CustomerDetailsScreenState extends State<CustomerDetailsScreen>
    with SingleTickerProviderStateMixin {
  final _authService = AuthService();
  final _localDb = LocalDatabaseService();
  bool _isLoading = false;
  Map<String, dynamic>? _customerData;
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_customerData == null) {
      final args = ModalRoute.of(context)?.settings.arguments;
      final customerId = args is String
          ? args
          : (args is Map ? (args['id'] ?? args['customerId'] ?? '').toString() : '');
      if (customerId.isNotEmpty) {
        _loadCustomerDetails(customerId);
      }
    }
  }

  Future<void> _loadCustomerDetails(String customerId) async {
    setState(() => _isLoading = true);

    Map<String, dynamic>? profile;

    // 1. Offline-first: read local SQLite immediately with zero network wait.
    try {
      final localCust = await _localDb.getRecordById('customers', customerId);
      if (localCust != null) {
        profile = Map<String, dynamic>.from(localCust);
      } else {
        // Look up by clean phone if customerId is a phone number
        final allCust = await _localDb.getCustomers();
        final cleanArg = PhoneUtils.sanitizePhoneNumber(customerId);
        for (final c in allCust) {
          if (PhoneUtils.sanitizePhoneNumber(c['phone'] ?? '') == cleanArg) {
            profile = Map<String, dynamic>.from(c);
            break;
          }
        }
      }
    } catch (localErr) {
      developer.log("Local customer fetch note: $localErr");
    }

    // 2. Fallback to backend REST API only when not found locally.
    if (profile == null) {
      try {
        final token = await _authService.getToken();
        if (token != null) {
          final response = await http.get(
            Uri.parse('${AuthService.baseUrl}/customers/$customerId'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
          ).timeout(const Duration(seconds: 8));

          if (response.statusCode == 200) {
            final decoded = json.decode(response.body);
            if (decoded is Map<String, dynamic>) {
              final dataMap = decoded['data'] is Map<String, dynamic>
                  ? decoded['data'] as Map<String, dynamic>
                  : decoded;
              final custObj = dataMap['customer'] is Map<String, dynamic>
                  ? Map<String, dynamic>.from(
                      dataMap['customer'] as Map<String, dynamic>,
                    )
                  : Map<String, dynamic>.from(dataMap);

              if (dataMap['orders'] is List && custObj['orders'] == null) {
                custObj['orders'] = dataMap['orders'];
              }
              profile = custObj;

              // Cache locally (never overwriting pending edits)
              final cid = (custObj['id'] ?? custObj['_id'] ?? '').toString();
              if (cid.isNotEmpty &&
                  !await _localDb.hasPendingMutation('customers', cid)) {
                try {
                  final nowMs = DateTime.now().millisecondsSinceEpoch;
                  await _localDb.insertRecord('customers', {
                    'id': cid,
                    'shop_id': (custObj['shop_id'] ?? '').toString(),
                    'name': (custObj['name'] ?? 'Customer').toString(),
                    'phone': (custObj['phone'] ?? '').toString(),
                    'email': (custObj['email'] ?? '').toString(),
                    'version': (custObj['version'] as num?)?.toInt() ?? 1,
                    'seq': (custObj['seq'] as num?)?.toInt() ?? 0,
                    'sync_status': 0,
                    'created_at': nowMs,
                    'updated_at': nowMs,
                  }, fromRepository: true);
                } catch (_) {}
              }
            }
          }
        }
      } catch (e) {
        developer.log("Remote customer fetch note: $e");
      }
    }

    if (profile == null) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Failed to load customer profile'),
            backgroundColor: AppTheme.alertRed,
          ),
        );
      }
      return;
    }

    // 3. Robust Order Retrieval (combining remote orders + local SQLite orders)
    final existingOrders = List<dynamic>.from(profile['orders'] ?? []);
    final Set<String> existingOrderIds = existingOrders
        .map((o) => (o['_id'] ?? o['id'] ?? '').toString())
        .where((id) => id.isNotEmpty)
        .toSet();

    try {
      final localOrders = await _localDb.getAllOrders();
      final cleanCustPhone =
          PhoneUtils.sanitizePhoneNumber(profile['phone'] ?? '');
      final custName = (profile['name'] ?? '').toString().trim().toLowerCase();
      final targetCustId = (profile['_id'] ?? profile['id'] ?? customerId).toString();

      for (final lo in localOrders) {
        final loId = (lo['id'] ?? lo['_id'] ?? '').toString();
        if (loId.isNotEmpty && existingOrderIds.contains(loId)) continue;

        final loCustId = (lo['customer_id'] ?? '').toString();
        final loPhone = PhoneUtils.sanitizePhoneNumber(
          (lo['phone'] ?? lo['customer_phone'] ?? '').toString(),
        );
        final loName =
            (lo['customer_name'] ?? '').toString().trim().toLowerCase();

        final bool matches = (loCustId.isNotEmpty && loCustId == targetCustId) ||
            (cleanCustPhone.isNotEmpty && loPhone.isNotEmpty && loPhone == cleanCustPhone) ||
            (custName.isNotEmpty && loName.isNotEmpty && loName == custName);

        if (matches) {
          existingOrders.add({
            '_id': loId,
            'id': loId,
            'price': (lo['total_amount'] as num?)?.toDouble() ?? 0.0,
            'total_amount': (lo['total_amount'] as num?)?.toDouble() ?? 0.0,
            'advance_amount': (lo['advance_amount'] as num?)?.toDouble() ?? 0.0,
            'status': lo['status'] ?? 'Pending',
            'garmentType': lo['item_types'] ?? lo['description'] ?? 'Custom Order',
            'apparelType': lo['item_types'] ?? lo['description'] ?? 'Custom Order',
            'date': lo['order_date'] != null
                ? DateTime.fromMillisecondsSinceEpoch(lo['order_date']).toIso8601String()
                : null,
            'order_date': lo['order_date'],
          });
          if (loId.isNotEmpty) existingOrderIds.add(loId);
        }
      }
    } catch (localOrderErr) {
      developer.log("Local order merge note: $localOrderErr");
    }

    // Sort orders descending (most recent first)
    existingOrders.sort((a, b) {
      final aDate = _parseDate(a);
      final bDate = _parseDate(b);
      return bDate.compareTo(aDate);
    });

    profile['orders'] = existingOrders;

    // 4. Remote /v1 Measurements retrieval (single 'profile' record merged with any legacy rows)
    try {
      final token = await _authService.getToken();
      if (token != null && token.isNotEmpty) {
        final resolvedCustId = (profile['_id'] ?? profile['id'] ?? customerId).toString();
        final measRes = await http
            .get(
              Uri.parse('${AuthService.baseUrl}/customers/$resolvedCustId/measurements'),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $token',
              },
            )
            .timeout(const Duration(seconds: 8));
        if (measRes.statusCode == 200) {
          final decoded = json.decode(measRes.body);
          final data = decoded is Map ? (decoded['data'] ?? decoded) : null;
          final rows = data is Map && data['measurements'] is List
              ? data['measurements'] as List
              : const [];
          if (rows.isNotEmpty) {
            final Map<String, dynamic> merged = {};
            for (final row in rows.reversed) {
              if (row is Map && row['garment_type']?.toString().toLowerCase() != 'profile') {
                final vals = row['values'];
                if (vals is Map) {
                  vals.forEach((k, v) {
                    if (v != null && v.toString().trim().isNotEmpty) {
                      merged[k.toString()] = v;
                    }
                  });
                }
              }
            }
            for (final row in rows) {
              if (row is Map && row['garment_type']?.toString().toLowerCase() == 'profile') {
                final vals = row['values'];
                if (vals is Map) {
                  vals.forEach((k, v) {
                    if (v != null && v.toString().trim().isNotEmpty) {
                      merged[k.toString()] = v;
                    }
                  });
                }
              }
            }

            final Map<String, dynamic> shirtMap = {};
            final Map<String, dynamic> pantMap = {};
            const pantKeys = {'inseam', 'thigh', 'rise', 'bottom', 'knee'};
            merged.forEach((k, v) {
              if (k == 'notes') return;
              if (pantKeys.contains(k.toLowerCase())) {
                pantMap[k] = v;
              } else {
                shirtMap[k] = v;
              }
            });
            if (merged.containsKey('waist')) pantMap['waist'] = merged['waist'];
            if (merged.containsKey('hips')) pantMap['hips'] = merged['hips'];
            if (merged.containsKey('length')) pantMap['length'] = merged['length'];

            profile['measurements'] = {
              'profile': merged,
              'shirt': shirtMap,
              'pant': pantMap,
            };
          }
        }
      }
    } catch (e) {
      developer.log("Remote /v1 measurements note: $e");
    }

    // 5. Local Measurements Retrieval fallback if empty
    if (profile['measurements'] == null ||
        ((profile['measurements']['shirt'] == null || (profile['measurements']['shirt'] as Map).isEmpty) &&
         (profile['measurements']['pant'] == null || (profile['measurements']['pant'] as Map).isEmpty))) {
      try {
        final localMeasures = await _localDb.getMeasurementsByCustomer(
          (profile['_id'] ?? profile['id'] ?? customerId).toString(),
        );
        final Map<String, dynamic> shirtMap = {};
        final Map<String, dynamic> pantMap = {};

        for (final m in localMeasures) {
          final type =
              (m['garment_type'] ?? m['item_type'] ?? '').toString().toLowerCase();
          final rawJson = m['measurements_json'] as String?;
          if (rawJson != null && rawJson.isNotEmpty) {
            try {
              final parsed = json.decode(rawJson) as Map<String, dynamic>;
              if (type.contains('pant') || type.contains('salwar')) {
                pantMap.addAll(parsed);
              } else {
                shirtMap.addAll(parsed);
              }
            } catch (_) {}
          }
        }

        profile['measurements'] = {
          'shirt': shirtMap,
          'pant': pantMap,
        };
      } catch (localMeasureErr) {
        developer.log("Local measurement note: $localMeasureErr");
      }
    }

    if (mounted) {
      setState(() {
        _customerData = profile;
        _isLoading = false;
      });
    }
  }

  DateTime _parseDate(dynamic order) {
    if (order is! Map) return DateTime.fromMillisecondsSinceEpoch(0);
    final raw = order['date'] ?? order['createdAt'] ?? order['order_date'];
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    if (raw != null) {
      final parsed = DateTime.tryParse(raw.toString());
      if (parsed != null) return parsed;
    }
    return DateTime.fromMillisecondsSinceEpoch(0);
  }

  bool get _hasAnyMeasurements {
    final m = _customerData?['measurements'];
    if (m == null || m is! Map) return false;
    final shirt = m['shirt'];
    final pant = m['pant'];
    final bool hasShirt = shirt is Map &&
        shirt.values.any((v) => (v is num && v > 0) || (v is String && v.isNotEmpty && v != '0' && v != '0.0'));
    final bool hasPant = pant is Map &&
        pant.values.any((v) => (v is num && v > 0) || (v is String && v.isNotEmpty && v != '0' && v != '0.0'));
    return hasShirt || hasPant;
  }

  void _openMeasurementSheet({String initialType = 'shirt'}) {
    if (_customerData == null) return;
    final customerId = (_customerData!['_id'] ?? _customerData!['id'] ?? '').toString();
    final customerName = (_customerData!['name'] ?? 'Customer').toString();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => AddMeasurementsBottomSheet(
        customerId: customerId,
        customerName: customerName,
        initialGarmentType: initialType,
        existingMeasurements: _customerData!['measurements'] as Map<String, dynamic>?,
        onSaved: (updated) {
          setState(() {
            _customerData!['measurements'] = {
              'shirt': updated['shirt'] ?? _customerData!['measurements']?['shirt'] ?? {},
              'pant': updated['pant'] ?? _customerData!['measurements']?['pant'] ?? {},
            };
          });
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final String title =
        _customerData != null ? _customerData!['name'] ?? 'Customer' : 'Loading...';

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(title),
      ),
      floatingActionButton: _customerData != null
          ? FloatingActionButton.extended(
              onPressed: () {
                final custId = (_customerData!['_id'] ?? _customerData!['id'] ?? '').toString();
                final custName = (_customerData!['name'] ?? 'Customer').toString();
                final custPhone = (_customerData!['phone'] ?? '').toString();
                Navigator.pushNamed(
                  context,
                  '/create_order',
                  arguments: {
                    'customerId': custId,
                    'customerName': custName,
                    'customerPhone': custPhone,
                    'customer': _customerData,
                    'measurements': _customerData?['measurements'],
                  },
                );
              },
              icon: const Icon(Icons.add_shopping_cart, color: Colors.white),
              label: const Text(
                'Book New Order',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
              ),
              backgroundColor: AppTheme.brandPurple,
            )
          : null,
      body: _isLoading && _customerData == null
          ? const Center(child: CircularProgressIndicator())
          : _customerData == null
              ? Center(
                  child: Text(
                    'Failed to load customer profile',
                    style: TextStyle(color: theme.colorScheme.onSurface),
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Contact info block
                      NeoCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  radius: 28,
                                  backgroundColor: AppTheme.brandPurple.withValues(alpha: 0.15),
                                  child: Text(
                                    title.isNotEmpty ? title[0].toUpperCase() : 'C',
                                    style: const TextStyle(
                                      color: AppTheme.brandPurple,
                                      fontSize: 24,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        title,
                                        style: theme.textTheme.titleMedium?.copyWith(
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Phone: ${_customerData!['phone'] ?? 'N/A'}',
                                        style: const TextStyle(color: AppTheme.darkGrey),
                                      ),
                                      if (_customerData!['email'] != null &&
                                          _customerData!['email'].toString().isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          'Email: ${_customerData!['email']}',
                                          style: const TextStyle(
                                            color: AppTheme.darkGrey,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const Divider(height: 24),

                            // Unified Quick Action Buttons: Call, WhatsApp, and Primary New Order
                            Row(
                              children: [
                                if (_customerData!['phone'] != null &&
                                    _customerData!['phone'].toString().isNotEmpty) ...[
                                  Expanded(
                                    child: _actionButton(
                                      context: context,
                                      icon: Icons.phone,
                                      label: 'Call',
                                      backgroundColor: theme.colorScheme.surfaceContainerHighest,
                                      foregroundColor: theme.colorScheme.onSurface,
                                      iconColor: AppTheme.brandPurple,
                                      onTap: () async {
                                        final uri = Uri.parse('tel:${_customerData!['phone']}');
                                        if (await canLaunchUrl(uri)) await launchUrl(uri);
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: _actionButton(
                                      context: context,
                                      icon: Icons.chat,
                                      label: 'WhatsApp',
                                      backgroundColor: const Color(0xFF25D366),
                                      foregroundColor: Colors.white,
                                      iconColor: Colors.white,
                                      onTap: () async {
                                        final launched = await WhatsAppService().openWhatsApp(
                                          phoneNumber: _customerData!['phone'].toString(),
                                          message: WhatsAppService.buildGreetingMessage(
                                            customerName: _customerData!['name']?.toString(),
                                            languageCode: Localizations.localeOf(context).languageCode,
                                          ),
                                        );
                                        if (!launched && context.mounted) {
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            const SnackBar(
                                              content: Text('Could not open WhatsApp. Please check the phone number and ensure WhatsApp is installed.'),
                                              backgroundColor: AppTheme.alertRed,
                                            ),
                                          );
                                        }
                                      },
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 12),
                            PrimaryNextAction(
                              label: 'New order with ${(_customerData?['name']?.toString() ?? 'Customer').split(' ').first}',
                              icon: Icons.add_shopping_cart,
                              onPressed: () {
                                Navigator.pushNamed(
                                  context,
                                  '/create_order',
                                  arguments: {
                                    'customer': _customerData,
                                    'measurements': _customerData?['measurements'],
                                  },
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Measurements tab block with Add/Edit Action
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Stored Fitting Measurements',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: theme.colorScheme.onSurface,
                              fontSize: 16,
                            ),
                          ),
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: AppTheme.brandPurple,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            ),
                            onPressed: () => _openMeasurementSheet(),
                            icon: Icon(
                              _hasAnyMeasurements
                                  ? Icons.edit_outlined
                                  : Icons.add_circle_outline,
                              size: 17,
                            ),
                            label: Text(
                              _hasAnyMeasurements
                                  ? 'Edit (સુધારો)'
                                  : '+ Add (માપ ઉમેરો)',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: theme.cardTheme.color ?? AppTheme.darkCard,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: theme.colorScheme.outline.withValues(alpha: 0.3),
                          ),
                        ),
                        child: (() {
                          final mRoot = _customerData?['measurements'];
                          final Map<String, dynamic> combined = {};
                          if (mRoot is Map) {
                            if (mRoot['profile'] is Map) {
                              (mRoot['profile'] as Map).forEach((k, v) {
                                if (k != 'notes' && v != null && v.toString().trim().isNotEmpty) {
                                  combined[k.toString()] = v;
                                }
                              });
                            } else {
                              for (final key in ['shirt', 'pant']) {
                                if (mRoot[key] is Map) {
                                  (mRoot[key] as Map).forEach((k, v) {
                                    if (k != 'notes' && v != null && v.toString().trim().isNotEmpty) {
                                      combined[k.toString()] = v;
                                    }
                                  });
                                }
                              }
                            }
                          }
                          final notesVal = (mRoot is Map && mRoot['profile'] is Map)
                              ? (mRoot['profile']['notes']?.toString() ?? '')
                              : '';

                          if (combined.isEmpty && notesVal.trim().isEmpty) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              child: Center(
                                child: Text(
                                  'No measurements saved yet.',
                                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                                ),
                              ),
                            );
                          }

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (combined.isNotEmpty)
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 10,
                                  children: combined.entries.map((e) {
                                    final label = e.key
                                        .replaceAllMapped(RegExp(r'([A-Z])'), (m) => ' ${m[1]}')
                                        .trim();
                                    return Container(
                                      width: 98,
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                      decoration: BoxDecoration(
                                        color: theme.scaffoldBackgroundColor,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: theme.colorScheme.outline.withValues(alpha: 0.25),
                                        ),
                                      ),
                                      child: Column(
                                        children: [
                                          Text(
                                            label.toUpperCase(),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 9,
                                              fontWeight: FontWeight.w700,
                                              color: AppTheme.darkGrey,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            '${e.value}"',
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w800,
                                              color: theme.colorScheme.onSurface,
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  }).toList(),
                                ),
                              if (notesVal.trim().isNotEmpty) ...[
                                const SizedBox(height: 12),
                                Text(
                                  'Notes: $notesVal',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontStyle: FontStyle.italic,
                                    color: AppTheme.darkGrey,
                                  ),
                                ),
                              ],
                            ],
                          );
                        })(),
                      ),
                      const SizedBox(height: 24),

                      // Order history list
                      Text(
                        'Order History',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.onSurface,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (_customerData!['orders'] == null ||
                          (_customerData!['orders'] as List).isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: Center(
                            child: Text(
                              'No orders placed by this customer.',
                              style: TextStyle(color: AppTheme.darkGrey),
                            ),
                          ),
                        )
                      else
                        ListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: (_customerData!['orders'] as List).length,
                          itemBuilder: (context, index) {
                            final order = _customerData!['orders'][index];
                            final double amount = (order['price'] as num?)?.toDouble() ??
                                (order['total_amount'] as num?)?.toDouble() ??
                                0.0;
                            final String status = order['status'] ?? 'Incoming';
                            final String orderId =
                                (order['_id'] ?? order['id'] ?? '').toString();

                            final orderDate = _parseDate(order);
                            final String dateStr = orderDate.millisecondsSinceEpoch > 0
                                ? DateFormat('dd MMM yyyy').format(orderDate)
                                : 'Recent';

                            final String garment = (order['garmentType'] ??
                                    order['apparelType'] ??
                                    order['item_types'] ??
                                    order['description'] ??
                                    'Custom Order')
                                .toString();

                            return NeoCard(
                              onTap: () {
                                if (orderId.isNotEmpty) {
                                  Navigator.pushNamed(
                                    context,
                                    '/order_details',
                                    arguments: orderId,
                                  );
                                }
                              },
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: CircleAvatar(
                                  backgroundColor: AppTheme.brandPurple.withValues(alpha: 0.15),
                                  child: const Icon(
                                    Icons.content_cut,
                                    color: AppTheme.brandPurple,
                                    size: 18,
                                  ),
                                ),
                                title: Text(
                                  garment,
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: theme.colorScheme.onSurface,
                                  ),
                                ),
                                subtitle: Text(
                                  '₹${amount.toStringAsFixed(0)} • Date: $dateStr',
                                ),
                                trailing: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _getStatusColor(status).withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    status.toUpperCase(),
                                    style: TextStyle(
                                      color: _getStatusColor(status),
                                      fontWeight: FontWeight.bold,
                                      fontSize: 10,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
    );
  }

  Widget _actionButton({
    required BuildContext context,
    required IconData icon,
    required String label,
    required Color backgroundColor,
    required Color foregroundColor,
    required Color iconColor,
    required VoidCallback onTap,
  }) {
    return SizedBox(
      height: 42,
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: backgroundColor,
          foregroundColor: foregroundColor,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        onPressed: onTap,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: iconColor),
              const SizedBox(width: 5),
              Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  color: foregroundColor,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Color _getStatusColor(String status) {
    final s = status.toLowerCase();
    if (s.contains('pending') || s.contains('incoming')) {
      return AppTheme.safetyOrange;
    } else if (s.contains('progress') ||
        s.contains('stitching') ||
        s.contains('cutting') ||
        s.contains('measuring')) {
      return AppTheme.brandPurple;
    } else if (s.contains('ready') ||
        s.contains('completed') ||
        s.contains('checking')) {
      return AppTheme.trustGreen;
    }
    return AppTheme.darkGrey;
  }
}
