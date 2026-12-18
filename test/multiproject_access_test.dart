import 'dart:convert';

import 'package:control_client/features/access/data/access_service.dart';
import 'package:control_client/core/app_platform.dart';
import 'package:control_client/features/access/presentation/session_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';

import 'support/access_fake.dart';
import 'support/provider_harness.dart';

void main() {
  test('principal administrator permissions map from role without membership', () async {
    final client = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((request) async {
        final path = request.url.path;
        final Object body = path.endsWith('/usuario/records/self')
            ? {'id': 'self', 'rol': 'admin'}
            : path.endsWith('/rol/records/admin')
            ? {'id': 'admin', 'nombre_rol': 'ADMINISTRADOR', 'permisos': ['projects', 'print']}
            : {
                'items': [
                  {'id': 'projects', 'codigo_permiso': 'PANTALLA_PROYECTOS'},
                  {'id': 'print', 'codigo_permiso': 'PANTALLA_IMPRESION'},
                  {'id': 'unassigned', 'codigo_permiso': 'PANTALLA_USUARIOS'},
                ],
                'page': 1,
                'perPage': 500,
                'totalItems': 3,
                'totalPages': 1,
              };
        return http.Response(jsonEncode(body), 200);
      }),
    );
    final token =
        'e30.${base64Url.encode(utf8.encode(jsonEncode({'exp': 4102444800, 'type': 'auth', 'id': 'self'}))).replaceAll('=', '')}.test';
    client.authStore.save(token, RecordModel({'id': 'self'}));
    final result = await AccessService(client).read();
    expect(result.permissionCodes, {'PANTALLA_PROYECTOS', 'PANTALLA_IMPRESION'});
    expect(result.membership, isNull);
  });

  test('automatic selection waits for the subscribed reread', () async {
    final service = FakeAccessService(PocketBase('http://example.test'));
    var reads = 0;
    service.reader = () async {
      reads++;
      return AccessSnapshot(
        user: User.fromRecord(RecordModel({'id': 'self', 'rol': 'r'})),
        principalRole: Role.fromRecord(RecordModel({'id': 'r', 'nombre_rol': 'LAPTOP'})),
        role: Role.fromRecord(RecordModel({'id': 'r', 'nombre_rol': 'LAPTOP'})),
        assignedProjects: [
          Project.fromRecord(RecordModel({'id': 'p1', 'nombre_proyecto': 'Proyecto 1'})),
          if (reads > 1)
            Project.fromRecord(RecordModel({'id': 'p2', 'nombre_proyecto': 'Proyecto 2'})),
        ],
      );
    };
    final controller = createAccessController(service);
    await controller.start();
    expect(controller.known, isTrue);
    expect(controller.snapshot!.assignedProjects.length, 2);
    expect(controller.snapshot!.project, isNull);
    expect(controller.canSelectProject, isTrue);
    expect(service.callbacks, contains('proyecto/p1'));
    expect(service.callbacks, contains('proyecto/p2'));
    disposeController(controller);
  });

  testWidgets('selector exposes assigned projects and returns the chosen id', (
    tester,
  ) async {
    String? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: SessionPage(
          onLogout: () {},
          user: User.fromRecord(RecordModel({'id': 'self'})),
          accountOnly: true,
          assignedProjects: [
            Project.fromRecord(RecordModel({'id': 'p1', 'nombre_proyecto': 'Proyecto 1'})),
            Project.fromRecord(RecordModel({'id': 'p2', 'nombre_proyecto': 'Proyecto 2'})),
          ],
          onSelectProject: (id) => selected = id,
        ),
      ),
    );
    await tester.tap(find.text('Proyecto 2'));
    expect(selected, 'p2');
  });

  for (final count in [0, 1, 2]) {
    test('$count memberships give profile, automatic project or selector', () async {
      var projects = List.generate(count, (i) => 'p$i');
      var baseCount = 0;
      final client = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((request) async {
          final path = request.url.path;
          Object body;
          if (path.endsWith('/usuario/records/self')) {
            body = {'id': 'self', 'rol': 'r', 'collectionId': 'usuario'};
          } else if (path.endsWith('/rol/records/r')) {
            body = {
              'id': 'r',
              'nombre_rol': 'LAPTOP',
              'permisos': ['x'],
            };
          } else if (path.endsWith('/usuario_roles_permisos/records')) {
            final items = [
              for (final id in projects)
                accessRow(
                  project: id,
                  principal: 'r',
                  permissions: ['x'],
                  count: baseCount,
                ),
            ];
            body = {
              'items': items,
              'page': 1,
              'perPage': 500,
              'totalItems': items.length,
              'totalPages': 1,
            };
          } else if (path.endsWith('/permiso/records')) {
            body = {
              'items': [],
              'page': 1,
              'perPage': 500,
              'totalItems': 0,
              'totalPages': 0,
            };
          } else {
            throw StateError('Unexpected $path ${request.method}');
          }
          return http.Response(jsonEncode(body), 200);
        }),
      );
      final token =
          'e30.${base64Url.encode(utf8.encode(jsonEncode({'exp': 4102444800, 'type': 'auth', 'id': 'self'}))).replaceAll('=', '')}.test';
      client.authStore.save(
        token,
        RecordModel({'id': 'self', 'collectionId': 'usuario'}),
      );
      final service = FakeAccessService(client);
      final controller = createAccessController(service);
      await controller.start();
      expect(controller.known, isTrue);
      expect(controller.snapshot!.assignedProjects.length, count);
      expect(controller.snapshot!.project?.id, count == 1 ? 'p0' : null);
      if (count == 1) {
        expect(controller.session.selectedProjectId, 'p0');
        expect(controller.snapshot!.projectHasBase, isFalse);
        service.callbacks['proyecto/p0']!();
        for (var i = 0; i < 30; i++) {
          await Future<void>.delayed(Duration.zero);
        }
        expect(controller.snapshot!.projectHasBase, isFalse);
        expect(controller.allows(AppPlatform.windowsDesktop, false), isFalse);
        baseCount = 1;
        service.callbacks['butaca/*']!();
        for (var i = 0; i < 30; i++) {
          await Future<void>.delayed(Duration.zero);
        }
        expect(controller.snapshot!.projectHasBase, isTrue);
        expect(controller.allows(AppPlatform.windowsDesktop, false), isTrue);
      }
      if (count == 2) {
        controller.selectProject('p1');
        for (var i = 0; i < 30; i++) {
          await Future<void>.delayed(Duration.zero);
        }
        expect(controller.snapshot!.project?.id, 'p1');
        controller.selectProject('p0');
        expect(controller.snapshot!.project?.id, 'p1');
      }
      if (count > 0) {
        projects = ['other'];
        service.callbacks['proyecto_usuario/*']!();
        for (var i = 0; i < 30; i++) {
          await Future<void>.delayed(Duration.zero);
        }
        expect(controller.known, isTrue);
        expect(controller.snapshot!.project, isNull);
        expect(controller.canSelectProject, isFalse);
        expect(controller.snapshot!.permissions, isEmpty);
      }
      disposeController(controller);
    });
  }

  test('other user membership is never accepted', () async {
    final client = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((request) async {
        final path = request.url.path;
        final Object body = path.endsWith('/usuario/records/self')
            ? {'id': 'self', 'rol': 'r'}
            : path.endsWith('/rol/records/r')
            ? {'id': 'r', 'nombre_rol': 'LAPTOP'}
            : {
                'items': [
                  {...accessRow(principal: 'r'), 'usuario_id': 'other'},
                ],
                'page': 1,
                'perPage': 500,
                'totalItems': 1,
                'totalPages': 1,
              };
        return http.Response(jsonEncode(body), 200);
      }),
    );
    client.authStore.save('token', RecordModel({'id': 'self'}));
    await expectLater(AccessService(client).read(), throwsStateError);
  });
}
