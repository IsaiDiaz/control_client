import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/account_fields.dart';
import '../../../core/app_error.dart';
import '../../../shared/data/models.dart';
import '../../../shared/widgets/account_field_grid.dart';
import '../../../shared/widgets/feedback_band.dart';
import '../application/account_controller.dart';
import 'own_password_dialog.dart';

/// Edits only the authenticated record; the server's update rule is authoritative.
class IdentityDialog extends StatefulWidget {
  const IdentityDialog({
    super.key,
    required this.controller,
    required this.user,
    this.roleDescription,
    required this.onSaved,
    required this.onLogout,
    required this.rememberUsername,
  });
  final AccountController controller;
  final User user;
  final String? roleDescription;
  final void Function(bool usernameChanged) onSaved;
  final VoidCallback onLogout;
  final Future<void> Function(String username) rememberUsername;

  @override
  State<IdentityDialog> createState() => _IdentityDialogState();
}

class _IdentityDialogState extends State<IdentityDialog> {
  final draft = <String, String>{};
  bool saving = false;
  AppFeedback? feedback;

  @override
  Widget build(BuildContext context) => AlertDialog(
    constraints: AccountFieldGrid.dialogConstraints(context),
    title: const Text('Mi perfil'),
    content: SizedBox(
      width: AccountFieldGrid.dialogWidth(context),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.roleDescription != null)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Rol'),
                subtitle: Text(widget.roleDescription!),
              ),
            AccountFieldGrid(
              children: [
                for (final (field, label) in [
                  ('primer_nombre', 'Primer nombre'),
                  ('segundo_nombre', 'Segundo nombre'),
                  ('primer_apellido', 'Primer apellido'),
                  ('segundo_apellido', 'Segundo apellido'),
                  ('carnet_identidad', 'CI'),
                  ('nombre_usuario', 'Nombre de usuario'),
                ])
                  TextFormField(
                    initialValue: widget.user.accountValue(field),
                    enabled: !saving,
                    maxLength: 100,
                    decoration: InputDecoration(labelText: label),
                    onChanged: (value) => draft[field] = value,
                  ),
              ],
            ),
            const Text('Cambiar el CI no cambia la contraseña.'),
            FeedbackBand(
              feedback,
              onDismiss: () => setState(() => feedback = null),
              padding: 8,
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: saving
            ? null
            : () => showDialog<void>(
                context: context,
                builder: (_) => OwnPasswordDialog(
                  controller: widget.controller,
                  onChanged: () {
                    if (!mounted) return;
                    Navigator.pop(context);
                    widget.onLogout();
                  },
                ),
              ),
        child: const Text('Cambiar mi contraseña'),
      ),
      TextButton(
        style: ActionStyles.cancel,
        onPressed: saving ? null : () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton(
        onPressed: saving ? null : _save,
        child: const Text('Guardar'),
      ),
    ],
  );

  Future<void> _save() async {
    setState(() {
      saving = true;
      feedback = null;
    });
    try {
      final saved = await widget.controller.saveIdentity(widget.user, {
        for (final field in [
          ...identityFields,
          'carnet_identidad',
          'nombre_usuario',
        ])
          field: draft[field] ?? widget.user.accountValue(field),
      });
      if (!mounted) return;
      final changed = saved.username != widget.user.username;
      if (changed) {
        await widget.rememberUsername(saved.username);
      }
      if (!mounted) return;
      Navigator.pop(context);
      widget.onSaved(changed);
    } catch (e) {
      if (!mounted) return;
      setState(
        () => feedback =
            e is ValidationError && e.fields.containsKey('nombre_usuario')
            ? const AppFeedback.error(
                'Nombre de usuario rechazado o ya utilizado.',
              )
            : AppFeedback.failure(
                e,
                notApplied: 'No se guardó tu perfil.',
                uncertain:
                    'No se pudo confirmar el cambio. Comprueba los datos de tu perfil.',
              ),
      );
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }
}
