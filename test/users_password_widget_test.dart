import 'dart:convert';

import 'package:control_client/core/app_providers.dart';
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

void main() {
  testWidgets(
    'own password closes dialog and logs out only after confirmed PATCH',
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
        'rol': 'admin',
        'carnet_identidad': '12345678',
      };
      final client = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((request) async {
          final path = request.url.path;
          if (request.method == 'PATCH') {
            writes.add(request);
            return http.Response(jsonEncode(user), 200);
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
        tester.element(find.byType(UsersPage)),
      );
      expect(scope.read(usersProvider(session)).selected?.id, 'self');
      expect(scope.read(usersProvider(session)).own, true);
      await tester.tap(find.text('Credenciales'));
      await tester.pumpAndSettle();
      expect(find.text('Restablecer al CI'), findsNothing);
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
    },
  );
}
