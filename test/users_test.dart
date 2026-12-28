import 'dart:async';
import 'dart:convert';

import 'package:control_client/core/feedback.dart';
import 'package:control_client/core/theme/app_theme.dart';
import 'package:control_client/features/admin/application/users_controller.dart';
import 'package:control_client/features/admin/data/user_service.dart';
import 'package:control_client/features/account/data/account_service.dart';

import 'support/provider_harness.dart';

import 'package:control_client/features/admin/data/project_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';

RecordModel record(String id, [Map<String, dynamic> data = const {}]) =>
    RecordModel({...data, 'id': id});
http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status);
http.Response page(
  List<Map<String, dynamic>> items, {
  int number = 1,
  int total = 1,
}) => json({
  'page': number,
  'perPage': 20,
  'totalPages': total,
  'totalItems': items.length,
  'items': items,
});
Map<String, dynamic> get identity => {
  'id': 'other',
  'rol': 'role',
  'nombre_usuario': 'USER',
  'carnet_identidad': '123',
  'primer_nombre': 'A',
  'segundo_nombre': '',
  'primer_apellido': 'B',
  'segundo_apellido': 'C',
};
PocketBase pb(
  Future<http.Response> Function(http.Request) handler, {
  bool actorAdmin = false,
}) {
  final client = PocketBase(
    'http://example.test',
    httpClientFactory: () => MockClient((request) {
      if (actorAdmin && request.url.path.endsWith('/usuario/records/self')) {
        return Future.value(json({'id': 'self', 'rol': 'admin-role'}));
      }
      if (actorAdmin && request.url.path.endsWith('/rol/records/admin-role')) {
        return Future.value(
          json({'id': 'admin-role', 'nombre_rol': 'ADMINISTRADOR'}),
        );
      }
      return handler(request);
    }),
  );
  client.authStore.save('token', record('self'));
  return client;
}

UsersController editor() {
  final c = createUsersController(
    UserService(PocketBase('http://example.test')),
  );
  c.selected = User.fromRecord(record('u', {'rol': 'principal'}));
  c.roles = [
    Role.fromRecord(record('principal', {
      'nombre_rol': 'LAPTOP',
      'permisos': ['a', 'b'],
    })),
    Role.fromRecord(record('alternate', {
      'nombre_rol': 'SUPERVISOR',
      'permisos': ['c'],
    })),
  ];
  c.memberships = [
    Membership.fromRecord(record('m', {
      'proyecto': 'p',
      'rol': '',
      'permisos_adicionales': ['c'],
      'permisos_revocados': ['b', 'c'],
    })),
  ];
  c.selectMembership('p');
  return c;
}

