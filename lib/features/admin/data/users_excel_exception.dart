/// Fallo de importación o exportación de usuarios.
///
/// [statusCode] 0 representa una respuesta inválida o un fallo de red.
class UsersExcelException implements Exception {
  const UsersExcelException(
    this.statusCode,
    this.message, {
    this.code,
    this.params = const {},
  });

  final int statusCode;
  final String message;

  /// Motivo por el que el servidor rechazó el archivo; nulo si no lo indica.
  final String? code;
  final Map<Object?, Object?> params;

  @override
  String toString() => 'UsersExcelException($statusCode)';
}
