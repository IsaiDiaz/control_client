import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../core/notices.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/account_field_grid.dart';
import '../../../shared/widgets/confirmation_dialog.dart';
import '../../../shared/widgets/feedback_band.dart';
import '../../../shared/widgets/section_nav.dart';
import '../../account/application/account_controller.dart';
import '../../account/presentation/own_password_dialog.dart';
import '../../account/presentation/username_change_dialog.dart';
import '../application/users_controller.dart';
import '../data/user_service.dart';
import 'workspace_header.dart';

enum _Section {
  data('Datos personales', Icons.person_outline),
  projects('Proyectos y permisos', Icons.folder_shared_outlined);

  const _Section(this.title, this.icon);
  final String title;
  final IconData icon;
}

/// La cuenta seleccionada en Usuarios. El borrador vive en [usersProvider];
/// aquí solo están la contraseña escrita, la sección y el proyecto elegidos.
class UserAccountPage extends ConsumerStatefulWidget {
  const UserAccountPage({
    super.key,
    required this.session,
    required this.canAct,
    required this.onLogout,
    required this.rememberUsername,
  });

  final SessionKey session;
  final bool Function() canAct;
  final VoidCallback? onLogout;
  final Future<void> Function(String username) rememberUsername;

  @override
  ConsumerState<UserAccountPage> createState() => _UserAccountPageState();
}

class _UserAccountPageState extends ConsumerState<UserAccountPage> {
  var _section = _Section.data;
  final _permissionsScroll = ScrollController();
  final _passwordForm = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _passwordConfirm = TextEditingController();
  // Un borrador conservado tras perder la conexión vuelve con su proyecto.
  late String? _project = controller.membership?.projectId;

  NotifierProvider<UsersController, UsersState> get _users =>
      usersProvider(widget.session);
  UsersController get controller => ref.read(_users.notifier);

  /// Falso mientras se cierra: un pop quitaría entonces la página de abajo.
  bool get _isCurrent =>
      mounted && (ModalRoute.of(context)?.isCurrent ?? false);

  @override
  void dispose() {
    _permissionsScroll.dispose();
    for (final field in [_password, _passwordConfirm]) {
      field.clear();
      field.dispose();
    }
    super.dispose();
  }

  Future<bool> confirm(
    String title,
    String text, {
    String confirmLabel = 'Confirmar',
    bool destructive = false,
  }) async =>
      await showConfirmationDialog(
            context: context,
            title: title,
            content: text,
            cancelLabel: 'Cancelar',
            confirmLabel: confirmLabel,
            confirmEnabled: widget.canAct(),
            destructive: destructive,
          ) ==
          true &&
      widget.canAct();

  bool get _passwordTyped =>
      _password.text.isNotEmpty || _passwordConfirm.text.isNotEmpty;

  List<String> _unsaved(UsersState state) => [
    if (state.identityEdited) 'Datos personales',
    if (_passwordTyped) 'Contraseña',
    if (state.membershipEdited) 'Proyectos y permisos',
  ];

  Future<void> _confirmLeave() async {
    final sections = _unsaved(ref.read(_users)).join(', ');
    final leave = await showConfirmationDialog(
      context: context,
      title: 'Salir sin guardar',
      content: 'Hay cambios sin guardar en: $sections. Si sales, se perderán.',
      cancelLabel: 'Seguir editando',
      confirmLabel: 'Salir sin guardar',
      destructive: true,
    );
    if (leave != true || !_isCurrent) return;
    controller.discardAccountDraft();
    _close();
  }

