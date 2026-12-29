import 'dart:convert';

import 'package:control_client/core/app_platform.dart';
import 'package:control_client/core/feedback.dart';
import 'package:control_client/features/admin/application/users_controller.dart';
import 'package:control_client/features/admin/data/user_service.dart';
import 'package:control_client/features/account/data/account_service.dart';
import 'package:control_client/features/access/data/access_service.dart';
import 'package:control_client/features/auth/data/auth_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';

import 'support/provider_harness.dart';
import 'support/access_fake.dart';

http.Response json(Object data, [int code = 200]) =>
    http.Response(jsonEncode(data), code);
final token =
    'e30.${base64Url.encode(utf8.encode(jsonEncode({'exp': 4102444800, 'type': 'auth', 'id': 'self'}))).replaceAll('=', '')}.test';

http.Response list(List<Object> items) => json({
  'items': items,
  'page': 1,
  'perPage': 500,
  'totalItems': items.length,
  'totalPages': 1,
});

void main() {
  test('fake SSE reread blocks alternate admin permissions until valid membership returns', () async {
    var alternateAdmin = false;
    final pb = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((r) async {
        final path = r.url.path;
        if (path.endsWith('/usuario/records/self')) {
          return json({'id': 'self', 'rol': 'principal'});
        }
        if (path.endsWith('/rol/records/principal')) {
          return json({'id': 'principal', 'nombre_rol': 'LAPTOP'});
        }
        if (path.endsWith('/rol/records/alternate')) {
          return json({
            'id': 'alternate',
            'nombre_rol': alternateAdmin ? 'ADMINISTRADOR' : 'SUPERVISOR',
            'permisos': ['privileged'],
          });
        }
        if (path.endsWith('/usuario_roles_permisos/records')) {
          return list([
            accessRow(
              project: 'p1',
              membership: 'alternate',
              roleName: alternateAdmin ? 'ADMINISTRADOR' : 'SUPERVISOR',
              permissions: ['privileged'],
            ),
          ]);
        }
        if (path.endsWith('/permiso/records')) return list([]);
        throw StateError(path);
      }),
    );
    pb.authStore.save(token, RecordModel({'id': 'self', 'rol': 'principal'}));
    final fake = FakeAccessService(pb);
    final c = createAccessController(fake);
    await c.start();
    expect(c.known, true);
    expect(c.snapshot!.permissions, {'privileged'});
    alternateAdmin = true;
    fake.callbacks['proyecto_usuario/*']!();
    for (var i = 0; i < 30; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(c.known, false);
    expect(c.allows(AppPlatform.windowsDesktop, true), false);
    alternateAdmin = false;
    await c.resync();
    expect(c.known, true);
    disposeController(c);
  });

  test('membership scopes permissions; zero BASE is distinct from missing count', () async {
    for (final mode in [
      'p2',
      'zero',
      'noBase',
      'missingCount',
      'denied',
      'duplicate',
      'member',
    ]) {
      final pb = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((r) async {
          final path = r.url.path;
          if (path.endsWith('/usuario/records/self')) {
            return json({
              'id': 'self',
              'rol': 'principal',
              'nombre_usuario': 'SELF',
            });
          }
          if (path.endsWith('/rol/records/principal')) {
            return json({
              'id': 'principal',
              'nombre_rol': 'LAPTOP',
              'permisos': ['protected'],
            });
          }
          if (path.endsWith('/rol/records/alternate')) {
            return json({
              'id': 'alternate',
              'nombre_rol': 'SUPERVISOR',
              'permisos': ['alternative'],
            });
          }
          if (path.endsWith('/usuario_roles_permisos/records')) {
            if (mode == 'denied') return json({'message': 'denied'}, 403);
            if (mode == 'zero') return list([]);
            if (mode == 'p2') {
              return list([accessRow(project: 'p2', permissions: ['protected'])]);
            }
            final row = accessRow(
              project: 'p1',
              membership: 'alternate',
              roleName: 'SUPERVISOR',
              permissions: ['alternative'],
              count: mode == 'noBase' ? 0 : 1,
            );
            row['permisos_adicionales'] = ['grant'];
            if (mode == 'missingCount') row.remove('cantidad_butacas');
            return list([
              row,
              if (mode == 'duplicate') {...row, 'id': 'm2'},
            ]);
          }
          if (path.endsWith('/permiso/records')) {
            return json({
              'items': [],
              'page': 1,
              'perPage': 500,
              'totalItems': 0,
              'totalPages': 0,
            });
          }
          throw StateError(path);
        }),
      );
      pb.authStore.save(token, RecordModel({'id': 'self', 'rol': 'principal'}));
      final auth = AuthService(pb);
      if (mode == 'denied' || mode == 'duplicate') {
        expect(await auth.resolveProjectRole(), (null, 'LAPTOP'));
        await expectLater(AccessService(pb).read(), throwsA(anything));
      } else {
        final (project, role) = await auth.resolveProjectRole();
        expect(project, isNull);
        expect(role, 'LAPTOP');
        final service = AccessService(pb);
        if (mode == 'missingCount') {
          await expectLater(
            service.read(selectedProjectId: 'p1'),
            throwsStateError,
          );
          continue;
        }
        final access = await service.read(
          selectedProjectId:
              mode == 'member' || mode == 'noBase'
              ? 'p1'
              : mode == 'p2'
              ? 'p2'
              : null,
        );
        expect(access.accountOnly, mode == 'zero');
        expect(access.projectHasBase, mode == 'member' || mode == 'p2');
        expect(
          access.project?.id,
          mode == 'member' || mode == 'noBase'
              ? 'p1'
              : mode == 'p2'
              ? 'p2'
              : null,
        );
        expect(
          access.permissions,
          mode == 'member' || mode == 'noBase'
              ? {'alternative', 'grant'}
              : mode == 'p2'
              ? {'protected'}
              : <String>{},
        );
        expect(
          access.assignedProjects.map((p) => p.id),
          mode == 'p2'
              ? ['p2']
              : mode == 'member' || mode == 'noBase'
              ? ['p1']
              : <String>[],
        );
        expect(
          service.topics(access)['proyecto_usuario/*'],
          contains('usuario = "self"'),
        );
      }
    }
  });

  test('identity self patch never changes password; other requires admin and cannot elevate', () async {
    final requests = <http.Request>[];
    final client = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((r) async {
        requests.add(r);
        if (r.url.path.endsWith('/usuario/records/self') && r.method == 'GET') {
          return json({
            'id': 'self',
            'rol': 'regular',
            'primer_nombre': 'A',
            'primer_apellido': 'B',
            'segundo_apellido': 'C',
            'carnet_identidad': '123',
            'nombre_usuario': 'OLD',
          });
        }
        if (r.url.path.endsWith('/rol/records/regular')) {
          return json({'id': 'regular', 'nombre_rol': 'LAPTOP'});
        }
        if (r.url.path.endsWith('/usuario/records/other')) {
          return json({
            'id': 'other',
            'rol': 'regular',
            'primer_nombre': 'A',
            'primer_apellido': 'B',
            'segundo_apellido': 'C',
            'carnet_identidad': '123',
            'nombre_usuario': 'OLD',
          });
        }
        return json({
          'id': 'self',
          'rol': 'regular',
          'primer_nombre': 'A',
          'primer_apellido': 'B',
          'segundo_apellido': 'C',
          'carnet_identidad': '456',
          'nombre_usuario': 'NEW',
        });
      }),
    );
    client.authStore.save(token, RecordModel({'id': 'self', 'rol': 'regular'}));
    final service = AccountService(client);
    await service.saveIdentity(
      User.fromRecord(RecordModel({
        'id': 'self',
        'rol': 'regular',
        'primer_nombre': 'A',
        'primer_apellido': 'B',
        'segundo_apellido': 'C',
        'carnet_identidad': '123',
        'nombre_usuario': 'OLD',
      })),
      {'carnet_identidad': '456', 'nombre_usuario': 'NEW'},
    );
    final patch = requests.singleWhere((r) => r.method == 'PATCH');
    expect(jsonDecode(patch.body), {
      'carnet_identidad': '456',
      'nombre_usuario': 'NEW',
    });
    expect(client.authStore.record?.getStringValue('nombre_usuario'), 'NEW');
    await expectLater(
      service.saveIdentity(
        User.fromRecord(RecordModel({
          'id': 'other',
          'rol': 'regular',
          'primer_nombre': 'A',
          'primer_apellido': 'B',
          'segundo_apellido': 'C',
          'carnet_identidad': '123',
          'nombre_usuario': 'OLD',
        })),
        {'nombre_usuario': 'NEW'},
      ),
      throwsA(isA<ForbiddenError>()),
    );
    expect(requests.where((r) => r.method == 'PATCH'), hasLength(1));
  });

  test('administrator edits other identity and non-admin role; admin role and collision rejected', () async {
    final requests = <http.Request>[];
    var collision = false;
    final pb = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((r) async {
        requests.add(r);
        if (r.url.path.endsWith('/usuario/records/self')) {
          return json({'id': 'self', 'rol': 'admin'});
        }
        if (r.url.path.endsWith('/usuario/records/other') &&
            r.method == 'GET') {
          return json({
            'id': 'other',
            'rol': 'regular',
            'primer_nombre': 'A',
            'primer_apellido': 'B',
            'segundo_apellido': 'C',
            'nombre_usuario': 'OLD',
            'carnet_identidad': '123',
          });
        }
        if (r.url.path.endsWith('/rol/records/admin')) {
          return json({'id': 'admin', 'nombre_rol': 'ADMINISTRADOR'});
        }
        if (r.url.path.endsWith('/rol/records/regular')) {
          return json({'id': 'regular', 'nombre_rol': 'LAPTOP'});
        }
        if (r.url.path.endsWith('/rol/records/alternate')) {
          return json({'id': 'alternate', 'nombre_rol': 'SUPERVISOR'});
        }
        if (r.method == 'PATCH') {
          return collision
              ? json({
                  'data': {
                    'nombre_usuario': {'code': 'validation_not_unique'},
                  },
                }, 400)
              : json({
                  'id': 'other',
                  'rol': 'alternate',
                  'primer_nombre': 'A',
                  'primer_apellido': 'B',
                  'segundo_apellido': 'C',
                  'nombre_usuario': 'NEW',
                  'carnet_identidad': '123',
                });
        }
        throw StateError(r.url.path);
      }),
    );
    pb.authStore.save(token, RecordModel({'id': 'self', 'rol': 'admin'}));
    final service = UserService(pb);
    final original = User.fromRecord(RecordModel({
      'id': 'other',
      'rol': 'regular',
      'primer_nombre': 'A',
      'primer_apellido': 'B',
      'segundo_apellido': 'C',
      'nombre_usuario': 'OLD',
      'carnet_identidad': '123',
    }));
    await expectLater(
      service.saveIdentity(original, {
        'nombre_usuario': 'NEW',
      }, principalRole: 'admin'),
      throwsA(isA<ValidationError>()),
    );
    expect(requests.where((r) => r.method == 'PATCH'), isEmpty);
    await service.saveIdentity(original, {
      'nombre_usuario': 'NEW',
    }, principalRole: 'alternate');
    expect(jsonDecode(requests.last.body), {
      'nombre_usuario': 'NEW',
      'rol': 'alternate',
    });
    collision = true;
    await expectLater(
      service.saveIdentity(original, {'nombre_usuario': 'NEW'}),
      throwsA(
        isA<ValidationError>().having(
          (e) => e.fields,
          'fields',
          {'nombre_usuario': 'validation_not_unique'},
        ),
      ),
    );
    expect(requests.where((r) => r.method == 'POST'), isEmpty);
  });

  test('unassign sends only one specific DELETE, duplicate and revoked guard send none', () async {
    for (final mode in [
      'ok',
      'duplicate',
      'revoked',
      'replaced',
      'missing',
      'denied',
      'moved',
    ]) {
      final requests = <http.Request>[];
      var allowed = true;
      final pb = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((r) async {
          requests.add(r);
          if (r.url.path.endsWith('/usuario/records/self')) {
            return json({'id': 'self', 'rol': 'admin'});
          }
          if (r.url.path.endsWith('/rol/records/admin')) {
            return json({'id': 'admin', 'nombre_rol': 'ADMINISTRADOR'});
          }
          if (r.url.path.endsWith('/proyecto_usuario/records')) {
            if (mode == 'revoked') allowed = false;
            return list([
              if (mode != 'missing')
                {
                  'id': mode == 'replaced' ? 'replacement' : 'specific',
                  'usuario': 'other',
                  'proyecto': 'p1',
                },
              if (mode == 'duplicate')
                {'id': 'duplicate', 'usuario': 'other', 'proyecto': 'p1'},
              {'id': 'different', 'usuario': 'other', 'proyecto': 'p2'},
            ]);
          }
          if (r.url.path.endsWith('/proyecto_usuario/records/specific')) {
            if (mode == 'denied') return json({'message': 'denied'}, 403);
            return json({
              'id': 'specific',
              'usuario': 'other',
              'proyecto': mode == 'moved' ? 'p2' : 'p1',
            });
          }
          return json({});
        }),
      );
      pb.authStore.save('token', RecordModel({'id': 'self', 'rol': 'admin'}));
      final service = UserService(pb, canWrite: () => allowed);
      final action = service.unassignMembership(
        membershipId: 'specific',
        userId: 'other',
        projectId: 'p1',
      );
      if (mode == 'ok') {
        await action;
      } else {
        await expectLater(
          action,
          mode == 'denied' || mode == 'revoked'
              ? throwsA(isA<ForbiddenError>())
              : throwsA(isA<StaleError>()),
        );
      }
      expect(
        requests.where((r) => r.method == 'DELETE').map((r) => r.url.path),
        mode == 'ok'
            ? ['/api/collections/proyecto_usuario/records/specific']
            : <String>[],
      );
      expect(requests.where((r) => r.method == 'POST'), isEmpty);
    }
  });

  test('ambiguous DELETE readback never retries; confirmed removal refreshes memberships', () async {
    for (final ambiguous in [true, false]) {
      final requests = <http.Request>[];
      var removed = false;
      final pb = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((r) async {
          requests.add(r);
          if (r.url.path.endsWith('/usuario/records/self')) {
            return json({'id': 'self', 'rol': 'admin'});
          }
          if (r.url.path.endsWith('/rol/records/admin')) {
            return json({'id': 'admin', 'nombre_rol': 'ADMINISTRADOR'});
          }
          if (r.method == 'DELETE') {
            if (ambiguous) return json({'message': 'unknown'}, 500);
            removed = true;
            return json({});
          }
          if (r.url.path.endsWith('/proyecto_usuario/records')) {
            return list([
              if (!removed)
                {'id': 'specific', 'usuario': 'other', 'proyecto': 'p1'},
              {'id': 'other-project', 'usuario': 'other', 'proyecto': 'p2'},
            ]);
          }
          if (r.url.path.endsWith('/proyecto_usuario/records/specific')) {
            return json({
              'id': 'specific',
              'usuario': 'other',
              'proyecto': 'p1',
            });
          }
          throw StateError(r.url.path);
        }),
      );
      pb.authStore.save(token, RecordModel({'id': 'self', 'rol': 'admin'}));
      final c = createUsersController(UserService(pb));
      c.selected = User.fromRecord(RecordModel({'id': 'other'}));
      c.membership = Membership.fromRecord(RecordModel({
        'id': 'specific',
        'usuario': 'other',
        'proyecto': 'p1',
      }));
      expect(await c.unassignMembership(), !ambiguous);
      expect(requests.where((r) => r.method == 'DELETE'), hasLength(1));
      expect(requests.where((r) => r.method == 'POST'), isEmpty);
      if (ambiguous) {
        expect(await c.unassignMembership(), false);
        expect(requests.where((r) => r.method == 'DELETE'), hasLength(1));
        expect(
          c.feedback[UsersSurface.membership]?.text,
          contains('sin verificar'),
        );
        expect(
          c.feedback[UsersSurface.membership]?.kind,
          FeedbackKind.uncertain,
        );
      } else {
        expect(c.membership, isNull);
        expect(c.memberships.single.projectId, 'p2');
        // The panel closes on success: floating notice only, no inline copy.
        expect(c.feedback[UsersSurface.membership], isNull);
        expect(noticeFor(c)?.text, contains('desasignado'));
      }
      disposeController(c);
    }
  });
}
