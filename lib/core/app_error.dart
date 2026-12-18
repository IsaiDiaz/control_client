/// Errores de la app que la interfaz sabe mostrar.
///
/// Familia cerrada: un `switch` sobre [AppError] debe cubrir cada clase. El
/// [code] es estable y nunca se muestra; el texto visible sale de
/// `appErrorReason` en `feedback.dart`.
sealed class AppError implements Exception {
  const AppError({this.cause});

  /// Error original, solo para registros de depuración. Nunca se muestra.
  final Object? cause;

  String get code;

  /// Verdadero cuando es seguro que no se aplicó nada.
  bool get definite;

  @override
  String toString() => 'AppError($code)';
}

/// Sin permiso, o el acceso es desconocido o fue revocado y no se envió nada.
final class ForbiddenError extends AppError {
  const ForbiddenError({super.cause});

  @override
  String get code => 'forbidden';

  @override
  bool get definite => true;
}

/// Lo que se quería cambiar ya no existe o cambió: recargar y decidir otra vez.
final class StaleError extends AppError {
  const StaleError({super.cause});

  @override
  String get code => 'stale';

  @override
  bool get definite => true;
}

/// Datos rechazados, aquí o en el servidor.
final class ValidationError extends AppError {
  /// Rechazo local con un texto propio.
  const ValidationError(String this.message) : fields = const {};

  /// Rechazo del servidor, con sus códigos por campo.
  const ValidationError.server(this.fields, {super.cause}) : message = null;

  /// Texto en español seguro de mostrar tal cual: escrito en este cliente, o
  /// el diagnóstico que una ruta propia del servidor escribe para la persona
  /// (generación de bloques). `null` cuando el rechazo trae códigos por campo.
  final String? message;

  /// Campo del servidor a código de PocketBase (`validation_not_unique`).
  final Map<String, String> fields;

  @override
  String get code => 'validation';

  @override
  bool get definite => true;
}

/// Sin respuesta definitiva: en una escritura es "resultado por verificar"
/// (000 RF-27).
class UnconfirmedError extends AppError {
  const UnconfirmedError({super.cause});

  @override
  String get code => 'unconfirmed';

  @override
  bool get definite => false;
}