  void _close() => Navigator.pop(context);

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(_users);
    final user = state.selected;
    return PopScope(
      canPop: _unsaved(state).isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        key: const Key('user-account-page'),
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Volver a Usuarios',
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.maybePop(context),
          ),
        ),
        body: user == null
            ? const Center(child: Text('No se pudo leer la cuenta.'))
            : SafeArea(child: _workspace(state, user)),
      ),
    );
  }

  double get _scale => (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(
    1.0,
    double.infinity,
  );

  /// El nombre y los botones de sección se quedan; solo se desplaza la sección.
  Widget _workspace(UsersState state, User user) {
    final small = MediaQuery.sizeOf(context).width < 600;
    final edge = small ? 16.0 : 24.0;
    final content = SingleChildScrollView(
      // Cada sección se abre desde arriba.
      key: ValueKey(_section),
      padding: const EdgeInsets.only(bottom: 24),
      child: Card(
        child: Padding(
          padding: EdgeInsets.all(edge),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: switch (_section) {
              _Section.data => _data(state, user),
              _Section.projects => _projects(state, user),
            },
          ),
        ),
      ),
    );
    Widget nav(Axis direction) => SectionNav(
      direction: direction,
      selected: _section,
      onSelect: (section) => setState(() => _section = section),
      items: [
        for (final section in _Section.values)
          SectionNavItem(
            section,
            section.title,
            icon: section.icon,
            key: Key('account-section-${section.name}'),
            unsaved: switch (section) {
              _Section.data => state.identityEdited || _passwordTyped,
              _Section.projects => state.membershipEdited,
            },
          ),
      ],
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(edge, 24, edge, 0),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          // El mismo ancho que la página Usuarios de abajo.
          constraints: const BoxConstraints(maxWidth: 1720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              WorkspaceHeader(state.directoryLabel(user, UsersColumn.name)),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) =>
                      constraints.maxWidth >= 840 * _scale
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 24,
                          children: [
                            SizedBox(
                              width: 260 * _scale,
                              child: nav(Axis.vertical),
                            ),
                            Expanded(child: content),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 16,
                          children: [
                            nav(Axis.horizontal),
                            Expanded(child: content),
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Los campos del formulario conservan un ancho legible dentro de una tarjeta
  /// ancha.
  Widget _form(List<Widget> children) => Align(
    alignment: Alignment.centerLeft,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: 760 * _scale),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );

  Widget _heading(String title) => Padding(
    padding: const EdgeInsets.only(bottom: 24),
    child: Text(title, style: Theme.of(context).textTheme.titleLarge),
  );

  Widget _lockNote(String text) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Padding(
      // 16 hasta la etiqueta flotante del siguiente campo, que sube 8 sobre su
      // borde.
      padding: const EdgeInsets.only(bottom: 24),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Icon(Icons.lock_outline, size: 18, color: color),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorText(String text) => Text(
    text,
    style: TextStyle(color: Theme.of(context).colorScheme.error),
  );

  Widget _feedback(UsersState state, UsersSurface surface) => FeedbackBand(
    state.feedback[surface],
    onDismiss: () => controller.dismissFeedback(surface),
    padding: 6,
  );

  void _nothingToSave() => ref
      .read(noticeProvider.notifier)
      .success('No hay cambios para guardar.');

  Future<void> _saveMembership() async {
    if (!ref.read(_users).membershipEdited) return _nothingToSave();
    await controller.saveMembership();
  }

  /// Solo pregunta por lo que la persona notará; los nombres y el CI se guardan
  /// sin más.
  Future<bool> _confirmIdentity(User user, String? username) async {
    final roleId = controller.draft['rol_principal'] ?? user.roleId;
    final role = roleId == user.roleId
        ? null
        : ref.read(_users).roleName(roleId);
    final name = fullName(user);
    final roleText =
        '$name pasará a ser $role en todos los proyectos donde no tiene un rol propio.';
    final usernameText = '$name tendrá que iniciar sesión como «$username».';
    return switch ((role != null, username != null)) {
      (false, false) => true,
      (true, false) => await confirm(
        'Cambiar rol principal',
        roleText,
        confirmLabel: 'Cambiar rol',
      ),
      (false, true) => await confirm(
        'Cambiar nombre de usuario',
        usernameText,
        confirmLabel: 'Cambiar nombre de usuario',
      ),
      (true, true) => await confirm(
        'Guardar datos',
        '$roleText\n\n$usernameText',
        confirmLabel: 'Guardar',
      ),
    };
  }

  Future<void> _saveIdentity(User user) async {
    if (!ref.read(_users).identityEdited) return _nothingToSave();
    // El propio guardado puede cerrar esta página: los cambios propios hacen
    // que AccessPage vuelva a verificar el acceso. Nada posterior a la
    // solicitud puede necesitar la página.
    final c = controller;
    final container = ProviderScope.containerOf(context, listen: false);
    final navigator = Navigator.of(context);
    final account = ref.read(accountProvider(widget.session));
    final username = c.draft['nombre_usuario']?.trim() ?? user.username;
    final renamed = username.isNotEmpty && username != user.username;
    final confirmed = c.own
        ? !renamed ||
              await confirmUsernameChange(context, username) && widget.canAct()
        : await _confirmIdentity(user, renamed ? username : null);
    if (!confirmed) return;
    if (!c.own) return c.saveIdentity();
    final User saved;
    try {
      saved = await account.saveIdentity(user, {
        for (final field in [
          ...identityFields,
          'carnet_identidad',
          'nombre_usuario',
        ])
          field: c.draft[field] ?? user.accountValue(field),
      });
    } catch (error) {
      c.reportOwnIdentityFailure(error);
      return;
    }
    if (container.read(currentSessionProvider) != widget.session) return;
    c.acceptOwnIdentity(saved);
    if (saved.username != user.username) {
      await widget.rememberUsername(saved.username);
      // El login es la primera ruta: cualquier página encima lo taparía.
      navigator.popUntil((route) => route.isFirst);
      widget.onLogout?.call();
    }
  }

  void _changeOwnPassword() => OwnPasswordDialog.open(
    context,
    session: widget.session,
    onLogout: () => widget.onLogout?.call(),
  );

  Future<void> _savePassword(User user, {required bool reset}) async {
    if (!widget.canAct()) return;
    final ok = reset
        ? await controller.resetPassword(user)
        : await controller.changePassword(
            user,
            _password.text,
            _passwordConfirm.text,
          );
    if (!ok || !mounted) return;
    setState(() {
      _password.clear();
      _passwordConfirm.clear();
      // Vaciar los campos no es un error que se deba marcar.
      _passwordForm.currentState?.reset();
    });
  }

  List<Widget> _data(UsersState state, User user) {
    final c = controller;
    final roleName = state.roleName(user.roleId);
    return [
      _form([
        _heading('Datos personales'),
        if (!c.editable)
          _lockNote(
            'Esta es otra cuenta administradora. Solo su titular puede cambiar sus datos y su contraseña.',
          ),
        AccountFieldGrid(
          children: [
            for (final f in [
              ...identityFields,
              if (c.editable || c.own) 'carnet_identidad',
              'nombre_usuario',
            ])
              TextFormField(
                key: ValueKey('${c.revision}-$f'),
                initialValue: c.draft[f],
                enabled: c.editable && !c.busy,
                decoration: InputDecoration(
                  labelText: const {
                    'primer_nombre': 'Primer nombre',
                    'segundo_nombre': 'Segundo nombre',
                    'primer_apellido': 'Primer apellido',
                    'segundo_apellido': 'Segundo apellido',
                    'carnet_identidad': 'CI',
                    'nombre_usuario': 'Nombre de usuario',
                  }[f],
                  errorText: c.fieldErrors[f],
                ),
                onChanged: (v) => c.editIdentity(f, v),
              ),
            if (c.editable && !c.own)
              DropdownButtonFormField<String>(
                key: ValueKey('principal-${c.revision}'),
                initialValue: c.draft['rol_principal'],
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Rol principal'),
                items: [
                  for (final r in c.roles.where((r) => r.name != 'ADMINISTRADOR'))
                    DropdownMenuItem(
                      value: r.id,
                      child: Text(r.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: c.busy
                    ? null
                    : (v) {
                        if (v != null) c.editIdentity('rol_principal', v);
                      },
              )
            else
              TextFormField(
                key: ValueKey('principal-readonly-${c.revision}'),
                initialValue: roleName.isEmpty ? 'No disponible' : roleName,
                enabled: false,
                decoration: InputDecoration(
                  labelText: 'Rol principal',
                  helperText: c.own
                      ? 'No puedes cambiar tu propio rol.'
                      : null,
                  // Legible aunque el campo esté deshabilitado.
                  helperStyle: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
        if (c.editable) ...[
          const SizedBox(height: 16),
          _feedback(state, UsersSurface.account),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              key: const Key('save-identity'),
              onPressed: c.busy || !widget.canAct()
                  ? null
                  : () => _saveIdentity(user),
              icon: const Icon(Icons.save_outlined),
              label: const Text('Guardar datos'),
            ),
          ),
        ],
      ]),
      if (c.editable) ...[
        const SizedBox(height: 24),
        const Divider(),
        const SizedBox(height: 24),
        _form([_heading('Contraseña'), ..._access(state, user)]),
      ],
    ];
  }

  List<Widget> _access(UsersState state, User user) {
    final c = controller;
    if (c.own) {
      return [
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: c.busy || !widget.canAct() ? null : _changeOwnPassword,
            icon: const Icon(Icons.key_outlined),
            label: const Text('Cambiar mi contraseña'),
          ),
        ),
      ];
    }
    Widget input(
      String label,
      TextEditingController field,
      FormFieldValidator<String> validator,
    ) => TextFormField(
      controller: field,
      obscureText: true,
      enableSuggestions: false,
      autocorrect: false,
      maxLength: maxPasswordLength,
      enabled: !c.busy,
      decoration: InputDecoration(labelText: label, counterText: ''),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: validator,
      onChanged: (_) => setState(() {}),
    );
    return [
      Form(
        key: _passwordForm,
        child: AccountFieldGrid(
          children: [
            input('Nueva contraseña', _password, validateNewPassword),
            input(
              'Confirmar contraseña',
              _passwordConfirm,
              (value) => validatePasswordConfirm(value, _password.text),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      _feedback(state, UsersSurface.credentials),
      Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          FilledButton.icon(
            key: const Key('save-password'),
            onPressed: c.busy || !widget.canAct()
                ? null
                : () {
                    if (_passwordForm.currentState!.validate()) {
                      _savePassword(user, reset: false);
                    }
                  },
            icon: const Icon(Icons.save_outlined),
            label: const Text('Guardar contraseña'),
          ),
          TextButton(
            style: ActionStyles.destructiveText,
            onPressed: c.busy || !widget.canAct()
                ? null
                : () async {
                    if (await confirm(
                      'Restablecer contraseña',
                      'La contraseña de esta persona volverá a ser su CI. ¿Restablecer?',
                      destructive: true,
                    )) {
                      await _savePassword(user, reset: true);
                    }
                  },
            child: const Text('Restablecer al CI'),
          ),
        ],
      ),
    ];
  }

  /// Primero los proyectos de la persona, cada uno con su rol; después el
  /// resto, excepto en la cuenta propia, que no puede asignarse a sí misma.
  Map<String, ({String name, String detail})> _projectOptions(
    UsersState state,
  ) {
    final names = {for (final p in state.projects) p.id: p.name};
    return {
      for (final m in state.memberships)
        m.projectId: (
          name: (names[m.projectId] ?? '').isEmpty ? '—' : names[m.projectId]!,
          detail:
              '${state.membershipRoleLabel(m)}${m.available == false ? ' · En pausa' : ''}',
        ),
      if (!state.own)
        for (final p in state.projects)
          if (!state.memberships.any((m) => m.projectId == p.id))
            p.id: (name: p.name, detail: 'Sin asignar'),
    };
  }

  Widget _projectSelector(
    UsersState state,
    User user,
    Map<String, ({String name, String detail})> options,
    String? project,
  ) {
    final c = controller;
    final theme = Theme.of(context);
    return DropdownButtonFormField<String>(
      key: ValueKey('project-${user.id}-${c.revision}'),
      initialValue: project,
      isExpanded: true,
      itemHeight: null,
      decoration: const InputDecoration(labelText: 'Proyecto'),
      hint: const Text('Elige un proyecto'),
      selectedItemBuilder: (_) => [
        for (final option in options.values)
          Text(option.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      ],
      items: [
        for (final MapEntry(key: id, value: option) in options.entries)
          DropdownMenuItem(
            value: id,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    option.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge,
                  ),
                  Text(
                    option.detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
      onChanged: c.busy
          ? null
          : (v) async {
              if (state.membershipEdited &&
                  !await confirm(
                    'Cambiar proyecto',
                    'Se descartará el borrador de permisos y estados de este proyecto.',
                    destructive: true,
                  )) {
                if (mounted) setState(() => c.revision++);
                return;
              }
              if (!widget.canAct() || v == null) return;
              _project = v;
              c.selectMembership(v);
            },
    );
  }

  Widget _roleField(UsersState state, User user) {
    final c = controller;
    final principal = state.roleName(user.roleId);
    return DropdownButtonFormField<String>(
      key: ValueKey('role-${c.revision}'),
      initialValue: c.role,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: 'Rol en este proyecto',
        errorText: c.fieldErrors['rol'],
      ),
      items: [
        DropdownMenuItem(
          value: '',
          child: Text(
            principal.isEmpty ? 'Rol principal' : 'Rol principal ($principal)',
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (c.role.isNotEmpty &&
            !c.roles.any(
              (r) => r.id == c.role && r.name != 'ADMINISTRADOR',
            ))
          DropdownMenuItem(
            value: c.role,
            enabled: false,
            child: const Text(
              'Elige el rol principal u otro rol disponible',
            ),
          ),
        for (final r in c.roles.where((r) => r.name != 'ADMINISTRADOR'))
          DropdownMenuItem(
            value: r.id,
            child: Text(r.name, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: c.busy || c.own || !c.catalogsReady
          ? null
          : (v) => c.changeRole(v!),
    );
  }

  Widget _pauseField() {
    final c = controller;
    final available = c.disponible;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          key: ValueKey(
            'membership-Permitir nuevas asignaciones-${c.revision}',
          ),
          contentPadding: EdgeInsets.zero,
          title: const Text('Permitir nuevas asignaciones'),
          subtitle: switch (available) {
            true => null,
            false => _errorText('En pausa'),
            null => const Text('No disponible'),
          },
          value: available ?? false,
          // Solo un administrador cambia estados, nunca sobre su propia cuenta.
          onChanged:
              c.busy ||
                  c.own ||
                  !widget.canAct() ||
                  !c.catalogsReady ||
                  !c.roleValid ||
                  available == null
              ? null
              : (v) => c.setMembershipState(disponible: v),
        ),
        if (c.fieldErrors['disponible'] case final error?) _errorText(error),
      ],
    );
  }

  List<Widget> _projects(UsersState state, User user) {
    final c = controller;
    final options = _projectOptions(state);
    final project = options.containsKey(_project) ? _project : null;
    final roleProblem = !c.catalogsReady
        ? 'Faltan roles o permisos. Recarga la lista antes de guardar.'
        : !c.roleValid && c.role.isEmpty
        ? 'El rol principal de esta persona no es válido. Cámbialo en Datos personales.'
        : null;
    final assigned = c.membership != null;
    return [
      _form([
        _heading('Proyectos y permisos'),
        if (c.own)
          _lockNote('No puedes cambiar tus propios proyectos, rol ni permisos.'),
        if (options.isNotEmpty)
          _projectSelector(state, user, options, project),
        if (project == null && state.memberships.isEmpty) ...[
          if (options.isNotEmpty) const SizedBox(height: 8),
          Text(
            'Sin proyectos asignados.',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (project != null) ...[
          if (!assigned) ...[
            const SizedBox(height: 16),
            const Text('Esta persona no está asignada a este proyecto.'),
          ],
          SizedBox(height: assigned ? 24 : 16),
          if (roleProblem != null) ...[
            _errorText(roleProblem),
            const SizedBox(height: 12),
          ],
          if (assigned)
            AccountFieldGrid(children: [_roleField(state, user), _pauseField()])
          else ...[
            _roleField(state, user),
            const SizedBox(height: 16),
            _feedback(state, UsersSurface.membership),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                onPressed: c.busy || c.own || !c.catalogsReady || !c.roleValid
                    ? null
                    : () => _assign(user, project),
                child: const Text('Asignar a este proyecto'),
              ),
            ),
          ],
        ],
      ]),
      if (project != null && assigned) ...[
        const SizedBox(height: 32),
        Text('Permisos', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 12),
        for (final f in ['permisos_adicionales', 'permisos_revocados'])
          if (c.fieldErrors[f] != null)
            _errorText(
              '${f == 'permisos_adicionales' ? 'Permisos adicionales' : 'Permisos revocados'}: ${c.fieldErrors[f]}',
            ),
        _permissionsTable(),
        if (!c.own) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: c.busy ? null : _restore,
              child: const Text('Restaurar herencia'),
            ),
          ),
        ],
        const SizedBox(height: 24),
        _feedback(state, UsersSurface.membership),
        if (!c.own)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            runSpacing: 12,
            children: [
              FilledButton.icon(
                key: const Key('save-membership'),
                onPressed:
                    c.busy ||
                        !widget.canAct() ||
                        !c.catalogsReady ||
                        !c.roleValid
                    ? null
                    : _saveMembership,
                icon: const Icon(Icons.save_outlined),
                label: const Text('Guardar cambios del proyecto'),
              ),
              OutlinedButton.icon(
                style: ActionStyles.destructiveOutlined,
                onPressed: c.busy || !widget.canAct() ? null : _unassign,
                icon: const Icon(Icons.person_remove_outlined),
                label: const Text('Desasignar de este proyecto'),
              ),
            ],
          ),
      ],
    ];
  }

  Future<void> _assign(User user, String projectId) async {
    final c = controller;
    final projectName = c.projects.firstWhere((p) => p.id == projectId).name;
    if (await confirm(
      'Asignar usuario al proyecto',
      '¿Asignar ${fullName(user)} (${user.username}) a $projectName?',
    )) {
      await c.assignMembership(projectId);
    }
  }

  Future<void> _restore() async {
    if (await confirm(
      'Restaurar herencia',
      'Al guardar se quitarán los permisos adicionales y revocados. Se usarán los permisos del rol.',
      destructive: true,
    )) {
      controller.restore();
    }
  }

  Future<void> _unassign() async {
    final c = controller;
    if (!await confirm(
      'Desasignar de este proyecto',
      'Perderá su rol y sus permisos en este proyecto. Su cuenta y sus otros proyectos no cambian. ¿Desasignar?',
      destructive: true,
    )) {
      return;
    }
    if (!await c.unassignMembership()) return;
    // La página se queda en el proyecto, ahora sin asignar; sus campos empiezan
    // de cero.
    c.revision++;
    await c.load();
  }

  Widget _permissionsTable() {
    final c = controller;
    final permissionsKnown = c.catalogsReady && c.roleValid;
    return LayoutBuilder(
      builder: (context, constraints) => Scrollbar(
        controller: _permissionsScroll,
        thumbVisibility: true,
        child: SingleChildScrollView(
          controller: _permissionsScroll,
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: DataTable(
              headingRowColor: WidgetStatePropertyAll(
                Theme.of(context).colorScheme.primaryContainer,
              ),
              horizontalMargin: 12,
              columnSpacing: 16,
              dataRowMinHeight: 56,
              dataRowMaxHeight:
                  72 *
                  (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(
                    1.0,
                    double.infinity,
                  ),
              columns: const [
                DataColumn(label: SizedBox(width: 190, child: Text('Permiso'))),
                DataColumn(label: Text('Origen')),
                DataColumn(label: Text('Excepción')),
                DataColumn(label: Text('Resultado')),
              ],
              rows: [
                for (final permission in c.permissions)
                  DataRow(
                    cells: [
                      DataCell(
                        SizedBox(
                          width: 190,
                          child: Tooltip(
                            message: [
                              permission.name,
                              permission.code,
                            ].where((value) => value.isNotEmpty).join(' · '),
                            child: Text(
                              permission.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
                      DataCell(
                        Text(
                          !permissionsKnown
                              ? 'No disponible'
                              : c.inherited.contains(permission.id)
                              ? 'Heredado del rol'
                              : 'No heredado',
                        ),
                      ),
                      DataCell(
                        DropdownButton<PermissionOverride>(
                          key: ValueKey('permission-override-${permission.id}'),
                          value: c.denials.contains(permission.id)
                              ? PermissionOverride.deny
                              : c.grants.contains(permission.id)
                              ? PermissionOverride.allow
                              : PermissionOverride.inherit,
                          items: const [
                            DropdownMenuItem(
                              value: PermissionOverride.inherit,
                              child: Text('Heredar'),
                            ),
                            DropdownMenuItem(
                              value: PermissionOverride.allow,
                              child: Text('Permitir'),
                            ),
                            DropdownMenuItem(
                              value: PermissionOverride.deny,
                              child: Text('Denegar'),
                            ),
                          ],
                          onChanged: c.busy || c.own || !c.catalogsReady
                              ? null
                              : (v) => c.setOverride(permission.id, v!),
                        ),
                      ),
                      DataCell(
                        Text(
                          !permissionsKnown
                              ? 'No disponible'
                              : c.effective.contains(permission.id)
                              ? 'Permitido'
                              : 'Denegado',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: !permissionsKnown
                                ? Theme.of(context).colorScheme.onSurfaceVariant
                                : c.effective.contains(permission.id)
                                ? Theme.of(context).colorScheme.primary
                                : Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
