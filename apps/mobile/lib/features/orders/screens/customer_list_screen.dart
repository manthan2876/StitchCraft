import 'dart:async';
import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:stitchcraft/core/services/database_service.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:stitchcraft/core/theme/app_theme.dart';
import 'package:stitchcraft/core/widgets/neo_card.dart';
import 'package:stitchcraft/core/widgets/primary_button.dart';
import 'package:stitchcraft/core/services/local_db_service.dart';
import 'package:stitchcraft/core/services/auth_service.dart';
import 'package:stitchcraft/core/services/device_contacts_service.dart';
import 'package:stitchcraft/core/services/whatsapp_service.dart';
import 'package:stitchcraft/core/repositories/customer_repository.dart';
import 'package:stitchcraft/core/utils/phone_utils.dart';
import 'package:http/http.dart' as http;
import 'package:stitchcraft/core/localization/app_localizations_extension.dart';
import 'package:shared_preferences/shared_preferences.dart';

class CustomerListScreen extends StatefulWidget {
  final bool isTab;
  const CustomerListScreen({super.key, this.isTab = false});

  @override
  State<CustomerListScreen> createState() => _CustomerListScreenState();
}

class _CustomerListScreenState extends State<CustomerListScreen> {
  final _localDb = LocalDatabaseService();
  List<Map<String, dynamic>> _customers = [];
  bool _isLoading = false;
  String _searchQuery = '';
  StreamSubscription<void>? _customerSub;

  List<Map<String, dynamic>> get _displayCustomers {
    if (_searchQuery.trim().isEmpty) return _customers;
    final query = _searchQuery.toLowerCase();
    return _customers.where((c) {
      final name = (c['name'] ?? '').toString().toLowerCase();
      final phone = (c['phone'] ?? '').toString();
      return name.contains(query) || phone.contains(query);
    }).toList();
  }

  @override
  void initState() {
    super.initState();
    _loadCustomers();
    _customerSub = DatabaseService.customerSignal.stream.listen((_) {
      if (mounted) _loadCustomers();
    });
  }

  @override
  void dispose() {
    _customerSub?.cancel();
    super.dispose();
  }

