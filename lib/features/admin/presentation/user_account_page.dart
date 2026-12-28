import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/account_field_grid.dart';
import '../../../shared/widgets/confirmation_dialog.dart';
import '../../../shared/widgets/feedback_band.dart';
import '../../account/application/account_controller.dart';
import '../../account/presentation/own_password_dialog.dart';
import '../../account/presentation/username_change_dialog.dart';
import '../application/users_controller.dart';
import '../data/user_service.dart';
import 'user_memberships_summary.dart';

enum _Section {
  data('Datos'),
  access('Acceso'),
  projects('Proyectos y permisos');

  const _Section(this.title);
  final String title;
}

/// La cuenta seleccionada en Usuarios. El borrador vive en [usersProvider];
/// aquí solo están la contraseña escrita y el proyecto elegido.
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

class _UserAccountPageState extends ConsumerState<UserAccountPage>
    with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: _Section.values.length, vsync: this);
  final _permissionsScroll = ScrollController();
  final _passwordForm = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _passwordConfirm = TextEditingController();
  // A draft kept after losing the connection comes back with its project.
  late String? _project = controller.membership?.projectId;

  NotifierProvider<UsersController, UsersState> get _users =>
      usersProvider(widget.session);
  UsersController get controller => ref.read(_users.notifier);

  /// False while closing: a pop would then remove the page underneath.
  bool get _isCurrent =>
      mounted && (ModalRoute.of(context)?.isCurrent ?? false);

  @override
  void initState() {
    super.initState();
    _tabs.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _tabs.dispose();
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
    bool destructive = false,
  }) async =>
      await showConfirmationDialog(
            context: context,
            title: title,
            content: text,
            cancelLabel: 'Cancelar',
            confirmLabel: 'Confirmar',
            confirmEnabled: widget.canAct(),
            destructive: destructive,
          ) ==
          true &&
      widget.canAct();

  List<_Section> _unsaved(UsersState state) => [
    if (state.identityEdited) _Section.data,
    if (_password.text.isNotEmpty || _passwordConfirm.text.isNotEmpty)
      _Section.access,
    if (state.membershipEdited) _Section.projects,
  ];

  Future<void> _confirmLeave() async {
    final sections = _unsaved(ref.read(_users)).map((s) => s.title).join(', ');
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
    final colors = Theme.of(context).colorScheme;
    final section = _Section.values[_tabs.index];
    final unsaved = _unsaved(state);
    final scale = (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(
      1.0,
      1.34, // The app bar does not scale its title further.
    );
    return PopScope(
      canPop: unsaved.isEmpty,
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
          toolbarHeight: 64 * scale,
          title: user == null
              ? null
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      state.directoryLabel(user, UsersColumn.name),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      // Role first: a long username is what gets cut.
                      '${state.directoryLabel(user, UsersColumn.role)} · ${user.username}',
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(color: colors.onPrimary),
                    ),
                  ],
                ),
          bottom: user == null
              ? null
              : TabBar(
                  controller: _tabs,
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  labelColor: colors.onPrimary,
                  unselectedLabelColor: colors.onPrimary,
                  indicatorColor: colors.secondary,
                  tabs: [
                    for (final section in _Section.values)
                      Tab(text: section.title),
                  ],
                ),
        ),
        body: user == null
            ? const Center(child: Text('No se pudo leer la cuenta.'))
            : SafeArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        key: ValueKey(section),
                        padding: const EdgeInsets.all(24),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 860),
                            child: Card(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: switch (section) {
                                    _Section.data => _data(user),
                                    _Section.access => _access(user),
                                    _Section.projects => _projects(state, user),
                                  },
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    _saveBar(state, user, section, unsaved),
                  ],
                ),
              ),
      ),
    );
  }

  /// Siempre visible: resultado, secciones pendientes y Guardar de la sección.
  Widget _saveBar(
    UsersState state,
    User user,
    _Section section,
    List<_Section> unsaved,
  ) {
    final c = controller;
    final (label, save) = switch (section) {
      _Section.data => (
        'Guardar datos',
        !c.editable || c.busy ? null : () => _saveIdentity(user),
      ),
      _Section.access when c.own => (
        'Cambiar mi contraseña',
        !c.editable || c.busy || !widget.canAct() ? null : _changeOwnPassword,
      ),
      _Section.access => (
        'Guardar contraseña',
        !c.editable || c.busy || !widget.canAct()
            ? null
            : () => _savePassword(user, reset: false),
      ),
      _Section.projects => (
        'Guardar permisos y estados del proyecto',
        c.membership == null ||
                c.busy ||
                c.own ||
                !widget.canAct() ||
                !c.catalogsReady ||
                !c.roleValid
            ? null
            : c.saveMembership,
      ),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(top: Divider.createBorderSide(context)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final surface in [
              UsersSurface.account,
              UsersSurface.credentials,
            ])
              FeedbackBand(
                state.feedback[surface],
                onDismiss: () => c.dismissFeedback(surface),
                padding: 6,
              ),
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 16,
              runSpacing: 8,
              children: [
                if (unsaved.isNotEmpty)
                  Text(
                    'Sin guardar: ${unsaved.map((s) => s.title).join(', ')}',
                  ),
                FilledButton(onPressed: save, child: Text(label)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _saveIdentity(User user) async {
    // The save itself can close this page: own changes make AccessPage verify
    // access again. Nothing after the request may need the page.
    final c = controller;
    final container = ProviderScope.containerOf(context, listen: false);
    final navigator = Navigator.of(context);
    final account = ref.read(accountProvider(widget.session));
    final username = c.draft['nombre_usuario']?.trim() ?? user.username;
    final confirmed =
        c.own && username.isNotEmpty && username != user.username
        ? await confirmUsernameChange(context, username) && widget.canAct()
        : await confirm(
            'Cambio global',
            'La identidad y, si corresponde, el rol principal cambiarán en todos los proyectos. Cambiar el CI no cambia la contraseña. ¿Guardar?',
          );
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
      // The login screen is the first route: any page on top would hide it.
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
    // Restablecer al CI needs no input; a new password is checked per field.
    if (!reset && !_passwordForm.currentState!.validate()) return;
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
      // Emptying the fields is not a mistake to mark.
      _passwordForm.currentState?.reset();
    });
  }

  List<Widget> _data(User user) {
    final c = controller;
    return [
      if (!c.editable || c.own)
        Text(
          'Rol principal: ${c.roles.where((r) => r.id == user.roleId).map((r) => r.name).where((name) => name.isNotEmpty).firstOrNull ?? 'No disponible'}',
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
        ),
      if (!c.editable)
        const Text('Solo lectura: cuenta administradora protegida.'),
      const SizedBox(height: 20),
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
        ],
      ),
    ];
  }

  List<Widget> _access(User user) {
    final c = controller;
    if (!c.editable) {
      return const [Text('Solo lectura: cuenta administradora protegida.')];
    }
    if (c.own) {
      return const [
        Text(
          'Para cambiar tu contraseña necesitas la actual. Al cambiarla se cerrará tu sesión.',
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
      decoration: InputDecoration(labelText: label),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: validator,
      onChanged: (_) => setState(() {}),
    );
    return [
      Form(
        key: _passwordForm,
        child: Column(
          children: [
            input('Nueva contraseña', _password, validateNewPassword),
            const SizedBox(height: 16),
            input(
              'Confirmar contraseña',
              _passwordConfirm,
              (value) => validatePasswordConfirm(value, _password.text),
            ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          style: ActionStyles.destructiveText,
          onPressed: c.busy || !widget.canAct()
              ? null
              : () => _savePassword(user, reset: true),
          child: const Text('Restablecer al CI'),
        ),
      ),
    ];
  }

  /// Estados de la membresía: texto además del interruptor; nulo es «no recibido».
  List<Widget> _membershipStates(UsersController c) {
    Widget state(
      String label,
      bool? value,
      Object? saved,
      String yes,
      String no,
      void Function(bool) set,
    ) {
      final colors = Theme.of(context).colorScheme;
      return SwitchListTile(
        key: ValueKey('membership-$label-${c.revision}'),
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        subtitle: Text(
          value == null
              ? 'No disponible'
              : '${value ? yes : no}${value != saved ? ' · Sin guardar' : ''}',
          style: TextStyle(
            color: value == false
                ? colors.error
                : value == true
                ? FeedbackColors.success
                : colors.onSurface,
            fontWeight: FontWeight.bold,
          ),
        ),
        value: value ?? false,
        // Solo un administrador cambia estados, nunca sobre su propia cuenta.
        onChanged:
            c.busy ||
                c.own ||
                !widget.canAct() ||
                !c.catalogsReady ||
                !c.roleValid ||
                value == null
            ? null
            : set,
      );
    }

    return [
      const SizedBox(height: 20),
      state(
        'Permitir nuevas asignaciones',
        c.disponible,
        c.membership?.available,
        'SIN PAUSA',
        'EN PAUSA',
        (v) => c.setMembershipState(disponible: v),
      ),
      if (c.fieldErrors['disponible'] != null)
        Text(
          c.fieldErrors['disponible']!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
    ];
  }

  List<Widget> _projects(UsersState state, User user) {
    final c = controller;
    final permissionsKnown = c.catalogsReady && c.roleValid;
    return [
      UserMembershipsSummary(state: state),
      const SizedBox(height: 24),
      DropdownButtonFormField<String>(
        key: ValueKey('project-${user.id}-${c.revision}'),
        initialValue: _project,
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: 'Proyecto para asignación y permisos',
        ),
        items: [
          for (final p in c.projects)
            DropdownMenuItem(
              value: p.id,
              child: Text(p.name, overflow: TextOverflow.ellipsis),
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
      ),
      if (_project != null && c.membership == null)
        const Text('El usuario no está asignado a este proyecto.'),
      if (_project != null) ...[
        const SizedBox(height: 24),
        if (c.membership != null)
          Text(
            'Rol en este proyecto: ${state.membershipRoleLabel(c.membership!)}',
          ),
        const SizedBox(height: 12),
        if (!c.catalogsReady || !c.roleValid)
          const Text(
            'Faltan roles o permisos. Recarga la lista antes de guardar.',
          ),
        DropdownButtonFormField<String>(
          key: ValueKey('role-${c.revision}'),
          initialValue: c.role,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: 'Rol alternativo del proyecto',
            errorText: c.fieldErrors['rol'],
          ),
          items: [
            const DropdownMenuItem(
              value: '',
              child: Text('Heredar rol principal'),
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
        ),
        if (c.membership != null) ..._membershipStates(c),
        if (c.membership == null) ...[
          const SizedBox(height: 16),
          FilledButton(
            onPressed: c.busy || c.own || !c.catalogsReady || !c.roleValid
                ? null
                : () async {
                    final projectId = _project!;
                    final projectName = c.projects
                        .firstWhere((p) => p.id == projectId)
                        .name;
                    final name = fullName(user);
                    if (await confirm(
                          'Asignar usuario al proyecto',
                          '¿Asignar $name (${user.username}) a $projectName? La cuenta global no cambia.',
                        ) &&
                        widget.canAct()) {
                      await c.assignMembership(projectId);
                    }
                  },
            child: const Text('Asignar a este proyecto'),
          ),
        ],
      ],
      if (c.membership != null) ...[
        const SizedBox(height: 24),
        OutlinedButton.icon(
          style: ActionStyles.destructiveOutlined,
          onPressed: c.busy || c.own || !widget.canAct()
              ? null
              : () async {
                  if (!await confirm(
                        'Desasignar de este proyecto',
                        'Se quitará al usuario solo de este proyecto. Perderá aquí su rol alternativo, los permisos adicionales y revocados y sus estados. Se conservarán la cuenta y los demás proyectos. ¿Desasignar?',
                        destructive: true,
                      ) ||
                      !widget.canAct()) {
                    return;
                  }
                  if (!await c.unassignMembership()) return;
                  // Stay when leaving would lose other unsaved changes.
                  if (_isCurrent && _unsaved(ref.read(_users)).isEmpty) {
                    _close();
                  }
                  await c.load();
                },
          icon: const Icon(Icons.person_remove_outlined),
          label: const Text('Desasignar de este proyecto'),
        ),
        const SizedBox(height: 24),
        Text('Permisos', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 12),
        for (final f in ['permisos_adicionales', 'permisos_revocados'])
          if (c.fieldErrors[f] != null)
            Text(
              '${f == 'permisos_adicionales' ? 'Permisos adicionales' : 'Permisos revocados'}: ${c.fieldErrors[f]}',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        Scrollbar(
          controller: _permissionsScroll,
          thumbVisibility: true,
          child: SingleChildScrollView(
            controller: _permissionsScroll,
            scrollDirection: Axis.horizontal,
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
        const SizedBox(height: 16),
        TextButton(
          onPressed: c.busy || c.own
              ? null
              : () async {
                  if (await confirm(
                        'Restaurar herencia',
                        'Al guardar se quitarán los permisos adicionales y revocados. Se usarán los permisos del rol.',
                        destructive: true,
                      ) &&
                      widget.canAct()) {
                    c.restore();
                  }
                },
          child: const Text('Restaurar herencia'),
        ),
      ],
    ];
  }
}
