const minPasswordLength = 6;
const maxPasswordLength = 71;

const identityFields = [
  'primer_nombre',
  'segundo_nombre',
  'primer_apellido',
  'segundo_apellido',
];

/// Validación del campo de una contraseña nueva (diálogo de creación, página de
/// la cuenta).
String? validateNewPassword(String? value) {
  final text = value ?? '';
  if (text.isEmpty) return 'Campo requerido.';
  if (text.length < minPasswordLength || text.length > maxPasswordLength) {
    return 'Entre $minPasswordLength y $maxPasswordLength caracteres.';
  }
  return null;
}

/// Field check for the confirmation of [password].
String? validatePasswordConfirm(String? value, String password) =>
    validateNewPassword(value) ??
    (value != password ? 'Las contraseñas no coinciden.' : null);
