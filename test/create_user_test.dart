import 'dart:convert';

import 'package:control_client/features/admin/application/users_controller.dart';
import 'package:control_client/features/admin/data/user_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';

import 'support/provider_harness.dart';

const names = {
  'primer_nombre': ' ana ',
  'segundo_nombre': '',
  'primer_apellido': ' Ruiz ',
  'segundo_apellido': ' Soto ',
};

void main() {
  test('username uses first free suffix, not lexicographic maximum', () {
    expect(initialUsername(names, {}), 'ANA.RS');
    expect(
      initialUsername(names, {'ANA.RS', 'ANA.RS2', 'ANA.RS10'}),
      'ANA.RS3',
    );
  });

  test('create validates and posts only global account; retries confirmed unique collision', () async {
    final requests = <http.Request>[];
    final client = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((r) async {
        requests.add(r);
        if (r.url.path.contains('/rol/records/')) {
          return http.Response('{"id":"role","nombre_rol":"LAPTOP"}', 200);
        }
        if (r.method == 'GET') {
          return http.Response(
            jsonEncode({
              'page': 1,
              'perPage': 500,
              'totalPages': 1,
              'totalItems': 1,
              'items': [
                {'id': 'old', 'nombre_usuario': 'ANA.RS'},
              ],
            }),
            200,
          );
        }
        if (requests.where((request) => request.method == 'POST').length == 1) {
          return http.Response(
            jsonEncode({
              'data': {
                'nombre_usuario': {
                  'code': 'validation_not_unique',
                  'message': 'duplicate',
                },
              },
            }),
            400,
          );
        }
        return http.Response(
          jsonEncode({'id': 'new', ...jsonDecode(r.body)}),
          200,
        );
      }),
    );
    final service = UserService(client);
    final created = await service.createGlobal(
      names: names,
      ci: '12345678',
      role: 'role',
      password: '12345678',
      passwordConfirm: '12345678',
    );
    expect(created.id, 'new');
    final posts = requests.where((r) => r.method == 'POST').toList();
    expect(posts.map((r) => jsonDecode(r.body)['nombre_usuario']), [
      'ANA.RS2',
      'ANA.RS3',
    ]);
    expect(posts.every((r) => r.url.path.endsWith('/usuario/records')), true);
    expect(jsonDecode(posts.last.body), {
      'primer_nombre': 'ANA',
      'segundo_nombre': '',
      'primer_apellido': 'RUIZ',
      'segundo_apellido': 'SOTO',
      'carnet_identidad': '12345678',
      'nombre_usuario': 'ANA.RS3',
      'rol': 'role',
      'password': '12345678',
      'passwordConfirm': '12345678',
    });
  });

  test(
    'CI of 6 characters can be the initial password; 5 is rejected',
    () async {
      var posts = 0;
      final client = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((r) async {
          if (r.url.path.contains('/rol/records/')) {
            return http.Response('{"id":"role","nombre_rol":"LAPTOP"}', 200);
          }
          if (r.method == 'POST') {
            posts++;
            return http.Response('{"id":"new"}', 200);
          }
          return http.Response(
            '{"items":[],"page":1,"perPage":500,"totalPages":1,"totalItems":0}',
            200,
          );
        }),
      );
      final service = UserService(client);
      final created = await service.createGlobal(
        names: names,
        ci: '123456',
        role: 'role',
        password: '123456',
        passwordConfirm: '123456',
      );
      expect(created.id, 'new');
      await expectLater(
        service.createGlobal(
          names: names,
          ci: '12345',
          role: 'role',
          password: '12345',
          passwordConfirm: '12345',
        ),
        throwsFormatException,
      );
      expect(posts, 1);
    },
  );

  test(
    'rejects admin, missing names and invalid passwords before POST',
    () async {
      var posts = 0;
      final client = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((r) async {
          if (r.method == 'POST') posts++;
          if (r.url.path.contains('/rol/records/')) {
            return http.Response(
              '{"id":"role","nombre_rol":"ADMINISTRADOR"}',
              200,
            );
          }
          return http.Response(
            '{"items":[],"page":1,"perPage":500,"totalPages":1,"totalItems":0}',
            200,
          );
        }),
      );
      final service = UserService(client);
      Future<void> create(
        Map<String, String> value,
        String ci,
        String pass,
      ) async {
        await service.createGlobal(
          names: value,
          ci: ci,
          role: 'role',
          password: pass,
          passwordConfirm: pass,
        );
      }

      await expectLater(
        create({...names, 'primer_apellido': ''}, '12345678', '12345678'),
        throwsFormatException,
      );
      await expectLater(create(names, 'short', 'short'), throwsFormatException);
      await expectLater(create(names, 'short', 'manualpass'), throwsStateError);
      expect(posts, 0);
    },
  );

  test(
    'ambiguous POST is never retried or reported as definitive failure',
    () async {
      var posts = 0;
      final client = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((r) async {
          if (r.url.path.contains('/rol/records/')) {
            return http.Response('{"id":"role","nombre_rol":"LAPTOP"}', 200);
          }
          if (r.method == 'POST') {
            posts++;
            return http.Response('{"message":"unknown"}', 503);
          }
          return http.Response(
            '{"items":[],"page":1,"perPage":500,"totalPages":1,"totalItems":0}',
            200,
          );
        }),
      );
      final c = createUsersController(UserService(client));
      expect(
        await c.createGlobal(
          names: names,
          ci: '12345678',
          role: 'role',
          password: '12345678',
          passwordConfirm: '12345678',
        ),
        false,
      );
      expect(c.error, contains('Resultado sin verificar'));
      expect(
        await c.createGlobal(
          names: names,
          ci: '12345678',
          role: 'role',
          password: '12345678',
          passwordConfirm: '12345678',
        ),
        false,
      );
      expect(posts, 1);
      disposeController(c);
    },
  );
  test('successful create with failed refresh remains a success', () async {
    var posts = 0;
    final client = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((r) async {
        if (r.url.path.contains('/rol/records/')) {
          return http.Response('{"id":"role","nombre_rol":"LAPTOP"}', 200);
        }
        if (r.method == 'POST') {
          posts++;
          return http.Response('{"id":"created"}', 200);
        }
        if (posts > 0) return http.Response('{}', 503);
        return http.Response(
          '{"items":[],"page":1,"perPage":500,"totalPages":1,"totalItems":0}',
          200,
        );
      }),
    );
    final c = createUsersController(UserService(client));
    expect(
      await c.createGlobal(
        names: names,
        ci: '12345678',
        role: 'role',
        password: '12345678',
        passwordConfirm: '12345678',
      ),
      true,
    );
    expect(c.message, contains('Cuenta creada; no se pudo actualizar'));
    expect(c.error, isNull);
    expect(posts, 1);
    disposeController(c);
  });

  test('500 after committed POST: explicit global check detects account without retry', () async {
    var posts = 0;
    final saved = <Map<String, dynamic>>[];
    final client = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((r) async {
        if (r.url.path.contains('/rol/records/')) {
          return http.Response('{"id":"role","nombre_rol":"LAPTOP"}', 200);
        }
        if (r.method == 'POST') {
          posts++;
          saved.add({
            'id': 'new',
            ...jsonDecode(r.body) as Map<String, dynamic>,
          });
          return http.Response('{"message":"unknown"}', 500);
        }
        return http.Response(
          jsonEncode({
            'items': saved,
            'page': 1,
            'perPage': 500,
            'totalPages': 1,
            'totalItems': saved.length,
          }),
          200,
        );
      }),
    );
    final c = createUsersController(UserService(client));
    expect(
      await c.createGlobal(
        names: names,
        ci: '12345678',
        role: 'role',
        password: '12345678',
        passwordConfirm: '12345678',
      ),
      false,
    );
    expect(c.creationUnverified, true);
    expect(await c.checkCreation(), CreationCheck.detected);
    expect(c.creationUnverified, false);
    expect(c.message, contains('Cuenta detectada'));
    expect(
      await c.createGlobal(
        names: names,
        ci: '12345678',
        role: 'role',
        password: '12345678',
        passwordConfirm: '12345678',
      ),
      false,
    );
    expect(posts, 1);
    disposeController(c);
  });

  test('absence does not release same CI, explicit new distinct attempt can proceed', () async {
    var posts = 0;
    final client = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((r) async {
        if (r.url.path.contains('/rol/records/')) {
          return http.Response('{"id":"role","nombre_rol":"LAPTOP"}', 200);
        }
        if (r.method == 'POST') {
          posts++;
          return posts == 1
              ? http.Response('{}', 503)
              : http.Response('{"id":"new"}', 200);
        }
        return http.Response(
          '{"items":[],"page":1,"perPage":500,"totalPages":1,"totalItems":0}',
          200,
        );
      }),
    );
    final c = createUsersController(UserService(client));
    expect(
      await c.createGlobal(
        names: names,
        ci: '12345678',
        role: 'role',
        password: '12345678',
        passwordConfirm: '12345678',
      ),
      false,
    );
    expect(await c.checkCreation(), CreationCheck.uncertain);
    expect(c.creationUnverified, true);
    c.startDifferentCreation();
    expect(c.creationUnverified, false);
    expect(
      await c.createGlobal(
        names: names,
        ci: '12345678',
        role: 'role',
        password: '12345678',
        passwordConfirm: '12345678',
      ),
      false,
    );
    expect(posts, 1);
    expect(
      await c.createGlobal(
        names: names,
        ci: '87654321',
        role: 'role',
        password: '87654321',
        passwordConfirm: '87654321',
      ),
      true,
    );
    expect(posts, 2);
    disposeController(c);
  });
}
