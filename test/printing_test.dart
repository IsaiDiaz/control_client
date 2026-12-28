import 'dart:async';
import 'dart:convert';

import 'package:control_client/core/app_platform.dart';
import 'package:control_client/core/app_providers.dart';
import 'package:control_client/core/notices.dart';
import 'package:control_client/core/theme/app_theme.dart';
import 'package:control_client/features/access/data/access_service.dart';
import 'package:control_client/features/printing/application/printing_controller.dart';
import 'package:control_client/features/printing/data/printing_service.dart';
import 'package:control_client/features/printing/presentation/printing_page.dart';
import 'package:control_client/features/printing/presentation/printing_mosaics.dart';
import 'package:control_client/features/printing/presentation/printing_supervision.dart';
import 'package:control_client/features/printing/presentation/printing_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/access_fake.dart';
import 'support/provider_harness.dart';

class _PartialChannel extends FakeAccessService {
  _PartialChannel(super.client);

  @override
  Future<UnsubscribeFunc> watch(
    String topic,
    VoidCallback callback, {
    String? filter,
    String? fields,
  }) async {
    if (topic == 'proyecto_usuario/*') throw ClientException(statusCode: 403);
    await Future<void>.delayed(Duration.zero);
    return super.watch(topic, callback, filter: filter, fields: fields);
  }
}

class _CleanupFailure extends PrintingService {
  _CleanupFailure(AccessService access) : super(access, 'p', 'self');
  final attempts = <String>[];
  bool removeFirst = false;
  String? failBegin;

  @override
  Future<String> begin(String block) {
    if (block == failBegin) throw StateError('local write');
    return super.begin(block);
  }

  @override
  Future<void> resolve(String id) async {
    attempts.add(id);
    if (!removeFirst || attempts.length != 1) throw StateError('local removal');
    await super.resolve(id);
  }
}

class Fixture {
  late final auth = RealtimeTestAuth(
    PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient(reply),
    ),
  );
  late final service = PrintingService(auth.access, 'p', 'self');
  int reads = 0, status = 200;
  int? readError;
  String? conflictMessage, conflictReason;
  Completer<void>? releasePost, releaseGet;
  bool denied = false, extra = false, failRead = false;
  String identity = 'worker-identity', role = 'ADMINISTRADOR';
  int printers = 4;
  bool available = true;
  bool occupied = false, omitReceipt = false;
  String laptop = 'lap';
  final projects = <String>[];
  final generation = <http.Request>[];
  String version = 'v1';
  String? copyColor = 'VERDE';
  List<Map<String, dynamic>> questions = [];
  final posts = <Map<String, dynamic>>[];
  final receipts = <String, String>{};
  Map<String, dynamic> block(String category, {bool closed = false}) => {
    'id': category,
    'version': version,
    'categoria': category,
    'turno': 1,
    'primera': 351,
    'ultima': 400,
    'departamento': 'A',
    'estado': closed ? 'COMPLETADO' : 'EN_PROCESO',
    'personal': closed ? 'me' : '',
    'laptop': laptop,
    'impresora': closed ? 2 : 0,
    'sugerencia': 2,
    'generado': '2026-12-01T00:00:00Z',
    'generado_por': 'lap',
    'inicio': '',
    'fin': '',
    'fin_por': '',
    'cierre': closed ? '2026-12-02T00:00:00Z' : '',
    'cerrado_por': closed ? 'lap' : '',
  };
  Future<http.Response> reply(http.Request request) async {
    final path = request.url.path;
    if (path.endsWith('/proyecto/records')) {
      return http.Response(
        jsonEncode({
          'page': 1,
          'perPage': 500,
          'totalItems': 2,
          'totalPages': 1,
          'items': [
            {
              'id': 'p',
              'nombre_proyecto': 'Synthetic',
              'cantidad_impresora': 4,
            },
            {'id': 'q', 'nombre_proyecto': 'Other', 'cantidad_impresora': 2},
          ],
        }),
        200,
      );
    }
    if (path.endsWith('/bloques')) {
      generation.add(request);
      return http.Response(
        jsonEncode({
          'proyecto': 'Synthetic',
          'version': 'v',
          'total': 4,
          'turnos': [
            {'orden': 1},
          ],
          'sectores': [
            for (final c in ['SOBRES', 'ORIGINAL', 'COPIA', 'PREGUNTAS'])
              {'nombre': 'IMPRESION_$c', 'cantidad': 1},
          ],
        }),
        200,
      );
    }
    if (path.endsWith('/turnos')) {
      return http.Response(
        jsonEncode({
          'version': 'v',
          'limite': 20,
          'butacas': [351],
          'turnos': [],
        }),
        200,
      );
    }
    if (path != '/api/control/proyectos/p/impresion/carga' &&
        path != '/api/control/proyectos/p/impresion' &&
        path != '/api/control/proyectos/q/impresion') {
      throw StateError('Unexpected request $path');
    }
    final project = request.url.pathSegments[3];
    if (request.method == 'POST') {
      final data = jsonDecode(request.body) as Map<String, dynamic>;
      posts.add(data);
      if (status == 0) {
        await releasePost?.future;
        throw http.ClientException('lost');
      }
      if (status == 409) {
        version = 'v2';
      } else if (path.endsWith('/carga')) {
        for (final item in data['bloques']) {
          if (!omitReceipt) receipts[item['operacion']] = item['bloque'];
          for (final row in questions.where((r) => r['id'] == item['bloque'])) {
            row[data['accion'] == 'personal' ? 'personal' : 'laptop'] =
                data['miembro'];
            row['version'] = 'updated';
          }
        }
      } else {
        receipts[data['operacion']] = data['bloque'];
      }
    } else {
      reads++;
      projects.add(project);
      await releaseGet?.future;
      if (denied) return http.Response('{}', 403);
      if (readError != null) {
        return http.Response('detalle privado', readError!);
      }
      if (failRead) return http.Response('{}', 503);
    }
    final response = http.Response(
      jsonEncode({
        'proyecto': project == 'p' ? 'Synthetic' : 'Other',
        'color_copia': project == 'p' ? copyColor : 'ROSADO',
        'miembro': role == 'LAPTOP' ? 'lap' : 'me',
        if (role == 'LAPTOP')
          'avance': {
            'SOBRES': {'total': 8, 'completados': 6},
          },
        'rol': role,
        'impresoras': printers,
        'personas': {
          'me': {
            'nombre': 'Trabajo',
            'rol': 'IMPRESOR',
            'elegible': available,
            'ocupado': occupied,
            if (available) 'identidad': identity,
          },
          'lap': {
            'nombre': 'Lap.2',
            'rol': 'LAPTOP',
            'elegible': true,
            'identidad': 'laptop-identity',
          },
        },
        'bloques': [
          if (extra) ...[
            {
              ...block('SOBRES', closed: true),
              'id': 'closed',
              'primera': 1,
              'ultima': 150,
            },
            {
              ...block('SOBRES'),
              'id': 'another',
              'primera': 151,
              'ultima': 350,
              'estado': 'ASIGNADO',
              'generado': '',
              'generado_por': '',
            },
          ],
          block('SOBRES'),
          block('COPIA', closed: true),
          for (final q in questions)
            {
              ...q,
              if (path.endsWith('/carga')) ...{
                'generado': '',
                'generado_por': '',
                'inicio': '',
                'fin': '',
                'fin_por': '',
                'cierre': '',
                'cerrado_por': '',
                'impresora': 0,
                'sugerencia': 0,
              },
            },
        ],
        'operaciones': receipts,
        if (request.method == 'POST' && conflictMessage != null)
          'mensaje': conflictMessage,
        if (request.method == 'POST' && conflictReason != null)
          'motivo': conflictReason,
      }),
      request.method == 'POST' ? status : 200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    if (request.method == 'POST') await releasePost?.future;
    return response;
  }
}

