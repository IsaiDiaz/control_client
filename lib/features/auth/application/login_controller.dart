import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/app_platform.dart';
import '../../../core/app_providers.dart';
import '../data/auth_service.dart';
import '../../access/application/access_controller.dart';

final loginProvider = NotifierProvider<LoginController, LoginState>(
  LoginController.new,
);

class LoginState {
  const LoginState({
    this.loading = false,
    this.loggingOut = false,
    this.session,
    this.error,
    this.activeProjectName,
    this.activeRole,
  });
  final bool loading;
  final bool loggingOut;
  final SessionKey? session;
  final String? error, activeProjectName, activeRole;
  bool get signedIn => session != null;
}

class LoginController extends Notifier<LoginState> {
  late AuthService service;
  late AppPlatform platform;
  static const _savedUsernameKey = 'saved_username';
  static Future<void> rememberUsername(String username) async {
    try {
      await (await SharedPreferences.getInstance()).setString(
        _savedUsernameKey,
        username.toUpperCase(),
      );
    } catch (_) {
      // Optional local preference; the session is still ended on rename.
    }
  }

  // AuthStore is mutated by the SDK before login completes. Serialize across
  // notifier/container lifetimes sharing the same service.
  static final _queues = Expando<Future<void>>();
  bool _disposed = false;
  int _generation = 0;
  Future<void>? _logoutOperation;

  @override
  LoginState build() {
    service = ref.watch(authServiceProvider);
    platform = ref.watch(platformProvider);
    ref.onDispose(() {
      _disposed = true;
      ++_generation;
    });
    return const LoginState();
  }

  bool get loading => state.loading || state.loggingOut;
  bool get signedIn => state.signedIn;
  String? get error => state.error;
  String? get activeProjectName => state.activeProjectName;
  String? get activeRole => state.activeRole;
  bool _current(int generation) => !_disposed && generation == _generation;

  Future<void> restoreUsername(
    void Function(String username) onRestore,
    bool Function() wasEdited,
  ) async {
    if (platform != AppPlatform.androidMobile) return;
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
    if (_disposed ||
        loading ||
        state.loggingOut ||
        signedIn ||
        platform == AppPlatform.unsupported) {
      return;
    }
    final generation = ++_generation;
    state = const LoginState(loading: true);
    final previous = _queues[service.client] ?? Future<void>.value();
    final operation = _loginAfter(previous, generation, username, password);
    _queues[service.client] = operation;
    await operation;
  }

  Future<void> _loginAfter(
    Future<void> previous,
    int generation,
    String username,
    String password,
  ) async {
    await previous;
    if (!_current(generation)) return;
    String? roleDeniedMessage;
    String? failureMessage;
    var admitted = false;
    try {
      final normalizedUsername = username.trim();
      await service.login(normalizedUsername, password);
      if (!_current(generation)) return;
      // Capture before the loopback probe: building a second PocketBase client
      // for the health check clears this client's auth store in SDK 0.26.
      final user = service.client.authStore.record?.id;
      if (user == null) throw AuthFailure.other;
      final (project, role) = await service.resolveProjectRole();
      if (!_current(generation)) return;
      final loopbackHost =
          platform == AppPlatform.windowsDesktop ||
              (platform == AppPlatform.macosDesktopDev ||
                      platform == AppPlatform.linuxDesktopDev) &&
                  role == 'ADMINISTRADOR'
          ? await service.isLoopbackHost
          : false;
      if (!_current(generation)) return;
      if (!roleAllowed(platform, role, loopbackHost)) {
        roleDeniedMessage =
            role == 'ADMINISTRADOR' &&
                (platform == AppPlatform.windowsDesktop ||
                    platform == AppPlatform.macosDesktopDev ||
                    platform == AppPlatform.linuxDesktopDev) &&
                !loopbackHost
            ? 'El rol ADMINISTRADOR solo puede iniciar sesión desde el PC anfitrión.'
            : 'El rol $role no puede iniciar sesión desde ${_platformName(platform)}.';
        throw AuthFailure.rolePlatform;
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
      if (!_current(generation)) return;
      state = LoginState(
        session: SessionKey(
          user: user,
          admittedAdmin: service.principalAdministrator,
        ),
        activeProjectName: project?.name,
        activeRole: role,
      );
      admitted = true;
    } on AuthFailure catch (failure) {
      failureMessage = switch (failure) {
        AuthFailure.credentials => 'Usuario o contraseña incorrectos.',
        AuthFailure.network =>
          'No se pudo conectar. Comprueba tu conexión e inténtalo de nuevo.',
        AuthFailure.rolePlatform => roleDeniedMessage,
        AuthFailure.locked => 'Cuenta bloqueada.',
        AuthFailure.noActiveProject =>
          'No se pudo comprobar el proyecto. Reintenta.',
        AuthFailure.other => 'No se pudo iniciar sesión. Inténtalo de nuevo.',
      };
    } on AccountLockedFailure catch (failure) {
      final time = failure.unlocksAt;
      failureMessage =
          'Cuenta bloqueada hasta ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      failureMessage = 'No se pudo iniciar sesión. Inténtalo de nuevo.';
    } finally {
      // Finish abandoned SDK authStore writes before the next login may start.
      if (!admitted) service.logout();
      if (_current(generation) && !admitted) {
        state = LoginState(error: failureMessage);
      }
    }
  }

  void abandonLogin() => logout();

  Future<void> logout() {
    if (_disposed) return Future<void>.value();
    final current = _logoutOperation;
    if (current != null) return current;
    ++_generation;
    final session = state.session;
    state = LoginState(
      session: session,
      activeProjectName: state.activeProjectName,
      activeRole: state.activeRole,
      loggingOut: true,
    );
    final previous = _queues[service.client] ?? Future<void>.value();
    late final Future<void> operation;
    operation = _logoutAfter(previous, session).whenComplete(() {
      if (identical(_logoutOperation, operation)) _logoutOperation = null;
    });
    _logoutOperation = operation;
    _queues[service.client] = operation;
    return operation;
  }

  Future<void> _logoutAfter(
    Future<void> previous,
    SessionKey? session,
  ) async {
    try {
      await previous;
    } catch (_) {
      // A failed login still completes its authStore cleanup before the queue advances.
    }
    var teardownFailed = false;
    if (session != null) {
      try {
        await ref.read(accessProvider(session).notifier).shutdown();
      } catch (_) {
        teardownFailed = true;
        if (kDebugMode) debugPrint('[auth] Access teardown failed during logout');
      }
    }
    try {
      service.logout();
    } catch (_) {
      teardownFailed = true;
      if (kDebugMode) debugPrint('[auth] AuthStore clear failed during logout');
    } finally {
      if (!_disposed) {
        state = LoginState(
          error: teardownFailed
              ? 'No se pudo cerrar la sesión por completo. Inténtalo de nuevo.'
              : null,
        );
      }
    }
  }
}

String _platformName(AppPlatform platform) => switch (platform) {
  AppPlatform.windowsDesktop => 'Windows',
  AppPlatform.androidMobile => 'Android',
  AppPlatform.macosDesktopDev => 'macOS',
  AppPlatform.linuxDesktopDev => 'Linux',
  AppPlatform.unsupported => 'esta plataforma',
};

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
