import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stitchcraft/core/theme/app_theme.dart';
import 'package:stitchcraft/core/services/auth_service.dart';
import 'package:stitchcraft/core/localization/app_localizations_extension.dart';

class DrawerMenu extends StatefulWidget {
  const DrawerMenu({super.key});

  @override
  State<DrawerMenu> createState() => _DrawerMenuState();
}

class _DrawerMenuState extends State<DrawerMenu> {
  final _authService = AuthService();
  
  String _userName = 'Masterji Tailor';
  String _userRole = 'OWNER';
  String? _userAvatar;
  bool get _isOwnerOrManager =>
      _userRole == 'OWNER' || _userRole == 'MANAGER';
  bool get _isKarigar =>
      _userRole == 'KARIGAR' || _userRole == 'TAILOR';
  bool get _isStaff => _userRole == 'STAFF';

  @override
  void initState() {
    super.initState();
    _loadUserData();
  }

  Future<void> _loadUserData() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _userName = prefs.getString('userName') ?? 'Masterji Tailor';
      _userRole = prefs.getString('userRole')?.toUpperCase() ?? 'OWNER';
      _userAvatar = prefs.getString('userAvatar');
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Drawer(
      backgroundColor: theme.scaffoldBackgroundColor,
      child: Column(
        children: [
          UserAccountsDrawerHeader(
            decoration: const BoxDecoration(color: Color(0xFF101828)),
            accountName: Text(_userName, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
            accountEmail: Text(_userRole, style: const TextStyle(color: AppTheme.brandPurple, fontWeight: FontWeight.bold)),
            currentAccountPicture: _userAvatar != null && _userAvatar!.isNotEmpty
                ? CircleAvatar(
                    backgroundImage: NetworkImage(_userAvatar!),
                    backgroundColor: AppTheme.brandPurple,
                  )
                : CircleAvatar(
                    backgroundColor: AppTheme.brandPurple,
                    child: Text(
                      _userName.isNotEmpty ? _userName[0].toUpperCase() : 'M',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 24),
                    ),
                  ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                ListTile(
                  leading: const Icon(Icons.dashboard_outlined),
                  title: Text(context.loc.home_dashboard),
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.pushReplacementNamed(context, '/home');
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.content_cut),
                  title: Text(context.loc.orders),
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.pushNamed(context, '/orders_pending');
                  },
                ),
                if (!_isKarigar)
                  ListTile(
                    leading: const Icon(Icons.people_outline),
                    title: Text(context.loc.customers),
                    onTap: () {
                      Navigator.pop(context);
                      Navigator.pushNamed(context, '/customers');
                    },
                  ),
                
                // Billing & Dispatch Expandable tile
                if (!_isKarigar)
                  ExpansionTile(
                    leading: const Icon(Icons.receipt_long_outlined),
                    title: Text(context.loc.billing_dispatch),
                    childrenPadding: const EdgeInsets.only(left: 16),
                    children: [
                      ListTile(
                        leading: const Icon(Icons.local_shipping_outlined, size: 20),
                        title: Text(context.loc.deliveries),
                        onTap: () {
                          Navigator.pop(context);
                          Navigator.pushNamed(context, '/deliveries');
                        },
                      ),
                      if (_isOwnerOrManager)
                        ListTile(
                          leading: const Icon(Icons.receipt_outlined, size: 20),
                          title: Text(context.loc.invoices),
                          onTap: () {
                            Navigator.pop(context);
                            Navigator.pushNamed(context, '/invoices');
                          },
                        ),
                      if (_isOwnerOrManager || _isStaff)
                        ListTile(
                          leading: const Icon(Icons.payment_outlined, size: 20),
                          title: Text(context.loc.payments),
                          onTap: () {
                            Navigator.pop(context);
                            Navigator.pushNamed(context, '/payments');
                          },
                        ),
                    ],
                  ),
                
                ListTile(
                  leading: const Icon(Icons.handshake_outlined),
                  title: const Text('Workshop & Partner Jobs'),
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.pushNamed(context, '/my_jobs');
                  },
                ),
                if (_isOwnerOrManager)
                  ListTile(
                    leading: const Icon(Icons.inventory_2_outlined),
                    title: Text(context.loc.inventory_stock),
                    onTap: () {
                      Navigator.pop(context);
                      Navigator.pushNamed(context, '/inventory');
                    },
                  ),
                if (_isOwnerOrManager)
                  ListTile(
                    leading: const Icon(Icons.account_balance_wallet_outlined),
                    title: Text(context.loc.khata_ledger),
                    onTap: () {
                      Navigator.pop(context);
                      Navigator.pushNamed(context, '/khata');
                    },
                  ),
                ListTile(
                  leading: const Icon(Icons.language),
                  title: Text(context.loc.change_language),
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.pushNamed(context, '/language');
                  },
                ),
                if (_isOwnerOrManager)
                  ListTile(
                    leading: const Icon(Icons.account_circle_outlined),
                    title: Text(context.loc.shop_settings),
                    onTap: () {
                      Navigator.pop(context);
                      Navigator.pushNamed(context, '/profile');
                    },
                  ),
              ],
            ),
          ),
          const Divider(color: Colors.white10),
          ListTile(
            leading: const Icon(Icons.logout, color: AppTheme.alertRed),
            title: Text(
              context.loc.logout,
              style: const TextStyle(color: AppTheme.alertRed, fontWeight: FontWeight.bold),
            ),
            onTap: () async {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (dialogContext) => AlertDialog(
                  title: const Text('Log out?'),
                  content: const Text(
                    'This ends your current session. Unsaved changes may be lost.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext, false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(dialogContext, true),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.alertRed,
                      ),
                      child: const Text('Log out'),
                    ),
                  ],
                ),
              );
              if (confirmed != true) return;
              await _authService.logout();
              if (context.mounted) {
                Navigator.pushNamedAndRemoveUntil(
                  context,
                  '/login',
                  (route) => false,
                );
              }
            },
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}