  Future<void> _loadCustomers() async {
    final prefs = await SharedPreferences.getInstance();
    final shopId = prefs.getString('shopId');

    // 1. Render cached SQLite customers immediately (offline-first)
    try {
      final localList = await _localDb.getAllCustomers(shopId: shopId);
      if (mounted) {
        setState(() {
          _customers = _dedupeCustomers(localList);
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint("Error loading local customers: $e");
      if (mounted) setState(() => _isLoading = false);
    }

    // 2. Opportunistically refresh from /v1/customers in background
    try {
      final token = await AuthService().getToken();
      if (token == null || token.isEmpty) return;

      final response = await http
          .get(
            Uri.parse('${AuthService.baseUrl}/customers'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 8));

      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        final dataMap = decoded is Map<String, dynamic>
            ? decoded['data'] as Map<String, dynamic>?
            : null;
        final remoteData = dataMap != null
            ? (dataMap['customers'] is List
                ? dataMap['customers'] as List
                : const [])
            : (decoded is List ? decoded : const []);
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        for (final rawRecord in remoteData) {
          if (rawRecord is! Map) continue;
          final Map<String, dynamic> remoteRecord =
              Map<String, dynamic>.from(rawRecord);
          final String id =
              (remoteRecord['_id'] ?? remoteRecord['id'] ?? '').toString();
          if (id.isEmpty) continue;

          if (await _localDb.hasPendingMutation('customers', id)) continue;
          await _localDb.insertRecord('customers', {
            'id': id,
            'name': (remoteRecord['name'] ?? 'Unknown').toString(),
            'phone': (remoteRecord['phone'] ?? '').toString(),
            'email': (remoteRecord['email'] ?? '').toString(),
            'shop_id': shopId,
            'sync_status': 0,
            'updated_at': nowMs,
          }, fromRepository: true);
        }

        final refreshed = await _localDb.getAllCustomers(shopId: shopId);
        if (mounted) {
          setState(() {
            _customers = _dedupeCustomers(refreshed);
          });
        }
      }
    } catch (e) {
      debugPrint("Customers remote refresh note (using local cache): $e");
    }
  }

  List<Map<String, dynamic>> _dedupeCustomers(List<Map<String, dynamic>> list) {
    final seenPhones = <String>{};
    final uniqueCustomers = <Map<String, dynamic>>[];
    for (final c in list) {
      final phone = PhoneUtils.sanitizePhoneNumber(
        (c['phone'] ?? '').toString(),
      );
      if (phone.isNotEmpty) {
        if (seenPhones.add(phone)) {
          uniqueCustomers.add(c);
        }
      } else {
        uniqueCustomers.add(c);
      }
    }
    return uniqueCustomers;
  }

  void _showAddCustomerBottomSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _AddCustomerSheet(
        onSaved: () {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(context.loc.customer_added_successfully),
                backgroundColor: AppTheme.trustGreen,
              ),
            );
            _loadCustomers();
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final displayed = _displayCustomers;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(context.loc.customers),
        automaticallyImplyLeading: !widget.isTab,
        actions: [
          IconButton(
            tooltip: context.loc.add_customer,
            icon: const Icon(Icons.person_add_outlined),
            onPressed: () => _showAddCustomerBottomSheet(context),
          ),
        ],
      ),
      body: Column(
        children: [
          // Search Bar
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              onChanged: (val) => setState(() => _searchQuery = val),
              style: TextStyle(color: theme.colorScheme.onSurface),
              decoration: InputDecoration(
                hintText: 'Search customer by name or phone...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () => setState(() => _searchQuery = ''),
                      )
                    : null,
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              ),
            ),
          ),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : displayed.isEmpty
                    ? Center(
                        child: Text(
                          _searchQuery.isEmpty
                              ? context.loc.no_customers_found
                              : 'No customers match "$_searchQuery"',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: AppTheme.darkGrey,
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: EdgeInsets.fromLTRB(16, 8, 16, widget.isTab ? 96 : 24),
                        itemCount: displayed.length,
                        itemBuilder: (context, index) {
                          final customer = displayed[index];
                          final String name = customer['name'] ?? 'Walk-in Customer';
                          final String phone = (customer['phone'] ?? '').toString();
                          final String email = (customer['email'] ?? '').toString();

                          final String subtitleText = email.isNotEmpty
                              ? (phone.isNotEmpty ? '$phone • $email' : email)
                              : phone;

                          return NeoCard(
                            child: ListTile(
                              contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              onTap: () {
                                Navigator.pushNamed(
                                  context,
                                  '/customer_details',
                                  arguments: customer['_id'] ?? customer['id'] ?? '',
                                );
                              },
                              leading: CircleAvatar(
                                backgroundColor: AppTheme.brandPurple.withValues(
                                  alpha: 0.15,
                                ),
                                child: Text(
                                  name.isNotEmpty ? name[0].toUpperCase() : 'C',
                                  style: const TextStyle(
                                    color: AppTheme.brandPurple,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              title: Text(
                                name,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              subtitle: subtitleText.isNotEmpty
                                  ? Text(
                                      subtitleText,
                                      style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                                    )
                                  : null,
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (phone.isNotEmpty) ...[
                                    IconButton(
                                      icon: const Icon(Icons.phone_outlined, size: 20),
                                      color: AppTheme.brandPurple,
                                      tooltip: 'Call $name',
                                      onPressed: () async {
                                        final uri = Uri.parse('tel:$phone');
                                        if (await canLaunchUrl(uri)) {
                                          await launchUrl(uri);
                                        }
                                      },
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.chat_outlined, size: 20),
                                      color: const Color(0xFF25D366),
                                      tooltip: 'WhatsApp $name',
                                      onPressed: () async {
                                        final launched = await WhatsAppService().openWhatsApp(
                                          phoneNumber: phone,
                                          message: WhatsAppService.buildGreetingMessage(
                                            customerName: name,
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
                                  ],
                                  const Icon(
                                    Icons.arrow_forward_ios,
                                    size: 14,
                                    color: AppTheme.darkGrey,
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
      floatingActionButton: widget.isTab
          ? null
          : FloatingActionButton.extended(
              backgroundColor: AppTheme.brandPurple,
              icon: const Icon(Icons.person_add, color: Colors.white),
              label: Text(
                context.loc.add_customer,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
              onPressed: () => _showAddCustomerBottomSheet(context),
            ),
    );
  }
}

class _AddCustomerSheet extends StatefulWidget {
  final VoidCallback onSaved;
  const _AddCustomerSheet({required this.onSaved});

  @override
  State<_AddCustomerSheet> createState() => _AddCustomerSheetState();
}

class _AddCustomerSheetState extends State<_AddCustomerSheet> {
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  bool _isSubmitting = false;

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameController.text.trim();
    final phone = _phoneController.text.trim();
    final email = _emailController.text.trim();

    if (name.isEmpty || phone.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter customer name and phone number'),
          backgroundColor: AppTheme.alertRed,
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final shopId = prefs.getString('shopId');
      final existingList = await LocalDatabaseService().getAllCustomers(
        shopId: shopId,
      );
      final cleanPhone = PhoneUtils.sanitizePhoneNumber(phone);
      final existing = existingList.firstWhere(
        (c) =>
            PhoneUtils.sanitizePhoneNumber(c['phone']?.toString() ?? '') ==
            cleanPhone,
        orElse: () => {},
      );

      if (existing.isNotEmpty && existing['id'] != null) {
        await CustomerRepository().updateCustomer(existing['id'].toString(), {
          'name': name,
          'email': email,
        });
      } else {
        await CustomerRepository().createCustomer(
          name: name,
          phone: phone,
          email: email,
        );
      }

      if (!mounted) return;
      Navigator.pop(context);
      widget.onSaved();
    } catch (e) {
      debugPrint('Error creating customer: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to add customer: $e'),
            backgroundColor: AppTheme.alertRed,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(
        top: 20,
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  context.loc.add_customer,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.brandPurple,
                  side: const BorderSide(
                    color: AppTheme.brandPurple,
                    width: 1.5,
                  ),
                  padding: const EdgeInsets.symmetric(
                    vertical: 12,
                    horizontal: 16,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.contacts_outlined, size: 20),
                label: Text(
                  context.loc.import_contacts,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
                onPressed: () async {
                  final picked = await DeviceContactsService().pickContact(
                    context,
                  );
                  if (picked != null && mounted) {
                    setState(() {
                      _nameController.text = picked.fullName;
                      _phoneController.text = picked.phoneNumber;
                    });
                  }
                },
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _nameController,
              style: TextStyle(color: theme.colorScheme.onSurface),
              decoration: const InputDecoration(
                labelText: 'Customer Full Name',
                prefixIcon: Icon(Icons.person_outline),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _phoneController,
              keyboardType: TextInputType.phone,
              style: TextStyle(color: theme.colorScheme.onSurface),
              decoration: const InputDecoration(
                labelText: 'Mobile Phone Number',
                prefixIcon: Icon(Icons.phone_outlined),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              style: TextStyle(color: theme.colorScheme.onSurface),
              decoration: const InputDecoration(
                labelText: 'Email Address (Optional)',
                prefixIcon: Icon(Icons.email_outlined),
              ),
            ),
            const SizedBox(height: 20),
            PrimaryButton(
              text: _isSubmitting ? 'Saving...' : context.loc.add_customer,
              isLoading: _isSubmitting,
              onPressed: _submit,
            ),
          ],
        ),
      ),
    );
  }
}