void main() {
  test('ficha muestra rol de cada membresía, herencia y catálogo ausente', () {
    final state = UsersState(
      selected: User.fromRecord(record('u', {'rol': 'principal'})),
      roles: [
        Role.fromRecord(record('principal', {'nombre_rol': 'LAPTOP'})),
        Role.fromRecord(record('alternate', {'nombre_rol': 'SUPERVISOR'})),
      ],
    );
    expect(
      state.membershipRoleLabel(
        Membership.fromRecord(record('m1', {'proyecto': 'p1', 'rol': 'alternate'})),
      ),
      'SUPERVISOR',
    );
    expect(
      state.membershipRoleLabel(Membership.fromRecord(record('m2', {'proyecto': 'p2', 'rol': ''}))),
      'LAPTOP (heredado)',
    );
    expect(
      state.membershipRoleLabel(
        Membership.fromRecord(record('m3', {'proyecto': 'p3', 'rol': 'missing'})),
      ),
      'No disponible',
    );
    expect(
      state
          .copyWith(roles: <Role>[])
          .membershipRoleLabel(Membership.fromRecord(record('m2', {'rol': ''}))),
      'No disponible (heredado)',
    );
  });

  test(
    'assignment selects an existing membership discovered by preflight',
    () async {
      var writes = 0;
      final c = createUsersController(
        UserService(
          pb((r) async {
            if (r.method != 'GET') writes++;
            return page([
              {
                'id': 'existing',
                'usuario': 'other',
                'proyecto': 'p',
                'rol': 'alternate',
                'permisos_adicionales': ['a'],
                'permisos_revocados': ['b'],
              },
            ]);
          }),
        ),
      );
      c.selected = User.fromRecord(record('other', identity));
      c.draft = {'primer_nombre': 'Borrador'};
      c.roles = [
        Role.fromRecord(record('role', {'nombre_rol': 'LAPTOP'})),
        Role.fromRecord(record('alternate', {'nombre_rol': 'SUPERVISOR'})),
      ];
      c.catalogsReady = true;
      await c.assignMembership('p');
      expect(writes, 0);
      expect(c.selected!.id, 'other');
      expect(c.membership!.id, 'existing');
      expect(c.role, 'alternate');
      expect(c.grants, {'a'});
      expect(c.denials, {'b'});
      expect(c.draft['primer_nombre'], 'Borrador');
      expect(noticeFor(c)?.text, contains('ya existía'));
      expect(c.feedback[UsersSurface.membership], isNull);
      disposeController(c);
    },
  );

  test('access revoked during membership preflight prevents create', () async {
    var allowed = true;
    var writes = 0;
    final service = UserService(
      pb((r) async {
        if (r.method != 'GET') writes++;
        allowed = false;
        return page([]);
      }),
      canWrite: () => allowed,
    );
    await expectLater(
      service.assignMembership(userId: 'other', projectId: 'p', role: ''),
      throwsA(isA<ForbiddenError>()),
    );
    expect(writes, 0);
  });

  for (final role in ['', 'alternate']) {
    test(
      'assign existing global account with role "$role" and empty overrides only',
      () async {
        final requests = <http.Request>[];
        final service = UserService(
          pb((r) async {
            requests.add(r);
            if (r.method == 'POST') {
              return json({'id': 'new', ...jsonDecode(r.body)});
            }
            if (r.url.path.contains('/rol/')) {
              return json({'id': role, 'nombre_rol': 'LAPTOP'});
            }
            return page([]);
          }),
        );
        final (membership, created) = await service.assignMembership(
          userId: 'other',
          projectId: 'p',
          role: role,
        );
        expect(created, true);
        expect(membership.id, 'new');
        expect(
          jsonDecode(requests.singleWhere((r) => r.method == 'POST').body),
          {
            'usuario': 'other',
            'proyecto': 'p',
            'rol': role,
            'permisos_adicionales': [],
            'permisos_revocados': [],
            'disponible': true,
          },
        );
        expect(requests.where((r) => r.method == 'PATCH'), isEmpty);
      },
    );
  }

  test('assignment reuses membership without moving relations or changing overrides', () async {
    var writes = 0;
    final service = UserService(
      pb((r) async {
        if (r.method != 'GET') writes++;
        return page([
          {
            'id': 'existing',
            'usuario': 'other',
            'proyecto': 'p',
            'rol': 'kept',
            'permisos_revocados': ['a'],
          },
        ]);
      }),
    );
    final (membership, created) = await service.assignMembership(
      userId: 'other',
      projectId: 'p',
      role: 'different',
    );
    expect(created, false);
    expect(membership.id, 'existing');
    expect(membership.roleId, 'kept');
    expect(membership.denials, {'a'});
    expect(writes, 0);
  });

  test(
    'ambiguous memberships and ADMINISTRADOR alternative never create',
    () async {
      for (final duplicate in [true, false]) {
        var writes = 0;
        final service = UserService(
          pb((r) async {
            if (r.method != 'GET') writes++;
            if (r.url.path.contains('/rol/')) {
              return json({'id': 'admin', 'nombre_rol': 'ADMINISTRADOR'});
            }
            return page(
              duplicate
                  ? [
                      {'id': 'one', 'proyecto': 'p'},
                      {'id': 'two', 'proyecto': 'p'},
                    ]
                  : [],
            );
          }),
        );
        await expectLater(
          service.assignMembership(
            userId: 'other',
            projectId: 'p',
            role: 'admin',
          ),
          throwsA(duplicate ? isA<StaleError>() : isA<ValidationError>()),
        );
        expect(writes, 0);
      }
    },
  );

  test('assignment API rejection keeps selection, role and identity draft without retries', () async {
    var writes = 0;
    final c = createUsersController(
      UserService(
        pb((r) async {
          if (r.method == 'POST') {
            writes++;
            return json({'message': 'required fields'}, 400);
          }
          return page([]);
        }),
      ),
    );
    c.selected = User.fromRecord(record('other', identity));
    c.draft = {'primer_nombre': 'Borrador'};
    c.roles = [
      Role.fromRecord(record('role', {'nombre_rol': 'LAPTOP'})),
    ];
    c.catalogsReady = true;
    await c.assignMembership('p');
    expect(writes, 1);
    expect(c.selected!.id, 'other');
    expect(c.draft['primer_nombre'], 'Borrador');
    expect(c.role, '');
    expect(c.membership, isNull);
    expect(c.feedback[UsersSurface.membership]?.kind, FeedbackKind.error);
    expect(
      c.feedback[UsersSurface.membership]?.text,
      startsWith('No se guardó el cambio.'),
    );
    disposeController(c);
  });

  testWidgets('without a preselected project directory requests a selection', (
    tester,
  ) async {
    final service = UserService(
      pb((r) async {
        if (r.url.path.contains('/usuario/')) {
          expect(r.url.queryParameters['filter'] ?? '', '');
          return page([identity]);
        }
        return page([]);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: usersPage(service: service),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('users-table')), findsOneWidget);
    expect(find.byKey(const Key('directory-project')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'sibling navigation has empty common title and retains project draft',
    (tester) async {
      final userQueries = <String?>[];
      final client = pb((r) async {
        if (r.url.path.contains('/usuario/')) {
          userQueries.add(r.url.queryParameters['filter']);
          return page([identity]);
        }
        if (r.url.path.contains('/proyecto/')) {
          return page([
            {'id': 'p', 'nombre_proyecto': 'Proyecto'},
          ]);
        }
        if (r.url.path.contains('/rol/')) {
          return page([
            {'id': 'role', 'nombre_rol': 'LAPTOP'},
          ]);
        }
        return page([]);
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme,
          home: adminPage(service: ProjectService(client), onLogout: () {}),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<AppBar>(find.byType(AppBar)).title, isNull);
      expect(find.text('Panel administrador'), findsNothing);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nombre del proyecto'),
        'Proyecto borrador',
      );
      await tester.tap(find.byTooltip('Navegación'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(Drawer),
          matching: find.text('Proyectos'),
        ),
        findsOneWidget,
      );
      await tester.tap(
        find.descendant(
          of: find.byType(Drawer),
          matching: find.text('Usuarios'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.text('Usuarios'), findsOneWidget);
      expect(find.byKey(const Key('directory-project')), findsOneWidget);
      expect(userQueries, isNotEmpty);
      expect(userQueries.every((filter) => (filter ?? '').isEmpty), true);
      await tester.tap(find.byTooltip('Navegación'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(Drawer),
          matching: find.text('Proyectos'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Proyecto borrador'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  test(
    'late detail response and response after dispose do not replace selection',
    () async {
      final first = Completer<http.Response>();
      final last = Completer<http.Response>();
      final c = createUsersController(
        UserService(
          pb((r) async {
            if (r.url.path.contains('/proyecto_usuario/')) return page([]);
            if (r.url.path.endsWith('/first')) return first.future;
            if (r.url.path.endsWith('/last')) return last.future;
            return json({'id': 'second', 'primer_nombre': 'Segundo'});
          }),
        ),
      );
      final old = c.select(User.fromRecord(record('first')));
      await c.select(User.fromRecord(record('second')));
      first.complete(json({'id': 'first'}));
      await old;
      expect(c.selected!.id, 'second');
      final pending = c.select(User.fromRecord(record('last')));
      disposeController(c);
      last.complete(json({'id': 'last'}));
      await pending;
      expect(c.selected, isNull);
    },
  );

  test('empty optional overrides inherit, denial wins over grant and role', () {
    expect(effectivePermissions({'a'}, {}, {}), {'a'});
    expect(effectivePermissions({'a'}, {'b', 'a'}, {'a', 'b'}), isEmpty);
    final c = editor();
    expect(c.inherited, {'a', 'b'});
    expect(c.effective, {'a'});
    c.setOverride('b', PermissionOverride.allow);
    expect(c.grants, {'b', 'c'});
    expect(c.denials, {'c'});
    expect(c.effective, {'a', 'b'});
    c.setOverride('a', PermissionOverride.deny);
    expect(c.effective, {'b'});
    c.setOverride('c', PermissionOverride.inherit);
    expect(c.grants, {'b'});
    expect(c.denials, {'a'});
    c.setOverride('c', PermissionOverride.allow);
    expect(c.grants, {'b', 'c'});
    c.changeRole('alternate');
    expect(c.grants, {'b', 'c'});
    expect(c.denials, {'a'});
    expect(c.inherited, {'c'});
    c.restore();
    expect(c.grants, isEmpty);
    expect(c.denials, isEmpty);
    expect(c.effective, {'c'});
    c.changeRole('');
    expect(c.inherited, {'a', 'b'});
    c.selectMembership('missing');
    expect(c.membership, isNull);
    disposeController(c);
  });

  test('explicit allow of inherited permission survives role change and membership PATCH', () async {
    Map<String, dynamic>? body;
    final c = createUsersController(
      UserService(
        pb((r) async {
          if (r.method == 'PATCH') {
            body = jsonDecode(r.body);
            return json({'id': 'm', ...body!});
          }
          return json({
            'id': 'alternate',
            'nombre_rol': 'LAPTOP',
            'permisos': [],
          });
        }),
      ),
    );
    c.selected = User.fromRecord(record('other', {'rol': 'principal'}));
    c.roles = [
      Role.fromRecord(record('principal', {
        'nombre_rol': 'SUPERVISOR',
        'permisos': ['a'],
      })),
      Role.fromRecord(record('alternate', {'nombre_rol': 'LAPTOP', 'permisos': []})),
    ];
    c.catalogsReady = true;
    c.memberships = [
      Membership.fromRecord(record('m', {'proyecto': 'p', 'rol': ''})),
    ];
    c.selectMembership('p');
    expect(c.inherited, {'a'});
    c.setOverride('a', PermissionOverride.allow);
    expect(c.grants, {'a'});
    c.changeRole('alternate');
    expect(c.inherited, isEmpty);
    expect(c.effective, {'a'});
    await c.saveMembership();
    expect(body, {
      'permisos_adicionales': ['a'],
      'permisos_revocados': [],
      'rol': 'alternate',
    });
    c.restore();
    expect(c.grants, isEmpty);
    expect(c.denials, isEmpty);
    disposeController(c);
  });

  test(
    'identity PATCH contains only changed name, never CI, role or username',
    () async {
      final requests = <http.Request>[];
      final service = UserService(
        pb((r) async {
          requests.add(r);
          if (r.url.path.contains('/rol/')) {
            return json({'id': 'role', 'nombre_rol': 'LAPTOP'});
          }
          return json(identity);
        }, actorAdmin: true),
      );
      await service.saveIdentity(User.fromRecord(record('other', identity)), {
        for (final f in identityFields)
          f: f == 'primer_nombre' ? ' Nuevo ' : identity[f],
      });
      final patch = requests.singleWhere((r) => r.method == 'PATCH');
      expect(jsonDecode(patch.body), {'primer_nombre': 'Nuevo'});
    },
  );

  test('account identity updates only the current user and refreshes authStore', () async {
    var patches = 0;
    final client = pb((r) async {
      if (r.method == 'PATCH') {
        patches++;
        return json({...identity, 'id': 'self', 'primer_nombre': 'Nuevo'});
      }
      return json({...identity, 'id': 'self'});
    });
    final token =
        'e30.${base64Url.encode(utf8.encode(jsonEncode({'exp': 4102444800, 'type': 'auth', 'id': 'self'}))).replaceAll('=', '')}.test';
    client.authStore.save(token, record('self'));
    final saved = await AccountService(client).saveIdentity(
      User.fromRecord(record('self', identity)),
      {'primer_nombre': 'Nuevo'},
    );
    expect(saved.firstName, 'Nuevo');
    expect(client.authStore.record?.getStringValue('primer_nombre'), 'Nuevo');
    expect(patches, 1);
  });

  test('admin identity protects other administrators and role read failure', () async {
    for (final mode in ['admin', 'error']) {
      var patches = 0;
      final service = UserService(
        pb((r) async {
          if (r.method == 'PATCH') patches++;
          if (r.url.path.contains('/rol/')) {
            return json({
              'id': 'role',
              'nombre_rol': 'ADMINISTRADOR',
            }, mode == 'error' ? 403 : 200);
          }
          return json({...identity, 'id': 'other'});
        }, actorAdmin: true),
      );
      final operation = service.saveIdentity(
        User.fromRecord(record('other', identity)),
        {for (final f in identityFields) f: identity[f]},
      );
      await expectLater(operation, throwsA(anything));
      expect(patches, 0);
    }
  });

  test(
    'one membership PATCH sends both arrays, optional role only if changed',
    () async {
      final bodies = <Map<String, dynamic>>[];
      final service = UserService(
        pb((r) async {
          if (r.url.path.contains('/rol/')) {
            return json({'id': 'alternate', 'nombre_rol': 'LAPTOP'});
          }
          bodies.add(jsonDecode(r.body));
          return json({'id': 'm', ...bodies.last});
        }),
      );
      final m = Membership.fromRecord(record('m', {'rol': 'alternate'}));
      await service.saveMembership(
        membership: m,
        role: 'alternate',
        grants: {'x'},
        denials: {'y'},
      );
      await service.saveMembership(
        membership: m,
        role: '',
        grants: {},
        denials: {},
      );
      expect(bodies, [
        {
          'permisos_adicionales': ['x'],
          'permisos_revocados': ['y'],
        },
        {'permisos_adicionales': [], 'permisos_revocados': [], 'rol': ''},
      ]);
    },
  );

  test('membership cannot grant administrator', () async {
    var writes = 0;
    final service = UserService(
      pb((r) async {
        if (r.method == 'PATCH') writes++;
        return json({'id': 'admin', 'nombre_rol': 'ADMINISTRADOR'});
      }),
    );
    await expectLater(
      service.saveMembership(
        membership: Membership.fromRecord(record('m')),
        role: 'admin',
        grants: {},
        denials: {},
      ),
      throwsA(isA<ValidationError>()),
    );
    expect(writes, 0);
  });

  test(
    'listAll requests the whole list once, without page or filter',
    () async {
      final requests = <http.Request>[];
      final service = UserService(
        pb((r) async {
          requests.add(r);
          return page([
            identity,
            {...identity, 'id': 'other2'},
          ]);
        }),
      );
      final users = await service.listAll();
      expect(users.map((u) => u.id), ['other', 'other2']);
      final query = requests.single.url.queryParameters;
      expect(query.containsKey('page'), true);
      expect(query.containsKey('filter'), false);
      expect(query['sort'], 'nombre_usuario,id');
    },
  );

  test('late list response cannot replace a newer load', () async {
    var calls = 0;
    final slow = Completer<http.Response>();
    final c = createUsersController(
      UserService(
        pb((r) async {
          if (++calls == 1) return slow.future;
          return page([
            {'id': 'new'},
          ]);
        }),
      ),
    );
    final old = c.load();
    await c.load();
    slow.complete(
      page([
        {'id': 'old'},
      ]),
    );
    await old;
    expect(c.users.single.id, 'new');
    disposeController(c);
  });

  test(
    'server field errors keep draft and global save failure message',
    () async {
      final c = createUsersController(
        UserService(
          pb((r) async {
            if (r.method == 'PATCH') {
              return json({
                'data': {
                  'primer_nombre': {'code': 'validation'},
                },
              }, 400);
            }
            if (r.url.path.contains('/rol/')) {
              return json({'id': 'role', 'nombre_rol': 'LAPTOP'});
            }
            return json(identity);
          }, actorAdmin: true),
        ),
      );
      c.selected = User.fromRecord(record('other', identity));
      c.editable = true;
      c.draft = {for (final f in identityFields) f: identity[f]};
      c.editIdentity('primer_nombre', 'Borrador');
      await c.saveIdentity();
      expect(c.draft['primer_nombre'], 'Borrador');
      expect(c.fieldErrors, contains('primer_nombre'));
      expect(c.feedback[UsersSurface.account]?.kind, FeedbackKind.error);
      expect(
        c.feedback[UsersSurface.account]?.text,
        startsWith('No se guardó el cambio.'),
      );
      disposeController(c);
    },
  );

  test(
    'unknown access prevents a write after asynchronous role check',
    () async {
      var allowed = true, patches = 0;
      final service = UserService(
        pb((r) async {
          if (r.url.path.contains('/rol/')) {
            allowed = false;
            return json({'id': 'role', 'nombre_rol': 'LAPTOP'});
          }
          if (r.method == 'PATCH') patches++;
          return json(identity);
        }),
        canWrite: () => allowed,
      );
      await expectLater(
        service.saveIdentity(User.fromRecord(record('other', identity)), {
          for (final f in identityFields)
            f: f == 'primer_nombre' ? 'New' : identity[f],
        }),
        throwsA(isA<ForbiddenError>()),
      );
      expect(patches, 0);
    },
  );

  test('search resets group and sends filtered page to server', () async {
    final queries = <String>[];
    final c = createUsersController(
      UserService(
        pb((r) async {
          if (r.url.path.endsWith('/usuario/records') &&
              r.url.queryParameters['perPage'] == '50') {
            queries.add(r.url.queryParameters['filter'] ?? '');
            if (queries.last.contains('nothing-matches')) return page([]);
          }
          if (r.url.path.contains('/proyecto_usuario/')) {
            return page(
              List.generate(
                120,
                (i) => {'id': 'm$i', 'usuario': 'u$i', 'proyecto': 'p'},
              ),
            );
          }
          return page(List.generate(120, (i) => {'id': 'u$i'}));
        }),
      ),
    );
    c.projects = [Project.fromRecord(record('p'))];
    c.filterProject('p');
    c.memberships = [];
    await c.load();
    expect(queries, isNotEmpty);
    expect(c.groupCount, 3);
    await c.showGroup(2);
    expect(c.group, 2);
    c.query('nothing-matches');
    await Future<void>.delayed(
      searchDebounce + const Duration(milliseconds: 50),
    );
    expect(queries.last, contains('nothing-matches'));
    expect(c.group, 0);
    expect(c.groupCount, 0);
    disposeController(c);
  });

  testWidgets(
    'user detail readonly CI and username, identity confirmation retains draft on cancel',
    (tester) async {
      var assignments = 0;
      Map<String, dynamic>? createdMembership;
      final service = UserService(
        pb((r) async {
          if (r.method == 'POST') {
            assignments++;
            expect(jsonDecode(r.body), {
              'usuario': 'other',
              'proyecto': 'p',
              'rol': '',
              'permisos_adicionales': [],
              'permisos_revocados': [],
              'disponible': true,
            });
            createdMembership = {'id': 'new-membership', ...jsonDecode(r.body)};
            return json(createdMembership!);
          }
          if (r.url.path.contains('/proyecto_usuario/')) {
            return page([
              {'id': 'existing-q', 'usuario': 'other', 'proyecto': 'q'},
              if (createdMembership != null) createdMembership!,
            ]);
          }
          if (r.url.path.contains('/proyecto/')) {
            return page([
              {'id': 'p', 'nombre_proyecto': 'Proyecto'},
              {
                'id': 'q',
                'nombre_proyecto': 'Proyecto Q',
              },
            ]);
          }
          if (r.url.path.contains('/permiso/')) {
            return page([
              {'id': 'a', 'nombre_permiso': 'Nombre real'},
            ]);
          }
          if (r.url.path.endsWith('/rol/records')) {
            return page([
              {'id': 'role', 'nombre_rol': 'LAPTOP'},
            ]);
          }
          if (r.url.path.contains('/rol/')) {
            return json({'id': 'role', 'nombre_rol': 'LAPTOP'});
          }
          if (r.url.path.endsWith('/usuario/records')) return page([identity]);
          return json(identity);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme,
          home: usersPage(service: service),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('account-other')));
      await tester.tap(find.byKey(const ValueKey('account-other')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('user-account-page')), findsOneWidget);
      expect(find.text('CI: 123'), findsNothing);
      expect(
        tester
            .widget<TextFormField>(find.widgetWithText(TextFormField, 'CI'))
            .initialValue,
        '123',
      );
      expect(
        tester
            .widget<TextFormField>(
              find.widgetWithText(TextFormField, 'Nombre de usuario'),
            )
            .initialValue,
        'USER',
      );
      final field = find.widgetWithText(TextFormField, 'Primer nombre');
      await tester.ensureVisible(field);
      await tester.enterText(field, 'Borrador');
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nombre de usuario'),
        'NUEVO',
      );
      await tester.pump();
      final save = find.byKey(const Key('save-identity'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('tendrá que iniciar sesión como «NUEVO».'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(FilledButton, 'Cambiar nombre de usuario'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Cancelar'))
            .style,
        ActionStyles.cancel,
      );
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(find.text('Borrador'), findsOneWidget);
      await tester.tap(find.byKey(const Key('account-section-projects')));
      await tester.pumpAndSettle();
      final dropdown = find.widgetWithText(
        DropdownButtonFormField<String>,
        'Proyecto',
      );
      await tester.ensureVisible(dropdown);
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Proyecto').last);
      await tester.pumpAndSettle();
      expect(
        find.text('Esta persona no está asignada a este proyecto.'),
        findsOneWidget,
      );
      final assign = find.text('Asignar a este proyecto');
      await tester.ensureVisible(assign);
      await tester.tap(assign);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('a Proyecto?'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(assignments, 0);
      await tester.tap(assign);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirmar'));
      await tester.pumpAndSettle();
      expect(assignments, 1);
      expect(lastNotice(tester)?.text, 'Usuario asignado al proyecto.');
      await tester.tap(find.byKey(const Key('account-section-data')));
      await tester.pumpAndSettle();
      expect(find.text('Borrador'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
