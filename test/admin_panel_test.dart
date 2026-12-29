import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:control_client/app.dart';
import 'package:control_client/core/app_platform.dart';
import 'package:control_client/core/theme/app_theme.dart';
import 'package:control_client/shared/widgets/feedback_band.dart';
import 'package:control_client/shared/widgets/mosaic_loader.dart';

import 'support/provider_harness.dart';

import 'package:control_client/features/admin/data/project_service.dart';
import 'package:control_client/features/admin/application/admin_controller.dart';
import 'package:control_client/features/admin/presentation/admin_page.dart';
import 'package:control_client/features/admin/presentation/turn_section.dart';
import 'package:control_client/features/access/presentation/session_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';

import 'support/access_fake.dart';

Map<String, dynamic> project(String id, String name) => {
  'id': id,
  'nombre_proyecto': name,
  'cantidad_impresora': 150,
  'cantidad_laptops': 3,
  'color_pagina_preguntas': 'VERDE',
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

Future<AdminController> pumpProjects(
  WidgetTester tester, {
  MediaQueryData? media,
  List<Map<String, dynamic>> projects = const [],
}) async {
  final panel = adminPage(
    service: ProjectService(client((_) async => list(projects))),
    onLogout: () {},
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: appTheme,
      home: media == null ? panel : MediaQuery(data: media, child: panel),
    ),
  );
  await tester.pumpAndSettle();
  final page = find.byType(AdminPage);
  return ProviderScope.containerOf(
    tester.element(page),
    listen: false,
  ).read(adminProvider(tester.widget<AdminPage>(page).session).notifier);
}

