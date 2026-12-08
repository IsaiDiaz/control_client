import 'dart:convert';

import 'package:control_client/core/app_platform.dart';

import 'support/provider_harness.dart';

import 'package:control_client/features/auth/data/auth_service.dart';
import 'package:control_client/features/auth/presentation/session_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';

const _user = {'id': 'user-1', 'rol': 'principal'};

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status);

PocketBase _client(
  List<String> requests, {
  String principal = 'ADMINISTRADOR',
  int principalStatus = 200,
  int projects = 0,
  int projectStatus = 200,
  int membershipStatus = 200,
  List<Map<String, String>> memberships = const [],
  String memberRole = 'LAPTOP',
  bool loopback = true,
}) {
  final client = PocketBase(
    'http://example.test',
    httpClientFactory: () => MockClient((request) async {
      final path = request.url.path;
      requests.add(path);
      switch (path) {
        case '/api/collections/usuario/auth-with-password':
          return _json({'token': 'token', 'record': _user});
        case '/api/collections/rol/records/principal':
          return _json({
            'id': 'principal',
            'nombre_rol': principal,
          }, principalStatus);
        case '/api/collections/proyecto/records':
          if (projectStatus == 0) throw http.ClientException('offline');
          return _json({
            'page': 1,
            'perPage': 500,
            'totalItems': projects,
            'totalPages': 1,
            'items': List.generate(
              projects,
              (i) => {'id': 'project-$i', 'nombre_proyecto': 'Test'},
            ),
          }, projectStatus);
        case '/api/collections/proyecto_usuario/records':
          return _json({
            'page': 1,
            'perPage': 500,
            'totalItems': memberships.length,
            'totalPages': 1,
            'items': memberships,
          }, membershipStatus);
        case '/api/collections/rol/records/member':
          return _json({'id': 'member', 'nombre_rol': memberRole});
        case '/api/health':
          expect(request.url.host, 'localhost');
          return _json({'code': loopback ? 200 : 503});
        default:
          throw StateError('Unexpected request: $path');
      }
    }),
  );
  client.authStore.save('token', RecordModel(_user));
  return client;
}

