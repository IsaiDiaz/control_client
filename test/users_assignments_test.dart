import 'dart:convert';

import 'package:control_client/features/admin/application/users_controller.dart';
import 'package:control_client/features/admin/data/user_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';

import 'support/provider_harness.dart';

http.Response list(List<Map<String, dynamic>> values) => http.Response(
  jsonEncode({'items': values, 'page': 1, 'perPage': 500}),
  200,
);

void main() {
  test('individual retry reconciles confirmed membership into inspector without another POST', () async {
    var posts = 0, refreshes = 0;
    final saved = {
      'id': 'canonical',
      'usuario': 'a',
      'proyecto': 'p',
      'rol': 'role',
      'permisos_adicionales': ['extra'],
      'permisos_revocados': ['deny'],
    };
    final client = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((request) async {
        if (request.method == 'POST') {
          posts++;
          return http.Response(
            jsonEncode({
              ...saved,
              'id': 'response',
              'permisos_adicionales': <String>[],
              'permisos_revocados': <String>[],
            }),
            200,
          );
        }
        if (request.url.queryParameters.containsKey('filter')) return list([]);
        refreshes++;
        return refreshes == 1
            ? http.Response('{"message":"offline"}', 500)
            : list([saved]);
      }),
    );
    final controller = createUsersController(UserService(client));
    controller.selected = RecordModel({'id': 'a', 'rol': 'role'});
    controller.roles = [
      RecordModel({'id': 'role', 'nombre_rol': 'LAPTOP'}),
    ];
    controller.catalogsReady = true;
    await controller.assignMembership('p');
    expect(controller.error, contains('no se pudo actualizar'));
    expect(controller.membership?.id, 'response');
    await controller.assignMembership('p');
    expect(posts, 1);
    expect(controller.error, isNull);
    expect(controller.message, contains('seleccionado'));
    expect(controller.membership?.id, 'canonical');
    expect(controller.memberships.map((m) => m.id), contains('canonical'));
    expect(
      controller.memberships.map((m) => m.id),
      isNot(contains('response')),
    );
    expect(controller.grants, {'extra'});
    expect(controller.denials, {'deny'});
    disposeController(controller);
  });

  test('bulk reconciles committed ambiguous POST and keeps only definite failures selected', () async {
    var postsA = 0, postsB = 0;
    final records = <Map<String, dynamic>>[];
    final client = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((request) async {
        if (request.method == 'GET') {
          if (request.url.queryParameters.containsKey('filter')) {
            return list([]);
          }
          return list(records);
        }
        final id =
            (jsonDecode(request.body) as Map<String, dynamic>)['usuario'];
        if (id == 'a') {
          postsA++;
          records.add({'id': 'saved', 'usuario': 'a', 'proyecto': 'p'});
          return http.Response('{"message":"unknown result"}', 500);
        }
        postsB++;
        return http.Response('{"message":"invalid"}', 400);
      }),
    );
    final controller = createUsersController(UserService(client));
    controller.users = [
      RecordModel({'id': 'a', 'nombre_usuario': 'A'}),
      RecordModel({'id': 'b', 'nombre_usuario': 'B'}),
    ];
    final candidates = controller.users;
    controller.filterProject('p');
    await Future<void>.delayed(Duration.zero);
    controller.census = candidates;
    controller.toggleBulk('a');
    controller.toggleBulk('b');
    await controller.assignSelected();
    expect(postsA, 1);
    expect(postsB, 1);
    expect(controller.message, contains('Asignados: A'));
    expect(controller.message, contains('Fallidos: B'));
    expect(controller.message, isNot(contains('Fallidos: A')));
    expect(controller.bulkSelection, {'b'});
    expect(controller.error, contains('No se pudieron asignar: B'));
    await controller.assignSelected();
    expect(postsA, 1);
    disposeController(controller);
  });

  test('external membership after selection is skipped at preflight and deselected', () async {
    final records = <Map<String, dynamic>>[];
    final posts = <String>[];
    final client = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((request) async {
        if (request.method == 'GET') {
          final filter = request.url.queryParameters['filter'] ?? '';
          return list(filter.contains('usuario') ? [] : records);
        }
        final id =
            (jsonDecode(request.body) as Map<String, dynamic>)['usuario']
                as String;
        posts.add(id);
        final created = {'id': 'new$id', 'usuario': id, 'proyecto': 'p'};
        records.add(created);
        return http.Response(jsonEncode(created), 200);
      }),
    );
    final controller = createUsersController(UserService(client));
    controller.users = [
      RecordModel({'id': 'a', 'nombre_usuario': 'A'}),
      RecordModel({'id': 'b', 'nombre_usuario': 'B'}),
    ];
    final candidates = controller.users;
    controller.filterProject('p');
    await Future<void>.delayed(Duration.zero);
    controller.census = candidates;
    controller.toggleBulk('a');
    controller.toggleBulk('b');
    records.add({'id': 'external', 'usuario': 'a', 'proyecto': 'p'});
    await controller.assignSelected();
    expect(posts, ['b']);
    expect(controller.bulkSelection, isEmpty);
    expect(controller.message, contains('Ya asignados: 1'));
    expect(controller.message, contains('Asignados: B'));
    disposeController(controller);
  });

  test(
    'ambiguous server error after POST is not reposted during session',
    () async {
      var posts = 0;
      final client = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((request) async {
          if (request.method == 'GET') return list([]);
          posts++;
          return http.Response('{"message":"temporary error"}', 500);
        }),
      );
      final controller = createUsersController(UserService(client));
      controller.users = [
        RecordModel({'id': 'a', 'nombre_usuario': 'a'}),
      ];
      final candidates = controller.users;
      controller.filterProject('p');
      await Future<void>.delayed(Duration.zero);
      controller.census = candidates;
      controller.toggleBulk('a');
      await controller.assignSelected();
      expect(posts, 1);
      expect(controller.error, contains('No se pudo verificar asignación'));
      expect(controller.message, contains('Fallidos: ninguno'));
      await controller.assignSelected();
      expect(posts, 1);
      disposeController(controller);
    },
  );

  test(
    'directory scopes assignment states to the selected project',
    () {
      final state = UsersState(
        users: [
          RecordModel({'id': 'u', 'disponible': false}),
          RecordModel({'id': 'none'}),
        ],
        census: [
          RecordModel({'id': 'u'}),
          RecordModel({'id': 'none'}),
        ],
        projects: [
          RecordModel({
            'id': 'p',
            'nombre_proyecto': 'Proyecto P',
          }),
          RecordModel({'id': 'q', 'nombre_proyecto': 'Otro'}),
        ],
        assignments: [
          RecordModel({
            'id': 'a',
            'usuario': 'u',
            'proyecto': 'p',
            'disponible': true,
          }),
          RecordModel({
            'id': 'b',
            'usuario': 'u',
            'proyecto': 'q',
            'disponible': false,
          }),
        ],
      );
      expect(state.projectsFor('none'), isEmpty);
      expect(state.projectsFor('u').map((p) => p.id), ['p', 'q']);
      expect(state.projectUsers.map((u) => u.id), ['u', 'none']);
      expect(state.assignmentFor('u'), isNull);
      expect(state.assignedToSelectedProject('u'), isNull);
      expect(state.assignmentFor('none'), isNull);
      final selected = state.copyWith(projectFilter: 'p');
      expect(selected.projectUsers.map((u) => u.id), ['u']);
      expect(selected.assignmentFor('u')!.data['disponible'], true);
      expect(selected.assignedToSelectedProject('u'), true);
      final filtered = state.copyWith(projectFilter: 'q');
      expect(filtered.projectsFor('u').map((p) => p.id), ['p', 'q']);
      expect(filtered.projectUsers.map((u) => u.id), ['u']);
      expect(filtered.assignedToSelectedProject('u'), true);
      expect(filtered.projectsFor('none'), isEmpty);
      expect(filtered.assignmentFor('u')!.data['disponible'], false);
      expect(filtered.assignmentFor('none'), isNull);
      expect(state.copyWith(projects: []).assignmentFor('u'), isNull);
      expect(
        filtered.copyWith(projects: []).assignedToSelectedProject('u'),
        isNull,
      );
      expect(stateLabel(null, yes: 'LIBRE', no: 'OCUPADO'), '—');
    },
  );

  test('bulk assignment skips existing, reports partial failures and retries only failures', () async {
    final records = <Map<String, dynamic>>[];
    final posted = <String>[];
    var failB = true;
    final client = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((request) async {
        if (request.method == 'GET') {
          final filter = request.url.queryParameters['filter'] ?? '';
          if (filter.contains('usuario')) {
            return list(
              records
                  .where((r) => filter.contains("'${r['usuario']}'"))
                  .toList(),
            );
          }
          return list(records);
        }
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        posted.add(body['usuario'] as String);
        expect(body, {
          'usuario': body['usuario'],
          'proyecto': 'p',
          'rol': '',
          'permisos_adicionales': [],
          'permisos_revocados': [],
          'disponible': true,
        });
        if (body['usuario'] == 'b' && failB) {
          return http.Response('{"message":"error"}', 400);
        }
        final created = {'id': 'new${posted.length}', ...body};
        records.add(created);
        return http.Response(jsonEncode(created), 200);
      }),
    );
    final controller = createUsersController(UserService(client));
    controller.users = [
      for (final id in ['a', 'b', 'c'])
        RecordModel({'id': id, 'nombre_usuario': id}),
    ];
    final candidates = controller.users;
    controller.filterProject('p');
    await Future<void>.delayed(Duration.zero);
    controller.census = candidates;
    for (final id in ['a', 'b', 'c']) {
      controller.toggleBulk(id);
    }
    records.add({'id': 'old', 'usuario': 'a', 'proyecto': 'p'});
    await controller.assignSelected();
    expect(posted, ['b', 'c']);
    expect(controller.message, contains('Ya asignados: 1'));
    expect(controller.message, contains('Fallidos: b'));
    expect(controller.message, contains('Asignados: c'));
    expect(controller.census.length, 3);
    failB = false;
    await controller.assignSelected();
    expect(posted, ['b', 'c', 'b']);
    expect(controller.message, contains('Asignados: b'));
    disposeController(controller);
  });

  test('revocation after preflight stops writes before POST', () async {
    var allowed = true;
    var writes = 0;
    var revoke = false;
    final client = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((request) async {
        if (request.method == 'GET') {
          if (revoke) allowed = false;
          return list([]);
        }
        writes++;
        return http.Response('{}', 200);
      }),
    );
    final controller = createUsersController(
      UserService(client, canWrite: () => allowed),
    );
    controller.users = [
      RecordModel({'id': 'a', 'nombre_usuario': 'a'}),
    ];
    final candidates = controller.users;
    controller.filterProject('p');
    await Future<void>.delayed(Duration.zero);
    controller.census = candidates;
    controller.toggleBulk('a');
    revoke = true;
    await controller.assignSelected();
    expect(writes, 0);
    expect(controller.message, contains('Acceso revocado'));
    disposeController(controller);
  });

  test(
    'revocation after first write stops batch and keeps remaining selection',
    () async {
      var allowed = true;
      final posts = <String>[];
      final records = <Map<String, dynamic>>[];
      final client = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((request) async {
          if (request.method == 'GET') {
            final filter = request.url.queryParameters['filter'] ?? '';
            return list(filter.contains('usuario') ? [] : records);
          }
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          posts.add(body['usuario'] as String);
          final created = {'id': 'created', ...body};
          records.add(created);
          allowed = false;
          return http.Response(jsonEncode(created), 200);
        }),
      );
      final controller = createUsersController(
        UserService(client, canWrite: () => allowed),
      );
      controller.users = [
        RecordModel({'id': 'a', 'nombre_usuario': 'a'}),
        RecordModel({'id': 'b', 'nombre_usuario': 'b'}),
      ];
      final candidates = controller.users;
      controller.filterProject('p');
      await Future<void>.delayed(Duration.zero);
      controller.census = candidates;
      controller.toggleBulk('a');
      controller.toggleBulk('b');
      await controller.assignSelected();
      expect(posts, ['a']);
      expect(controller.message, contains('Acceso revocado'));
      expect(controller.bulkSelection, {'b'});
      disposeController(controller);
    },
  );

  test('failed refresh does not claim confirmed success', () async {
    var posted = false;
    final client = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((request) async {
        if (request.method == 'GET') {
          if (posted &&
              !request.url.queryParameters.containsKey('filter') &&
              request.url.path.contains('/proyecto_usuario/')) {
            return http.Response('{"message":"offline"}', 500);
          }
          return list([]);
        }
        posted = true;
        return http.Response(
          jsonEncode({
            'id': 'created',
            ...jsonDecode(request.body) as Map<String, dynamic>,
          }),
          200,
        );
      }),
    );
    final controller = createUsersController(UserService(client));
    controller.users = [
      RecordModel({'id': 'a', 'nombre_usuario': 'a'}),
    ];
    final candidates = controller.users;
    controller.filterProject('p');
    await Future<void>.delayed(Duration.zero);
    controller.census = candidates;
    controller.toggleBulk('a');
    await controller.assignSelected();
    expect(controller.message, isNull);
    expect(controller.error, contains('sin verificar'));
    expect(controller.bulkSelection, {'a'});
    disposeController(controller);
  });

  test('bulk success omitted from successful refresh stays unverified and never reposts on retry', () async {
    var posts = 0;
    final client = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((request) async {
        if (request.method == 'GET') return list([]);
        posts++;
        return http.Response(
          jsonEncode({
            'id': 'created',
            ...jsonDecode(request.body) as Map<String, dynamic>,
          }),
          200,
        );
      }),
    );
    final controller = createUsersController(UserService(client));
    controller.users = [
      RecordModel({'id': 'a', 'nombre_usuario': 'A'}),
    ];
    final candidates = controller.users;
    controller.filterProject('p');
    await Future<void>.delayed(Duration.zero);
    controller.census = candidates;
    controller.toggleBulk('a');
    await controller.assignSelected();
    expect(posts, 1);
    expect(controller.message, isNot(contains('Asignados: A')));
    expect(controller.error, contains('No se pudo verificar asignación'));
    expect(controller.bulkSelection, {'a'});
    await controller.assignSelected();
    expect(posts, 1);
    expect(controller.bulkSelection, {'a'});
    expect(controller.error, contains('No se pudo verificar asignación'));
    disposeController(controller);
  });

  test('bulk reports only confirmed successes when refresh omits one created membership', () async {
    final posted = <String>[];
    final client = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((request) async {
        if (request.method == 'GET') {
          final filter = request.url.queryParameters['filter'] ?? '';
          return list(
            filter.contains('usuario') ||
                    filter.contains('proyecto') ||
                    posted.isEmpty
                ? []
                : [
                    {'id': 'visible', 'usuario': 'a', 'proyecto': 'p'},
                  ],
          );
        }
        final user =
            (jsonDecode(request.body) as Map<String, dynamic>)['usuario']
                as String;
        posted.add(user);
        return http.Response(
          jsonEncode({
            'id': 'created$user',
            ...jsonDecode(request.body) as Map<String, dynamic>,
          }),
          200,
        );
      }),
    );
    final controller = createUsersController(UserService(client));
    controller.users = [
      RecordModel({'id': 'a', 'nombre_usuario': 'A'}),
      RecordModel({'id': 'b', 'nombre_usuario': 'B'}),
    ];
    final candidates = controller.users;
    controller.filterProject('p');
    await Future<void>.delayed(Duration.zero);
    controller.census = candidates;
    controller.toggleBulk('a');
    controller.toggleBulk('b');
    await controller.assignSelected();
    expect(posted, ['a', 'b']);
    expect(controller.message, contains('Asignados: A.'));
    expect(controller.message, isNot(contains('Asignados: A, B')));
    expect(controller.error, contains('No se pudo verificar asignación: B'));
    expect(controller.bulkSelection, {'b'});
    await controller.assignSelected();
    expect(posted, ['a', 'b']);
    disposeController(controller);
  });

  test('individual create followed by failed refresh preserves saved-not-refreshed message and does not repost', () async {
    var posts = 0;
    final client = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((request) async {
        if (request.method == 'GET') {
          if (request.url.queryParameters['filter'] != null) return list([]);
          return http.Response('{"message":"offline"}', 500);
        }
        posts++;
        return http.Response(
          jsonEncode({
            'id': 'created',
            ...jsonDecode(request.body) as Map<String, dynamic>,
          }),
          200,
        );
      }),
    );
    final controller = createUsersController(UserService(client));
    controller.selected = RecordModel({'id': 'a', 'rol': 'role'});
    controller.roles = [
      RecordModel({'id': 'role', 'nombre_rol': 'LAPTOP'}),
    ];
    controller.catalogsReady = true;
    await controller.assignMembership('p');
    expect(posts, 1);
    expect(
      controller.error,
      contains('La membresía se guardó, pero no se pudo actualizar'),
    );
    expect(controller.error, isNot(contains('No se pudo asignar')));
    await controller.assignMembership('p');
    expect(posts, 1);
    disposeController(controller);
  });
}
