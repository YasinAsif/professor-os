/// ProfessorOS – Auth provider (Riverpod AsyncNotifier).

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import '../data/auth_repository.dart';
import '../../../core/network/dio_client.dart';

/// Holds the current user data or null if not authenticated.
class AuthNotifier extends AsyncNotifier<Map<String, dynamic>?> {
  late final AuthRepository _repo;

  @override
  Future<Map<String, dynamic>?> build() async {
    _repo = AuthRepository();
    DioClient.onSessionExpired = () {
      state = const AsyncData(null);
    };
    try {
      final hasToken = await DioClient.hasToken().timeout(
        const Duration(seconds: 3),
      );
      if (!hasToken) return null;

      // A stale session must never hold the router on its splash screen when
      // the API is offline. Give restoration a short window, then show login.
      return await _repo.getMe().timeout(const Duration(seconds: 4));
    } catch (error) {
      if (error is! DioException || error.response?.statusCode != 401) {
        return null;
      }
      // Attempt silent refresh before giving up
      try {
        final refreshed = await DioClient.refreshToken().timeout(
          const Duration(seconds: 3),
        );
        if (refreshed != null) {
          return await _repo.getMe().timeout(const Duration(seconds: 4));
        }
      } catch (_) {
        // Login remains available when restoring a stale session fails.
      }
      return null;
    }
  }

  Future<void> login(String email, String password) async {
    state = const AsyncLoading();
    try {
      await _repo.login(email, password);
      final user = await _repo.getMe();
      state = AsyncData(user);
    } catch (e, st) {
      await DioClient.clearTokens();
      state = AsyncError(e, st);
    }
  }

  Future<void> logout() async {
    try {
      await _repo.logout();
    } finally {
      state = const AsyncData(null);
    }
  }

  Future<void> signOutAll() async {
    try {
      await _repo.signOutAll();
    } finally {
      state = const AsyncData(null);
    }
  }

  Future<void> refreshUser() async {
    try {
      final user = await _repo.getMe();
      state = AsyncData(user);
    } catch (_) {
      await DioClient.clearTokens();
      state = const AsyncData(null);
    }
  }

  bool get isAuthenticated => state.valueOrNull != null;
  String? get userRole => state.valueOrNull?['role'] as String?;
}

final authProvider = AsyncNotifierProvider<AuthNotifier, Map<String, dynamic>?>(
  () => AuthNotifier(),
);

/// Waits for the saved login to be restored after a page refresh, so screens show
/// their loading state instead of an empty course ("null • null", "Not graded").
Future<Object?> signedInUserId(Ref ref) {
  final (id, restoring) = ref.watch(authProvider.select(
      (auth) => (auth.valueOrNull?['id'], auth.isLoading && !auth.hasValue)));
  // Stays pending; the caller is rebuilt as soon as the login is known.
  if (restoring) return Completer<Object?>().future;
  return Future.value(id);
}
