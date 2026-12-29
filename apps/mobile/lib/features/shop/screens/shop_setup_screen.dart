import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:stitchcraft/core/services/auth_service.dart';
import 'package:stitchcraft/core/theme/design_tokens.dart';
import 'package:stitchcraft/core/widgets/primary_button.dart';

class ShopSetupScreen extends StatefulWidget {
  const ShopSetupScreen({super.key});

  @override
  State<ShopSetupScreen> createState() => _ShopSetupScreenState();
}

class _ShopSetupScreenState extends State<ShopSetupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _shopNameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _addressController = TextEditingController();
  final _upiController = TextEditingController();
  final _capacityController = TextEditingController(text: '3');
  bool _isSaving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadExisting();
  }

  Future<void> _loadExisting() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _shopNameController.text = prefs.getString('shopName') ?? '';
      _phoneController.text = prefs.getString('shopPhone') ?? '';
      _addressController.text = prefs.getString('shopAddress') ?? '';
      _upiController.text = prefs.getString('shopUpiId') ?? '';
      _capacityController.text =
          (prefs.getInt('dailyCapacity') ?? 3).toString();
    });
  }

  @override
  void dispose() {
    _shopNameController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    _upiController.dispose();
    _capacityController.dispose();
    super.dispose();
  }

  Future<void> _saveSetup() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _isSaving = true;
      _error = null;
    });

    final name = _shopNameController.text.trim();
    final phone = _phoneController.text.trim();
    final address = _addressController.text.trim();
    final upi = _upiController.text.trim();
    final capacity = int.tryParse(_capacityController.text.trim()) ?? 3;

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('shopName', name);
      await prefs.setString('shopPhone', phone);
      await prefs.setString('shopAddress', address);
      await prefs.setString('shopUpiId', upi);
      await prefs.setInt('dailyCapacity', capacity.clamp(1, 50));

      final token = await AuthService().getToken();
      if (token != null && token.isNotEmpty) {
        try {
          await http
              .patch(
                Uri.parse('${AuthService.baseUrl}/me'),
                headers: {
                  'Content-Type': 'application/json',
                  'Authorization': 'Bearer $token',
                },
                body: jsonEncode({
                  'shopName': name,
                  'phone': phone.isEmpty ? null : phone,
                  'address': address.isEmpty ? null : address,
                  'upiId': upi.isEmpty ? null : upi,
                  'dailyCapacity': capacity.clamp(1, 50),
                }),
              )
              .timeout(const Duration(seconds: 6));
        } catch (_) {
          // Offline-first: local prefs are already saved; sync later.
        }
      }

      if (!mounted) return;
      Navigator.pushReplacementNamed(context, '/home');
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

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(title: const Text('Shop Setup')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.medium),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Enter your shop details',
                  style: theme.textTheme.headlineLarge,
                ),
                const SizedBox(height: AppSpacing.small),
                Text(
                  'You can change these later in Settings.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: AppSpacing.large),
                TextFormField(
                  controller: _shopNameController,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Shop name *',
                    hintText: 'e.g. Patel Tailors',
                  ),
                  validator: (v) {
                    if (v == null || v.trim().length < 2) {
                      return 'Enter your shop name';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: AppSpacing.medium),
                TextFormField(
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Phone number',
                    hintText: 'e.g. 9876543210',
                  ),
                ),
                const SizedBox(height: AppSpacing.medium),
                TextFormField(
                  controller: _addressController,
                  maxLines: 2,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Address',
                    hintText: 'Shop address and area',
                  ),
                ),
                const SizedBox(height: AppSpacing.medium),
                TextFormField(
                  controller: _upiController,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'UPI ID',
                    hintText: 'e.g. shop@upi',
                  ),
                ),
                const SizedBox(height: AppSpacing.medium),
                TextFormField(
                  controller: _capacityController,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(
                    labelText: 'Garments per day',
                    helperText: 'Used to mark busy days as Full',
                  ),
                  validator: (v) {
                    final n = int.tryParse((v ?? '').trim());
                    if (n == null || n < 1 || n > 50) {
                      return 'Enter a number between 1 and 50';
                    }
                    return null;
                  },
                ),
                if (_error != null) ...[
                  const SizedBox(height: AppSpacing.medium),
                  Text(
                    _error!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.large),
                PrimaryButton(
                  text: 'Save shop',
                  isLoading: _isSaving,
                  onPressed: _isSaving ? null : _saveSetup,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
