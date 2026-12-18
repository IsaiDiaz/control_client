import 'dart:convert';

import 'package:control_client/core/app_providers.dart';
import 'package:control_client/features/admin/application/users_controller.dart';
import 'package:control_client/features/admin/data/user_service.dart';
import 'package:control_client/features/admin/data/users_import_service.dart';
import 'package:control_client/features/admin/presentation/import_result_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';

void main() {
  testWidgets('reopening a journal does not post an uncertain pair again', (tester) async {
    var posts = 0;
    final client = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((request) async {
        if (request.method == 'POST') {
          posts++;
          return http.Response('{}', 500);
        }
        return http.Response(jsonEncode({
          'items': [], 'page': 1, 'perPage': 500,
          'totalPages': 1, 'totalItems': 0,
        }), 200);
      }),
    );
    final session = SessionKey(user: 'admin', admittedAdmin: true);
    final container = ProviderContainer(overrides: [
      currentSessionProvider.overrideWithValue(session),
      userServiceProvider(session).overrideWithValue(UserService(client)),
    ]);
    addTearDown(container.dispose);
    final subscription = container.listen(usersProvider(session), (_, _) {});
    addTearDown(subscription.close);
    final result = ImportResult(
      id: 'journal', estado: 'completed', created: 1, errors: 0,
      rows: [const ImportRow(row: 2, status: 'created', userId: 'u1')],
    );
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(home: Scaffold(body: Builder(builder: (context) {
        return TextButton(
          onPressed: () {
            container.read(usersProvider(session).notifier).projects = [
              Project.fromRecord(RecordModel({'id': 'p', 'nombre_proyecto': 'Proyecto'})),
            ];
            showDialog<void>(context: context, builder: (_) => ImportResultDialog(
              session: session, result: result, names: const {},
              canAct: () => true,
            ));
          },
          child: const Text('Abrir resultado'),
        );
      }))),
    ));

    Future<void> openAndSelect() async {
      await tester.tap(find.text('Abrir resultado'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('import-project')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Proyecto').last);
      await tester.pumpAndSettle();
    }

    await openAndSelect();
    await tester.tap(find.text('Asociar a proyecto'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Inciertos: 1'), findsOneWidget);
    expect(find.text('• Fila 2'), findsOneWidget);
    expect(find.textContaining('journal'), findsNothing);
    expect(find.textContaining('u1'), findsNothing);
    expect(find.textContaining('al cambiar de sesión o cerrar la aplicación'), findsOneWidget);
    expect(posts, 1);
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    subscription.close();
    await tester.pumpAndSettle();
    final reopened = container.listen(usersProvider(session), (_, _) {});
    addTearDown(reopened.close);
    await openAndSelect();
    expect(find.text('Asignaciones sin confirmar: 1. No se repetirán en esta sesión.'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Asociar a proyecto')).onPressed, isNull);
    final retry = await container.read(usersProvider(session).notifier)
        .assignImportedUsers(userIds: {'u1'}, projectId: 'p');
    expect(retry!.uncertain, ['u1']);
    expect(posts, 1);
  });
}
