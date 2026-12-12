import 'package:flutter/material.dart';
import 'package:pocketbase/pocketbase.dart';

import '../../../shared/account_fields.dart';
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
  final RecordModel user;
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
  String? error;

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Mi perfil'),
    content: SizedBox(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.roleDescription != null)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Rol'),
              subtitle: Text(widget.roleDescription!),
            ),
          for (final (field, label) in [
            ('primer_nombre', 'Primer nombre'),
            ('segundo_nombre', 'Segundo nombre'),
            ('primer_apellido', 'Primer apellido'),
            ('segundo_apellido', 'Segundo apellido'),
            ('carnet_identidad', 'CI'),
            ('nombre_usuario', 'Nombre de usuario'),
          ])
            TextFormField(
              initialValue: widget.user.getStringValue(field),
              enabled: !saving,
              maxLength: 100,
              decoration: InputDecoration(labelText: label),
              onChanged: (value) => draft[field] = value,
            ),
          const Text('Cambiar el CI no cambia la contraseña.'),
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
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
        onPressed: saving ? null : () => Navigator.pop(context),
        child: Text(
          'Cancelar',
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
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
      error = null;
    });
    try {
      final saved = await widget.controller.saveIdentity(widget.user, {
        for (final field in [
          ...identityFields,
          'carnet_identidad',
          'nombre_usuario',
        ])
          field: draft[field] ?? widget.user.getStringValue(field),
      });
      if (!mounted) return;
      final changed =
          saved.getStringValue('nombre_usuario') !=
          widget.user.getStringValue('nombre_usuario');
      if (changed) {
        await widget.rememberUsername(saved.getStringValue('nombre_usuario'));
      }
      if (!mounted) return;
      Navigator.pop(context);
      widget.onSaved(changed);
    } on ClientException catch (e) {
      if (!mounted) return;
      final data = e.response['data'];
      setState(
        () => error = data is Map && data.containsKey('nombre_usuario')
            ? 'Nombre de usuario rechazado o ya utilizado.'
            : 'No se pudo guardar el perfil. Revisa las reglas API.',
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'No se pudo guardar el perfil. Revisa los datos y las reglas API.',
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }
}
