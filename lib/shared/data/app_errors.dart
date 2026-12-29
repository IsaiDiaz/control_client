import 'package:pocketbase/pocketbase.dart';

import '../../core/app_error.dart';

export '../../core/app_error.dart';

/// Única traducción de un fallo de datos a [AppError]. Nunca copia el texto
/// del servidor; conserva el original en `cause`.
AppError toAppError(Object error) {
  if (error is AppError) return error;
  if (error is! ClientException) return UnconfirmedError(cause: error);
  final status = error.statusCode;
  if (status == 401 || status == 403) return ForbiddenError(cause: error);
  if (status == 404 || status == 409) return StaleError(cause: error);
  if (status >= 400 && status < 500 && status != 408 && status != 429) {
    return ValidationError.server(_fields(error.response['data']), cause: error);
  }
  return UnconfirmedError(cause: error);
}

/// Verdadero cuando [error] es una respuesta del propio servidor: el cuerpo de
/// su error repite el estado. La solicitud terminó, así que una lectura
/// posterior muestra si escribió algo. Una respuesta perdida o la página de
/// error de un proxy no prueban nada.
bool serverAnswered(AppError error) {
  final cause = error.cause;
  return cause is ClientException &&
      cause.statusCode > 0 &&
      cause.response['status'] == cause.statusCode;
}

Map<String, String> _fields(Object? data) => {
  if (data is Map)
    for (final entry in data.entries)
      if (entry.key is String &&
          entry.value is Map &&
          (entry.value as Map)['code'] is String)
        entry.key as String: (entry.value as Map)['code'] as String,
};
