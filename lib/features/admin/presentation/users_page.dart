import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pocketbase/pocketbase.dart';

import '../../../shared/widgets/cube_mark.dart';
import '../../../core/app_providers.dart';

import '../application/users_controller.dart';
import '../data/user_service.dart';
import 'user_preview_dialog.dart';
import 'users_directory.dart';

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
  final _inspectorScroll = ScrollController();
  final _permissionsScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) controller.initialize();
    });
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
              child: const Text('Cancelar'),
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
  void dispose() {
    _inspectorScroll.dispose();
    _permissionsScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(usersProvider(widget.session));
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 1000;
            final minimum =
                500 * MediaQuery.textScalerOf(context).scale(14) / 14;
            final height = (constraints.maxHeight - 300).clamp(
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
                      _summary(),
                      const SizedBox(height: 16),
                      _toolbar(),
                      const SizedBox(height: 12),
                      if (controller.error != null)
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            controller.error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      if (controller.message != null)
                        Semantics(
                          liveRegion: true,
                          child: Text(controller.message!),
                        ),
                      const SizedBox(height: 12),
                      if (wide)
                        SizedBox(
                          height: height,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                flex: 6,
                                child: UsersDirectory(
                                  state: state,
                                  onQuery: controller.query,
                                  onFilter: controller.filter,
                                  onPage: (page) =>
                                      controller.load(targetPage: page),
                                  onSelect: _selectUser,
                                  scope: _scope,
                                ),
                              ),
                              const SizedBox(width: 20),
                              Expanded(flex: 5, child: _inspector()),
                            ],
                          ),
                        )
                      else ...[
                        SizedBox(
                          height: height,
                          child: UsersDirectory(
                            state: state,
                            onQuery: controller.query,
                            onFilter: controller.filter,
                            onPage: (page) => controller.load(targetPage: page),
                            onSelect: _selectUser,
                            scope: _scope,
                          ),
                        ),
                        const SizedBox(height: 20),
                        SizedBox(height: 700, child: _inspector()),
                      ],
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

  String get _scope {
    final source = controller.projectFilter == null
        ? 'Consulta global'
        : 'Proyecto: ${controller.projects.where((p) => p.id == controller.projectFilter).map((p) => p.getStringValue('nombre_proyecto')).firstOrNull ?? 'No disponible'}';
    return controller.search.isEmpty
        ? source
        : '$source · búsqueda literal activa';
  }

  Future<void> _preview(UserPreview preview) => showDialog<void>(
    context: context,
    builder: (_) => UserPreviewDialog(
      preview: preview,
      roles: List.of(controller.roles),
      users: List.of(controller.users),
      duplicateDocuments: controller.duplicateDocumentsOnPage,
      scope: _scope,
      pageLoaded: controller.totalItems != null,
      user: controller.selected,
      membership: controller.membership,
    ),
  );

  Future<void> _selectUser(RecordModel user) async {
    if (controller.busy || controller.selected?.id == user.id) return;
    if (controller.selected != null &&
        !await confirm(
          'Cambiar cuenta',
          'Se descartará el borrador de la cuenta seleccionada.',
        )) {
      return;
    }
    if (!_canAct) return;
    project = null;
    await controller.select(user);
    if (mounted && _inspectorScroll.hasClients) _inspectorScroll.jumpTo(0);
  }

  Widget _section(String title, String subtitle) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const CubeMark(size: 24),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _header() {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: colors.primary,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          CubeMark(size: 56, color: colors.onPrimary),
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
                const SizedBox(height: 6),
                Text(
                  'Cuentas globales. Proyectos, roles y excepciones sin perder la identidad de cada persona.',
                  style: TextStyle(color: colors.onPrimary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _metric(String label, String value) => Container(
    width: 178,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      children: [
        const CubeMark(size: 30),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(value, style: Theme.of(context).textTheme.titleLarge),
              Text(label, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _summary() => Wrap(
    spacing: 12,
    runSpacing: 12,
    children: [
      _metric(
        'Resultados de consulta',
        controller.totalItems?.toString() ?? 'Sin datos',
      ),
      _metric(
        'En esta página',
        controller.totalItems == null
            ? 'Sin datos'
            : '${controller.users.length}',
      ),
      _metric(
        'CI repetidos · página',
        controller.totalItems == null
            ? 'Sin datos'
            : '${controller.duplicateDocumentsOnPage.length}',
      ),
      _metric(
        'Membresías seleccionadas',
        controller.selected == null
            ? 'Sin datos'
            : '${controller.memberships.length}',
      ),
    ],
  );

  Widget _toolbar() => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      FilledButton.icon(
        onPressed: controller.busy ? null : controller.initialize,
        icon: const Icon(Icons.refresh),
        label: const Text('Recargar'),
      ),
      for (final preview in [
        UserPreview.create,
        UserPreview.importExcel,
        UserPreview.exportExcel,
        UserPreview.integrity,
        UserPreview.notifications,
      ])
        OutlinedButton.icon(
          onPressed: () => _preview(preview),
          icon: Icon(preview.icon),
          label: Text('${preview.title} · Vista previa'),
        ),
    ],
  );

  Widget _inspector() => Scrollbar(
    key: const Key('user-inspector'),
    controller: _inspectorScroll,
    thumbVisibility: true,
    child: SingleChildScrollView(
      controller: _inspectorScroll,
      child: controller.selected != null
          ? _detail()
          : Card(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _section(
                      'Inspector de cuenta',
                      'IDENTIDAD / MEMBRESÍAS / ACCESOS',
                    ),
                    const SizedBox(height: 28),
                    const CubeMark(size: 80),
                    const SizedBox(height: 24),
                    Text(
                      'Selecciona una cuenta',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Abre una fila del directorio para editar los nombres globales, asignar proyectos y revisar permisos efectivos.',
                    ),
                    const Divider(height: 32),
                    const Text(
                      '01  Cuenta global\n\n02  Membresías de proyecto\n\n03  Herencia y excepciones',
                    ),
                    const SizedBox(height: 24),
                    const Text(
                      'Las herramientas marcadas Vista previa aún no crean cuentas, procesan Excel ni cambian estados o credenciales.',
                    ),
                  ],
                ),
              ),
            ),
    ),
  );

  Widget _detail() {
    final c = controller;
    final user = c.selected!;
    final permissionsKnown = c.catalogsReady && c.roleValid;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _section(
              'Cuenta global',
              'IDENTIDAD · los cambios afectan a todos los proyectos',
            ),
            Text(
              identityFields
                  .map(user.getStringValue)
                  .where((s) => s.isNotEmpty)
                  .join(' '),
              style: Theme.of(context).textTheme.titleLarge,
            ),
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
                for (final preview in [
                  UserPreview.editor,
                  UserPreview.states,
                  UserPreview.credentials,
                ])
                  OutlinedButton.icon(
                    onPressed: () => _preview(preview),
                    icon: Icon(preview.icon),
                    label: Text('${preview.title} · Vista previa'),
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
            _section(
              'Membresías',
              'PROYECTO · asignación y excepciones locales',
            ),
            for (final m in c.memberships)
              Text(
                'Proyecto: ${c.projects.where((p) => p.id == m.getStringValue('proyecto')).map((p) => p.getStringValue('nombre_proyecto')).firstOrNull ?? m.getStringValue('proyecto')}',
              ),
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
              const Text(
                'Sin membresía seleccionada en este proyecto. Puedes asignar esta cuenta existente; no se creará otra cuenta.',
              ),
            if (project != null) ...[
              const SizedBox(height: 16),
              const Text(
                'El rol vacío hereda el principal. Cambiar rol conserva todas las excepciones. No modifica el rol principal ni los permisos compartidos.',
              ),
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
              if (c.membership != null) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final field in [
                      'incluido',
                      'habilitado',
                      'disponible',
                    ])
                      Chip(
                        label: Text(
                          '$field: ${c.membership!.data[field] is bool ? (c.membership!.data[field] == true ? 'Sí' : 'No') : 'No disponible'}',
                        ),
                      ),
                  ],
                ),
                const Text(
                  'Valores recibidos de membresía; no definen por sí solos el acceso de cuenta. Modificación de estados pendiente.',
                ),
              ],
              if (c.membership == null)
                FilledButton(
                  onPressed: c.busy || !c.catalogsReady || !c.roleValid
                      ? null
                      : () async {
                          final projectId = project!;
                          final projectName = c.projects
                              .firstWhere((p) => p.id == projectId)
                              .getStringValue('nombre_proyecto');
                          final name = identityFields
                              .map(user.getStringValue)
                              .where((s) => s.isNotEmpty)
                              .join(' ');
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
              _section(
                'Permisos efectivos',
                'La denegación prevalece. Cambiar rol conserva las excepciones.',
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  Chip(
                    label: Text(
                      permissionsKnown
                          ? '${c.inherited.length} heredados'
                          : 'Heredados: No disponible',
                    ),
                  ),
                  Chip(label: Text('${c.grants.length} permitidos explícitos')),
                  Chip(label: Text('${c.denials.length} denegados explícitos')),
                ],
              ),
              for (final f in ['permisos_adicionales', 'permisos_revocados'])
                if (c.fieldErrors[f] != null)
                  Text(
                    '$f: ${c.fieldErrors[f]}',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              const Text(
                'Desliza la matriz para ver origen, excepción y resultado. Nombres e IDs del catálogo real.',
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
        ),
      ),
    );
  }
}