void main() {
  testWidgets('project actions expand once and become inert while closing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpProjects(
      tester,
      projects: [project('a', 'Primero'), project('b', 'Segundo')],
    );
    final action = find.text('Cargar BASE');
    final first = find.byKey(const ValueKey('a'));
    final second = find.byKey(const ValueKey('b'));
    double top() => tester.getTopLeft(first).dy;
    double opacity() => tester
        .widget<FadeTransition>(
          find
              .ancestor(of: action, matching: find.byType(FadeTransition))
              .first,
        )
        .opacity
        .value;
    final initial = top();
    expect(action, findsNothing);
    await tester.tap(first);
    await tester.pump();
    expect(top(), initial);
    expect(opacity(), 0);
    await tester.pump(const Duration(milliseconds: 100));
    final entering = top();
    final anchor = tester.getTopLeft(action);
    expect(opacity(), closeTo(.5, .01));
    await tester.pump(const Duration(milliseconds: 200));
    final expanded = top();
    expect(entering, inExclusiveRange(initial, expanded));
    expect(tester.getTopLeft(action), anchor);
    expect(opacity(), 1);
    expect(action.hitTestable(), findsOneWidget);
    final oldReset = tester.widget<OutlinedButton>(
      find.ancestor(
        of: find.text('Reiniciar proyecto'),
        matching: find.byWidgetPredicate((widget) => widget is OutlinedButton),
      ),
    ).onPressed!;
    await tester.tap(second);
    await tester.pump();
    oldReset();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.widget<ListTile>(second).selected, isTrue);
    expect(action, findsOneWidget);
    expect(top(), expanded);
    expect(opacity(), 1);

    await tester.tap(find.text('Nuevo proyecto').first);
    await tester.pump();
    expect(top(), expanded);
    await tester.pump(const Duration(milliseconds: 100));
    expect(top(), inExclusiveRange(initial, expanded));
    expect(opacity(), closeTo(.5, .01));
    expect(action.hitTestable(), findsNothing);
    expect(Focus.of(tester.element(action)).canRequestFocus, isFalse);
    expect(find.bySemanticsLabel('Cargar BASE'), findsNothing);
    await tester.pump(const Duration(milliseconds: 100));
    expect(opacity(), 0);
    expect(top(), inExclusiveRange(initial, expanded));
    await tester.pump(const Duration(milliseconds: 100));
    expect(top(), initial);
    expect(action, findsNothing);
  });

  testWidgets('project bands stay, then fade and move the panel when cleared', (
    tester,
  ) async {
    final controller = await pumpProjects(tester);
    double top() => tester.getTopLeft(find.text('Recargar')).dy;
    const message = 'No se guardó el proyecto.';
    double opacity() => tester
        .widget<FadeTransition>(
          find
              .ancestor(
                of: find.text(message),
                matching: find.byType(FadeTransition),
              )
              .first,
        )
        .opacity
        .value;
    final initial = top();
    controller.report(const AppFeedback.error(message));
    await tester.pump();
    expect(top(), initial);
    await tester.pump(const Duration(milliseconds: 100));
    final entering = top();
    expect(opacity(), closeTo(.5, .01));
    await tester.pump(const Duration(milliseconds: 200));
    final visible = top();
    expect(entering, inExclusiveRange(initial, visible));
    expect(visible - initial, tester.getSize(find.byType(FeedbackBand)).height);
    // No expiry: the band lives until the next action or its X clears it.
    await tester.pump(const Duration(seconds: 10));
    expect(controller.feedback, const AppFeedback.error(message));
    expect(top(), visible);
    await tester.tap(find.byTooltip('Cerrar aviso'));
    await tester.pump();
    expect(top(), visible);
    await tester.pump(const Duration(milliseconds: 100));
    expect(opacity(), closeTo(.5, .01));
    expect(top(), inExclusiveRange(initial, visible));
    expect(find.bySemanticsLabel(RegExp(message)), findsNothing);
    await tester.pump(const Duration(milliseconds: 100));
    expect(top(), inExclusiveRange(initial, visible));
    await tester.pump(const Duration(milliseconds: 100));
    expect(top(), initial);
    expect(find.text(message), findsNothing);

    controller.report(const AppFeedback.error('Primer error'));
    await tester.pumpAndSettle();
    controller.report(const AppFeedback.error('Otro error'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.bySemanticsLabel(RegExp('Primer error')), findsNothing);
    expect(find.bySemanticsLabel(RegExp('Otro error')), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('Primer error'), findsNothing);
    await tester.pump(const Duration(seconds: 10));
    expect(find.text('Otro error'), findsOneWidget);
    controller.dismissFeedback();
    await tester.pumpAndSettle();
    expect(top(), initial);
  });

  for (final accessible in [true, false]) {
    testWidgets('project actions skip motion (accessible=$accessible)', (
      tester,
    ) async {
      await pumpProjects(
        tester,
        media: MediaQueryData(
          accessibleNavigation: accessible,
          disableAnimations: !accessible,
          size: const Size(800, 600),
        ),
        projects: [project('a', 'Primero')],
      );
      final tile = find.byKey(const ValueKey('a'));
      final initial = tester.getTopLeft(tile);
      await tester.tap(tile);
      await tester.pump();
      final expanded = tester.getTopLeft(tile);
      expect(expanded.dy, greaterThan(initial.dy));
      expect(find.text('Cargar BASE').hitTestable(), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.getTopLeft(tile), expanded);
      await tester.tap(find.text('Nuevo proyecto').first);
      await tester.pump();
      expect(find.text('Cargar BASE'), findsNothing);
      expect(tester.getTopLeft(tile), initial);
    });

    testWidgets(
      'notices skip motion with accessibleNavigation=$accessible, disableAnimations=${!accessible}',
      (tester) async {
        final controller = await pumpProjects(
          tester,
          media: MediaQueryData(
            accessibleNavigation: accessible,
            disableAnimations: !accessible,
          ),
        );
        final initial = tester.getTopLeft(find.text('Recargar'));
        controller.report(const AppFeedback.error('Error'));
        await tester.pump();
        expect(
          tester.getTopLeft(find.text('Recargar')).dy - initial.dy,
          tester.getSize(find.byType(FeedbackBand)).height,
        );
        await tester.pump(const Duration(seconds: 10));
        expect(find.text('Error'), findsOneWidget);
        controller.dismissFeedback();
        await tester.pump();
        expect(find.text('Error'), findsNothing);
        expect(tester.getTopLeft(find.text('Recargar')), initial);
      },
    );
  }

  testWidgets('BASE and additional seats keep their own confirmation', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: adminPage(
          service: ProjectService(
            client((request) async {
              expect(request.method, 'GET');
              return list([project('a', 'Destino')]);
            }),
          ),
          onLogout: () {},
          pickFile: ({required acceptedTypeGroups}) async =>
              XFile.fromData(Uint8List(1), name: 'base.xlsx'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Destino'));
    await tester.pumpAndSettle();
    for (final (label, preposition) in [
      ('Cargar BASE', 'en'),
      ('Agregar butacas', 'a'),
    ]) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('$label $preposition Destino'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
    }
  });

  testWidgets(
    'BASE opens an unsaved turn proposal scoped to the selected project',
    (tester) async {
      final calls = <String>[];
      final service = ProjectService(
        client((request) async {
          if (request.url.path.endsWith('/turnos')) {
            calls.add('${request.method} ${request.url.path}');
            return json({
              'version': 'v1',
              'limite': 20,
              'butacas': [2, 7],
              'turnos': [],
            });
          }
          if (request.method == 'POST') {
            expect(request.url.path, '/api/control/proyectos/a/base');
            return json({'created': 2, 'omitted': 0, 'rows': []});
          }
          return list([project('a', 'Destino'), project('b', 'Otro')]);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme,
          home: adminPage(
            service: service,
            onLogout: () {},
            pickFile: ({required acceptedTypeGroups}) async =>
                XFile.fromData(Uint8List(1), name: 'base.xlsx'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final label in ['Destino', 'Cargar BASE', 'Continuar', 'Cerrar']) {
        await tester.ensureVisible(find.text(label));
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }
      expect(calls, ['GET /api/control/proyectos/a/turnos']);
      expect(find.text('Turnos · Sin guardar'), findsOneWidget);
      final other = find.byKey(const ValueKey('b'));
      final section = find.byType(TurnSection);
      final fields = find.descendant(
        of: section,
        matching: find.byType(TextFormField),
      );
      await tester.enterText(fields.last, '6');
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      for (final width in [1440.0, 768.0]) {
        tester.view.physicalSize = Size(width, 1000);
        await tester.pumpAndSettle();
        final bounds = tester.getRect(section);
        expect(
          bounds.top,
          greaterThan(tester.getBottomLeft(find.text('Completar recintos')).dy),
        );
        expect(
          bounds.bottom,
          lessThan(tester.getTopLeft(find.text('Reiniciar proyecto')).dy),
        );
        expect(bounds.bottom, lessThan(tester.getTopLeft(other).dy));
        final editor = tester.getTopLeft(find.text('Editar proyecto'));
        if (width == 1440) {
          expect(editor.dx, greaterThan(bounds.right));
        } else {
          expect(editor.dy, greaterThan(bounds.bottom));
        }
        expect(
          find.descendant(of: section, matching: find.text('6')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
      expect(tester.widget<ListTile>(other).enabled, isFalse);
      await tester.ensureVisible(find.text('Cancelar'));
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(tester.widget<ListTile>(other).enabled, isTrue);
      await tester.ensureVisible(other);
      await tester.tap(other);
      await tester.pumpAndSettle();
      expect(find.text('Guardar turnos'), findsNothing);
      expect(calls.length, 1);
    },
  );

  testWidgets('Completar recintos locks the target and shows omissions', (
    tester,
  ) async {
    final selection = Completer<XFile?>();
    final upload = Completer<void>();
    var uploads = 0;
    final service = ProjectService(
      client((request) async {
        if (request.method == 'GET') {
          return list([project('a', 'Otro'), project('b', 'Destino')]);
        }
        uploads++;
        await upload.future;
        expect(request.url.path, '/api/control/proyectos/b/base');
        expect(request.body, contains('completar_recintos'));
        if (uploads == 2) {
          return json({
            'message': 'Revisa la columna P.',
            'rows': [
              for (final row in [3, 4])
                {'row': row, 'status': 'error', 'reason': 'Falta recinto.'},
            ],
          }, 400);
        }
        final result = {
          'created': 0,
          'updated': 2,
          'message': 'Importación procesada.',
          'omitted': 1,
          'rows': [
            {'row': 4, 'status': 'omitted', 'reason': 'Ya tiene recinto.'},
          ],
        };
        return http.Response.bytes(utf8.encode(jsonEncode(result)), 200);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: adminPage(
          service: service,
          onLogout: () {},
          pickFile: ({required acceptedTypeGroups}) {
            expect(acceptedTypeGroups.single.extensions, ['xlsx']);
            return selection.future;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final action = find.text('Completar recintos');
    expect(action, findsNothing);
    await tester.tap(find.text('Destino'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pumpAndSettle();
    final other = find.byKey(const ValueKey('a'));
    expect(find.byType(MosaicLoader), findsNothing);
    expect(tester.widget<ListTile>(other).enabled, isFalse);
    selection.complete(XFile.fromData(Uint8List(1), name: 'base.xlsx'));
    await tester.pumpAndSettle();
    expect(find.textContaining('«Destino»'), findsOneWidget);
    expect(find.byType(MosaicLoader), findsNothing);
    expect(find.textContaining('por número de butaca'), findsOneWidget);
    expect(uploads, 0);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(uploads, 0);
    await tester.tap(action);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continuar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(MosaicLoader), findsOneWidget);
    expect(find.byType(BackdropFilter), findsOneWidget);
    upload.complete();
    await tester.pumpAndSettle();
    expect(find.byType(MosaicLoader), findsNothing);
    expect(uploads, 1);
    expect(find.text('Completadas: 2. Omitidas: 1.'), findsOneWidget);
    expect(find.text('Importación procesada.'), findsOneWidget);
    expect(find.text('Fila 4: Ya tiene recinto.'), findsOneWidget);
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    // The result dialog is the only sink: no inline copy after closing it.
    expect(
      find.text('Completar recintos: Completadas: 2. Omitidas: 1.'),
      findsNothing,
    );
    expect(find.textContaining('Completadas'), findsNothing);
    expect(tester.widget<ListTile>(other).enabled, isTrue);
    await tester.tap(action);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();
    expect(find.text('Revisar importación de BASE'), findsOneWidget);
    expect(find.byType(MosaicLoader), findsNothing);
    expect(find.text('Revisa la columna P.'), findsOneWidget);
    expect(find.text('Filas 3 a 4: Falta recinto.'), findsOneWidget);
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    expect(tester.widget<ListTile>(other).enabled, isTrue);
  });

  testWidgets('editing a project sends only editable fields', (tester) async {
    final loading = Completer<void>();
    final saving = Completer<void>();
    var records = [project('a', 'Anterior'), project('b', 'Destino')];
    var writes = 0;
    var reads = 0;
    final service = ProjectService(
      client((request) async {
        if (request.method == 'GET') {
          reads++;
          await loading.future;
          return list(records);
        }
        writes++;
        await saving.future;
        expect(request.method, 'PATCH');
        expect(request.url.path, endsWith('/b'));
        // Deliberado: evita reintroducir el campo legado en escrituras.
        expect(jsonDecode(request.body), isNot(contains('otro_campo')));
        records = [
          records.first,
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
    await tester.pump();
    expect(find.byType(MosaicLoader), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byTooltip('Cerrar sesión').hitTestable(), findsOneWidget);
    loading.complete();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Destino'));
    await tester.pumpAndSettle();
    expect(writes, 0); // Selection is local, not activation.
    expect(find.byType(SwitchListTile), findsNothing);
    await tester.ensureVisible(find.text('Guardar proyecto'));
    await tester.tap(find.text('Guardar proyecto'));
    await tester.pump();
    expect(find.byType(MosaicLoader), findsOneWidget);
    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(find.byTooltip('Cerrar sesión').hitTestable(), findsNothing);
    saving.complete();
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsNothing);
    expect(writes, 1);
    expect(reads, 2);
    expect(lastNotice(tester)?.text, 'Proyecto guardado.');
    expect(tester.takeException(), isNull);
  });

  test('create omits legacy fields and refreshes the list', () async {
    var records = <Map<String, dynamic>>[];
    var writes = 0;
    final controller = createAdminController(
      ProjectService(
        client((request) async {
          if (request.method == 'GET') return list(records);
          writes++;
          expect(request.method, 'POST');
          // Deliberado: evita reintroducir el campo legado en escrituras.
          records = [
            project('a', 'Proyecto existente'),
            {...jsonDecode(request.body), 'id': 'new'},
          ];
          return json(records.last);
        }),
      ),
    );
    await controller.reload();
    controller.name = 'Nuevo';
    records = [project('a', 'Proyecto existente')];
    await controller.save();
    expect(writes, 1);
    expect(controller.selectedId, 'new');
    expect(controller.projects.map((p) => p.id), containsAll(['a', 'new']));
    disposeController(controller);
  });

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
    expect(noticeFor(controller)?.text, 'Proyecto guardado.');
    expect(
      controller.feedback,
      const AppFeedback.uncertain(
        'Proyecto guardado, pero no se pudo actualizar la lista. Pulsa Recargar.',
      ),
    );
    expect(controller.name, 'Conservar');
    expect(controller.busy, false);
    disposeController(controller);
  });

  test('failed project write retains the draft', () async {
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
    await controller.save();
    expect(writes, 1);
    expect(controller.name, 'Borrador');
    expect(controller.feedback?.kind, FeedbackKind.error);
    expect(controller.feedback?.text, startsWith('No se guardó el proyecto.'));
    expect(controller.feedback?.text, contains('Tus cambios se conservan'));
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
      await expectLater(service.list(), throwsA(isA<ForbiddenError>()));
      for (final id in <String?>[null, 'technical-id']) {
        await expectLater(
          service.save(
            id: id,
            name: 'private-project-name',
            color: 'VERDE',
            printers: '0',
            laptops: '0',
          ),
          throwsA(isA<ForbiddenError>()),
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

  test(
    'project reset posts the exact confirmation without exposing logs',
    () async {
      final logs = <String>[];
      final originalDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
      addTearDown(() => debugPrint = originalDebugPrint);
      final service = ProjectService(
        client((request) async {
          expect(request.method, 'POST');
          expect(request.url.path, '/api/control/proyectos/p%2F1/reset');
          expect(jsonDecode(request.body), {
            'confirmation': 'Proyecto privado',
          });
          return json({'reset': true});
        }),
      );
      await service.reset(id: 'p/1', confirmation: 'Proyecto privado');
      expect(logs, ['[project] Reset start', '[project] Reset success']);
      expect(logs.join(), isNot(contains('Proyecto privado')));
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
        throwsA(isA<ValidationError>()),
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
        throwsA(isA<ValidationError>()),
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
        throwsA(isA<ValidationError>()),
      );
    }
    expect(requests, 0);
  });

  test('a project draft is edited only when saving would change it', () {
    final controller = createAdminController(
      ProjectService(client((_) async => throw StateError('No requests'))),
    );
    final saved = Project.fromRecord(RecordModel(project('p', 'Igual')));
    bool edited(void Function() edit, {Project? from}) {
      controller.projects = [saved];
      controller.select(from);
      edit();
      return controller.state.projectEdited;
    }

    expect(edited(() {}, from: saved), isFalse);
    expect(edited(() => controller.name = ' Igual ', from: saved), isFalse);
    expect(edited(() => controller.name = 'Otro', from: saved), isTrue);
    expect(edited(() => controller.color = 'ROSADO', from: saved), isTrue);
    expect(edited(() => controller.printers = '9', from: saved), isTrue);
    expect(edited(() => controller.laptops = '9', from: saved), isTrue);
    expect(edited(() {}), isFalse);
    expect(edited(() => controller.name = 'Nuevo'), isTrue);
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
    });
    final listed = controller.projects.firstWhere((p) => p.id == 'first');
    expect(
      (listed.name, listed.printers, listed.laptops, listed.color),
      (
        first['nombre_proyecto'],
        first['cantidad_impresora'],
        first['cantidad_laptops'],
        first['color_pagina_preguntas'],
      ),
    );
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
        expect(
          controller.feedback?.kind,
          status == 0 || status == 500
              ? FeedbackKind.uncertain
              : FeedbackKind.error,
        );
        expect(controller.feedback?.text, contains('Tus cambios se conservan'));
        expect(controller.selectedId, 'one');
        expect(controller.name, 'Borrador');
        expect(controller.color, 'CELESTE');
        expect(controller.printers, '12');
        await controller.reload();
        expect(controller.projects.single.id, 'one');
        expect(controller.name, 'Borrador');
        expect(controller.feedback?.text, contains('cargar'));
        fail = false;
        await controller.save();
        expect(controller.feedback, isNull);
        expect(noticeFor(controller)?.text, 'Proyecto guardado.');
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
      controller.select(Project.fromRecord(RecordModel(project('other', 'Otro'))));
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
      expect(lastNotice(tester)?.text, 'Proyecto guardado.');
      expect(find.text('Editar proyecto'), findsOneWidget);
      fail = true;
      await tester.enterText(find.byType(TextFormField).first, 'Conservar');
      await tester.ensureVisible(find.text('Guardar proyecto'));
      await tester.tap(find.text('Guardar proyecto'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Tus cambios se conservan'), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byTooltip('Cerrar sesión').hitTestable(), findsOneWidget);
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
          return json({
            'id': 'role',
            'nombre_rol': role,
            if (role == 'ADMINISTRADOR') 'permisos': ['projects', 'users'],
          });
        }
        if (request.url.path.endsWith('/usuario/records/user')) {
          expect(request.method, 'GET');
          return json({'id': 'user', 'rol': 'role'});
        }
        if (request.url.path == '/api/health') return json({'code': 200});
        if (request.url.path.contains('/usuario_roles_permisos/')) return list([]);
        if (request.url.path.contains('/permiso/')) {
          return list([
            {'id': 'projects', 'codigo_permiso': 'PANTALLA_PROYECTOS'},
            {'id': 'users', 'codigo_permiso': 'PANTALLA_USUARIOS'},
          ]);
        }
        if (request.url.path.contains('/proyecto/')) {
          return list(
            role == 'ADMINISTRADOR' ? [] : [project('one', 'Proyecto uno')],
          );
        }
        throw StateError('Unexpected request ${request.url}');
      });
      final auth = RealtimeTestAuth(pb);
      expect(identical(auth.access.client, pb), true);
      await tester.pumpWidget(
        ControlApp(
          service: auth,
          platform: AppPlatform.windowsDesktop,
          adminPageBuilder: buildAdminPage,
        ),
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
        // Deliberado: protege contra un filtro por la antigua marca global.
        await tester.tap(find.byTooltip('Navegación'));
        await tester.pumpAndSettle();
        final projectsTile = find.descendant(
          of: find.byType(Drawer),
          matching: find.byKey(const ValueKey('PANTALLA_PROYECTOS')),
        );
        final usersTile = find.descendant(
          of: find.byType(Drawer),
          matching: find.byKey(const ValueKey('PANTALLA_USUARIOS')),
        );
        expect(projectsTile, findsOneWidget);
        expect(usersTile, findsOneWidget);
        expect(find.text('Usuarios'), findsOneWidget);
        expect(find.textContaining('EXCEL'), findsNothing);
        expect(find.textContaining('Eliminar'), findsNothing);
        await tester.tap(projectsTile);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Cerrar sesión'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(FilledButton, 'Cerrar sesión'),
        );
      } else {
        expect(find.byType(AdminPage), findsNothing);
        expect(find.byType(SessionPage), findsOneWidget);
        expect(find.byType(Drawer), findsNothing);
        expect(find.textContaining('Solo perfil personal'), findsOneWidget);
        await tester.tap(find.byTooltip('Cerrar sesión'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(FilledButton, 'Cerrar sesión'),
        );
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

  for (final (size, scale, sideBySide) in [
    (const Size(1440, 900), 1.0, true),
    (const Size(1024, 768), 1.0, true),
    (const Size(1024, 768), 1.6, false),
    (const Size(800, 1280), 1.0, false),
  ]) {
    testWidgets('project list and editor adapt at $size, scale $scale', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme,
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: adminPage(
                service: ProjectService(
                  client((_) async => list([project('one', 'Proyecto A')])),
                ),
                onLogout: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Proyecto A'));
      await tester.pumpAndSettle();
      final tile = tester.getRect(find.byKey(const ValueKey('one')));
      Rect button(String label) => tester.getRect(
        find.ancestor(
          of: find.text(label),
          matching: find.byWidgetPredicate(
            (w) => label == 'Cargar BASE'
                ? w is FilledButton
                : w is OutlinedButton,
          ),
        ),
      );
      final load = button('Cargar BASE');
      final add = button('Agregar butacas');
      final complete = button('Completar recintos');
      final reset = button('Reiniciar proyecto');
      expect(load.left, tile.left);
      expect(load.width, tile.width);
      expect(reset.left, load.left);
      expect(reset.width, load.width);
      expect(reset.top - complete.bottom, greaterThanOrEqualTo(24));
      expect(add.top - load.bottom, greaterThanOrEqualTo(16));
      expect(add.left, load.left);
      expect(complete.right, load.right);
      expect(add.width, complete.width);
      if (scale == 1) {
        expect(add.top, complete.top);
        expect(add.height, complete.height);
        expect(add.right, lessThan(complete.left));
      } else {
        expect(complete.top - add.bottom, greaterThanOrEqualTo(16));
        expect(add.width, load.width);
      }
      final editor = tester.getRect(find.text('Editar proyecto'));
      if (sideBySide) {
        expect(editor.left, greaterThan(tile.right));
      } else {
        expect(editor.top, greaterThan(tile.bottom));
      }
      await tester.ensureVisible(find.text('Guardar proyecto'));
      expect(find.text('Guardar proyecto').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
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

  testWidgets('project reset requires exact name and warns about its scope', (
    tester,
  ) async {
    var resetRequests = 0;
    final service = ProjectService(
      client((request) async {
        if (request.method == 'GET') {
          return list([project('one', 'Proyecto de prueba')]);
        }
        expect(request.method, 'POST');
        expect(request.url.path, '/api/control/proyectos/one/reset');
        expect(jsonDecode(request.body), {
          'confirmation': 'Proyecto de prueba',
        });
        resetRequests++;
        return json({'reset': true});
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: adminPage(service: service, onLogout: () {}),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Proyecto de prueba'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reiniciar proyecto'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Se eliminarán los bloques, eventos, butacas'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Se conservarán el proyecto y su configuración'),
      findsOneWidget,
    );
    FilledButton resetButton() => tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Reiniciar'),
    );
    expect(resetButton().onPressed, isNull);
    await tester.enterText(find.byType(TextField).last, 'proyecto de prueba');
    await tester.pump();
    // A mismatch keeps the dialog open with a disabled button and says why.
    expect(resetButton().onPressed, isNull);
    expect(find.text('El nombre no coincide.'), findsOneWidget);
    await tester.tap(find.text('Reiniciar').last, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(resetRequests, 0);
    await tester.tap(find.text('Cancelar').last);
    await tester.pumpAndSettle();

    // The name to type is the saved one, not the unsaved editor draft.
    expect(find.text('Color de página de copia'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Nombre del proyecto'),
      'Borrador sin guardar',
    );
    await tester.tap(find.text('Reiniciar proyecto'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('escribe exactamente: Proyecto de prueba'),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextField).last, 'Proyecto de prueba');
    await tester.pump();
    expect(find.text('El nombre no coincide.'), findsNothing);
    await tester.tap(find.text('Reiniciar').last);
    await tester.pumpAndSettle();
    expect(resetRequests, 1);
    expect(lastNotice(tester)?.text, 'El proyecto se reinició.');
    expect(tester.takeException(), isNull);
  });

  test('a rejected reset is not applied; a dropped one is uncertain', () async {
    for (final (status, kind) in [
      (400, FeedbackKind.error),
      (0, FeedbackKind.uncertain),
    ]) {
      final controller = createAdminController(
        ProjectService(
          client((request) async {
            if (request.method == 'GET') {
              return list([project('one', 'Proyecto')]);
            }
            if (status == 0) throw http.ClientException('offline');
            return json({'message': 'sensitive'}, status);
          }),
        ),
      );
      await controller.reload();
      controller.select(controller.projects.single);
      await controller.resetProject(confirmation: 'Proyecto');
      expect(controller.feedback?.kind, kind);
      if (kind == FeedbackKind.error) {
        expect(controller.feedback?.text, startsWith('No se reinició el proyecto.'));
        expect(controller.feedback?.text, isNot(contains('No lo repitas')));
      } else {
        expect(controller.feedback?.text, contains('No lo repitas'));
      }
      expect(controller.feedback?.text, isNot(contains('sensitive')));
      expect(noticeFor(controller), isNull);
      disposeController(controller);
    }
  });
}