void main() {
  test('non-admin login rejects alternate administrator membership', () async {
    final client = _client(
      [],
      principal: 'LAPTOP',
      projects: 1,
      memberships: [
        {'id': 'm1', 'rol': 'member'},
      ],
      memberRole: 'ADMINISTRADOR',
    );
    final controller = createLoginController(
      AuthService(client),
      AppPlatform.windowsDesktop,
    );
    await controller.login('user', 'secret');
    expect(controller.signedIn, false);
    expect(client.authStore.record, isNull);
    disposeController(controller);
  });

  for (final projects in [0, 2]) {
    test(
      'principal admin bypasses $projects active projects and membership',
      () async {
        final requests = <String>[];
        final result = await AuthService(_client(requests, projects: projects))
            .resolveProjectRole();
        expect(result, (null, 'ADMINISTRADOR'));
        expect(requests, ['/api/collections/rol/records/principal']);
      },
    );
  }

  test(
    'zero active projects admits account-only; multiple fail closed',
    () async {
      for (final projects in [0, 2]) {
        final requests = <String>[];
        final operation = AuthService(
          _client(requests, principal: 'SUPERVISOR', projects: projects),
        ).resolveProjectRole();
        if (projects == 0) {
          expect(await operation, (null, 'SUPERVISOR'));
        } else {
          await expectLater(operation, throwsA(AuthFailure.other));
        }
        expect(
          requests,
          isNot(contains('/api/collections/proyecto_usuario/records')),
        );
      }
    },
  );

  test(
    'controller admits account-only when no active project is available',
    () async {
      final controller = createLoginController(
        AuthService(_client([], principal: 'LAPTOP')),
        AppPlatform.windowsDesktop,
      );
      await controller.login('user', 'secret');
      expect(controller.signedIn, isTrue);
      expect(controller.activeProjectName, isNull);
      expect(controller.error, isNull);
      disposeController(controller);
    },
  );

  test(
    'controller does not mislabel ambiguity, API errors or invalid roles',
    () async {
      for (final client in [
        _client([], principal: 'LAPTOP', projects: 2),
        for (final status in [0, 403, 500])
          _client([], principal: 'LAPTOP', projectStatus: status),
        _client([], principal: 'LAPTOP', principalStatus: 403),
        _client([], principal: 'LAPTOP', projects: 1, membershipStatus: 403),
        _client([], principal: '', projects: 1),
      ]) {
        final controller = createLoginController(
          AuthService(client),
          AppPlatform.windowsDesktop,
        );
        await controller.login('user', 'secret');
        expect(controller.signedIn, isFalse);
        expect(
          controller.error,
          'No se pudo iniciar sesión. Inténtalo de nuevo.',
        );
        disposeController(controller);
      }
    },
  );

  test(
    'controller admits principal but no project without membership',
    () async {
      final controller = createLoginController(
        AuthService(_client([], principal: 'LAPTOP', projects: 1)),
        AppPlatform.windowsDesktop,
      );
      await controller.login('user', 'secret');
      expect(controller.signedIn, isTrue);
      expect(controller.activeRole, 'LAPTOP');
      expect(controller.activeProjectName, isNull);
      expect(controller.error, isNull);
      disposeController(controller);
    },
  );

  test('membership role never overrides principal login', () async {
    for (final status in [200, 403, 404]) {
      final operation = AuthService(
        _client(
          [],
          principal: 'SUPERVISOR',
          principalStatus: status,
          projects: 1,
          memberships: const [
            {'id': 'membership', 'rol': 'member'},
          ],
        ),
      ).resolveProjectRole();
      if (status == 200) {
        final result = await operation;
        expect(result.$1?.name, 'Test');
        expect(result.$2, 'SUPERVISOR');
      } else {
        await expectLater(operation, throwsA(isA<ClientException>()));
      }
    }
  });

  test('missing or empty membership role falls back to principal', () async {
    for (final memberships in <List<Map<String, String>>>[
      [],
      [
        {'id': 'membership'},
      ],
      [
        {'id': 'membership', 'rol': ''},
      ],
    ]) {
      final result = await AuthService(
        _client(
          [],
          principal: 'SUPERVISOR',
          projects: 1,
          memberships: memberships,
        ),
      ).resolveProjectRole();
      expect(result.$1?.name, memberships.isEmpty ? null : 'Test');
      expect(result.$2, 'SUPERVISOR');
    }
  });

  test('projectless admin retains desktop host restrictions', () async {
    for (final platform in [
      AppPlatform.windowsDesktop,
      AppPlatform.macosDesktopDev,
    ]) {
      for (final loopback in [true, false]) {
        final client = _client([], loopback: loopback);
        final controller = createLoginController(AuthService(client), platform);
        await controller.login('admin', 'secret');
        expect(controller.signedIn, loopback);
        expect(controller.activeProjectName, isNull);
        expect(controller.activeRole, loopback ? 'ADMINISTRADOR' : isNull);
        if (!loopback) {
          expect(client.authStore.record, isNull);
          expect(controller.error, contains('PC anfitrión'));
        }
        expect(client.baseURL, 'http://example.test');
        disposeController(controller);
      }
    }
  });

  testWidgets('signed-in admin displays role without a fictitious project', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SessionPage(onLogout: () {}, role: 'ADMINISTRADOR'),
      ),
    );
    expect(find.text('Sesión iniciada'), findsOneWidget);
    expect(find.text('Rol: ADMINISTRADOR'), findsOneWidget);
    expect(find.textContaining('Proyecto:'), findsNothing);
    expect(find.textContaining('null'), findsNothing);
  });
}
