import 'dart:async';
import 'dart:convert';

import 'package:control_client/core/app.dart';
import 'package:control_client/features/auth/data/auth_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';

void main() {
  const success =
      '{"token":"test-token","record":{"id":"123","collectionId":"_pb_users_auth_","collectionName":"usuario"}}';

  for (final size in [const Size(320, 480), const Size(1000, 700)]) {
    testWidgets('login adapts to $size with enlarged text', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final client = PocketBase('http://example.test');
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: ControlApp(service: AuthService(client)),
        ),
      );
      expect(find.text('Control'), findsOneWidget);
      expect(
        find.text('Cada detalle en su lugar. Accede para continuar.'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Entrar'));
      await tester.tap(find.text('Entrar'));
      await tester.pumpAndSettle();
      expect(find.text('Introduce tu usuario.'), findsOneWidget);
      expect(find.text('Introduce tu contraseña.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('validates, logs in once and clears auth on logout', (
    tester,
  ) async {
    final response = Completer<http.Response>();
    var requests = 0;
    final client = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((request) {
        requests++;
        expect(request.url.path, '/api/collections/usuario/auth-with-password');
        expect(jsonDecode(request.body), {
          'identity': 'maria',
          'password': 'secret',
        });
        return response.future;
      }),
    );
    await tester.pumpWidget(ControlApp(service: AuthService(client)));
    await tester.tap(find.text('Entrar'));
    await tester.pump();
    expect(find.text('Introduce tu usuario.'), findsOneWidget);
    expect(find.text('Introduce tu contraseña.'), findsOneWidget);
    expect(requests, 0);
    await tester.enterText(find.byType(TextFormField).first, ' maria ');
    await tester.enterText(find.byType(TextFormField).last, 'secret');
    expect(
      tester.widget<EditableText>(find.byType(EditableText).last).obscureText,
      isTrue,
    );
    await tester.tap(find.text('Entrar'));
    await tester.pump();
    expect(requests, 1);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    response.complete(http.Response(success, 200));
    await tester.pumpAndSettle();
    expect(find.text('Sesión iniciada'), findsOneWidget);
    expect(client.authStore.token, 'test-token');
    await tester.tap(find.text('Cerrar sesión'));
    await tester.pumpAndSettle();
    expect(client.authStore.token, isEmpty);
    expect(find.text('Iniciar sesión'), findsOneWidget);
  });

  for (final failure in ['credentials', 'network', 'server']) {
    testWidgets('shows $failure error', (tester) async {
      final client = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((_) async {
          if (failure == 'network') throw http.ClientException('offline');
          return http.Response('{}', failure == 'credentials' ? 400 : 500);
        }),
      );
      await tester.pumpWidget(ControlApp(service: AuthService(client)));
      await tester.enterText(find.byType(TextFormField).first, 'maria');
      await tester.enterText(find.byType(TextFormField).last, 'secret');
      await tester.tap(find.text('Entrar'));
      await tester.pumpAndSettle();
      expect(
        find.text(switch (failure) {
          'credentials' => 'Usuario o contraseña incorrectos.',
          'network' =>
            'No se pudo conectar. Comprueba tu conexión e inténtalo de nuevo.',
          _ => 'No se pudo iniciar sesión. Inténtalo de nuevo.',
        }),
        findsOneWidget,
      );
      expect(client.authStore.token, isEmpty);
    });
  }

  testWidgets('clears a late login after the page is disposed', (tester) async {
    final response = Completer<http.Response>();
    final client = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((_) => response.future),
    );
    await tester.pumpWidget(ControlApp(service: AuthService(client)));
    await tester.enterText(find.byType(TextFormField).first, 'maria');
    await tester.enterText(find.byType(TextFormField).last, 'secret');
    await tester.tap(find.text('Entrar'));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    response.complete(http.Response(success, 200));
    await tester.pumpAndSettle();
    expect(client.authStore.token, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
