import 'dart:convert';

import 'package:control_client/core/feedback.dart';
import 'package:control_client/core/notices.dart';
import 'package:control_client/core/theme/app_theme.dart';
import 'package:control_client/features/admin/application/turn_controller.dart';
import 'package:control_client/features/admin/data/turn_service.dart';
import 'package:control_client/features/admin/presentation/turn_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:toastification/toastification.dart';

void main() {
  late List<http.Request> requests;
  late TurnService service;
  late List<Map<String, dynamic>> turns;
  late bool conflict;
  late List<int> seats;
  late int limit;
  setUp(() {
    seats = [1, 4, 9];
    limit = 2;
    requests = [];
    turns = [];
    conflict = false;
    service = TurnService(
      PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((req) async {
          requests.add(req);
          if (req.url.path == '/api/control/proyectos/a/bloques') {
            if (req.method == 'POST') {
              expect(jsonDecode(req.body), {'version': 'preview'});
              if (conflict) {
                return http.Response('{"message":"Datos cambiaron."}', 409);
              }
              turns = [
                {
                  'id': 'saved',
                  'orden': 1,
                  'inicio': 1,
                  'fin': 9,
                  'bloqueado': true,
                },
              ];
            }
            return http.Response(
              jsonEncode({
                'proyecto': 'Proyecto A',
                'version': 'preview',
                'turnos': [
                  {'orden': 1},
                ],
                'sectores': [
                  for (final s in ['SOBRES', 'ORIGINAL', 'COPIA', 'PREGUNTAS'])
                    {'nombre': 'IMPRESION_$s', 'cantidad': 1},
                ],
                'total': 4,
              }),
              200,
            );
          }
          expect(req.url.path, '/api/control/proyectos/a/turnos');
          if (req.method == 'PUT') {
            if (conflict) return http.Response('{"message":"conflict"}', 409);
            final body = jsonDecode(req.body);
            expect(body['version'], 'v1');
            turns = [
              for (final t in body['turnos'])
                {
                  ...t as Map<String, dynamic>,
                  'id': 'saved',
                  'bloqueado': false,
                },
            ];
          }
          return http.Response(
            jsonEncode({
              'version': 'v1',
              'limite': limit,
              'butacas': seats,
              'turnos': turns,
            }),
            200,
          );
        }),
      ),
      'a',
      () => true,
    );
  });

  testWidgets('generación plegada: cancelar, conflicto y confirmar una vez', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: ToastificationWrapper(
          child: MaterialApp(
            theme: appTheme,
            builder: (_, child) => NoticeHost(child: child!),
            home: Scaffold(
              body: SingleChildScrollView(
                child: TurnSection(
                  service: service,
                  enabled: true,
                  allowGeneration: true,
                  onDraft: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('Generar bloques');
    expect(find.textContaining('Proyecto A'), findsOneWidget);
    expect(find.textContaining('Preguntas: 1'), findsOneWidget);
    expect(find.textContaining('Total de bloques nuevos: 4'), findsOneWidget);
    await tap('Cancelar');
    expect(requests.single.method, 'GET');
    conflict = true;
    await tap('Generar bloques');
    await tap('Confirmar');
    expect(find.text('No se generaron los bloques. Datos cambiaron.'), findsOneWidget);
    expect(find.text('Bloques generados.'), findsNothing);
    expect(requests.last.url.path, endsWith('/turnos'));
    conflict = false;
    await tester.tap(find.text('Generar bloques'));
    await tester.tap(find.text('Generar bloques'));
    await tester.pumpAndSettle();
    await tap('Confirmar');
    expect(requests.map((r) => r.method), [
      'GET',
      'GET',
      'POST',
      'GET',
      'GET',
      'POST',
      'GET',
    ]);
    expect(find.text('Bloques generados.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('Bloques generados.'), findsNothing);
    await tap('Turnos');
    expect(find.text('Con bloques'), findsOneWidget);
  });

  test('coverage counts real seats, supports unit ranges, rejects overlap and refreshes stale edits', () async {
    final c = TurnController(service);
    await c.load();
    c.add(1);
    c.rows.first
      ..start = '1'
      ..end = '4';
    c.add(2);
    c.rows.last
      ..start = '4'
      ..end = '4';
    expect(c.validation, contains('Turno 2'));
    expect(await c.save(), isFalse);
    expect(requests.length, 1);
    c.rows.last
      ..start = '9'
      ..end = '9';
    expect(c.coverage.counts, {1: 2, 2: 1});
    expect(c.coverage.missing, isEmpty);
    conflict = true;
    expect(await c.save(), isFalse);
    expect(requests.map((r) => r.method), ['GET', 'PUT', 'GET']);
    expect(c.rows, isEmpty);
    expect(c.notice?.kind, FeedbackKind.error);
    expect(c.notice?.text, contains('cambiaron'));
  });

  Future<void> pumpSheet(
    WidgetTester tester, {
    bool reduced = false,
    bool accessible = false,
    String? mode = 'cargar',
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: MediaQuery(
          data: MediaQueryData(
            disableAnimations: reduced,
            accessibleNavigation: accessible,
          ),
          child: Scaffold(
            body: SingleChildScrollView(
              child: TurnSection(
                service: service,
                enabled: true,
                afterImport: mode,
                onDraft: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  List<String> values(WidgetTester tester) => [
    for (final field in tester.widgetList<EditableText>(
      find.byType(EditableText),
    ))
      if (!field.readOnly) field.controller.text,
  ];

  testWidgets(
    'append transfers BASE end and only automatic starts follow corrections',
    (tester) async {
      seats = [1, 30, 65, 100];
      limit = 3;
      await pumpSheet(tester);
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('Añadir turno'));
        await tester.pumpAndSettle();
      }
      expect(values(tester), ['1', '', '', '', '', '100']);
      final fields = find.byType(TextFormField);
      Future<void> type(int i, String text) async {
        await tester.enterText(fields.at(i), text);
        await tester.pump();
        expect(fields, findsNWidgets(6));
        final active = tester.widget<EditableText>(
          find.descendant(
            of: fields.at(i),
            matching: find.byType(EditableText),
          ),
        );
        expect(active.focusNode.hasFocus, isTrue);
        expect(active.controller.selection.extentOffset, text.length);
      }

      await type(3, '60');
      expect(values(tester)[4], '61');
      await type(1, '30');
      await type(3, '65');
      expect(values(tester), ['1', '30', '31', '65', '66', '100']);
      await type(1, '32');
      expect(values(tester)[2], '33');
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '42',
          selection: TextSelection.collapsed(offset: 1),
        ),
      );
      await tester.pump();
      final cut = tester.widget<EditableText>(
        find.descendant(of: fields.at(1), matching: find.byType(EditableText)),
      );
      expect(cut.controller.selection.extentOffset, 1);
      expect(values(tester)[2], '43');
      await type(1, '');
      expect(values(tester)[2], '');
      await type(1, '30');
      await type(3, 'bad');
      expect(values(tester)[4], '');
      await type(3, '20');
      expect(values(tester)[4], '');
      await type(3, '65');
      await type(2, '40');
      await type(1, '25');
      expect(values(tester), ['1', '25', '40', '65', '66', '100']);
      expect(requests.single.method, 'GET');
    },
  );

  testWidgets('inserting a gap never rewrites saved neighbours', (
    tester,
  ) async {
    seats = [10, 20, 40, 80, 100];
    limit = 3;
    turns = [
      {'id': 'first', 'orden': 1, 'inicio': 10, 'fin': 20, 'bloqueado': false},
      {'id': 'last', 'orden': 3, 'inicio': 80, 'fin': 100, 'bloqueado': false},
    ];
    await pumpSheet(tester, mode: 'agregar');
    await tester.tap(find.text('Añadir turno'));
    await tester.pumpAndSettle();
    expect(values(tester), ['10', '20', '', '', '80', '100']);
    await tester.enterText(find.byType(TextFormField).at(3), '60');
    await tester.pumpAndSettle();
    expect(values(tester), ['10', '20', '', '60', '80', '100']);
    expect(requests.single.method, 'GET');
  });

  testWidgets('append keeps an existing partial cut and a sparse BASE', (
    tester,
  ) async {
    seats = [10, 20, 100];
    turns = [
      {'id': 'first', 'orden': 1, 'inicio': 10, 'fin': 20, 'bloqueado': false},
    ];
    await pumpSheet(tester, mode: 'agregar');
    await tester.tap(find.text('Añadir turno'));
    await tester.pumpAndSettle();
    expect(values(tester), ['10', '20', '21', '100']);
    expect(find.text('1 butaca'), findsOneWidget);
  });

  for (final motion in ['normal', 'disabled', 'accessible']) {
    testWidgets('section and row transitions: $motion', (tester) async {
      await pumpSheet(
        tester,
        mode: null,
        reduced: motion == 'disabled',
        accessible: motion == 'accessible',
      );
      double height() => tester.getSize(find.byType(TurnSection)).height;
      final closed = height();
      await tester.tap(find.text('Turnos'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final opening = height();
      await tester.pumpAndSettle();
      final expanded = height();
      expect(
        opening,
        motion == 'normal'
            ? inExclusiveRange(closed, expanded)
            : equals(expanded),
      );
      await tester.tap(find.text('Añadir turno'));
      await tester.pumpAndSettle();
      final one = height();
      await tester.tap(find.text('Añadir turno'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final adding = height();
      await tester.pumpAndSettle();
      expect(
        adding,
        motion == 'normal' ? inExclusiveRange(one, height()) : equals(height()),
      );
      await tester.tap(find.byTooltip('Eliminar turno 2'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final removing = height();
      await tester.pumpAndSettle();
      expect(
        removing,
        motion == 'normal' ? greaterThan(height()) : equals(height()),
      );
      await tester.tap(find.text('Turnos · Sin guardar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        height(),
        motion == 'normal' ? greaterThan(closed) : equals(closed),
      );
      await tester.pumpAndSettle();
      expect(height(), closed);
      await tester.tap(find.text('Turnos · Sin guardar'));
      await tester.pumpAndSettle();
      expect(requests.length, 1);
      expect(values(tester), ['1', '']);
    });
  }

  testWidgets(
    'initial proposal is unsaved, cancel restores, explicit save accepts pending seats',
    (tester) async {
      var draft = false;
      await tester.pumpWidget(
        ProviderScope(
          child: ToastificationWrapper(
            child: MaterialApp(
              builder: (_, child) => NoticeHost(child: child!),
              home: Scaffold(
                body: SingleChildScrollView(
                  child: TurnSection(
                    service: service,
                    enabled: true,
                    afterImport: 'cargar',
                    allowGeneration: true,
                    onDraft: (value) => draft = value,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(draft, isTrue);
      await tester.tap(find.text('Generar bloques'));
      await tester.pumpAndSettle();
      expect(requests.single.method, 'GET');
      expect(find.text('9'), findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(draft, isFalse);
      await tester.tap(find.text('Añadir turno'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '1');
      await tester.enterText(find.byType(TextFormField).last, '4');
      await tester.pumpAndSettle();
      expect(find.textContaining('Sin cobertura: 1'), findsOneWidget);
      expect(find.text('Turnos guardados.'), findsNothing);
      await tester.tap(find.text('Guardar turnos'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(requests.last.method, 'PUT');
      expect(draft, isFalse);
      expect(find.text('Turnos guardados.'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(TurnSection),
          matching: find.text('Turnos guardados.'),
        ),
        findsNothing,
      );
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.text('Turnos guardados.'), findsNothing);
    },
  );

  testWidgets(
    'scaled sheet stacks numeric fields and tabs in order without horizontal scrolling',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme,
          home: MediaQuery(
            data: const MediaQueryData(
              disableAnimations: true,
              textScaler: TextScaler.linear(2),
            ),
            child: Scaffold(
              body: SingleChildScrollView(
                child: SizedBox(
                  width: 380,
                  child: TurnSection(
                    service: service,
                    enabled: true,
                    afterImport: 'cargar',
                    onDraft: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(DataTable), findsNothing);
      expect(
        tester
            .widgetList<SingleChildScrollView>(
              find.byType(SingleChildScrollView),
            )
            .every((scroll) => scroll.scrollDirection == Axis.vertical),
        isTrue,
      );
      final fields = find.byType(EditableText);
      expect(
        tester.getTopLeft(fields.last).dy,
        greaterThan(tester.getBottomLeft(fields.first).dy),
      );
      await tester.showKeyboard(fields.first);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(
        tester.widget<EditableText>(fields.last).focusNode.hasFocus,
        isTrue,
      );
      await tester.ensureVisible(find.text('Guardar turnos'));
      await tester.pumpAndSettle();
      expect(find.text('Guardar turnos').hitTestable(), findsOneWidget);
    },
  );

  testWidgets(
    'addition preserves locked slot on tablet and exposes missing numbers',
    (tester) async {
      turns = [
        {'id': 'locked', 'orden': 1, 'inicio': 1, 'fin': 4, 'bloqueado': true},
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: TurnSection(
                service: service,
                enabled: true,
                afterImport: 'agregar',
                onDraft: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Con bloques'), findsOneWidget);
      expect(find.byType(TextFormField), findsNothing);
      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.delete_outline),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('Añadir turno'));
      await tester.pumpAndSettle();
      expect(find.byType(TextFormField), findsNWidgets(2));
      expect(values(tester), ['5', '9']);
      expect(find.text('4'), findsOneWidget);
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Añadir turno'),
            )
            .onPressed,
        isNull,
      );
    },
  );
}
