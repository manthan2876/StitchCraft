import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stitchcraft/core/theme/app_theme.dart';
import 'package:stitchcraft/core/services/database_service.dart';
import 'package:stitchcraft/core/services/sync_service.dart';
import 'package:stitchcraft/core/services/profile_service.dart';

class CustomAppBar extends StatefulWidget implements PreferredSizeWidget {
  final String title;
  final bool showDrawerButton;
  final bool showNotificationBell;
  final PreferredSizeWidget? bottom;
  final List<Widget>? actions;
  final bool automaticallyImplyLeading;
  final Widget? leading;
  final double? toolbarHeight;
  final int maxTitleLines;

  const CustomAppBar({
    super.key,
    required this.title,
    this.showDrawerButton = false,
    this.showNotificationBell = false,
    this.bottom,
    this.actions,
    this.automaticallyImplyLeading = true,
    this.leading,
    this.toolbarHeight,
    this.maxTitleLines = 1,
  });

  @override
  State<CustomAppBar> createState() => _CustomAppBarState();

  @override
  Size get preferredSize => Size.fromHeight(
    (toolbarHeight ?? kToolbarHeight) + (bottom?.preferredSize.height ?? 0.0),
  );
}

class _CustomAppBarState extends State<CustomAppBar> {
  final _syncService = SyncService();
  final _profileService = ProfileService();
  bool _isSyncing = false;
  int _pendingSyncCount = 0;
  bool _hasSyncError = false;
  String? _avatarUrl;
  String _initials = 'MR';
  StreamSubscription<void>? _orderSub;
  StreamSubscription<void>? _customerSub;
  StreamSubscription<void>? _expenseSub;

  @override
  void initState() {
    super.initState();
    _loadAppBarData();
    _orderSub = DatabaseService.orderSignal.stream.listen((_) {
      if (mounted) _refreshSyncBadge();
    });
    _customerSub = DatabaseService.customerSignal.stream.listen((_) {
      if (mounted) _refreshSyncBadge();
    });
    _expenseSub = DatabaseService.expenseSignal.stream.listen((_) {
      if (mounted) _refreshSyncBadge();
    });
  }

  @override
  void dispose() {
    _orderSub?.cancel();
    _customerSub?.cancel();
    _expenseSub?.cancel();
    super.dispose();
  }

  Future<void> _refreshSyncBadge() async {
    try {
      final status = await _syncService.getSyncStatus();
      if (!mounted) return;
      setState(() {
        _pendingSyncCount = (status['pendingCount'] as num?)?.toInt() ?? 0;
      });
    } catch (_) {}
  }

  Future<void> _loadAppBarData() async {
    final prefs = await SharedPreferences.getInstance();
    Map<String, dynamic>? profile;
    Map<String, dynamic>? status;

    try {
      status = await _syncService.getSyncStatus();
    } catch (_) {
      status = const {'pendingCount': 0};
    }

    try {
      profile = await _profileService.fetchProfile();
    } catch (_) {
      profile = null;
    }

    if (mounted) {
      setState(() {
        _pendingSyncCount = (status?['pendingCount'] as num?)?.toInt() ?? 0;
        if (profile != null) {
          _avatarUrl = profile['avatar'] as String?;
          final name = profile['name'] as String? ?? 'Masterji Ramesh';
          _initials = name
              .split(' ')
              .map((n) => n.isNotEmpty ? n[0] : '')
              .join('')
              .toUpperCase();
        }

        if (_avatarUrl == null || _avatarUrl!.isEmpty) {
          _avatarUrl = prefs.getString('userAvatar');
        }
        if (_initials.isEmpty) {
          final name = prefs.getString('userName') ?? 'Masterji';
          _initials = name.isNotEmpty ? name[0].toUpperCase() : 'M';
        }
      });
    }
  }

