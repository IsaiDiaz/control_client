import 'dart:async';
import 'dart:convert';

import 'package:control_client/app.dart' show buildAdminPage;
import 'package:control_client/core/app_platform.dart';
import 'package:control_client/core/app_providers.dart';
import 'package:control_client/core/theme/app_theme.dart';
import 'package:control_client/features/access/data/access_service.dart';
import 'package:control_client/features/access/presentation/access_page.dart';
import 'package:control_client/features/admin/application/users_controller.dart';
import 'package:control_client/features/admin/data/project_service.dart';
import 'package:control_client/features/admin/data/user_service.dart';
import 'package:control_client/features/admin/presentation/users_directory.dart';

import 'support/access_fake.dart';
import 'support/provider_harness.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';

const _roles = [
  {
    'id': 'laptop',
    'nombre_rol': 'LAPTOP',
    'permisos': ['print', 'deny'],
  },
  {
    'id': 'supervisor',
    'nombre_rol': 'SUPERVISOR',
    'permisos': ['extra'],
  },
  {'id': 'admin', 'nombre_rol': 'ADMINISTRADOR', 'permisos': []},
];
Map<String, dynamic> _user(int i) => {
  'id': 'user$i',
  'nombre_usuario': 'USER${(i + 1).toString().padLeft(2, '0')}',
  'primer_nombre': 'Nombre$i',
  'segundo_nombre': 'Segundo nombre',
  'primer_apellido': 'Apellido compuesto$i',
  'segundo_apellido': 'Segundo apellido',
  'carnet_identidad': i < 2 ? '12345678' : 'CI${i}123456',
  'rol': i < 10 ? 'laptop' : 'supervisor',
  'password': 'NEVER_SHOW_SECRET',
};
final _users = List.generate(20, _user);

http.Response _json(Object body) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  200,
  headers: {'content-type': 'application/json'},
);
http.Response _list(
  List<Map<String, dynamic>> items, {
  int page = 1,
  int perPage = 500,
  int? total,
}) => _json({
  'items': items,
  'page': page,
  'perPage': perPage,
  'totalPages': ((total ?? items.length) / perPage).ceil(),
  'totalItems': total ?? items.length,
});

