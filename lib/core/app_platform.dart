import 'package:flutter/foundation.dart';

enum AppPlatform {
  windowsDesktop,
  androidMobile,
  macosDesktopDev,
  linuxDesktopDev,
  unsupported,
}

AppPlatform detectAppPlatform({TargetPlatform? platform, bool isWeb = kIsWeb}) {
  if (isWeb) return AppPlatform.unsupported;
  return switch (platform ?? defaultTargetPlatform) {
    TargetPlatform.windows => AppPlatform.windowsDesktop,
    TargetPlatform.android => AppPlatform.androidMobile,
    TargetPlatform.macOS => AppPlatform.macosDesktopDev,
    TargetPlatform.linux => AppPlatform.linuxDesktopDev,
    _ => AppPlatform.unsupported,
  };
}
