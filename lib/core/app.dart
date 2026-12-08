import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:toastification/toastification.dart';

import 'notices.dart';
import 'app_platform.dart';
import 'app_providers.dart';
import '../features/auth/data/auth_service.dart';
import '../features/auth/presentation/login_page.dart';
import 'theme/app_theme.dart';

class ControlApp extends StatelessWidget {
  const ControlApp({super.key, required this.service, required this.platform});

  final AuthService service;
  final AppPlatform platform;

  @override
  Widget build(BuildContext context) => ProviderScope(
    overrides: [
      authServiceProvider.overrideWithValue(service),
      platformProvider.overrideWithValue(platform),
    ],
    child: AppPlatformScope(
      platform: platform,
      child: ToastificationWrapper(
        child: MaterialApp(
          theme: appTheme,
          home: const LoginPage(),
          builder: (context, child) => NoticeHost(child: child!),
        ),
      ),
    ),
  );
}

class AppPlatformScope extends InheritedWidget {
  const AppPlatformScope({
    super.key,
    required this.platform,
    required super.child,
  });

  final AppPlatform platform;

  static AppPlatform of(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<AppPlatformScope>();
    assert(scope != null, 'AppPlatformScope not found in context');
    return scope!.platform;
  }

  @override
  bool updateShouldNotify(AppPlatformScope oldWidget) =>
      platform != oldWidget.platform;
}
