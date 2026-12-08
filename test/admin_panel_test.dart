import 'dart:async';
import 'dart:convert';

import 'package:control_client/core/app.dart';
import 'package:control_client/core/app_platform.dart';
import 'package:control_client/core/theme/app_theme.dart';

import 'support/provider_harness.dart';

import 'package:control_client/features/admin/data/project_service.dart';
import 'package:control_client/features/admin/presentation/admin_page.dart';
import 'package:control_client/features/auth/presentation/session_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';

import 'support/access_fake.dart';

Map<String, dynamic> project(String id, String name, {bool current = false}) =>
    {
      'id': id,
      'nombre_proyecto': name,
      'cantidad_impresora': 150,
      'cantidad_laptops': 3,
      'color_pagina_preguntas': 'VERDE',
      'proyecto_actual': current,
      'otro_campo': 'preservar',
    };

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status);

http.Response list(List<Map<String, dynamic>> items) => json({
  'page': 1,
  'perPage': 500,
  'totalItems': items.length,
  'totalPages': 1,
  'items': items,
});

PocketBase client(Future<http.Response> Function(http.Request) handler) =>
    PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient(handler),
    );

void main() {
  for (final confirm in [false, true]) {
    testWidgets('current project dialog confirm=$confirm', (tester) async {
      var records = [
        project('a', 'Anterior', current: true),
        project('b', 'Destino'),
      ];
      var writes = 0;
      var reads = 0;
      final service = ProjectService(
        client((request) async {
          if (request.method == 'GET') {
            reads++;
            return list(records);
          }
          writes++;
          expect(request.method, 'PATCH');
          expect(request.url.path, endsWith('/b'));
          expect(jsonDecode(request.body)['proyecto_actual'], true);
          expect(jsonDecode(request.body), isNot(contains('otro_campo')));
          records = [
            project('a', 'Anterior'),
            {...records.last, ...jsonDecode(request.body)},
          ];
          return json(records.last);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme,
          home: adminPage(service: service, onLogout: () {}),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Destino'));
      await tester.pumpAndSettle();
      expect(writes, 0); // Selection is local, not activation.
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        false,
      );
      await tester.ensureVisible(find.byType(SwitchListTile));
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(writes, 0); // Switching is still only a draft.
      await tester.ensureVisible(find.text('Guardar proyecto'));
      await tester.tap(find.text('Guardar proyecto'));
      // Saving stays busy while the dialog is open (indeterminate progress).
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(reads, 2); // Fresh read before the dialog.
      expect(writes, 0);
      expect(
        find.textContaining(
          'Ya existe un proyecto actual. ¿Deseas cambiarlo por este?',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Proyecto actual: Anterior'), findsOneWidget);
      final disabledSwitch = tester.widget<SwitchListTile>(
        find.byType(SwitchListTile),
      );
      expect(disabledSwitch.onChanged, isNull);
      await tester.tap(find.text(confirm ? 'Cambiar' : 'Cancelar'));
      await tester.pumpAndSettle();
      expect(writes, confirm ? 1 : 0);
      expect(reads, confirm ? 3 : 2);
      expect(records.first['proyecto_actual'], !confirm);
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        true,
      );
      if (confirm) {
        expect(find.text('Proyecto guardado.'), findsOneWidget);
        final previous = tester.widget<ListTile>(
          find.byKey(const ValueKey('a')),
        );
        expect(
          (previous.subtitle! as Text).data,
          isNot(contains('Proyecto actual')),
        );
        final destination = tester.widget<ListTile>(
          find.byKey(const ValueKey('b')),
        );
        expect(
          (destination.subtitle! as Text).data,
          contains('Proyecto actual'),
        );
      }
      expect(tester.takeException(), isNull);
    });
  }

  test(
    'create current refreshes stale list before confirmation and after save',
    () async {
      var records = <Map<String, dynamic>>[];
      var writes = 0;
      final controller = createAdminController(
        ProjectService(
          client((request) async {
            if (request.method == 'GET') return list(records);
            writes++;
            expect(request.method, 'POST');
            expect(jsonDecode(request.body)['proyecto_actual'], true);
            records = [
              project('a', 'Actual en servidor'),
              {...jsonDecode(request.body), 'id': 'new'},
            ];
            return json(records.last);
          }),
        ),
      );
      await controller.reload();
      expect(controller.current, false);
      controller.name = 'Nuevo';
      controller.setCurrent(true);
      records = [project('a', 'Actual en servidor', current: true)];
      var confirmations = 0;
      await controller.save(
        confirmChange: (previous) async {
          confirmations++;
          expect(previous.id, 'a');
          expect(controller.busy, true);
          return true;
        },
      );
      expect(confirmations, 1);
      expect(writes, 1);
      expect(controller.selectedId, 'new');
      expect(controller.projects.first.getBoolValue('proyecto_actual'), false);
      expect(controller.projects.last.getBoolValue('proyecto_actual'), true);
      controller.select(controller.projects.first);
      expect(controller.current, false);
      controller.select(controller.projects.last);
      expect(controller.current, true);
      controller.select(null);
      expect(controller.current, false);
      disposeController(controller);
    },
  );

  test('successful save with failed refresh is not a failed save', () async {
    var writes = 0;
    final controller = createAdminController(
      ProjectService(
        client((request) async {
          if (request.method == 'GET') return json({}, 503);
          writes++;
          return json({...jsonDecode(request.body), 'id': 'saved'});
        }),
      ),
    );
    controller.name = 'Conservar';
    await controller.save();
    expect(writes, 1);
    expect(controller.selectedId, 'saved');
    expect(controller.error, isNull);
    expect(controller.message, 'Guardado; no se pudo actualizar la lista');
    expect(controller.name, 'Conservar');
    expect(controller.busy, false);
    disposeController(controller);
  });

  test('failed preflight does not write or discard current draft', () async {
    var writes = 0;
    final controller = createAdminController(
      ProjectService(
        client((request) async {
          if (request.method != 'GET') writes++;
          return json({}, 403);
        }),
      ),
    );
    controller.name = 'Borrador';
    controller.setCurrent(true);
    await controller.save(confirmChange: (_) async => fail('must not confirm'));
    expect(writes, 0);
    expect(controller.current, true);
    expect(controller.name, 'Borrador');
    expect(controller.error, contains('Tus cambios se conservan'));
    expect(controller.busy, false);
    disposeController(controller);
  });

  test(
    'service logs safe operation metadata and preserves API errors',
    () async {
      final logs = <String>[];
      final originalDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
      addTearDown(() => debugPrint = originalDebugPrint);
      var fail = false;
      final service = ProjectService(
        client((request) async {
          if (fail) {
            return json({'message': 'sensitive-server-body'}, 403);
          }
          if (request.method == 'GET') {
            return list([project('technical-id', 'private-project-name')]);
          }
          return json({...jsonDecode(request.body), 'id': 'technical-id'});
        }),
      );
      await service.list();
      for (final id in <String?>[null, 'technical-id']) {
        await service.save(
          id: id,
          name: 'private-project-name',
          color: 'VERDE',
          printers: '0',
          laptops: '0',
        );
      }
      fail = true;
      await expectLater(service.list(), throwsA(isA<ClientException>()));
      for (final id in <String?>[null, 'technical-id']) {
        await expectLater(
          service.save(
            id: id,
            name: 'private-project-name',
            color: 'VERDE',
            printers: '0',
            laptops: '0',
          ),
          throwsA(isA<ClientException>()),
        );
      }
      expect(logs, [
        '[project] List start',
        '[project] List success count=1',
        '[project] Create start id=new',
        '[project] Create success id=technical-id',
        '[project] Update start id=technical-id',
        '[project] Update success id=technical-id',
        '[project] List start',
        '[project] List failure type=ClientException status=403',
        '[project] Create start id=new',
        '[project] Create failure type=ClientException status=403',
        '[project] Update start id=technical-id',
        '[project] Update failure type=ClientException status=403',
      ]);
      expect(logs.join(), isNot(contains('private-project-name')));
      expect(logs.join(), isNot(contains('sensitive-server-body')));
      expect(logs.join(), isNot(contains('nombre_proyecto')));
    },
  );

  test('validates name, integer quantities and exact schema colors', () async {
    var requests = 0;
    final service = ProjectService(
      client((_) async {
        requests++;
        return json({});
      }),
    );
    for (final value in ['', ' ', 'a' * 101]) {
      expect(ProjectService.validateName(value), isNotNull);
    }
    expect(ProjectService.validateName('a' * 100), isNull);
    for (final value in ['', '-1', '1.5', 'abc', '1e2', '+1']) {
      expect(ProjectService.validateQuantity(value), isNotNull);
      await expectLater(
        Future.sync(
          () => service.save(
            name: 'Proyecto',
            color: 'VERDE',
            printers: value,
            laptops: '0',
          ),
        ),
        throwsFormatException,
      );
    }
    for (final value in ['0', '101', '1000']) {
      expect(ProjectService.validateQuantity(value), isNull);
    }
    for (final color in ['', 'verde', 'AZUL']) {
      expect(ProjectService.validateColor(color), isNotNull);
      await expectLater(
        Future.sync(
          () => service.save(
            name: 'Proyecto',
            color: color,
            printers: '0',
            laptops: '0',
          ),
        ),
        throwsFormatException,
      );
    }
    for (final name in ['', 'a' * 101]) {
      await expectLater(
        Future.sync(
          () => service.save(
            name: name,
            color: 'VERDE',
            printers: '0',
            laptops: '0',
          ),
        ),
        throwsFormatException,
      );
    }
    expect(requests, 0);
  });

  test('list, select by id, reload, partial edit and create', () async {
    final first = project('first', 'Igual');
    final second = project('second', 'Igual');
    final writes = <http.Request>[];
    final controller = createAdminController(
      ProjectService(
        client((request) async {
          if (request.method == 'GET') {
            expect(request.url.queryParameters['filter'], isNull);
            return list([second, first]);
          }
          writes.add(request);
          return json({
            ...second,
            ...jsonDecode(request.body) as Map<String, dynamic>,
            'id': request.method == 'POST' ? 'created' : 'second',
          });
        }),
      ),
    );
    await controller.reload();
    controller.select(controller.projects.first);
    expect(controller.selectedId, 'second');
    controller.name = ' Cambio ';
    controller.printers = '0'; // Reducing quantities is allowed.
    controller.laptops = '200';
    controller.color = 'ROSADO';
    await controller.reload();
    expect(controller.selectedId, 'second');
    expect(controller.name, ' Cambio ');
    await controller.save();
    expect(writes.single.method, 'PATCH');
    expect(writes.single.url.path, '/api/collections/proyecto/records/second');
    expect(jsonDecode(writes.single.body), {
      'nombre_proyecto': 'Cambio',
      'cantidad_impresora': 0,
      'cantidad_laptops': 200,
      'color_pagina_preguntas': 'ROSADO',
      'proyecto_actual': false,
    });
    expect(controller.projects.firstWhere((p) => p.id == 'first').data, first);
    controller.select(null);
    controller.name = 'Nuevo';
    await controller.save();
    expect(writes.last.method, 'POST');
    expect(writes.last.url.path, '/api/collections/proyecto/records');
    expect(jsonDecode(writes.last.body), {
      'nombre_proyecto': 'Nuevo',
      'cantidad_impresora': 0,
      'cantidad_laptops': 0,
      'color_pagina_preguntas': 'AMARILLO',
      'proyecto_actual': false,
    });
    expect(controller.selectedId, 'created');
    await controller.reload();
    expect(controller.selectedId, 'created');
    disposeController(controller);
  });

  test(
    'API failures retain draft, selection and list, then allow retry',
    () async {
      for (final status in [0, 400, 401, 403, 500]) {
        var fail = false;
        final controller = createAdminController(
          ProjectService(
            client((request) async {
              if (fail) {
                if (status == 0) throw http.ClientException('offline');
                return json({}, status);
              }
              if (request.method == 'GET') {
                return list([project('one', 'Original')]);
              }
              return json({
                ...project('one', 'Original'),
                ...jsonDecode(request.body),
              });
            }),
          ),
        );
        await controller.reload();
        controller.select(controller.projects.single);
        controller.name = 'Borrador';
        controller.color = 'CELESTE';
        controller.printers = '12';
        fail = true;
        await controller.save();
        expect(controller.error, contains('Tus cambios se conservan'));
        expect(controller.selectedId, 'one');
        expect(controller.name, 'Borrador');
        expect(controller.color, 'CELESTE');
        expect(controller.printers, '12');
        await controller.reload();
        expect(controller.projects.single.id, 'one');
        expect(controller.name, 'Borrador');
        expect(controller.error, contains('cargar'));
        fail = false;
        await controller.save();
        expect(controller.error, isNull);
        expect(controller.message, 'Proyecto guardado.');
        disposeController(controller);
      }
    },
  );

  test(
    'prevents duplicate submits and selection changes during write',
    () async {
      final pending = Completer<http.Response>();
      var writes = 0;
      final controller = createAdminController(
        ProjectService(
          client((request) {
            if (request.method == 'GET') {
              return Future.value(list([project('created', 'Nuevo')]));
            }
            writes++;
            return pending.future;
          }),
        ),
      );
      controller.name = 'Nuevo';
      final saving = controller.save();
      await controller.save();
      controller.select(RecordModel(project('other', 'Otro')));
      await controller.reload();
      expect(controller.selectedId, isNull);
      pending.complete(json(project('created', 'Nuevo')));
      await saving;
      expect(writes, 1);
      expect(controller.selectedId, 'created');
      disposeController(controller);
    },
  );

  testWidgets(
    'empty panel validates, creates, selects and keeps failed draft',
    (tester) async {
      var fail = false;
      var writes = 0;
      Map<String, dynamic>? created;
      final service = ProjectService(
        client((request) async {
          if (request.method == 'GET') {
            return list([if (created != null) created!]);
          }
          writes++;
          if (fail) return json({}, 403);
          created = {...jsonDecode(request.body), 'id': 'created'};
          return json(created!);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme,
          home: adminPage(service: service, onLogout: () {}),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('No hay proyectos disponibles. Crea el primero.'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Guardar proyecto'));
      await tester.tap(find.text('Guardar proyecto'));
      await tester.pumpAndSettle();
      expect(find.text('Introduce el nombre.'), findsOneWidget);
      expect(writes, 0);
      await tester.enterText(find.byType(TextFormField).first, 'Prueba');
      await tester.ensureVisible(find.text('Guardar proyecto'));
      await tester.tap(find.text('Guardar proyecto'));
      await tester.pumpAndSettle();
      expect(find.text('Proyecto guardado.'), findsOneWidget);
      expect(find.text('Editar proyecto'), findsOneWidget);
      fail = true;
      await tester.enterText(find.byType(TextFormField).first, 'Conservar');
      await tester.ensureVisible(find.text('Guardar proyecto'));
      await tester.tap(find.text('Guardar proyecto'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Tus cambios se conservan'), findsOneWidget);
      expect(find.text('Conservar'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final role in ['ADMINISTRADOR', 'LAPTOP']) {
    testWidgets('login routes $role and logout clears session', (tester) async {
      final requests = <http.Request>[];
      final pb = client((request) async {
        requests.add(request);
        if (request.url.path.endsWith('auth-with-password')) {
          return json({
            'token':
                'e30.${base64Url.encode(utf8.encode(jsonEncode({'exp': 4102444800, 'type': 'auth', 'id': 'user'}))).replaceAll('=', '')}.test',
            'record': {'id': 'user', 'rol': 'role'},
          });
        }
        if (request.url.path.contains('/rol/')) {
          return json({'id': 'role', 'nombre_rol': role});
        }
        if (request.url.path.endsWith('/usuario/records/user')) {
          expect(request.method, 'GET');
          return json({'id': 'user', 'rol': 'role'});
        }
        if (request.url.path == '/api/health') return json({'code': 200});
        if (request.url.path.contains('/proyecto_usuario/')) return list([]);
        if (request.url.path.contains('/proyecto/')) {
          return list(
            role == 'ADMINISTRADOR'
                ? []
                : [project('one', 'Activo', current: true)],
          );
        }
        throw StateError('Unexpected request ${request.url}');
      });
      final auth = RealtimeTestAuth(pb);
      expect(identical(auth.access.client, pb), true);
      await tester.pumpWidget(
        ControlApp(service: auth, platform: AppPlatform.windowsDesktop),
      );
      await tester.enterText(find.byType(TextFormField).first, 'user');
      await tester.enterText(find.byType(TextFormField).last, 'secret');
      await tester.tap(find.text('Entrar'));
      await tester.pumpAndSettle();
      expect(pb.authStore.record?.id, 'user');
      if (role == 'ADMINISTRADOR') {
        expect(
          find.byType(AdminPage),
          findsOneWidget,
          reason: requests.map((r) => r.url.path).join('\n'),
        );
        expect(
          requests.any(
            (r) => r.url.queryParameters['filter'] == 'proyecto_actual = true',
          ),
          isFalse,
        );
        await tester.tap(find.byTooltip('Open navigation menu'));
        await tester.pumpAndSettle();
        final menu = find.descendant(
          of: find.byType(Drawer),
          matching: find.byType(ListTile),
        );
        expect(menu, findsNWidgets(2));
        expect(find.text('Usuarios'), findsOneWidget);
        expect(find.textContaining('EXCEL'), findsNothing);
        expect(find.textContaining('Eliminar'), findsNothing);
        await tester.tap(menu.first);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Cerrar sesión'));
      } else {
        expect(find.byType(AdminPage), findsNothing);
        expect(find.byType(SessionPage), findsOneWidget);
        expect(find.byType(Drawer), findsNothing);
        expect(find.text('Proyecto: Activo'), findsNothing);
        expect(find.textContaining('Solo perfil personal'), findsOneWidget);
        await tester.tap(find.text('Cerrar sesión'));
      }
      await tester.pumpAndSettle();
      expect(pb.authStore.record, isNull);
      expect(find.text('Iniciar sesión'), findsOneWidget);
      expect(
        requests.every(
          (r) => r.method == 'GET' || r.url.path.endsWith('auth-with-password'),
        ),
        isTrue,
      );
      // Dispose the login animation timer.
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('narrow panel supports selection, reload and large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
          child: adminPage(
            service: ProjectService(
              client((_) async => list([project('one', 'Proyecto de prueba')])),
            ),
            onLogout: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Proyecto de prueba'));
    await tester.pumpAndSettle();
    expect(find.text('Editar proyecto'), findsOneWidget);
    await tester.tap(find.text('Recargar'));
    await tester.pumpAndSettle();
    expect(find.text('Editar proyecto'), findsOneWidget);
    await tester.ensureVisible(find.text('Guardar proyecto'));
    expect(tester.takeException(), isNull);
  });
}