UserService _service(
  List<http.Request> requests, {
  Future<void> Function()? beforeUsers,
  Future<void> Function()? beforeAssignment,
  Future<http.Response> Function(String)? occupancy,
  bool allowMembershipPatch = false,
  bool allowUserPatch = false,
  String membershipRole = '',
  List<Map<String, dynamic>>? users,
  List<Map<String, dynamic>>? assignments,
  bool allowAssignmentCreate = false,
  bool uncertainAssignment = false,
  bool allowUserCreate = false,
  bool ambiguousFirstUserCreate = false,
  bool rejectCi = false,
  String otherProjectName = 'Proyecto Sur',
}) {
  final list = users ?? _users;
  final pb = PocketBase(
    'http://example.test',
    httpClientFactory: () => MockClient((r) async {
      requests.add(r);
      if (allowUserCreate &&
          r.method == 'POST' &&
          r.url.path.endsWith('/usuario/records')) {
        if (ambiguousFirstUserCreate &&
            requests.where((request) => request.method == 'POST').length == 1) {
          return http.Response('{}', 500);
        }
        if (rejectCi) {
          // PocketBase's answer to the unique index on usuario.carnet_identidad.
          return http.Response(
            jsonEncode({
              'status': 400,
              'message': 'Failed to create record.',
              'data': {
                'carnet_identidad': {
                  'code': 'validation_not_unique',
                  'message': 'Value must be unique.',
                },
              },
            }),
            400,
          );
        }
        final created = <String, dynamic>{
          'id': 'created',
          ...jsonDecode(r.body) as Map<String, dynamic>,
        };
        list.add(created);
        return _json(created);
      }
      if (allowAssignmentCreate &&
          r.method == 'POST' &&
          r.url.path.endsWith('/proyecto_usuario/records')) {
        await beforeAssignment?.call();
        if (uncertainAssignment) return http.Response('{}', 500);
        final body = jsonDecode(r.body) as Map<String, dynamic>;
        final created = {'id': 'new${requests.length}', ...body};
        assignments?.add(created);
        return _json(created);
      }
      if (allowMembershipPatch &&
          r.method == 'PATCH' &&
          r.url.path.contains('/proyecto_usuario/')) {
        final id = r.url.pathSegments.last;
        return _json({
          ...assignments?.firstWhere((m) => m['id'] == id) ??
              {
                'id': id,
                'usuario': id.replaceFirst('membership-', ''),
                'proyecto': 'project',
              },
          ...jsonDecode(r.body),
        });
      }
      if (allowUserPatch &&
          r.method == 'PATCH' &&
          r.url.path.contains('/usuario/')) {
        return _json({
          ...list.firstWhere((u) => u['id'] == r.url.pathSegments.last),
          ...jsonDecode(r.body),
        });
      }
      if (assignments != null &&
          r.url.path.contains('/proyecto_usuario/records/')) {
        final id = r.url.pathSegments.last;
        if (r.method == 'GET') {
          return _json(assignments.firstWhere((m) => m['id'] == id));
        }
        if (r.method == 'DELETE') {
          assignments.removeWhere((m) => m['id'] == id);
          return http.Response('', 204);
        }
      }
      if (r.method != 'GET') {
        throw StateError('Pending action attempted a write');
      }
      final path = r.url.path;
      if (path.endsWith('/ocupacion')) {
        final project = r.url.pathSegments[3];
        expect(path, '/api/control/proyectos/$project/ocupacion');
        return occupancy == null
            ? _json({'ocupados': []})
            : await occupancy(project);
      }
      if (path.endsWith('/usuario/records')) {
        await beforeUsers?.call();
        final params = r.url.queryParameters;
        final idsOnly = params['fields'] == 'id';
        if (!idsOnly && params['perPage'] != '50') {
          return _list(list);
        }
        final filter = params['filter'] ?? '';
        final ids = RegExp(r'\bid = "([^"]+)"')
            .allMatches(filter)
            .map((m) => m.group(1)!)
            .toSet();
        final term = filter.contains(' ~ "')
            ? (jsonDecode(
                '"${filter.split(' ~ "').last.split('"').first}"',
              ) as String).toLowerCase()
            : '';
        final matches =
            list.where((user) {
              if (ids.isNotEmpty && !ids.contains(user['id'])) return false;
              if (term.isEmpty) return true;
              final role = _roles
                  .where((r) => r['id'] == user['rol'])
                  .firstOrNull;
              return [
                    'carnet_identidad',
                    'primer_nombre',
                    'segundo_nombre',
                    'primer_apellido',
                    'segundo_apellido',
                    'nombre_usuario',
                  ].any(
                    (field) => (user[field] ?? '')
                        .toString()
                        .toLowerCase()
                        .contains(term),
                  ) ||
                  (role?['nombre_rol'] ?? '').toString().toLowerCase().contains(
                    term,
                  );
            }).toList()..sort(
              (a, b) => (a['nombre_usuario'] as String).compareTo(
                b['nombre_usuario'] as String,
              ),
            );
        if (idsOnly) {
          return _list([
            for (final u in matches) {'id': u['id']},
          ]);
        }
        final number = int.parse(params['page'] ?? '1');
        final start = (number - 1) * 50;
        return _list(
          matches.skip(start).take(50).toList(),
          page: number,
          perPage: 50,
          total: matches.length,
        );
      }
      if (path.contains('/usuario/records/')) {
        return _json(list.firstWhere((u) => u['id'] == path.split('/').last));
      }
      if (path.endsWith('/proyecto/records')) {
        return _list([
          {'id': 'project', 'nombre_proyecto': 'Proyecto Norte'},
          {'id': 'other-project', 'nombre_proyecto': otherProjectName},
        ]);
      }
      if (path.endsWith('/rol/records')) return _list(_roles);
      if (path.contains('/rol/records/')) {
        return _json(
          _roles.firstWhere((role) => role['id'] == path.split('/').last),
        );
      }
      if (path.endsWith('/permiso/records')) {
        return _list([
          {'id': 'print', 'nombre_permiso': 'Impresión'},
          {'id': 'deny', 'nombre_permiso': 'Revisión'},
          {'id': 'extra', 'nombre_permiso': 'Consulta de observaciones'},
        ]);
      }
      if (path.endsWith('/proyecto_usuario/records')) {
        if (assignments != null) {
          final filter = r.url.queryParameters['filter'] ?? '';
          return _list(
            assignments
                .where(
                  (m) =>
                      (!filter.contains('usuario =') ||
                          filter.contains('"${m['usuario']}"') ||
                          filter.contains("'${m['usuario']}'")) &&
                      (!filter.contains('proyecto =') ||
                          filter.contains('"${m['proyecto']}"') ||
                          filter.contains("'${m['proyecto']}'")),
                )
                .toList(),
          );
        }
        final filter = r.url.queryParameters['filter'] ?? '';
        return _list([
          for (final user in list)
            if (!filter.contains('usuario =') ||
                filter.contains('"${user['id']}"') ||
                filter.contains("'${user['id']}'"))
              {
                'id': 'membership-${user['id']}',
                'usuario': user['id'],
                'proyecto': 'project',
                'rol': membershipRole,
                'permisos_adicionales': ['extra'],
                'permisos_revocados': ['deny'],
              },
        ]);
      }
      throw StateError('Unexpected request $path');
    }),
  );
  // Un token vencido o mal formado cerraría la sesión de la cuenta.
  final payload = base64Url.encode(
    utf8.encode(
      jsonEncode({'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600}),
    ),
  );
  pb.authStore.save(
    'header.$payload.signature',
    RecordModel({'id': 'own-admin', 'rol': 'admin'}),
  );
  return UserService(pb);
}

Future<void> _mount(
  WidgetTester tester,
  Size size,
  List<http.Request> requests, {
  double scale = 1,
  Future<void> Function()? beforeUsers,
  Future<http.Response> Function(String)? occupancy,
  bool disableAnimations = true,
  bool allowMembershipPatch = false,
  bool allowUserPatch = false,
  String membershipRole = '',
  List<Map<String, dynamic>>? users,
  List<Map<String, dynamic>>? assignments,
  bool allowAssignmentCreate = false,
  bool allowUserCreate = false,
  bool ambiguousFirstUserCreate = false,
  bool rejectCi = false,
  String otherProjectName = 'Proyecto Sur',
  AppPlatform platform = AppPlatform.unsupported,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: appTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
          disableAnimations: disableAnimations,
        ),
        child: child!,
      ),
      home: usersPage(
        platform: platform,
        service: _service(
          requests,
          beforeUsers: beforeUsers,
          occupancy: occupancy,
          allowMembershipPatch: allowMembershipPatch,
          allowUserPatch: allowUserPatch,
          membershipRole: membershipRole,
          users: users ?? _users,
          assignments: assignments,
          allowAssignmentCreate: allowAssignmentCreate,
          allowUserCreate: allowUserCreate,
          ambiguousFirstUserCreate: ambiguousFirstUserCreate,
          rejectCi: rejectCi,
          otherProjectName: otherProjectName,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _select(WidgetTester tester) async {
  final action = find.byKey(const ValueKey('account-user0'));
  await tester.ensureVisible(action);
  await tester.tap(action);
  await tester.pumpAndSettle();
}

Future<void> _open(WidgetTester tester) async {
  expect(find.byKey(const Key('user-account-page')), findsOneWidget);
}

Future<void> _section(WidgetTester tester, String name) async {
  await tester.tap(find.byKey(Key('account-section-$name')));
  await tester.pumpAndSettle();
}

final _projectPicker = find.widgetWithText(
  DropdownButtonFormField<String>,
  'Proyecto',
);

Future<void> _membership(WidgetTester tester) async {
  await _section(tester, 'projects');
  final project = _projectPicker;
  await tester.ensureVisible(project);
  await tester.tap(project);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Proyecto Norte').last);
  await tester.pumpAndSettle();
}

/// Texto que explica el estado de implementación y no debe aparecer en pantalla.
final _implementationText = RegExp(
  r'Vista previa|VISTA PREVIA|[Pp]endiente|selección local|implementad|no están conectados|borrador local',
);

Finder _row(int index) => find.byKey(ValueKey('user-row-user$index'));

void main() {
  testWidgets('reopening a clean account patches only the filtered project', (
    tester,
  ) async {
    final requests = <http.Request>[];
    await _mount(
      tester,
      const Size(1440, 900),
      requests,
      users: [_user(0)],
      allowMembershipPatch: true,
      assignments: [
        for (final id in ['project', 'other-project'])
          {'id': 'm-$id', 'usuario': 'user0', 'proyecto': id, 'disponible': true},
      ],
    );
    Future<void> open(String name, String id) async {
      await tester.tap(find.byKey(const Key('directory-project')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(name).last);
      await tester.pumpAndSettle();
      await _select(tester);
      await _section(tester, 'projects');
      expect(tester.state<FormFieldState<String>>(_projectPicker).value, id);
    }

    await open('Proyecto Norte', 'project');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await open('Proyecto Sur', 'other-project');
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    // Una reverificación de acceso cierra la ficha sin descartar el borrador.
    Navigator.popUntil(tester.element(_projectPicker), (route) => route.isFirst);
    await tester.pumpAndSettle();
    await open('Proyecto Norte', 'other-project');
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isFalse,
    );
    await tester.tap(find.byKey(const Key('save-membership')));
    await tester.pumpAndSettle();
    expect(
      requests.where((r) => r.method == 'PATCH').single.url.pathSegments.last,
      'm-other-project',
    );
  });

  testWidgets('a stalled refresh allows reload without another POST', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final stalled = Completer<void>();
    var hold = false;
    await _mount(
      tester,
      const Size(1440, 900),
      requests,
      users: [_user(0)],
      assignments: [],
      allowAssignmentCreate: true,
      beforeUsers: () async {
        if (hold) await stalled.future;
      },
    );
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.byKey(const Key('directory-project')));
    await tap(find.text('Proyecto Sur').last);
    await tap(find.widgetWithText(OutlinedButton, 'Agregar personas'));
    await tap(find.byKey(const ValueKey('eligible-user0')));
    await tap(find.text('Confirmar (1)'));
    hold = true;
    await tester.tap(find.text('Confirmar'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpAndSettle();
    expect(find.textContaining('Pulsa Recargar'), findsOneWidget);
    hold = false;
    await tap(find.byTooltip('Recargar'));
    expect(find.text('USER01'), findsOneWidget);
    expect(find.textContaining('Pulsa Recargar'), findsNothing);
    await tap(find.byKey(const Key('directory-project')));
    await tap(find.text('Proyecto Norte').last);
    stalled.complete();
    await tester.pumpAndSettle();
    expect(find.text('USER01'), findsNothing);
    expect(requests.where((r) => r.method == 'POST'), hasLength(1));
  });

  testWidgets('uncertain project assignment survives picker but not session', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final service = _service(
      requests,
      users: [_user(0), _user(1)],
      assignments: [],
      allowAssignmentCreate: true,
      uncertainAssignment: true,
    );
    final auth = RealtimeTestAuth(service.client)
      ..principalAdministrator = true;
    final role = Role.fromRecord(RecordModel(_roles.last));
    final snapshot = AccessSnapshot(
      user: User.fromRecord(service.client.authStore.record!),
      principalRole: role,
      role: role,
      project: null,
      membership: null,
      permissionCodes: {'PANTALLA_PROYECTOS'},
    );
    auth.access.reader = () async => snapshot;
    final session = SessionKey(user: snapshot.user.id, admittedAdmin: true);
    final next = SessionKey(user: session.user, admittedAdmin: true);
    Future<void> mount(SessionKey current, SessionKey displayed) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authServiceProvider.overrideWithValue(auth),
            platformProvider.overrideWithValue(AppPlatform.windowsDesktop),
            currentSessionProvider.overrideWithValue(current),
          ],
          child: MaterialApp(
            key: ObjectKey(displayed),
            theme: appTheme,
            home: AccessPage(
              session: displayed,
              onLogout: () {},
              adminPageBuilder: buildAdminPage,
              rememberUsername: (_) async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> select(String id, {bool north = false}) async {
      final add = find.byTooltip('Agregar personas al proyecto');
      await tap(north ? add.first : add.last);
      await tap(find.byKey(ValueKey('eligible-$id')));
      await tap(find.text('Confirmar (1)'));
    }

    await mount(session, session);
    final page = find.byType(AccessPage);
    final container = ProviderScope.containerOf(
      tester.element(page),
      listen: false,
    );
    final posts = requests.where((r) => r.method == 'POST');
    for (var attempt = 0; attempt < 2; attempt++) {
      await select('user0');
      await tap(find.text('Confirmar'));
      expect(
        find.textContaining('No se pudo verificar asignación'),
        findsOneWidget,
      );
      expect(posts, hasLength(1));
      await tap(find.text('Cancelar'));
      await tester.pump();
      expect(container.read(usersProvider(session).exists), isFalse);
    }

    await select('user0', north: true);
    await tap(find.text('Confirmar'));
    expect(posts, hasLength(2));
    await tap(find.text('Cancelar'));
    await select('user1');
    await tap(find.text('Confirmar'));
    expect(posts, hasLength(3));
    await tap(find.text('Cancelar'));

    await select('user1', north: true);
    await mount(next, session);
    expect(container.read(currentSessionProvider), same(next));
    await tap(find.text('Confirmar'));
    expect(posts, hasLength(3));
    await tap(find.text('Cancelar'));
    await mount(next, next);
    await select('user0');
    await tap(find.text('Confirmar'));
    expect(posts, hasLength(4));
  });

  for (final scenario in ['direct', 'after Users', 'load error']) {
    testWidgets('project picker loads delayed users: $scenario', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final requests = <http.Request>[];
      final gate = Completer<void>();
      var failLoad = scenario == 'load error';
      final service = _service(
        requests,
        beforeUsers: () async {
          await gate.future;
          if (failLoad) throw StateError('Directory unavailable');
        },
        users: [_user(0), _user(1), _user(2)],
        assignments: [
          {'id': 'm', 'usuario': 'user0', 'proyecto': 'other-project'},
        ],
        allowAssignmentCreate: true,
      );
      final auth = RealtimeTestAuth(service.client)
        ..principalAdministrator = true;
      final role = Role.fromRecord(RecordModel(_roles.last));
      auth.access.reader = () async => AccessSnapshot(
        user: User.fromRecord(service.client.authStore.record!),
        principalRole: role,
        role: role,
        project: null,
        membership: null,
        permissionCodes: {'PANTALLA_PROYECTOS', 'PANTALLA_USUARIOS'},
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme,
          home: accessPage(
            service: auth,
            platform: AppPlatform.windowsDesktop,
            onLogout: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      bool requestedUsers() =>
          requests.any((r) => r.url.path.endsWith('/usuario/records'));
      expect(requestedUsers(), isFalse);
      if (scenario == 'after Users') {
        gate.complete();
        for (final tab in ['PANTALLA_USUARIOS', 'PANTALLA_PROYECTOS']) {
          await tester.tap(find.byTooltip('Navegación'));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(ValueKey(tab)));
          await tester.pumpAndSettle();
        }
      }
      final add = find.byTooltip('Agregar personas al proyecto').last;
      final position = tester.getCenter(add);
      await tester.tapAt(position);
      await tester.tapAt(position);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(requestedUsers(), isTrue);
      if (!gate.isCompleted) {
        expect(find.byKey(const Key('select-visible')), findsNothing);
        gate.complete();
      }
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('users-picker'), skipOffstage: false),
        findsOneWidget,
      );
      if (failLoad) {
        expect(
          find.text('No se pudo cargar la lista de usuarios.'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('select-visible')), findsNothing);
        failLoad = false;
        await tester.tap(find.text('Cancelar'));
        await tester.pumpAndSettle();
        await tester.tap(add);
        await tester.pumpAndSettle();
      }
      expect(find.text('Agregar personas a proyecto: "Proyecto Sur"'), findsOneWidget);
      expect(find.byKey(const ValueKey('eligible-user0')), findsNothing);
      final candidate = find.byKey(const ValueKey('eligible-user1'));
      await tester.tap(candidate);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(find.text('Confirmar (0)'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Buscar usuarios elegibles'),
        'USER02',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('eligible-user2')), findsNothing);
      await tester.tap(candidate);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirmar (1)'));
      await tester.pumpAndSettle();
      expect(requests.where((r) => r.method == 'POST'), isEmpty);
      await tester.tap(find.text('Confirmar'));
      await tester.pumpAndSettle();
      final post = requests.singleWhere((r) => r.method == 'POST');
      expect(jsonDecode(post.body), containsPair('proyecto', 'other-project'));
      expect(jsonDecode(post.body), containsPair('usuario', 'user1'));
      expect(find.byKey(const Key('users-picker')), findsNothing);
    });
  }

  for (final ending in ['answered', 'forced close', 'no answer']) {
    testWidgets('project picker while saving: $ending', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final requests = <http.Request>[];
      final gate = Completer<void>();
      final service = _service(
        requests,
        beforeAssignment: () => gate.future,
        users: [_user(0), _user(1), _user(2)],
        assignments: [],
        allowAssignmentCreate: true,
      );
      final auth = RealtimeTestAuth(service.client)
        ..principalAdministrator = true;
      final role = Role.fromRecord(RecordModel(_roles.last));
      auth.access.reader = () async => AccessSnapshot(
        user: User.fromRecord(service.client.authStore.record!),
        principalRole: role,
        role: role,
        permissionCodes: {'PANTALLA_PROYECTOS'},
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme,
          home: accessPage(
            service: auth,
            platform: AppPlatform.windowsDesktop,
            onLogout: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      final picker = find.byKey(const Key('users-picker'));
      final posts = requests.where((r) => r.method == 'POST');
      await tester.tap(find.byTooltip('Agregar personas al proyecto').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('select-visible')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirmar (3)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirmar'));
      await tester.pumpAndSettle();
      expect(posts, hasLength(1));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(picker, findsOneWidget);
      if (ending == 'no answer') {
        await tester.pump(requestTimeout);
        await tester.pumpAndSettle();
        // Uno queda bloqueado, el resto nunca se envió; se puede volver a
        // salir.
        expect(posts, hasLength(1));
        expect(
          find.textContaining('No se pudo verificar asignación: USER01.'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Fallidos: USER02, USER03.'),
          findsOneWidget,
        );
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(picker, findsNothing);
      }
      if (ending == 'forced close') {
        Navigator.of(tester.element(picker)).popUntil((r) => r.isFirst);
        await tester.pumpAndSettle();
      }
      gate.complete();
      await tester.pumpAndSettle();
      expect(picker, findsNothing);
      expect(posts, hasLength(ending == 'answered' ? 3 : 1));
    });
  }

  test('Spanish names, natural document, role labels and visible projects', () {
    final people = [
      for (final (id, surname, ci, role) in [
        ('1', 'Oca', 'AB10', 'a'),
        ('2', 'Ñu', 'AB002', 'z'),
        ('3', 'Núñez', 'AB100000000000000000000', 'a'),
        ('4', 'Álvarez', 'AB1', 'z'),
      ])
        User.fromRecord(RecordModel({
          'id': id,
          'primer_apellido': surname,
          'carnet_identidad': ci,
          'primer_nombre': 'Ana',
          'rol': role,
        })),
    ];
    final state = UsersState(
      census: people.reversed.toList(),
      roles: [
        Role.fromRecord(RecordModel({'id': 'z', 'nombre_rol': 'Área'})),
        Role.fromRecord(RecordModel({'id': 'a', 'nombre_rol': 'Ventas'})),
      ],
      projects: [
        Project.fromRecord(RecordModel({'id': 'p', 'nombre_proyecto': 'Centro'})),
        Project.fromRecord(RecordModel({'id': 'q', 'nombre_proyecto': 'Sur'})),
      ],
      assignments: [
        for (final (id, project, free) in [
          ('1', 'q', false),
          ('1', 'p', false),
          ('2', 'p', true),
          ('3', 'q', true),
        ])
          Membership.fromRecord(RecordModel({'usuario': id, 'proyecto': project, 'disponible': free})),
      ],
    );
    String ids(UsersColumn column, {bool asc = true, String? project}) => state
        .copyWith(
          order: (column: column, ascending: asc),
          projectFilter: project,
        )
        .orderedMatches(null)
        .map((u) => u.id)
        .join();
    expect(ids(UsersColumn.name), '4321');
    expect(ids(UsersColumn.document), '4213');
    expect(ids(UsersColumn.role), '2413');
    expect(ids(UsersColumn.role, asc: false), '1324');
    expect(state.scopeLabel('1'), 'Centro, Sur');
    expect(ids(UsersColumn.scope), '2134');
    expect(ids(UsersColumn.scope, project: 'p'), '21');
    expect(ids(UsersColumn.scope, project: 'p', asc: false), '12');
  });

  for (final width in [1440.0, 800.0, 560.0]) {
    testWidgets('adaptive toolbar and persistent summary at $width', (
      tester,
    ) async {
      await _mount(
        tester,
        Size(width, 1200),
        [],
        scale: width == 560 ? 1.6 : 1,
        disableAnimations: width != 800,
      );
      final wide = width > 1024;
      final project = tester.getRect(
        find.byKey(const Key('directory-project')),
      );
      final search = tester.getRect(find.byKey(const Key('users-search')));
      final reload = find.byTooltip('Recargar');
      final create = tester.getRect(
        find.widgetWithText(FilledButton, 'Crear usuario'),
      );
      final upload = tester.getRect(
        find.widgetWithText(OutlinedButton, 'Importar Excel'),
      );
      final download = tester.getRect(
        find.widgetWithText(OutlinedButton, 'Exportar Excel'),
      );
      expect(tester.getSize(reload).shortestSide, greaterThanOrEqualTo(48));
      expect(search.right, lessThan(tester.getRect(reload).left));
      expect(upload.width, closeTo(download.width, .01));
      expect(upload.height, download.height);
      if (wide) {
        expect(project.right, lessThan(search.left));
        expect(create.width, closeTo(upload.width, .1));
        expect(create.height, upload.height);
      } else {
        expect(project.bottom, lessThan(search.top));
        expect(create.width, project.width);
        expect(create.bottom, lessThan(upload.top));
      }
      if (width == 560) {
        expect(download.top, greaterThan(upload.bottom));
      } else {
        expect(download.top, upload.top);
      }
      await tester.tap(
        find.byTooltip(wide ? 'Ocultar roles' : 'Mostrar roles'),
      );
      await tester.pumpAndSettle();
      await tester.tap(reload);
      await tester.pumpAndSettle();
      expect(
        find.byTooltip(wide ? 'Mostrar roles' : 'Ocultar roles'),
        findsOneWidget,
      );
      expect(find.text('Total'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('global sort before grouping, search and native arrows', (
    tester,
  ) async {
    final requests = <http.Request>[];
    await _mount(
      tester,
      const Size(1440, 900),
      requests,
      users: [
        for (var i = 0; i < 55; i++)
          {..._user(i), 'carnet_identidad': 'A00${55 - i}'},
      ],
      assignments: [
        for (var i = 0; i < 20; i++)
          {
            'id': 'm$i',
            'proyecto': 'project',
            'usuario': 'user$i',
            'disponible': i == 19,
          },
      ],
    );
    DataTable table() => tester.widget<DataTable>(find.byType(DataTable));
    expect(table().sortColumnIndex, isNull);
    expect(table().columns.first.onSort, isNull);
    expect(table().columns.last.onSort, isNull);
    final vertical = tester
        .widgetList<Scrollbar>(find.byType(Scrollbar))
        .map((s) => s.controller)
        .whereType<ScrollController>()
        .firstWhere((c) => c.hasClients && c.position.axis == Axis.vertical);
    vertical.jumpTo(300);
    await tester.pump();
    table().columns[2].onSort!(2, true);
    await tester.pumpAndSettle();
    expect(vertical.offset, 0);
    expect(table().sortColumnIndex, 2);
    expect(table().sortAscending, isTrue);
    expect(table().rows.first.key, const ValueKey('user-row-user54'));
    await tester.ensureVisible(find.text('Siguiente'));
    await tester.tap(find.text('Siguiente'));
    await tester.pumpAndSettle();
    expect(table().rows.first.key, const ValueKey('user-row-user4'));
    await tester.tap(find.text('CI'));
    await tester.pumpAndSettle();
    expect(table().sortAscending, isFalse);
    expect(table().rows.first.key, const ValueKey('user-row-user0'));
    expect(find.text('Grupo 1 de 2'), findsOneWidget);
    await tester.tap(find.text('Usuario'));
    await tester.pumpAndSettle();
    expect(table().sortAscending, isTrue);
    await tester.enterText(find.byKey(const Key('users-search')), 'supervisor');
    await tester.pump(searchDebounce);
    await tester.pumpAndSettle();
    expect(table().rows, hasLength(45));
    expect(table().sortColumnIndex, 3);
    expect(
      requests
          .lastWhere((r) => r.url.queryParameters['fields'] == 'id')
          .url
          .queryParameters['filter'],
      contains('rol.nombre_rol ~'),
    );
    await tester.ensureVisible(find.byKey(const Key('directory-project')));
    await tester.tap(
      find.descendant(
        of: find.byType(DataTable),
        matching: find.text('Proyecto'),
      ),
    );
    await tester.pumpAndSettle();
    expect(table().sortColumnIndex, 5);
    await tester.tap(find.byKey(const Key('directory-project')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Proyecto Norte').last);
    await tester.pumpAndSettle();
    expect(table().sortColumnIndex, isNull);
    expect(find.text('Pausa manual'), findsOneWidget);
    await tester.tap(find.text('Pausa manual'));
    await tester.pumpAndSettle();
    expect(table().rows, hasLength(10));
    expect(table().rows.first.key, const ValueKey('user-row-user19'));
    expect(
      find.descendant(
        of: find.byKey(const Key('users-summary')),
        matching: find.text('20'),
      ),
      findsOneWidget,
    );
    expect(
      requests.where((r) => r.url.path.contains('/usuario/records/')),
      isEmpty,
    );
    final action = find.byKey(const ValueKey('account-user19'));
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(
      requests.any((r) => r.url.path.endsWith('/usuario/records/user19')),
      isTrue,
    );
    await _open(tester);
  });
  testWidgets(
    'membership switches reflect unknown values and save availability',
    (tester) async {
      await _mount(
        tester,
        const Size(1440, 900),
        [],
        users: [_user(0)],
        assignments: [
          {
            'id': 'm',
            'usuario': 'user0',
            'proyecto': 'project',
            'disponible': true,
          },
        ],
      );
      await _select(tester);
      await _membership(tester);
      final available = find.widgetWithText(
        SwitchListTile,
        'Permitir nuevas asignaciones',
      );
      expect(tester.widget<SwitchListTile>(available).onChanged, isNotNull);
      expect(find.text('En pausa'), findsNothing);
      final dot = find.byTooltip('Cambios sin guardar');
      expect(dot, findsNothing);
      await tester.ensureVisible(available);
      await tester.tap(available);
      await tester.pumpAndSettle();
      expect(find.text('En pausa'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('account-section-projects')),
          matching: dot,
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('invalid membership role disables availability and save', (
    tester,
  ) async {
    await _mount(
      tester,
      const Size(1440, 900),
      [],
      users: [_user(0)],
      assignments: [
        {
          'id': 'm',
          'usuario': 'user0',
          'proyecto': 'project',
          'rol': 'admin',
          'disponible': true,
        },
      ],
    );
    await _select(tester);
    await _membership(tester);
    for (final label in ['Permitir nuevas asignaciones']) {
      expect(
        tester
            .widget<SwitchListTile>(find.widgetWithText(SwitchListTile, label))
            .onChanged,
        isNull,
      );
    }
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('save-membership')))
          .onPressed,
      isNull,
    );
  });

  testWidgets('an edited account asks before its draft is lost', (
    tester,
  ) async {
    final requests = <http.Request>[];
    await _mount(
      tester,
      const Size(1440, 900),
      requests,
      users: [_user(0), _user(1)],
    );
    final page = find.byKey(const Key('user-account-page'));
    final question = find.byType(AlertDialog);
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.text('USER01'));
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Primer nombre'),
      'Sin guardar',
    );
    await tester.pump();
    await tap(find.byTooltip('Volver a Usuarios'));
    // Solo nombra lo que se perdería.
    expect(
      find.textContaining('sin guardar en: Datos personales.'),
      findsOneWidget,
    );
    await tap(find.text('Seguir editando'));
    expect(page, findsOneWidget);
    // Una nueva verificación de acceso cierra la página: el borrador se
    // anuncia y nunca se descarta sin preguntar.
    final kept = find.textContaining('Sus cambios sin guardar se conservan');
    expect(kept, findsNothing);
    Navigator.popUntil(tester.element(page), (route) => route.isFirst);
    await tester.pumpAndSettle();
    expect(kept, findsOneWidget);
    final reads = requests.length;
    await tap(find.text('USER02'));
    expect(question, findsOneWidget);
    await tap(find.text('Cancelar'));
    expect(requests, hasLength(reads));
    await tap(find.byKey(const ValueKey('account-user0')));
    expect(find.widgetWithText(TextFormField, 'Sin guardar'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(find.widgetWithText(FilledButton, 'Salir sin guardar'));
    expect(kept, findsNothing);
    await tap(find.text('USER02'));
    expect(question, findsNothing);
    expect(page, findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'USER02'), findsOneWidget);
    expect(find.text('Sin guardar'), findsNothing);
  });

  testWidgets(
    'changing project loads its membership and asks only to discard edits',
    (tester) async {
      await _mount(
        tester,
        const Size(1440, 900),
        [],
        users: [_user(0)],
        assignments: [
          {
            'id': 'a',
            'usuario': 'user0',
            'proyecto': 'project',
            'disponible': true,
          },
          {
            'id': 'b',
            'usuario': 'user0',
            'proyecto': 'other-project',
            'rol': 'supervisor',
            'disponible': false,
          },
        ],
      );
      await _select(tester);
      await _section(tester, 'projects');
      final question = find.text('Cambiar proyecto');
      Future<void> choose(String name) async {
        await tester.tap(_projectPicker);
        await tester.pumpAndSettle();
        await tester.tap(find.text(name).last);
        await tester.pumpAndSettle();
      }

      void expectShown(String project, String role, {required bool available}) {
        String? value(Finder field) =>
            tester.state<FormFieldState<String>>(field).value;
        expect(value(_projectPicker), project);
        expect(
          value(
            find.widgetWithText(
              DropdownButtonFormField<String>,
              'Rol en este proyecto',
            ),
          ),
          role,
        );
        expect(
          tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
          available,
        );
      }

      expectShown('project', '', available: true);
      await choose('SUPERVISOR · En pausa');
      expect(question, findsNothing);
      expectShown('other-project', 'supervisor', available: false);
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      await choose('Proyecto Norte');
      expect(question, findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expectShown('other-project', 'supervisor', available: true);
      await choose('Proyecto Norte');
      await tester.tap(find.text('Confirmar'));
      await tester.pumpAndSettle();
      expectShown('project', '', available: true);
      await choose('Proyecto Sur');
      expect(question, findsNothing);
      expectShown('other-project', 'supervisor', available: false);
    },
  );

  for (final size in [const Size(800, 1280), const Size(1024, 768)]) {
    testWidgets('scroll reaches last account action and last row on $size', (
      tester,
    ) async {
      await _mount(tester, size, [], users: List.generate(50, _user));
      final bars = tester.widgetList<Scrollbar>(find.byType(Scrollbar));
      final horizontal = bars
          .firstWhere(
            (s) =>
                s.controller?.hasClients == true &&
                s.controller!.position.axis == Axis.horizontal,
          )
          .controller!;
      final vertical = bars
          .firstWhere(
            (s) =>
                s.controller?.hasClients == true &&
                s.controller!.position.axis == Axis.vertical,
          )
          .controller!;
      expect(horizontal.position.maxScrollExtent, greaterThan(0));
      expect(vertical.position.maxScrollExtent, greaterThan(0));
      horizontal.jumpTo(horizontal.position.maxScrollExtent);
      vertical.jumpTo(vertical.position.maxScrollExtent);
      await tester.pumpAndSettle();
      final last = find.byKey(const ValueKey('account-user49'));
      expect(last, findsOneWidget);
      final directory = tester.getRect(find.byType(UsersDirectory));
      expect(tester.getRect(last).right, lessThanOrEqualTo(directory.right));
      expect(tester.getRect(last).bottom, lessThanOrEqualTo(directory.bottom));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('returning to Usuarios resumes project occupancy immediately', (
    tester,
  ) async {
    var reads = 0;
    final service = _service(
      [],
      users: [{..._user(0), 'rol': 'supervisor'}],
      occupancy: (_) async => _json({
        'ocupados': ++reads == 1 ? [] : ['membership-user0'],
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: adminPage(
          service: ProjectService(service.client),
          onLogout: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> navigate(String permission) async {
      await tester.tap(find.byTooltip('Navegación'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey(permission)));
      await tester.pumpAndSettle();
    }

    await navigate('PANTALLA_USUARIOS');
    await tester.tap(find.byKey(const Key('directory-project')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Proyecto Norte').last);
    await tester.pumpAndSettle();
    expect(find.text('LIBRE'), findsOneWidget);
    await navigate('PANTALLA_PROYECTOS');
    await tester.pump(const Duration(seconds: 20));
    expect(reads, 1);
    await navigate('PANTALLA_USUARIOS');
    expect(reads, 2);
    expect(find.text('OCUPADO'), findsOneWidget);
  });

  testWidgets('occupancy follows only current project, not manual pause', (
    tester,
  ) async {
    final old = Completer<http.Response>();
    final calls = <String>[];
    final membership = <String, dynamic>{
      'id': 'south',
      'usuario': 'user0',
      'proyecto': 'other-project',
      'disponible': true,
    };
    await _mount(
      tester,
      const Size(1440, 900),
      [],
      users: [{..._user(0), 'rol': 'supervisor'}],
      assignments: [
        {'id': 'north', 'usuario': 'user0', 'proyecto': 'project'},
        membership,
      ],
      occupancy: (project) async {
        calls.add(project);
        if (project == 'project') return old.future;
        return switch (calls.length) {
          2 || 3 => _json({'ocupados': ['south']}),
          4 => http.Response('{}', 403),
          5 => _json({'ocupados': [null]}),
          _ => _json({'ocupados': []}),
        };
      },
    );
    Future<void> choose(String label) async {
      await tester.tap(find.byKey(const Key('directory-project')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    expect(calls, isEmpty);
    expect(find.text('Ocupación'), findsNothing);
    await choose('Proyecto Norte');
    expect(find.text('LIBRE'), findsNothing);
    await choose('Proyecto Sur');
    old.complete(_json({'ocupados': []}));
    await tester.pumpAndSettle();
    expect(calls, ['project', 'other-project']);
    expect(find.text('OCUPADO'), findsOneWidget);
    expect(find.text('SIN PAUSA'), findsOneWidget);
    membership['disponible'] = false;
    await tester.tap(find.byTooltip('Recargar'));
    await tester.pumpAndSettle();
    expect(find.text('EN PAUSA'), findsOneWidget);
    expect(find.text('OCUPADO'), findsOneWidget);
    for (var i = 0; i < 2; i++) {
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(find.text('LIBRE'), findsNothing);
      expect(find.text('OCUPADO'), findsNothing);
      expect(find.text('—'), findsOneWidget);
    }
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.text('LIBRE'), findsOneWidget);
    expect(find.text('EN PAUSA'), findsOneWidget);
    await choose('Todos los usuarios');
    await tester.pump(const Duration(seconds: 20));
    expect(calls, hasLength(6));
    expect(find.text('Ocupación'), findsNothing);
  });

  testWidgets(
    'project switch scopes summary and rows without a global project',
    (tester) async {
      await _mount(
        tester,
        const Size(1024, 768),
        [],
        users: [_user(0), _user(1), _user(2)],
        assignments: [
          {'id': 'a', 'usuario': 'user0', 'proyecto': 'project'},
          {
            'id': 'b',
            'usuario': 'user1',
            'proyecto': 'other-project',
            'disponible': false,
          },
          {'id': 'c', 'usuario': 'user1', 'proyecto': 'project'},
        ],
      );
      await tester.tap(find.byKey(const Key('directory-project')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Proyecto Norte').last);
      await tester.pumpAndSettle();
      var table = tester.widget<DataTable>(
        find.byKey(const Key('users-table')),
      );
      expect(
        table.columns.map(
          (column) => column.label is Text ? (column.label as Text).data : null,
        ),
        containsAll(['Pausa manual', 'Ocupación']),
      );
      expect(
        table.columns.map(
          (column) =>
              (column.label is Text ? (column.label as Text).data : null),
        ),
        isNot(contains('Proyecto')),
      );
      expect(
        table.rows.map((r) => r.key),
        containsAll([
          const ValueKey('user-row-user0'),
          const ValueKey('user-row-user1'),
        ]),
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('users-summary')),
          matching: find.text('2'),
        ),
        findsWidgets,
      );
      await tester.tap(find.byKey(const Key('directory-project')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Proyecto Sur').last);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<DataTable>(find.byKey(const Key('users-table')))
            .rows
            .map((r) => r.key),
        [const ValueKey('user-row-user1')],
      );
      expect(find.text('EN PAUSA'), findsOneWidget);
      expect(find.text('LIBRE'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('users-summary')),
          matching: find.text('1'),
        ),
        findsWidgets,
      );
      await tester.tap(find.byKey(const Key('directory-project')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Todos los usuarios').last);
      await tester.pumpAndSettle();
      table = tester.widget<DataTable>(find.byKey(const Key('users-table')));
      expect(
        table.columns.map(
          (column) => column.label is Text ? (column.label as Text).data : null,
        ),
        contains('Proyecto'),
      );
      expect(
        table.columns.map(
          (column) => column.label is Text ? (column.label as Text).data : null,
        ),
        isNot(contains('Ocupación')),
      );
      expect(
        table.rows.map((r) => r.key),
        containsAll([
          const ValueKey('user-row-user0'),
          const ValueKey('user-row-user1'),
          const ValueKey('user-row-user2'),
        ]),
      );
      final projectColumn = table.columns.indexWhere(
        (column) =>
            column.label is Text && (column.label as Text).data == 'Proyecto',
      );
      expect(
        table.rows
            .map(
              (row) =>
                  (row.cells[projectColumn].child as SizedBox).child as Text,
            )
            .map((text) => text.data),
        containsAll(['Proyecto Norte', 'Proyecto Norte, Proyecto Sur', '—']),
      );
    },
  );

  testWidgets('user chooses a project and sees unknown membership status', (
    tester,
  ) async {
    await _mount(
      tester,
      const Size(800, 1280),
      [],
      users: [_user(0)],
      assignments: [
        {'id': 'a', 'usuario': 'user0', 'proyecto': 'project'},
      ],
    );
    expect(find.byKey(const Key('users-table')), findsOneWidget);
    await tester.tap(find.byKey(const Key('directory-project')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Proyecto Norte').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('users-table')), findsOneWidget);
    expect(find.text('Pausa manual'), findsOneWidget);
    expect(find.text('—'), findsWidgets);
  });

  testWidgets('export project with a long name fits and can be selected', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final longName = 'Proyecto ${'muy largo ' * 30}';
    await _mount(
      tester,
      const Size(1024, 768),
      requests,
      scale: 1.6,
      platform: AppPlatform.macosDesktopDev,
      otherProjectName: longName,
    );
    await tester.tap(find.text('Exportar Excel'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog).last;
    final field = find.byKey(const Key('export-project'));
    expect(
      tester.widget<AlertDialog>(dialog).backgroundColor,
      appTheme.colorScheme.surface,
    );
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.tap(find.text(longName).last);
    await tester.pumpAndSettle();
    expect(tester.state<FormFieldState<String>>(field).value, 'other-project');
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Cancelar').last);
    await tester.pumpAndSettle();
    expect(requests.where((r) => r.method != 'GET'), isEmpty);
  });

  testWidgets('users directory assigns the selection to the chosen project', (
    tester,
  ) async {
    final requests = <http.Request>[];
    await _mount(
      tester,
      const Size(1440, 900),
      requests,
      users: [_user(0), _user(1), _user(2)],
      assignments: [],
      allowAssignmentCreate: true,
    );
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    final assign = find.widgetWithText(OutlinedButton, 'Agregar personas');
    expect(tester.widget<OutlinedButton>(assign).onPressed, isNull);
    await tap(find.byKey(const Key('directory-project')));
    await tap(find.text('Proyecto Sur').last);
    await tap(assign);
    await tap(find.byKey(const ValueKey('eligible-user0')));
    await tester.enterText(
      find.widgetWithText(TextField, 'Buscar usuarios elegibles'),
      'USER02',
    );
    await tester.pumpAndSettle();
    // Suma solo a quien está en pantalla, sin perder al que oculta el filtro.
    await tap(find.byKey(const Key('select-visible')));
    await tap(find.text('Confirmar (2)'));
    expect(find.textContaining('De ellos, 1 no está visible'), findsOneWidget);
    expect(requests.where((r) => r.method == 'POST'), isEmpty);
    await tap(find.text('Confirmar'));
    final sent = [
      for (final r in requests)
        if (r.method == 'POST') jsonDecode(r.body) as Map<String, dynamic>,
    ];
    expect(sent.map((b) => b['usuario']), unorderedEquals(['user0', 'user1']));
    expect(sent.map((b) => b['proyecto']).toSet(), {'other-project'});
    expect(find.byKey(const Key('users-picker')), findsNothing);
    expect(
      tester
          .widget<DataTable>(find.byKey(const Key('users-table')))
          .rows
          .map((r) => r.key),
      unorderedEquals(const [
        ValueKey('user-row-user0'),
        ValueKey('user-row-user1'),
      ]),
    );
  });

  testWidgets(
    'unassigned users appear globally but not in a project directory',
    (tester) async {
      await _mount(
        tester,
        const Size(1440, 900),
        [],
        users: [
          {..._user(0), 'disponible': true},
          {..._user(1), 'disponible': false},
        ],
        assignments: [],
      );
      expect(
        tester
            .widget<DataTable>(find.byKey(const Key('users-table')))
            .rows
            .map((r) => r.key),
        containsAll([
          const ValueKey('user-row-user0'),
          const ValueKey('user-row-user1'),
        ]),
      );
      expect(find.text('OCUPADO'), findsNothing);
      final filter = find.byKey(const Key('directory-project'));
      await tester.tap(filter);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Proyecto Sur').last);
      await tester.pumpAndSettle();
      expect(find.text('Sin resultados.'), findsOneWidget);
    },
  );

  testWidgets(
    'global has unknown status; selected project shows only its statuses',
    (tester) async {
      await _mount(
        tester,
        const Size(1440, 900),
        [],
        users: [_user(0)],
        assignments: [
          {
            'id': 'mp',
            'usuario': 'user0',
            'proyecto': 'project',
            'disponible': true,
          },
          {
            'id': 'mq',
            'usuario': 'user0',
            'proyecto': 'other-project',
            'disponible': false,
          },
        ],
      );
      expect(find.text('LIBRE'), findsNothing);
      expect(find.text('OCUPADO'), findsNothing);
      expect(find.textContaining('Proyecto Norte'), findsOneWidget);
      expect(find.textContaining('Proyecto Sur'), findsOneWidget);
      await tester.tap(find.byKey(const Key('directory-project')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Proyecto Sur').last);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('users-table')),
          matching: find.text('Proyecto'),
        ),
        findsNothing,
      );
      expect(find.text('Pausa manual'), findsOneWidget);
      expect(find.text('EN PAUSA'), findsOneWidget);
      expect(find.text('LIBRE'), findsOneWidget);
    },
  );

  testWidgets(
    'unavailable membership role shows unknown permissions, not fake zero or denial; explicit fallback recovers',
    (tester) async {
      final requests = <http.Request>[];
      await _mount(
        tester,
        const Size(1440, 900),
        requests,
        membershipRole: 'missing-role',
      );
      await _select(tester);
      await _open(tester);
      await _membership(tester);
      expect(find.byKey(const Key('user-account-page')), findsOneWidget);
      expect(find.textContaining(_implementationText), findsNothing);
      expect(find.text('Heredado del rol'), findsNothing);
      expect(find.text('Permitido'), findsNothing);
      final save = find.byKey(const Key('save-membership'));
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      final role = find.widgetWithText(
        DropdownButtonFormField<String>,
        'Rol en este proyecto',
      );
      await tester.ensureVisible(role);
      await tester.tap(role);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rol principal (LAPTOP)').last);
      await tester.pumpAndSettle();
      expect(find.text('Heredado del rol'), findsNWidgets(2));
      expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
      expect(requests.every((r) => r.method == 'GET'), true);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'tablet rotation preserves literal search, selection, identity draft and permission overrides',
    (tester) async {
      final requests = <http.Request>[];
      await _mount(tester, const Size(1024, 768), requests);
      await _select(tester);
      await _open(tester);
      await _membership(tester);
      final permission = find.byKey(
        const ValueKey('permission-override-print'),
      );
      await tester.ensureVisible(permission);
      await tester.tap(permission);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Permitir').last);
      await tester.pumpAndSettle();
      final readCount = requests.length;
      tester.view.physicalSize = const Size(800, 1280);
      await tester.pumpAndSettle();
      expect(
        tester.widget<DropdownButton<PermissionOverride>>(permission).value,
        PermissionOverride.allow,
      );
      await _section(tester, 'data');
      final name = find.widgetWithText(TextFormField, 'Primer nombre');
      await tester.enterText(name, 'Borrador conservado');
      tester.view.physicalSize = const Size(1024, 768);
      await tester.pumpAndSettle();
      expect(find.text('Borrador conservado'), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(find.widgetWithText(TextFormField, 'CI'))
            .initialValue,
        '12345678',
      );
      await _section(tester, 'projects');
      expect(
        tester.widget<DropdownButton<PermissionOverride>>(permission).value,
        PermissionOverride.allow,
      );
      expect(requests.length, readCount);
      expect(requests.every((r) => r.method == 'GET'), true);
      expect(tester.takeException(), isNull);
      // La búsqueda remota no pierde la selección.
      await tester.tap(find.byTooltip('Volver a Usuarios'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Salir sin guardar'));
      await tester.pumpAndSettle();
      final search = find.byKey(const Key('users-search'));
      await tester.enterText(search, r'literal %_');
      await tester.pump(searchDebounce);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(search).controller!.text, r'literal %_');
      expect(_row(0), findsNothing);
      expect(find.text('Sin resultados.'), findsOneWidget);
      await tester.enterText(search, '');
      await tester.pump(searchDebounce);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<DataTable>(find.byKey(const Key('users-table')))
            .rows
            .map((r) => r.key),
        contains(const ValueKey('user-row-user0')),
      );
      expect(requests.length, greaterThan(readCount));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'matrix explicit allow survives role change, saves partial membership and restores only on confirmation',
    (tester) async {
      final requests = <http.Request>[];
      await _mount(
        tester,
        const Size(1440, 900),
        requests,
        allowMembershipPatch: true,
      );
      await _select(tester);
      await _open(tester);
      await _membership(tester);
      final permission = find.byKey(
        const ValueKey('permission-override-print'),
      );
      await tester.ensureVisible(permission);
      await tester.tap(permission);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Permitir').last);
      await tester.pumpAndSettle();
      expect(
        tester.widget<DropdownButton<PermissionOverride>>(permission).value,
        PermissionOverride.allow,
      );
      final role = find.widgetWithText(
        DropdownButtonFormField<String>,
        'Rol en este proyecto',
      );
      await tester.ensureVisible(role);
      await tester.tap(role);
      await tester.pumpAndSettle();
      await tester.tap(find.text('SUPERVISOR').last);
      await tester.pumpAndSettle();
      expect(
        tester.widget<DropdownButton<PermissionOverride>>(permission).value,
        PermissionOverride.allow,
      );
      final save = find.byKey(const Key('save-membership'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(
        jsonDecode(requests.singleWhere((r) => r.method == 'PATCH').body),
        {
          'rol': 'supervisor',
          'permisos_adicionales': ['extra', 'print'],
          'permisos_revocados': ['deny'],
        },
      );
      final restore = find.text('Restaurar herencia');
      await tester.ensureVisible(restore);
      await tester.tap(restore);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<DropdownButton<PermissionOverride>>(permission).value,
        PermissionOverride.allow,
      );
      await tester.tap(restore);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirmar'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<DropdownButton<PermissionOverride>>(permission).value,
        PermissionOverride.inherit,
      );
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(jsonDecode(requests.where((r) => r.method == 'PATCH').last.body), {
        'permisos_adicionales': [],
        'permisos_revocados': [],
      });
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  group('lista completa', () {
    final roles = [
      Role.fromRecord(RecordModel({..._roles[0]})),
      Role.fromRecord(RecordModel({..._roles[1]})),
      Role.fromRecord(RecordModel({..._roles[2]})),
      Role.fromRecord(RecordModel({'id': 'other', 'nombre_rol': 'INVITADO'})),
    ];
    final many = [
      for (var i = 0; i < 60; i++)
        {..._user(i), 'rol': 'laptop', 'disponible': true},
      for (var i = 60; i < 120; i++)
        {..._user(i), 'rol': 'supervisor', 'disponible': false},
    ];
    UsersState state({
      List<User> users = const [],
      String search = '',
      int group = 0,
    }) => UsersState(
      users: users,
      census: users,
      roles: roles,
      search: search,
      group: group,
      projectFilter: 'project',
      assignments: [
        for (final user in users)
          Membership.fromRecord(RecordModel({'usuario': user.id, 'proyecto': 'project'})),
      ],
    );

    test(
      'summary counts every user by catalog role; total is not the shown group',
      () {
        final s = state(users: many.map((u) => User.fromRecord(RecordModel(u))).toList());
        expect(s.roleCounts, {
          'laptop': 60,
          'supervisor': 60,
          'admin': 0,
          'other': 0,
        });
        expect(s.visibleUsers.length, 120);
        expect(usersGroupSize, 50);
      },
    );

    test(
      'summary keeps the original role order and lists unknown roles last',
      () {
        expect(
          state().orderedRoles.map((r) => r.name),
          ['ADMINISTRADOR', 'LAPTOP', 'SUPERVISOR', 'INVITADO'],
        );
      },
    );

    test('table sorts by role and then by usuario', () {
      final s = state(
        users: [
          User.fromRecord(RecordModel({
            ..._user(0),
            'rol': 'supervisor',
            'nombre_usuario': 'B',
          })),
          User.fromRecord(RecordModel({..._user(1), 'rol': 'laptop', 'nombre_usuario': 'Z'})),
          User.fromRecord(RecordModel({..._user(2), 'rol': 'admin', 'nombre_usuario': 'A'})),
          User.fromRecord(RecordModel({
            ..._user(3),
            'rol': 'supervisor',
            'nombre_usuario': 'A',
          })),
          User.fromRecord(RecordModel({..._user(4), 'rol': 'other'})),
        ],
      );
      expect(s.sortedUsers.map((u) => u.username), [
        'A',
        'A',
        'B',
        'Z',
        'USER05',
      ]);
    });

    test('search displays only the page returned by the server', () {
      final page = [User.fromRecord(RecordModel(many[70]))];
      expect(
        state(users: page, search: 'ci70123456').filteredUsers.single.id,
        'user70',
      );
      expect(state(users: [], search: 'no existe').filteredUsers, isEmpty);
    });

    test('groups use server total and display only current page', () {
      final s0 = state(users: many.take(50).map((u) => User.fromRecord(RecordModel(u))).toList())
          .copyWith(total: 120);
      expect(s0.groupCount, 3);
      expect(s0.visibleUsers.length, 50);
      final s2 = state(
        users: many.skip(100).map((u) => User.fromRecord(RecordModel(u))).toList(),
        group: 2,
      ).copyWith(total: 120);
      expect(s2.visibleUsers.length, 20);
      expect(s2.visibleUsers.map((u) => u.id), contains('user100'));
      final one = state(
        users: [User.fromRecord(RecordModel(many[70]))],
        search: 'ci70',
      ).copyWith(total: 1);
      expect(one.groupCount, 1);
      expect(one.visibleUsers.single.id, 'user70');
    });

    test('availability labels handle unknown values', () {
      expect(stateLabel(true, yes: 'LIBRE', no: 'OCUPADO'), 'LIBRE');
      expect(stateLabel(false, yes: 'LIBRE', no: 'OCUPADO'), 'OCUPADO');
      for (final missing in [null, 'true', 1]) {
        expect(stateLabel(missing, yes: 'LIBRE', no: 'OCUPADO'), '—');
      }
    });

    test(
      'repeated CI is detected on the whole list, never on an empty document',
      () {
        final s = state(
          users: [
            User.fromRecord(RecordModel({'id': 'a', 'carnet_identidad': '1'})),
            User.fromRecord(RecordModel({'id': 'b', 'carnet_identidad': '1'})),
            User.fromRecord(RecordModel({'id': 'c', 'carnet_identidad': '2'})),
            User.fromRecord(RecordModel({'id': 'd', 'carnet_identidad': ''})),
            User.fromRecord(RecordModel({'id': 'e', 'carnet_identidad': ''})),
          ],
        );
        expect(s.duplicateDocuments, {'1'});
      },
    );
  });

  testWidgets('summary, table groups, search and states work on the full list', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final users = [
      for (var i = 0; i < 120; i++)
        {
          ..._user(i),
          'rol': i < 60 ? 'laptop' : 'supervisor',
          'disponible': i % 3 == 0 ? false : true,
        },
      // Un CI repetido fuera del primer grupo solo se detecta con la lista completa.
      {
        ..._user(0),
        'id': 'duplicate',
        'nombre_usuario': 'USER_DUP',
        'rol': 'admin',
      },
    ];
    await _mount(
      tester,
      const Size(1440, 900),
      requests,
      users: users,
      assignments: [
        for (final (i, u) in users.indexed)
          {
            'id': 'membership$i',
            'usuario': u['id'],
            'proyecto': 'project',
            'disponible': u['disponible'],
          },
      ],
    );
    DataTable table() =>
        tester.widget<DataTable>(find.byKey(const Key('users-table')));

    expect(find.byKey(const Key('users-header')), findsOneWidget);
    Finder summaryText(String text) => find.descendant(
      of: find.byKey(const Key('users-summary')),
      matching: find.text(text),
    );
    expect(summaryText('LAPTOP'), findsOneWidget);
    expect(summaryText('SUPERVISOR'), findsOneWidget);
    expect(summaryText('ADMINISTRADOR'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('summary-role-laptop')),
        matching: find.text('60'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('users-summary')),
        matching: find.text('121'),
      ),
      findsOneWidget,
    );
    expect(table().rows.length, usersGroupSize);
    expect(find.text('Grupo 1 de 3'), findsOneWidget);
    expect(find.text('121'), findsOneWidget);

    // El servidor pagina por usuario; dentro de cada página se ordena por rol.
    expect(
      table().rows.map((r) => (r.key! as ValueKey<String>).value).take(3),
      ['user-row-user99', 'user-row-user100', 'user-row-user101'],
    );

    // Sin proyecto seleccionado no se atribuyen estados de una membresía.
    expect(find.text('LIBRE'), findsNothing);
    expect(find.text('OCUPADO'), findsNothing);
    await tester.tap(find.byKey(const Key('directory-project')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Proyecto Norte').last);
    await tester.pumpAndSettle();
    // Estados: color de celda + texto.
    expect(find.text('LIBRE'), findsWidgets);
    expect(find.text('SIN PAUSA'), findsWidgets);
    expect(find.text('EN PAUSA'), findsNWidgets(17));
    // Estados negativos usan fondo de atención; CI repetido conserva el acento.
    expect(
      find.descendant(
        of: find.byKey(const Key('users-table')),
        matching: find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox &&
              (w.decoration as BoxDecoration?)?.color ==
                  const Color(0xFFF8DBDE),
        ),
      ),
      findsNWidgets(find.text('EN PAUSA').evaluate().length),
    );

    await tester.ensureVisible(find.text('Siguiente'));
    await tester.tap(find.text('Siguiente'));
    await tester.pumpAndSettle();
    expect(find.text('Grupo 2 de 3'), findsOneWidget);
    expect(find.text('51'), findsOneWidget);
    expect(find.text('121'), findsOneWidget);
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Siguiente'))
          .onPressed,
      isNotNull,
    );

    final search = find.byKey(const Key('users-search'));
    await tester.enterText(search, 'ci70123456');
    await tester.pump(searchDebounce);
    await tester.pumpAndSettle();
    expect(table().rows.length, 1);
    expect(find.text('Grupo 1 de 1'), findsOneWidget);
    await tester.enterText(search, 'supervisor');
    await tester.pump(searchDebounce);
    await tester.pumpAndSettle();
    expect(table().rows.length, usersGroupSize);
    await tester.enterText(search, 'usuario que no existe');
    await tester.pump(searchDebounce);
    await tester.pumpAndSettle();
    expect(find.text('Sin resultados.'), findsOneWidget);
    expect(find.text('Sin grupos'), findsOneWidget);
    await tester.enterText(search, '');
    await tester.pump(searchDebounce);
    await tester.pumpAndSettle();
    expect(find.text('Grupo 1 de 3'), findsOneWidget);
    expect(find.textContaining(_implementationText), findsNothing);
    expect(requests.every((r) => r.method == 'GET'), true);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('repeated CI is highlighted in the CI cell only', (tester) async {
    await _mount(tester, const Size(1440, 900), []);
    expect(find.text('12345678'), findsNWidgets(2));
    expect(
      find.descendant(
        of: find.byKey(const Key('users-table')),
        matching: find.byWidgetPredicate(
          (w) => w is Icon && w.semanticLabel == 'CI repetido',
        ),
      ),
      findsNWidgets(2),
    );
    await tester.pumpWidget(const SizedBox());
  });

  for (final size in [
    const Size(1440, 900),
    const Size(1280, 800),
    const Size(1024, 768),
    const Size(800, 1280),
  ]) {
    testWidgets(
      'workspace ${size.width}x${size.height}: mosaic header, one summary box, selection and separate account page',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final requests = <http.Request>[];
        await _mount(tester, size, requests);
        expect(find.byKey(const Key('users-header')), findsOneWidget);
        expect(find.byKey(const Key('users-summary')), findsOneWidget);
        expect(find.byKey(const Key('user-account-page')), findsNothing);
        expect(find.byKey(const Key('users-table')), findsOneWidget);
        final directory = tester.getRect(find.byType(UsersDirectory));
        final summary = tester.getRect(find.byKey(const Key('users-summary')));
        final search = tester.getRect(find.byKey(const Key('users-search')));
        final table = tester.getRect(find.byKey(const Key('users-table')));
        expect(summary.bottom, lessThanOrEqualTo(directory.top));
        expect(search.bottom, lessThanOrEqualTo(summary.top));
        expect(table.top, greaterThanOrEqualTo(search.bottom));
        final bars = tester
            .widgetList<Scrollbar>(find.byType(Scrollbar))
            .where((s) => s.controller?.hasClients == true);
        expect(
          bars.any(
            (s) =>
                s.controller!.position.axis == Axis.vertical &&
                s.controller!.position.maxScrollExtent > 0,
          ),
          true,
        );
        if (size.width <= 1024) {
          expect(
            bars.any(
              (s) =>
                  s.controller!.position.axis == Axis.horizontal &&
                  s.controller!.position.maxScrollExtent > 0,
            ),
            true,
          );
        }
        await _select(tester);
        expect(find.byKey(const Key('user-account-page')), findsOneWidget);
        await _open(tester);
        expect(
          tester
              .widget<TextFormField>(find.widgetWithText(TextFormField, 'CI'))
              .initialValue,
          '12345678',
        );
        expect(
          tester
              .widget<TextFormField>(
                find.widgetWithText(TextFormField, 'Nombre de usuario'),
              )
              .initialValue,
          'USER01',
        );
        expect(
          find.widgetWithText(DropdownButtonFormField<String>, 'Rol principal'),
          findsOneWidget,
        );
        await _membership(tester);
        expect(find.text('Heredado del rol'), findsNWidgets(2));
        expect(find.text('No heredado'), findsOneWidget);
        expect(find.textContaining(_implementationText), findsNothing);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        expect(FocusManager.instance.primaryFocus, isNotNull);
        expect(requests.every((r) => r.method == 'GET'), true);
        expect(tester.takeException(), isNull);
        semantics.dispose();
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'unavailable actions on ${size.width}x${size.height} are disabled with a brief notice and send nothing',
      (tester) async {
        final requests = <http.Request>[];
        await _mount(tester, size, requests);
        for (final label in ['Importar Excel', 'Exportar Excel']) {
          final button = find.widgetWithText(OutlinedButton, label);
          expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
          expect(
            tester
                .widget<Tooltip>(
                  find
                      .ancestor(of: button, matching: find.byType(Tooltip))
                      .first,
                )
                .message,
            'No disponible en esta plataforma',
          );
        }
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Crear usuario'),
              )
              .onPressed,
          isNotNull,
        );
        await _select(tester);
        await _open(tester);
        expect(find.text('Estados y disponibilidad'), findsNothing);
        expect(
          tester
              .widget<TextFormField>(
                find.widgetWithText(TextFormField, 'Nueva contraseña'),
              )
              .enabled,
          true,
        );
        expect(find.textContaining(_implementationText), findsNothing);
        expect(find.textContaining('NEVER_SHOW_SECRET'), findsNothing);
        expect(requests.where((r) => r.method != 'GET'), isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('Windows desktop enables import and export', (tester) async {
    await _mount(
      tester,
      const Size(1280, 800),
      <http.Request>[],
      platform: AppPlatform.windowsDesktop,
    );
    final import = find.widgetWithText(OutlinedButton, 'Importar Excel');
    final export = find.widgetWithText(OutlinedButton, 'Exportar Excel');
    expect(tester.widget<OutlinedButton>(import).onPressed, isNotNull);
    expect(tester.widget<OutlinedButton>(export).onPressed, isNotNull);
    expect(
      tester
          .widget<Tooltip>(
            find.ancestor(of: import, matching: find.byType(Tooltip)).first,
          )
          .message,
      'Importar usuarios desde Excel',
    );
    expect(
      tester
          .widget<Tooltip>(
            find.ancestor(of: export, matching: find.byType(Tooltip)).first,
          )
          .message,
      'Exportar Excel',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Android enables import and keeps export disabled', (
    tester,
  ) async {
    await _mount(
      tester,
      const Size(1280, 800),
      <http.Request>[],
      users: [{..._user(0), 'id': 'own-admin', 'rol': 'admin'}],
      platform: AppPlatform.androidMobile,
    );
    final import = find.widgetWithText(OutlinedButton, 'Importar Excel');
    final export = find.widgetWithText(OutlinedButton, 'Exportar Excel');
    expect(tester.widget<OutlinedButton>(import).onPressed, isNotNull);
    expect(tester.widget<OutlinedButton>(export).onPressed, isNull);
    expect(
      tester
          .widget<Tooltip>(
            find.ancestor(of: import, matching: find.byType(Tooltip)).first,
          )
          .message,
      'Importar usuarios desde Excel',
    );
    expect(
      tester
          .widget<Tooltip>(
            find.ancestor(of: export, matching: find.byType(Tooltip)).first,
          )
          .message,
      'Guardar Excel no está disponible en Android',
    );
    await tester.tap(import);
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        'NRO · APELLIDO1 · APELLIDO2 · NOMBRE1 · NOMBRE2 · CI · ROL',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('.xlsx · Hasta 1000 filas de datos · 100 MB'),
      findsOneWidget,
    );
    const channel = MethodChannel('control/users_template');
    final messenger = tester.binding.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (calls.length == 2) throw PlatformException(code: 'write');
      return calls.length == 3;
    });
    final download = find.text('Descargar plantilla');
    final error = find.textContaining('No se guardó la plantilla');
    for (var attempt = 1; attempt <= 3; attempt++) {
      await tester.tap(download);
      await tester.pumpAndSettle();
      expect(calls, hasLength(attempt));
      expect(error, attempt == 2 ? findsOneWidget : findsNothing);
    }
    expect(calls.last.method, 'save');
    expect(calls.last.arguments['name'], 'Plantilla_Usuarios.xlsx');
    final template = await rootBundle.load('assets/Plantilla_Usuarios.xlsx');
    expect(calls.last.arguments['bytes'], Uint8List.sublistView(template));
    await tester.pumpWidget(const SizedBox());
  });

  Future<void> fillNames(WidgetTester tester) async {
    await tester.enterText(find.byKey(const Key('create-primer_nombre')), 'Ana');
    await tester.enterText(
      find.byKey(const Key('create-primer_apellido')),
      'Ruiz',
    );
    await tester.enterText(
      find.byKey(const Key('create-segundo_apellido')),
      'Soto',
    );
  }

  Future<void> pickLaptop(WidgetTester tester) async {
    await tester.ensureVisible(find.byKey(const Key('create-role')));
    await tester.tap(find.byKey(const Key('create-role')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('LAPTOP').hitTestable().last);
    await tester.pumpAndSettle();
    expect(
      tester
          .state<FormFieldState<String>>(find.byKey(const Key('create-role')))
          .value,
      'laptop',
    );
  }

  Finder inDialog(Finder finder) => find.descendant(
    of: find.byKey(const Key('create-user-dialog')),
    matching: finder,
  );

  ScrollPosition createScroll(WidgetTester tester) => tester
      .state<ScrollableState>(
        find
            .descendant(
              of: find.descendant(
                of: find.byKey(const Key('create-user-dialog')),
                matching: find.byType(SingleChildScrollView),
              ),
              matching: find.byType(Scrollable),
            )
            .first,
      )
      .position;

  testWidgets(
    'create account with short CI requires manual password, excludes admin and leaves membership untouched',
    (tester) async {
      final requests = <http.Request>[];
      await _mount(
        tester,
        const Size(1024, 768),
        requests,
        users: [],
        assignments: [],
        allowUserCreate: true,
      );
      await tester.tap(find.text('Crear usuario'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('create-user-dialog')), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is DropdownMenuItem<String> && widget.value == 'admin',
        ),
        findsNothing,
      );
      await fillNames(tester);
      await tester.enterText(find.byKey(const Key('create-ci')), '12345');
      await tester.pumpAndSettle();
      // Still typing in CI: the section does not appear yet.
      expect(find.byKey(const Key('create-password')), findsNothing);
      await pickLaptop(tester);
      // Confirmar shows the empty password fields and does not submit.
      await tester.tap(find.text('Confirmar'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('create-password')), findsOneWidget);
      expect(requests.where((r) => r.method == 'POST'), isEmpty);
      await tester.enterText(
        find.byKey(const Key('create-password')),
        'manualpass',
      );
      await tester.enterText(
        find.byKey(const Key('create-confirm')),
        'manualpass',
      );
      await tester.tap(find.text('Confirmar'));
      await tester.pumpAndSettle();
      final post = requests.singleWhere((r) => r.method == 'POST');
      expect(post.url.path, endsWith('/usuario/records'));
      expect(jsonDecode(post.body)['password'], 'manualpass');
      // Result step in the same dialog: never the password or the CI.
      expect(find.text('Cuenta creada.'), findsOneWidget);
      expect(
        tester
            .widget<SelectableText>(find.byKey(const Key('created-username')))
            .data,
        'ANA.RS',
      );
      expect(find.text('la que definiste en el formulario'), findsOneWidget);
      expect(find.textContaining('manualpass'), findsNothing);
      expect(inDialog(find.textContaining('12345')), findsNothing);
      expect(
        tester
            .widget<DataTable>(find.byKey(const Key('users-table')))
            .rows
            .map((r) => r.key),
        contains(const ValueKey('user-row-created')),
      );
      expect(requests.where((r) => r.method != 'GET').length, 1);
      await tester.tap(find.text('Listo'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('create-user-dialog')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'create dialog: password section turns on at blur, off in range, no flicker',
    (tester) async {
      await _mount(
        tester,
        const Size(1024, 768),
        <http.Request>[],
        users: [],
        assignments: [],
        allowUserCreate: true,
      );
      await tester.tap(find.text('Crear usuario'));
      await tester.pumpAndSettle();
      final ci = find.byKey(const Key('create-ci'));
      final password = find.byKey(const Key('create-password'));
      const line = 'La contraseña inicial será el CI.';
      // Present with an empty CI too, so nothing moves while typing.
      expect(find.text(line), findsOneWidget);
      for (final text in ['1', '12', '123', '1234', '12345']) {
        await tester.enterText(ci, text);
        await tester.pump();
        expect(password, findsNothing);
        expect(find.text(line), findsOneWidget);
      }
      // Moving focus away turns it on.
      await tester.enterText(find.byKey(const Key('create-primer_nombre')), 'A');
      await tester.pumpAndSettle();
      expect(password, findsOneWidget);
      expect(find.text(line), findsNothing);
      // A sixth digit makes the CI valid again: off at once.
      await tester.enterText(ci, '123456');
      await tester.pump();
      expect(password, findsNothing);
      expect(find.text(line), findsOneWidget);
      await tester.enterText(ci, '1' * 72);
      await tester.pump();
      expect(password, findsNothing);
      await tester.enterText(find.byKey(const Key('create-primer_nombre')), 'B');
      await tester.pumpAndSettle();
      expect(password, findsOneWidget);
      await tester.enterText(ci, '1' * 71);
      await tester.pump();
      expect(password, findsNothing);
      // No counters: the limit stays, the 0/100 text goes.
      expect(find.textContaining('/100'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('create dialog fits 1280x720 without scrolling in both modes', (
    tester,
  ) async {
    await _mount(
      tester,
      const Size(1280, 720),
      <http.Request>[],
      users: [],
      assignments: [],
      allowUserCreate: true,
    );
    await tester.tap(find.text('Crear usuario'));
    await tester.pumpAndSettle();
    expect(createScroll(tester).maxScrollExtent, 0);
    // Paired: first and second name share a row.
    expect(
      tester.getTopLeft(find.byKey(const Key('create-primer_nombre'))).dy,
      tester.getTopLeft(find.byKey(const Key('create-segundo_nombre'))).dy,
    );
    await tester.enterText(find.byKey(const Key('create-ci')), '12345');
    await tester.enterText(find.byKey(const Key('create-primer_nombre')), 'A');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('create-password')), findsOneWidget);
    expect(createScroll(tester).maxScrollExtent, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('create dialog stays two columns at 1280x720 with text scale 1.2', (
    tester,
  ) async {
    await _mount(
      tester,
      const Size(1280, 720),
      <http.Request>[],
      scale: 1.2,
      users: [],
      assignments: [],
      allowUserCreate: true,
    );
    await tester.tap(find.text('Crear usuario'));
    await tester.pumpAndSettle();
    for (final (left, right) in [
      ('create-primer_nombre', 'create-segundo_nombre'),
      ('create-primer_apellido', 'create-segundo_apellido'),
      ('create-ci', 'create-role'),
    ]) {
      final a = tester.getTopLeft(find.byKey(Key(left)));
      final b = tester.getTopLeft(find.byKey(Key(right)));
      expect(b.dy, a.dy, reason: '$left and $right share a row');
      expect(b.dx, greaterThan(a.dx));
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a CI the server already has marks the CI field', (tester) async {
    final requests = <http.Request>[];
    await _mount(
      tester,
      const Size(1280, 800),
      requests,
      users: [],
      assignments: [],
      allowUserCreate: true,
      rejectCi: true,
    );
    await tester.tap(find.text('Crear usuario'));
    await tester.pumpAndSettle();
    await fillNames(tester);
    await tester.enterText(find.byKey(const Key('create-ci')), '12345678');
    await pickLaptop(tester);
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();
    expect(requests.where((r) => r.method == 'POST'), hasLength(1));
    const reason = 'Ya existe una cuenta con este CI.';
    // On the field itself, and named in the red band, which can be closed.
    expect(
      find.descendant(
        of: find.byKey(const Key('create-ci')),
        matching: find.text(reason),
      ),
      findsOneWidget,
    );
    expect(find.text('No se creó la cuenta. $reason'), findsOneWidget);
    expect(find.textContaining('Value must be unique'), findsNothing);
    await tester.tap(find.byTooltip('Cerrar aviso'));
    await tester.pumpAndSettle();
    expect(find.text('No se creó la cuenta. $reason'), findsNothing);
    // Another CI clears the field error.
    await tester.enterText(find.byKey(const Key('create-ci')), '87654321');
    await tester.pumpAndSettle();
    expect(find.text(reason), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('create dialog stacks its fields on a narrow screen', (
    tester,
  ) async {
    await _mount(
      tester,
      const Size(600, 960),
      <http.Request>[],
      users: [],
      assignments: [],
      allowUserCreate: true,
    );
    await tester.ensureVisible(find.text('Crear usuario'));
    await tester.tap(find.text('Crear usuario'));
    await tester.pumpAndSettle();
    final first = tester.getTopLeft(find.byKey(const Key('create-primer_nombre')));
    final second = tester.getTopLeft(
      find.byKey(const Key('create-segundo_nombre')),
    );
    expect(second.dx, first.dx);
    expect(second.dy, greaterThan(first.dy));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('create result shows the username to hand over and copies it', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final requests = <http.Request>[];
    await _mount(
      tester,
      const Size(1280, 800),
      requests,
      users: [],
      assignments: [],
      allowUserCreate: true,
    );
    await tester.tap(find.text('Crear usuario'));
    await tester.pumpAndSettle();
    await fillNames(tester);
    await tester.enterText(find.byKey(const Key('create-ci')), '12345678');
    await pickLaptop(tester);
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();
    expect(jsonDecode(requests.singleWhere((r) => r.method == 'POST').body)['password'], '12345678');
    expect(
      tester.widget<SelectableText>(find.byKey(const Key('created-username'))).data,
      'ANA.RS',
    );
    expect(find.text('su CI'), findsOneWidget);
    expect(inDialog(find.textContaining('12345678')), findsNothing);
    expect(inDialog(find.textContaining('LAPTOP')), findsOneWidget);
    await tester.tap(find.byKey(const Key('copy-username')));
    await tester.pumpAndSettle();
    expect(copied, 'ANA.RS');
    expect(lastNotice(tester)?.text, 'Usuario copiado.');
    // Crear otro usuario: an empty form in the same dialog.
    await tester.tap(find.text('Crear otro usuario'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('created-username')), findsNothing);
    expect(
      tester.widget<TextFormField>(find.byKey(const Key('create-ci'))).controller!.text,
      isEmpty,
    );
    expect(find.text('La contraseña inicial será el CI.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'ambiguous create checks remote, resets form for a distinct CI only',
    (tester) async {
      final requests = <http.Request>[];
      await _mount(
        tester,
        const Size(1024, 768),
        requests,
        users: [],
        assignments: [],
        allowUserCreate: true,
        ambiguousFirstUserCreate: true,
      );
      await tester.tap(find.text('Crear usuario'));
      await tester.pumpAndSettle();
      final ci = find.byKey(const Key('create-ci'));
      final password = find.byKey(const Key('create-password'));
      await tester.enterText(ci, '12345');
      await fillNames(tester);
      await tester.pumpAndSettle();
      expect(password, findsOneWidget);
      await tester.enterText(password, 'manualpass');
      await tester.enterText(
        find.byKey(const Key('create-confirm')),
        'manualpass',
      );
      await pickLaptop(tester);
      await tester.tap(find.text('Confirmar'));
      await tester.pumpAndSettle();
      expect(requests.where((r) => r.method == 'POST').length, 1);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Confirmar'),
            )
            .onPressed,
        isNull,
      );
      expect(find.text(creationUnverifiedMessage), findsOneWidget);
      // The uncertain result survives closing and reopening the dialog.
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Crear usuario'));
      await tester.pumpAndSettle();
      expect(find.text(creationUnverifiedMessage), findsOneWidget);
      expect(find.byTooltip('Cerrar aviso'), findsNothing);
      expect(find.text('Comprobar resultado'), findsOneWidget);
      await tester.tap(find.text('Comprobar resultado'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'La cuenta aún no aparece. Es posible que se haya creado. No repitas el alta.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Nueva alta distinta'));
      await tester.pumpAndSettle();
      expect(find.textContaining('No repitas ese CI'), findsOneWidget);
      await tester.tap(find.text('Confirmar').last);
      await tester.pumpAndSettle();
      expect(tester.widget<TextFormField>(ci).controller!.text, isEmpty);
      expect(password, findsNothing);
      expect(
        tester
            .widget<DropdownButtonFormField<String>>(
              find.byKey(const Key('create-role')),
            )
            .initialValue,
        isNull,
      );
      expect(find.text(creationUnverifiedMessage), findsNothing);
      await tester.enterText(ci, '12345');
      await fillNames(tester);
      await tester.pumpAndSettle();
      expect(tester.widget<TextFormField>(password).controller!.text, isEmpty);
      await tester.enterText(password, 'manualpass');
      await tester.enterText(
        find.byKey(const Key('create-confirm')),
        'manualpass',
      );
      await pickLaptop(tester);
      await tester.tap(find.text('Confirmar'));
      await tester.pumpAndSettle();
      expect(requests.where((r) => r.method == 'POST').length, 1);
      expect(find.textContaining('No repitas esa alta'), findsOneWidget);
      await tester.enterText(ci, '87654321');
      await tester.pumpAndSettle();
      expect(password, findsNothing);
      await tester.tap(find.text('Confirmar'));
      await tester.pumpAndSettle();
      expect(requests.where((r) => r.method == 'POST').length, 2);
      expect(find.text('Cuenta creada.'), findsOneWidget);
      expect(find.text('su CI'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('each form saves only its own changes', (tester) async {
    final requests = <http.Request>[];
    await _mount(
      tester,
      const Size(1440, 900),
      requests,
      users: [
        _user(0),
        {..._user(1), 'id': 'own-admin', 'rol': 'admin'},
      ],
      allowMembershipPatch: true,
      allowUserPatch: true,
    );
    await _select(tester);
    Finder field(String label) => find.widgetWithText(TextFormField, label);
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    final permission = find.byKey(const ValueKey('permission-override-print'));
    void expectOverride(PermissionOverride value) => expect(
      tester.widget<DropdownButton<PermissionOverride>>(permission).value,
      value,
    );
    await _section(tester, 'projects');
    await tap(permission);
    await tap(find.text('Permitir').last);
    await _section(tester, 'data');
    await tester.enterText(field('Nueva contraseña'), 'longEnough123');
    await tester.enterText(field('Primer nombre'), 'Eva');
    await tester.pump();
    await tap(find.byKey(const Key('save-identity')));
    final identity = requests.singleWhere((r) => r.method == 'PATCH');
    expect(jsonDecode(identity.body), {'primer_nombre': 'Eva'});
    expect(find.text('longEnough123'), findsOneWidget);
    await _section(tester, 'projects');
    expectOverride(PermissionOverride.allow);

    await _section(tester, 'data');
    await tester.enterText(field('Primer nombre'), 'Borrador');
    await _section(tester, 'projects');
    await tap(find.byKey(const Key('save-membership')));
    expect(requests.where((r) => r.method == 'PATCH'), hasLength(2));
    expectOverride(PermissionOverride.allow);
    await _section(tester, 'data');
    expect(find.text('Borrador'), findsOneWidget);
    expect(find.text('longEnough123'), findsOneWidget);
    expect(find.byTooltip('Cambios sin guardar'), findsOneWidget);
  });

  for (final (section, button) in [
    ('data', 'save-identity'),
    ('projects', 'save-membership'),
  ]) {
    testWidgets('$button with nothing edited sends nothing and says so', (
      tester,
    ) async {
      final requests = <http.Request>[];
      await _mount(tester, const Size(1440, 900), requests, users: [_user(0)]);
      await _select(tester);
      await _section(tester, section);
      final reads = requests.length;
      final save = find.byKey(Key(button));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(requests, hasLength(reads));
      expect(lastNotice(tester)?.text, 'No hay cambios para guardar.');
    });
  }

  testWidgets('unassigning stays on the project, ready to assign again', (
    tester,
  ) async {
    final requests = <http.Request>[];
    await _mount(
      tester,
      const Size(1440, 900),
      requests,
      users: [
        _user(0),
        {..._user(1), 'id': 'own-admin', 'rol': 'admin'},
      ],
      assignments: [
        for (final project in ['project', 'other-project'])
          {
            'id': 'in-$project',
            'usuario': 'user0',
            'proyecto': project,
            'disponible': true,
          },
      ],
    );
    await _select(tester);
    await _section(tester, 'projects');
    final unassign = find.text('Desasignar de este proyecto');
    await tester.ensureVisible(unassign);
    await tester.tap(unassign);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();
    expect(
      requests.singleWhere((r) => r.method == 'DELETE').url.pathSegments.last,
      'in-project',
    );
    expect(tester.state<FormFieldState<String>>(_projectPicker).value, 'project');
    expect(find.text('Asignar a este proyecto'), findsOneWidget);
  });

  testWidgets('a role chosen for an unassigned project is not an unsaved change', (
    tester,
  ) async {
    final requests = <http.Request>[];
    await _mount(
      tester,
      const Size(1440, 900),
      requests,
      users: [
        {..._user(0), 'rol': 'supervisor'},
      ],
      assignments: [],
      allowAssignmentCreate: true,
    );
    final role = find.widgetWithText(
      DropdownButtonFormField<String>,
      'Rol en este proyecto',
    );
    Future<void> choose(Finder field, String option) async {
      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.tap(find.text(option).last);
      await tester.pumpAndSettle();
    }

    await _select(tester);
    await _section(tester, 'projects');
    await choose(_projectPicker, 'Proyecto Sur');
    await choose(role, 'SUPERVISOR');
    // Una nueva verificación de acceso cierra la página sin preguntar.
    Navigator.popUntil(
      tester.element(find.byKey(const Key('user-account-page'))),
      (route) => route.isFirst,
    );
    await tester.pumpAndSettle();
    await _select(tester);
    expect(find.byTooltip('Cambios sin guardar'), findsNothing);

    // El rol que quedó no pasa a otro proyecto; el elegido después sí se envía.
    await _section(tester, 'projects');
    await choose(_projectPicker, 'Proyecto Norte');
    expect(tester.state<FormFieldState<String>>(role).value, '');
    await choose(role, 'SUPERVISOR');
    await tester.tap(find.text('Asignar a este proyecto'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();
    final body = jsonDecode(
      requests.singleWhere((r) => r.method == 'POST').body,
    );
    expect(body['proyecto'], 'project');
    expect(body['rol'], 'supervisor');
  });

  testWidgets('a new main role is saved only after confirming it', (
    tester,
  ) async {
    final requests = <http.Request>[];
    await _mount(
      tester,
      const Size(1440, 900),
      requests,
      users: [
        _user(0),
        {..._user(1), 'id': 'own-admin', 'rol': 'admin'},
      ],
      allowUserPatch: true,
    );
    await _select(tester);
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(
      find.widgetWithText(DropdownButtonFormField<String>, 'Rol principal'),
    );
    await tap(find.text('SUPERVISOR').last);
    final patches = requests.where((r) => r.method == 'PATCH');
    await tap(find.byKey(const Key('save-identity')));
    await tap(find.text('Cancelar'));
    expect(patches, isEmpty);
    await tap(find.byKey(const Key('save-identity')));
    await tap(find.widgetWithText(FilledButton, 'Cambiar rol'));
    expect(jsonDecode(patches.single.body), {'rol': 'supervisor'});
  });

  testWidgets('saving the own account twice quickly sends one update', (
    tester,
  ) async {
    final requests = <http.Request>[];
    await _mount(
      tester,
      const Size(1440, 900),
      requests,
      users: [
        {..._user(0), 'id': 'own-admin', 'rol': 'admin'},
      ],
      allowUserPatch: true,
    );
    await tester.tap(find.byKey(const ValueKey('account-own-admin')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Primer nombre'),
      'Eva',
    );
    await tester.pump();
    // Sin un pump entre medio: el botón aún no se ha desactivado.
    final save = tester
        .widget<FilledButton>(find.byKey(const Key('save-identity')))
        .onPressed!;
    save();
    save();
    await tester.pumpAndSettle();
    expect(requests.where((r) => r.method == 'PATCH'), hasLength(1));
  });

  testWidgets('own account cannot change its projects, role or permissions', (
    tester,
  ) async {
    await _mount(
      tester,
      const Size(1440, 900),
      [],
      users: [
        {..._user(0), 'id': 'own-admin', 'rol': 'admin'},
      ],
    );
    await tester.tap(find.byKey(const ValueKey('account-own-admin')));
    await tester.pumpAndSettle();
    await _section(tester, 'projects');
    expect(
      tester
          .widget<DropdownButton<PermissionOverride>>(
            find.byKey(const ValueKey('permission-override-print')),
          )
          .onChanged,
      isNull,
    );
    expect(
      tester
          .widget<DropdownButtonFormField<String>>(
            find.widgetWithText(
              DropdownButtonFormField<String>,
              'Rol en este proyecto',
            ),
          )
          .onChanged,
      isNull,
    );
    expect(find.byKey(const Key('save-membership')), findsNothing);
    expect(find.text('Restaurar herencia'), findsNothing);
    expect(find.text('Desasignar de este proyecto'), findsNothing);
    // Tampoco puede asignarse a otro proyecto.
    await tester.tap(_projectPicker);
    await tester.pumpAndSettle();
    expect(find.text('Proyecto Norte'), findsWidgets);
    expect(find.text('Proyecto Sur'), findsNothing);
  });

  for (final size in [
    const Size(1280, 800),
    const Size(1024, 768),
    const Size(800, 1280),
  ]) {
    testWidgets(
      'enlarged text and reduced motion retain usable content on $size',
      (tester) async {
        await _mount(tester, size, [], scale: 1.3);
        await _select(tester);
        await _open(tester);
        await _membership(tester);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
