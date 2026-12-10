import 'package:control_client/core/app_platform.dart';
import 'package:control_client/core/app_providers.dart';
import 'package:control_client/features/admin/application/admin_controller.dart';
import 'package:control_client/features/admin/application/users_controller.dart';
import 'package:control_client/features/admin/data/project_service.dart';
import 'package:control_client/features/admin/data/user_service.dart';
import 'package:control_client/features/admin/presentation/admin_page.dart';
import 'package:control_client/features/admin/presentation/users_page.dart';
import 'package:control_client/features/auth/application/access_controller.dart';
import 'package:control_client/features/auth/application/login_controller.dart';
import 'package:control_client/features/auth/data/access_service.dart';
import 'package:control_client/features/auth/data/auth_service.dart';
import 'package:control_client/features/auth/presentation/access_page.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final _containers = Expando<ProviderContainer>();
void disposeController(Object controller) => _containers[controller]?.dispose();

AdminController createAdminController(ProjectService service) {
  final session = SessionKey(user: 'self', admittedAdmin: true);
  final container = ProviderContainer(
    overrides: [
      currentSessionProvider.overrideWithValue(session),
      projectServiceProvider(session).overrideWithValue(service),
    ],
  );
  container.listen(adminProvider(session), (_, _) {});
  final controller = container.read(adminProvider(session).notifier);
  _containers[controller] = container;
  addTearDown(container.dispose);
  return controller;
}

UsersController createUsersController(UserService service) {
  final session = SessionKey(user: 'self', admittedAdmin: true);
  final container = ProviderContainer(
    overrides: [
      currentSessionProvider.overrideWithValue(session),
      userServiceProvider(session).overrideWithValue(service),
    ],
  );
  container.listen(usersProvider(session), (_, _) {});
  final controller = container.read(usersProvider(session).notifier);
  _containers[controller] = container;
  addTearDown(container.dispose);
  return controller;
}

LoginController createLoginController(
  AuthService service,
  AppPlatform platform,
) {
  final container = ProviderContainer(
    overrides: [
      authServiceProvider.overrideWithValue(service),
      platformProvider.overrideWithValue(platform),
    ],
  );
  container.listen(loginProvider, (_, _) {});
  final controller = container.read(loginProvider.notifier);
  _containers[controller] = container;
  addTearDown(container.dispose);
  return controller;
}

AccessController createAccessController(AccessService service) {
  final session = SessionKey(user: 'self', admittedAdmin: true);
  final container = ProviderContainer(
    overrides: [
      currentSessionProvider.overrideWithValue(session),
      accessServiceProvider(session).overrideWithValue(service),
    ],
  );
  container.listen(accessProvider(session), (_, _) {});
  final controller = container.read(accessProvider(session).notifier);
  _containers[controller] = container;
  addTearDown(container.dispose);
  return controller;
}

Widget adminPage({
  required ProjectService service,
  required VoidCallback onLogout,
}) {
  final session = SessionKey(user: 'self', admittedAdmin: true);
  return ProviderScope(
    overrides: [
      currentSessionProvider.overrideWithValue(session),
      projectServiceProvider(session).overrideWithValue(service),
      userServiceProvider(session).overrideWithValue(
        UserService(service.client, canWrite: service.canWrite),
      ),
    ],
    child: AdminPage(session: session, onLogout: onLogout),
  );
}

Widget usersPage({
  required UserService service,
  AppPlatform platform = AppPlatform.unsupported,
}) {
  final session = SessionKey(user: 'self', admittedAdmin: true);
  return ProviderScope(
    overrides: [
      currentSessionProvider.overrideWithValue(session),
      userServiceProvider(session).overrideWithValue(service),
      platformProvider.overrideWithValue(platform),
    ],
    child: UsersPage(session: session),
  );
}

Widget accessPage({
  required AuthService service,
  required AppPlatform platform,
  required VoidCallback onLogout,
}) {
  final session = SessionKey(
    user: service.client.authStore.record?.id ?? 'self',
    admittedAdmin: service.principalAdministrator,
  );
  return ProviderScope(
    overrides: [
      authServiceProvider.overrideWithValue(service),
      platformProvider.overrideWithValue(platform),
      currentSessionProvider.overrideWithValue(session),
    ],
    child: AccessPage(session: session, onLogout: onLogout),
  );
}
