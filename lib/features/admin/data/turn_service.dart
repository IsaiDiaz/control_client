import 'package:flutter/foundation.dart';
import 'package:pocketbase/pocketbase.dart';

import '../../../shared/data/app_errors.dart';

export '../../../shared/data/app_errors.dart';

typedef Turn = ({String id, int order, int start, int end, bool locked});
typedef BlockPreview = ({
  String project,
  String version,
  List<int> turns,
  Map<String, int> counts,
  int total,
});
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

  Future<BlockPreview> blocks({String? version}) async {
    final method = version == null ? 'GET' : 'POST';
    if (kDebugMode) debugPrint('[blocks] $method start');
    try {
      if (canWrite?.call() == false) throw const ForbiddenError();
      final data = await client.send<Map<String, dynamic>>(
        '/api/control/proyectos/${Uri.encodeComponent(project)}/bloques',
        method: method,
        body: version == null ? const {} : {'version': version},
      );
      final result = (
        project: data['proyecto'] as String,
        version: data['version'] as String,
        turns: [for (final row in data['turnos'] as List) row['orden'] as int],
        counts: {
          for (final s in data['sectores'] as List)
            s['nombre'] as String: s['cantidad'] as int,
        },
        total: data['total'] as int,
      );
      if (result.version.isEmpty ||
          version != null && result.version != version ||
          result.counts.length != 4 ||
          result.counts.values.fold(0, (sum, n) => sum + n) != result.total) {
        throw const FormatException('Invalid block summary');
      }
      if (kDebugMode) debugPrint('[blocks] $method success');
      return result;
    } catch (error, stack) {
      if (kDebugMode) {
        debugPrint('[blocks] $method failed ${error.runtimeType}');
      }
      Error.throwWithStackTrace(_blocksError(error), stack);
    }
  }

  Future<TurnSnapshot> request({String? version, List<Turn>? turns}) async {
    final method = turns == null ? 'GET' : 'PUT';
    if (kDebugMode) debugPrint('[turns] $method start');
    try {
      if (canWrite?.call() == false) throw const ForbiddenError();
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
    } catch (error, stack) {
      if (kDebugMode) debugPrint('[turns] $method failed ${error.runtimeType}');
      Error.throwWithStackTrace(toAppError(error), stack);
    }
  }
}

/// The blocks route answers 400/403/409 with a diagnostic written for the
/// person (for example, how to join the project). It is the only route whose
/// server text is shown; every other failure goes through [toAppError].
AppError _blocksError(Object error) {
  if (error is ClientException &&
      const {400, 403, 409}.contains(error.statusCode)) {
    final message = error.response['message'];
    return ValidationError(
      message is String && message.isNotEmpty
          ? message
          : 'Revisa la BASE, los turnos y tu participación.',
    );
  }
  return toAppError(error);
}
