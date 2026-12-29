import 'dart:convert';

import 'package:control_client/core/app_platform.dart';
import 'package:control_client/features/access/data/access_service.dart';
import 'package:control_client/features/access/presentation/access_page.dart';
import 'package:control_client/features/account/application/account_controller.dart';
import 'package:control_client/features/account/presentation/profile_page.dart';
import 'package:control_client/shared/data/app_errors.dart';
import 'package:control_client/shared/widgets/feedback_band.dart';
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
  /// lecturas de acceso y el cliente HTTP son falsos.
  (RealtimeTestAuth, Widget) profileHost(
    PocketBase pb, {
    VoidCallback? onLogout,
  }) {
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
    return (
      auth,
      accessPage(
        service: auth,
        platform: AppPlatform.windowsDesktop,
        onLogout: onLogout ?? () {},
      ),
    );
  }

  Future<void> open(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mi perfil'));
    await tester.pumpAndSettle();
  }

  Future<void> edit(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Editar datos'));
    await tester.tap(find.text('Editar datos'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'profile scroll reaches last field and actions with keyboard and scaled text',
    (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      final (_, host) = profileHost(PocketBase('http://example.test'));
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.5)),
            child: child!,
          ),
          home: host,
        ),
      );
      await open(tester);
      await edit(tester);
      final last = find.widgetWithText(TextFormField, 'Nombre de usuario');
      await tester.ensureVisible(last);
      await tester.tap(last);
      await tester.pumpAndSettle();
      expect(tester.getRect(last).bottom, lessThanOrEqualTo(360));
      await tester.ensureVisible(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.text('Guardar')).bottom,
        lessThanOrEqualTo(360),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'own password validates, guards writes, keeps draft on error and logs out only after success',
    (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var fail = true;
      var logouts = 0;
      final writes = <http.Request>[];
      late final RealtimeTestAuth auth;
      final pb = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((request) async {
          writes.add(request);
          // Una nueva verificación puede cerrar el diálogo antes de la
          // respuesta.
          if (!fail) {
            auth.access.callbacks['usuario/self']!();
            await Future<void>.delayed(const Duration(seconds: 5));
          }
          return fail
              ? http.Response(
                  jsonEncode({
                    'data': {
                      'oldPassword': {
                        'code': 'validation_invalid_old_password',
                      },
                    },
                  }),
                  400,
                )
              : http.Response(jsonEncode(user.toJson()), 200);
        }),
      );
      final Widget host;
      (auth, host) = profileHost(pb, onLogout: () => logouts++);
      await tester.pumpWidget(MaterialApp(home: host));
      await open(tester);
      // De solo lectura hasta "Editar datos".
      expect(find.byType(TextFormField), findsNothing);
      for (final text in ['Ana Paz Sol', '12345678', 'ANA', 'Proyecto P']) {
        expect(find.text(text), findsOneWidget);
      }
      Future<void> openPassword() async {
        await tester.ensureVisible(find.text('Cambiar mi contraseña'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cambiar mi contraseña'));
        await tester.pumpAndSettle();
      }

      await openPassword();
      expect(find.text('Restablecer al CI'), findsNothing);
      final current = find.widgetWithText(TextField, 'Contraseña actual');
      final password = find.widgetWithText(TextField, 'Nueva contraseña');
      final confirm = find.widgetWithText(TextField, 'Confirmar contraseña');
      expect((tester.widget<TextField>(current)).obscureText, isTrue);
      await tester.enterText(current, 'oldPassword123');
      await tester.enterText(password, 'short');
      await tester.enterText(confirm, 'short');
      await tester.tap(find.text('Guardar').last);
      await tester.pumpAndSettle();
      expect(writes, isEmpty);
      expect(
        find.descendant(
          of: find.byType(FeedbackBand),
          matching: find.text(
            'No se cambió la contraseña. Revisa la nueva contraseña.',
          ),
        ),
        findsOneWidget,
      );
      // Sin conexión: la página se cierra y una escritura ya preparada se
      // rechaza.
      final page = tester.widget<AccessPage>(
        find.byType(AccessPage, skipOffstage: false),
      );
      final account = ProviderScope.containerOf(
        tester.element(find.byType(AccessPage, skipOffstage: false)),
        listen: false,
      ).read(accountProvider(page.session));
      auth.access.online = false;
      auth.access.disconnected!();
      await tester.pumpAndSettle();
      expect(find.byType(ProfilePage), findsNothing);
      await expectLater(
        account.changeOwnPassword(
          current: 'oldPassword123',
          password: 'newPassword123',
          confirm: 'newPassword123',
        ),
        throwsA(isA<ForbiddenError>()),
      );
      expect(writes, isEmpty);
      expect(logouts, 0);
      auth.access.online = true;
      auth.access.callbacks['PB_CONNECT']!();
      await open(tester);
      await openPassword();
      await tester.enterText(current, 'oldPassword123');
      await tester.enterText(password, 'newPassword123');
      await tester.enterText(confirm, 'newPassword123');
      await tester.tap(find.text('Guardar').last);
      await tester.pumpAndSettle();
      expect(writes, hasLength(1));
      expect(writes.single.url.path, '/api/collections/usuario/records/self');
      expect(jsonDecode(writes.single.body), {
        'oldPassword': 'oldPassword123',
        'password': 'newPassword123',
        'passwordConfirm': 'newPassword123',
      });
      expect(
        find.text('No se cambió la contraseña. Contraseña actual incorrecta.'),
        findsOneWidget,
      );
      expect(pb.authStore.record?.id, 'self');
      expect(
        tester.widget<TextField>(current).controller!.text,
        'oldPassword123',
      );
      expect(
        tester.widget<TextField>(password).controller!.text,
        'newPassword123',
      );
      expect(logouts, 0);
      fail = false;
      await tester.tap(find.text('Guardar').last);
      await open(tester);
      expect(find.byType(ProfilePage), findsOneWidget);
      expect(logouts, 0);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(writes, hasLength(2));
      expect(logouts, 1);
      expect(find.text('Cambiar mi contraseña'), findsNothing);
      expect(find.text('Mi perfil'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a rejected username shows a closable red band, an accepted one ends the session', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var reject = true;
    var logouts = 0;
    final pb = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((request) async {
        if (request.method == 'GET') {
          return http.Response(jsonEncode(user.toJson()), 200);
        }
        if (!reject) {
          return http.Response(
            jsonEncode({...user.toJson(), ...jsonDecode(request.body) as Map}),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'message': 'server text',
            'data': {
              'nombre_usuario': {'code': 'validation_not_unique'},
            },
          }),
          400,
        );
      }),
    );
    final (_, host) = profileHost(pb, onLogout: () => logouts++);
    await tester.pumpWidget(MaterialApp(home: host));
    await open(tester);
    await edit(tester);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Nombre de usuario'),
      'OTRO',
    );
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    // La sesión termina con el nombre de usuario: se advierte antes de enviar
    // nada.
    expect(find.textContaining('se cerrará tu sesión'), findsOneWidget);
    await tester.tap(find.text('Guardar y cerrar sesión'));
    await tester.pumpAndSettle();
    const text = 'Nombre de usuario rechazado o ya utilizado.';
    expect(
      find.descendant(
        of: find.byType(FeedbackBand),
        matching: find.text(text),
      ),
      findsOneWidget,
    );
    expect(find.text('server text'), findsNothing);
    await tester.tap(find.byTooltip('Cerrar aviso'));
    await tester.pumpAndSettle();
    expect(find.text(text), findsNothing);
    expect(logouts, 0);
    // Aún sin guardar: la flecha, el botón atrás del sistema y Cancelar
    // preguntan primero.
    for (final leave in [
      () => tester.tap(find.byTooltip('Volver')),
      () => tester.binding.handlePopRoute(),
      () => tester.tap(find.text('Cancelar')),
    ]) {
      await leave();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('Seguir editando'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextFormField, 'OTRO'), findsOneWidget);
    }
    reject = false;
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar y cerrar sesión'));
    await tester.pumpAndSettle();
    expect(logouts, 1);
    expect(find.byType(ProfilePage), findsNothing);
  });

  testWidgets('leaving the profile asks only with unsaved edits and never holds a forced close', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final (auth, host) = profileHost(PocketBase('http://example.test'));
    await tester.pumpWidget(MaterialApp(home: host));
    final name = find.widgetWithText(TextFormField, 'Primer nombre');
    final question = find.text('Salir sin guardar');
    Future<void> type(String value) async {
      await tester.enterText(name, value);
      await tester.pump();
    }

    await open(tester);
    await edit(tester);
    // Escrito y deshecho, o solo espacios alrededor: nada que perder.
    await type('Eva');
    await type(' Ana ');
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(question, findsNothing);
    expect(find.text('Editar datos'), findsOneWidget);
    // Cancelar sale de la edición, no de la página.
    await edit(tester);
    await type('Eva');
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    await tester.tap(question.last);
    await tester.pumpAndSettle();
    expect(find.text('Editar datos'), findsOneWidget);
    expect(find.text('Ana Paz Sol'), findsOneWidget);
    await edit(tester);
    await tester.tap(find.byTooltip('Volver'));
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePage), findsNothing);
    // Aceptar sale de la página, una sola vez.
    await open(tester);
    await edit(tester);
    await type('Eva');
    await tester.tap(find.byTooltip('Volver'));
    await tester.pumpAndSettle();
    await tester.tap(question.last);
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePage), findsNothing);
    expect(find.byType(AccessPage), findsOneWidget);
    // Una nueva verificación de acceso cierra la página, con o sin la pregunta
    // abierta.
    for (final asking in [false, true]) {
      await open(tester);
      await edit(tester);
      await type('Eva');
      if (asking) {
        await tester.tap(find.byTooltip('Volver'));
        await tester.pumpAndSettle();
        expect(question, findsWidgets);
      }
      auth.access.callbacks['usuario/self']!();
      await tester.pumpAndSettle();
      expect(question, findsNothing);
      expect(find.byType(ProfilePage), findsNothing);
      expect(find.byType(AccessPage), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });
}
