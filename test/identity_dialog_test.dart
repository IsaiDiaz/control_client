import 'dart:convert';

import 'package:control_client/features/account/application/account_controller.dart';
import 'package:control_client/features/account/data/account_service.dart';
import 'package:control_client/features/account/presentation/identity_dialog.dart';
import 'package:control_client/shared/widgets/feedback_band.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';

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

  testWidgets(
    'profile scroll reaches last field and actions with keyboard and scaled text',
    (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      final pb = PocketBase('http://example.test');
      pb.authStore.save(token, user);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => IdentityDialog(
                      controller: AccountController(AccountService(pb)),
                      user: User.fromRecord(user),
                      onSaved: (_) {},
                      onLogout: () {},
                      rememberUsername: (_) async {},
                    ),
                  ),
                  child: const Text('Abrir'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      final last = find.widgetWithText(TextFormField, 'Nombre de usuario');
      await tester.ensureVisible(last);
      await tester.tap(last);
      await tester.pumpAndSettle();
      expect(tester.getRect(last).bottom, lessThanOrEqualTo(360));
      expect(find.text('Guardar'), findsOneWidget);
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
      var allowed = true;
      var fail = true;
      var logouts = 0;
      final writes = <http.Request>[];
      final pb = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((request) async {
          writes.add(request);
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
      pb.authStore.save(token, user);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => IdentityDialog(
                      controller: AccountController(
                        AccountService(pb, canWrite: () => allowed),
                      ),
                      user: User.fromRecord(user),
                      onSaved: (_) {},
                      onLogout: () => logouts++,
                      rememberUsername: (_) async {},
                  ),
                ),
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Primer nombre'),
        'Borrador',
      );
      await tester.ensureVisible(find.text('Cambiar mi contraseña'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cambiar mi contraseña'));
      await tester.pumpAndSettle();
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
      await tester.enterText(password, 'newPassword123');
      await tester.enterText(confirm, 'newPassword123');
      allowed = false;
      await tester.tap(find.text('Guardar').last);
      await tester.pumpAndSettle();
      expect(writes, isEmpty);
      expect(logouts, 0);
      allowed = true;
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
      expect(find.text('Borrador', skipOffstage: false), findsOneWidget);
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
      await tester.pumpAndSettle();
      expect(writes, hasLength(2));
      expect(logouts, 1);
      expect(find.text('Cambiar mi contraseña'), findsNothing);
      expect(find.text('Mi perfil'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a rejected username shows a closable red band', (tester) async {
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
    pb.authStore.save(token, user);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => IdentityDialog(
                  controller: AccountController(AccountService(pb)),
                  user: User.fromRecord(user),
                  onSaved: (_) {},
                  onLogout: () {},
                  rememberUsername: (_) async {},
                ),
              ),
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Nombre de usuario'),
      'OTRO',
    );
    await tester.tap(find.text('Guardar'));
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
  });
}
