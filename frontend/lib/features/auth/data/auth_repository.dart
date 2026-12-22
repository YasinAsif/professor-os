/// ProfessorOS – Auth repository (API calls for authentication).

import 'package:dio/dio.dart';
import '../../../core/network/api_constants.dart';
import '../../../core/network/dio_client.dart';

class AuthRepository {
  final Dio _dio;

  AuthRepository({Dio? dio}) : _dio = dio ?? DioClient.instance;

  Future<Map<String, dynamic>> login(String email, String password) async {
    final response = await _dio.post(ApiConstants.login, data: {
      'email': email,
      'password': password,
    });
    final data = response.data as Map<String, dynamic>;
    await DioClient.saveTokens(data['access_token'], data['refresh_token']);
    return data;
  }

  Future<Map<String, dynamic>> register(
      String email, String fullName, String password, String role) async {
    final res = await _dio.post(ApiConstants.register, data: {
      'email': email,
      'full_name': fullName,
      'password': password,
      'role': role,
    });
    final map = res.data as Map<String, dynamic>? ?? {};
    return {
      'token': map['verification_token'] as String?,
      'approval_required': map['approval_required'] == true,
      'message': map['message'] as String?,
    };
  }

  Future<void> verifyEmail(String token) async {
    await _dio.get(ApiConstants.verifyEmail, queryParameters: {'token': token});
  }

  Future<void> resendVerification(String email) async {
    await _dio.post(ApiConstants.resendVerification, data: {'email': email});
  }

  Future<void> forgotPassword(String email) async {
    await _dio.post(ApiConstants.forgotPassword, data: {'email': email});
  }

  Future<void> resetPassword(String token, String newPassword) async {
    await _dio.post(ApiConstants.resetPassword, data: {
      'token': token,
      'new_password': newPassword,
    });
  }

  Future<Map<String, dynamic>> getMe() async {
    final response = await _dio.get(ApiConstants.me);
    return response.data as Map<String, dynamic>;
  }

  Future<void> updateProfile(String fullName) async {
    await _dio.put(ApiConstants.me, data: {'full_name': fullName});
  }

  Future<void> changePassword(String oldPassword, String newPassword) async {
    await _dio.put(ApiConstants.changePassword, data: {
      'old_password': oldPassword,
      'new_password': newPassword,
    });
  }

  Future<void> signOutAll() async {
    try {
      await _dio.delete(ApiConstants.signOutAll);
    } catch (_) {
      // Best-effort revocation; local tokens must always be cleared.
    } finally {
      await DioClient.clearTokens();
      // Signing out everywhere revokes the biometric token as well.
      await DioClient.clearBiometricCreds();
    }
  }

  Future<void> logout() async {
    try {
      // Revoke this device's refresh token too, unless it is kept for
      // biometric sign-in (it then stays behind the device's fingerprint).
      final refresh = await DioClient.getRefreshToken();
      final biometric = await DioClient.getBiometricCreds();
      final keepForBiometric =
          refresh != null && biometric?['refresh_token'] == refresh;
      await _dio.post(
        ApiConstants.logout,
        data: keepForBiometric ? null : {'refresh_token': refresh},
      );
    } catch (_) {
      // Do not fail local logout when offline or when access token is expired.
    } finally {
      await DioClient.clearTokens();
    }
  }
}
