/// Fallo de importación o exportación de usuarios.
///
/// [statusCode] 0 representa una respuesta inválida o un fallo de red.
class UsersExcelException implements Exception {
  const UsersExcelException(
    this.statusCode,
    this.message, {
    this.reason = const {},
  });

  final int statusCode;
  final String message;

  /// Motivo por el que el servidor rechazó el archivo (`code` y `params`);
  /// vacío si no lo indica.
  final Map<Object?, Object?> reason;

  @override
  String toString() => 'UsersExcelException($statusCode)';
}
