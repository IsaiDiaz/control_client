import 'package:flutter/foundation.dart';
import 'package:pocketbase/pocketbase.dart';

typedef Turn = ({String id, int order, int start, int end, bool locked});
typedef TurnSnapshot = ({
  String version,
  int limit,
  List<int> seats,
  List<Turn> turns,
});

class TurnService {
  TurnService(this.client, this.project, this.canWrite);
  final PocketBase client;
  final String project;
  final bool Function()? canWrite;

  Future<TurnSnapshot> request({String? version, List<Turn>? turns}) async {
    final method = turns == null ? 'GET' : 'PUT';
    if (kDebugMode) debugPrint('[turns] $method start');
    try {
      if (canWrite?.call() == false) throw StateError('Access revoked');
      final data = await client.send<Map<String, dynamic>>(
        '/api/control/proyectos/${Uri.encodeComponent(project)}/turnos',
        method: method,
        body: turns == null
            ? const {}
            : {
                'version': version,
                'turnos': [
                  for (final r in turns)
                    {
                      'id': r.id,
                      'orden': r.order,
                      'inicio': r.start,
                      'fin': r.end,
                    },
                ],
              },
      );
      final result = (
        version: data['version'] as String,
        limit: data['limite'] as int,
        seats: List<int>.from(data['butacas'] as List),
        turns: [
          for (final r in data['turnos'] as List)
            (
              id: r['id'] as String,
              order: r['orden'] as int,
              start: r['inicio'] as int,
              end: r['fin'] as int,
              locked: r['bloqueado'] as bool,
            ),
        ],
      );
      if (kDebugMode) debugPrint('[turns] $method success');
      return result;
    } catch (error) {
      if (kDebugMode) debugPrint('[turns] $method failed ${error.runtimeType}');
      rethrow;
    }
  }
}
