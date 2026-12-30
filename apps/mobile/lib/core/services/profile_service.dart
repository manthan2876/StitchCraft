import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:developer' as developer;
import 'package:stitchcraft/core/services/auth_service.dart';

class ProfileService {
  final _authService = AuthService();

  // Fetch complete profile with signed avatar URL
  Future<Map<String, dynamic>> fetchProfile() async {
    try {
      final token = await _authService.getToken();
      if (token == null) {
        throw StateError('No saved sign-in token is available.');
      }

      final profileResponse = await http
          .get(
            Uri.parse('${AuthService.baseUrl}/me'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 30));

      if (profileResponse.statusCode != 200) {
        throw Exception(
          'Profile request failed (HTTP ${profileResponse.statusCode}).',
        );
      }

      final payload = json.decode(profileResponse.body) as Map<String, dynamic>;
      final inner = payload['data'] is Map<String, dynamic>
          ? payload['data'] as Map<String, dynamic>
          : payload;
      final profile = inner['profile'] is Map<String, dynamic>
          ? inner['profile'] as Map<String, dynamic>
          : <String, dynamic>{};
      final shop = inner['shop'] is Map<String, dynamic>
          ? inner['shop'] as Map<String, dynamic>
          : <String, dynamic>{};
      final data = <String, dynamic>{
        ...profile,
        if (profile['display_name'] != null) 'name': profile['display_name'],
        'role': profile['role'] ?? 'owner',
        if (shop['id'] != null) 'shopId': shop['id'],
        if (shop['name'] != null) 'shopName': shop['name'],
        if (shop['phone'] != null) 'phone': shop['phone'],
        if (shop['address'] != null) 'address': shop['address'],
        'shop': shop,
        'profile': profile,
      };
      final avatarPath = data['avatar'] as String?;

      // If the stored value is already a full https URL, use it directly
      if (avatarPath != null && avatarPath.startsWith('http')) {
        return data; // already a usable URL, no need to sign
      }

      // Only try to get a signed URL if there's a real uploaded photo
      // (not null, empty, or the default placeholder 'profile.png')
      final isDefaultAvatar =
          avatarPath == null ||
          avatarPath.isEmpty ||
          avatarPath == 'profile.png';

      if (!isDefaultAvatar) {
        try {
          final encodedPath = Uri.encodeQueryComponent(avatarPath);
          final viewUrlResponse = await http
              .get(
                Uri.parse(
                  '${AuthService.baseUrl}/upload/view-url?bucket=profile-images&path=$encodedPath',
                ),
                headers: {
                  'Content-Type': 'application/json',
                  'Authorization': 'Bearer $token',
                },
              )
              .timeout(const Duration(seconds: 30));
          if (viewUrlResponse.statusCode == 200) {
            final viewData = json.decode(viewUrlResponse.body);
            final signedUrl = viewData['signedUrl'] as String?;
            // Only use if we got a valid https URL back
            if (signedUrl != null && signedUrl.startsWith('http')) {
              data['avatar'] = signedUrl;
            } else {
              data['avatar'] = null;
            }
          } else {
            developer.log(
              'Avatar signing failed (${viewUrlResponse.statusCode}).',
              name: 'ProfileService',
            );
            data['avatar'] = null;
          }
        } catch (e, stackTrace) {
          developer.log(
            'Error loading avatar view URL',
            name: 'ProfileService',
            error: e,
            stackTrace: stackTrace,
          );
          data['avatar'] = null;
        }
      } else {
        // No real avatar uploaded yet - clear so UI shows initials
        data['avatar'] = null;
      }
      return data;
    } catch (e) {
      developer.log('Error fetching profile', name: 'ProfileService', error: e);
      rethrow;
    }
  }

