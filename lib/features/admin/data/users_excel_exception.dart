/// Fallo de importación o exportación de usuarios.
///
/// [statusCode] 0 representa una respuesta inválida o un fallo de red.
class UsersExcelException implements Exception {
  const UsersExcelException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => 'UsersExcelException($statusCode)';
}
