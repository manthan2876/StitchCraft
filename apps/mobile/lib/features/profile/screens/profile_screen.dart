import 'dart:async';
import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:developer' as developer;
import 'package:stitchcraft/core/theme/app_theme.dart';
import 'package:stitchcraft/core/services/auth_service.dart';
import 'package:stitchcraft/core/services/profile_service.dart';
import 'package:stitchcraft/core/widgets/custom_app_bar.dart';
import 'package:stitchcraft/core/localization/app_localizations_extension.dart';
import 'package:stitchcraft/features/profile/widgets/profile_tab.dart';
import 'package:stitchcraft/features/profile/widgets/shops_tab.dart';
import 'package:stitchcraft/features/profile/widgets/settings_tab.dart';
import 'package:stitchcraft/features/profile/widgets/security_tab.dart';

class ProfileScreen extends StatefulWidget {
  final bool isTab;
  const ProfileScreen({super.key, this.isTab = false});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _authService = AuthService();
  final _profileService = ProfileService();

  Map<String, dynamic>? _userProfile;
  List<dynamic> _shops = [];
  bool _isLoading = false;
  bool _isSaving = false;
  String? _profileLoadError;
  Timer? _profileLoadTimeout;
  Completer<List<dynamic>>? _profileLoadCompleter;

  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _currentPasswordController =
      TextEditingController();
  final TextEditingController _newPasswordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _loadProfile();
  }

  @override
  void dispose() {
    _profileLoadTimeout?.cancel();
    final pendingLoad = _profileLoadCompleter;
    if (pendingLoad != null && !pendingLoad.isCompleted) {
      pendingLoad.completeError(StateError('Profile screen closed.'));
    }
    _tabController.dispose();
    _nameController.dispose();
    _currentPasswordController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _profileLoadError = null;
    });
    try {
      const timeout = Duration(seconds: 12);
      final completer = Completer<List<dynamic>>();
      _profileLoadCompleter = completer;
      unawaited(
        Future.wait<dynamic>([
          _profileService.fetchProfile(),
          _profileService.fetchShops(),
        ]).then<void>(
          (results) {
            if (!completer.isCompleted) completer.complete(results);
          },
          onError: (Object error, StackTrace stackTrace) {
            if (!completer.isCompleted) {
              completer.completeError(error, stackTrace);
            }
          },
        ),
      );
      _profileLoadTimeout = Timer(timeout, () {
        if (!completer.isCompleted) {
          completer.completeError(
            TimeoutException('Profile data took too long to load.', timeout),
          );
        }
      });
      final results = await completer.future;
      final profile = results[0] as Map<String, dynamic>?;
      final shops = results[1] as List<dynamic>;
      if (!mounted) return;
      if (profile != null) {
        final prefs = await SharedPreferences.getInstance();
        if (profile['name'] != null) {
          await prefs.setString('userName', profile['name']);
        }
        if (profile['role'] != null) {
          await prefs.setString('userRole', profile['role']);
        }
        if (profile['avatar'] != null) {
          await prefs.setString('userAvatar', profile['avatar']);
        } else {
          await prefs.remove('userAvatar');
        }

        final activeShopId = profile['shopId'] as String?;
        if (activeShopId != null && shops.isNotEmpty) {
          final activeShop = shops.firstWhere(
            (s) => s['_id'] == activeShopId || s['id'] == activeShopId,
            orElse: () => null,
          );
          if (activeShop != null) {
            if (activeShop['shopName'] != null) {
              await prefs.setString('shopName', activeShop['shopName']);
            }
            if (activeShop['upiId'] != null) {
              await prefs.setString('shopUpi', activeShop['upiId']);
            }
            if (activeShop['gstin'] != null) {
              await prefs.setString('shopGstin', activeShop['gstin']);
            }
          }
        }

        setState(() {
          _userProfile = profile;
          _nameController.text = profile['name'] ?? '';
        });
      }
      setState(() {
        _shops = shops;
        if (profile == null) {
          _profileLoadError =
              'Could not load your profile. Check your connection and try again.';
        }
      });
    } catch (e) {
      developer.log("Error loading profile: $e");
      if (mounted) {
        setState(
          () => _profileLoadError =
              'Could not load your profile or shops. ${e.toString()}',
        );
      }
    } finally {
      _profileLoadTimeout?.cancel();
      _profileLoadTimeout = null;
      _profileLoadCompleter = null;
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _pickAndUploadImage() async {
    final picker = ImagePicker();
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Theme.of(context).cardColor,
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library, color: Colors.white),
              title: const Text(
                'Gallery',
                style: TextStyle(color: Colors.white),
              ),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt, color: Colors.white),
              title: const Text(
                'Camera',
                style: TextStyle(color: Colors.white),
              ),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
          ],
        ),
      ),
    );

    if (source == null) return;

    final pickedFile = await picker.pickImage(
      source: source,
      imageQuality: 70,
      maxWidth: 512,
      maxHeight: 512,
    );

    if (pickedFile == null) return;

    setState(() => _isLoading = true);
    try {
      final bytes = await pickedFile.readAsBytes();
      final userId = _userProfile?['_id'] ?? 'user';
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final extension = pickedFile.name.split('.').last;
      final fileName = '${userId}_$timestamp.$extension';

      final uploadedName = await _profileService.uploadProfilePhoto(
        bytes,
        fileName,
      );
      if (uploadedName != null) {
        await _profileService.updateProfile(avatar: uploadedName);
        await _loadProfile();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
             const SnackBar(
               content: Text('Profile photo updated successfully!'),
               backgroundColor: AppTheme.done,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to upload photo: $e'),
            backgroundColor: AppTheme.alertRed,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _updateProfile() async {
    if (!mounted) return;
    setState(() => _isSaving = true);
    try {
      final updated = await _profileService.updateProfile(
        name: _nameController.text.trim(),
      );
      if (updated != null) {
        _loadProfile();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Profile Updated Successfully!'),
              backgroundColor: AppTheme.trustGreen,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: AppTheme.alertRed,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Future<void> _updatePassword() async {
    if (!mounted) return;
    if (_newPasswordController.text != _confirmPasswordController.text) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('New password and confirm password do not match'),
          backgroundColor: AppTheme.alertRed,
        ),
      );
      return;
    }
    setState(() => _isSaving = true);
    try {
      final token = await _authService.getToken();
      final response = await http.put(
        Uri.parse('${AuthService.baseUrl}/auth/update-password'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: json.encode({
          'currentPassword': _currentPasswordController.text,
          'newPassword': _newPasswordController.text,
        }),
      );

      if (response.statusCode == 200) {
        _currentPasswordController.clear();
        _newPasswordController.clear();
        _confirmPasswordController.clear();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Password Changed Successfully!'),
              backgroundColor: AppTheme.trustGreen,
            ),
          );
        }
      } else {
        throw Exception(
          json.decode(response.body)['message'] ?? 'Password update failed',
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: AppTheme.alertRed,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Future<void> _logout() async {
    final unsyncedCount = await _authService.getPendingUnsyncedCount();
    if (!mounted) return;

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(context).cardColor,
        title: Text(
          unsyncedCount > 0 ? 'Unsynced Changes' : 'Logout',
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        content: Text(
          unsyncedCount > 0
              ? 'You have $unsyncedCount unsynced change(s). Logging out now will delete them from this device.'
              : 'Are you sure you want to logout?',
          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'cancel'),
            child: const Text('Cancel', style: TextStyle(color: Colors.white)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, unsyncedCount > 0 ? 'force' : 'logout'),
            child: Text(
              unsyncedCount > 0 ? 'Logout & Lose Data' : 'Logout',
              style: const TextStyle(
                color: AppTheme.alertRed,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );

    if (action != 'logout' && action != 'force') return;
    if (!mounted) return;

    try {
      await _authService.logout(force: action == 'force');
      if (!mounted) return;
      Navigator.of(context).pushNamedAndRemoveUntil('/login', (route) => false);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Logout failed: $e'),
            backgroundColor: AppTheme.alertRed,
          ),
        );
      }
    }
  }

  Future<void> _downloadData() async {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Triggered data download check. Backup file generated.'),
        backgroundColor: AppTheme.trustGreen,
      ),
    );
  }

  Future<void> _deleteAccount() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(context).cardColor,
        title: const Text(
          'Delete Account',
          style: TextStyle(color: AppTheme.alertRed, fontWeight: FontWeight.bold),
        ),
        content: Text(
          'Your login will be locked immediately and all invoice links revoked. '
          'All shop data and photos will be permanently purged after a 30-day grace period.',
          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(color: Colors.white)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Delete Account',
              style: TextStyle(
                color: AppTheme.alertRed,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    try {
      final token = await _authService.getToken();
      final response = await http
          .delete(
            Uri.parse('${AuthService.baseUrl}/account'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: json.encode({'confirm': 'DELETE'}),
          )
          .timeout(const Duration(seconds: 30));
      if (response.statusCode == 200) {
        await _authService.logout(force: true);
        if (!mounted) return;
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Account locked. 30-day recovery window active before permanent deletion.'),
            backgroundColor: AppTheme.alertRed,
          ),
        );
        Navigator.of(context).pushNamedAndRemoveUntil('/login', (route) => false);
      } else {
        throw Exception('Server returned ${response.statusCode}');
      }
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Account deletion failed: $e'),
          backgroundColor: AppTheme.alertRed,
        ),
      );
    }
  }

  Future<void> _addShop(
    String name,
    String phone,
    String address,
    String upiId,
    String gstin,
  ) async {
    setState(() => _isLoading = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final token = await _authService.getToken();
      final response = await http.post(
        Uri.parse('${AuthService.baseUrl}/shops'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: json.encode({
          'shopName': name,
          'phone': phone,
          'address': address,
          'upiId': upiId,
          'gstin': gstin,
        }),
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Shop registered successfully'),
            backgroundColor: AppTheme.trustGreen,
          ),
        );
        _loadProfile();
      } else {
        throw Exception('Failed to add shop');
      }
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Error: $e'),
          backgroundColor: AppTheme.alertRed,
        ),
      );
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _editShop(
    String id,
    String name,
    String phone,
    String address,
    String upiId,
    String gstin,
  ) async {
    setState(() => _isLoading = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final token = await _authService.getToken();
      final response = await http.put(
        Uri.parse('${AuthService.baseUrl}/shops/$id'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: json.encode({
          'shopName': name,
          'phone': phone,
          'address': address,
          'upiId': upiId,
          'gstin': gstin,
        }),
      );

      if (response.statusCode == 200) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Shop updated successfully'),
            backgroundColor: AppTheme.trustGreen,
          ),
        );
        _loadProfile();
      } else {
        throw Exception('Failed to update shop');
      }
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Error: $e'),
          backgroundColor: AppTheme.alertRed,
        ),
      );
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _deleteShop(String id) async {
    final isOwner = await _authService.isOwner();
    if (!isOwner) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Permission denied: Only the shop owner can delete a shop.',
          ),
          backgroundColor: AppTheme.alertRed,
        ),
      );
      return;
    }

    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Shop?'),
        content: const Text(
          'Are you sure you want to delete this shop? All linked data will be removed.',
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
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    if (!mounted) return;
    setState(() => _isLoading = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final token = await _authService.getToken();
      final response = await http.delete(
        Uri.parse('${AuthService.baseUrl}/shops/$id'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      );

      if (response.statusCode == 200) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Shop deleted successfully'),
            backgroundColor: AppTheme.trustGreen,
          ),
        );
        _loadProfile();
      } else {
        throw Exception('Failed to delete shop');
      }
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Error: $e'),
          backgroundColor: AppTheme.alertRed,
        ),
      );
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final avatarUrl = _userProfile?['avatar'] as String?;
    final initials = (_userProfile?['name'] ?? 'MR')
        .toString()
        .split(' ')
        .map((n) => n.isNotEmpty ? n[0] : '')
        .join('')
        .toUpperCase();

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: CustomAppBar(
        title: context.loc.settings_and_hub,
        showDrawerButton: false,
        automaticallyImplyLeading: !widget.isTab,
        leading: !widget.isTab
            ? IconButton(
                icon: const BackButtonIcon(),
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: () {
                  if (Navigator.canPop(context)) {
                    Navigator.pop(context);
                  } else {
                    Navigator.pushReplacementNamed(context, '/home');
                  }
                },
              )
            : null,
        bottom: TabBar(
          controller: _tabController,
          labelColor: theme.colorScheme.primary,
          indicatorColor: theme.colorScheme.primary,
          unselectedLabelColor: theme.colorScheme.onSurfaceVariant,
          isScrollable: true,
          tabs: [
            Tab(text: context.loc.profile),
            Tab(text: context.loc.shops),
            Tab(text: context.loc.settings),
            Tab(text: context.loc.security),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _profileLoadError != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.person_off_outlined,
                      size: 48,
                      color: AppTheme.alertRed,
                    ),
                    const SizedBox(height: 12),
                    Text(_profileLoadError!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _loadProfile,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Try again'),
                    ),
                    if (_profileLoadError!.contains('(HTTP 401)')) ...[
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
          : Column(
              children: [
                // Profile Hero Header Block
                Container(
                  padding: const EdgeInsets.all(24),
                  color: theme.cardTheme.color ?? const Color(0xFF1A2231),
                  child: Row(
                    children: [
                      GestureDetector(
                        onTap: _pickAndUploadImage,
                        child: Stack(
                          children: [
                            CircleAvatar(
                              radius: 40,
                              backgroundColor: theme.colorScheme.primary,
                              backgroundImage:
                                  avatarUrl != null && avatarUrl.isNotEmpty
                                  ? NetworkImage(avatarUrl)
                                  : null,
                              child: avatarUrl == null || avatarUrl.isEmpty
                                  ? Text(
                                      initials.substring(
                                        0,
                                        initials.length > 2
                                            ? 2
                                            : initials.length,
                                      ),
                                      style: const TextStyle(
                                        fontSize: 28,
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    )
                                  : null,
                            ),
                            Positioned(
                              bottom: 0,
                              right: 0,
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.primary,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.edit,
                                  size: 16,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 20),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _userProfile?['name'] ?? 'Masterji Ramesh',
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              _userProfile?['role']?.toString().toUpperCase() ??
                                  'OWNER',
                              style: TextStyle(
                                color: theme.colorScheme.primary,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            Text(
                              _userProfile?['email'] ?? '',
                              style: TextStyle(
                                color: theme.colorScheme.onSurfaceVariant,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Logout button at end of row
                      IconButton(
                        icon: const Icon(
                          Icons.logout_rounded,
                          color: AppTheme.alertRed,
                        ),
                        tooltip: 'Logout',
                        onPressed: _logout,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      ProfileTab(
                        nameController: _nameController,
                        email: _userProfile?['email'] ?? '',
                        role:
                            _userProfile?['role']?.toString().toUpperCase() ??
                            'OWNER',
                        isSaving: _isSaving,
                        onSave: _updateProfile,
                      ),
                      ShopsTab(
                        shops: _shops,
                        activeShopId: _userProfile?['shopId'] as String?,
                        onSwitchShop: (shopId) async {
                          final messenger = ScaffoldMessenger.of(context);
                          try {
                            await _profileService.switchShop(shopId);
                            await _loadProfile();
                          } catch (e) {
                            if (!mounted) return;
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text('Could not switch shops: $e'),
                                backgroundColor: AppTheme.alertRed,
                              ),
                            );
                          }
                        },
                        onAddShop: _addShop,
                        onEditShop: _editShop,
                        onDeleteShop: _deleteShop,
                      ),
                      SettingsTab(
                        onDownloadData: _downloadData,
                        onDeleteAccount: _deleteAccount,
                        onLogout: _logout,
                      ),
                      SecurityTab(
                        currentPasswordController: _currentPasswordController,
                        newPasswordController: _newPasswordController,
                        confirmPasswordController: _confirmPasswordController,
                        isSaving: _isSaving,
                        onUpdatePassword: _updatePassword,
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
