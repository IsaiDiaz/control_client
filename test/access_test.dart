import 'dart:async';
import 'dart:convert';

import 'package:control_client/core/app_providers.dart';
import 'package:control_client/core/app_platform.dart';
import 'package:control_client/core/admission_policy.dart';
import 'package:control_client/features/admin/application/admin_controller.dart';
import 'package:control_client/shared/widgets/mosaic_loader.dart';
import 'package:control_client/features/admin/presentation/admin_page.dart';
import 'package:control_client/features/access/data/access_service.dart';
import 'package:control_client/features/access/application/access_controller.dart';
import 'package:control_client/features/auth/application/login_controller.dart';
import 'package:control_client/features/auth/data/auth_service.dart';
import 'package:control_client/features/access/presentation/access_page.dart';
import 'package:control_client/features/access/presentation/session_page.dart';
import 'package:control_client/features/access/presentation/work_in_progress_page.dart';
import 'package:control_client/features/access/application/navigation_catalog.dart';
import 'package:control_client/core/notices.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:control_client/app.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toastification/toastification.dart';

import 'support/access_fake.dart';
import 'support/provider_harness.dart';

RecordModel record(String id, [Map<String, dynamic> data = const {}]) =>
    RecordModel({...data, 'id': id});
AccessSnapshot snapshot({
  bool admin = false,
    String roleId = 'r',
    String projectId = 'p',
    String projectName = 'Proyecto',
    Set<String> denials = const {},
    Set<String> permissionCodes = const {},
    bool projectHasBase = true,
    List<Project> assignedProjects = const [],
    List<String> projectIds = const [],
}) => AccessSnapshot(
  user: User.fromRecord(record('self', {'rol': 'principal'})),
  principalRole: Role.fromRecord(record('principal', {
    'nombre_rol': admin ? 'ADMINISTRADOR' : 'LAPTOP',
    'permisos': ['a'],
  })),
  role: Role.fromRecord(record(roleId, {
    'nombre_rol': admin ? 'ADMINISTRADOR' : 'LAPTOP',
    'permisos': ['a', 'b'],
  })),
  project: admin
      ? null
      : Project.fromRecord(record(projectId, {'nombre_proyecto': projectName})),
  membership: admin
      ? null
      : Membership.fromRecord(record('m', {
          'permisos_adicionales': ['c'],
          'permisos_revocados': denials.toList(),
           })),
  permissionCodes: permissionCodes.isEmpty && admin
      ? {'PANTALLA_PROYECTOS', 'PANTALLA_USUARIOS'}
      : permissionCodes,
  projectHasBase: projectHasBase,
  assignedProjects: assignedProjects,
  projectIds: projectIds,
 );
