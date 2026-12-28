import 'package:flutter/material.dart';

import '../../../shared/widgets/confirmation_dialog.dart';

/// Saving a different own username ends the session: asked before sending it.
Future<bool> confirmUsernameChange(
  BuildContext context,
  String username,
) async =>
    await showConfirmationDialog(
      context: context,
      title: 'Cambiar nombre de usuario',
      content:
          'Al guardar un nombre de usuario distinto se cerrará tu sesión. '
          'Tendrás que entrar de nuevo como «$username».',
      cancelLabel: 'Cancelar',
      confirmLabel: 'Guardar y cerrar sesión',
    ) ==
    true;
