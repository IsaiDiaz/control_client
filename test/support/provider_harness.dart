import 'package:control_client/core/app_platform.dart';
import 'package:control_client/core/notices.dart';
import 'package:control_client/core/app_providers.dart';
import 'package:control_client/features/admin/application/admin_controller.dart';
import 'package:control_client/features/admin/application/users_controller.dart';
import 'package:control_client/features/admin/data/project_service.dart';
import 'package:control_client/features/admin/data/user_service.dart';
import 'package:control_client/features/admin/presentation/admin_page.dart';
import 'package:control_client/features/admin/presentation/users_page.dart';
import 'package:control_client/features/account/application/account_controller.dart';
import 'package:control_client/features/account/data/account_service.dart';
import 'package:control_client/features/access/application/access_controller.dart';
import 'package:control_client/features/auth/application/login_controller.dart';
import 'package:control_client/features/access/data/access_service.dart';
import 'package:control_client/features/auth/data/auth_service.dart';
import 'package:control_client/features/access/presentation/access_page.dart';
import 'package:control_client/features/access/application/navigation_catalog.dart';
import 'package:control_client/app.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final _containers = Expando<ProviderContainer>();
void disposeController(Object controller) => _containers[controller]?.dispose();
Notice? noticeFor(Object controller) =>
    _containers[controller]?.read(noticeProvider);

/// The last floating notice fired inside the pumped ProviderScope.
Notice? lastNotice(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(
    find
        .descendant(
          of: find.byType(UncontrolledProviderScope).first,
          matching: find.byWidgetPredicate((_) => true),
        )
        .first,
  ),
  listen: false,
).read(noticeProvider);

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
      accountServiceProvider(session).overrideWithValue(
        AccountService(service.client, canWrite: service.canWrite),
      ),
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
  Future<XFile?> Function({required List<XTypeGroup> acceptedTypeGroups})
      pickFile = openFile,
}) {
  final session = SessionKey(user: 'self', admittedAdmin: true);
  return ProviderScope(
    overrides: [
      currentSessionProvider.overrideWithValue(session),
      projectServiceProvider(session).overrideWithValue(service),
      userServiceProvider(session).overrideWithValue(
        UserService(service.client, canWrite: service.canWrite),
      ),
      accountServiceProvider(session).overrideWithValue(
        AccountService(service.client, canWrite: service.canWrite),
      ),
    ],
    child: _AdminHost(
      builder: (activePermission, onNavigate) => AdminPage(
        pickFile: pickFile,
        session: session,
        onLogout: onLogout,
        activePermission: activePermission,
        onNavigate: onNavigate,
        rememberUsername: (_) async {},
      ),
    ),
  );
}

/// Plays AccessPage's part for a standalone AdminPage: owns the active screen
/// and feeds drawer navigation back into it.
class _AdminHost extends StatefulWidget {
  const _AdminHost({required this.builder});
  final Widget Function(
    String activePermission,
    ValueChanged<NavigationRoute> onNavigate,
  )
  builder;

  @override
  State<_AdminHost> createState() => _AdminHostState();
}

class _AdminHostState extends State<_AdminHost> {
  String _activePermission = 'PANTALLA_PROYECTOS';

  @override
  Widget build(BuildContext context) => widget.builder(
    _activePermission,
    (route) => setState(() => _activePermission = route.permission),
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
      accountServiceProvider(session).overrideWithValue(
        AccountService(service.client, canWrite: service.canWrite),
      ),
      platformProvider.overrideWithValue(platform),
    ],
    child: UsersPage(session: session, rememberUsername: (_) async {}),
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
      child: AccessPage(
        session: session,
        onLogout: onLogout,
        adminPageBuilder: buildAdminPage,
        rememberUsername: (_) async {},
      ),
  );
}
