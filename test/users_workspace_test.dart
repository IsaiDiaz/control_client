import 'dart:convert';

import 'package:control_client/core/theme/app_theme.dart';
import 'package:control_client/features/admin/application/users_controller.dart';
import 'package:control_client/features/admin/data/user_service.dart';
import 'package:control_client/features/admin/presentation/user_preview_dialog.dart';
import 'package:control_client/features/admin/presentation/users_directory.dart';

import 'support/provider_harness.dart';

import 'package:control_client/shared/widgets/cube_mark.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
final _users = List.generate(
  20,
  (i) => {
    'id': 'user$i',
    'nombre_usuario': 'USER${(i + 1).toString().padLeft(2, '0')}',
    'primer_nombre': 'Nombre$i',
    'segundo_nombre': 'Segundo nombre',
    'primer_apellido': 'Apellido compuesto$i',
    'segundo_apellido': 'Segundo apellido',
    'carnet_identidad': i < 2 ? '12345678' : 'CI${i}123456',
    'rol': i < 10 ? 'laptop' : 'supervisor',
    'password': 'NEVER_SHOW_SECRET',
  },
);

http.Response _json(Object body) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  200,
  headers: {'content-type': 'application/json'},
);
http.Response _list(List<Map<String, dynamic>> items, {int? total}) => _json({
  'items': items,
  'page': 1,
  'perPage': 20,
  'totalItems': total ?? items.length,
  'totalPages': total == null ? 1 : 3,
});

