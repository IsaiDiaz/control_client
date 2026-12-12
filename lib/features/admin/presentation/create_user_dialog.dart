import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../shared/widgets/account_field_grid.dart';
import '../../../shared/widgets/confirmation_dialog.dart';
import '../application/users_controller.dart';
import '../data/user_service.dart';

class CreateUserDialog extends ConsumerStatefulWidget {
  const CreateUserDialog({
    super.key,
    required this.session,
    required this.canAct,
  });
  final SessionKey session;
  final bool Function() canAct;

  @override
  ConsumerState<CreateUserDialog> createState() => _CreateUserDialogState();
}

class _CreateUserDialogState extends ConsumerState<CreateUserDialog> {
  var form = GlobalKey<FormState>();
  final fields = {
    for (final name in [
      'primer_nombre',
      'segundo_nombre',
      'primer_apellido',
      'segundo_apellido',
      'ci',
      'password',
      'confirm',
    ])
      name: TextEditingController(),
  };
  String? role;
  bool submitting = false;
  bool checked = false;

  @override
  void dispose() {
    for (final field in fields.values) {
      field.clear();
      field.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(usersProvider(widget.session));
    final controller = ref.read(usersProvider(widget.session).notifier);
    final pending = controller.creationUnverified;
    final ci = fields['ci']!.text;
    final manual =
        ci.length < minPasswordLength || ci.length > maxPasswordLength;
    final roles = state.roles
        .where(
          (r) =>
              r.getStringValue('nombre_rol').isNotEmpty &&
              r.getStringValue('nombre_rol').toUpperCase() != 'ADMINISTRADOR',
        )
        .toList();
    Widget input(
      String key,
      String label, {
      bool required = true,
      bool secret = false,
    }) => TextFormField(
      key: Key('create-$key'),
      controller: fields[key],
      enabled: !submitting && !pending,
      obscureText: secret,
      enableSuggestions: !secret,
      autocorrect: !secret,
      maxLength: secret ? maxPasswordLength : 100,
      decoration: InputDecoration(labelText: label),
      onChanged: key == 'ci' ? (_) => setState(() {}) : null,
      validator: (value) {
        if (required && (value ?? '').trim().isEmpty) return 'Campo requerido.';
        if (key == 'ci' && value!.length > 100) return 'Máximo 100 caracteres.';
        if (secret &&
            (value!.length < minPasswordLength ||
                value.length > maxPasswordLength)) {
          return 'Entre $minPasswordLength y $maxPasswordLength caracteres.';
        }
        if (key == 'confirm' && value != fields['password']!.text) {
          return 'Las contraseñas no coinciden.';
        }
        return null;
      },
    );
    return AlertDialog(
      key: const Key('create-user-dialog'),
      backgroundColor: Theme.of(context).colorScheme.surface,
      elevation: 0,
      shape: Theme.of(context).cardTheme.shape,
      constraints: const BoxConstraints(maxWidth: 680),
      title: const Text('Crear usuario'),
      content: SizedBox(
        width: 600,
        child: Form(
          key: form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AccountFieldGrid(
                  children: [
                    input('primer_nombre', 'Primer nombre'),
                    input('segundo_nombre', 'Segundo nombre', required: false),
                    input('primer_apellido', 'Primer apellido'),
                    input('segundo_apellido', 'Segundo apellido'),
                  ],
                ),
                const SizedBox(height: 16),
                input('ci', 'CI'),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  key: const Key('create-role'),
                  initialValue: role,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Rol principal'),
                  items: [
                    for (final r in roles)
                      DropdownMenuItem(
                        value: r.id,
                        child: Text(
                          r.getStringValue('nombre_rol'),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: submitting || pending
                      ? null
                      : (value) => setState(() => role = value),
                  validator: (value) =>
                      value == null ? 'Selecciona un rol principal.' : null,
                ),
                const SizedBox(height: 16),
                if (manual) ...[
                  const Text(
                    'El CI no tiene entre $minPasswordLength y $maxPasswordLength caracteres. Ingresa una contraseña inicial.',
                  ),
                  const SizedBox(height: 16),
                  input('password', 'Contraseña inicial', secret: true),
                  const SizedBox(height: 16),
                  input('confirm', 'Confirmar contraseña', secret: true),
                ] else
                  const Text('Contraseña inicial: CI'),
                if (state.error != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      state.error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: submitting ? null : () => Navigator.pop(context),
          child: Text(
            'Cancelar',
            style: TextStyle(
              color: submitting
                  ? Theme.of(context).colorScheme.onSurface
                        .withValues(alpha: .38)
                  : Theme.of(context).colorScheme.error,
            ),
          ),
        ),
        if (pending)
          TextButton(
            onPressed: submitting
                ? null
                : () async {
                    setState(() => submitting = true);
                    final result = await controller.checkCreation();
                    if (!mounted) return;
                    setState(() {
                      submitting = false;
                      checked = true;
                    });
                    if (result == CreationCheck.detected) {
                      Navigator.pop(this.context);
                    }
                  },
            child: const Text('Comprobar resultado'),
          ),
        if (pending && checked)
          TextButton(
            onPressed: submitting
                ? null
                : () async {
                    final confirmed = await showConfirmationDialog(
                      destructive: true,
                      context: context,
                      title: 'Nueva alta distinta',
                      content: 'El resultado anterior sigue sin verificar. No repitas ese CI: solo puedes crear otra cuenta distinta. ¿Descartar este formulario?',
                      cancelLabel: 'Cancelar',
                      confirmLabel: 'Confirmar',
                    );
                    if (!mounted || confirmed != true) return;
                    controller.startDifferentCreation();
                    for (final field in fields.values) {
                      field.clear();
                    }
                    setState(() {
                      form = GlobalKey<FormState>();
                      role = null;
                      checked = false;
                    });
                  },
            child: const Text('Nueva alta distinta'),
          ),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
          onPressed: submitting || !widget.canAct() || roles.isEmpty || pending
              ? null
              : () async {
                  if (!form.currentState!.validate()) return;
                  setState(() => submitting = true);
                  final controller = ref.read(
                    usersProvider(widget.session).notifier,
                  );
                  final ok = await controller.createGlobal(
                    names: {
                      for (final key in identityFields) key: fields[key]!.text,
                    },
                    ci: fields['ci']!.text,
                    role: role!,
                    password: manual
                        ? fields['password']!.text
                        : fields['ci']!.text,
                    passwordConfirm: manual
                        ? fields['confirm']!.text
                        : fields['ci']!.text,
                  );
                  if (!mounted) return;
                  if (ok) {
                    fields['password']!.clear();
                    fields['confirm']!.clear();
                    Navigator.pop(this.context);
                  } else {
                    setState(() => submitting = false);
                  }
                },
          child: const Text('Confirmar'),
        ),
      ],
    );
  }
}
