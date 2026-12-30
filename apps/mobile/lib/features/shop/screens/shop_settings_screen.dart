import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:developer' as developer;
import 'package:stitchcraft/core/theme/app_theme.dart';
import 'package:stitchcraft/core/services/auth_service.dart';
import 'package:stitchcraft/core/services/local_db_service.dart';
import 'package:stitchcraft/core/models/user_model.dart';
import 'package:stitchcraft/core/widgets/custom_app_bar.dart';
import 'package:stitchcraft/features/shop/screens/garment_catalog_screen.dart';

class ShopSettingsScreen extends StatefulWidget {
  const ShopSettingsScreen({super.key});

  @override
  State<ShopSettingsScreen> createState() => _ShopSettingsScreenState();
}

class _ShopSettingsScreenState extends State<ShopSettingsScreen> {
  final _authService = AuthService();
  bool _isLoading = false;
  bool _isSaving = false;
  UserRole _userRole = UserRole.staff;
  String? _shopId;
  String? _loadError;
  Map<String, dynamic>? _shopData;

  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _addressController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadShopSettings();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    super.dispose();
  }

  Future<void> _loadShopSettings() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final role = await _authService.getUserRoleEnum();
      final prefs = await SharedPreferences.getInstance();
      final shopId = prefs.getString('shopId');

      // Populate immediately from local cache for offline-first UX
      final cachedName = prefs.getString('shopName') ?? '';
      final cachedPhone = prefs.getString('shopPhone') ?? '';
      final cachedAddress = prefs.getString('shopAddress') ?? '';
      if (mounted) {
        setState(() {
          _userRole = role;
          _shopId = shopId;
          _nameController.text = cachedName;
          _phoneController.text = cachedPhone;
          _addressController.text = cachedAddress;
          if (cachedName.isNotEmpty) {
            _shopData = {
              'name': cachedName,
              'shopName': cachedName,
              'phone': cachedPhone,
              'address': cachedAddress,
            };
          }
        });
      }

      final token = await _authService.getToken();
      if (token == null || token.isEmpty) {
        if (_shopData == null) {
          throw StateError('No saved sign-in token is available.');
        }
        return;
      }

      final response = await http
          .get(
            Uri.parse('${AuthService.baseUrl}/me'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 8));

      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        final shop = (decoded is Map &&
                decoded['data'] is Map &&
                decoded['data']['shop'] is Map)
            ? Map<String, dynamic>.from(decoded['data']['shop'] as Map)
            : (decoded is Map<String, dynamic> ? decoded : <String, dynamic>{});
        final name = (shop['name'] ?? shop['shopName'] ?? cachedName).toString();
        final phone = (shop['phone'] ?? cachedPhone).toString();
        final address = (shop['address'] ?? cachedAddress).toString();
        await prefs.setString('shopName', name);
        await prefs.setString('shopPhone', phone);
        await prefs.setString('shopAddress', address);
        final resolvedId = (shop['id'] ?? shopId ?? '').toString();
        if (resolvedId.isNotEmpty) {
          await prefs.setString('shopId', resolvedId);
        }
        if (mounted) {
          setState(() {
            _shopId = resolvedId.isNotEmpty ? resolvedId : shopId;
            _shopData = shop;
            _nameController.text = name;
            _phoneController.text = phone;
            _addressController.text = address;
            _loadError = null;
          });
        }
      }
    } catch (e) {
      developer.log(
        'Shop settings loaded from local cache (offline fallback)',
        name: 'ShopSettingsScreen',
        error: e,
      );
      if (mounted && _shopData == null) {
        setState(() => _loadError = 'Offline: showing saved shop details.');
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _saveShopDetails() async {
    if (!_userRole.canManageShop) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Permission denied: Only Owners and Managers can edit shop settings.',
          ),
          backgroundColor: AppTheme.alertRed,
        ),
      );
      return;
    }

    final name = _nameController.text.trim();
    final phone = _phoneController.text.trim();
    final address = _addressController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Shop name cannot be empty.'),
          backgroundColor: AppTheme.alertRed,
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      // 1. Save immediately locally (offline-first)
      final prefs = await SharedPreferences.getInstance();
      final effectiveShopId = _shopId ?? prefs.getString('shopId') ?? 'local_shop';
      await prefs.setString('shopName', name);
      await prefs.setString('shopPhone', phone);
      await prefs.setString('shopAddress', address);

      // 2. Attempt live /v1/me PATCH
      bool synced = false;
      try {
        final token = await _authService.getToken();
        if (token != null && token.isNotEmpty) {
          final response = await http
              .patch(
                Uri.parse('${AuthService.baseUrl}/me'),
                headers: {
                  'Content-Type': 'application/json',
                  'Authorization': 'Bearer $token',
                },
                body: json.encode({
                  'name': name,
                  'phone': phone,
                  'address': address,
                }),
              )
              .timeout(const Duration(seconds: 8));
          synced = response.statusCode == 200;
        }
      } catch (netErr) {
        developer.log(
          'Shop settings saved locally, queueing sync: $netErr',
          name: 'ShopSettingsScreen',
        );
      }

      if (!synced) {
        await LocalDatabaseService().enqueueMutation(
          shopId: effectiveShopId,
          tableName: 'shop',
          recordId: effectiveShopId,
          action: 'update',
          payload: {
            'name': name,
            'phone': phone,
            'address': address,
          },
          idempotencyKey:
              'shop_update_${effectiveShopId}_${DateTime.now().millisecondsSinceEpoch}',
        );
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            synced
                ? 'Shop settings updated successfully!'
                : 'Offline: Shop settings saved locally and queued for sync.',
          ),
          backgroundColor: synced ? AppTheme.trustGreen : AppTheme.warmAmber,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to update shop details: $e'),
          backgroundColor: AppTheme.alertRed,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Future<void> _confirmDeleteShop() async {
    if (!_userRole.isOwner) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Only the primary shop owner can delete this business.',
          ),
          backgroundColor: AppTheme.alertRed,
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Shop?'),
        content: Text(
          'Warning: This action will permanently remove "${_nameController.text}" and unlink its inventory, karigars, and orders.\n\nNote: You cannot delete your only shop profile.\n\nThis action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.alertRed,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete Permanently'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _isLoading = true);
    try {
      final token = await _authService.getToken();
      final response = await http
          .delete(
            Uri.parse('${AuthService.baseUrl}/shops/$_shopId'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 30));

      if (response.statusCode == 200 || response.statusCode == 204) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove('shopId');
        if (!mounted) return;
        Navigator.of(
          context,
        ).pushNamedAndRemoveUntil('/shop_setup', (route) => false);
      } else {
        final err =
            json.decode(response.body)['message'] ?? 'Failed to delete shop';
        throw Exception(err);
      }
    } catch (e) {
      if (!mounted) return;
      final errorStr = e.toString();
      String message = 'Failed to delete shop. Please try again.';
      if (errorStr.contains('SocketException') ||
          errorStr.contains('Connection reset') ||
          errorStr.contains('ClientException') ||
          errorStr.contains('TimeoutException')) {
        message =
            'Server connection error. The server may be waking up from sleep. Please wait a few seconds and try again.';
      } else if (errorStr.contains('Exception:')) {
        message = errorStr.split('Exception:').last.trim();
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message), backgroundColor: AppTheme.alertRed),
      );
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (_isLoading) {
      return Scaffold(
        appBar: const CustomAppBar(title: 'Shop Settings'),
        body: const Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    return Scaffold(
      appBar: const CustomAppBar(title: 'Shop Settings'),
      body: _loadError != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_loadError!, textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: _loadShopSettings,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Try again'),
                    ),
                    if (_loadError!.contains('(HTTP 401)')) ...[
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: () => Navigator.of(
                          context,
                        ).pushNamedAndRemoveUntil('/login', (route) => false),
                        icon: const Icon(Icons.login),
                        label: const Text('Sign in again'),
                      ),
                    ],
                  ],
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16.0),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              backgroundColor: theme.colorScheme.primary,
                              child: Icon(
                                Icons.storefront,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _shopData?['shopName'] ??
                                        _nameController.text,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontWeight: FontWeight.bold),
                                  ),
                                  Text(
                                    'Role: ${_userRole.name.toUpperCase()}',
                                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.primary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        TextField(
                          controller: _nameController,
                          enabled: _userRole.canManageShop,
                          decoration: const InputDecoration(
                            labelText: 'Business Name',
                            prefixIcon: Icon(Icons.business),
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: _phoneController,
                          enabled: _userRole.canManageShop,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'Contact Phone Number',
                            prefixIcon: Icon(Icons.phone),
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: _addressController,
                          enabled: _userRole.canManageShop,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Workshop / Store Address',
                            prefixIcon: Icon(Icons.location_on),
                          ),
                        ),
                        const SizedBox(height: 20),
                        if (_userRole.canManageShop)
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                              backgroundColor: theme.colorScheme.primary,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 14,
                                ),
                              ),
                              onPressed: _isSaving ? null : _saveShopDetails,
                              child: _isSaving
                                  ? const SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: CircularProgressIndicator(
                                        color: Colors.white,
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Text(
                                      'Save Shop Details',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Card(
                  child: ListTile(
                    leading: Icon(
                      Icons.checkroom_outlined,
                      color: theme.colorScheme.primary,
                    ),
                    title: const Text('Garment catalogue'),
                    subtitle: const Text(
                      'Manage garment types, default prices, and measurement fields',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const GarmentCatalogScreen(),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: ListTile(
leading: Icon(
                      Icons.sync,
                                      color: theme.colorScheme.primary,
                    ),
                    title: const Text('Sync Status & Offline Storage'),
                    subtitle: const Text(
                      'Inspect pending sync queue and local SQLite state',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.pushNamed(context, '/sync_status'),
                  ),
                ),
                const SizedBox(height: 20),
                if (_userRole.isOwner) ...[
                  Text(
                    'Danger Zone',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: AppTheme.alertRed,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Card(
                    color: AppTheme.alertRed.withValues(alpha: 0.08),
                    shape: RoundedRectangleBorder(
                      side: BorderSide(
                        color: AppTheme.alertRed.withValues(alpha: 0.3),
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ListTile(
                      leading: const Icon(
                        Icons.delete_forever,
                        color: AppTheme.alertRed,
                      ),
                      title: const Text(
                        'Delete This Shop',
                        style: TextStyle(
                          color: AppTheme.alertRed,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      subtitle: const Text(
                        'Permanently erase this workshop and all linked records',
                      ),
                      onTap: _confirmDeleteShop,
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}
