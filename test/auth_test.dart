import 'dart:convert';

import 'package:control_client/core/app.dart';
import 'package:control_client/core/app_platform.dart';
import 'package:control_client/features/auth/data/auth_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';

const _user = {
  'id': 'user-1',
  'collectionId': '_pb_users_auth_',
  'collectionName': 'usuario',
  'rol': 'role-1',
};

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status);

PocketBase _client(Future<http.Response> Function(http.Request) handler) =>
    PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient(handler),
    );

void main() {
  test('logs in, resolves project and role, and logs out', () async {
    final requests = <String>[];
    final client = _client((request) async {
      requests.add(request.url.path);
      switch (request.url.path) {
        case '/api/collections/usuario/auth-with-password':
          expect(jsonDecode(request.body), {
            'identity': 'MARIA',
            'password': 'secret',
          });
          return _json({'token': 'token', 'record': _user});
        case '/api/collections/proyecto/records':
          return _json({
            'page': 1,
            'perPage': 30,
            'totalItems': 1,
            'totalPages': 1,
            'items': [
              {'id': 'project-1', 'nombre_proyecto': 'Test'},
            ],
          });
        case '/api/collections/proyecto_usuario/records':
          return _json({
            'page': 1,
            'perPage': 30,
            'totalItems': 1,
            'totalPages': 1,
            'items': [
              {'id': 'membership-1', 'rol': 'role-2'},
            ],
          });
        case '/api/collections/rol/records/role-1':
          return _json({'id': 'role-1', 'nombre_rol': 'LAPTOP'});
        case '/api/collections/rol/records/role-2':
          return _json({'id': 'role-2', 'nombre_rol': 'SUPERVISOR'});
        default:
          return _json({}, 404);
      }
    });
    final service = AuthService(client);

    await service.login(' maria ', 'secret');
    final (project, role) = await service.resolveProjectRole();
    expect((project!.id, project.name, role), ('project-1', 'Test', 'LAPTOP'));
    expect(requests, [
      '/api/collections/usuario/auth-with-password',
      '/api/collections/rol/records/role-1',
      '/api/collections/proyecto/records',
      '/api/collections/proyecto_usuario/records',
      '/api/collections/rol/records/role-2',
    ]);
    service.logout();
    expect(client.authStore.isValid, isFalse);
  });

  test('maps credential, network, and server login failures', () async {
    for (final (status, expected) in [
      (400, AuthFailure.credentials),
      (500, AuthFailure.other),
    ]) {
      final service = AuthService(_client((_) async => _json({}, status)));
      await expectLater(service.login('user', 'pw'), throwsA(expected));
    }
    final offline = AuthService(
      _client((_) async => throw http.ClientException('offline')),
    );
    await expectLater(
      offline.login('user', 'pw'),
      throwsA(AuthFailure.network),
    );
  });

  test(
    'loopback probe reads PocketBase health response and restores URL',
    () async {
      Uri? requested;
      final client = _client((request) async {
        requested = request.url;
        return _json({'code': 200});
      });
      final original = client.baseURL;
      expect(await AuthService(client).isLoopbackHost, isTrue);
      expect(requested, Uri.parse('http://localhost:8090/api/health'));
      expect(client.baseURL, original);
    },
  );

  testWidgets('login form displays authentication failure', (tester) async {
    final client = _client((_) async => _json({}, 400));
    await tester.pumpWidget(
      ControlApp(
        service: AuthService(client),
        platform: AppPlatform.windowsDesktop,
      ),
    );
    await tester.enterText(find.byType(TextFormField).first, 'maria');
    await tester.enterText(find.byType(TextFormField).last, 'secret');
    await tester.tap(find.text('Entrar'));
    await tester.pumpAndSettle();
    expect(find.text('Usuario o contraseña incorrectos.'), findsOneWidget);
    expect(client.authStore.isValid, isFalse);
  });
}
