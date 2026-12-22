import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'api_constants.dart';

const _storage = FlutterSecureStorage();

class DioClient {
  static Dio? _instance;
  static final _RefreshLock _refreshLock = _RefreshLock();
  static void Function()? onSessionExpired;

  static Dio get instance {
    _instance ??= _createDio();
    return _instance!;
  }

  static Dio _createDio() {
    final dio = Dio(BaseOptions(
      baseUrl: ApiConstants.baseUrl,
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 30),
      headers: {'Content-Type': 'application/json'},
    ));

    dio.interceptors.add(_AuthInterceptor(dio));
    return dio;
  }

  /// Store tokens after login.
  static Future<void> saveTokens(String access, String refresh) async {
    await _storage.write(key: 'access_token', value: access);
    await _storage.write(key: 'refresh_token', value: refresh);
  }

  /// Clear tokens on logout.
  static Future<void> clearTokens() async {
    await _storage.delete(key: 'access_token');
    await _storage.delete(key: 'refresh_token');
    await _storage.delete(key: 'biometric_password'); // Permanently remove legacy password
  }

  /// Store biometric credentials for local_auth login using refresh token (never plaintext password).
  static Future<void> saveBiometricRefreshToken(String email, String refreshToken) async {
    await _storage.write(key: 'biometric_email', value: email);
    await _storage.write(key: 'biometric_refresh_token', value: refreshToken);
    await _storage.delete(key: 'biometric_password');
  }

  /// Forget biometric sign-in on this device.
  static Future<void> clearBiometricCreds() async {
    await _storage.delete(key: 'biometric_email');
    await _storage.delete(key: 'biometric_refresh_token');
  }

  /// Check if biometric credentials exist.
  static Future<Map<String, String>?> getBiometricCreds() async {
    await _storage.delete(key: 'biometric_password');
    final email = await _storage.read(key: 'biometric_email');
    final refreshToken = await _storage.read(key: 'biometric_refresh_token');
    if (email != null &&
        refreshToken != null &&
        email.isNotEmpty &&
        refreshToken.isNotEmpty) {
      return {'email': email, 'refresh_token': refreshToken};
    }
    return null;
  }

  /// Check if user has a stored token.
  static Future<bool> hasToken() async {
    final token = await _storage.read(key: 'access_token');
    return token != null && token.isNotEmpty;
  }

  /// Get stored access token.
  static Future<String?> getAccessToken() async {
    return await _storage.read(key: 'access_token');
  }

  /// Get stored refresh token.
  static Future<String?> getRefreshToken() async {
    return await _storage.read(key: 'refresh_token');
  }

  /// Manually trigger token refresh using stored refresh token.
  static Future<String?> refreshToken() async {
    return _refreshLock.performRefresh(() async {
      final stored = await _storage.read(key: 'refresh_token');
      if (stored == null || stored.isEmpty) {
        await clearTokens();
        onSessionExpired?.call();
        return null;
      }
      return _executeRefresh(stored, clearOnAuthFailure: true);
    });
  }

  /// Refresh using an explicit refresh token (e.g., stored biometric token after logout).
  static Future<String?> refreshWithToken(String refreshToken) async {
    if (refreshToken.isEmpty) return null;
    return _refreshLock.performRefresh(() async {
      return _executeRefresh(refreshToken, clearOnAuthFailure: false);
    });
  }

  static Future<String?> _executeRefresh(
    String refreshToken, {
    required bool clearOnAuthFailure,
  }) async {
    try {
      final refreshDio = Dio(BaseOptions(
        baseUrl: ApiConstants.baseUrl,
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 15),
      ));
      final response = await refreshDio.post(
        ApiConstants.refresh,
        data: {'refresh_token': refreshToken},
      );
      if (response.statusCode == 200 && response.data != null) {
        final data = response.data as Map<String, dynamic>;
        final newAccess = data['access_token'] as String?;
        if (newAccess != null && newAccess.isNotEmpty) {
          await _storage.write(key: 'access_token', value: newAccess);
          await _storage.write(key: 'refresh_token', value: refreshToken);
          return newAccess;
        }
      }
    } on DioException catch (error) {
      // Do not erase a valid refresh token just because the API is temporarily down.
      final status = error.response?.statusCode;
      if (status == null || status >= 500) return null;
    } catch (_) {
      return null;
    }
    if (clearOnAuthFailure) {
      await clearTokens();
      onSessionExpired?.call();
    }
    return null;
  }
}

bool shouldAttemptTokenRefresh(DioException error) {
  final options = error.requestOptions;
  return error.response?.statusCode == 401 &&
      options.extra['auth_retry'] != true &&
      !options.path.endsWith(ApiConstants.refresh);
}

/// Interceptor that attaches Bearer token and handles 401 refresh.
/// Uses a Completer-based queue to prevent race conditions when multiple
/// requests receive 401 simultaneously — only one refresh is executed,
/// all others wait for its result.
class _AuthInterceptor extends Interceptor {
  final Dio _dio;

  _AuthInterceptor(this._dio);

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    final token = await _storage.read(key: 'access_token');
    if (token != null) {
      options.headers['Authorization'] = 'Bearer $token';
    }
    handler.next(options);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    if (shouldAttemptTokenRefresh(err)) {
      // Wait for or trigger shared single-flight token refresh
      final newAccess = await DioClient.refreshToken();
      if (newAccess == null) {
        return handler.reject(err);
      }

      // Retry the original request with new token
      final opts = err.requestOptions;
      opts.extra['auth_retry'] = true;
      opts.headers['Authorization'] = 'Bearer $newAccess';
      try {
        final retryResponse = await _dio.fetch(opts);
        return handler.resolve(retryResponse);
      } on DioException catch (retryError) {
        return handler.reject(retryError);
      }
    }
    handler.next(err);
  }
}

/// A simple lock that ensures only one refresh operation runs at a time.
/// All callers wait on the same Completer; the first caller executes the
/// refresh, and all others receive its result (success or failure).
class _RefreshLock {
  _RefreshLock();

  Future<String?> performRefresh(Future<String?> Function() refreshFn) async {
    // Fast path: if already refreshing, wait for existing completer
    if (_completer != null) {
      return _completer!.future;
    }

    // Create new completer and start refresh
    _completer = Completer<String?>();
    try {
      final result = await refreshFn();
      _completer!.complete(result);
      return result;
    } catch (e) {
      _completer!.complete(null);
      return null;
    } finally {
      _completer = null;
    }
  }

  Completer<String?>? _completer;
}