  Future<void> _handleSyncPillTap() async {
    final currentRoute = ModalRoute.of(context)?.settings.name;
    if (currentRoute != '/sync_status') {
      await Navigator.pushNamed(context, '/sync_status');
      _refreshSyncBadge();
      return;
    }

    if (_isSyncing) return;
    setState(() => _isSyncing = true);
    try {
      await _syncService.syncAll();
      _hasSyncError = false;
      await _loadAppBarData();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Sync Complete! All local records synchronized.'),
            backgroundColor: AppTheme.trustGreen,
          ),
        );
      }
    } catch (e) {
      _hasSyncError = true;
      if (mounted) {
        final errorText = e
            .toString()
            .replaceFirst('Bad state: ', '')
            .replaceFirst('StateError: ', '')
            .replaceFirst('Exception: ', '');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Sync Failed: $errorText'),
            backgroundColor: AppTheme.alertRed,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSyncing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return AppBar(
      toolbarHeight: widget.toolbarHeight,
      title: Text(
        widget.title,
        maxLines: widget.maxTitleLines,
        softWrap: true,
        overflow: widget.maxTitleLines > 1
            ? TextOverflow.visible
            : TextOverflow.ellipsis,
        style: theme.textTheme.titleLarge?.copyWith(
          color: colorScheme.onSurface,
        ),
      ),
      shape: Border(bottom: BorderSide(color: colorScheme.outline, width: 1)),
      bottom: widget.bottom,
      automaticallyImplyLeading: widget.automaticallyImplyLeading,
      leading:
          widget.leading ??
          (widget.showDrawerButton
              ? IconButton(
                  icon: const Icon(Icons.menu),
                  tooltip: 'Open menu',
                  onPressed: () => Scaffold.of(context).openDrawer(),
                )
              : null),
      actions: [
        if (widget.actions != null) ...widget.actions!,
        Padding(
          padding: const EdgeInsets.only(right: 4),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: _isSyncing ? null : _handleSyncPillTap,
            child: Tooltip(
              message: _hasSyncError
                  ? 'Sync issue — tap to view details'
                  : (_pendingSyncCount > 0
                      ? '$_pendingSyncCount pending — tap for Sync Status'
                      : 'All synced — tap for Sync Status'),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: _hasSyncError
                      ? AppTheme.alertRed.withValues(alpha: 0.14)
                      : (_pendingSyncCount > 0
                          ? AppTheme.warmAmber.withValues(alpha: 0.16)
                          : AppTheme.trustGreen.withValues(alpha: 0.12)),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_isSyncing)
                      SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          color: colorScheme.primary,
                          strokeWidth: 2,
                        ),
                      )
                    else
                      Icon(
                        _hasSyncError
                            ? Icons.cloud_off
                            : (_pendingSyncCount > 0
                                ? Icons.cloud_upload_outlined
                                : Icons.cloud_done_outlined),
                        size: 16,
                        color: _hasSyncError
                            ? AppTheme.alertRed
                            : (_pendingSyncCount > 0
                                ? AppTheme.warmAmber
                                : AppTheme.trustGreen),
                      ),
                    if (_pendingSyncCount > 0) ...[
                      const SizedBox(width: 4),
                      Text(
                        '$_pendingSyncCount',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.warmAmber,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        Semantics(
          label: 'Open profile',
          button: true,
          child: InkWell(
            onTap: () async {
              final currentRoute = ModalRoute.of(context)?.settings.name;
              if (currentRoute == '/profile') return;
              await Navigator.pushNamed(context, '/profile');
              _loadAppBarData();
            },
            borderRadius: BorderRadius.circular(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: AppTheme.minTouchTarget,
                minHeight: AppTheme.minTouchTarget,
              ),
              child: Center(
                child: CircleAvatar(
                  radius: 16,
                  backgroundColor: colorScheme.primary,
                  backgroundImage: _avatarUrl != null && _avatarUrl!.isNotEmpty
                      ? NetworkImage(_avatarUrl!)
                      : null,
                  child: _avatarUrl == null || _avatarUrl!.isEmpty
                      ? Text(
                          _initials.substring(
                            0,
                            _initials.length > 2 ? 2 : _initials.length,
                          ),
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.onPrimary,
                            fontWeight: FontWeight.bold,
                          ),
                        )
                      : null,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
