import 'dart:convert';

import 'package:control_client/app.dart';
import 'package:control_client/core/admission_policy.dart';
import 'package:control_client/core/app_platform.dart';
import 'package:control_client/features/access/data/access_service.dart';
import 'package:control_client/features/access/presentation/session_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';

import 'support/access_fake.dart';
import 'support/provider_harness.dart';

const _url = 'http://qa.test:8090';
const _testing =
    String.fromEnvironment('APP_ENV') == 'pruebas' &&
    String.fromEnvironment('TEST_API_BASE64') == 'aHR0cDovL3FhLnRlc3Q6ODA5MA==';
const _windows = AppPlatform.windowsDesktop;

RealtimeTestAuth _auth(String role, List<String> paths) => RealtimeTestAuth(
  PocketBase(
    _url,
    httpClientFactory: () => MockClient((request) async {
      final path = request.url.path;
      paths.add(path);
      final body = switch (path) {
        '/api/collections/usuario/auth-with-password' => {
          'record': {'id': 'self', 'rol': 'r'},
          'token': 'synthetic',
        },
        '/api/collections/rol/records/r' => {'id': 'r', 'nombre_rol': role},
        '/api/health' => {'code': 503},
        _ => throw StateError('Unexpected request'),
      };
      return http.Response(jsonEncode(body), 200);
    }),
  ),
);

AccessSnapshot _snapshot(String principal) => AccessSnapshot(
  user: User.fromRecord(RecordModel({'id': 'self', 'rol': 'r'})),
  principalRole: Role(id: 'r', name: principal),
  role: const Role(id: 'm', name: 'IMPRESOR', permissionIds: {'a', 'b'}),
  project: const Project(id: 'p', name: 'Proyecto'),
  membership: const Membership(
    id: 'member',
    userId: 'self',
    projectId: 'p',
    roleId: 'm',
    denials: {'b'},
  ),
  projectHasBase: true,
);

void main() {
  test('only the exact compiled environment and API enable testing', () {
    final policy = AdmissionPolicy.forApi(_url);
    expect(policy.testing, _testing);
    for (final url in ['', ' ', '$_url/', 'http://other.test']) {
      expect(AdmissionPolicy.forApi(url).testing, isFalse);
    }
    for (final platform in AppPlatform.values) {
      for (final role in [
        'ADMINISTRADOR',
        'LAPTOP',
        'SUPERVISOR',
        'IMPRESOR',
        'ENSOBRADOR',
        'TECNICO',
        'INVITADO',
      ]) {
        expect(
          policy.allows(platform, role, false),
          _testing
              ? platform != AppPlatform.unsupported
              : roleAllowed(platform, role, false),
        );
      }
      expect(policy.allows(platform, 'UNKNOWN', true), isFalse);
    }
    expect(detectAppPlatform(isWeb: true), AppPlatform.unsupported);
    expect(
      detectAppPlatform(platform: TargetPlatform.iOS),
      AppPlatform.unsupported,
    );
  });

  test('remote admin still authenticates and resolves principal', () async {
    final paths = <String>[];
    final auth = _auth('ADMINISTRADOR', paths);
    final login = createLoginController(auth, _windows);
    await login.login('user', 'password');
    expect(login.signedIn, _testing);
    expect(paths, [
      '/api/collections/usuario/auth-with-password',
      '/api/collections/rol/records/r',
      if (!_testing) '/api/health',
    ]);
    final unknown = createLoginController(_auth('UNKNOWN', []), _windows);
    await unknown.login('user', 'password');
    expect(unknown.signedIn, isFalse);
  });

  test('resync preserves effective permissions and blocks elevation', () async {
    final service = _auth('SUPERVISOR', []).access;
    service.reader = () async => _snapshot('SUPERVISOR');
    final access = createAccessController(service);
    await access.start();
    await access.resync();
    expect(access.allows(_windows, false), _testing);
    expect(access.administrator, isFalse);
    expect(access.snapshot!.permissions, {'a'});
    service.reader = () async => _snapshot('ADMINISTRADOR');
    await access.resync();
    expect(access.allows(_windows, false), isFalse);
    service.failRead = true;
    await access.resync();
    expect(access.allows(_windows, true), isFalse);
  });

  testWidgets('badge follows the build on login and in session', (
    tester,
  ) async {
    final role = _testing ? 'SUPERVISOR' : 'LAPTOP';
    final auth = _auth(role, []);
    auth.access.reader = () async => _snapshot(role);
    await tester.pumpWidget(
      ControlApp(
        service: auth,
        platform: _windows,
        adminPageBuilder: buildAdminPage,
      ),
    );
    expect(find.text('PRUEBAS'), _testing ? findsOneWidget : findsNothing);
    await tester.enterText(find.byType(TextFormField).first, 'user');
    await tester.enterText(find.byType(TextFormField).last, 'password');
    await tester.tap(find.text('Entrar'));
    await tester.pumpAndSettle();
    expect(find.byType(SessionPage), findsOneWidget);
    expect(find.text('PRUEBAS'), _testing ? findsOneWidget : findsNothing);
  });
}
