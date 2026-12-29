import 'dart:async';
import 'dart:convert';

import 'package:control_client/core/app_platform.dart';
import 'package:control_client/features/access/data/access_service.dart';
import 'package:control_client/features/access/presentation/access_page.dart';
import 'package:control_client/features/account/application/account_controller.dart';
import 'package:control_client/features/account/presentation/profile_page.dart';
import 'package:control_client/shared/data/app_errors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';

import 'support/access_fake.dart';
import 'support/provider_harness.dart';

void main() {
  final user = RecordModel({
    'id': 'self',
    'primer_nombre': 'Ana',
    'segundo_nombre': '',
    'primer_apellido': 'Paz',
    'segundo_apellido': 'Sol',
    'carnet_identidad': '12345678',
    'nombre_usuario': 'ANA',
  });
  final token =
      'e30.${base64Url.encode(utf8.encode(jsonEncode({'exp': 4102444800, 'type': 'auth', 'id': 'self'}))).replaceAll('=', '')}.test';

  /// El dueño real de la sesión y los providers reales de la cuenta; solo las
  /// lecturas de acceso y las respuestas a [writes] son falsas.
  Future<RealtimeTestAuth> mount(
    WidgetTester tester, {
    List<Map<String, dynamic>>? writes,
    Future<http.Response> Function()? answer,
    VoidCallback? onLogout,
  }) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final pb = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((request) async {
        if (request.method == 'GET') {
          return http.Response(jsonEncode(user.toJson()), 200);
        }
        writes!.add(jsonDecode(request.body) as Map<String, dynamic>);
        return answer!();
      }),
    );
    pb.authStore.save(token, user);
    const role = Role(id: 'laptop', name: 'LAPTOP');
    const project = Project(id: 'p', name: 'Proyecto P');
    final auth = RealtimeTestAuth(pb);
    auth.access.reader = () async => AccessSnapshot(
      user: User.fromRecord(user),
      principalRole: role,
      role: role,
      project: project,
      membership: const Membership(
        id: 'm',
        userId: 'self',
        projectId: 'p',
        roleId: '',
      ),
      assignedProjects: const [project],
      projectIds: const ['p'],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: accessPage(
          service: auth,
          platform: AppPlatform.windowsDesktop,
          onLogout: onLogout ?? () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    return auth;
  }

  http.Response rejected(String field, String code) => http.Response(
    jsonEncode({
      'message': 'server text',
      'data': {
        field: {'code': code},
      },
    }),
    400,
  );

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester) =>
      tap(tester, find.byTooltip('Mi perfil'));

  Future<void> edit(WidgetTester tester) =>
      tap(tester, find.text('Editar datos'));

  Future<void> typePassword(WidgetTester tester, String password) async {
    for (final (label, text) in [
      ('Contraseña actual', 'oldPassword123'),
      ('Nueva contraseña', password),
      ('Confirmar contraseña', password),
    ]) {
      await tester.enterText(find.widgetWithText(TextField, label), text);
    }
  }

  final page = find.byType(ProfilePage);

  testWidgets('a password that is not changed keeps the session and the fields', (
    tester,
  ) async {
    var logouts = 0;
    final writes = <Map<String, dynamic>>[];
    await mount(
      tester,
      writes: writes,
      answer: () async =>
          rejected('oldPassword', 'validation_invalid_old_password'),
      onLogout: () => logouts++,
    );
    await open(tester);
    await tap(tester, find.text('Cambiar mi contraseña'));
    await typePassword(tester, 'short');
    await tap(tester, find.text('Guardar'));
    expect(writes, isEmpty);
    expect(
      find.textContaining('Revisa la nueva contraseña.'),
      findsOneWidget,
    );
    await typePassword(tester, 'newPassword123');
    // El segundo intento envía lo mismo sin volver a escribirlo.
    for (var attempt = 1; attempt <= 2; attempt++) {
      await tap(tester, find.text('Guardar'));
      expect(writes, hasLength(attempt));
      expect(writes.last, {
        'oldPassword': 'oldPassword123',
        'password': 'newPassword123',
        'passwordConfirm': 'newPassword123',
      });
      expect(
        find.textContaining('Contraseña actual incorrecta.'),
        findsOneWidget,
      );
    }
    expect(logouts, 0);
  });

  testWidgets('a changed password ends the session even if its dialog closed', (
    tester,
  ) async {
    var logouts = 0;
    final answer = Completer<http.Response>();
    final auth = await mount(
      tester,
      writes: [],
      answer: () => answer.future,
      onLogout: () => logouts++,
    );
    await open(tester);
    await tap(tester, find.text('Cambiar mi contraseña'));
    await typePassword(tester, 'newPassword123');
    await tap(tester, find.text('Guardar'));
    // El cambio propio hace verificar de nuevo el acceso, que cierra todo antes
    // de la respuesta.
    auth.access.callbacks['usuario/self']!();
    await tester.pumpAndSettle();
    expect(page, findsNothing);
    await open(tester);
    expect(logouts, 0);
    answer.complete(http.Response(jsonEncode(user.toJson()), 200));
    await tester.pumpAndSettle();
    expect(logouts, 1);
    expect(page, findsNothing);
  });

  testWidgets('losing the connection closes the profile and blocks its writes', (
    tester,
  ) async {
    final writes = <Map<String, dynamic>>[];
    final auth = await mount(tester, writes: writes);
    await open(tester);
    final access = find.byType(AccessPage, skipOffstage: false);
    final account = ProviderScope.containerOf(
      tester.element(access),
      listen: false,
    ).read(accountProvider(tester.widget<AccessPage>(access).session));
    auth.access.online = false;
    auth.access.disconnected!();
    await tester.pumpAndSettle();
    expect(page, findsNothing);
    await expectLater(
      account.changeOwnPassword(
        current: 'oldPassword123',
        password: 'newPassword123',
        confirm: 'newPassword123',
      ),
      throwsA(isA<ForbiddenError>()),
    );
    expect(writes, isEmpty);
  });

  testWidgets('a new username warns first and ends the session once accepted', (
    tester,
  ) async {
    var accept = false;
    var logouts = 0;
    final writes = <Map<String, dynamic>>[];
    await mount(
      tester,
      writes: writes,
      answer: () async => accept
          ? http.Response(
              jsonEncode({...user.toJson(), 'nombre_usuario': 'OTRO'}),
              200,
            )
          : rejected('nombre_usuario', 'validation_not_unique'),
      onLogout: () => logouts++,
    );
    await open(tester);
    await edit(tester);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Nombre de usuario'),
      'OTRO',
    );
    final confirm = find.text('Guardar y cerrar sesión');
    await tap(tester, find.text('Guardar'));
    await tap(tester, find.text('Cancelar').last);
    expect(writes, isEmpty);
    await tap(tester, find.text('Guardar'));
    await tap(tester, confirm);
    expect(writes.single, {'nombre_usuario': 'OTRO'});
    expect(
      find.text('Nombre de usuario rechazado o ya utilizado.'),
      findsOneWidget,
    );
    expect(logouts, 0);
    accept = true;
    await tap(tester, find.text('Guardar'));
    await tap(tester, confirm);
    expect(writes, hasLength(2));
    expect(writes.last, writes.first);
    expect(logouts, 1);
    expect(page, findsNothing);
  });

  testWidgets('leaving the profile asks only with unsaved edits and never holds a forced close', (
    tester,
  ) async {
    final auth = await mount(tester);
    final name = find.widgetWithText(TextFormField, 'Primer nombre');
    final question = find.byType(AlertDialog);
    final discard = find.widgetWithText(FilledButton, 'Salir sin guardar');
    Future<void> type(String value) async {
      await tester.enterText(name, value);
      await tester.pump();
    }

    await open(tester);
    await edit(tester);
    // Escrito y deshecho, o solo espacios alrededor: nada que perder.
    await type('Eva');
    await type(' Ana ');
    await tap(tester, find.text('Cancelar'));
    expect(question, findsNothing);
    // Cancelar sale de la edición, no de la página.
    await edit(tester);
    await type('Eva');
    await tap(tester, find.text('Cancelar'));
    await tap(tester, find.text('Seguir editando'));
    expect(find.widgetWithText(TextFormField, 'Eva'), findsOneWidget);
    await tap(tester, find.text('Cancelar'));
    await tap(tester, discard);
    expect(name, findsNothing);
    expect(page, findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(page, findsNothing);
    // Aceptar sale de la página, una sola vez.
    await open(tester);
    await edit(tester);
    await type('Eva');
    await tap(tester, find.byTooltip('Volver'));
    await tap(tester, discard);
    expect(page, findsNothing);
    expect(find.byType(AccessPage), findsOneWidget);
    // Una nueva verificación de acceso cierra la página, con o sin la pregunta
    // abierta.
    for (final asking in [false, true]) {
      await open(tester);
      await edit(tester);
      await type('Eva');
      if (asking) await tap(tester, find.byTooltip('Volver'));
      expect(question, asking ? findsOneWidget : findsNothing);
      auth.access.callbacks['usuario/self']!();
      await tester.pumpAndSettle();
      expect(question, findsNothing);
      expect(page, findsNothing);
      expect(find.byType(AccessPage), findsOneWidget);
    }
  });
}
