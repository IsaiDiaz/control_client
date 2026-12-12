import 'package:flutter/material.dart';

import 'app_platform.dart';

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
