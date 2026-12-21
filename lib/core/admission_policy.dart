import 'dart:convert';

import 'app_platform.dart';

final class AdmissionPolicy {
  const AdmissionPolicy.production() : testing = false;

  AdmissionPolicy.forApi(String url)
    : testing =
          const String.fromEnvironment('APP_ENV') == 'pruebas' &&
          url.trim().isNotEmpty &&
          const String.fromEnvironment('TEST_API_BASE64') ==
              base64Url.encode(utf8.encode(url));

  final bool testing;

  bool allows(AppPlatform platform, String role, bool loopbackHost) {
    if (!testing) return roleAllowed(platform, role, loopbackHost);
    return platform != AppPlatform.unsupported &&
        (roleAllowed(AppPlatform.androidMobile, role, false) ||
            roleAllowed(AppPlatform.windowsDesktop, role, true));
  }
}

bool roleAllowed(AppPlatform platform, String role, bool loopbackHost) =>
    switch (platform) {
      AppPlatform.androidMobile => const {
        'ADMINISTRADOR',
        'SUPERVISOR',
        'IMPRESOR',
        'ENSOBRADOR',
        'TECNICO',
        'INVITADO',
      }.contains(role),
      AppPlatform.windowsDesktop ||
      AppPlatform.macosDesktopDev ||
      AppPlatform.linuxDesktopDev =>
        role == 'ADMINISTRADOR' && loopbackHost || role == 'LAPTOP',
      AppPlatform.unsupported => false,
    };
