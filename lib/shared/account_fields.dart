const minPasswordLength = 6;
const maxPasswordLength = 71;

/// Only local validation messages may be shown verbatim, never parser errors.
class AccountValidation extends FormatException {
  const AccountValidation(super.message);
}

const identityFields = [
  'primer_nombre',
  'segundo_nombre',
  'primer_apellido',
  'segundo_apellido',
];
