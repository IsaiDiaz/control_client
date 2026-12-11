import 'dart:async';
import 'dart:convert';

import 'package:control_client/core/app_platform.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';

import 'support/access_fake.dart';
import 'support/provider_harness.dart';

class Fixture {
  String roleA = 'ADMINISTRADOR';
  int statusA = 200;
  int statusProjectB = 200;
  Completer<void>? waitA;
  bool revokeB = false;
  late final PocketBase client =
      PocketBase(
          'http://example.test',
          httpClientFactory: () => MockClient((request) async {
            final path = request.url.path;
            Object data;
            var status = 200;
            if (path.endsWith('/usuario/records/self')) {
              data = {'id': 'self', 'rol': 'principal'};
            } else if (path.endsWith('/rol/records/principal')) {
              data = {
                'id': 'principal',
                'nombre_rol': 'LAPTOP',
                'permisos': ['principal'],
              };
            } else if (path.endsWith('/rol/records/role-a')) {
              await waitA?.future;
              status = statusA;
              data = {'id': 'role-a', 'nombre_rol': roleA};
            } else if (path.endsWith('/rol/records/role-b')) {
              data = {
                'id': 'role-b',
                'nombre_rol': 'SUPERVISOR',
                'permisos': ['b1', 'b2'],
              };
            } else if (path.endsWith('/proyecto_usuario/records')) {
              final items = [
                {
                  'id': 'ma',
                  'usuario': 'self',
                  'proyecto': 'a',
                  'rol': 'role-a',
                },
                if (!revokeB)
                  {
                    'id': 'mb',
                    'usuario': 'self',
                    'proyecto': 'b',
                    'rol': 'role-b',
                  },
              ];
              data = {
                'items': items,
                'page': 1,
                'perPage': 500,
                'totalItems': items.length,
                'totalPages': 1,
              };
            } else if (path.contains('/proyecto/records/')) {
              if (path.endsWith('/b')) status = statusProjectB;
              data = {
                'id': path.split('/').last,
                'nombre_proyecto': path.split('/').last.toUpperCase(),
              };
            } else if (path.endsWith('/butaca/records')) {
              data = {
                'items': [],
                'page': 1,
                'perPage': 1,
                'totalItems': 1,
                'totalPages': 1,
              };
            } else {
              throw StateError('Unexpected request $path');
            }
            return http.Response(jsonEncode(data), status);
          }),
        )
        ..authStore.save(
          'e30.${base64Url.encode(utf8.encode(jsonEncode({'exp': 4102444800, 'type': 'auth', 'id': 'self'}))).replaceAll('=', '')}.test',
          RecordModel({'id': 'self', 'rol': 'principal'}),
        );
}

Future<void> settle() async {
  for (var i = 0; i < 60; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  for (final status in [403, 404, 500]) {
    test(
      'unreadable assigned project $status blocks the whole selector',
      () async {
        final fixture = Fixture()..statusProjectB = status;
        final service = FakeAccessService(fixture.client);
        final controller = createAccessController(service);
        await controller.start();
        expect(controller.known, isFalse);
        expect(controller.snapshot, isNull);
        expect(controller.session.candidateProjectId, isNull);
        expect(controller.session.selectedProjectId, isNull);
        expect(controller.error, contains('Reintenta'));
        fixture.statusProjectB = 200;
        await controller.resync();
        expect(controller.known, isTrue);
        expect(controller.snapshot!.assignedProjects.length, 2);
        expect(controller.session.selectedProjectId, isNull);
        disposeController(controller);
      },
    );
  }

  test('invalid candidate permits another choice; confirmation and revocation lock it', () async {
    final fixture = Fixture();
    final service = FakeAccessService(fixture.client);
    final controller = createAccessController(service);
    await controller.start();
    controller.selectProject('a');
    await settle();
    expect(controller.known, isTrue);
    expect(controller.snapshot!.project, isNull);
    expect(controller.snapshot!.permissions, isEmpty);
    expect(controller.canSelectProject, isTrue);
    expect(controller.error, contains('seleccionar'));
    controller.selectProject('b');
    await settle();
    expect(controller.snapshot!.project!.id, 'b');
    expect(
      controller.snapshot!.role.getStringValue('nombre_rol'),
      'SUPERVISOR',
    );
    expect(controller.snapshot!.permissions, {'b1', 'b2'});
    expect(controller.canSelectProject, isFalse);
    fixture.revokeB = true;
    service.callbacks['proyecto_usuario/*']!();
    await settle();
    expect(controller.snapshot!.project, isNull);
    expect(controller.snapshot!.permissions, isEmpty);
    expect(controller.canSelectProject, isFalse);
    disposeController(controller);
  });

  test(
    'unreadable candidate role permits choosing another assigned project',
    () async {
      final fixture = Fixture()..statusA = 404;
      final service = FakeAccessService(fixture.client);
      final controller = createAccessController(service);
      await controller.start();
      controller.selectProject('a');
      await settle();
      expect(controller.known, isTrue);
      expect(controller.snapshot!.project, isNull);
      expect(controller.canSelectProject, isTrue);
      expect(controller.error, contains('seleccionar'));
      controller.selectProject('b');
      await settle();
      expect(controller.snapshot!.project!.id, 'b');
      expect(
        controller.snapshot!.role.getStringValue('nombre_rol'),
        'SUPERVISOR',
      );
      disposeController(controller);
    },
  );

  test(
    'candidate blocks double choice and uncertain error requires retry',
    () async {
      final fixture = Fixture()..waitA = Completer<void>();
      final service = FakeAccessService(fixture.client);
      final controller = createAccessController(service);
      await controller.start();
      fixture.statusA = 500;
      controller.selectProject('a');
      controller.selectProject('b');
      expect(controller.session.candidateProjectId, 'a');
      expect(controller.known, isFalse);
      expect(controller.canSelectProject, isFalse);
      fixture.waitA!.complete();
      await settle();
      expect(controller.known, isFalse);
      expect(controller.session.candidateProjectId, 'a');
      expect(controller.session.selectedProjectId, isNull);
      expect(controller.error, isNotNull);
      controller.selectProject('b');
      expect(controller.session.candidateProjectId, 'a');
      fixture.statusA = 200;
      fixture.roleA = 'SUPERVISOR';
      await controller.resync();
      expect(controller.known, isTrue);
      expect(controller.snapshot!.project!.id, 'a');
      expect(controller.session.selectedProjectId, 'a');
      expect(controller.canSelectProject, isFalse);
      disposeController(controller);
    },
  );

  testWidgets('session displays effective role and its permissions', (
    tester,
  ) async {
    final fixture = Fixture();
    final auth = RealtimeTestAuth(fixture.client);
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
    await tester.tap(find.text('B'));
    await tester.pumpAndSettle();
    expect(find.text('Rol: SUPERVISOR'), findsOneWidget);
    expect(find.text('Rol: LAPTOP'), findsNothing);
    expect(find.text('Permisos efectivos: 2'), findsOneWidget);
    expect(auth.principalAdministrator, isFalse);
  });
}
