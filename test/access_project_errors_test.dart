import 'dart:convert';

import 'package:control_client/features/auth/data/access_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';

void main() {
  for (final status in [403, 404, 500]) {
    test('unreadable assigned project fails access read ($status)', () async {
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
          } else if (path.endsWith('/proyecto/records/p')) {
            body = {'message': 'unavailable'};
            code = status;
          } else {
            final memberships = path.contains('/proyecto_usuario/');
            final items = memberships
                ? [
                    {'id': 'm', 'usuario': 'self', 'proyecto': 'p'},
                  ]
                : <Map<String, String>>[];
            body = {
              'page': 1,
              'perPage': 500,
              'totalItems': items.length,
              'totalPages': 1,
              'items': items,
            };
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
}
