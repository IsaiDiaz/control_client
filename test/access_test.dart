import 'dart:async';
import 'dart:convert';

import 'package:control_client/core/app_providers.dart';
import 'package:control_client/core/app_platform.dart';
import 'package:control_client/features/admin/presentation/admin_page.dart';
import 'package:control_client/features/auth/data/access_service.dart';
import 'package:control_client/features/auth/data/auth_service.dart';
import 'package:control_client/features/auth/presentation/access_page.dart';
import 'package:control_client/core/notices.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:toastification/toastification.dart';

import 'support/access_fake.dart';
import 'support/provider_harness.dart';

RecordModel record(String id, [Map<String, dynamic> data = const {}]) =>
    RecordModel({...data, 'id': id});
AccessSnapshot snapshot({
  bool admin = false,
  String roleId = 'r',
  String projectId = 'p',
  Set<String> denials = const {},
}) => AccessSnapshot(
  user: record('self', {'rol': 'principal'}),
  principalRole: record('principal', {
    'nombre_rol': admin ? 'ADMINISTRADOR' : 'LAPTOP',
    'permisos': ['a'],
  }),
  role: record(roleId, {
    'nombre_rol': admin ? 'ADMINISTRADOR' : 'LAPTOP',
    'permisos': ['a', 'b'],
  }),
  project: admin ? null : record(projectId, {'nombre_proyecto': 'Proyecto'}),
  membership: admin
      ? null
      : record('m', {
          'permisos_adicionales': ['c'],
          'permisos_revocados': denials.toList(),
        }),
);
Future<void> settle() async {
  for (var i = 0; i < 15; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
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
          } else if (r.url.path.endsWith('/proyecto/records/p')) {
            body = {'id': 'p', 'nombre_proyecto': 'Proyecto'};
          } else {
            final membership = r.url.path.contains('/proyecto_usuario/');
            body = {
              'page': 1,
              'perPage': 500,
              'totalPages': 1,
              'totalItems': 1,
              'items': [
                if (membership)
                  {
                    'id': 'm',
                    'usuario': 'self',
                    'proyecto': 'p',
                    'rol': 'alternate',
                    'disponible': false,
                  }
                else
                  {'id': 'p', 'nombre_proyecto': 'Proyecto'},
              ],
            };
          }
          return http.Response(jsonEncode(body), 200);
        }),
      );
      pb.authStore.save('token', record('self'));
      final result = await AccessService(pb).read(selectedProjectId: 'p');
      expect(result.project?.id, 'p');
      expect(result.membership?.id, 'm');
      expect(result.role.id, 'alternate');
    },
  );

  testWidgets(
    'verified principal revocation without project removes admin; transient HTTP error retains blocked draft',
    (tester) async {
      var admin = true;
      var offline = false;
      final pb = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((r) async {
          if (offline) throw http.ClientException('offline');
          final Object body;
          if (r.url.path.endsWith('/usuario/records/self')) {
            body = {'id': 'self', 'rol': admin ? 'admin-role' : 'regular-role'};
          } else if (r.url.path.contains('/rol/records/')) {
            body = {
              'id': admin ? 'admin-role' : 'regular-role',
              'nombre_rol': admin ? 'ADMINISTRADOR' : 'LAPTOP',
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
      offline = true;
      auth.access.callbacks['usuario/self']!();
      await tester.pumpAndSettle();
      expect(find.byType(AdminPage), findsOneWidget);
      expect(find.text('Conservar borrador'), findsOneWidget);
      expect(find.textContaining('Acceso desconocido:'), findsOneWidget);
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
      expect(find.text('Cerrar sesión'), findsWidgets);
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
    final principal = record('principal', {'nombre_rol': 'LAPTOP'});
    service.reader = () async => AccessSnapshot(
      user: record('self'),
      project: record('p'),
      principalRole: principal,
      role: record('member', {
        'nombre_rol': 'ADMINISTRADOR',
        'permisos': ['ADMINISTRADOR'],
      }),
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
      user: record('self', {'rol': 'principal'}),
      principalRole: record('principal', {
        'nombre_rol': 'LAPTOP',
        'permisos': ['a'],
      }),
      role: record('principal', {
        'nombre_rol': 'LAPTOP',
        'permisos': ['a'],
      }),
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

  test('access service resolves optional empty role fallback and overrides via real SDK reads', () async {
    for (final membershipRole in ['', 'override']) {
      final pb = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((r) async {
          Object data;
          if (r.url.path.endsWith('/usuario/records/self')) {
            data = {'id': 'self', 'rol': 'principal'};
          } else if (r.url.path.contains('/rol/records/')) {
            data = {
              'id': r.url.pathSegments.last,
              'nombre_rol': 'LAPTOP',
              'permisos': [membershipRole.isEmpty ? 'a' : 'b'],
            };
          } else if (r.url.path.endsWith('/proyecto/records/p')) {
            data = {'id': 'p', 'nombre_proyecto': 'Proyecto'};
          } else {
            final items = r.url.path.contains('/proyecto_usuario/')
                ? [
                    {
                      'id': 'm',
                      'usuario': 'self',
                      'proyecto': 'p',
                      'rol': membershipRole,
                      'permisos_adicionales': ['c'],
                      'permisos_revocados': ['c'],
                    },
                  ]
                : [
                    {'id': 'p', 'nombre_proyecto': 'Proyecto'},
                  ];
            data = {
              'items': items,
              'page': 1,
              'perPage': 500,
              'totalPages': 1,
              'totalItems': 1,
            };
          }
          return http.Response(jsonEncode(data), 200);
        }),
      );
      pb.authStore.save('token', record('self'));
      final result = await AccessService(pb).read(selectedProjectId: 'p');
      expect(result.administrator, false);
      expect(result.role.id, membershipRole.isEmpty ? 'principal' : 'override');
      expect(result.permissions, {membershipRole.isEmpty ? 'a' : 'b'});
    }
  });

  test(
    'membership ADMINISTRADOR cannot elevate a non-admin principal',
    () async {
      final pb = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((r) async {
          Object data;
          if (r.url.path.endsWith('/usuario/records/self')) {
            data = {'id': 'self', 'rol': 'principal'};
          } else if (r.url.path.endsWith('/principal')) {
            data = {'id': 'principal', 'nombre_rol': 'LAPTOP'};
          } else if (r.url.path.endsWith('/override')) {
            data = {'id': 'override', 'nombre_rol': 'ADMINISTRADOR'};
          } else if (r.url.path.endsWith('/proyecto/records/p')) {
            data = {'id': 'p'};
          } else {
            data = {
              'page': 1,
              'perPage': 500,
              'totalPages': 1,
              'totalItems': 1,
              'items': r.url.path.contains('/proyecto_usuario/')
                  ? [
                      {
                        'id': 'm',
                        'usuario': 'self',
                        'proyecto': 'p',
                        'rol': 'override',
                      },
                    ]
                  : [
                      {'id': 'p'},
                    ],
            };
          }
          return http.Response(jsonEncode(data), 200);
        }),
      );
      pb.authStore.save('token', record('self', {'rol': 'principal'}));
      final service = AuthService(pb);
      expect(await service.resolveProjectRole(), (null, 'LAPTOP'));
      expect(service.principalAdministrator, false);
      await expectLater(
        AccessService(pb).read(selectedProjectId: 'p'),
        throwsStateError,
      );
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
      expect(find.text('Borrador de proyecto'), findsOneWidget);
      auth.access.online = false;
      auth.access.disconnected!();
      await tester.pumpAndSettle();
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
      current = snapshot();
      auth.access.callbacks['usuario/self']!();
      await tester.pumpAndSettle();
      expect(find.byType(AdminPage), findsNothing);
      expect(find.text('Editor abierto'), findsNothing);
      expect(find.text('Rol: LAPTOP'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      expect(auth.access.disconnected, isNull);
    },
  );

  testWidgets(
    'reset notice waits for confirmed membership loss and matches project',
    (tester) async {
      final pb = PocketBase('http://example.test');
      final auth = RealtimeTestAuth(pb)..principalAdministrator = false;
      var member = true;
      AccessSnapshot state() {
        final project = record('p', {'nombre_proyecto': 'Proyecto'});
        return AccessSnapshot(
          user: record('self', {'rol': 'principal'}),
          principalRole: record('principal', {'nombre_rol': 'LAPTOP'}),
          role: record('principal', {'nombre_rol': 'LAPTOP'}),
          project: member ? project : null,
          membership: member ? record('m', {'proyecto': 'p'}) : null,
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
              home: AccessPage(session: session, onLogout: () {}),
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
