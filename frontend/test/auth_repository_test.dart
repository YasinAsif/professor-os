import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:professor_os/core/network/dio_client.dart';
import 'package:professor_os/features/auth/data/auth_repository.dart';

class _MockHttpClientAdapter implements HttpClientAdapter {
  final Map<String, dynamic> Function(RequestOptions options) handler;

  _MockHttpClientAdapter(this.handler);

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final response = handler(options);
    final payload = response['data'];
    final body = jsonEncode(payload ?? {});

    return ResponseBody.fromString(
      body,
      response['statusCode'] ?? 200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
      statusMessage: response['statusMessage'] ?? '',
      isRedirect: false,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const secureStorageChannel = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, (call) async => null);
  });

  tearDownAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, null);
  });

  test('AuthRepository.login posts credentials and returns tokens', () async {
    final dio = Dio()
      ..httpClientAdapter = _MockHttpClientAdapter((options) {
        expect(options.method, 'POST');
        expect(options.path, '/auth/login');
        expect(options.data, {
          'email': 'student@example.com',
          'password': 'secret123',
        });

        return {
          'data': {
            'access_token': 'access-123',
            'refresh_token': 'refresh-456',
            'user': {'id': 1, 'email': 'student@example.com'},
          },
        };
      });

    final repository = AuthRepository(dio: dio);

    final result = await repository.login('student@example.com', 'secret123');

    expect(result['access_token'], 'access-123');
    expect(result['refresh_token'], 'refresh-456');
  });

  test('AuthRepository.register sends registration payload', () async {
    final dio = Dio()
      ..httpClientAdapter = _MockHttpClientAdapter((options) {
        expect(options.method, 'POST');
        expect(options.path, '/auth/register');
        expect(options.data, {
          'email': 'teacher@example.com',
          'full_name': 'Teacher User',
          'password': 'StrongPass!23',
          'role': 'teacher',
        });

        return {
          'data': {'verification_token': 'token-abc'},
        };
      });

    final repository = AuthRepository(dio: dio);

    final result = await repository.register(
      'teacher@example.com',
      'Teacher User',
      'StrongPass!23',
      'teacher',
    );

    expect(result['token'], 'token-abc');
  });

  test('DioClient.saveTokens and clearTokens manage session state', () async {
    final mockStorage = <String, String>{};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, (call) async {
      if (call.method == 'write') {
        final args = call.arguments as Map;
        mockStorage[args['key'] as String] = args['value'] as String;
        return null;
      }
      if (call.method == 'read') {
        final args = call.arguments as Map;
        return mockStorage[args['key'] as String];
      }
      if (call.method == 'delete') {
        final args = call.arguments as Map;
        mockStorage.remove(args['key'] as String);
        return null;
      }
      return null;
    });

    // Save tokens
    await DioClient.saveTokens('mock_access', 'mock_refresh');
    expect(await DioClient.hasToken(), isTrue);
    expect(await DioClient.getAccessToken(), 'mock_access');
    expect(await DioClient.getRefreshToken(), 'mock_refresh');

    // Clear tokens on logout
    await DioClient.clearTokens();
    expect(await DioClient.hasToken(), isFalse);
    expect(await DioClient.getAccessToken(), isNull);
    expect(await DioClient.getRefreshToken(), isNull);
  });

  group('AuthRepository.logout', () {
    late Map<String, String> mockStorage;

    setUp(() {
      mockStorage = {};
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(secureStorageChannel, (call) async {
        final args = call.arguments as Map;
        final key = args['key'] as String;
        if (call.method == 'write') mockStorage[key] = args['value'] as String;
        if (call.method == 'read') return mockStorage[key];
        if (call.method == 'delete') mockStorage.remove(key);
        return null;
      });
    });

    Future<Object?> logoutAndCaptureBody() async {
      Object? sentBody = 'not sent';
      final dio = Dio()
        ..httpClientAdapter = _MockHttpClientAdapter((options) {
          expect(options.path, '/auth/logout');
          sentBody = options.data;
          return {'data': {'message': 'Logged out successfully.'}};
        });
      await AuthRepository(dio: dio).logout();
      return sentBody;
    }

    test('revokes the refresh token when biometric sign-in is off', () async {
      await DioClient.saveTokens('access', 'refresh-1');

      expect(await logoutAndCaptureBody(), {'refresh_token': 'refresh-1'});
      expect(await DioClient.getRefreshToken(), isNull);
    });

    test('keeps the refresh token for biometric sign-in', () async {
      await DioClient.saveTokens('access', 'refresh-1');
      await DioClient.saveBiometricRefreshToken('a@b.pk', 'refresh-1');

      expect(await logoutAndCaptureBody(), isNull);
      expect(await DioClient.getRefreshToken(), isNull);
      expect((await DioClient.getBiometricCreds())?['refresh_token'],
          'refresh-1');
    });
  });
}
