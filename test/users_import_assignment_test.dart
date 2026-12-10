import 'dart:convert';

import 'package:control_client/features/admin/data/user_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';

void main() {
  test('preflight, sequential create, rejection and final re-read', () async {
    final requests = <http.Request>[];
    final created = <String>{};
    var reads = 0;
    final client = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((request) async {
        requests.add(request);
        if (request.method == 'GET' &&
            request.url.path.endsWith('/proyecto_usuario/records')) {
          reads++;
          return _list([
            {'id': 'm-u0', 'usuario': 'u0', 'proyecto': 'p'},
            for (final id in created)
              {'id': 'm-$id', 'usuario': id, 'proyecto': 'p'},
          ]);
        }
        if (request.method == 'POST' &&
            request.url.path.endsWith('/proyecto_usuario/records')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          if (body['usuario'] == 'u2') {
            return http.Response(
              jsonEncode({'status': 400, 'message': 'validation'}),
              400,
            );
          }
          created.add(body['usuario'] as String);
          return http.Response(
            jsonEncode({'id': 'm-${body['usuario']}', ...body}),
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );

    final outcome = await UserService(
      client,
    ).assignUsersToProject(projectId: 'p', userIds: {'u3', 'u1', 'u0', 'u2'});

    expect(outcome.assigned, ['u0', 'u1', 'u3']);
    expect(outcome.failed, ['u2']);
    expect(reads, 2);
    final posts = requests.where((r) => r.method == 'POST').toList();
    expect(posts.map((r) => (jsonDecode(r.body) as Map)['usuario']), [
      'u1',
      'u2',
      'u3',
    ]);
    for (final request in posts) {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body, {
        'usuario': body['usuario'],
        'proyecto': 'p',
        'rol': '',
        'permisos_adicionales': [],
        'permisos_revocados': [],
        'habilitado': true,
        'incluido': true,
        'disponible': true,
      });
    }
  });

  for (final readFails in [false, true]) {
    test('lost POST response remains uncertain when reread ${readFails ? "fails" : "is empty"}', () async {
      var reads = 0;
      var posts = 0;
      final client = PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((request) async {
          if (request.method == 'GET') {
            reads++;
            if (reads > 1 && readFails) return http.Response('{}', 500);
            return _list([]);
          }
          posts++;
          throw http.ClientException('response lost');
        }),
      );
      final result = await UserService(client).assignUsersToProject(
        projectId: 'p', userIds: {'u1'},
      );
      expect(result.assigned, isEmpty);
      expect(result.failed, isEmpty);
      expect(result.uncertain, ['u1']);
      expect(posts, 1);
    });
  }

  test('duplicate existing relationships are ambiguous and never posted', () async {
    var posts = 0;
    final client = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((request) async {
        if (request.method == 'POST') posts++;
        return _list([
          {'id': 'm1', 'usuario': 'u1', 'proyecto': 'p'},
          {'id': 'm2', 'usuario': 'u1', 'proyecto': 'p'},
        ]);
      }),
    );
    final result = await UserService(client).assignUsersToProject(
      projectId: 'p', userIds: {'u1'},
    );
    expect(result.assigned, isEmpty);
    expect(result.failed, isEmpty);
    expect(result.uncertain, ['u1']);
    expect(posts, 0);
  });
}

http.Response _list(List<Map<String, dynamic>> items) => http.Response(
  jsonEncode({
    'items': items,
    'page': 1,
    'perPage': 500,
    'totalPages': 1,
    'totalItems': items.length,
  }),
  200,
);
