import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pocketbase/pocketbase.dart';

import '../../../shared/widgets/mosaic_mark.dart';
import '../../../core/app_providers.dart';

import '../application/users_controller.dart';
import '../data/user_service.dart';
import 'users_directory.dart';
import 'user_memberships_summary.dart';
import 'users_summary.dart';
import 'users_picker_dialog.dart';
import 'create_user_dialog.dart';

/// Acciones previstas en el gestor original que aún no tienen lógica.
const _pending = 'Aún no disponible';

class UsersPage extends ConsumerStatefulWidget {
  const UsersPage({super.key, required this.session});
  final SessionKey session;
  @override
  ConsumerState<UsersPage> createState() => _UsersPageState();
}

class _UsersPageState extends ConsumerState<UsersPage> {
  UsersController get controller =>
      ref.read(usersProvider(widget.session).notifier);
  bool get _canAct =>
      mounted &&
      ref.read(currentSessionProvider) == widget.session &&
      (ref.read(userServiceProvider(widget.session)).canWrite?.call() ?? true);
  String? project;
  final _permissionsScroll = ScrollController();
  bool _accountOpen = false;
  late final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) controller.initialize();
    });
  }

  @override
  void dispose() {
    _permissionsScroll.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<bool> confirm(String title, String text) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(
                'Cancelar',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, _canAct),
              child: const Text('Confirmar'),
            ),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(usersProvider(widget.session));
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final minimum =
                500 * MediaQuery.textScalerOf(context).scale(14) / 14;
            final height = (constraints.maxHeight - 420).clamp(
              minimum,
              minimum + 200,
            );
            return SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _header(),
                      const SizedBox(height: 16),
                      UsersSummary(state: state),
                      const SizedBox(height: 16),
                      _searchField(),
                      const SizedBox(height: 12),
                      _toolbar(state),
                      const SizedBox(height: 12),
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
                      if (state.message != null)
                        Semantics(
                          liveRegion: true,
                          child: Text(state.message!),
                        ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: height,
                        child: UsersDirectory(
                          state: state,
                          onGroup: controller.showGroup,
                          onSelect: _selectUser,
                          onOpen: _openUser,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// Abre el panel de la cuenta seleccionada; no ocupa espacio en pantalla.
  Future<void> _openAccount() async {
    if (_accountOpen || !mounted) return;
    _accountOpen = true;
    try {
      await showDialog<void>(
        context: context,
        builder: (context) => UncontrolledProviderScope(
          container: ProviderScope.containerOf(this.context),
          child: Consumer(
            builder: (context, ref, _) {
              final c = ref.watch(usersProvider(widget.session));
              return AlertDialog(
                key: const Key('user-account-panel'),
                constraints: const BoxConstraints(maxWidth: 780),
                title: const Text('Cuenta y permisos'),
                content: SizedBox(
                  width: 680,
                  child: c.selected == null
                      ? const Center(child: Text('No se pudo leer la cuenta.'))
                      : SingleChildScrollView(child: _account()),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(
                      'Cerrar',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      );
    } finally {
      _accountOpen = false;
    }
  }

  Future<void> _selectUser(RecordModel user) async {
    if (controller.busy) return;
    if (controller.selected?.id == user.id) return;
    if (!_canAct) return;
    project = null;
    await controller.select(user);
  }

  Future<void> _openUser(RecordModel user) async {
    if (_accountOpen || controller.busy) return;
    if (controller.selected?.id != user.id) await _selectUser(user);
    if (mounted && controller.selected?.id == user.id) await _openAccount();
  }

  Widget _section(String title) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Text(title, style: Theme.of(context).textTheme.titleMedium),
  );

  Widget _header() {
    final colors = Theme.of(context).colorScheme;
    return Container(
      key: const Key('users-header'),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: colors.primary,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const MosaicMark(size: 56),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'CONTROL / DIRECTORIO',
                  style: Theme.of(context).textTheme.labelMedium
                      ?.copyWith(color: colors.onPrimary, letterSpacing: 2),
                ),
                Text(
                  'Usuarios',
                  style: Theme.of(context).textTheme.headlineMedium
                      ?.copyWith(color: colors.onPrimary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _searchField() => TextField(
    key: const Key('users-search'),
    controller: _search,
    decoration: const InputDecoration(
      labelText: 'Buscar por CI, nombre, usuario o rol',
      prefixIcon: Icon(Icons.search),
    ),
    onChanged: controller.query,
  );

  Widget _toolbar(UsersState state) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      SizedBox(
        width: 260,
        child: DropdownButtonFormField<String>(
          key: const Key('directory-project'),
          isExpanded: true,
          initialValue: state.projectFilter ?? '',
          decoration: const InputDecoration(labelText: 'Proyecto'),
          items: [
            if (state.projectFilter == null)
              const DropdownMenuItem(
                value: '',
                child: Text('Elige un proyecto'),
              ),
            for (final p in state.projects)
              DropdownMenuItem(
                value: p.id,
                child: Row(
                  children: [
                    if (p.id == state.currentProject)
                      const Icon(
                        Icons.star,
                        semanticLabel: 'Proyecto actual',
                        size: 18,
                      ),
                    if (p.id == state.currentProject) const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        '${p.getStringValue('nombre_proyecto')}${p.id == state.currentProject ? ' (actual)' : ''}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
          ],
          onChanged: state.busy
              ? null
              : (v) {
                  if (v == null || v.isEmpty) return;
                  controller.filterProject(v);
                },
        ),
      ),
      FilledButton.icon(
        onPressed: state.busy || state.projectFilter == null || !_canAct
            ? null
            : () => showDialog<void>(
                context: context,
                builder: (_) => UncontrolledProviderScope(
                  container: ProviderScope.containerOf(context),
                  child: UsersPickerDialog(
                    session: widget.session,
                    canAct: () => _canAct,
                  ),
                ),
              ).then((_) => controller.clearBulk()),
        icon: const Icon(Icons.group_add_outlined),
        label: const Text('Agregar usuarios'),
      ),
      OutlinedButton.icon(
        onPressed: state.busy || !state.catalogsReady || !_canAct
            ? null
            : () => showDialog<void>(
                context: context,
                builder: (_) => UncontrolledProviderScope(
                  container: ProviderScope.containerOf(context),
                  child: CreateUserDialog(
                    session: widget.session,
                    canAct: () => _canAct,
                  ),
                ),
              ),
        icon: const Icon(Icons.person_add_alt_1_outlined),
        label: const Text('Crear usuario'),
      ),
      for (final action in const [
        ('Importar Excel', Icons.upload_file_outlined),
        ('Exportar Excel', Icons.file_download_outlined),
      ])
        Tooltip(
          message: _pending,
          child: OutlinedButton.icon(
            onPressed: null,
            icon: Icon(action.$2),
            label: Text(action.$1),
          ),
        ),
      OutlinedButton.icon(
        onPressed: state.busy ? null : controller.initialize,
        icon: const Icon(Icons.refresh),
        label: const Text('Recargar'),
      ),
    ],
  );

  /// Panel separado: identidad, asignación a proyectos y permisos.
  Widget _account() {
    final c = controller;
    final user = c.selected!;
    final permissionsKnown = c.catalogsReady && c.roleValid;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (c.error != null)
          Semantics(
            liveRegion: true,
            child: Text(
              c.error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (c.message != null)
          Semantics(liveRegion: true, child: Text(c.message!)),
        _section('Datos personales'),
        Text(fullName(user), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        Text(
          'Usuario: ${user.getStringValue('nombre_usuario').isEmpty ? 'No disponible' : user.getStringValue('nombre_usuario')}',
        ),
        Text(
          'CI: ${user.getStringValue('carnet_identidad').isEmpty ? 'No disponible' : user.getStringValue('carnet_identidad')}',
        ),
        Text(
          'Rol principal: ${c.roles.where((r) => r.id == user.getStringValue('rol')).map((r) => r.getStringValue('nombre_rol')).where((name) => name.isNotEmpty).firstOrNull ?? 'No disponible'}',
        ),
        if (!c.editable)
          const Text('Solo lectura: cuenta propia o administradora.'),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final action in const [
              ('Estados y disponibilidad', Icons.tune),
              ('Credenciales', Icons.key_outlined),
            ])
              Tooltip(
                message: _pending,
                child: OutlinedButton.icon(
                  onPressed: null,
                  icon: Icon(action.$2),
                  label: Text(action.$1),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) => Wrap(
            spacing: 12,
            runSpacing: 16,
            children: [
              for (final f in identityFields)
                SizedBox(
                  width: constraints.maxWidth >= 430
                      ? (constraints.maxWidth - 12) / 2
                      : constraints.maxWidth,
                  child: TextFormField(
                    key: ValueKey('${c.revision}-$f'),
                    initialValue: c.draft[f],
                    enabled: c.editable && !c.busy,
                    decoration: InputDecoration(
                      labelText: const {
                        'primer_nombre': 'Primer nombre',
                        'segundo_nombre': 'Segundo nombre',
                        'primer_apellido': 'Primer apellido',
                        'segundo_apellido': 'Segundo apellido',
                      }[f],
                      errorText: c.fieldErrors[f],
                    ),
                    onChanged: (v) => c.editIdentity(f, v),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: !c.editable || c.busy
              ? null
              : () async {
                  if (await confirm(
                        'Cambio global',
                        'Los nombres y apellidos cambiarán en todos los proyectos. ¿Guardar?',
                      ) &&
                      _canAct) {
                    await c.saveIdentity();
                  }
                },
          child: const Text('Guardar nombres y apellidos'),
        ),
        const Divider(height: 32),
        _section('Membresías'),
        UserMembershipsSummary(state: ref.read(usersProvider(widget.session))),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          key: ValueKey('project-${user.id}-${c.revision}'),
          initialValue: project,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Proyecto para membresía y permisos',
          ),
          items: [
            for (final p in c.projects)
              DropdownMenuItem(
                value: p.id,
                child: Text(p.getStringValue('nombre_proyecto')),
              ),
          ],
          onChanged: c.busy
              ? null
              : (v) async {
                  if (project != null &&
                      !await confirm(
                        'Cambiar proyecto',
                        'Se descartará el borrador de permisos de este proyecto.',
                      )) {
                    if (mounted) setState(() => c.revision++);
                    return;
                  }
                  if (!_canAct || v == null) return;
                  project = v;
                  c.selectMembership(v);
                },
        ),
        if (project != null && c.membership == null)
          const Text('Sin membresía en este proyecto.'),
        if (project != null) ...[
          const SizedBox(height: 16),
          if (!c.catalogsReady || !c.roleValid)
            const Text('Catálogo o rol no disponible: guardado bloqueado.'),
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
                    (r) =>
                        r.id == c.role &&
                        r.getStringValue('nombre_rol') != 'ADMINISTRADOR',
                  ))
                DropdownMenuItem(
                  value: c.role,
                  enabled: false,
                  child: const Text(
                    'Rol actual no asignable; elige herencia u otro rol',
                  ),
                ),
              for (final r in c.roles.where(
                (r) => r.getStringValue('nombre_rol') != 'ADMINISTRADOR',
              ))
                DropdownMenuItem(
                  value: r.id,
                  child: Text(r.getStringValue('nombre_rol')),
                ),
            ],
            onChanged: c.busy || !c.catalogsReady
                ? null
                : (v) => c.changeRole(v!),
          ),
          if (c.membership == null)
            FilledButton(
              onPressed: c.busy || !c.catalogsReady || !c.roleValid
                  ? null
                  : () async {
                      final projectId = project!;
                      final projectName = c.projects
                          .firstWhere((p) => p.id == projectId)
                          .getStringValue('nombre_proyecto');
                      final name = fullName(user);
                      if (await confirm(
                            'Asignar usuario al proyecto',
                            '¿Asignar $name (${user.getStringValue('nombre_usuario')}) a $projectName? La cuenta global no cambia.',
                          ) &&
                          _canAct) {
                        await c.assignMembership(projectId);
                      }
                    },
              child: const Text('Asignar a este proyecto'),
            ),
        ],
        if (c.membership != null) ...[
          _section('Permisos'),
          for (final f in ['permisos_adicionales', 'permisos_revocados'])
            if (c.fieldErrors[f] != null)
              Text(
                '$f: ${c.fieldErrors[f]}',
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
                dataRowMaxHeight: 72,
                columns: const [
                  DataColumn(
                    label: SizedBox(width: 190, child: Text('Permiso')),
                  ),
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
                              message: 'ID: ${permission.id}',
                              child: Text(
                                permission.getStringValue('nombre_permiso'),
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
                            key: ValueKey(
                              'permission-override-${permission.id}',
                            ),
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
                            onChanged: c.busy || !c.catalogsReady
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
                                  ? Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant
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
            onPressed: c.busy
                ? null
                : () async {
                    if (await confirm(
                          'Restaurar herencia',
                          'Se limpiarán permisos adicionales y revocados. Se aplica al guardar.',
                        ) &&
                        _canAct) {
                      c.restore();
                    }
                  },
            child: const Text('Restaurar herencia'),
          ),
          FilledButton(
            onPressed: c.busy || !c.catalogsReady || !c.roleValid
                ? null
                : c.saveMembership,
            child: const Text('Guardar permisos de esta membresía'),
          ),
        ],
      ],
    );
  }
}