UserService _service(
  List<http.Request> requests, {
  bool allowMembershipPatch = false,
  String membershipRole = '',
}) {
  final pb = PocketBase(
    'http://example.test',
    httpClientFactory: () => MockClient((r) async {
      requests.add(r);
      if (allowMembershipPatch &&
          r.method == 'PATCH' &&
          r.url.path.contains('/proyecto_usuario/')) {
        return _json({
          'id': 'membership',
          'usuario': 'user0',
          'proyecto': 'project',
          ...jsonDecode(r.body),
        });
      }
      if (r.method != 'GET') throw StateError('Preview attempted a write');
      final path = r.url.path;
      if (path.endsWith('/usuario/records')) return _list(_users, total: 45);
      if (path.contains('/usuario/records/')) return _json(_users.first);
      if (path.endsWith('/proyecto/records')) {
        return _list([
          {'id': 'project', 'nombre_proyecto': 'Proyecto Norte'},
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
        return _list([
          {
            'id': 'membership',
            'usuario': 'user0',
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
  pb.authStore.save('token', RecordModel({'id': 'own-admin', 'rol': 'admin'}));
  return UserService(pb);
}

Future<void> _mount(
  WidgetTester tester,
  Size size,
  List<http.Request> requests, {
  double scale = 1,
  bool allowMembershipPatch = false,
  String membershipRole = '',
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
          disableAnimations: true,
        ),
        child: child!,
      ),
      home: usersPage(
        service: _service(
          requests,
          allowMembershipPatch: allowMembershipPatch,
          membershipRole: membershipRole,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _select(WidgetTester tester) async {
  await tester.ensureVisible(find.text('USER01'));
  await tester.tap(find.text('USER01'));
  await tester.pumpAndSettle();
}

Future<void> _membership(WidgetTester tester) async {
  final project = find.widgetWithText(
    DropdownButtonFormField<String>,
    'Proyecto para membresía y permisos',
  );
  await tester.ensureVisible(project);
  await tester.tap(project);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Proyecto Norte').last);
  await tester.pumpAndSettle();
}

void main() {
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
      await _membership(tester);
      expect(find.text('Heredados: No disponible'), findsOneWidget);
      expect(find.text('0 heredados'), findsNothing);
      final save = find.widgetWithText(
        FilledButton,
        'Guardar permisos de esta membresía',
      );
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      final role = find.widgetWithText(
        DropdownButtonFormField<String>,
        'Rol alternativo del proyecto',
      );
      await tester.ensureVisible(role);
      await tester.tap(role);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Heredar rol principal').last);
      await tester.pumpAndSettle();
      expect(find.text('2 heredados'), findsOneWidget);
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
      await _membership(tester);
      final permission = find.byKey(
        const ValueKey('permission-override-print'),
      );
      await tester.ensureVisible(permission);
      await tester.tap(permission);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Permitir').last);
      await tester.pumpAndSettle();
      final name = find.widgetWithText(TextFormField, 'Primer nombre');
      await tester.ensureVisible(name);
      await tester.enterText(name, 'Borrador conservado');
      final search = find.widgetWithText(
        TextField,
        'Buscar nombres, apellidos, CI o usuario',
      );
      await tester.ensureVisible(search);
      await tester.enterText(search, r'literal %_');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      final readCount = requests.length;
      tester.view.physicalSize = const Size(800, 1280);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(search).controller!.text, r'literal %_');
      expect(find.text('Borrador conservado'), findsOneWidget);
      expect(find.text('CI: 12345678'), findsOneWidget);
      expect(
        tester.widget<DropdownButton<PermissionOverride>>(permission).value,
        PermissionOverride.allow,
      );
      expect(requests.length, readCount);
      expect(requests.every((r) => r.method == 'GET'), true);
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
        'Rol alternativo del proyecto',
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
      final save = find.text('Guardar permisos de esta membresía');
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

  test('summary uses server result count and non-empty duplicate documents only on loaded page', () async {
    final service = _service([]);
    expect((await service.catalog('permiso')).length, 3);
    final c = createUsersController(service);
    expect(c.totalItems, isNull);
    await c.load();
    expect(c.totalItems, 45);
    expect(c.principalRoleCountsOnPage, {'laptop': 10, 'supervisor': 10});
    expect(c.duplicateDocumentsOnPage, {'12345678'});
    c.users = [
      RecordModel({'id': 'a'}),
      RecordModel({'id': 'b'}),
    ];
    expect(c.duplicateDocumentsOnPage, isEmpty);
    expect(c.principalRoleCountsOnPage, {'': 2});
    disposeController(c);
  });

  for (final size in [
    const Size(1440, 900),
    const Size(1280, 800),
    const Size(1024, 768),
    const Size(800, 1280),
  ]) {
    testWidgets(
      'workspace ${size.width}x${size.height} table, selection, inspector and intentional scroll',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final requests = <http.Request>[];
        await _mount(tester, size, requests);
        expect(find.byType(CubeMark), findsWidgets);
        expect(find.byKey(const Key('users-table')), findsOneWidget);
        expect(find.text('45'), findsOneWidget);
        expect(find.text('LAPTOP: 10'), findsOneWidget);
        expect(find.text('SUPERVISOR: 10'), findsOneWidget);
        expect(find.text('Selecciona una cuenta'), findsOneWidget);
        final directory = tester.getRect(find.byType(UsersDirectory));
        final inspector = tester.getRect(
          find.byKey(const Key('user-inspector')),
        );
        if (size.width >= 1000) {
          expect(inspector.left, greaterThan(directory.right));
          expect(inspector.top, closeTo(directory.top, 1));
        } else {
          expect(inspector.top, greaterThan(directory.bottom));
        }
        await _select(tester);
        expect(find.text('Cuenta global'), findsOneWidget);
        expect(find.text('CI: 12345678'), findsOneWidget);
        expect(
          tester
              .widget<DataTable>(find.byKey(const Key('users-table')))
              .rows
              .first
              .selected,
          true,
        );
        final bars = tester
            .widgetList<Scrollbar>(find.byType(Scrollbar))
            .where((s) => s.controller?.hasClients == true);
        expect(
          bars.any(
            (s) =>
                s.controller!.position.axis == Axis.horizontal &&
                s.controller!.position.maxScrollExtent > 0,
          ),
          true,
        );
        expect(
          bars.any(
            (s) =>
                s.controller!.position.axis == Axis.vertical &&
                s.controller!.position.maxScrollExtent > 0,
          ),
          true,
        );
        await _membership(tester);
        expect(find.text('3 heredados'), findsNothing);
        expect(find.text('2 heredados'), findsOneWidget);
        expect(find.text('1 denegados explícitos'), findsOneWidget);
        expect(find.text('disponible: No disponible'), findsOneWidget);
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
      'all legacy preview views on ${size.width}x${size.height} stay local and cannot submit',
      (tester) async {
        final requests = <http.Request>[];
        await _mount(tester, size, requests);
        await _select(tester);
        await _membership(tester);
        final baseline = requests.length;
        const distinctive = {
          UserPreview.create: 'Identidad de la nueva cuenta',
          UserPreview.editor: 'Identidad de la cuenta · vista previa',
          UserPreview.importExcel: '01 · Archivo de origen',
          UserPreview.exportExcel: 'Alcance del listado',
          UserPreview.states: 'Datos actuales · solo lectura',
          UserPreview.credentials: 'Cambiar credencial',
          UserPreview.notifications: 'Aviso por cambio de área',
          UserPreview.integrity: 'Documentos repetidos en esta página',
        };
        for (final preview in UserPreview.values) {
          final action = find.text('${preview.title} · Vista previa');
          await tester.ensureVisible(action);
          await tester.tap(action);
          await tester.pumpAndSettle();
          expect(find.text(distinctive[preview]!), findsOneWidget);
          expect(
            find.textContaining('VISTA PREVIA · Pendiente de implementar'),
            findsOneWidget,
          );
          expect(find.textContaining('NEVER_SHOW_SECRET'), findsNothing);
          if (preview == UserPreview.states) {
            expect(find.text('No disponible'), findsNWidgets(3));
          }
          if (preview == UserPreview.editor) {
            final ci = find.widgetWithText(TextFormField, 'CI');
            await tester.ensureVisible(ci);
            await tester.enterText(ci, 'local-document-not-sent');
            final principal = find.widgetWithText(
              DropdownButtonFormField<String>,
              'Rol principal propuesto · borrador local',
            );
            await tester.ensureVisible(principal);
            await tester.tap(principal);
            await tester.pumpAndSettle();
            await tester.tap(find.text('ADMINISTRADOR').last);
            await tester.pumpAndSettle();
            expect(find.text('Rol principal: LAPTOP'), findsOneWidget);
            expect(find.text('CI: 12345678'), findsOneWidget);
          }
          final submits = tester.widgetList<FilledButton>(
            find.descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(FilledButton),
            ),
          );
          expect(submits, isNotEmpty);
          expect(submits.every((button) => button.onPressed == null), true);
          if (preview == UserPreview.credentials ||
              preview == UserPreview.create) {
            final secret = find.widgetWithText(
              TextFormField,
              'Nueva contraseña · no enviada',
            );
            await tester.ensureVisible(secret);
            expect(
              tester
                  .widget<TextField>(
                    find.descendant(
                      of: secret,
                      matching: find.byType(TextField),
                    ),
                  )
                  .obscureText,
              true,
            );
            await tester.enterText(secret, 'local-only-not-sent');
          }
          expect(requests.length, baseline);
          expect(tester.takeException(), isNull);
          await tester.tap(find.text('Cerrar vista previa'));
          await tester.pumpAndSettle();
        }
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }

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
        await _membership(tester);
        final save = find.text('Guardar permisos de esta membresía');
        await tester.ensureVisible(save);
        expect(find.byType(CubeMark), findsWidgets);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
