const minPasswordLength = 6;
const maxPasswordLength = 71;

const identityFields = [
  'primer_nombre',
  'segundo_nombre',
  'primer_apellido',
  'segundo_apellido',
];

/// Campos de la cuenta que se editan en un formulario, con su etiqueta.
const accountFieldLabels = {
  'primer_nombre': 'Primer nombre',
  'segundo_nombre': 'Segundo nombre',
  'primer_apellido': 'Primer apellido',
  'segundo_apellido': 'Segundo apellido',
  'carnet_identidad': 'CI',
  'nombre_usuario': 'Nombre de usuario',
};

/// Los espacios alrededor de un valor nunca se guardan: no cuentan como cambio.
bool fieldEdited(String value, String? saved) =>
    value != saved && value.trim() != saved;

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