Future<void> settle() async {
  for (var i = 0; i < 15; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  for (final (platform, roleName) in [
    (AppPlatform.windowsDesktop, 'LAPTOP'),
    (AppPlatform.androidMobile, 'IMPRESOR'),
    if (AdmissionPolicy.forApi('http://127.0.0.1').testing)
      (AppPlatform.windowsDesktop, 'IMPRESOR'),
  ]) {
    testWidgets('$platform $roleName: selección y reconexión sin falsa pérdida de acceso', (tester) async {
      final auth = RealtimeTestAuth(PocketBase('http://127.0.0.1'));
      final role = Role.fromRecord(record('r', {'nombre_rol': roleName}));
      final projects = [
        for (final id in ['A', 'B'])
          Project.fromRecord(record(id, {'nombre_proyecto': 'Proyecto $id'})),
      ];
      AccessSnapshot result(bool selected) => AccessSnapshot(
        user: User.fromRecord(record('self')),
        principalRole: role,
        role: role,
        assignedProjects: projects,
        project: selected ? projects.last : null,
        membership: selected ? Membership.fromRecord(record('m', {'proyecto': 'B'})) : null,
        projectHasBase: selected,
      );
      auth.access.reader = () async => result(false);
      await tester.pumpWidget(MaterialApp(home: accessPage(
        service: auth, platform: platform, onLogout: () {},
      )));
      await tester.pumpAndSettle();
      final page = tester.element(find.byType(AccessPage));
      final session = (page.widget as AccessPage).session;
      final controller = ProviderScope.containerOf(page, listen: false)
          .read(accessProvider(session).notifier);
      final pending = Completer<AccessSnapshot>();
      auth.access.reader = () => pending.future;
      await tester.tap(find.text('Proyecto B'));
      expect(controller.known, isFalse);
      await tester.pump();
      expect(find.text('Reintentar'), findsNothing);
      expect(find.text('Proyecto B'), findsOneWidget);
      expect(find.text('Proyecto A').hitTestable(), findsNothing);
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Verificando acceso…'), findsOneWidget);
      expect(find.text('Reintentar'), findsNothing);
      expect(session.candidateProjectId, 'B');
      pending.complete(result(true));
      await tester.pumpAndSettle();
      expect(session.selectedProjectId, 'B');
      final screen = tester.element(find.byType(SessionPage));
      auth.access.disconnected!();
      expect(controller.allows(platform, false), isFalse);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('interrumpida'), findsNothing);
      expect(tester.element(find.byType(SessionPage)), same(screen));
      final verified = Completer<AccessSnapshot>();
      auth.access.reader = () => verified.future;
      auth.access.callbacks['PB_CONNECT']!();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byIcon(Icons.sync), findsOneWidget);
      expect(controller.allows(platform, false), isFalse);
      expect(find.text('Reintentar'), findsNothing);
      verified.complete(result(true));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.sync), findsNothing);
      expect(controller.allows(platform, false), isTrue);
      expect(tester.element(find.byType(SessionPage)), same(screen));
      auth.access.disconnected!();
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(find.textContaining('interrumpida'), findsOneWidget);
      expect(find.text('Reintentar').hitTestable(), findsOneWidget);
      auth.access.failRead = true;
      auth.access.callbacks['PB_CONNECT']!();
      await tester.pumpAndSettle();
      expect(find.textContaining('No se pudo verificar tu acceso'), findsOneWidget);
      expect(find.text('Reintentar').hitTestable(), findsOneWidget);
      expect(controller.allows(platform, false), isFalse);
      auth.access.failRead = false;
      final reread = Completer<AccessSnapshot>();
      var reads = 0;
      auth.access.reader = () async => ++reads == 1 ? result(false) : reread.future;
      await tester.tap(find.text('Reintentar'));
      await tester.pump();
      await tester.pump();
      expect(controller.known, isFalse);
      expect(find.text('Proyecto: Proyecto B'), findsNothing);
      reread.complete(result(false));
      await tester.pumpAndSettle();
      expect(find.text('Proyecto: Proyecto B'), findsNothing);
      expect(controller.allows(platform, false), isFalse);
      expect(find.text('Reintentar'), findsNothing);
    });
  }

  test('only a 403 from the optional reset subscription is classified as optional', () {
    expect(isOptionalResetSubscriptionDenied(ClientException(statusCode: 403)), isTrue);
    expect(isOptionalResetSubscriptionDenied(ClientException(statusCode: 500)), isFalse);
    expect(isOptionalResetSubscriptionDenied(StateError('denied')), isFalse);
  });

  test(
    'unavailable membership still supplies project and alternate role',
    () async {
      final pb = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((r) async {
          final Object body;
          if (r.url.path.endsWith('/usuario/records/self')) {
            body = {'id': 'self', 'rol': 'principal'};
          } else if (r.url.path.endsWith('/rol/records/principal')) {
            body = {'id': 'principal', 'nombre_rol': 'LAPTOP'};
          } else if (r.url.path.endsWith('/rol/records/alternate')) {
            body = {'id': 'alternate', 'nombre_rol': 'SUPERVISOR'};
          } else {
            expect(r.url.path, endsWith('/usuario_roles_permisos/records'));
            body = {
              'page': 1,
              'perPage': 500,
              'totalPages': 1,
              'totalItems': 1,
              'items': [
                accessRow(membership: 'alternate', roleName: 'SUPERVISOR'),
              ],
            };
          }
          return http.Response(jsonEncode(body), 200);
        }),
      );
      pb.authStore.save('token', record('self'));
      final result = await AccessService(pb).read(selectedProjectId: 'p');
      expect(result.project?.id, 'p');
      expect(result.membership?.id, 'mp');
      expect(result.role.id, 'alternate');
    },
  );

  testWidgets(
    'verified principal revocation without project removes admin; transient HTTP error retains blocked draft',
    (tester) async {
      var admin = true;
      var offline = false;
      final verification = Completer<void>();
      final pb = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((r) async {
          if (offline) {
            await verification.future;
            throw http.ClientException('offline');
          }
          final Object body;
          if (r.url.path.endsWith('/usuario/records/self')) {
            body = {'id': 'self', 'rol': admin ? 'admin-role' : 'regular-role'};
          } else if (r.url.path.contains('/rol/records/')) {
            body = {
              'id': admin ? 'admin-role' : 'regular-role',
              'nombre_rol': admin ? 'ADMINISTRADOR' : 'LAPTOP',
              if (admin) 'permisos': ['projects', 'users'],
            };
          } else if (r.url.path.endsWith('/permiso/records')) {
            body = {
              'items': [
                {
                  'id': 'projects',
                  'codigo_permiso': 'PANTALLA_PROYECTOS',
                },
                {
                  'id': 'users',
                  'codigo_permiso': 'PANTALLA_USUARIOS',
                },
              ],
              'page': 1,
              'perPage': 500,
              'totalPages': 1,
              'totalItems': 2,
            };
          } else {
            body = {
              'page': 1,
              'perPage': 500,
              'totalPages': 0,
              'totalItems': 0,
              'items': [],
            };
          }
          return http.Response(jsonEncode(body), 200);
        }),
      );
      pb.authStore.save(
        'e30.${base64Url.encode(utf8.encode(jsonEncode({'exp': 4102444800, 'type': 'auth', 'id': 'self'}))).replaceAll('=', '')}.test',
        record('self', {'rol': 'principal'}),
      );
      final auth = RealtimeTestAuth(pb)..principalAdministrator = true;
      await tester.pumpWidget(
        MaterialApp(
          home: accessPage(
            service: auth,
            platform: AppPlatform.windowsDesktop,
            onLogout: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AdminPage), findsOneWidget);
      expect(find.byType(AccessPage), findsOneWidget);
      expect(
        tester.getRect(find.byType(AdminPage)).top,
        tester.getRect(find.byType(AccessPage)).top,
      );
      expect(find.text('Verificando acceso…'), findsNothing);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nombre del proyecto'),
        'Conservar borrador',
      );
      final page = tester.widget<AdminPage>(find.byType(AdminPage));
      final controller = ProviderScope.containerOf(
        tester.element(find.byType(AdminPage)),
        listen: false,
      ).read(adminProvider(page.session).notifier);
      controller.saving = true;
      offline = true;
      auth.access.callbacks['usuario/self']!();
      await tester.pump();
      expect(find.text('Verificando acceso…'), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Verificando acceso…'), findsOneWidget);
      expect(find.byIcon(Icons.sync), findsOneWidget);
      expect(find.byType(MosaicLoader), findsOneWidget);
      verification.complete();
      await tester.pumpAndSettle();
      expect(find.byType(AdminPage), findsOneWidget);
      expect(find.text('Conservar borrador'), findsOneWidget);
      expect(find.text('No se pudo verificar tu acceso. Reintenta cuando tengas conexión.'), findsOneWidget);
      final blocked = tester.widget<AbsorbPointer>(
        find
            .ancestor(
              of: find.byType(AdminPage),
              matching: find.byType(AbsorbPointer),
            )
            .first,
      );
      expect(blocked.absorbing, true);
      expect(find.text('Reintentar'), findsOneWidget);
      expect(find.text('Reintentar').hitTestable(), findsOneWidget);
      expect(find.text('Cerrar sesión').hitTestable(), findsOneWidget);
      controller.saving = false;
      offline = false;
      admin = false;
      auth.access.callbacks['usuario/self']!();
      await tester.pumpAndSettle();
      expect(find.byType(AdminPage), findsNothing);
      expect(find.text('Conservar borrador'), findsNothing);
      expect(auth.access.removed, contains('rol/admin-role'));
      expect(auth.access.callbacks, contains('rol/regular-role'));
      expect(auth.access.callbacks, isNot(contains('rol/admin-role')));
      final late = auth.access.callbacks['usuario/self']!;
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      late();
      expect(auth.access.callbacks, isEmpty);
      expect(auth.access.disconnected, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  test('only principal admin may open admin and new admin authority requires validated login', () async {
    final service = FakeAccessService(PocketBase('http://example.test'));
    final c = createAccessController(service);
    final principal = Role.fromRecord(record('principal', {'nombre_rol': 'LAPTOP'}));
    service.reader = () async => AccessSnapshot(
      user: User.fromRecord(record('self')),
      project: Project.fromRecord(record('p')),
      membership: Membership.fromRecord(record('m')),
      projectHasBase: true,
      principalRole: principal,
      role: Role.fromRecord(record('member', {
        'nombre_rol': 'ADMINISTRADOR',
        'permisos': ['ADMINISTRADOR'],
      })),
    );
    await c.start();
    expect(c.snapshot!.administrator, false);
    expect(c.allows(AppPlatform.windowsDesktop, false), true);
    expect(c.allows(AppPlatform.androidMobile, false), false);
    service.reader = () async => snapshot(admin: true);
    await c.resync();
    expect(c.allows(AppPlatform.windowsDesktop, false), false);
    expect(c.allows(AppPlatform.windowsDesktop, true), true);
    service.online = false;
    service.disconnected!();
    expect(c.allows(AppPlatform.windowsDesktop, true), false);
    disposeController(c);
  });

  test('native SDK SSE subscribes, delivers own-record event and returned unsubscribe removes listener', () async {
    final stream = StreamController<List<int>>();
    final submitted = <Object>[];
    final transport = MockClient.streaming((request, body) async {
      if (request.method == 'POST') {
        submitted.add(jsonDecode(await utf8.decodeStream(body)));
        return http.StreamedResponse(Stream.value(utf8.encode('{}')), 200);
      }
      scheduleMicrotask(
        () => stream.add(
          utf8.encode(
            'id: connection-1\nevent: PB_CONNECT\ndata: {"clientId":"connection-1"}\n\n',
          ),
        ),
      );
      return http.StreamedResponse(
        stream.stream,
        200,
        headers: {'content-type': 'text/event-stream'},
      );
    });
    final pb = PocketBase(
      'http://example.test',
      httpClientFactory: () => transport,
    );
    final service = AccessService(pb);
    var calls = 0;
    final remove = await service.watch('usuario/self', () => calls++);
    stream.add(
      utf8.encode(
        'event: usuario/self\ndata: {"action":"update","record":{"id":"self"}}\n\n',
      ),
    );
    await settle();
    expect(service.connected, true);
    expect(calls, 1);
    expect(submitted, isNotEmpty);
    await remove();
    await stream.close();
    await settle();
    expect(calls, 1);
  });

  test('optional reset subscription treats PocketBase realtime 403 as unavailable', () async {
    final submittedTopics = <List<dynamic>>[];
    final streams = <StreamController<List<int>>>[];
    var postCount = 0;
    var connectionCount = 0;
    final transport = MockClient.streaming((request, body) async {
      if (request.method == 'POST') {
        final payload = jsonDecode(await utf8.decodeStream(body)) as Map;
        submittedTopics.add(List<dynamic>.from(payload['subscriptions']));
        postCount++;
        return http.StreamedResponse(
          Stream.value(utf8.encode(postCount == 1 ? '{"message":"not authorized","data":{}}' : '{}')),
          postCount == 1 ? 403 : 200,
        );
      }
      connectionCount++;
      final connectionId = 'connection-$connectionCount';
      late final StreamController<List<int>> stream;
      stream = StreamController<List<int>>(
        onListen: () => stream.add(
          utf8.encode(
            'id: $connectionId\nevent: PB_CONNECT\ndata: {"clientId":"$connectionId"}\n\n',
          ),
        ),
      );
      streams.add(stream);
      return http.StreamedResponse(
        stream.stream,
        200,
        headers: {'content-type': 'text/event-stream'},
      );
    });
    final service = AccessService(
      PocketBase(
        'http://example.test',
        httpClientFactory: () => transport,
      ),
    );

    expect(await service.watchProjectReset('self', (_) {}), isNull);
    final remove = await service.watch('usuario/self', () {});
    expect(submittedTopics.last, ['usuario/self']);
    expect(submittedTopics.last, isNot(contains('project_reset/self')));
    await remove();
    expect(connectionCount, 2);
    await Future.wait(streams.map((stream) => stream.close()));
  });

  test('desktop SDK logout isolates realtime topics across logins', () async {
    final posts = <List<String>>[];
    final streams = <StreamController<List<int>>>[];
    var user = '';
    String? denied;
    http.StreamedResponse json(Object value, [int status = 200]) =>
        http.StreamedResponse(Stream.value(utf8.encode(jsonEncode(value))), status);
    final transport = MockClient.streaming((request, body) async {
      final path = request.url.path;
      final account = {'id': user, 'rol': 'role-$user'};
      if (path.endsWith('/auth-with-password')) {
        final claims = base64Url.encode(utf8.encode(jsonEncode({
          'exp': 4102444800, 'type': 'auth', 'id': user,
        }))).replaceAll('=', '');
        return json({'token': 'e30.$claims.test', 'record': account});
      }
      if (path == '/api/health') return json({'code': 200});
      if (path.endsWith('/usuario/records/$user')) return json(account);
      if (path.endsWith('/rol/records/role-$user')) {
        return json({'id': 'role-$user', 'nombre_rol': 'LAPTOP'});
      }
      if (path.endsWith('/usuario_roles_permisos/records')) {
        return json({'items': [], 'page': 1, 'perPage': 500, 'totalPages': 0});
      }
      if (path != '/api/realtime') throw StateError(path);
      if (request.method == 'POST') {
        final payload = jsonDecode(await utf8.decodeStream(body)) as Map;
        final topics = List<String>.from(payload['subscriptions']);
        posts.add(topics);
        if (topics.contains(denied) ||
            topics.any((t) => t.startsWith('project_reset/') &&
                t != 'project_reset/$user') ||
            !request.headers.containsKey('Authorization')) {
          return json({'message': 'not authorized'}, 403);
        }
        return json({});
      }
      final stream = StreamController<List<int>>();
      streams.add(stream);
      stream.add(utf8.encode('id: c${streams.length}\nevent: PB_CONNECT\ndata: {}\n\n'));
      return http.StreamedResponse(stream.stream, 200,
          headers: {'content-type': 'text/event-stream'});
    });
    final pb = PocketBase('http://example.test', httpClientFactory: () => transport);
    final container = ProviderContainer(overrides: [
      authServiceProvider.overrideWithValue(AuthService(pb)),
      platformProvider.overrideWithValue(AppPlatform.windowsDesktop),
    ]);
    addTearDown(container.dispose);
    final login = container.read(loginProvider.notifier);
    Future<void> cycle(
      String id, {
      String? reject,
      bool known = true,
      bool reconnect = false,
    }) async {
      user = id;
      denied = reject;
      posts.clear();
      await login.login(id, 'test');
      final session = container.read(loginProvider).session!;
      final provider = accessProvider(session);
      final handle = container.listen(provider, (_, _) {});
      final access = container.read(provider.notifier);
      await access.start().timeout(const Duration(seconds: 3));
      expect(posts.first, ['PB_CONNECT']);
      expect(access.known, known);
      if (known) {
        expect(posts.last, contains('usuario/$id'));
        expect(posts.last.contains('project_reset/$id'), reject == null);
      } else {
        expect(access.error, isNotNull);
        expect(access.allows(AppPlatform.windowsDesktop, false), isFalse);
      }
      if (reconnect) {
        final rejected = Completer<void>();
        final before = streams.length;
        final listener = container.listen(provider, (_, state) {
          if (streams.length > before && !streams.last.hasListener &&
              state.error != null && !rejected.isCompleted) {
            rejected.complete();
          }
        });
        denied = 'usuario/$id';
        await streams.last.close();
        await rejected.future.timeout(const Duration(seconds: 3));
        expect(access.known, isFalse);
        listener.close();
        denied = null;
        await access.resync().timeout(const Duration(seconds: 3));
        expect(access.known, isTrue);
        expect(posts.last, containsAll(['usuario/$id', 'project_reset/$id']));
      }
      await login.logout();
      expect(pb.authStore.record, isNull);
      expect(streams.last.hasListener, isFalse);
      handle.close();
      await streams.last.close();
    }

    await cycle('alpha');
    await cycle('bravo', reconnect: true);
    for (final topics in posts) {
      expect(Uri.decodeComponent(topics.join(',')), isNot(contains('alpha')));
    }
    await cycle('bravo');
    await cycle('bravo', reject: 'project_reset/bravo');
    await cycle('bravo', reject: 'usuario/bravo', known: false);
    await cycle('bravo', reject: 'PB_CONNECT', known: false);
  });

  test('loopback health check preserves authenticated record', () async {
    final pb = PocketBase(
      'http://example.test',
      httpClientFactory: () =>
          MockClient((r) async => http.Response('{"code":200}', 200)),
    );
    pb.authStore.save('token', record('self', {'rol': 'principal'}));
    final auth = AuthService(pb);
    expect(await auth.isLoopbackHost, true);
    expect(pb.authStore.record?.id, 'self');
    expect(pb.baseURL, 'http://example.test');
  });
  test('SSE invalidates, rereads, denial revokes and reconnect resyncs before known', () async {
    final service = FakeAccessService(PocketBase('http://example.test'));
    var current = snapshot();
    service.reader = () async => current;
    final c = createAccessController(service);
    await c.start();
    expect(c.known, true);
    expect(service.reads, 2);
    expect(c.snapshot!.permissions, {'a', 'b', 'c'});
    expect(
      service.callbacks.keys,
      containsAll([
        'PB_CONNECT',
        'usuario/self',
        'rol/principal',
        'rol/r',
        'proyecto_usuario/*',
      ]),
    );
    expect(service.filters['proyecto_usuario/*'], contains('usuario = "self"'));
    expect(service.callbacks.keys, isNot(contains('usuario/*')));
    current = snapshot(denials: {'a', 'c'});
    service.callbacks['proyecto_usuario/*']!();
    expect(c.known, false);
    await settle();
    expect(c.snapshot!.permissions, {'b'});
    service.online = false;
    service.disconnected!();
    expect(c.known, false);
    final pending = Completer<AccessSnapshot>();
    service.reader = () => pending.future;
    service.online = true;
    service.callbacks['PB_CONNECT']!();
    await settle();
    expect(c.known, false);
    pending.complete(current);
    await settle();
    expect(c.known, true);
    disposeController(c);
    await settle();
    expect(service.callbacks, isEmpty);
    expect(service.disconnected, isNull);
  });

  test('membership create/update/delete and reconnect replace operational scope with self-only', () async {
    final service = FakeAccessService(PocketBase('http://example.test'));
    AccessSnapshot current = AccessSnapshot(
      user: User.fromRecord(record('self', {'rol': 'principal'})),
      principalRole: Role.fromRecord(record('principal', {
        'nombre_rol': 'LAPTOP',
        'permisos': ['a'],
      })),
      role: Role.fromRecord(record('principal', {
        'nombre_rol': 'LAPTOP',
        'permisos': ['a'],
      })),
    );
    service.reader = () async => current;
    final c = createAccessController(service);
    await c.start();
    expect(c.snapshot!.accountOnly, true);
    expect(c.snapshot!.permissions, isEmpty);
    expect(service.filters['proyecto_usuario/*'], contains('usuario = "self"'));
    for (final action in ['create', 'update', 'delete']) {
      current = action == 'delete'
          ? AccessSnapshot(
              user: current.user,
              principalRole: current.principalRole,
              role: current.principalRole,
            )
          : snapshot(denials: action == 'update' ? {'a'} : {});
      service.callbacks['proyecto_usuario/*']!();
      expect(c.known, false);
      await settle();
      expect(c.known, true);
      expect(c.snapshot!.accountOnly, action == 'delete');
      expect(
        c.snapshot!.permissions,
        action == 'delete'
            ? <String>{}
            : action == 'update'
            ? {'b', 'c'}
            : {'a', 'b', 'c'},
      );
    }
    service.online = false;
    service.disconnected!();
    expect(c.known, false);
    service.online = true;
    service.callbacks['PB_CONNECT']!();
    await settle();
    expect(c.snapshot!.accountOnly, true);
    expect(c.known, true);
    disposeController(c);
  });

  test('role/project change removes stale subscriptions and post-subscribe reread closes race', () async {
    final service = FakeAccessService(PocketBase('http://example.test'));
    var reads = 0;
    service.reader = () async => ++reads == 1
        ? snapshot()
        : snapshot(roleId: 'new-role', projectId: 'new-project');
    final c = createAccessController(service);
    await c.start();
    expect(c.known, true);
    expect(c.snapshot!.role.id, 'new-role');
    expect(service.removed, contains('rol/r'));
    expect(c.snapshot!.project!.id, 'new-project');
    disposeController(c);
  });

  test('403 reset-channel absence does not block known access; old session topics are cleaned before Laptop', () async {
    final adminService = FakeAccessService(PocketBase('http://example.test'))
      ..reader = (() async => snapshot(admin: true))
      ..resetForbidden = true;
    final admin = createAccessController(adminService);
    await admin.start();
    expect(admin.known, isTrue);
    expect(adminService.callbacks.keys, containsAll(['usuario/self', 'rol/principal']));
    disposeController(admin);
    await settle();
    expect(adminService.callbacks, isEmpty);

    final laptopService = FakeAccessService(PocketBase('http://example.test'))
      ..reader = (() async => snapshot(
        permissionCodes: {'PANTALLA_MONITOR'},
        assignedProjects: [Project.fromRecord(record('p', {'nombre_proyecto': 'Proyecto'}))],
        projectIds: ['p'],
      ))
      ..resetForbidden = true;
    final laptop = createAccessController(laptopService);
    await laptop.start();
    expect(laptop.known, isTrue);
    expect(laptop.snapshot!.permissionCodes, {'PANTALLA_MONITOR'});
    expect(adminService.callbacks, isEmpty);
    expect(
      laptopService.callbacks.keys,
      containsAll([
        'usuario/self',
        'rol/principal',
        'rol/r',
        'proyecto/p',
        'proyecto_usuario/*',
        'butaca/*',
      ]),
    );
    disposeController(laptop);
  });

  test('late read after disconnect never enables, late events after dispose are inert', () async {
    final service = FakeAccessService(PocketBase('http://example.test'));
    service.reader = () async => snapshot();
    final c = createAccessController(service);
    await c.start();
    final event = service.callbacks['usuario/self']!;
    final slow = Completer<AccessSnapshot>();
    service.reader = () => slow.future;
    event();
    service.online = false;
    service.disconnected!();
    slow.complete(snapshot());
    await settle();
    expect(c.known, false);
    final count = service.reads;
    disposeController(c);
    event();
    await settle();
    expect(service.reads, count);
  });

  test('una segunda lectura antigua no revoca ni reinicia la sincronización', () async {
    final service = FakeAccessService(PocketBase('http://127.0.0.1'));
    final granted = snapshot(projectIds: ['p']);
    service.reader = () async => granted;
    final controller = createAccessController(service);
    await controller.start();
    final second = Completer<AccessSnapshot>();
    final started = Completer<void>();
    var reads = 0;
    service.reader = () async {
      if (++reads == 1) return granted;
      started.complete();
      return second.future;
    };
    final running = controller.resync();
    await started.future;
    expect(reads, 2);
    service.online = false;
    service.disconnected!();
    second.complete(AccessSnapshot(
      user: granted.user,
      principalRole: granted.principalRole,
      role: granted.principalRole,
    ));
    await running;
    expect(reads, 2);
    expect(controller.snapshot, same(granted));
    expect(controller.known, isFalse);
    expect(controller.error, contains('Conexión interrumpida'));
    disposeController(controller);
  });

  test('late failed read does not replace the disconnect state', () async {
    final service = FakeAccessService(PocketBase('http://example.test'));
    service.reader = () async => snapshot();
    final controller = createAccessController(service);
    await controller.start();
    final slow = Completer<AccessSnapshot>();
    service.reader = () => slow.future;
    service.callbacks['usuario/self']!();
    service.online = false;
    service.disconnected!();
    slow.completeError(StateError('late failure'));
    await settle();
    expect(controller.known, isFalse);
    expect(controller.error, contains('Conexión interrumpida'));
    disposeController(controller);
  });

  for (final failure in ['read', 'subscription']) {
    test('$failure errors are unknown, retry recovers', () async {
      final service = FakeAccessService(PocketBase('http://example.test'));
      service.reader = () async => snapshot();
      service.failRead = failure == 'read';
      service.failWatch = failure == 'subscription';
      final c = createAccessController(service);
      await c.start();
      expect(c.known, false);
      expect(c.error, isNotNull);
      service.failRead = false;
      service.failWatch = false;
      if (failure == 'subscription') {
        await c.start();
      } else {
        await c.resync();
      }
      expect(c.known, true);
      disposeController(c);
    });
  }

  test('catalog read failure stays unknown and succeeds after retry', () async {
    final service = FakeAccessService(PocketBase('http://example.test'));
    service.reader = () async => throw StateError('Permission catalog unavailable');
    final controller = createAccessController(service);
    await controller.start();
    expect(controller.known, isFalse);
    expect(controller.snapshot, isNull);
    expect(controller.error, isNotNull);
    service.reader = () async => snapshot(
      permissionCodes: {'PANTALLA_IMPRESION'},
    );
    await controller.resync();
    expect(controller.known, isTrue);
    expect(controller.snapshot!.permissionCodes, {'PANTALLA_IMPRESION'});
    disposeController(controller);
  });

  testWidgets('selected project maps effective IDs through the catalog with or without BASE', (tester) async {
    expect(
      detectAppPlatform(platform: TargetPlatform.android),
      AppPlatform.androidMobile,
    );
    const monitorId = 'ugjblwflwj29qfe';
    final laptopPermissionIds = [
      for (var i = 0; i < operationRoutes.length; i++)
        operationRoutes[i].permission == 'PANTALLA_MONITOR'
            ? monitorId
            : 'p${i.toString().padLeft(14, '0')}',
    ];
    final permissionRecords = [
      for (var i = 0; i < operationRoutes.length; i++)
        {
          'id': laptopPermissionIds[i],
          'nombre_permiso': operationRoutes[i].permission,
          'codigo_permiso': operationRoutes[i].permission,
        },
    ];

    Future<AccessSnapshot> readRole({
      required String roleName,
      required List<String> rolePermissionIds,
      String? selectedProjectId,
      bool membership = true,
      bool hasBase = true,
      List<String> grants = const [],
      List<String> revocations = const [],
    }) async {
      final pb = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((r) async {
          Object data;
          if (r.url.path.endsWith('/usuario/records/self')) {
            data = {'id': 'self', 'rol': 'principal'};
          } else if (r.url.path.contains('/rol/records/')) {
            data = {
              'id': r.url.pathSegments.last,
              'nombre_rol': roleName,
              'permisos': rolePermissionIds,
            };
          } else if (r.url.path.endsWith('/permiso/records')) {
            data = {
              'items': permissionRecords,
              'page': 1,
              'perPage': 500,
              'totalPages': 1,
              'totalItems': permissionRecords.length,
            };
          } else {
            expect(r.url.path, endsWith('/usuario_roles_permisos/records'));
            final items = [
              if (membership)
                {
                  ...accessRow(
                    roleName: roleName,
                    permissions: rolePermissionIds,
                    count: hasBase ? 1 : 0,
                    membership: null,
                  ),
                  'permisos_adicionales': grants,
                  'permisos_revocados': jsonEncode(revocations),
                },
            ];
            data = {
              'items': items,
              'page': 1,
              'perPage': 500,
              'totalPages': 1,
              'totalItems': items.length,
            };
          }
          return http.Response(jsonEncode(data), 200);
        }),
      );
      pb.authStore.save(
        'e30.${base64Url.encode(utf8.encode(jsonEncode({
          'exp': 4102444800,
          'type': 'auth',
          'id': 'self',
        }))).replaceAll('=', '')}.test',
        record('self'),
      );
      return AccessService(pb).read(selectedProjectId: selectedProjectId);
    }

    final laptop = await readRole(
      roleName: 'LAPTOP',
      rolePermissionIds: laptopPermissionIds,
      selectedProjectId: 'p',
    );
    expect(laptop.projectHasBase, isTrue);
    expect(laptop.role.name, 'LAPTOP');
    expect(
      laptop.permissionCodes,
      operationRoutes.map((route) => route.permission).toSet(),
    );
    expect(laptop.permissionCodes, hasLength(14));

    final ensobrador = await readRole(
      roleName: 'ENSOBRADOR',
      rolePermissionIds: [monitorId],
      selectedProjectId: 'p',
    );
    expect(ensobrador.projectHasBase, isTrue);
    expect(ensobrador.membership?.roleId, isEmpty);
    expect(ensobrador.role.name, 'ENSOBRADOR');
    expect(ensobrador.permissionCodes, {'PANTALLA_MONITOR'});

    final adjusted = await readRole(
      roleName: 'ENSOBRADOR',
      rolePermissionIds: [monitorId],
      selectedProjectId: 'p',
      grants: [laptopPermissionIds.first, monitorId],
      revocations: [monitorId],
    );
    expect(adjusted.permissionCodes, {'PANTALLA_IMPRESION'});

    final accountOnly = await readRole(
      roleName: 'LAPTOP',
      rolePermissionIds: laptopPermissionIds,
    );
    expect(accountOnly.accountOnly, isTrue);
    expect(accountOnly.project, isNull);
    expect(accountOnly.permissionCodes, isEmpty);

    final noMembership = await readRole(
      roleName: 'LAPTOP',
      rolePermissionIds: laptopPermissionIds,
      selectedProjectId: 'p',
      membership: false,
    );
    expect(noMembership.membership, isNull);
    expect(noMembership.role.id, 'principal');
    expect(noMembership.project, isNull);
    expect(noMembership.permissionCodes, isEmpty);

    final wrongProject = await readRole(
      roleName: 'LAPTOP',
      rolePermissionIds: laptopPermissionIds,
      selectedProjectId: 'other',
    );
    expect(wrongProject.membership, isNull);
    expect(wrongProject.permissionCodes, isEmpty);

    final noBase = await readRole(
      roleName: 'ENSOBRADOR',
      rolePermissionIds: [monitorId],
      selectedProjectId: 'p',
      hasBase: false,
    );
    expect(noBase.membership, isNotNull);
    expect(noBase.projectHasBase, isFalse);
    expect(noBase.permissionCodes, {'PANTALLA_MONITOR'});
    expect(noBase.accountOnly, isFalse);

    final routes = authorizedRoutes(operationRoutes, ensobrador.permissionCodes);
    expect(routes.map((route) => route.permission), ['PANTALLA_MONITOR']);
    await tester.pumpWidget(MaterialApp(
      home: SessionPage(
        onLogout: () {},
        role: ensobrador.role.name,
        roleDescription: 'heredado',
        routes: routes,
        onNavigate: (_) {},
      ),
    ));
    expect(find.text('Rol: ENSOBRADOR (heredado)'), findsOneWidget);
    await tester.tap(find.byTooltip('Navegación'));
    await tester.pumpAndSettle();
    expect(find.text('Monitor'), findsOneWidget);
    expect(find.text('Impresión'), findsNothing);
    expect(find.byKey(const ValueKey('PANTALLA_ARCHIVOS')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  test(
    'membership ADMINISTRADOR cannot elevate a non-admin principal',
    () async {
      var queriedMemberships = false;
      var resolvedOverrideRole = false;
      final requests = <String>[];
      final pb = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((r) async {
          requests.add('${r.method} ${r.url.path}');
          Object data;
          if (r.url.path.endsWith('/usuario/records/self')) {
            data = {'id': 'self', 'rol': 'principal'};
          } else if (r.url.path.endsWith('/principal')) {
            data = {'id': 'principal', 'nombre_rol': 'LAPTOP'};
          } else if (r.url.path.endsWith('/override')) {
            resolvedOverrideRole = true;
            data = {'id': 'override', 'nombre_rol': 'ADMINISTRADOR'};
          } else if (r.url.path.endsWith(
            '/usuario_roles_permisos/records',
          )) {
            queriedMemberships = true;
            data = {
              'page': 1,
              'perPage': 500,
              'totalPages': 1,
              'totalItems': 1,
              'items': [
                accessRow(membership: 'override', roleName: 'ADMINISTRADOR'),
              ],
            };
          } else {
            data = {
              'page': 1,
              'perPage': 500,
              'totalPages': 1,
              'totalItems': 1,
              'items': [{'id': 'p'}],
            };
          }
          return http.Response(jsonEncode(data), 200);
        }),
      );
      pb.authStore.save(
        'e30.${base64Url.encode(utf8.encode(jsonEncode({
          'exp': 4102444800,
          'type': 'auth',
          'id': 'self',
        }))).replaceAll('=', '')}.test',
        record('self', {'rol': 'principal'}),
      );
      expect(pb.authStore.record?.id, 'self');
      final service = AuthService(pb);
      expect(await service.resolveProjectRole(), (null, 'LAPTOP'));
      expect(service.principalAdministrator, false);
      expect(pb.authStore.record?.id, 'self');
      expect(pb.authStore.record?.id, 'self');
      await expectLater(
        AccessService(pb).read(selectedProjectId: 'p'),
        throwsA(isA<InvalidProjectRole>()),
      );
      expect(
        requests,
        containsAllInOrder([
          'GET /api/collections/rol/records/principal',
          'GET /api/collections/usuario/records/self',
          'GET /api/collections/rol/records/principal',
          'GET /api/collections/usuario_roles_permisos/records',
          'GET /api/collections/rol/records/override',
        ]),
      );
      expect(queriedMemberships, isTrue);
      expect(resolvedOverrideRole, isTrue);
    },
  );

  testWidgets(
    'principal revocation closes admin and dialogs, disconnect blocks without losing project draft',
    (tester) async {
      final pb = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient(
          (r) async => http.Response(
            jsonEncode({
              'page': 1,
              'perPage': 500,
              'totalPages': 0,
              'totalItems': 0,
              'items': [],
            }),
            200,
          ),
        ),
      );
      final auth = RealtimeTestAuth(pb)..principalAdministrator = true;
      var current = snapshot(admin: true);
      auth.access.reader = () async => current;
      await tester.pumpWidget(
        MaterialApp(
          home: accessPage(
            service: auth,
            platform: AppPlatform.windowsDesktop,
            onLogout: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AdminPage), findsOneWidget);
      final name = find.widgetWithText(TextFormField, 'Nombre del proyecto');
      await tester.enterText(name, 'Borrador de proyecto');
      final top = tester.getRect(find.byType(AdminPage)).top;
      final pending = Completer<AccessSnapshot>();
      auth.access.reader = () => pending.future;
      auth.access.callbacks['usuario/self']!();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byIcon(Icons.sync), findsNothing);
      expect(find.semantics.byLabel('Datos sin verificar'), findsOne);
      expect(find.byTooltip('Navegación').hitTestable(), findsNothing);
      expect(find.byType(AdminPage), findsOneWidget);
      expect(find.text('Borrador de proyecto'), findsOneWidget);
      expect(tester.getRect(find.byType(AdminPage)).top, top);
      expect(
        tester
            .widget<AbsorbPointer>(
              find
                  .ancestor(
                    of: find.byType(AdminPage),
                    matching: find.byType(AbsorbPointer),
                  )
                  .first,
            )
            .absorbing,
        true,
      );
      pending.complete(current);
      auth.access.reader = () async => current;
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.sync), findsNothing);
      expect(find.semantics.byLabel('Datos sin verificar'), findsNothing);
      expect(find.text('Borrador de proyecto'), findsOneWidget);
      auth.access.online = false;
      auth.access.disconnected!();
      await tester.pump();
      expect(find.byIcon(Icons.sync), findsOneWidget);
      expect(find.textContaining('Conexión interrumpida'), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('Conexión interrumpida'), findsOneWidget);
      auth.access.online = true;
      auth.access.callbacks['PB_CONNECT']!();
      await tester.pumpAndSettle();
      expect(find.text('Borrador de proyecto'), findsOneWidget);
      unawaited(
        showDialog<void>(
          context: tester.element(find.byType(AdminPage)),
          builder: (_) => const AlertDialog(title: Text('Editor abierto')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Editor abierto'), findsOneWidget);
      final revoke = Completer<AccessSnapshot>();
      auth.access.reader = () => revoke.future;
      current = snapshot();
      auth.access.callbacks['usuario/self']!();
      await tester.pumpAndSettle();
      expect(find.text('Editor abierto'), findsNothing);
      expect(find.text('Borrador de proyecto'), findsOneWidget);
      expect(find.byTooltip('Navegación').hitTestable(), findsNothing);
      revoke.complete(current);
      await tester.pumpAndSettle();
      expect(find.byType(AdminPage), findsNothing);
      expect(find.text('Editor abierto'), findsNothing);
      expect(find.text('Rol: LAPTOP (heredado)'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      expect(auth.access.disconnected, isNull);
    },
  );

  testWidgets(
    'zero BASE keeps the menu and updates the authorized screen on butaca events',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final paths = <String>[];
      final auth = RealtimeTestAuth(PocketBase('http://example.test',
        httpClientFactory: () => MockClient((req) async {
          paths.add(req.url.path);
          return http.Response(jsonEncode({
            'proyecto': 'Proyecto', 'miembro': 'm', 'rol': 'LAPTOP',
            'impresoras': 2, 'personas': {}, 'bloques': [], 'operaciones': {},
          }), 200);
        }),
      ))
        ..principalAdministrator = false;
      var started = false;
      const longName = 'Proyecto de evaluación extraordinaria de la región Norte';
      auth.access.reader = () async => snapshot(
        projectName: longName,
        projectHasBase: started,
        projectIds: ['p'],
        permissionCodes: {'PANTALLA_IMPRESION'},
      );
      final session = SessionKey(user: 'self', admittedAdmin: false);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authServiceProvider.overrideWithValue(auth),
            platformProvider.overrideWithValue(AppPlatform.windowsDesktop),
            currentSessionProvider.overrideWithValue(session),
          ],
          child: MaterialApp(
            home: AccessPage(
              session: session,
              onLogout: () {},
              adminPageBuilder: buildAdminPage,
              rememberUsername: (_) async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final waiting = find.text('El proyecto aún no ha iniciado.');
      expect(waiting, findsNothing);
      await tester.tap(find.byTooltip('Navegación'));
      await tester.pumpAndSettle();
      expect(find.text('Revisión'), findsNothing);
      await tester.tap(find.text('Impresión'));
      await tester.pumpAndSettle();
      expect(waiting, findsOneWidget);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, longName), findsOneWidget);
      expect(find.byTooltip(longName), findsOneWidget);
      expect(
        tester.getRect(find.text(longName)).right,
        lessThan(tester.getRect(find.text('Impresión')).left),
      );
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Mi perfil'), findsOneWidget);
      expect(find.byTooltip('Cerrar sesión'), findsOneWidget);
      expect(find.byTooltip('Navegación'), findsOneWidget);
      expect(find.text('Trabajo en progreso'), findsNothing);
      expect(find.byIcon(Icons.block), findsNothing);
      expect(find.text('Próximamente'), findsNothing);
      expect(paths, isEmpty);
      started = true;
      auth.access.callbacks['butaca/*']!();
      await tester.pumpAndSettle();
      expect(waiting, findsNothing);
      expect(find.text('Impresión'), findsOneWidget);
      expect(paths.single, '/api/control/proyectos/p/impresion');
      expect(auth.access.filters['proyecto_usuario/*'], 'usuario = "self"');
      expect(auth.access.channel.filters['proyecto_usuario/*'], 'proyecto = "p"');
      expect(auth.access.projections['proyecto_usuario/*'], isNull);
      expect(auth.access.channel.projections['proyecto_usuario/*'], 'id');
      expect(find.byIcon(Icons.block), findsNothing);
      expect(find.text('Próximamente'), findsNothing);
      expect(find.text('Sin tareas visibles.'), findsOneWidget);
      await tester.tap(find.text('Preguntas'));
      await tester.pumpAndSettle();
      auth.access.online = false;
      auth.access.disconnected!();
      await tester.pump();
      expect(find.text('Planilla'), findsOneWidget);
      expect(find.text('Preguntas:'), findsOneWidget);
      expect(find.textContaining('Conexión interrumpida'), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('Conexión interrumpida'), findsOneWidget);
      auth.access.online = true;
      auth.access.callbacks['PB_CONNECT']!();
      await tester.pumpAndSettle();
      expect(paths, hasLength(2));
      expect(find.text('Planilla'), findsOneWidget);
      expect(find.text('Preguntas:'), findsOneWidget);
      expect(
        find.ancestor(
          of: find.text('Preguntas'),
          matching: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.selected == true,
          ),
        ),
        findsOneWidget,
      );
      auth.access.channel.callbacks['proyecto_usuario/*']!();
      auth.access.channel.callbacks['proyecto/p']!();
      await tester.pump(const Duration(milliseconds:250));
      await tester.pumpAndSettle();
      expect(paths, hasLength(3));
      expect(auth.access.filters['proyecto_usuario/*'], 'usuario = "self"');
      expect(find.text('Trabajo en progreso'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'an administrator without admin screens gets the session page, not a crash',
    (tester) async {
      final pb = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient(
          (r) async => http.Response(
            jsonEncode({
              'page': 1,
              'perPage': 500,
              'totalPages': 0,
              'totalItems': 0,
              'items': [],
            }),
            200,
          ),
        ),
      );
      final auth = RealtimeTestAuth(pb)..principalAdministrator = true;
      // Permission drift: the admin role lost both admin screens.
      auth.access.reader = () async =>
          snapshot(admin: true, permissionCodes: {'PANTALLA_DESCONOCIDA'});
      await tester.pumpWidget(
        MaterialApp(
          home: accessPage(
            service: auth,
            platform: AppPlatform.windowsDesktop,
            onLogout: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      // No admin workspace is built (so no default tab is needed); the
      // session page explains the account instead.
      expect(tester.takeException(), isNull);
      expect(find.byType(AdminPage), findsNothing);
      expect(find.byType(SessionPage), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'menu opens the tapped admin tab from an operation area (H1)',
    (tester) async {
      final pb = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient(
          (r) async => http.Response(
            jsonEncode({
              'page': 1,
              'perPage': 500,
              'totalPages': 0,
              'totalItems': 0,
              'items': [],
            }),
            200,
          ),
        ),
      );
      final auth = RealtimeTestAuth(pb)..principalAdministrator = true;
      auth.access.reader = () async => snapshot(
        admin: true,
        permissionCodes: {
          'PANTALLA_PROYECTOS',
          'PANTALLA_USUARIOS',
          'PANTALLA_MONITOR',
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          home: accessPage(
            service: auth,
            platform: AppPlatform.windowsDesktop,
            onLogout: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> go(String title) async {
        await tester.tap(find.byTooltip('Navegación').hitTestable());
        await tester.pumpAndSettle();
        await tester.tap(find.text(title).hitTestable().last);
        await tester.pumpAndSettle();
      }

      await go('Usuarios');
      expect(find.byKey(const Key('users-header')), findsOneWidget);
      final users = tester.element(find.byKey(const Key('users-header')));
      auth.access.disconnected!();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byTooltip('Navegación').hitTestable(), findsNothing);
      expect(find.text('Reintentar'), findsNothing);
      auth.access.callbacks['PB_CONNECT']!();
      await tester.pumpAndSettle();
      expect(tester.element(find.byKey(const Key('users-header'))), same(users));
      await go('Monitor');
      expect(find.byType(WorkInProgressPage), findsOneWidget);
      await go('Proyectos');
      expect(find.byType(WorkInProgressPage), findsNothing);
      expect(find.byKey(const Key('projects-header')), findsOneWidget);
      expect(find.byKey(const Key('users-header')), findsNothing);
      await tester.tap(find.byTooltip('Navegación').hitTestable());
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ListTile>(find.byKey(const ValueKey('PANTALLA_PROYECTOS')))
            .selected,
        isTrue,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'operational navigation preserves visible route when unknown and revokes only its active permission',
    (tester) async {
      final auth = RealtimeTestAuth(PocketBase('http://example.test',
        httpClientFactory: () => MockClient((_) async => http.Response('{}', 403)),
      ))
        ..principalAdministrator = false;
      var current = snapshot(
        permissionCodes: {'PANTALLA_IMPRESION', 'PANTALLA_REVISION'},
      );
      auth.access.reader = () async => current;
      final session = SessionKey(user: 'self', admittedAdmin: false);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authServiceProvider.overrideWithValue(auth),
            platformProvider.overrideWithValue(AppPlatform.windowsDesktop),
            currentSessionProvider.overrideWithValue(session),
          ],
          child: MaterialApp(
            home: AccessPage(
              session: session,
              onLogout: () {},
              adminPageBuilder: buildAdminPage,
              rememberUsername: (_) async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Navegación'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Impresión').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Navegación'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Revisión').last);
      await tester.pumpAndSettle();
      expect(find.text('Revisión'), findsOneWidget);
      expect(find.widgetWithText(AppBar, 'Proyecto'), findsOneWidget);
      expect(find.byType(AccessPage), findsOneWidget);
      expect(auth.access.callbacks, contains('usuario/self'));

      auth.access.online = false;
      auth.access.disconnected!();
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(find.byTooltip('Navegación')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('PANTALLA_REVISION')), findsNothing);
      expect(find.text('Revisión'), findsOneWidget);
      expect(find.widgetWithText(AppBar, 'Proyecto'), findsNothing);
      expect(
        tester
            .widget<AbsorbPointer>(
              find.byKey(const Key('operation-content')),
            )
            .absorbing,
        isTrue,
      );
      await tester.tapAt(tester.getCenter(find.byKey(const Key('operation-content'))));
      expect(find.byKey(const ValueKey('PANTALLA_REVISION')), findsNothing);

      auth.access.online = true;
      // Revoking A must not eject the currently selected B route.
      current = snapshot(permissionCodes: {'PANTALLA_REVISION'});
      auth.access.callbacks['PB_CONNECT']!();
      await tester.pumpAndSettle();
      expect(find.text('Revisión'), findsOneWidget);
      expect(auth.access.callbacks, contains('usuario/self'));
      await tester.tap(find.byTooltip('Navegación'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('PANTALLA_IMPRESION')), findsNothing);
      expect(find.byKey(const ValueKey('PANTALLA_REVISION')), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is WorkInProgressPage &&
              widget.permission == 'PANTALLA_REVISION',
        ),
        findsOneWidget,
      );

      // Revoking B returns to the session profile.
      current = snapshot();
      auth.access.callbacks['usuario/self']!();
      await tester.pumpAndSettle();
      expect(find.text('Revisión'), findsNothing);
      expect(find.text('Sesión iniciada'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'reset notice waits for confirmed membership loss and matches project',
    (tester) async {
      final pb = PocketBase('http://example.test');
      final auth = RealtimeTestAuth(pb)..principalAdministrator = false;
      var member = true;
      AccessSnapshot state() {
        final project = Project.fromRecord(record('p', {'nombre_proyecto': 'Proyecto'}));
        return AccessSnapshot(
          user: User.fromRecord(record('self', {'rol': 'principal'})),
          principalRole: Role.fromRecord(record('principal', {'nombre_rol': 'LAPTOP'})),
          role: Role.fromRecord(record('principal', {'nombre_rol': 'LAPTOP'})),
          project: member ? project : null,
          membership: member
              ? Membership.fromRecord(record('m', {'proyecto': 'p'}))
              : null,
          projectIds: member ? ['p'] : const [],
          assignedProjects: member ? [project] : const [],
          projectHasBase: true,
        );
      }

      auth.access.reader = () async => state();
      final session = SessionKey(user: 'self', admittedAdmin: false);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authServiceProvider.overrideWithValue(auth),
            platformProvider.overrideWithValue(AppPlatform.windowsDesktop),
            currentSessionProvider.overrideWithValue(session),
          ],
          child: ToastificationWrapper(
            child: MaterialApp(
              builder: (context, child) => NoticeHost(child: child!),
              home: AccessPage(
                session: session,
                onLogout: () {},
                adminPageBuilder: buildAdminPage,
                rememberUsername: (_) async {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(auth.access.resetCallback, isNotNull);
      expect(auth.access.callbacks, contains('proyecto_usuario/*'));

      member = false;
      auth.access.callbacks['proyecto_usuario/*']!();
      await tester.pumpAndSettle();
      expect(find.text('Solo perfil personal.'), findsOneWidget);
      expect(
        find.text('El proyecto se reinició. Volviste a tu perfil.'),
        findsNothing,
      );

      auth.access.resetCallback!('otro-proyecto');
      await tester.pumpAndSettle();
      expect(
        find.text('El proyecto se reinició. Volviste a tu perfil.'),
        findsNothing,
      );
      auth.access.resetCallback!('p');
      await tester.pumpAndSettle();
      expect(
        find.text('El proyecto se reinició. Volviste a tu perfil.'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    },
  );
}
