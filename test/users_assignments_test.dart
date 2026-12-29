import 'dart:convert';

import 'package:control_client/core/feedback.dart';
import 'package:control_client/features/admin/application/users_controller.dart';
import 'package:control_client/features/admin/data/user_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';

import 'support/provider_harness.dart';

String? picker(UsersController c) => c.feedback[UsersSurface.picker]?.text;
String? project(UsersController c) =>
    c.feedback[UsersSurface.membership]?.text;

http.Response list(List<Map<String, dynamic>> values) => http.Response(
  jsonEncode({'items': values, 'page': 1, 'perPage': 500}),
  200,
);

void main() {
  test('bulk assignment uses explicit project without changing directory filter', () async {
    final records = <Map<String, dynamic>>[];
    final users = [{'id': 'u', 'nombre_usuario': 'usuario'}];
    final posts = <String>[];
    final client = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((request) async {
        if (request.method == 'GET') {
          if (request.url.path.contains('/usuario/records')) return list(users);
          if (request.url.queryParameters.containsKey('filter')) return list([]);
          return list(records);
        }
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        posts.add(body['proyecto'] as String);
        final created = {'id': 'membership', ...body};
        records.add(created);
        return http.Response(jsonEncode(created), 200);
      }),
    );
    final controller = createUsersController(UserService(client));
    controller.census = [
      User.fromRecord(RecordModel({'id': 'u', 'nombre_usuario': 'usuario'})),
    ];
    controller.projects = [
      Project.fromRecord(RecordModel({'id': 'project-a', 'nombre_proyecto': 'A'})),
      Project.fromRecord(RecordModel({'id': 'project-b', 'nombre_proyecto': 'B'})),
    ];
    controller.filterProject('project-a');
    await Future<void>.delayed(Duration.zero);
    controller.toggleBulk('u', targetProjectId: 'project-b');
    expect(controller.state.projectFilter, 'project-a');
    expect(controller.state.eligibleUsersFor('project-b').map((u) => u.id), [
      'u',
    ]);
    expect(await controller.assignSelected(targetProjectId: 'project-b'), isTrue);
    expect(picker(controller), isNull);
    expect(noticeFor(controller)?.text, 'Asignación completada.');
    expect(posts, ['project-b']);
    expect(controller.state.projectFilter, 'project-a');
    disposeController(controller);
  });

  test('bulk confirmation assigns only users eligible in its destination project', () async {
    final existing = {'id': 'membership-b', 'usuario': 'already-b', 'proyecto': 'project-b'};
    final records = <Map<String, dynamic>>[existing];
    final users = [
      {'id': 'eligible-b', 'nombre_usuario': 'Elegible'},
      {'id': 'already-b', 'nombre_usuario': 'Ya asignado'},
    ];
    final posts = <String>[];
    final client = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((request) async {
        if (request.method == 'GET') {
          if (request.url.path.contains('/usuario/records')) return list(users);
          final filter = request.url.queryParameters['filter'] ?? '';
          if (filter.contains('proyecto')) {
            return list(
              filter.contains('project-b')
                  ? records.where((r) => r['proyecto'] == 'project-b').toList()
                  : [],
            );
          }
          if (filter.contains('usuario')) {
            return list(
              records.where((r) => filter.contains('"${r['usuario']}"')).toList(),
            );
          }
          return list(records);
        }
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        posts.add(body['usuario'] as String);
        records.add({'id': 'created', ...body});
        return http.Response(
          jsonEncode({'id': 'created', ...body}),
          200,
        );
      }),
    );
    final controller = createUsersController(UserService(client));
    controller.census = [
      User.fromRecord(RecordModel({'id': 'eligible-b', 'nombre_usuario': 'Elegible'})),
      User.fromRecord(RecordModel({'id': 'already-b', 'nombre_usuario': 'Ya asignado'})),
    ];
    controller.filterProject('project-a');
    await Future<void>.delayed(Duration.zero);
    await controller.load();
    expect(controller.state.assignments, contains(
      isA<Membership>().having((m) => m.userId, 'user', 'already-b'),
    ));
    expect(controller.state.eligibleUsersFor('project-a').map((u) => u.id), [
      'eligible-b',
      'already-b',
    ]);
    controller.toggleBulk('eligible-b', targetProjectId: 'project-a');
    controller.toggleBulk('already-b', targetProjectId: 'project-a');
    expect(controller.bulkSelection, {'eligible-b', 'already-b'});

    expect(await controller.assignSelected(targetProjectId: 'project-b'), isTrue);
    expect(posts, ['eligible-b']);
    expect(controller.state.projectFilter, 'project-a');
    expect(controller.bulkSelection, isEmpty);
    disposeController(controller);
  });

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
    controller.selected = User.fromRecord(RecordModel({'id': 'a', 'rol': 'role'}));
    controller.roles = [
      Role.fromRecord(RecordModel({'id': 'role', 'nombre_rol': 'LAPTOP'})),
    ];
    controller.catalogsReady = true;
    await controller.assignMembership('p');
    expect(project(controller), contains('no se pudo actualizar'));
    expect(controller.membership?.id, 'response');
    await controller.assignMembership('p');
    expect(posts, 1);
    expect(project(controller), isNull);
    expect(noticeFor(controller)?.text, contains('seleccionado'));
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
      User.fromRecord(RecordModel({'id': 'a', 'nombre_usuario': 'A'})),
      User.fromRecord(RecordModel({'id': 'b', 'nombre_usuario': 'B'})),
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
    expect(picker(controller), contains('Asignados: A'));
    expect(picker(controller), contains('Fallidos: B'));
    expect(picker(controller), isNot(contains('Fallidos: A')));
    expect(controller.bulkSelection, {'b'});
    expect(picker(controller), contains('No se pudieron asignar: B'));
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
      User.fromRecord(RecordModel({'id': 'a', 'nombre_usuario': 'A'})),
      User.fromRecord(RecordModel({'id': 'b', 'nombre_usuario': 'B'})),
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
    expect(picker(controller), isNull);
    expect(noticeFor(controller)?.text, 'Asignación completada.');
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
        User.fromRecord(RecordModel({'id': 'a', 'nombre_usuario': 'a'})),
      ];
      final candidates = controller.users;
      controller.filterProject('p');
      await Future<void>.delayed(Duration.zero);
      controller.census = candidates;
      controller.toggleBulk('a');
      await controller.assignSelected();
      expect(posts, 1);
      expect(picker(controller), contains('No se pudo verificar asignación'));
      expect(picker(controller), contains('Fallidos: ninguno'));
      // El consejo nombra el único paso que levanta el bloqueo.
      expect(picker(controller), contains('cierra sesión y vuelve a entrar'));
      await controller.assignSelected();
      expect(posts, 1);
      disposeController(controller);
    },
  );

  for (final failure in ['answered', 'answered, unread', 'never sent']) {
    test('a failure that wrote nothing can be retried: $failure', () async {
      var posts = 0, failing = true;
      final records = <Map<String, dynamic>>[];
      final client = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((request) async {
          final filter = request.url.queryParameters['filter'] ?? '';
          if (request.method == 'GET') {
            if (failing &&
                (failure == 'never sent' && filter.contains('usuario') ||
                    failure == 'answered, unread' &&
                        posts > 0 &&
                        filter.isEmpty)) {
              throw http.ClientException('offline');
            }
            return list(records);
          }
          posts++;
          if (failing) {
            return http.Response(
              '{"status":500,"message":"Something went wrong.","data":{}}',
              500,
            );
          }
          final created = {
            'id': 'new',
            ...jsonDecode(request.body) as Map<String, dynamic>,
          };
          records.add(created);
          return http.Response(jsonEncode(created), 200);
        }),
      );
      final controller = createUsersController(UserService(client));
      final candidates = [
        User.fromRecord(RecordModel({'id': 'a', 'nombre_usuario': 'A'})),
      ];
      controller.filterProject('p');
      await Future<void>.delayed(Duration.zero);
      controller.census = candidates;
      controller.toggleBulk('a');
      expect(await controller.assignSelected(), isFalse);
      expect(posts, failure == 'never sent' ? 0 : 1);
      expect(
        picker(controller),
        contains(
          failure == 'answered, unread'
              ? 'Resultado sin verificar'
              : 'No se pudieron asignar: A',
        ),
      );
      failing = false;
      controller.census = candidates;
      expect(controller.bulkSelection, {'a'});
      expect(await controller.assignSelected(), isTrue);
      expect(posts, failure == 'never sent' ? 1 : 2);
      expect(records, hasLength(1));
      disposeController(controller);
    });
  }

  test(
    'directory scopes assignment states to the selected project',
    () {
      final state = UsersState(
        users: [
          User.fromRecord(RecordModel({'id': 'u', 'disponible': false})),
          User.fromRecord(RecordModel({'id': 'none'})),
        ],
        census: [
          User.fromRecord(RecordModel({'id': 'u'})),
          User.fromRecord(RecordModel({'id': 'none'})),
        ],
        projects: [
          Project.fromRecord(RecordModel({
            'id': 'p',
            'nombre_proyecto': 'Proyecto P',
          })),
          Project.fromRecord(RecordModel({'id': 'q', 'nombre_proyecto': 'Otro'})),
        ],
        assignments: [
          Membership.fromRecord(RecordModel({
            'id': 'a',
            'usuario': 'u',
            'proyecto': 'p',
            'disponible': true,
          })),
          Membership.fromRecord(RecordModel({
            'id': 'b',
            'usuario': 'u',
            'proyecto': 'q',
            'disponible': false,
          })),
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
      expect(selected.assignmentFor('u')!.available, true);
      expect(state.occupied('u', {'a'}), isNull);
      expect(selected.occupied('u', null), isNull);
      expect(selected.occupied('none', {}), isNull);
      expect(selected.occupied('u', {'a'}), isTrue);
      expect(selected.occupied('u', {'b'}), isFalse);
      final ambiguous = selected.copyWith(
        assignments: [...selected.assignments, selected.assignments.first],
      );
      expect(ambiguous.occupied('u', {}), isNull);
      expect(selected.assignedToSelectedProject('u'), true);
      final filtered = state.copyWith(projectFilter: 'q');
      expect(filtered.projectsFor('u').map((p) => p.id), ['p', 'q']);
      expect(filtered.projectUsers.map((u) => u.id), ['u']);
      expect(filtered.assignedToSelectedProject('u'), true);
      expect(filtered.projectsFor('none'), isEmpty);
      expect(filtered.assignmentFor('u')!.available, false);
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
    final users = [
      for (final id in ['a', 'b', 'c']) {'id': id, 'nombre_usuario': id},
    ];
    final posted = <String>[];
    var failB = true;
    final client = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((request) async {
        if (request.method == 'GET') {
          if (request.url.path.contains('/usuario/records')) return list(users);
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
        User.fromRecord(RecordModel({'id': id, 'nombre_usuario': id})),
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
    expect(picker(controller), contains('Asignados: c'));
    expect(picker(controller), contains('Ya asignados: 1'));
    expect(picker(controller), contains('Fallidos: b'));
    expect(noticeFor(controller), isNull);
    expect(picker(controller), contains('No se pudieron asignar: b.'));
    expect(picker(controller), isNot(contains('No se pudieron asignar: b, c')));
    expect(controller.census.length, 3);
    failB = false;
    await controller.assignSelected();
    expect(posted, ['b', 'c', 'b']);
    expect(picker(controller), isNull);
    expect(noticeFor(controller)?.text, 'Asignación completada.');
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
      User.fromRecord(RecordModel({'id': 'a', 'nombre_usuario': 'a'})),
    ];
    final candidates = controller.users;
    controller.filterProject('p');
    await Future<void>.delayed(Duration.zero);
    controller.census = candidates;
    controller.toggleBulk('a');
    revoke = true;
    await controller.assignSelected();
    expect(writes, 0);
    expect(picker(controller), contains('Acceso revocado'));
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
        User.fromRecord(RecordModel({'id': 'a', 'nombre_usuario': 'a'})),
        User.fromRecord(RecordModel({'id': 'b', 'nombre_usuario': 'b'})),
      ];
      final candidates = controller.users;
      controller.filterProject('p');
      await Future<void>.delayed(Duration.zero);
      controller.census = candidates;
      controller.toggleBulk('a');
      controller.toggleBulk('b');
      await controller.assignSelected();
      expect(posts, ['a']);
      expect(picker(controller), contains('Acceso revocado'));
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
      User.fromRecord(RecordModel({'id': 'a', 'nombre_usuario': 'a'})),
    ];
    final candidates = controller.users;
    controller.filterProject('p');
    await Future<void>.delayed(Duration.zero);
    controller.census = candidates;
    controller.toggleBulk('a');
    await controller.assignSelected();
    expect(picker(controller), isNot(contains('Asignados:')));
    expect(picker(controller), contains('sin verificar'));
    expect(controller.bulkSelection, {'a'});
    disposeController(controller);
  });

  test('bulk success omitted from successful refresh stays unverified and never reposts on retry', () async {
    var posts = 0;
    final users = [{'id': 'a', 'nombre_usuario': 'A'}];
    final client = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((request) async {
        if (request.method == 'GET') {
          if (request.url.path.contains('/usuario/records')) return list(users);
          return list([]);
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
    controller.users = [
      User.fromRecord(RecordModel({'id': 'a', 'nombre_usuario': 'A'})),
    ];
    final candidates = controller.users;
    controller.filterProject('p');
    await Future<void>.delayed(Duration.zero);
    await controller.load();
    controller.census = candidates;
    controller.toggleBulk('a');
    await controller.assignSelected();
    expect(posts, 1);
    expect(picker(controller), isNot(contains('Asignados: A')));
    expect(picker(controller), contains('No se pudo verificar asignación'));
    expect(controller.bulkSelection, {'a'});
    await controller.assignSelected();
    expect(posts, 1);
    expect(controller.bulkSelection, {'a'});
    expect(picker(controller), contains('No se pudo verificar asignación'));
    // Abrir de nuevo Agregar personas (en cualquier proyecto) empieza sin esa
    // banda; el bloqueo de la sesión sigue rechazando repetir a ciegas.
    controller.openPicker();
    expect(picker(controller), isNull);
    expect(controller.bulkSelection, isEmpty);
    controller.toggleBulk('a');
    await controller.assignSelected();
    expect(posts, 1);
    expect(picker(controller), contains('No se pudo verificar asignación'));
    disposeController(controller);
  });

  test('uncertain POST stays locked when load sees an unrelated membership', () async {
    var posts = 0;
    var postAttempted = false, immediateReadback = false;
    final users = [{'id': 'a', 'nombre_usuario': 'A'}];
    final client = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((request) async {
        if (request.method == 'POST') {
          posts++;
          postAttempted = true;
          return http.Response('server error', 500);
        }
        if (request.url.path.contains('/usuario/records')) return list(users);
        if (request.url.path.endsWith('/proyecto_usuario/records')) {
          final filtered = request.url.queryParameters.containsKey('filter');
          if (!filtered && postAttempted && !immediateReadback) {
            immediateReadback = true;
            return list([]);
          }
          // A later generic load sees a relation but cannot attribute it to the POST.
          return list(!filtered && immediateReadback
              ? [{'id': 'preexisting', 'usuario': 'a', 'proyecto': 'p'}]
              : []);
        }
        return list([]);
      }),
    );
    final controller = createUsersController(UserService(client));
    controller.users = [User.fromRecord(RecordModel({'id': 'a', 'nombre_usuario': 'A'}))];
    controller.filterProject('p');
    await Future<void>.delayed(Duration.zero);
    await controller.load();
    controller.toggleBulk('a');

    await controller.assignSelected();
    expect(posts, 1);
    expect(controller.bulkSelection, {'a'});
    await controller.assignSelected();
    expect(posts, 1);
    expect(controller.bulkSelection, {'a'});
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
      User.fromRecord(RecordModel({'id': 'a', 'nombre_usuario': 'A'})),
      User.fromRecord(RecordModel({'id': 'b', 'nombre_usuario': 'B'})),
    ];
    final candidates = controller.users;
    controller.filterProject('p');
    await Future<void>.delayed(Duration.zero);
    controller.census = candidates;
    controller.toggleBulk('a');
    controller.toggleBulk('b');
    await controller.assignSelected();
    expect(posted, ['a', 'b']);
    expect(picker(controller), contains('Asignados: A.'));
    expect(picker(controller), isNot(contains('Asignados: A, B')));
    expect(picker(controller), contains('No se pudo verificar asignación: B'));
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
    controller.selected = User.fromRecord(RecordModel({'id': 'a', 'rol': 'role'}));
    controller.roles = [
      Role.fromRecord(RecordModel({'id': 'role', 'nombre_rol': 'LAPTOP'})),
    ];
    controller.catalogsReady = true;
    await controller.assignMembership('p');
    expect(posts, 1);
    expect(
      project(controller),
      contains('La asignación se guardó, pero no se pudo actualizar'),
    );
    expect(project(controller), isNot(contains('No se pudo asignar')));
    await controller.assignMembership('p');
    expect(posts, 1);
    disposeController(controller);
  });

  test('a directory error clears when the view changes; uncertain stays', () async {
    final controller = createUsersController(
      UserService(
        PocketBase(
          'http://example.test',
          httpClientFactory: () => MockClient((_) async => list([])),
        ),
      ),
    );
    String? directory() => controller.feedback[UsersSurface.directory]?.text;
    for (final change in <Future<void> Function()>[
      () async => controller.filterProject(allUsersFilter),
      () async => controller.query('ana'),
      () => controller.sortBy(UsersColumn.name, true),
    ]) {
      controller.report(const AppFeedback.error('No se exportó la lista.'));
      await change();
      expect(directory(), isNull);
    }
    controller.report(const AppFeedback.uncertain('Comprueba.'));
    controller.query('luis');
    expect(directory(), 'Comprueba.');
    disposeController(controller);
  });
}
