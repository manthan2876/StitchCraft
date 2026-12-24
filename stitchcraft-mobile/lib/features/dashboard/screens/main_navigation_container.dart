import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stitchcraft/core/services/auth_service.dart';
import 'package:stitchcraft/core/theme/design_tokens.dart';
import 'package:stitchcraft/core/localization/app_localizations_extension.dart';
import 'package:stitchcraft/features/dashboard/screens/dashboard_screen.dart';
import 'package:stitchcraft/features/orders/screens/order_list_screen.dart';
import 'package:stitchcraft/features/khata/screens/khata_screen.dart';
import 'package:stitchcraft/features/orders/screens/customer_list_screen.dart';
import 'package:stitchcraft/features/dashboard/screens/more_hub_screen.dart';

class MainNavigationContainer extends StatefulWidget {
  const MainNavigationContainer({super.key});

  @override
  State<MainNavigationContainer> createState() =>
      _MainNavigationContainerState();
}

class _MainNavigationContainerState extends State<MainNavigationContainer> {
  int _selectedIndex = 0;
  bool _isCheckingAuth = true;
  late final List<Widget> _screens;

  @override
  void initState() {
    super.initState();
    _verifySession();
    _screens = [
      const DashboardScreen(isTab: true),
      const OrderListScreen(title: 'Orders', statusFilter: 'all', isTab: true),
      const CustomerListScreen(isTab: true),
      const KhataScreen(initialTabIndex: 0, isTab: true),
      const MoreHubScreen(),
    ];
  }

  Future<void> _verifySession() async {
    try {
      final token = await AuthService().getToken();
      final prefs = await SharedPreferences.getInstance();
      final bool isLoggedIn = prefs.getBool('isLoggedIn') ?? false;
      final String? shopId = prefs.getString('shopId');

      if (!isLoggedIn || token == null || token.isEmpty) {
        if (mounted) {
          Navigator.pushReplacementNamed(context, '/login');
        }
        return;
      }

      if (shopId == null || shopId.isEmpty) {
        if (mounted) {
          Navigator.pushReplacementNamed(context, '/shop_setup');
        }
        return;
      }
    } catch (_) {}

    if (mounted) {
      setState(() => _isCheckingAuth = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isCheckingAuth) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final theme = Theme.of(context);

    return PopScope(
      canPop: _selectedIndex == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_selectedIndex != 0) {
          setState(() => _selectedIndex = 0);
        }
      },
      child: Scaffold(
        backgroundColor: theme.scaffoldBackgroundColor,
        extendBody: false,
        body: IndexedStack(index: _selectedIndex, children: _screens),
        bottomNavigationBar: _buildBottomNavigationBar(theme),
      ),
    );
  }

  Widget _buildBottomNavigationBar(ThemeData theme) {
    return SafeArea(
      top: false,
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          border: Border(top: BorderSide(color: theme.colorScheme.outline)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.small,
            vertical: AppSpacing.xSmall,
          ),
          child: Row(
            children: [
              Expanded(
                child: _buildNavItem(
                  0,
                  Icons.grid_view_outlined,
                  context.loc.home,
                  theme,
                ),
              ),
              Expanded(
                child: _buildNavItem(
                  1,
                  Icons.shopping_bag_outlined,
                  context.loc.orders,
                  theme,
                ),
              ),
              Expanded(
                child: _buildNavItem(
                  2,
                  Icons.people_outline,
                  context.loc.customers,
                  theme,
                ),
              ),
              SizedBox(
                width: AppSizes.minTouchTarget,
                child: _buildMiddleActionButton(),
              ),
              Expanded(
                child: _buildNavItem(
                  3,
                  Icons.account_balance_wallet_outlined,
                  context.loc.udhar_ledger,
                  theme,
                ),
              ),
              Expanded(
                child: _buildNavItem(
                  4,
                  Icons.more_horiz,
                  context.loc.more,
                  theme,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem(
    int index,
    IconData icon,
    String label,
    ThemeData theme,
  ) {
    final isSelected = _selectedIndex == index;
    final selectedColor = theme.colorScheme.onSurface;
    final unselectedColor = theme.colorScheme.onSurfaceVariant;

    return Semantics(
      label: label,
      button: true,
      selected: isSelected,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => setState(() => _selectedIndex = index),
          borderRadius: BorderRadius.circular(AppRadii.control),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xSmall),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  color: isSelected ? selectedColor : unselectedColor,
                  size: AppSizes.iconMedium,
                ),
                const SizedBox(height: AppSpacing.xSmall),
                Text(
                  label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  softWrap: true,
                  overflow: TextOverflow.visible,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: isSelected ? selectedColor : unselectedColor,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMiddleActionButton() {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.primary,
      borderRadius: BorderRadius.circular(AppRadii.control),
      child: IconButton(
        tooltip: 'Create new order',
        icon: Icon(
          Icons.add,
          color: colorScheme.onPrimary,
          size: AppSizes.iconMedium,
        ),
        onPressed: () => Navigator.pushNamed(context, '/create_order_customer'),
      ),
    );
  }
}
