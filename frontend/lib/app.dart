/// ProfessorOS – App Root Widget.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/router/app_router.dart';
import '../core/theme/app_theme.dart';
import '../features/auth/providers/auth_provider.dart';

class ProfessorOSApp extends ConsumerStatefulWidget {
  const ProfessorOSApp({super.key});

  @override
  ConsumerState<ProfessorOSApp> createState() => _ProfessorOSAppState();
}

class _ProfessorOSAppState extends ConsumerState<ProfessorOSApp> {
  Timer? _timer;
  static const _inactivityTimeout = Duration(minutes: 30);
  DateTime _lastActivityTime = DateTime.now();

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
    _resetTimer(force: true);
  }

  bool _handleKeyEvent(KeyEvent event) {
    _resetTimer();
    return false;
  }

  void _resetTimer({bool force = false}) {
    final now = DateTime.now();
    if (!force &&
        _timer != null &&
        now.difference(_lastActivityTime).inSeconds < 10) {
      return;
    }
    _lastActivityTime = now;
    _timer?.cancel();
    _timer = Timer(_inactivityTimeout, _logOutUser);
  }

  void _logOutUser() {
    if (!mounted) return;
    final authNotifier = ref.read(authProvider.notifier);
    if (authNotifier.isAuthenticated) {
      authNotifier.logout();
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _resetTimer(),
      onPointerMove: (_) => _resetTimer(),
      child: MaterialApp.router(
        title: 'ProfessorOS',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        themeMode: ThemeMode.light,
        routerConfig: router,
      ),
    );
  }
}
