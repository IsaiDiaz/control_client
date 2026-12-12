import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/admin/data/project_service.dart';
import '../features/admin/data/user_service.dart';
import '../features/access/application/access_controller.dart';
import '../features/auth/application/login_controller.dart';
import '../features/auth/data/auth_service.dart';
import 'app_platform.dart';

final authServiceProvider = Provider<AuthService>(
  (ref) => throw StateError('AuthService must be supplied by ControlApp'),
);
final platformProvider = Provider<AppPlatform>(
  (ref) => AppPlatform.unsupported,
);

/// Local identity, never a credential. Every admitted login gets a new identity.
class SessionKey {
  SessionKey({required this.user, required this.admittedAdmin}) : id = ++_next;
  static int _next = 0;
  final int id;
  final String user;
  final bool admittedAdmin;
  String? selectedProjectId;
  String? candidateProjectId;
  bool projectChosen = false;
  bool projectAutoAttempted = false;
}

final currentSessionProvider = Provider<SessionKey?>(
  (ref) => ref.watch(loginProvider.select((state) => state.session)),
);

final accessServiceProvider = Provider.autoDispose.family(
  (ref, SessionKey session) =>
      ref.watch(authServiceProvider).createAccessService(),
);

bool Function() _writeGuard(Ref ref, SessionKey session) {
  var alive = true;
  ref.onDispose(() => alive = false);
  return () {
    if (!alive || ref.read(currentSessionProvider) != session) return false;
    final access = ref.read(accessProvider(session));
    return session.admittedAdmin &&
        access.principalAdministrator == true &&
        access.administrator &&
        access.allows(ref.read(platformProvider), session.admittedAdmin);
  };
}

final projectServiceProvider = Provider.autoDispose.family(
  (ref, SessionKey session) => ProjectService(
    ref.watch(authServiceProvider).client,
    canWrite: _writeGuard(ref, session),
  ),
);
final userServiceProvider = Provider.autoDispose.family(
  (ref, SessionKey session) => UserService(
    ref.watch(authServiceProvider).client,
    canWrite: _writeGuard(ref, session),
  ),
);
