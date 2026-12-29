import 'dart:convert';

import 'package:control_client/core/app_providers.dart';
import 'package:control_client/core/feedback.dart';
import 'package:control_client/core/notices.dart';
import 'package:control_client/features/admin/application/users_controller.dart';
import 'package:control_client/features/admin/data/user_service.dart';
import 'package:control_client/features/account/application/account_controller.dart';
import 'package:control_client/features/account/data/account_service.dart';
import 'package:control_client/features/admin/presentation/users_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';

import 'support/provider_harness.dart';

void main() {
  testWidgets(
    'own password and username close the account page and log out only after confirmed PATCH',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final writes = <http.Request>[];
      var logouts = 0;
      final user = {
        'id': 'self',
        'nombre_usuario': 'SELF',
        'primer_nombre': 'Ana',
        'primer_apellido': 'Paz',
        'segundo_apellido': 'Sol',
        'rol': 'admin',
        'carnet_identidad': '12345678',
      };
      final client = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((request) async {
          final path = request.url.path;
          if (request.method == 'PATCH') {
            writes.add(request);
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            return http.Response(
              jsonEncode({
                ...user,
                if (body.containsKey('nombre_usuario'))
                  'nombre_usuario': body['nombre_usuario'],
              }),
              200,
            );
          }
          if (path.endsWith('/usuario/records/self')) {
            return http.Response(jsonEncode(user), 200);
          }
          final items = path.endsWith('/usuario/records')
              ? [user]
              : path.endsWith('/rol/records')
              ? [
                  {'id': 'admin', 'nombre_rol': 'ADMINISTRADOR'},
                ]
              : <Map<String, dynamic>>[];
          return http.Response(
            jsonEncode({
              'items': items,
              'page': 1,
              'perPage': 50,
              'totalItems': items.length,
              'totalPages': 1,
            }),
            200,
          );
        }),
      );
      final payload = base64Url.encode(
        utf8.encode(
          jsonEncode({
            'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600,
          }),
        ),
      );
      client.authStore.save('header.$payload.signature', RecordModel(user));
      expect(client.authStore.record?.id, 'self');
      final session = SessionKey(user: 'self', admittedAdmin: true);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentSessionProvider.overrideWithValue(session),
            userServiceProvider(session).overrideWithValue(UserService(client)),
            accountServiceProvider(session).overrideWithValue(
              AccountService(client),
            ),
          ],
          child: MaterialApp(
            home: UsersPage(
              session: session,
              onLogout: () => logouts++,
              rememberUsername: (_) async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('account-self')));
      await tester.tap(find.byKey(const ValueKey('account-self')));
      await tester.pumpAndSettle();
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(UsersPage, skipOffstage: false)),
      );
      expect(scope.read(usersProvider(session)).selected?.id, 'self');
      expect(scope.read(usersProvider(session)).own, true);
      expect(find.text('Restablecer al CI'), findsNothing);
      await tester.tap(find.text('Cambiar mi contraseña'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Contraseña actual'),
        'oldPassword123',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Nueva contraseña'),
        'newPassword123',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Confirmar contraseña'),
        'newPassword123',
      );
      expect(logouts, 0);
      await tester.tap(find.text('Guardar').last);
      await tester.pumpAndSettle();
      expect(writes, hasLength(1));
      expect(jsonDecode(writes.single.body), {
        'oldPassword': 'oldPassword123',
        'password': 'newPassword123',
        'passwordConfirm': 'newPassword123',
      });
      expect(logouts, 1);
      expect(find.text('Cambiar mi contraseña'), findsNothing);
      // Nada queda encima de la pantalla de login.
      expect(find.byType(UsersPage), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('account-self')));
      await tester.pumpAndSettle();
      final save = find.byKey(const Key('save-identity'));
      // Mismo nombre de usuario: solo se guarda.
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Primer nombre'),
        'Eva',
      );
      await tester.pump();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(writes, hasLength(2));
      expect(logouts, 1);
      // Otro nombre de usuario: la advertencia del perfil, y solo esa.
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nombre de usuario'),
        'OTRO',
      );
      await tester.pump();
      for (final answer in ['Cancelar', 'Guardar y cerrar sesión']) {
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(find.textContaining('como «OTRO»'), findsOneWidget);
        expect(writes, hasLength(2));
        expect(logouts, 1);
        await tester.tap(find.text(answer));
        await tester.pumpAndSettle();
      }
      expect(find.byType(AlertDialog), findsNothing);
      expect(writes, hasLength(3));
      expect(logouts, 2);
      expect(find.byKey(const Key('user-account-page')), findsNothing);
    },
  );

  testWidgets(
    'other account password: failure keeps the fields, success clears them',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final writes = <http.Request>[];
      var deny = true;
      final self = {'id': 'self', 'nombre_usuario': 'SELF', 'rol': 'admin'};
      final other = {
        'id': 'other',
        'nombre_usuario': 'OTHER',
        'rol': 'regular',
        'carnet_identidad': '12345678',
      };
      final roles = [
        {'id': 'admin', 'nombre_rol': 'ADMINISTRADOR'},
        {'id': 'regular', 'nombre_rol': 'LAPTOP'},
      ];
      final client = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((request) async {
          final path = request.url.path;
          if (request.method == 'PATCH') {
            writes.add(request);
            return deny
                ? http.Response('{"message":"denied"}', 403)
                : http.Response(jsonEncode(other), 200);
          }
          for (final record in [self, other, ...roles]) {
            if (path.endsWith('/records/${record['id']}')) {
              return http.Response(jsonEncode(record), 200);
            }
          }
          final items = path.endsWith('/usuario/records')
              ? [self, other]
              : path.endsWith('/rol/records')
              ? roles
              : <Map<String, dynamic>>[];
          return http.Response(
            jsonEncode({
              'items': items,
              'page': 1,
              'perPage': 50,
              'totalItems': items.length,
              'totalPages': 1,
            }),
            200,
          );
        }),
      );
      client.authStore.save('token', RecordModel(self));
      final session = SessionKey(user: 'self', admittedAdmin: true);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentSessionProvider.overrideWithValue(session),
            userServiceProvider(session).overrideWithValue(UserService(client)),
            accountServiceProvider(session).overrideWithValue(
              AccountService(client),
            ),
          ],
          child: MaterialApp(
            home: UsersPage(session: session, rememberUsername: (_) async {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('account-other')));
      await tester.tap(find.byKey(const ValueKey('account-other')));
      await tester.pumpAndSettle();
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(UsersPage, skipOffstage: false)),
      );
      final save = find.byKey(const Key('save-password'));
      // Los campos vacíos dicen qué falta.
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text('Campo requerido.'), findsWidgets);
      expect(writes, isEmpty);
      await tester.enterText(
        find.widgetWithText(TextField, 'Nueva contraseña'),
        'short',
      );
      await tester.pumpAndSettle();
      expect(find.text('Entre 6 y 71 caracteres.'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Nueva contraseña'),
        'longEnough123',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Confirmar contraseña'),
        'different123',
      );
      await tester.pumpAndSettle();
      expect(find.text('Las contraseñas no coinciden.'), findsOneWidget);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(writes, isEmpty);
      expect(scope.read(usersProvider(session)).feedback, isEmpty);
      // Un rechazo del servidor: una sola banda.
      await tester.enterText(
        find.widgetWithText(TextField, 'Confirmar contraseña'),
        'longEnough123',
      );
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(writes, hasLength(1));
      const failure =
          'No se guardó el cambio. Tu acceso no está verificado o no tienes permiso.';
      expect(
        scope.read(usersProvider(session)).feedback.keys,
        [UsersSurface.credentials],
      );
      expect(find.text(failure), findsOneWidget);
      deny = false;
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(writes, hasLength(2));
      expect(find.text('longEnough123'), findsNothing);
      expect(find.text('Campo requerido.'), findsNothing);
      expect(find.text(failure), findsNothing);
      expect(scope.read(noticeProvider)?.text, 'Contraseña cambiada.');
      expect(scope.read(usersProvider(session)).feedback, isEmpty);
      // Volver al CI pregunta primero.
      for (final answer in ['Cancelar', 'Confirmar']) {
        expect(writes, hasLength(2));
        await tester.tap(find.text('Restablecer al CI'));
        await tester.pumpAndSettle();
        expect(
          find.text(
            'La contraseña de esta persona volverá a ser su CI. ¿Restablecer?',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text(answer));
        await tester.pumpAndSettle();
      }
      expect(writes, hasLength(3));
    },
  );

  test('a Credenciales band does not follow to another person', () async {
    final service = UserService(
      PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((request) async {
          if (request.method == 'PATCH') return http.Response('{}', 500);
          if (request.url.path.contains('/usuario/records/')) {
            return http.Response('{"id":"b","rol":""}', 200);
          }
          return http.Response(
            '{"items":[],"page":1,"perPage":500,"totalPages":1,"totalItems":0}',
            200,
          );
        }),
      ),
    );
    final c = createUsersController(service);
    final a = User.fromRecord(RecordModel({'id': 'a', 'rol': ''}));
    c.selected = a;
    expect(await c.changePassword(a, 'longEnough123', 'longEnough123'), false);
    expect(c.feedback[UsersSurface.credentials]?.kind, FeedbackKind.uncertain);
    // The same person: the warning stays (an uncertain band is not dismissed).
    c.dismissFeedback(UsersSurface.credentials);
    expect(c.feedback[UsersSurface.credentials], isNotNull);
    // Another person: it goes.
    await c.select(User.fromRecord(RecordModel({'id': 'b', 'rol': ''})));
    expect(c.feedback[UsersSurface.credentials], isNull);
    disposeController(c);
  });
}
