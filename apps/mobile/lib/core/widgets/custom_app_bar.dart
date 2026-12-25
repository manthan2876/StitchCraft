import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stitchcraft/core/theme/app_theme.dart';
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
    this.showNotificationBell = true,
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
  String? _avatarUrl;
  String _initials = 'MR';

  @override
  void initState() {
    super.initState();
    _loadAppBarData();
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

  Future<void> _triggerSync() async {
    setState(() => _isSyncing = true);
    try {
      await _syncService.syncAll();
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
        if (widget.showNotificationBell &&
            ModalRoute.of(context)?.settings.name != '/notifications')
          IconButton(
            icon: const Icon(Icons.notifications_none_rounded),
            tooltip: 'Notifications',
            onPressed: () {
              final currentRoute = ModalRoute.of(context)?.settings.name;
              if (currentRoute == '/notifications') return;
              Navigator.pushNamed(context, '/notifications');
            },
          ),
        IconButton(
          icon: _isSyncing
              ? SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    color: colorScheme.primary,
                    strokeWidth: 2,
                  ),
                )
              : Badge(
                  label: Text('$_pendingSyncCount'),
                  isLabelVisible: _pendingSyncCount > 0,
                  child: const Icon(Icons.sync),
                ),
          tooltip: _pendingSyncCount > 0
              ? '$_pendingSyncCount changes waiting to sync'
              : 'Sync data',
          onPressed: _isSyncing ? null : _triggerSync,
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