  // Upload photo to Supabase storage bucket via signed upload URL
  Future<String?> uploadProfilePhoto(List<int> bytes, String fileName) async {
    try {
      final token = await _authService.getToken();
      if (token == null) return null;

      if (bytes.isEmpty || bytes.length > 10 * 1024 * 1024) {
        throw Exception('Profile photo size must be between 1 byte and 10MB');
      }

      // 1. Get signed upload URL from backend
      final urlResponse = await http.post(
        Uri.parse('${AuthService.baseUrl}/uploads'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: json.encode({
          'bucketName': 'profile-images',
          'fileName': fileName,
          'mimeType': 'image/jpeg',
          'fileSize': bytes.length,
        }),
      );

      if (urlResponse.statusCode != 200 && urlResponse.statusCode != 201) {
        throw Exception("Failed to get upload URL: ${urlResponse.body}");
      }

      final urlData = json.decode(urlResponse.body);
      final signedUrl = urlData['signedUrl'] as String?;
      if (signedUrl == null) {
        throw Exception(
          "Signed URL not found in response: ${urlResponse.body}",
        );
      }

      // 2. Put bytes directly to Supabase storage (no auth header needed)
      final uploadResponse = await http.put(
        Uri.parse(signedUrl),
        headers: {'Content-Type': 'image/jpeg'},
        body: bytes,
      );

      if (uploadResponse.statusCode == 200 ||
          uploadResponse.statusCode == 201) {
        return fileName;
      } else {
        throw Exception("Supabase upload failed: ${uploadResponse.body}");
      }
    } catch (e) {
      developer.log("Upload photo error: $e", name: 'ProfileService');
      rethrow;
    }
  }

  // Update profile details
  Future<Map<String, dynamic>?> updateProfile({
    String? name,
    String? avatar,
  }) async {
    try {
      final token = await _authService.getToken();
      if (token == null) return null;

      final bodyMap = <String, dynamic>{};
      if (name != null) bodyMap['name'] = name;
      if (avatar != null) bodyMap['avatar'] = avatar;

      final response = await http.patch(
        Uri.parse('${AuthService.baseUrl}/me'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: json.encode(bodyMap),
      );

      if (response.statusCode == 200) {
        final payload = json.decode(response.body) as Map<String, dynamic>;
        return payload['data'] is Map<String, dynamic>
            ? payload['data'] as Map<String, dynamic>
            : payload;
      } else {
        final errBody = json.decode(response.body);
        throw Exception(
          errBody['error']?['message'] ?? errBody['message'] ?? 'Update failed',
        );
      }
    } catch (e) {
      developer.log("Update profile error: $e", name: 'ProfileService');
      rethrow;
    }
  }

  // Fetch shops
  Future<List<dynamic>> fetchShops() async {
    try {
      final token = await _authService.getToken();
      if (token == null) {
        throw StateError('No saved sign-in token is available.');
      }

      final response = await http
          .get(
            Uri.parse('${AuthService.baseUrl}/me'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 30));

      if (response.statusCode != 200) {
        throw Exception('Shops request failed (HTTP ${response.statusCode}).');
      }
      final payload = json.decode(response.body) as Map<String, dynamic>;
      final inner = payload['data'] is Map<String, dynamic>
          ? payload['data'] as Map<String, dynamic>
          : payload;
      final shop = inner['shop'];
      if (shop is Map<String, dynamic> && shop.isNotEmpty) {
        return [shop];
      }
      return [];
    } catch (e) {
      developer.log('Error fetching shops', name: 'ProfileService', error: e);
      rethrow;
    }
  }

  // Switch shop (v1 is single-owner shop; refreshes active shop metadata from /me)
  Future<Map<String, dynamic>> switchShop(String shopId) async {
    try {
      final token = await _authService.getToken();
      if (token == null) {
        throw StateError('No saved sign-in token is available.');
      }

      final response = await http
          .get(
            Uri.parse('${AuthService.baseUrl}/me'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 30));

      if (response.statusCode != 200) {
        throw Exception('Shop refresh failed (HTTP ${response.statusCode}).');
      }
      final payload = json.decode(response.body) as Map<String, dynamic>;
      final inner = payload['data'] is Map<String, dynamic>
          ? payload['data'] as Map<String, dynamic>
          : payload;
      final shop = inner['shop'] is Map<String, dynamic>
          ? inner['shop'] as Map<String, dynamic>
          : <String, dynamic>{};
      final prefs = await SharedPreferences.getInstance();
      final activeShopId = shop['id']?.toString();
      if (activeShopId != null && activeShopId.isNotEmpty) {
        await prefs.setString('shopId', activeShopId);
      }
      final shopName = shop['name']?.toString();
      if (shopName != null && shopName.isNotEmpty) {
        await prefs.setString('shopName', shopName);
      }
      return shop;
    } catch (e, stackTrace) {
      developer.log(
        'Switch shop failed',
        name: 'ProfileService',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }
}
