import 'dart:convert';

import 'package:control_client/core/app_providers.dart';
import 'package:control_client/core/notices.dart';
import 'package:control_client/features/admin/application/users_controller.dart';
import 'package:control_client/features/admin/data/user_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';

http.Response response(Object value, [int code = 200]) =>
    http.Response(jsonEncode(value), code);

void main() {
  test(
    'server pages and safely escapes document, name, user and role search',
    () async {
      Uri? url;
      final client = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((request) async {
          url = request.url;
          return response({
            'page': 2,
            'perPage': 50,
            'totalPages': 3,
            'totalItems': 102,
            'items': <Object>[],
          });
        }),
      );
      final result = await UserService(client).pageUsers(
        memberIds: {'member'},
        search: '''x" || id = "intruder''',
        page: 2,
      );
      expect(result.totalItems, 102);
      expect(url!.queryParameters['page'], '2');
      expect(url!.queryParameters['perPage'], '50');
      final filter = url!.queryParameters['filter']!;
      expect(filter, contains('rol.nombre_rol ~'));
      expect(filter, contains('carnet_identidad ~'));
      expect(filter, contains('nombre_usuario ~'));
      expect(filter, contains('id = "member"'));
      expect(filter, contains(r'x\" || id = \"intruder'));
    },
  );

  test('empty project skips the server, not all users', () async {
    var calls = 0;
    final service = UserService(
      PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((_) async {
          calls++;
          return response({});
        }),
      ),
    );
    expect(
      (await service.pageUsers(memberIds: {}, search: '', page: 1)).items,
      isEmpty,
    );
    expect(calls, 0);
  });

  test(
    'rejected search is visible, never presented as an empty result',
    () async {
      final client = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((request) async {
          if (request.url.path.endsWith('/usuario/records') &&
              request.url.queryParameters['perPage'] == '50') {
            expect(
              request.url.queryParameters['filter'],
              contains('rol.nombre_rol ~'),
            );
            return response({'message': 'invalid filter'}, 400);
          }
          return response({
            'items': <Object>[],
            'page': 1,
            'perPage': 500,
            'totalItems': 0,
            'totalPages': 0,
          });
        }),
      );
      final session = SessionKey(user: 'self', admittedAdmin: true);
      final container = ProviderContainer(
        overrides: [
          currentSessionProvider.overrideWithValue(session),
          userServiceProvider(session).overrideWithValue(UserService(client)),
        ],
      );
      addTearDown(container.dispose);
      container.listen(usersProvider(session), (_, _) {});
      final controller = container.read(usersProvider(session).notifier);
      controller.search = 'test';
      await controller.load();
      final state = container.read(usersProvider(session));
      expect(state.users, isEmpty);
      expect(state.total, isNull);
      expect(state.error, contains('servidor rechazó la búsqueda'));
    },
  );

  test('other account password validation prevents writes and reset rejects short CI', () async {
    var calls = 0;
    final service = UserService(
      PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((_) async {
          calls++;
          return response({});
        }),
      ),
    );
    final other = RecordModel({'id': 'other', 'carnet_identidad': '123'});
    expect(
      () => service.changePassword(other, 'short', 'short'),
      throwsFormatException,
    );
    expect(() => service.resetPassword(other), throwsFormatException);
    expect(calls, 0);
  });

  test(
    'own password sends oldPassword without an authentication request',
    () async {
      final requests = <http.Request>[];
      final client = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((request) async {
          requests.add(request);
          return response({'id': 'self'});
        }),
      );
      client.authStore.save('token', RecordModel({'id': 'self'}));
      await UserService(client).changeOwnPassword(
        current: 'previous123',
        password: 'newsecret123',
        confirm: 'newsecret123',
      );
      expect(requests, hasLength(1));
      expect(requests.single.method, 'PATCH');
      expect(requests.single.url.path, contains('/usuario/records/self'));
      expect(jsonDecode(requests.single.body)['oldPassword'], 'previous123');
    },
  );

  test(
    'reset of another account writes only password fields with CI',
    () async {
      final requests = <http.Request>[];
      final client = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((request) async {
          requests.add(request);
          if (request.method == 'GET' &&
              request.url.path.endsWith('/usuario/records/other')) {
            return response({'id': 'other', 'rol': ''});
          }
          return response({'id': 'other'});
        }),
      );
      client.authStore.save('token', RecordModel({'id': 'self'}));
      await UserService(client).resetPassword(
        RecordModel({'id': 'other', 'carnet_identidad': '12345678'}),
      );
      expect(requests.where((r) => r.method == 'PATCH'), hasLength(1));
      expect(jsonDecode(requests.last.body), {
        'password': '12345678',
        'passwordConfirm': '12345678',
      });
      expect(requests.where((r) => r.method == 'POST'), isEmpty);
    },
  );

  test(
    'wrong current password is rejected without exposing it in error',
    () async {
      final client = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient(
          (request) async => response({
            'data': {
              'oldPassword': {'code': 'validation_invalid_old_password'},
            },
          }, 400),
        ),
      );
      client.authStore.save('token', RecordModel({'id': 'self'}));
      await expectLater(
        UserService(client).changeOwnPassword(
          current: 'privateOld123',
          password: 'privateNew123',
          confirm: 'privateNew123',
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            allOf(contains('incorrecta'), isNot(contains('privateOld123'))),
          ),
        ),
      );
    },
  );

  test(
    'failed own password update emits no success notice or secret state',
    () async {
      final client = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient(
          (_) async => response({
            'data': {
              'oldPassword': {'code': 'validation_invalid_old_password'},
            },
          }, 400),
        ),
      );
      client.authStore.save('token', RecordModel({'id': 'self'}));
      final session = SessionKey(user: 'self', admittedAdmin: true);
      final container = ProviderContainer(
        overrides: [
          currentSessionProvider.overrideWithValue(session),
          userServiceProvider(session).overrideWithValue(UserService(client)),
        ],
      );
      addTearDown(container.dispose);
      container.listen(usersProvider(session), (_, _) {});
      await container
          .read(usersProvider(session).notifier)
          .changeOwnPassword(
            current: 'privateOld123',
            password: 'privateNew123',
            confirm: 'privateNew123',
          );
      final state = container.read(usersProvider(session));
      expect(state.error, contains('incorrecta'));
      expect(state.message, isNull);
      expect(state.draft.toString(), isNot(contains('privateOld123')));
      expect(container.read(noticeProvider), isNull);
    },
  );
}
