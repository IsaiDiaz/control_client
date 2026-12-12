import 'dart:convert';

import 'package:control_client/features/access/data/access_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';

import 'support/access_fake.dart';

void main() {
  for (final status in [403, 404, 500]) {
    test('unreadable project view fails access read ($status)', () async {
      final client = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((request) async {
          final path = request.url.path;
          Object body;
          var code = 200;
          if (path.endsWith('/usuario/records/self')) {
            body = {'id': 'self', 'rol': 'role'};
          } else if (path.endsWith('/rol/records/role')) {
            body = {'id': 'role', 'nombre_rol': 'LAPTOP'};
          } else if (path.endsWith('/usuario_roles_permisos/records')) {
            body = {'message': 'unavailable'};
            code = status;
          } else {
            throw StateError('Unexpected $path');
          }
          return http.Response(jsonEncode(body), code);
        }),
      );
      client.authStore.save('token', RecordModel({'id': 'self'}));
      await expectLater(
        AccessService(client).read(),
        throwsA(isA<ClientException>()),
      );
    });
  }

  for (final (field, value) in <(String, Object?)>[
    ('cantidad_butacas', null),
    ('cantidad_butacas', -1),
    ('cantidad_butacas', '1'),
    ('cantidad_butacas', 0.5),
    ('permisos_rol', [1]),
    ('permisos_adicionales', {}),
    ('permisos_revocados', null),
    ('permisos_revocados', ['protected', false]),
    ('permisos_revocados', 'null'),
    ('permisos_revocados', [' protected']),
    ('rol_efectivo', 'other'),
    ('membresia', [1]),
  ]) {
    test('rejects invalid or missing $field ($value)', () async {
      final row = accessRow(permissions: ['protected']);
      if (value == null) {
        row.remove(field);
      } else {
        row[field] = value;
      }
      final client = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((request) async {
          final path = request.url.path;
          final Object data;
          if (path.endsWith('/usuario/records/self')) {
            data = {'id': 'self', 'rol': 'principal'};
          } else if (path.endsWith('/rol/records/principal')) {
            data = {
              'id': 'principal',
              'nombre_rol': 'LAPTOP',
              'permisos': ['protected'],
            };
          } else {
            expect(path, endsWith('/usuario_roles_permisos/records'));
            data = {
              'items': [row],
              'page': 1,
              'perPage': 500,
              'totalItems': 1,
              'totalPages': 1,
            };
          }
          return http.Response(jsonEncode(data), 200);
        }),
      );
      client.authStore.save('token', RecordModel({'id': 'self'}));
      await expectLater(
        AccessService(client).read(selectedProjectId: 'p'),
        throwsStateError,
      );
    });
  }
}
