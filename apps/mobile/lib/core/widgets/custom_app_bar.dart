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
    return AppBar(
      toolbarHeight: widget.toolbarHeight,
      title: Text(
        widget.title,
        maxLines: widget.maxTitleLines,
        softWrap: true,
        overflow: widget.maxTitleLines > 1
            ? TextOverflow.visible
            : TextOverflow.ellipsis,
      ),
      bottom: widget.bottom,
      automaticallyImplyLeading: widget.automaticallyImplyLeading,
      leading:
          widget.leading ??
          (widget.showDrawerButton
              ? IconButton(
                  icon: const Icon(Icons.menu),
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
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    color: Colors.white,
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
        GestureDetector(
          onTap: () async {
            final currentRoute = ModalRoute.of(context)?.settings.name;
            if (currentRoute == '/profile') return;
            await Navigator.pushNamed(context, '/profile');
            _loadAppBarData();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12.0),
            child: Center(
              child: Semantics(
                label: 'Open profile',
                button: true,
                child: CircleAvatar(
                  radius: 16,
                  backgroundColor: AppTheme.brandPurple,
                  backgroundImage: _avatarUrl != null && _avatarUrl!.isNotEmpty
                      ? NetworkImage(_avatarUrl!)
                      : null,
                  child: _avatarUrl == null || _avatarUrl!.isEmpty
                      ? Text(
                          _initials.substring(
                            0,
                            _initials.length > 2 ? 2 : _initials.length,
                          ),
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.white,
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
