import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/app_platform.dart';
import '../data/auth_service.dart';

class LoginController extends ChangeNotifier {
  LoginController(this.service, this.platform);

  final AuthService service;
  final AppPlatform platform;
  static const _savedUsernameKey = 'saved_username';

  bool loading = false;
  bool signedIn = false;
  String? error;
  String? activeProjectName;
  String? activeRole;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> restoreUsername(
    void Function(String username) onRestore,
    bool Function() wasEdited,
  ) async {
    if (platform != AppPlatform.androidMobile) {
      return;
    }
    try {
      final preferences = await SharedPreferences.getInstance();
      if (!_disposed && !wasEdited()) {
        onRestore(preferences.getString(_savedUsernameKey) ?? '');
      }
    } catch (_) {
      // Username restoration is optional.
    }
  }

  Future<void> login(String username, String password) async {
    if (loading || platform == AppPlatform.unsupported) return;
    loading = true;
    error = null;
    String? roleDeniedMessage;
    if (!_disposed) notifyListeners();
    try {
      final normalizedUsername = username.trim();
      await service.login(normalizedUsername, password);
      final (project, role) = await service.resolveProjectRole();
      final loopbackHost =
          platform == AppPlatform.windowsDesktop ||
              platform == AppPlatform.macosDesktopDev && role == 'ADMINISTRADOR'
          ? await service.isLoopbackHost
          : false;
      if (!roleAllowed(platform, role, loopbackHost)) {
        service.logout();
        roleDeniedMessage =
            role == 'ADMINISTRADOR' &&
                (platform == AppPlatform.windowsDesktop ||
                    platform == AppPlatform.macosDesktopDev) &&
                !loopbackHost
            ? 'El rol ADMINISTRADOR solo puede iniciar sesión desde el PC anfitrión.'
            : 'El rol $role no puede iniciar sesión desde ${_platformName(platform)}.';
        throw AuthFailure.rolePlatform;
      }
      if (_disposed) {
        service.logout();
        return;
      }
      if (platform == AppPlatform.androidMobile) {
        try {
          await (await SharedPreferences.getInstance()).setString(
            _savedUsernameKey,
            normalizedUsername.toUpperCase(),
          );
        } catch (_) {
          // Authenticated session remains successful if local persistence fails.
        }
      }
      activeProjectName = project?.name;
      activeRole = role;
      signedIn = true;
    } on AuthFailure catch (failure) {
      error = switch (failure) {
        AuthFailure.credentials => 'Usuario o contraseña incorrectos.',
        AuthFailure.network =>
          'No se pudo conectar. Comprueba tu conexión e inténtalo de nuevo.',
        AuthFailure.rolePlatform => roleDeniedMessage!,
        AuthFailure.locked => 'Cuenta bloqueada.',
        AuthFailure.noActiveProject => 'No estás asignado a ningún proyecto. Por el momento no puedes iniciar sesión.',
        AuthFailure.other => 'No se pudo iniciar sesión. Inténtalo de nuevo.',
      };
    } on AccountLockedFailure catch (failure) {
      final time = failure.unlocksAt;
      error =
          'Cuenta bloqueada hasta ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      error = 'No se pudo iniciar sesión. Inténtalo de nuevo.';
    } finally {
      loading = false;
      if (!_disposed) notifyListeners();
    }
  }

  void abandonLogin() => service.logout();

  void logout() {
    service.logout();
    signedIn = false;
    activeProjectName = null;
    activeRole = null;
    notifyListeners();
  }
}

String _platformName(AppPlatform platform) => switch (platform) {
  AppPlatform.windowsDesktop => 'Windows',
  AppPlatform.androidMobile => 'Android',
  AppPlatform.macosDesktopDev => 'macOS',
  AppPlatform.unsupported => 'esta plataforma',
};

bool roleAllowed(AppPlatform platform, String role, bool loopbackHost) =>
    switch (platform) {
      AppPlatform.androidMobile => const {
        'ADMINISTRADOR',
        'SUPERVISOR',
        'IMPRESOR',
        'ENSOBRADOR',
      }.contains(role),
      AppPlatform.windowsDesktop || AppPlatform.macosDesktopDev =>
        role == 'ADMINISTRADOR' && loopbackHost || role == 'LAPTOP',
      AppPlatform.unsupported => false,
    };