void main() {
  late Fixture f;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    f = Fixture();
  });
  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label).last;
    await tester.ensureVisible(target);
    await tester.pump();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> sheet(
    WidgetTester tester, {
    bool tablet = false,
    Size? size,
    AppPlatform platform = AppPlatform.androidMobile,
    PrintingService? service,
    bool active = true,
    bool accessibleNavigation = false,
  }) async {
    await tester.binding.setSurfaceSize(
      size ?? (tablet ? const Size(1024, 600) : const Size(1440, 900)),
    );
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [platformProvider.overrideWithValue(platform)],
        child: MaterialApp(
          theme: appTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(tablet ? 2 : 1),
              disableAnimations: tablet,
              accessibleNavigation: accessibleNavigation,
            ),
            child: child!,
          ),
          home: Scaffold(
            body: PrintingPage(service: service ?? f.service, active: active),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openSelector(WidgetTester tester) async {
    await tap(tester, 'Asignar personal');
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
  }

  Finder tile(String id) => find.descendant(
    of: find.byType(PrintingSupervision),
    matching: find.byKey(ValueKey(id)),
  );

  testWidgets(
    'Supervisión: orden, filtros y SSE conservan el bloque por ID sin volver a consultar al navegar',
    (tester) async {
      f.questions = [
        {
          ...f.block('PREGUNTAS'),
          'id': 'later',
          'turno': 2,
          'primera': 600,
          'ultima': 700,
        },
        {...f.block('PREGUNTAS'), 'id': 'second'},
        {
          ...f.block('PREGUNTAS', closed: true),
          'id': 'first',
          'primera': 10,
          'ultima': 100,
        },
      ];
      await sheet(tester);
      await tap(tester, 'Preguntas');
      await tap(tester, 'Ocultar completados');
      await tap(tester, 'Supervisión');
      expect(
        tester.getTopLeft(tile('first')).dx,
        lessThan(tester.getTopLeft(tile('second')).dx),
      );
      expect(find.text('Turno 2'), findsOneWidget);
      expect(find.textContaining('por: Ocultar completados'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Localizar en planilla'),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(tile('second'));
      await tester.pumpAndSettle();
      await tap(tester, 'Mis trabajos');
      expect(find.textContaining('por: Mis trabajos'), findsOneWidget);
      expect(find.text('351–400'), findsOneWidget);
      expect(f.reads, 1);
      f.questions[1] = {
        ...f.questions[1],
        'estado': 'ASIGNADO',
        'primera': 1,
        'ultima': 9,
      };
      f.copyColor = 'CELESTE';
      f.auth.access.callbacks['proyecto/p']!();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump();
      expect(find.text('1–9'), findsOneWidget);
      expect(find.text('Celeste'), findsOneWidget);
      expect(find.text('Verde'), findsNothing);
      final square = find.descendant(
        of: tile('second'),
        matching: find.byType(AnimatedContainer),
      );
      final state = tester.state<AnimatedWidgetBaseState<AnimatedContainer>>(
        square,
      );
      expect(state.animation.isAnimating, isTrue);
      expect(
        tester.widget<AnimatedContainer>(square).duration,
        const Duration(milliseconds: 600),
      );
      await tester.pumpAndSettle();
      expect(state.animation.isCompleted, isTrue);
      expect(
        tester
            .state<AnimatedWidgetBaseState<AnimatedContainer>>(
              find.descendant(
                of: tile('first'),
                matching: find.byType(AnimatedContainer),
              ),
            )
            .animation
            .isAnimating,
        isFalse,
      );
      await tap(tester, 'Planilla');
      expect(find.text('Sin tareas visibles.'), findsOneWidget);
      expect(f.reads, 2);
      expect(f.posts, isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Supervisión conserva el aviso incierto y no supone color si falta',
    (tester) async {
      f.copyColor = null;
      await f.service.begin('SOBRES');
      await sheet(tester);
      expect(
        find.descendant(
          of: find.byType(MaterialSelectors),
          matching: find.text('Sin datos'),
        ),
        findsOneWidget,
      );
      for (final view in ['Supervisión', 'Planilla']) {
        await tap(tester, view);
        expect(
          find.textContaining('Resultado por verificar').hitTestable(),
          findsOneWidget,
        );
      }
      expect(f.posts, isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final tablet in [false, true]) {
    testWidgets(
      '631 bloques: localiza y resalta una fila lejana de altura variable (tablet 2x: $tablet)',
      (tester) async {
        f.questions = [
          for (var i = 0; i < 631; i++)
            {
              ...f.block('PREGUNTAS', closed: i.isEven),
              'id': 'b$i',
              'primera': i * 100 + 1,
              'ultima': i * 100 + 100,
              'turno': 1 + i ~/ 210,
              'departamento': i % 3 == 0 ? 'Departamento de nombre largo' : 'B',
            },
        ];
        await sheet(tester, tablet: tablet);
        await tap(tester, 'Preguntas');
        expect(find.text('316 de 631 completados'), findsOneWidget);
        expect(find.text('62901–63000'), findsNothing);
        final mini = find.descendant(
          of: find.byType(MaterialSelectors),
          matching: find.byKey(const ValueKey(('mini', 'b630'))),
        );
        await tester.ensureVisible(mini);
        await tester.pumpAndSettle();
        expect(mini.hitTestable(), findsOneWidget);
        await tap(tester, 'Supervisión');
        final target = tile('b629');
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
        expect(find.text('62901–63000'), findsOneWidget);
        if (tablet) {
          final square = find.descendant(
            of: target,
            matching: find.byType(AnimatedContainer),
          );
          expect(
            tester.widget<AnimatedContainer>(square).duration,
            Duration.zero,
          );
        }
        await tap(tester, 'Localizar en planilla');
        final located = find.byKey(const ValueKey('b629'));
        expect(
          tester.widget<PrintingRow>(located).controller.activeBlock,
          'b629',
        );
        expect(
          find.descendant(of: located, matching: find.text('62901–63000')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: located, matching: find.text('B')).hitTestable(),
          findsOneWidget,
        );
        expect(f.reads, 1);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  for (final stale in [false, true]) {
    testWidgets(
      'GET en diálogo conserva selección y exige decisión (obsoleto: $stale)',
      (tester) async {
        await sheet(tester, tablet: stale);
        await openSelector(tester);
        await tap(tester, 'Trabajo · IMPRESOR');
        f.releaseGet = Completer<void>();
        f.auth.access.callbacks['proyecto_usuario/*']!();
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump();
        final confirm = find.widgetWithText(FilledButton, 'Confirmar');
        expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
        await tester.tap(confirm);
        await tester.pump();
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(f.posts, isEmpty);
        if (stale) f.version = 'changed';
        f.identity = 'new-holder';
        f.releaseGet!.complete();
        await tester.pumpAndSettle();
        expect(find.text('Trabajo · IMPRESOR'), findsOneWidget);
        if (stale) {
          final message = find.textContaining('El bloque cambió');
          expect(message, findsOneWidget);
          expect(tester.getRect(message).bottom, lessThanOrEqualTo(600));
          expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
          await tap(tester, 'Cancelar');
          expect(f.posts, isEmpty);
        } else {
          expect(f.posts, isEmpty);
          await tap(tester, 'Confirmar');
          expect(f.posts, isEmpty);
          expect(find.textContaining('titular'), findsOneWidget);
        }
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  for (final loss in ['access', '403', 'project', 'session', 'role']) {
    testWidgets('descarta diálogo y selector propios: $loss', (tester) async {
      await sheet(tester);
      await openSelector(tester);
      expect(find.text('Trabajo · IMPRESOR'), findsWidgets);
      final root = Navigator.of(
        tester.element(find.byType(PrintingPage)),
        rootNavigator: true,
      );
      unawaited(
        showDialog<void>(
          context: root.context,
          builder: (_) => const AlertDialog(title: Text('Ajeno')),
        ),
      );
      await tester.pumpAndSettle();
      if (loss == '403' || loss == 'role') {
        f.denied = loss == '403';
        f.role = 'IMPRESOR';
        f.auth.access.callbacks['proyecto_usuario/*']!();
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pumpAndSettle();
      } else if (loss == 'access') {
        await sheet(tester, active: false);
      } else {
        await sheet(
          tester,
          service: PrintingService(
            f.auth.access.channel,
            loss == 'project' ? 'q' : 'p',
            loss == 'session' ? 'new' : 'self',
          ),
        );
      }
      expect(find.text('Ajeno'), findsOneWidget);
      root.pop();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(DropdownButtonFormField<String>), findsNothing);
      expect(find.text('Trabajo · IMPRESOR'), findsNothing);
      if (loss == '403' || loss == 'access' || loss == 'project') {
        expect(find.text('Synthetic'), findsNothing);
      }
      expect(f.posts, isEmpty);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'selección con teclado y orden del servidor tras filtrar y actualizar',
    (tester) async {
      f.extra = true;
      await sheet(tester);
      expect(find.text('Synthetic'), findsOneWidget);
      expect(find.text('Planilla'), findsOneWidget);
      expect(
        find.widgetWithText(OutlinedButton, 'Supervisión'),
        findsOneWidget,
      );
      final rows = find.byType(PrintingRow);
      List<String> order() =>
          tester.widgetList<PrintingRow>(rows).map((r) => r.block.id).toList();
      expect(order(), ['closed', 'another', 'SOBRES']);
      for (var i = 0; i < 15; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        if (FocusManager.instance.primaryFocus?.context
                ?.findAncestorWidgetOfExactType<PrintingRow>() !=
            null) {
          break;
        }
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        tester.widget<PrintingRow>(rows.first).controller.activeBlock,
        'closed',
      );
      await tap(tester, 'Ocultar completados');
      await tap(tester, 'Actualizar');
      expect(order(), ['another', 'SOBRES']);
      expect(
        tester.getTopRight(find.text('151–350')).dx,
        tester.getTopRight(find.text('351–400')).dx,
      );
      expect(f.reads, 2);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'tablet 2x: recorre estados y abre la acción del rango correcto',
    (tester) async {
      f.extra = true;
      await sheet(tester, tablet: true);
      final menu = find.descendant(
        of: find.byKey(const ValueKey('another')),
        matching: find.text('Más acciones'),
      );
      for (final target in [
        find.text('COMPLETADO'),
        find.text('ASIGNADO'),
        menu,
      ]) {
        await tester.scrollUntilVisible(
          target,
          220,
          scrollable: find
              .descendant(
                of: find.byType(ListView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        expect(target.hitTestable(), findsOneWidget);
      }
      await tester.tap(menu);
      await tester.pumpAndSettle();
      expect(find.text('Marcar Generado').hitTestable(), findsOneWidget);
      await tap(tester, 'Marcar Generado');
      expect(find.textContaining('151–350'), findsWidgets);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.textContaining('151–350'),
        ),
        findsOneWidget,
      );
      await tap(tester, 'Cancelar');
      expect(f.posts, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'planilla PC: orden, avance previo a filtros y retirada destructiva',
    (tester) async {
      f.extra = true;
      await sheet(tester);
      final titles = [
        'Departamento',
        'Usuario',
        'Rango',
        'Generado',
        'Impresora',
        'Cierre',
      ];
      final points = titles
          .map((s) => tester.getTopLeft(find.text(s)))
          .toList();
      for (var i = 1; i < points.length; i++) {
        expect(points[i].dx, greaterThan(points[i - 1].dx));
        expect(points[i].dy, points.first.dy);
      }
      await tap(tester, 'Ocultar completados');
      await tap(tester, 'Mis trabajos');
      expect(find.text('Sin tareas visibles.'), findsOneWidget);
      expect(find.text('33 %'), findsOneWidget);
      expect(find.text('1 de 3 completados'), findsOneWidget);
      await tap(tester, 'Preguntas');
      expect(find.text('Planilla'), findsOneWidget);
      expect(find.text('Preguntas:'), findsOneWidget);
      expect(find.text('0 %'), findsNWidgets(2));
      await tap(tester, 'Sobres');
      await tap(tester, 'Mis trabajos');
      await tap(tester, 'Más acciones');
      expect(
        tester
            .widget<MenuItemButton>(
              find.widgetWithText(MenuItemButton, 'Retirar laptop').last,
            )
            .style,
        ActionStyles.destructiveText,
      );
      await tap(tester, 'Retirar laptop');
      expect(find.textContaining('Se revertirán'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Confirmar'),
            )
            .style,
        ActionStyles.destructiveFilled,
      );
      await tap(tester, 'Cancelar');
      expect(f.posts, isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'tablet 2x: conflicto anunciado aunque la fila cambie de posición',
    (tester) async {
      await sheet(tester, tablet: true);
      await tap(tester, 'Más acciones');
      await tap(tester, 'Seleccionar impresora');
      f.status = 409;
      f.extra = true;
      await tap(tester, 'Confirmar');
      final message = find.textContaining('No se aplicó');
      expect(message, findsOneWidget);
      expect(tester.getRect(message).top, greaterThanOrEqualTo(0));
      expect(tester.getRect(message).bottom, lessThanOrEqualTo(600));
      expect(
        find.ancestor(
          of: message,
          matching: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.liveRegion == true,
          ),
        ),
        findsWidgets,
      );
      expect(f.posts, hasLength(1));
      await tap(tester, 'Supervisión');
      expect(message, findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final role in ['LAPTOP', 'IMPRESOR', 'SUPERVISOR']) {
    testWidgets('acciones de $role', (tester) async {
      f.role = role;
      await sheet(tester);
      expect(find.text('Supervisión'), findsNothing);
      expect(find.byType(PrintingSupervision), findsNothing);
      for (final label in ['Sobres', 'Original', 'Copia', 'Preguntas']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('1 de 1 completados'), findsOneWidget);
      expect(
        find.text('Asignar personal'),
        role == 'LAPTOP' ? findsOneWidget : findsNothing,
      );
      if (role == 'LAPTOP') {
        expect(find.text('Mis trabajos'), findsNothing);
        expect(find.text('6 de 8 completados'), findsOneWidget);
        expect(find.text('75 %'), findsOneWidget);
        await tap(tester, 'Más acciones');
      } else {
        expect(find.byType(PrintingRow), findsNothing);
        await tap(tester, 'Mis trabajos');
        expect(find.byType(PrintingRow), findsOneWidget);
        expect(find.text('Más acciones'), findsNothing);
      }
      expect(
        find.text('Retirar laptop'),
        role == 'LAPTOP' ? findsOneWidget : findsNothing,
      );
      expect(
        find.text('Cerrar bloque'),
        role == 'LAPTOP' ? findsOneWidget : findsNothing,
      );
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final role in ['IMPRESOR', 'SUPERVISOR']) {
    testWidgets('$role: fin propio y cierre solo tras completar requisitos', (
      tester,
    ) async {
      f.role = role;
      f.questions = [
        for (final id in ['mine', 'other'])
          {
            ...f.block('PREGUNTAS'),
            'id': id,
            'personal': id == 'mine' ? 'me' : 'other',
            'inicio': '2026-12-01T00:00:00Z',
            'impresora': 2,
          },
      ];
      await sheet(tester, platform: AppPlatform.windowsDesktop);
      expect(find.text('Asignador de carga'), findsNothing);
      await tap(tester, 'Preguntas');
      expect(find.text('Finalizar trabajo'), findsOneWidget);
      expect(find.text('Más acciones'), findsNothing);
      await tap(tester, 'Mis trabajos');
      expect(find.byType(PrintingRow), findsNWidgets(2));
      expect(find.text('Finalizar trabajo'), findsOneWidget);
      for (final row in f.questions) {
        row['fin'] = '2026-12-01T00:01:00Z';
      }
      await tap(tester, 'Actualizar');
      expect(
        find.text('Cerrar bloque'),
        role == 'IMPRESOR' ? findsOneWidget : findsNothing,
      );
      f.questions.first['impresora'] = 0;
      await tap(tester, 'Actualizar');
      expect(find.text('Cerrar bloque'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final platform in AppPlatform.values) {
    testWidgets('Asignador según plataforma, no ancho: $platform', (
      tester,
    ) async {
      await sheet(tester, platform: platform);
      expect(find.text('Asignador de carga'), switch (platform) {
        AppPlatform.androidMobile || AppPlatform.unsupported => findsNothing,
        _ => findsOneWidget,
      });
      expect(find.text('Asignar personal'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('Planilla: destinos equivalentes y regreso estable sin atajos', (
    tester,
  ) async {
    await sheet(tester, platform: AppPlatform.windowsDesktop);
    final header = find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.header == true,
    );
    Finder current(String title) =>
        find.descendant(of: header, matching: find.text(title));
    const destinations = ['Asignador de carga', 'Supervisión'];
    final buttons = [
      for (final name in destinations)
        find.widgetWithText(OutlinedButton, name),
    ];
    expect(current('Planilla'), findsOneWidget);
    expect(
      tester.widget<OutlinedButton>(buttons.first).style,
      tester.widget<OutlinedButton>(buttons.last).style,
    );
    for (final button in buttons) {
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      expect(tester.getTopLeft(button).dy, tester.getTopLeft(buttons.first).dy);
    }
    final nav = tester.getRect(buttons.last);
    final filters = tester.getRect(
      find.widgetWithText(TextButton, 'Ocultar completados'),
    );
    expect(
      filters.left >= nav.right + 24 || filters.top >= nav.bottom + 16,
      isTrue,
    );
    await tap(tester, 'Preguntas');
    await tap(tester, 'Ocultar completados');
    expect(find.byIcon(Icons.check_box), findsOneWidget);
    Rect? previous;
    for (final name in destinations) {
      await tap(tester, name);
      expect(current(name), findsOneWidget);
      expect(
        find.text(destinations.firstWhere((d) => d != name)),
        findsNothing,
      );
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
      final back = find.widgetWithText(TextButton, 'Planilla');
      expect(
        find.descendant(of: back, matching: find.byIcon(Icons.arrow_back)),
        findsOneWidget,
      );
      final rect = tester.getRect(back);
      expect(rect.height, greaterThanOrEqualTo(48));
      if (previous != null) expect(rect, previous);
      previous = rect;
      await tap(tester, 'Planilla');
      expect(current('Planilla'), findsOneWidget);
      expect(find.text('Preguntas:'), findsOneWidget);
      expect(find.byIcon(Icons.check_box), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('tablet 2x: teclado abre Supervisión y vuelve a Planilla', (
    tester,
  ) async {
    await sheet(tester, tablet: true);
    expect(find.text('Asignador de carga'), findsNothing);
    for (final name in ['Supervisión', 'Planilla']) {
      final label = find.text(name);
      for (int i = 0; i < 20; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        if (Focus.of(tester.element(label)).hasFocus) break;
      }
      expect(Focus.of(tester.element(label)).hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        find.byType(PrintingSupervision),
        name == 'Supervisión' ? findsOneWidget : findsNothing,
      );
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'LAPTOP: reasignación, historial, reparto y segundo paso opcional',
    (tester) async {
      f.role = 'LAPTOP';
      f.questions = [
        for (final id in ['a', 'b', 'c'])
          {
            ...f.block('PREGUNTAS'),
            'id': id,
            'laptop': id == 'c' ? 'other' : '',
            'generado': id == 'c' ? '2026-12-01T00:00:00Z' : '',
            'estado': id == 'c' ? 'EN_PROCESO' : 'NUEVO',
            'historial_carga': [
              {
                'accion': 'laptop',
                'autor': 'Autor',
                'fecha': '2026-12-01',
                'laptop': 'Destino',
              },
            ],
          },
      ];
      await sheet(tester, platform: AppPlatform.windowsDesktop);
      expect(find.byType(PrintingRow), findsOneWidget);
      f.laptop = 'other';
      await tap(tester, 'Actualizar');
      expect(find.byType(PrintingRow), findsNothing);
      expect(find.byKey(const ValueKey(('mini', 'SOBRES'))), findsNothing);
      expect(find.text('75 %'), findsOneWidget);
      await tap(tester, 'Preguntas');
      await tap(tester, 'Asignador de carga');
      expect(find.text('Mis trabajos'), findsNothing);
      expect(find.byType(CheckboxListTile), findsNWidgets(3));
      await tester.tap(find.byTooltip('Historial de carga').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('Asignación · Destino'), findsOneWidget);
      await tap(tester, 'Cerrar');
      for (final id in ['a', 'b', 'c']) {
        await tester.tap(find.byKey(ValueKey(id)));
        await tester.pumpAndSettle();
      }
      final selected = tester.widget<Material>(find.byKey(const ValueKey('a')));
      expect(selected.color, appTheme.colorScheme.primaryContainer);
      final tile = tester.widget<CheckboxListTile>(
        find.byType(CheckboxListTile).first,
      );
      expect(tile.value, isTrue);
      expect(tile.activeColor, appTheme.colorScheme.primary);
      await tap(tester, 'Asignar laptop');
      expect(find.textContaining('Se omiten 1'), findsOneWidget);
      final contextLabel = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining('351–400'),
      );
      expect(
        tester.getBottomLeft(contextLabel.last).dy,
        lessThan(
          tester.getTopLeft(find.byType(DropdownButtonFormField<String>)).dy,
        ),
      );
      expect(f.posts, isEmpty);
      await tap(tester, 'Confirmar');
      expect(find.textContaining('Cancelar conserva'), findsOneWidget);
      await tap(tester, 'Cancelar');
      final post = f.posts.single;
      expect(post['miembro'], 'lap');
      expect(post['identidad'], 'laptop-identity');
      final items = post['bloques'] as List;
      expect(items.map((i) => i['bloque']), ['a', 'b']);
      expect(items.map((i) => i['operacion']).toSet(), hasLength(2));
      await tester.tap(find.byKey(const ValueKey('c')));
      await tester.pumpAndSettle();
      await tap(tester, 'Retirar laptop');
      expect(find.textContaining('Se revertirán'), findsOneWidget);
      await tap(tester, 'Confirmar');
      expect(f.posts.last['miembro'], '');
      expect(f.posts.last['identidad'], '');
      await tap(tester, 'Planilla');
      expect(find.byType(PrintingRow), findsNWidgets(2));
      expect(await f.service.pending(), isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('carga: personal pendiente y revocación con diálogo abierto', (
    tester,
  ) async {
    f.role = 'LAPTOP';
    f.occupied = true;
    f.questions = [
      {
        ...f.block('PREGUNTAS'),
        'id': 'free',
        'laptop': '',
        'generado': '',
        'estado': 'NUEVO',
      },
    ];
    await sheet(tester, platform: AppPlatform.linuxDesktopDev);
    await tap(tester, 'Preguntas');
    await tap(tester, 'Asignador de carga');
    await tester.tap(find.byKey(const ValueKey('free')));
    await tester.pumpAndSettle();
    await tap(tester, 'Asignar laptop');
    await tap(tester, 'Confirmar');
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tap(tester, 'Trabajo · IMPRESOR · Ocupado');
    await tap(tester, 'Confirmar');
    expect(f.posts.map((p) => p['accion']), ['laptop', 'personal']);
    expect(f.posts.last['bloques'].single['version'], 'updated');
    await tester.tap(find.byKey(const ValueKey('free')));
    await tester.pumpAndSettle();
    await tap(tester, 'Retirar laptop');
    f.role = 'SUPERVISOR';
    f.auth.access.callbacks['proyecto_usuario/*']!();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(find.text('Asignador de carga'), findsNothing);
    expect(f.posts, hasLength(2));
    await tester.pumpWidget(const SizedBox());
  });

  for (final status in [200, 409, 0]) {
    testWidgets('carga: versión, identidad, conflicto y recibos $status', (
      tester,
    ) async {
      f.role = 'LAPTOP';
      f.questions = [
        for (final id in ['a', 'b'])
          {
            ...f.block('PREGUNTAS'),
            'id': id,
            'laptop': '',
            'generado': '',
            'estado': 'NUEVO',
          },
      ];
      final notices = <String>[];
      final c = PrintingController(
        f.service,
        notices.add,
        platform: AppPlatform.windowsDesktop,
      )..connection(true);
      addTearDown(c.dispose);
      await tester.pump();
      c.filter(category: 'PREGUNTAS');
      c.distribution(true);
      await tester.pump();
      final old = c.visible;
      f.questions.first['version'] = 'next';
      await c.refresh();
      expect(
        await c.submitBatch(
          old,
          'laptop',
          member: 'lap',
          identity: 'laptop-identity',
        ),
        isFalse,
      );
      expect(
        await c.submitBatch(
          c.visible,
          'laptop',
          member: 'lap',
          identity: 'stale',
        ),
        isFalse,
      );
      expect(f.posts, isEmpty);
      f.status = status;
      f.omitReceipt = true;
      await c.submitBatch(
        c.visible,
        'laptop',
        member: 'lap',
        identity: 'laptop-identity',
      );
      await tester.pump();
      expect(f.posts, hasLength(1));
      expect(notices, isEmpty);
      if (status == 409) {
        expect(c.feedback!.text, contains('No se aplicó'));
        expect(c.pending, isEmpty);
        expect(f.reads, 4);
      } else {
        expect(c.pending, hasLength(2));
        expect(c.canAct(c.visible.first), isFalse);
        f.questions = [];
        c.distribution(false);
        await tester.pump();
        expect(c.pending, hasLength(2));
        f.receipts.addAll(c.pending);
        await c.refresh();
        expect(notices, hasLength(1));
      }
      expect(await f.service.pending(), isEmpty);
      expect(f.posts, hasLength(1));
    });
  }

  testWidgets(
    'carga: PERSONAL_OCUPADO al incorporar a generado sin exponer tiempos',
    (tester) async {
      f.questions = [f.block('PREGUNTAS')];
      final c = PrintingController(
        f.service,
        (_) {},
        platform: AppPlatform.windowsDesktop,
      )..connection(true);
      addTearDown(c.dispose);
      await tester.pump();
      c.filter(category: 'PREGUNTAS');
      c.distribution(true);
      await tester.pump();
      expect(c.visible.single.generated, isEmpty);
      f.status = 409;
      f.occupied = true;
      f.conflictReason = 'PERSONAL_OCUPADO';
      f.conflictMessage = 'DETALLE INTERNO';
      await c.submitBatch(
        c.visible,
        'personal',
        member: 'me',
        identity: f.identity,
      );
      await tester.pump();
      expect(c.feedback!.text, contains('fin individual'));
      expect(c.feedback!.text, isNot(contains('DETALLE INTERNO')));
      expect(f.reads, 3);
      expect(c.board!.people['me']!.occupied, isTrue);
      expect(
        await c.submitBatch(
          c.visible,
          'personal',
          member: 'me',
          identity: f.identity,
        ),
        isFalse,
      );
      expect(f.posts, hasLength(1));
      expect(await f.service.pending(), isEmpty);
    },
  );

  testWidgets('ocupación bloquea generar y entrar en generado, no pendientes', (
    tester,
  ) async {
    f.occupied = true;
    f.questions = [
      {
        ...f.block('PREGUNTAS'),
        'personal': 'me',
        'generado': '',
        'estado': 'ASIGNADO',
      },
    ];
    final c = PrintingController(f.service, (_) {})..connection(true);
    addTearDown(c.dispose);
    await tester.pump();
    expect(c.board!.candidates(laptop: false)['me'], contains('Ocupado'));
    expect(c.board!.candidates(laptop: false, generated: true), isEmpty);
    await c.submit(
      c.visible.single,
      'personal',
      member: 'me',
      identity: f.identity,
    );
    c.filter(category: 'PREGUNTAS');
    await c.submit(c.visible.single, 'generado');
    expect(f.posts, isEmpty);
    f.occupied = false;
    await c.refresh();
    f.status = 409;
    f.conflictReason = 'PERSONAL_OCUPADO';
    await c.submit(c.visible.single, 'generado');
    await tester.pump();
    expect(f.posts, hasLength(1));
    expect(c.feedback!.text, contains('fin individual'));
  });

  for (final mode in ['normal', 'reducido', 'accesible']) {
    testWidgets('solo aparece la vista entrante ($mode)', (tester) async {
      await sheet(
        tester,
        tablet: mode == 'reducido',
        accessibleNavigation: mode == 'accesible',
      );
      final target = find.text('Supervisión');
      await tester.ensureVisible(target);
      await tester.pump();
      await tester.tap(target);
      await tester.pump();
      expect(find.byType(PrintingRow, skipOffstage: false), findsNothing);
      final opacity = find
          .ancestor(
            of: find.byType(PrintingSupervision),
            matching: find.byType(Opacity),
          )
          .first;
      if (mode != 'normal') {
        expect(tester.widget<Opacity>(opacity).opacity, 1);
      } else {
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.widget<Opacity>(opacity).opacity, closeTo(.5, .01));
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.widget<Opacity>(opacity).opacity, 1);
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('al perder el rol administrador se cierra Supervisión', (
    tester,
  ) async {
    await sheet(tester);
    await tap(tester, 'Supervisión');
    expect(find.byType(PrintingSupervision), findsOneWidget);
    for (final role in ['LAPTOP', 'ADMINISTRADOR']) {
      f.role = role;
      await tap(tester, 'Actualizar');
      expect(find.byType(PrintingSupervision), findsNothing);
      expect(find.text('Localizar en planilla'), findsNothing);
      expect(
        find.text('Supervisión'),
        role == 'LAPTOP' ? findsNothing : findsOneWidget,
      );
      expect(find.byType(PrintingRow), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox());
  });

  for (final width in [1366.0, 800.0]) {
    testWidgets('Impresión: filtros y confirmación explícita a $width', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: appTheme,
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(
                  size: Size(width, 1000),
                  textScaler: TextScaler.linear(width == 800 ? 1.7 : 1),
                  disableAnimations: width == 800,
                ),
                child: PrintingPage(service: f.service, active: true),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('EN PROCESO'), findsOneWidget);
      expect(find.text('Laptop: Lap.2'), findsOneWidget);
      await tap(tester, 'Mis trabajos');
      expect(find.text('Sin tareas visibles.'), findsOneWidget);
      await tap(tester, 'Copia');
      expect(find.text('COMPLETADO'), findsOneWidget);
      expect(find.text('Cerrar bloque'), findsNothing);
      await tap(tester, 'Ocultar completados');
      expect(find.text('COMPLETADO'), findsNothing);
      await tap(tester, 'Mis trabajos');
      await tap(tester, 'Sobres');
      await tap(tester, 'Más acciones');
      await tap(tester, 'Seleccionar impresora');
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        '2',
      );
      await tester.enterText(find.byType(TextFormField), '4');
      await tap(tester, 'Cancelar');
      expect(f.posts, isEmpty);
      await tap(tester, 'Más acciones');
      await tap(tester, 'Seleccionar impresora');
      await tester.enterText(find.byType(TextFormField), '3');
      await tap(tester, 'Confirmar');
      expect(f.posts.single['impresora'], 3);
      expect(f.posts.single['version'], 'v1');
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PrintingPage)),
      );
      expect(container.read(noticeProvider)?.id, 1);
      await tap(tester, 'Asignar personal');
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tap(tester, 'Trabajo · IMPRESOR');
      f.version = 'changed';
      f.auth.access.callbacks['bloque_evento/*']!();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      await tap(tester, 'Confirmar');
      expect(f.posts, hasLength(1));
      expect(find.textContaining('El bloque cambió'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('tablet 200%: materiales y acciones se desplazan por separado', (
    tester,
  ) async {
    await sheet(tester, tablet: true, size: const Size(800, 1024));
    expect(
      find.byWidgetPredicate(
        (w) => w is Scrollbar && w.thumbVisibility == true,
      ),
      findsNWidgets(2),
    );
    final material = find.text('Preguntas');
    final actions = find.text('Más acciones');
    expect(actions.hitTestable(), findsNothing);
    await tester.ensureVisible(material);
    await tester.pumpAndSettle();
    expect(material.hitTestable(), findsOneWidget);
    final focus = Focus.of(tester.element(actions));
    Focus.of(tester.element(find.text('Asignar personal'))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(focus.hasFocus, isTrue);
    expect(actions.hitTestable(), findsOneWidget);
    expect(material.hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Seleccionar impresora'), findsOneWidget);
    expect(f.posts, isEmpty);
  });

  testWidgets('GET 503: solo dos reintentos a 1 y 3 s incluso con SSE', (
    tester,
  ) async {
    f.failRead = true;
    final c = PrintingController(f.service, (_) {})..connection(true);
    addTearDown(c.dispose);
    await tester.pump();
    final event = f.auth.access.callbacks['bloque/*']!;
    for (final (reads, delay) in [(1, 999), (2, 2999)]) {
      event();
      c.connection(true);
      await tester.pump(Duration(milliseconds: delay));
      expect(f.reads, reads);
      await tester.pump(const Duration(milliseconds: 1));
      expect(f.reads, reads + 1);
    }
    event();
    await tester.pump(const Duration(seconds: 10));
    expect(f.reads, 3);
    expect(c.feedback!.text, contains('temporalmente'));
    f.failRead = false;
    await c.refresh();
    expect(c.canAct(c.visible.single), isTrue);
    expect(f.reads, 4);
    expect(f.posts, isEmpty);
  });

  testWidgets('GET en curso: ni reentradas ni eventos adelantan el reintento', (
    tester,
  ) async {
    f.releaseGet = Completer<void>();
    final c = PrintingController(f.service, (_) {})..connection(true);
    addTearDown(c.dispose);
    await tester.pump();
    await c.refresh();
    f.auth.access.callbacks['bloque/*']!();
    await tester.pump(const Duration(milliseconds: 300));
    f.failRead = true;
    f.releaseGet!.complete();
    await tester.pump();
    expect(f.reads, 1);
    f.failRead = false;
    await tester.pump(const Duration(seconds: 1));
    expect(f.reads, 2);
    expect(c.canAct(c.visible.single), isTrue);
    f.status = 503;
    await c.submit(c.visible.single, 'impresora', printer: 3);
    await tester.pump(const Duration(seconds: 6));
    expect(f.posts, hasLength(1));
    expect(c.pending, {f.posts.single['operacion']: 'SOBRES'});
    expect(f.reads, 2);
  });

  for (final stop in [
    'recuperación',
    'manual',
    'desconexión',
    'revocación',
    'dispose',
  ]) {
    testWidgets('espera GET: $stop', (tester) async {
      final c = PrintingController(f.service, (_) {})..connection(true);
      await tester.pump();
      f.failRead = true;
      await c.refresh();
      expect(c.canAct(c.visible.single), isFalse);
      f.failRead = false;
      switch (stop) {
        case 'manual':
          await c.refresh();
        case 'desconexión':
          f.auth.access.online = false;
          f.auth.access.disconnected!();
        case 'revocación':
          c.connection(false);
        case 'dispose':
          c.dispose();
      }
      await tester.pump(const Duration(seconds: 5));
      final recovered = stop == 'manual' || stop == 'recuperación';
      expect(f.reads, recovered ? 3 : 2);
      if (stop != 'dispose') {
        expect(c.canAct(c.visible.single), recovered);
        c.dispose();
      }
      expect(f.posts, isEmpty);
    });
  }

  for (final code in [200, 400, 401, 403, 404, 409]) {
    testWidgets('sin reintento ni detalles del servidor: $code', (
      tester,
    ) async {
      f.readError = code;
      final c = PrintingController(f.service, (_) {})..connection(true);
      addTearDown(c.dispose);
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      expect(f.reads, 1);
      expect(c.board, isNull);
      expect(c.feedback!.text, isNot(contains('privado')));
      if (code == 200) expect(c.feedback!.text, contains('incompatibles'));
      if (code == 401 || code == 403) {
        expect(c.feedback!.text, contains('Sin acceso'));
      }
      expect(f.posts, isEmpty);
    });
  }

  test(
    'fallo parcial SSE: limpia incluso altas que terminan después del error',
    () async {
      final channel = _PartialChannel(f.auth.access.client);
      final service = PrintingService(channel, 'p', 'self');
      await expectLater(service.watch(() {}), throwsA(isA<ClientException>()));
      expect(
        channel.removed,
        unorderedEquals([
          'PB_CONNECT',
          'proyecto/p',
          'bloque/*',
          'bloque_evento/*',
        ]),
      );
      expect(channel.callbacks, isEmpty);
      expect(f.posts, isEmpty);
    },
  );

  test(
    'SDK: rechazo inicial del POST agrupado cierra SSE sin leer ni reintentar',
    () async {
      var posts = 0;
      final stream = StreamController<List<int>>();
      final transport = MockClient.streaming((request, body) async {
        expect(request.url.path, '/api/realtime');
        if (request.method == 'POST') {
          posts++;
          final payload = jsonDecode(await utf8.decodeStream(body)) as Map;
          expect(payload['subscriptions'], hasLength(5));
          return http.StreamedResponse(Stream.value(utf8.encode('{}')), 403);
        }
        stream.add(utf8.encode('id: s1\nevent: PB_CONNECT\ndata: {}\n\n'));
        return http.StreamedResponse(
          stream.stream,
          200,
          headers: {'content-type': 'text/event-stream'},
        );
      });
      final channel = AccessService(
        PocketBase('http://example.test', httpClientFactory: () => transport),
      );
      final c = PrintingController(
        PrintingService(channel, 'p', 'self'),
        (_) {},
      );
      addTearDown(c.dispose);
      final ready = Completer<void>();
      c.addListener(() {
        if (!c.busy && !ready.isCompleted) ready.complete();
      });
      c.connection(true);
      await ready.future.timeout(const Duration(seconds: 3));
      expect(c.feedback!.text, contains('Sin acceso'));
      expect(posts, 1);
      expect(stream.hasListener, isFalse);
      expect(channel.connected, isFalse);
    },
  );

  for (final manual in [false, true]) {
    test('SDK channel loses reconnect POST, manual recovery: $manual', () async {
      const timeout = Duration(seconds: 3);
      final lost = Completer<void>();
      final stopped = Completer<void>();
      final streams = <StreamController<List<int>>>[];
      final installed = <List<String>>[];
      var reject = false;
      var disposing = false;
      var failures = 0;
      final transport = MockClient.streaming((request, body) async {
        if (request.url.path != '/api/realtime') {
          final response = await f.reply(
            http.Request(request.method, request.url),
          );
          return http.StreamedResponse(
            Stream.value(response.bodyBytes),
            response.statusCode,
          );
        }
        if (request.method == 'POST') {
          final payload = jsonDecode(await utf8.decodeStream(body)) as Map;
          final topics = List<String>.from(payload['subscriptions']);
          if (reject && topics.contains('proyecto/p')) {
            failures++;
            reject = manual;
            return http.StreamedResponse(Stream.value(utf8.encode('{}')), 403);
          }
          installed.add(topics);
          return http.StreamedResponse(Stream.value(utf8.encode('{}')), 200);
        }
        final stream = StreamController<List<int>>(
          onCancel: () {
            if (failures > 0 && !lost.isCompleted) {
              lost.complete();
            } else if (disposing && !stopped.isCompleted) {
              stopped.complete();
            }
          },
        );
        streams.add(stream);
        stream.add(
          utf8.encode(
            'id: s${streams.length}\nevent: PB_CONNECT\ndata: {}\n\n',
          ),
        );
        return http.StreamedResponse(
          stream.stream,
          200,
          headers: {'content-type': 'text/event-stream'},
        );
      });
      final main = AccessService(
        PocketBase('http://example.test', httpClientFactory: () => transport),
      );
      final primaryEvent = Completer<void>();
      final off = await main.watch('usuario/self', primaryEvent.complete);
      addTearDown(off);
      final channel = main.separateChannel();
      final c = PrintingController(
        PrintingService(channel, 'p', 'self'),
        (_) {},
      );
      final snapshots = StreamController<int>.broadcast();
      addTearDown(snapshots.close);
      c.addListener(() {
        if (!c.busy) snapshots.add(f.reads);
      });
      final ready = snapshots.stream.first.timeout(timeout);
      c.connection(true);
      await ready;
      expect(f.reads, 1);
      expect(streams, hasLength(2));
      expect(installed, hasLength(2)); // Un POST de acceso y uno de Impresión.
      final original = installed.last;
      expect(original, hasLength(5));
      String membershipTopic(List<String> topics) {
        expect(topics, contains('PB_CONNECT'));
        final topic = topics.singleWhere(
          (s) => s.startsWith('proyecto_usuario/*'),
        );
        final options = Uri.parse(topic).queryParameters['options']!;
        expect(jsonDecode(options)['query'], {
          'filter': 'proyecto = "p"',
          'fields': 'id',
        });
        return topic;
      }

      final membership = membershipTopic(original);
      reject = true;
      final recovered = snapshots.stream
          .firstWhere((n) => n == 2)
          .timeout(timeout);
      await streams.last.close();
      await lost.future.timeout(timeout);
      expect(failures, greaterThan(0));
      expect(main.connected, isTrue);
      expect(main.subscriptionsLost, isFalse);
      if (manual) {
        expect(c.canAct(c.visible.single), isFalse);
        expect(c.feedback, isNotNull);
        reject = false;
        await c.refresh();
      }
      await recovered;
      expect(channel.subscriptionsLost, isFalse);
      expect(c.canAct(c.visible.single), isTrue);
      expect(installed.last, unorderedEquals(original));
      expect(membershipTopic(installed.last), membership);
      expect(installed.where((topics) => topics.length == 5), hasLength(2));
      Future<void> verifyEvent(int printers, String topic) async {
        final reads = f.reads;
        f.printers = printers;
        final updated = snapshots.stream
            .firstWhere((n) => n > reads)
            .timeout(timeout);
        streams.last.add(
          utf8.encode(
            'event: $topic\ndata: {"action":"update","record":{"id":"m"}}\n\n',
          ),
        );
        await updated;
        expect(f.reads, reads + 1);
        expect(c.board!.printers, printers);
      }

      await verifyEvent(8, 'proyecto/p');
      await verifyEvent(9, membership);
      // A subsequent healthy reconnect retains the SDK listeners.
      final nextRead = f.reads + 1;
      final reconnected = snapshots.stream
          .firstWhere((n) => n == nextRead)
          .timeout(timeout);
      await streams.last.close();
      await reconnected;
      expect(c.canAct(c.visible.single), isTrue);
      expect(installed.last, unorderedEquals(original));
      expect(membershipTopic(installed.last), membership);
      expect(streams.where((s) => s.hasListener), hasLength(2));
      final posts = installed.length;
      await c.refresh();
      expect(installed, hasLength(posts));
      await verifyEvent(10, 'proyecto/p');
      await verifyEvent(11, membership);
      disposing = true;
      c.dispose();
      await stopped.future.timeout(timeout);
      expect(streams.last.hasListener, isFalse);
      streams.first.add(utf8.encode('event: usuario/self\ndata: {}\n\n'));
      await primaryEvent.future.timeout(timeout);
    });
  }

  testWidgets(
    'SSE continuo agrupa sin aplazar lecturas ni revocación de carga',
    (tester) async {
      final c = PrintingController(
        f.service,
        (_) {},
        platform: AppPlatform.windowsDesktop,
      )..connection(true);
      addTearDown(c.dispose);
      await tester.pump();
      c.distribution(true);
      await tester.pump();
      expect(c.distributing, isTrue);
      final event = f.auth.access.callbacks['bloque/*']!;
      f.releaseGet = Completer<void>();
      for (var i = 0; i < 10; i++) {
        event();
        await tester.pump(const Duration(milliseconds: 100));
        if (i == 1) expect(f.reads, 3);
        if (i == 5) {
          expect(f.reads, 3);
          f.releaseGet!.complete();
          await tester.pump();
          expect(f.reads, 4);
          f.role = 'SUPERVISOR';
        }
        if (i == 7) {
          expect(c.distributing, isFalse);
          expect(c.board!.role, 'SUPERVISOR');
        }
      }
      expect(f.posts, isEmpty);
    },
  );

  testWidgets('el catálogo vigente invalida impresora 4 sin cambiar versión', (
    tester,
  ) async {
    await sheet(tester);
    final c = tester.widget<PrintingRow>(find.byType(PrintingRow)).controller;
    final original = c.visible.single;
    await tap(tester, 'Más acciones');
    await tap(tester, 'Seleccionar impresora');
    await tester.enterText(find.byType(TextFormField), '4');
    await tester.pumpAndSettle();
    final confirm = find.widgetWithText(FilledButton, 'Confirmar');
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
    f.printers = 2;
    f.auth.access.callbacks['proyecto/p']!();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(c.current(original), isTrue);
    expect(find.text('1–2'), findsOneWidget);
    expect(find.textContaining('fuera del rango'), findsOneWidget);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.tap(confirm);
    await c.submit(original, 'impresora', printer: 4);
    expect(f.posts, isEmpty);
    expect(await f.service.pending(), isEmpty);
    await tester.enterText(find.byType(TextFormField), '1');
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'limpieza de cancelación fallida no inventa incertidumbre al reabrir',
    (tester) async {
      final channel = f.auth.access.channel;
      final service = _CleanupFailure(channel);
      final c = PrintingController(service, (_) => fail('sin POST'))
        ..connection(true);
      await tester.pump();
      final send = c.submit(c.visible.single, 'impresora', printer: 3);
      channel.online = false;
      channel.disconnected!();
      await send;
      expect(f.posts, isEmpty);
      expect(c.pending, isEmpty);
      expect(service.attempts, hasLength(1));
      c.dispose();
      final reopened = PrintingController(f.service, (_) => fail('sin POST'))
        ..connection(true);
      addTearDown(reopened.dispose);
      await tester.pump();
      expect(reopened.pending, isEmpty);
      expect(reopened.canAct(reopened.visible.single), isTrue);
      expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
    },
  );

  for (final outcome in ['partial', '409', 'confirmed', 'uncertain']) {
    testWidgets(
      'carga: limpieza local fallida con $outcome y otra operación incierta',
      (tester) async {
        final service = _CleanupFailure(f.auth.access);
        final notices = <String>[];
        f.extra = true;
        final unrelated = await service.begin('COPIA');
        final c = PrintingController(
          service,
          notices.add,
          platform: AppPlatform.windowsDesktop,
        )..connection(true);
        await tester.pump();
        c.distribution(true);
        await tester.pump();
        if (outcome == 'partial') service.failBegin = 'SOBRES';
        service.removeFirst = outcome == 'confirmed';
        if (outcome == '409') f.status = 409;
        if (outcome == 'uncertain') f.status = 0;
        final rows = c.visible.where((b) => !b.complete).toList();
        expect(rows, hasLength(2));
        await c.submitBatch(rows, 'retirar_laptop');
        await tester.pump();
        expect(f.posts, hasLength(outcome == 'partial' ? 0 : 1));
        if (outcome == 'uncertain') {
          expect(service.attempts, isEmpty);
          expect(c.pending, hasLength(3));
          await c.refresh();
          expect(c.pending, hasLength(3));
          for (final item in f.posts.single['bloques']) {
            f.receipts[item['operacion']] = item['bloque'];
          }
          await c.refresh();
        }
        expect(c.pending, {unrelated: 'COPIA'});
        expect(rows.every(c.canAct), isTrue);
        if (outcome == '409') {
          expect(c.feedback!.text, contains('No se aplicó'));
        }
        expect(
          service.attempts.toSet(),
          hasLength(outcome == 'partial' ? 1 : 2),
        );
        final before = service.attempts.length;
        await c.refresh();
        expect(service.attempts.length, greaterThan(before));
        expect(service.attempts, isNot(contains(unrelated)));
        expect(c.pending, {unrelated: 'COPIA'});
        c.dispose();
        final prefs = await SharedPreferences.getInstance();
        final stored = {
          for (final key in prefs.getKeys()) key: prefs.getString(key)!,
        };
        final op = service.attempts.last;
        if (service.removeFirst) {
          expect(
            stored.keys.any((key) => key.endsWith(service.attempts.first)),
            isFalse,
          );
        }
        final key = stored.keys.singleWhere((k) => k.endsWith(op));
        expect(stored[key], isEmpty);
        SharedPreferences.setMockInitialValues({
          ...stored,
          key.replaceFirst(':self:p:', ':other:p:'): 'SOBRES',
          key.replaceFirst(':self:p:', ':self:q:'): 'SOBRES',
        });
        final fresh = PrintingController(f.service, notices.add)
          ..connection(true);
        addTearDown(fresh.dispose);
        await tester.pump();
        await fresh.refresh();
        expect(fresh.pending, {unrelated: 'COPIA'});
        expect(
          (await SharedPreferences.getInstance()).containsKey(key),
          isFalse,
        );
        expect(await PrintingService(f.auth.access, 'p', 'other').pending(), {
          op: 'SOBRES',
        });
        expect(await PrintingService(f.auth.access, 'q', 'self').pending(), {
          op: 'SOBRES',
        });
        expect(
          notices,
          hasLength(['confirmed', 'uncertain'].contains(outcome) ? 1 : 0),
        );
        expect(f.posts, hasLength(outcome == 'partial' ? 0 : 1));
      },
    );
  }

  testWidgets(
    'Impresión: diálogo bloqueado hasta GET válido tras PB_CONNECT y 503',
    (tester) async {
      final channel = f.auth.access.channel;
      await sheet(tester, service: PrintingService(channel, 'p', 'self'));
      await openSelector(tester);
      await tap(tester, 'Trabajo · IMPRESOR');
      final confirm = find.widgetWithText(FilledButton, 'Confirmar');
      expect(confirm.hitTestable(), findsOneWidget);
      expect(find.semantics.byLabel('Confirmar'), findsOne);
      final cancelFocus = Focus.of(tester.element(find.text('Cancelar')));
      expect(cancelFocus.canRequestFocus, isTrue);
      channel.online = false;
      channel.disconnected!();
      await tester.pump();
      expect(confirm.hitTestable(), findsNothing);
      expect(find.semantics.byLabel('Confirmar'), findsNothing);
      expect(cancelFocus.canRequestFocus, isFalse);
      expect(find.textContaining('Revisa la conexión'), findsNothing);
      await tester.pump(const Duration(milliseconds: 200));
      f.failRead = true;
      channel.online = true;
      channel.callbacks['PB_CONNECT']!();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(find.textContaining('No se pudo sincronizar'), findsOneWidget);
      expect(confirm.hitTestable(), findsNothing);
      expect(f.posts, isEmpty);
      f.failRead = false;
      await tester.tap(find.text('Actualizar').hitTestable());
      await tester.pumpAndSettle();
      expect(find.textContaining('No se pudo sincronizar'), findsNothing);
      expect(confirm.hitTestable(), findsOneWidget);
      expect(f.reads, 3);
      expect(f.posts, isEmpty);
    },
  );

  testWidgets(
    'canal de Impresión: PB_CONNECT espera GET, sin aviso fugaz ni POST',
    (tester) async {
      final channel = f.auth.access.channel;
      await sheet(tester, service: PrintingService(channel, 'p', 'self'));
      final row = find.byType(PrintingRow);
      final c = tester.widget<PrintingRow>(row).controller;
      final screen = tester.element(row);
      final warning = find.textContaining('No se pudo sincronizar');
      for (final persistent in [false, true]) {
        f.releaseGet = Completer<void>();
        channel.online = false;
        channel.disconnected!();
        expect(c.canAct(c.visible.single), isFalse);
        expect(f.auth.access.connected, isTrue);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(warning, findsNothing);
        expect(find.byIcon(Icons.sync), findsOneWidget);
        expect(tester.element(row), same(screen));
        if (persistent) {
          await tester.pump(const Duration(seconds: 2));
          expect(warning, findsOneWidget);
          expect(find.byTooltip('Actualizar').hitTestable(), findsNothing);
          expect(find.text('Actualizar').hitTestable(), findsOneWidget);
        }
        channel.online = true;
        channel.callbacks['PB_CONNECT']!();
        await tester.pump(const Duration(milliseconds: 250));
        expect(c.busy, isTrue);
        expect(find.byIcon(Icons.sync), findsOneWidget);
        expect(c.canAct(c.visible.single), isFalse);
        await c.submit(c.visible.single, 'impresora', printer: 3);
        expect(f.posts, isEmpty);
        expect(warning, findsNothing);
        f.denied = persistent;
        f.releaseGet!.complete();
        await tester.pumpAndSettle();
        if (persistent) {
          expect(find.textContaining('Sin acceso a Impresión'), findsOneWidget);
          expect(find.text('Synthetic'), findsNothing);
          expect(c.board, isNull);
        } else {
          expect(tester.element(row), same(screen));
          expect(c.canAct(c.visible.single), isTrue);
        }
        expect(warning, findsNothing);
      }
    },
  );

  testWidgets('printing disconnect during begin cancels the unsent operation', (
    tester,
  ) async {
    final channel = f.auth.access.channel;
    final service = PrintingService(channel, 'p', 'self');
    final notices = <String>[];
    final c = PrintingController(service, notices.add)..connection(true);
    addTearDown(c.dispose);
    await tester.pump();
    final submit = c.submit(c.visible.single, 'impresora', printer: 3);
    channel.online = false;
    channel.disconnected!();
    await submit;
    expect(f.posts, isEmpty);
    expect(await service.pending(), isEmpty);
    expect(notices, isEmpty);
    expect(c.canAct(c.visible.single), isFalse);
    expect(c.feedback!.text, contains('No se envió'));
  });

  for (final confirmed in [true, false]) {
    testWidgets(
      'POST from a lost printing generation never publishes its board (confirmed: $confirmed)',
      (tester) async {
        final channel = f.auth.access.channel;
        final service = PrintingService(channel, 'p', 'self');
        final notices = <String>[];
        final c = PrintingController(service, notices.add)..connection(true);
        addTearDown(c.dispose);
        await tester.pump();
        final published = <String>[];
        c.addListener(() => published.add(c.visible.single.version));
        f.releasePost = Completer<void>();
        if (!confirmed) f.status = 0;
        f.version = 'old-post';
        final submit = c.submit(c.visible.single, 'impresora', printer: 3);
        await tester.pump();
        expect(f.posts, hasLength(1));
        channel.online = false;
        channel.disconnected!();
        expect(f.auth.access.connected, isTrue);
        expect(c.canAct(c.visible.single), isFalse);
        f.version = 'current';
        if (confirmed) {
          channel.online = true;
          channel.callbacks['PB_CONNECT']!();
        }
        f.releasePost!.complete();
        await submit;
        expect(c.visible.single.version, isNot('old-post'));
        if (!confirmed) {
          expect(c.pending.keys.single, f.posts.single['operacion']);
          channel.online = true;
          channel.callbacks['PB_CONNECT']!();
        }
        await tester.pump(const Duration(milliseconds: 250));
        expect(published, isNot(contains('old-post')));
        expect(c.visible.single.version, 'current');
        expect(f.reads, 2);
        expect(c.canAct(c.visible.single), confirmed);
        expect(await service.pending(), c.pending);
        if (confirmed) {
          expect(c.pending, isEmpty);
          expect(notices, hasLength(1));
        } else {
          expect(c.pending.keys.single, f.posts.single['operacion']);
          expect(notices, isEmpty);
          await c.submit(c.visible.single, 'impresora', printer: 3);
        }
        expect(f.posts, hasLength(1));
        expect(channel.removed, isEmpty);
      },
    );
  }

  const occupied = 'El personal ya tiene otro bloque de impresión sin cerrar.';
  for (final (action, message, reason) in [
    ('personal', occupied, 'otro bloque de impresión sin cerrar'),
    (
      'personal',
      'Elige un impresor o supervisor disponible de este proyecto.',
      'persona seleccionada ya no está disponible',
    ),
    (
      'laptop',
      'Selecciona una laptop disponible del proyecto.',
      'laptop seleccionada ya no está disponible',
    ),
    ('personal', '$occupied DETALLE INTERNO', 'Los datos cambiaron.'),
    ('impresora', occupied, 'Los datos cambiaron.'),
  ]) {
    testWidgets('409 $action: $message', (tester) async {
      final notices = <String>[];
      final c = PrintingController(f.service, notices.add)..connection(true);
      addTearDown(c.dispose);
      await tester.pump();
      f.status = 409;
      f.conflictMessage = message;
      f.available = false;
      await c.submit(
        c.visible.single,
        action,
        member: action == 'personal'
            ? 'me'
            : action == 'laptop'
            ? 'lap'
            : '',
        identity: action == 'personal' ? f.identity : 'laptop-identity',
        printer: action == 'impresora' ? 3 : 0,
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(c.feedback!.text, contains(reason));
      expect(c.feedback!.text, isNot(contains('DETALLE INTERNO')));
      expect(c.feedback!.text, contains(c.visible.single.label));
      expect(c.board!.candidates(laptop: false), isEmpty);
      expect(f.reads, 2);
      expect(f.posts, hasLength(1));
      expect(await f.service.pending(), isEmpty);
      expect(notices, isEmpty);
    });
  }

  testWidgets(
    '409 refresh, SSE debounce, reconnection and durable uncertain result',
    (tester) async {
      final notices = <String>[];
      var c = PrintingController(f.service, notices.add)..connection(true);
      await tester.pump();
      expect(f.auth.access.filters['bloque/*'], contains('proyecto'));
      expect(f.auth.access.callbacks, contains('proyecto/p'));
      expect(f.auth.access.filters['proyecto_usuario/*'], 'proyecto = "p"');
      expect(c.board!.candidates(laptop: false), contains('me'));
      f.available = false;
      f.auth.access.callbacks['proyecto_usuario/*']!();
      await tester.pump(const Duration(milliseconds: 250));
      expect(c.board!.candidates(laptop: false), isEmpty);
      f.printers = 7;
      f.auth.access.callbacks['proyecto/p']!();
      await tester.pump(const Duration(milliseconds: 250));
      expect(c.board!.printers, 7);
      f.printers = 8;
      f.auth.access.callbacks['PB_CONNECT']!();
      await tester.pump(const Duration(milliseconds: 250));
      expect(c.board!.printers, 8);
      expect(
        f.auth.access.filters['bloque_evento/*'],
        contains('bloque.proyecto'),
      );
      f.status = 409;
      await c.submit(c.visible.single, 'impresora', printer: 3);
      await tester.pump(const Duration(milliseconds: 250));
      expect(c.visible.single.version, 'v2');
      expect(c.feedback!.text, contains('No se aplicó'));
      expect(f.posts, hasLength(1));
      c.filter(category: 'COPIA', mine: true);
      c.connection(false);
      c.connection(true);
      await tester.pump();
      expect(c.visible.single.id, 'COPIA');
      expect(c.mine, isTrue);
      final before = f.reads;
      f.auth.access.callbacks['bloque/*']!();
      f.auth.access.callbacks['bloque_evento/*']!();
      await tester.pump(const Duration(milliseconds: 250));
      expect(f.reads, before + 1);
      c.filter(category: 'SOBRES', mine: false);
      f.status = 0;
      await c.submit(c.visible.single, 'impresora', printer: 3);
      final id = f.posts.last['operacion'] as String;
      expect(c.pending[id], 'SOBRES');
      expect(notices, isEmpty);
      c.dispose();
      expect(
        await PrintingService(f.auth.access, 'other', 'self').pending(),
        isEmpty,
      );
      c = PrintingController(f.service, notices.add)..connection(true);
      await tester.pump();
      expect(c.canAct(c.visible.single), isFalse);
      await c.submit(c.visible.single, 'impresora', printer: 3);
      expect(f.posts, hasLength(2));
      f.receipts[id] = 'SOBRES';
      await c.refresh();
      await c.refresh();
      expect(c.pending, isEmpty);
      expect(notices, hasLength(1));
      c.dispose();
    },
  );

  testWidgets(
    'segunda lectura revoca la membresía antes de cambiar temas y recibir 503',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final access = f.auth.access;
      final user = User.fromRecord(RecordModel({'id': 'self', 'rol': 'r'}));
      const role = Role(id: 'r', name: 'SUPERVISOR');
      final granted = AccessSnapshot(
        user: user,
        principalRole: role,
        role: role,
        project: const Project(id: 'p', name: 'Synthetic'),
        projectIds: const ['p'],
        projectHasBase: true,
        membership: const Membership(
          id: 'm',
          userId: 'self',
          projectId: 'p',
          roleId: '',
        ),
        permissionCodes: const {'PANTALLA_IMPRESION', 'PANTALLA_PROYECTOS'},
      );
      final revoked = AccessSnapshot(
        user: user,
        principalRole: role,
        role: role,
      );
      expect(access.topics(granted), isNot(access.topics(revoked)));
      access.reader = () async => granted;
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme,
          home: accessPage(
            service: f.auth,
            platform: AppPlatform.androidMobile,
            onLogout: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Navegación'));
      await tester.pumpAndSettle();
      expect(find.text('Proyectos'), findsNothing);
      expect(find.text('Generar bloques'), findsNothing);
      expect(f.generation, isEmpty);
      await tap(tester, 'Impresión');
      await openSelector(tester);
      await tap(tester, 'Trabajo · IMPRESOR');
      final confirm = find.widgetWithText(FilledButton, 'Confirmar');
      final focus = Focus.of(tester.element(find.text('Confirmar')));
      focus.requestFocus();
      await tester.pump();
      expect(focus.hasFocus, isTrue);
      final second = Completer<AccessSnapshot>();
      final third = Completer<AccessSnapshot>();
      var reads = 0;
      access.reader = () async => switch (++reads) {
        1 => granted,
        2 => second.future,
        _ => third.future,
      };
      access.callbacks['proyecto_usuario/*']!();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(reads, 2);
      expect(find.byIcon(Icons.sync), findsNothing);
      expect(find.byType(PrintingPage), findsOneWidget);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(confirm.hitTestable(), findsNothing);
      expect(focus.canRequestFocus, isFalse);
      expect(find.semantics.byLabel('Confirmar'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(f.posts, isEmpty);
      second.complete(revoked);
      await tester.pumpAndSettle();
      expect(reads, 3);
      expect(find.byType(PrintingPage), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Synthetic'), findsNothing);
      third.completeError(ClientException(statusCode: 503));
      await tester.pumpAndSettle();
      expect(find.byType(PrintingPage), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Reintentar').hitTestable(), findsOneWidget);
      access.reader = () async => revoked;
      await tap(tester, 'Reintentar');
      expect(find.text('Solo perfil personal.'), findsOneWidget);
      expect(find.byType(PrintingPage), findsNothing);
      expect(f.posts, isEmpty);
    },
  );

  testWidgets('Android: ADMINISTRADOR revisa T03 antes de confirmar', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1024));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    f.auth.principalAdministrator = true;
    const role = Role(id: 'r', name: 'ADMINISTRADOR');
    f.auth.access.reader = () async => AccessSnapshot(
      user: User.fromRecord(RecordModel({'id': 'self', 'rol': 'r'})),
      principalRole: role,
      role: role,
      permissionCodes: const {'PANTALLA_PROYECTOS'},
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: accessPage(
          service: f.auth,
          platform: AppPlatform.androidMobile,
          onLogout: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Navegación'));
    await tester.pumpAndSettle();
    await tap(tester, 'Proyectos');
    await tester.tap(find.byKey(const ValueKey('p')));
    await tester.pumpAndSettle();
    await tap(tester, 'Generar bloques');
    expect(find.textContaining('Total de bloques nuevos: 4'), findsOneWidget);
    expect(f.generation.single.method, 'GET');
    await tap(tester, 'Confirmar');
    expect(f.generation.map((r) => r.method), ['GET', 'POST']);
    expect(f.generation.last.url.path, '/api/control/proyectos/p/bloques');
    expect(jsonDecode(f.generation.last.body), {'version': 'v'});
    expect(find.byType(PrintingPage), findsNothing);
  });

  testWidgets('un rechazo que llega tras cambiar de proyecto se avisa', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1440, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    f.auth.principalAdministrator = true;
    final role = Role.fromRecord(
      RecordModel({'id': 'r', 'nombre_rol': 'ADMINISTRADOR'}),
    );
    f.auth.access.reader = () async => AccessSnapshot(
      user: User.fromRecord(RecordModel({'id': 'self', 'rol': 'r'})),
      principalRole: role,
      role: role,
      permissionCodes: {'PANTALLA_PROYECTOS', 'PANTALLA_IMPRESION'},
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: accessPage(
          service: f.auth,
          platform: AppPlatform.windowsDesktop,
          onLogout: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('p')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Navegación').hitTestable());
    await tester.pumpAndSettle();
    await tap(tester, 'Impresión');
    f.status = 409;
    f.releasePost = Completer<void>();
    await tap(tester, 'Más acciones');
    await tap(tester, 'Seleccionar impresora');
    await tester.enterText(find.byType(TextFormField), '3');
    await tap(tester, 'Confirmar');
    expect(f.posts, hasLength(1));
    await tester.tap(find.byKey(const Key('active-project')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byWidgetPredicate((w) => w is CheckedPopupMenuItem && !w.checked),
    );
    await tester.pumpAndSettle();
    expect(f.projects.last, 'q');
    f.releasePost!.complete();
    await tester.pumpAndSettle();
    final notice = lastNotice(tester)!;
    expect(notice.problem, isTrue);
    expect(notice.text, contains('No se aplicó la acción.'));
    expect(notice.text, startsWith('Synthetic · '));
    expect(await f.service.pending(), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('la barra pregunta antes de perder cambios de Proyectos', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1440, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    f.auth.principalAdministrator = true;
    const role = Role(id: 'r', name: 'ADMINISTRADOR');
    f.auth.access.reader = () async => AccessSnapshot(
      user: User.fromRecord(RecordModel({'id': 'self', 'rol': 'r'})),
      principalRole: role,
      role: role,
      permissionCodes: const {'PANTALLA_PROYECTOS', 'PANTALLA_IMPRESION'},
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: accessPage(
          service: f.auth,
          platform: AppPlatform.windowsDesktop,
          onLogout: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final question = find.byType(AlertDialog);
    Finder field(String text) => find.widgetWithText(TextFormField, text);
    Future<void> open(String area) async {
      await tester.tap(find.byTooltip('Navegación').hitTestable());
      await tester.pumpAndSettle();
      await tap(tester, area);
    }

    /// Types in Proyectos and leaves for Impresión, where the bar is.
    Future<void> type(String label, String value) async {
      await open('Proyectos');
      await tester.enterText(field(label), value);
      await open('Impresión');
    }

    Future<void> pick(String project) async {
      await tester.tap(find.byKey(const Key('active-project')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<Project>, project),
      );
      await tester.pumpAndSettle();
    }

    void expectActive(String project) => expect(
      find.descendant(
        of: find.byKey(const Key('active-project')),
        matching: find.textContaining(project),
      ),
      findsOneWidget,
    );

    // Untouched, or with only spaces around: no question.
    await open('Impresión');
    await pick('Synthetic');
    expect(question, findsNothing);
    await type('Nombre del proyecto', ' Synthetic ');
    await pick('Other');
    expect(question, findsNothing);
    expectActive('Other');
    // Cancelling keeps the project and the edits.
    await type('Nombre del proyecto', 'Borrador');
    await pick('Synthetic');
    expect(question, findsOneWidget);
    await tester.tap(find.text('Seguir editando'));
    await tester.pumpAndSettle();
    expectActive('Other');
    await open('Proyectos');
    expect(field('Borrador'), findsOneWidget);
    // Accepting changes it.
    await open('Impresión');
    await pick('Synthetic');
    await tester.tap(find.widgetWithText(FilledButton, 'Cambiar sin guardar'));
    await tester.pumpAndSettle();
    expectActive('Synthetic');
    // A quantity counts too. The list itself still changes without asking.
    await type('Cantidad de laptops', '9');
    await pick('Other');
    expect(question, findsOneWidget);
    await tester.tap(find.text('Seguir editando'));
    await tester.pumpAndSettle();
    await open('Proyectos');
    await tester.tap(find.byKey(const ValueKey('q')));
    await tester.pumpAndSettle();
    expect(question, findsNothing);
    expect(field('Other'), findsOneWidget);
    // A half-typed new project is also lost.
    await tap(tester, 'Nuevo proyecto');
    await type('Nombre del proyecto', 'Nuevo');
    await pick('Other');
    expect(question, findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Proyectos abre Impresión tras confirmar T03 en la selección local',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      f.auth.principalAdministrator = true;
      var granted = true;
      final role = Role.fromRecord(
        RecordModel({'id': 'r', 'nombre_rol': 'ADMINISTRADOR'}),
      );
      f.auth.access.reader = () async => AccessSnapshot(
        user: User.fromRecord(RecordModel({'id': 'self', 'rol': 'r'})),
        principalRole: role,
        role: role,
        permissionCodes: {
          'PANTALLA_PROYECTOS',
          if (granted) 'PANTALLA_IMPRESION',
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme,
          home: accessPage(
            service: f.auth,
            platform: AppPlatform.windowsDesktop,
            onLogout: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Navegación'));
      await tester.pumpAndSettle();
      await tap(tester, 'Impresión');
      expect(find.textContaining('Selecciona un proyecto'), findsOneWidget);
      await tester.tap(find.byTooltip('Navegación').hitTestable());
      await tester.pumpAndSettle();
      await tap(tester, 'Proyectos');
      await tester.tap(find.byKey(const ValueKey('p')));
      await tester.pumpAndSettle();
      await tap(tester, 'Generar bloques');
      await tap(tester, 'Confirmar');
      expect(find.byType(PrintingPage), findsOneWidget);
      expect(find.text('Verde'), findsOneWidget);
      expect(f.reads, 1);
      await tap(tester, 'Más acciones');
      await tap(tester, 'Seleccionar impresora');
      await tester.enterText(find.byType(TextFormField), '4');
      await tap(tester, 'Cancelar');
      await tester.tap(find.byTooltip('Navegación').hitTestable());
      await tester.pumpAndSettle();
      await tap(tester, 'Proyectos');
      await tester.tap(find.byKey(const ValueKey('q')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Navegación').hitTestable());
      await tester.pumpAndSettle();
      await tap(tester, 'Impresión');
      expect(f.projects, ['p', 'q']);
      expect(find.text('Rosado'), findsOneWidget);
      expect(find.text('Verde'), findsNothing);
      expect(f.auth.access.channel.filters['bloque/*'], contains('q'));
      expect(
        f.auth.access.channel.filters['proyecto_usuario/*'],
        'proyecto = "q"',
      );
      expect(f.auth.access.channel.callbacks, contains('proyecto/q'));
      expect(f.auth.access.channel.callbacks, isNot(contains('proyecto/p')));
      await tap(tester, 'Más acciones');
      await tap(tester, 'Seleccionar impresora');
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        '2',
      );
      expect(f.posts, isEmpty);
      await tap(tester, 'Cancelar');
      await openSelector(tester);
      granted = false;
      f.auth.access.callbacks['rol/r']!();
      await tester.pumpAndSettle();
      expect(find.byType(PrintingPage), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Trabajo · IMPRESOR'), findsNothing);
      expect(find.byKey(const ValueKey('q')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
