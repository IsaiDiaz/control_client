import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/app_providers.dart';
import '../../../core/notices.dart';
import '../../../shared/widgets/account_field_grid.dart';
import '../../../shared/widgets/confirmation_dialog.dart';
import '../../../shared/widgets/feedback_band.dart';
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
  final ciFocus = FocusNode();
  String? role;
  bool submitting = false;
  bool checked = false;

  /// Password section. It turns on only when the CI loses focus or on
  /// Confirmar, never while typing, and off as soon as the CI is valid again.
  bool manual = false;

  /// The result step: the account to hand over, and how it was found.
  User? created;
  bool detected = false;
  bool createdManual = false;

  /// A CI the server rejected and the field text that says why.
  (String, String)? rejectedCi;

  bool get _ciOutOfRange {
    final ci = fields['ci']!.text;
    return ci.isNotEmpty &&
        (ci.length < minPasswordLength || ci.length > maxPasswordLength);
  }

  bool get _ciInRange {
    final length = fields['ci']!.text.length;
    return length >= minPasswordLength && length <= maxPasswordLength;
  }

  @override
  void initState() {
    super.initState();
    ciFocus.addListener(() {
      if (!ciFocus.hasFocus && mounted && !manual && _ciOutOfRange) {
        setState(() => manual = true);
      }
    });
  }

  @override
  void dispose() {
    ciFocus.dispose();
    for (final field in fields.values) {
      field.clear();
      field.dispose();
    }
    super.dispose();
  }

  void _manualOff() {
    manual = false;
    fields['password']!.clear();
    fields['confirm']!.clear();
  }

  /// Clears every field for a new account ("Crear otro usuario",
  /// "Nueva alta distinta").
  void _resetForm() {
    for (final field in fields.values) {
      field.clear();
    }
    setState(() {
      form = GlobalKey<FormState>();
      role = null;
      checked = false;
      manual = false;
      created = null;
      detected = false;
      createdManual = false;
      rejectedCi = null;
    });
  }

  void _showResult(User user, {required bool found}) {
    fields['password']!.clear();
    fields['confirm']!.clear();
    setState(() {
      created = user;
      detected = found;
      createdManual = manual;
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(usersProvider(widget.session));
    final controller = ref.read(usersProvider(widget.session).notifier);
    final result = created;
    return AlertDialog(
      key: const Key('create-user-dialog'),
      backgroundColor: Theme.of(context).colorScheme.surface,
      elevation: 0,
      shape: Theme.of(context).cardTheme.shape,
      constraints: AccountFieldGrid.dialogConstraints(context),
      title: const Text('Crear usuario'),
      content: SizedBox(
        width: AccountFieldGrid.dialogWidth(context),
        child: SingleChildScrollView(
          child: result == null
              ? _form(state, controller)
              : _result(state, result),
        ),
      ),
      actions: result == null
          ? _formActions(state, controller)
          : [
              TextButton(
                onPressed: _resetForm,
                child: const Text('Crear otro usuario'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: () => Navigator.pop(context),
                child: const Text('Listo'),
              ),
            ],
    );
  }

  List<Role> _roles(UsersState state) => state.roles
      .where(
        (r) => r.name.isNotEmpty && r.name.toUpperCase() != 'ADMINISTRADOR',
      )
      .toList();

  Widget _form(UsersState state, UsersController controller) {
    final pending = controller.creationUnverified;
    final roles = _roles(state);
    final band =
        state.feedback[UsersSurface.create] ??
        (pending
            ? const AppFeedback.uncertain(creationUnverifiedMessage)
            : null);
    Widget input(
      String key,
      String label, {
      bool required = true,
      bool secret = false,
    }) => TextFormField(
      key: Key('create-$key'),
      controller: fields[key],
      focusNode: key == 'ci' ? ciFocus : null,
      enabled: !submitting && !pending,
      obscureText: secret,
      enableSuggestions: !secret,
      autocorrect: !secret,
      maxLength: secret ? maxPasswordLength : 100,
      // The limit still applies; a 0/100 counter says nothing for names (H12).
      buildCounter:
          (
            _, {
            required currentLength,
            required isFocused,
            required maxLength,
          }) => null,
      decoration: InputDecoration(labelText: label),
      // Per field: on the Form, typing in one field would flag untouched ones.
      autovalidateMode: AutovalidateMode.onUserInteraction,
      onChanged: switch (key) {
        // Back in range: the CI is the password again.
        'ci' => (_) {
          if (manual && _ciInRange) setState(_manualOff);
        },
        // The password drives the confirm check.
        'password' => (_) => setState(() {}),
        _ => null,
      },
      validator: (value) {
        if (required && (value ?? '').trim().isEmpty) return 'Campo requerido.';
        if (key == 'ci' && value!.length > 100) return 'Máximo 100 caracteres.';
        // The server's answer for this exact CI, until the CI changes.
        if (key == 'ci' && value == rejectedCi?.$1) return rejectedCi!.$2;
        if (key == 'password') return validateNewPassword(value);
        if (key == 'confirm') {
          return validatePasswordConfirm(value, fields['password']!.text);
        }
        return null;
      },
    );
    return Form(
      key: form,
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
              input('ci', 'CI'),
              DropdownButtonFormField<String>(
                key: const Key('create-role'),
                initialValue: role,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Rol principal'),
                autovalidateMode: AutovalidateMode.onUserInteraction,
                items: [
                  for (final r in roles)
                    DropdownMenuItem(
                      value: r.id,
                      child: Text(r.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: submitting || pending
                    ? null
                    : (value) => setState(() => role = value),
                validator: (value) =>
                    value == null ? 'Selecciona un rol principal.' : null,
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (manual) ...[
            const Text(
              'El CI no tiene entre $minPasswordLength y $maxPasswordLength caracteres. Ingresa una contraseña inicial.',
            ),
            const SizedBox(height: 16),
            AccountFieldGrid(
              children: [
                input('password', 'Contraseña inicial', secret: true),
                input('confirm', 'Confirmar contraseña', secret: true),
              ],
            ),
          ] else
            // Always present, so nothing below moves while the CI is typed.
            const Text('La contraseña inicial será el CI.'),
          FeedbackBand(
            band,
            onDismiss: () => controller.dismissFeedback(UsersSurface.create),
            padding: 8,
          ),
        ],
      ),
    );
  }

  List<Widget> _formActions(UsersState state, UsersController controller) {
    final pending = controller.creationUnverified;
    return [
      TextButton(
        style: ActionStyles.cancel,
        onPressed: submitting ? null : () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      if (pending)
        TextButton(
          onPressed: submitting
              ? null
              : () async {
                  setState(() => submitting = true);
                  final (check, found) = await controller.checkCreation();
                  if (!mounted) return;
                  setState(() {
                    submitting = false;
                    checked = true;
                  });
                  if (check == CreationCheck.detected && found != null) {
                    _showResult(found, found: true);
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
                    content:
                        'El resultado anterior sigue sin verificar. No repitas ese CI: solo puedes crear otra cuenta distinta. ¿Descartar este formulario?',
                    cancelLabel: 'Cancelar',
                    confirmLabel: 'Confirmar',
                  );
                  if (!mounted || confirmed != true) return;
                  controller.startDifferentCreation();
                  _resetForm();
                },
          child: const Text('Nueva alta distinta'),
        ),
      FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
        onPressed:
            submitting || !widget.canAct() || _roles(state).isEmpty || pending
            ? null
            : () => _submit(controller),
        child: const Text('Confirmar'),
      ),
    ];
  }

  Future<void> _submit(UsersController controller) async {
    if (!manual && _ciOutOfRange) {
      // The password fields have just appeared empty: do not submit yet.
      setState(() => manual = true);
      return;
    }
    if (!form.currentState!.validate()) return;
    setState(() => submitting = true);
    final ci = fields['ci']!.text;
    final (user, rejected) = await controller.createGlobal(
      names: {for (final key in identityFields) key: fields[key]!.text},
      ci: ci,
      role: role!,
      password: manual ? fields['password']!.text : ci,
      passwordConfirm: manual ? fields['confirm']!.text : ci,
    );
    if (!mounted) return;
    final ciReason = switch (rejected['carnet_identidad']) {
      final code? => fieldReason('carnet_identidad', code) ?? 'Revisa este valor.',
      null => null,
    };
    setState(() {
      submitting = false;
      rejectedCi = ciReason == null ? null : (ci, ciReason);
    });
    if (ciReason != null) form.currentState?.validate();
    if (user != null) _showResult(user, found: false);
  }

  /// What the admin hands over. Never shows the CI or the password value.
  Widget _result(UsersState state, User user) {
    final theme = Theme.of(context);
    final role = state.roleName(user.roleId);
    Widget line(String label, Widget value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(width: 160, child: Text(label)),
          Expanded(child: value),
        ],
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FeedbackBand(
          AppFeedback.success(detected ? 'Cuenta detectada.' : 'Cuenta creada.'),
        ),
        const SizedBox(height: 16),
        Text(
          [user.displayName, if (role.isNotEmpty) role].join(' · '),
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 16),
        const Text('Entrega estos datos a la persona:'),
        const SizedBox(height: 8),
        line(
          'Usuario',
          Row(
            children: [
              Flexible(
                child: SelectableText(
                  user.username,
                  key: const Key('created-username'),
                  style: theme.textTheme.titleLarge,
                ),
              ),
              IconButton(
                key: const Key('copy-username'),
                tooltip: 'Copiar usuario',
                icon: const Icon(Icons.copy),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: user.username));
                  if (!mounted) return;
                  ref.read(noticeProvider.notifier).success('Usuario copiado.');
                },
              ),
            ],
          ),
        ),
        line(
          'Contraseña inicial',
          Text(
            createdManual ? 'la que definiste en el formulario' : 'su CI',
            style: theme.textTheme.titleMedium,
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'Aún no pertenece a ningún proyecto. Asígnala desde su ficha o con '
          '«Agregar personas», con el proyecto elegido.',
        ),
        if (state.listError != null)
          const FeedbackBand(
            AppFeedback.uncertain(
              'No se pudo actualizar la lista. Pulsa Recargar antes de '
              'asignarla; no repitas el alta.',
            ),
            padding: 8,
          ),
      ],
    );
  }
}
