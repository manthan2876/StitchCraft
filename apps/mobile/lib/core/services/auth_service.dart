import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'dart:developer' as developer;
import 'package:stitchcraft/core/models/user_model.dart';
import 'package:stitchcraft/core/services/database_service.dart';
import 'package:stitchcraft/core/services/local_db_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide User;
import 'package:stitchcraft/core/config/api_config.dart';

class AuthService {
  final DatabaseService _dbService = DatabaseService();

  static const _secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );
  static const String _tokenKey = 'auth_token';
  static const String _supabaseUserIdKey = 'supabase_user_id';

  static String get baseUrl => ApiConfig.baseUrl;

  // Sign Up via Supabase Auth and provision the application profile
  Future<Map<String, dynamic>?> signUp(
    String email,
    String password,
    String name, {
    String? shopName,
    String? phone,
  }) async {
    try {
      if (email.isEmpty || password.isEmpty) {
        throw Exception('Email and password cannot be empty');
      }

      // 1. Sign up with Supabase Auth
      final sbResponse = await Supabase.instance.client.auth.signUp(
        email: email,
        password: password,
        emailRedirectTo: 'io.supabase.stitchcraft://login-callback/',
        data: {
          'name': name,
          if (shopName != null && shopName.isNotEmpty) 'shopName': shopName,
          if (phone != null && phone.isNotEmpty) 'phone': phone,
        },
      );

      final String? token = sbResponse.session?.accessToken;
      if (token == null) {
        return {
          'requiresVerification': true,
          'message':
              'Account created! Please check your email to verify your account before logging in.',
        };
      }

      // 2. Provision the user profile and default shop through /v1/me/bootstrap
      final response = await http.post(
        Uri.parse('$baseUrl/me/bootstrap'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: json.encode({
          'shopName': shopName ?? name,
          'language': 'gu',
          'phone': phone ?? '',
        }),
      );

      final data = json.decode(response.body);

      if (response.statusCode == 201 || response.statusCode == 200) {
        final profile = data['data']?['profile'] ?? {};
        final shop = data['data']?['shop'] ?? {};
        // Save local user copy
        final newUser = User(
          id: profile['id'] ?? sbResponse.user?.id ?? '',
          name: profile['display_name'] ?? name,
          phone: profile['display_name'] ?? name,
          role: UserRole.fromString('owner'),
          updatedAt: DateTime.now(),
        );
        await _dbService.addUser(newUser);

        // Save session token in hardware-backed secure storage
        await _secureStorage.write(key: _tokenKey, value: token);

        final prefs = await SharedPreferences.getInstance();
        await prefs.remove('token'); // Clear from plaintext storage
        await prefs.setString('userId', newUser.id);
        final supabaseUserId = sbResponse.user?.id;
        if (supabaseUserId != null) {
          await prefs.setString(_supabaseUserIdKey, supabaseUserId);
        }
        await prefs.setString('userName', newUser.name);
        await prefs.setString('userRole', 'owner');
        if (shop['id'] != null) {
          await prefs.setString('shopId', shop['id']);
        }
        await prefs.setBool('isLoggedIn', true);

        return data;
      } else {
        throw Exception(data['error']?['message'] ?? 'Sign Up Failed');
      }
    } catch (e) {
      developer.log('Sign Up Error: $e', name: 'AuthService');
      rethrow;
    }
  }

  // Verify email using 6-digit OTP code or confirmation token received in Gmail
  Future<Map<String, dynamic>?> verifyEmailOtp(
    String email,
    String token,
  ) async {
    try {
      final cleanEmail = email.trim().toLowerCase();
      final cleanToken = token.trim();
      if (cleanEmail.isEmpty || cleanToken.isEmpty) {
        throw Exception('Email and verification code are required');
      }

      AuthResponse? authResp;
      // 1. Try Supabase verification directly
      try {
        if (cleanToken.length <= 8 && int.tryParse(cleanToken) != null) {
          authResp = await Supabase.instance.client.auth.verifyOTP(
            email: cleanEmail,
            token: cleanToken,
            type: OtpType.signup,
          );
        } else {
          String tokenHash = cleanToken;
          if (cleanToken.contains('token=') || cleanToken.contains('token_hash=')) {
            final uri = Uri.tryParse(cleanToken);
            tokenHash = uri?.queryParameters['token_hash'] ??
                uri?.queryParameters['token'] ??
                cleanToken;
          }
          authResp = await Supabase.instance.client.auth.verifyOTP(
            tokenHash: tokenHash,
            type: OtpType.signup,
          );
        }
      } catch (sbErr) {
        developer.log(
          'Direct Supabase verify note: $sbErr',
          name: 'AuthService',
        );
      }

      // 2. Provision the user profile and default shop through /v1/me/bootstrap
      final sessionToken = authResp?.session?.accessToken;
      if (sessionToken == null || sessionToken.isEmpty) {
        throw Exception('No session after email verification');
      }

      final shopName = cleanEmail.split('@').first;
      final bootstrapResponse = await http.post(
        Uri.parse('$baseUrl/me/bootstrap'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $sessionToken',
        },
        body: json.encode({
          'shopName': shopName,
          'language': 'gu',
        }),
      );

      final bdata = json.decode(bootstrapResponse.body);

      if (bootstrapResponse.statusCode == 200 || bootstrapResponse.statusCode == 201) {
        final profile = bdata['data']?['profile'] ?? {};
        final shop = bdata['data']?['shop'] ?? {};
        await _secureStorage.write(key: _tokenKey, value: sessionToken);

        final newUser = User(
          id: profile['id'] ?? authResp?.user?.id ?? '',
          name: profile['display_name'] ?? shopName,
          phone: profile['display_name'] ?? shopName,
          role: UserRole.fromString('owner'),
          updatedAt: DateTime.now(),
        );
        await _dbService.addUser(newUser);

        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('isLoggedIn', true);
        await prefs.remove('token');
        if (newUser.id.isNotEmpty) await prefs.setString('userId', newUser.id);
        final supabaseUserId = authResp?.user?.id;
        if (supabaseUserId != null) {
          await prefs.setString(_supabaseUserIdKey, supabaseUserId);
        }
        if (newUser.name.isNotEmpty) await prefs.setString('userName', newUser.name);
        await prefs.setString('userRole', 'owner');
        if (shop['id'] != null) {
          await prefs.setString('shopId', shop['id']);
        }

        return bdata;
      } else {
        if (authResp?.session != null) {
          final token = authResp!.session!.accessToken;
          await _secureStorage.write(key: _tokenKey, value: token);
          final prefs = await SharedPreferences.getInstance();
          await prefs.setBool('isLoggedIn', true);
          return {'verified': true, 'token': token};
        }
        throw Exception(bdata['error']?['message'] ?? 'Email verification failed');
      }
    } catch (e) {
      developer.log('Verify Email Error: $e', name: 'AuthService');
      rethrow;
    }
  }

  // Resend verification email via Gmail SMTP
  Future<void> resendVerificationEmail(String email) async {
    final cleanEmail = email.trim().toLowerCase();
    if (cleanEmail.isEmpty) {
      throw Exception('Please enter your email address');
    }

    try {
      await Supabase.instance.client.auth.resend(
        type: OtpType.signup,
        email: cleanEmail,
        emailRedirectTo: 'io.supabase.stitchcraft://login-callback/',
      );
    } catch (e) {
      developer.log('Supabase direct resend note: $e', name: 'AuthService');
      // Fallback: request via backend resend endpoint
      final res = await http.post(
        Uri.parse('$baseUrl/auth/resend-verification'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({'email': cleanEmail}),
      );
      if (res.statusCode != 200) {
        final body = json.decode(res.body);
        throw Exception(
          body['message'] ?? 'Failed to resend verification email',
        );
      }
    }
  }

  // Login via Supabase Auth and sync profile details from the API
  Future<Map<String, dynamic>?> login(String email, String password) async {
    try {
      if (email.isEmpty || password.isEmpty) {
        throw Exception('Email and password cannot be empty');
      }

      final cleanEmail = email.trim().toLowerCase();
      final authResponse = await Supabase.instance.client.auth
          .signInWithPassword(email: cleanEmail, password: password);
      final accessToken = authResponse.session?.accessToken;
      if (accessToken == null || accessToken.isEmpty) {
        throw StateError('Sign-in did not return an active session.');
      }

      // The API provisions/loads the app profile; the SDK session retains the
      // Load the app profile and shop via /v1/me
      final response = await http.get(
        Uri.parse('$baseUrl/me'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $accessToken',
        },
      );

      final data = json.decode(response.body);

      if (response.statusCode == 200) {
        final profile = data['data']?['profile'] ?? {};
        final shop = data['data']?['shop'] ?? {};
        final String userId = profile['id'] ?? authResponse.user?.id ?? '';
        final String userName = profile['display_name'] ?? '';
        final String userEmail = cleanEmail;
        final String role = 'owner';
        final String? shopId = shop['id'];

        // Save local user copy
        final newUser = User(
          id: userId,
          name: userName,
          phone: userEmail,
          role: UserRole.fromString(role),
          updatedAt: DateTime.now(),
        );
        await _dbService.addUser(newUser);

        // Save session token in hardware-backed secure storage
        await _secureStorage.write(key: _tokenKey, value: accessToken);

        final prefs = await SharedPreferences.getInstance();
        final String? previousShopId = prefs.getString('shopId');
        if (shopId != null &&
            previousShopId != null &&
            previousShopId != shopId) {
          await _dbService.clearAllData();
        }

        await prefs.setBool('isLoggedIn', true);
        await prefs.remove('token'); // Clear from plaintext storage
        await prefs.setString('userId', userId);
        final supabaseUserId = authResponse.user?.id;
        if (supabaseUserId != null) {
          await prefs.setString(_supabaseUserIdKey, supabaseUserId);
        }
        await prefs.setString('userName', userName);
        await prefs.setString('userRole', role);
        final String? avatar = profile['avatar'] as String?;
        if (avatar != null && avatar.isNotEmpty) {
          await prefs.setString('userAvatar', avatar);
        } else {
          await prefs.remove('userAvatar');
        }
        if (shopId != null) {
          await prefs.setString('shopId', shopId);
        }

        return data;
      } else {
        throw Exception(data['error']?['message'] ?? 'Invalid email or password');
      }
    } catch (e) {
      developer.log('Login Error: $e', name: 'AuthService');
      rethrow;
    }
  }

  /// Returns the count of pending/failed/conflict mutations in the local outbox.
  Future<int> getPendingUnsyncedCount() async {
    try {
      final db = await LocalDatabaseService().database;
      if (db == null) return 0;
      final rows = await db.rawQuery(
        "SELECT COUNT(*) AS cnt FROM mutation_outbox WHERE status IN ('pending', 'failed', 'conflict')",
      );
      return (rows.first['cnt'] as num?)?.toInt() ?? 0;
    } catch (_) {
      return 0;
    }
  }

  // Logout cleanly from both Supabase Auth and Local Session
  Future<void> logout({bool force = false}) async {
    try {
      if (!force) {
        final unsynced = await getPendingUnsyncedCount();
        if (unsynced > 0) {
          throw Exception('UNSYNCED_CHANGES:$unsynced');
        }
      }

      await Supabase.instance.client.auth.signOut();
      await _secureStorage.delete(key: _tokenKey);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('isLoggedIn', false);
      await prefs.remove('token');
      await prefs.remove('userId');
      await prefs.remove(_supabaseUserIdKey);
      await prefs.remove('userName');
      await prefs.remove('userRole');
      await prefs.remove('userAvatar');
      await prefs.remove('shopId');
      await prefs.remove('shopName');
      await prefs.remove('shopPhone');
      await prefs.remove('shopAddress');
      await prefs.remove('shopUpi');
      await prefs.remove('shopUpiId');
      await prefs.remove('shopGstin');
      await prefs.remove('cached_notifications');
      await prefs.remove('alerted_notification_ids');
      await prefs.remove('sync_last_seq_v2');
      await prefs.remove('lastSyncTime');

      // Clear local database so no tailor's data leaks to another tailor on this device
      await _dbService.clearAllData();
    } catch (e) {
      developer.log('Logout Error: $e', name: 'AuthService');
      rethrow;
    }
  }

  // Send Password Reset Email via Supabase Auth
  Future<void> sendPasswordResetEmail(String email) async {
    try {
      final cleanEmail = email.trim().toLowerCase();
      if (cleanEmail.isEmpty) {
        throw Exception('Please enter your email address');
      }

      await Supabase.instance.client.auth.resetPasswordForEmail(cleanEmail);
    } catch (e) {
      developer.log('Password Reset Error: $e', name: 'AuthService');
      rethrow;
    }
  }

  // Get Current User ID
  Future<String?> getUserId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('userId');
  }

  // Get Current User Model
  Future<User?> getCurrentUser() async {
    try {
      final userId = await getUserId();
      if (userId == null) return null;
      return await _dbService.getUser(userId);
    } catch (_) {
      return null;
    }
  }

  // Get Current User Role
  Future<String> getUserRole() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('userRole') ?? 'staff';
  }

  Future<UserRole> getUserRoleEnum() async {
    final roleStr = await getUserRole();
    return UserRole.fromString(roleStr);
  }

  Future<bool> isOwner() async => (await getUserRoleEnum()).isOwner;
  Future<bool> isManager() async => (await getUserRoleEnum()).isManager;
  Future<bool> isStaff() async => (await getUserRoleEnum()).isStaff;
  Future<bool> isKarigar() async => (await getUserRoleEnum()).isKarigar;
  Future<bool> canManageShop() async => (await getUserRoleEnum()).canManageShop;
  Future<bool> canDeleteShop() async => (await getUserRoleEnum()).canDeleteShop;
  Future<bool> canManageStaff() async =>
      (await getUserRoleEnum()).canManageStaff;
  Future<bool> canDeleteOrders() async =>
      (await getUserRoleEnum()).canDeleteOrders;
  Future<bool> canViewFinancials() async =>
      (await getUserRoleEnum()).canViewFinancials;

  // Refresh the matching Supabase session before falling back to the API token.
  Future<String?> getToken() async {
    final prefs = await SharedPreferences.getInstance();
    var secureToken = await _secureStorage.read(key: _tokenKey);
    final legacyToken = prefs.getString('token');
    if ((secureToken == null || secureToken.isEmpty) &&
        legacyToken != null &&
        legacyToken.isNotEmpty) {
      await _secureStorage.write(key: _tokenKey, value: legacyToken);
      await prefs.remove('token');
      secureToken = legacyToken;
    }

    try {
      final session = Supabase.instance.client.auth.currentSession;
      final supabaseUserId = prefs.getString(_supabaseUserIdKey);
      final isMatchingSession =
          session != null &&
          (supabaseUserId != null
              ? session.user.id == supabaseUserId
              : secureToken != null && session.accessToken == secureToken);
      if (session != null && isMatchingSession) {
        if (session.isExpired) {
          final refreshTok = session.refreshToken;
          if (refreshTok != null && refreshTok.isNotEmpty) {
            developer.log(
              'Supabase token expired. Refreshing session...',
              name: 'AuthService',
            );
            final response = await Supabase.instance.client.auth.refreshSession();
            final newToken = response.session?.accessToken;
            if (newToken != null && newToken.isNotEmpty) {
              await _secureStorage.write(key: _tokenKey, value: newToken);
              return newToken;
            }
          }
        } else {
          final token = session.accessToken;
          if (token.isNotEmpty) {
            if (token != secureToken) {
              await _secureStorage.write(key: _tokenKey, value: token);
            }
            return token;
          }
        }
      }
    } catch (e) {
      developer.log(
        'Supabase token check/refresh note: $e',
        name: 'AuthService',
      );
    }

    return secureToken;
  }

  // Force refresh active session token
  Future<String?> refreshToken() async {
    try {
      final session = Supabase.instance.client.auth.currentSession;
      final refreshTok = session?.refreshToken;
      if (refreshTok == null || refreshTok.isEmpty) {
        return null;
      }
      final response = await Supabase.instance.client.auth.refreshSession();
      final newToken = response.session?.accessToken;
      if (newToken != null && newToken.isNotEmpty) {
        await _secureStorage.write(key: _tokenKey, value: newToken);
        return newToken;
      }
    } catch (e) {
      developer.log('Forced token refresh note: $e', name: 'AuthService');
    }
    return null;
  }

  // Get Current User Data
  Future<Map<String, dynamic>?> getCurrentUserData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString('userId');
      if (userId == null) return null;

      final localUser = await _dbService.getUser(userId);
      if (localUser == null) return null;

      return {
        'email': localUser.phone, // Phone acts as email in user model mapping
        'shopName': localUser.name,
        'phone': localUser.phone,
        'role': localUser.role.toString().split('.').last,
      };
    } catch (e) {
      developer.log('Get User Data Error: $e', name: 'AuthService');
      return null;
    }
  }
}
