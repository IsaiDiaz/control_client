import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/app_providers.dart';
import '../../../shared/widgets/confirmation_dialog.dart';
import '../../../shared/widgets/feedback_band.dart';
import '../../../shared/widgets/mosaic_loader.dart';
import '../application/users_controller.dart';
import '../data/user_service.dart';

class UsersPickerDialog extends ConsumerStatefulWidget {
  const UsersPickerDialog({
    super.key,
    required this.session,
    required this.targetProjectId,
    required this.canAct,
  });
  final SessionKey session;
  final String targetProjectId;
  final bool Function() canAct;

  @override
  ConsumerState<UsersPickerDialog> createState() => _UsersPickerDialogState();
}

class _UsersPickerDialogState extends ConsumerState<UsersPickerDialog> {
  String query = '';
  String role = '';
  // Hasta que el resultado esté en pantalla; cerrar antes dejaría sin asignar
  // a las personas restantes.
  bool _assigning = false;

  @override
  void initState() {
    super.initState();
    // Start after build watches the auto-disposed directory, even on first visit.
    Future.microtask(() {
      if (!mounted) return;
      final users = ref.read(usersProvider(widget.session).notifier);
      users.openPicker();
      if (users.projects.isEmpty || users.listError != null) users.initialize();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(usersProvider(widget.session));
    final controller = ref.read(usersProvider(widget.session).notifier);
    final colors = Theme.of(context).colorScheme;
    final loadError = state.listError;
    Widget? status;
    if (state.loading || (state.total == null && loadError == null)) {
      status = const Center(child: MosaicLoader());
    } else if (loadError != null) {
      status = SingleChildScrollView(
        child: Column(
          children: [
            FeedbackBand(state.feedback[UsersSurface.picker]),
            FeedbackBand(AppFeedback.error(loadError)),
          ],
        ),
      );
    }
    final project = state.projects
        .where((p) => p.id == widget.targetProjectId)
        .firstOrNull;
    final candidates = state.eligibleUsersFor(widget.targetProjectId);
    final roleId = state.roles.any((r) => r.id == role) ? role : '';
    final text = query.trim().toLowerCase();
    // La única lista en pantalla: las filas, la selección masiva y los conteos
    // la usan.
    final visible = [
      for (final u in candidates)
        if ((roleId.isEmpty || u.roleId == roleId) &&
            [
              u.username,
              u.document,
              fullName(u),
              state.roleName(u.roleId),
            ].any((value) => value.toLowerCase().contains(text)))
          u,
    ];
    final visibleIds = {for (final u in visible) u.id};
    final selected = {
      for (final u in candidates)
        if (state.bulkSelection.contains(u.id)) u.id,
    };
    final hidden = selected.difference(visibleIds).length;
    return PopScope(
      canPop: !_assigning,
      child: AlertDialog(
        key: const Key('users-picker'),
        backgroundColor: colors.surface,
        elevation: 0,
        shape: Theme.of(context).cardTheme.shape,
        title: Text(
          'Agregar personas a proyecto: "${project?.name ?? 'No disponible'}"',
        ),
        content: SizedBox(
          width: 620,
          // Todo lo que deje la ventana: el diálogo lo recorta a lo que cabe.
          height: MediaQuery.sizeOf(context).height,
          child:
              status ??
              LayoutBuilder(
                builder: (context, constraints) {
                  final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                  // La lista ocupa el alto libre; en una ventana baja hay
                  // desplazamiento.
                  return SingleChildScrollView(
                    child: SizedBox(
                      height: math.max(constraints.maxHeight, 360 * scale),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (candidates.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            _filters(state, roleId),
                            const SizedBox(height: 16),
                          ],
                          FeedbackBand(
                            state.feedback[UsersSurface.picker],
                            onDismiss: () =>
                                controller.dismissFeedback(UsersSurface.picker),
                            padding: 8,
                          ),
                          Expanded(
                            child: _table(state, candidates, visible, selected),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
        ),
        actions: [
          TextButton(
            style: ActionStyles.cancel,
            onPressed: state.saving || _assigning ? null : () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
            onPressed:
                _assigning ||
                    state.busy ||
                    loadError != null ||
                    selected.isEmpty ||
                    !widget.canAct()
                ? null
                : () async {
                    final confirmed = await showConfirmationDialog(
                      context: context,
                      title: 'Confirmar asignación',
                      content:
                          'Usuarios seleccionados: ${selected.length}. '
                          '${hidden == 0 ? '' : 'De ellos, $hidden ${hidden == 1 ? 'no está visible' : 'no están visibles'} con el filtro actual. '}'
                          '¿Asignarlos a «${project?.name ?? 'Proyecto seleccionado'}»? Se omitirán quienes ya estén asignados.',
                      cancelLabel: 'Cancelar',
                      confirmLabel: 'Confirmar',
                    );
                    if (confirmed == true && widget.canAct()) {
                      setState(() => _assigning = true);
                      var assigned = false;
                      try {
                        assigned = await controller.assignSelected(
                          targetProjectId: widget.targetProjectId,
                        );
                      } finally {
                        if (mounted) setState(() => _assigning = false);
                      }
                      // Se perdió el acceso o la sesión: el diálogo ya se
                      // cerró.
                      if (context.mounted && assigned) {
                        Navigator.pop(context, true);
                      }
                    }
                  },
            child: Text(
              _assigning ? 'Asignando…' : 'Confirmar (${selected.length})',
            ),
          ),
        ],
      ),
    );
  }

  Widget _table(
    UsersState state,
    List<User> candidates,
    List<User> visible,
    Set<String> selected,
  ) {
    if (candidates.isEmpty) {
      return Center(
        child: Text(
          state.census.isEmpty
              ? 'No hay personas por asignar. Aún no hay cuentas creadas.'
              : 'No hay personas por asignar. Todas las cuentas ya pertenecen '
                    'a este proyecto.',
          textAlign: TextAlign.center,
        ),
      );
    }
    final controller = ref.read(usersProvider(widget.session).notifier);
    final colors = Theme.of(context).colorScheme;
    final checked = visible.where((u) => selected.contains(u.id)).length;
    final all = visible.isNotEmpty && checked == visible.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          tileColor: colors.primaryContainer,
          title: const Text('Persona'),
          // Del mismo tamaño que la casilla de cada fila, para compartir su
          // columna.
          trailing: Checkbox(
            key: const Key('select-visible'),
            semanticLabel: 'Seleccionar todos',
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            tristate: true,
            value: all
                ? true
                : checked == 0
                ? false
                : null,
            onChanged: state.busy || visible.isEmpty
                ? null
                : (_) => controller.setBulk(
                    {for (final u in visible) u.id},
                    selected: !all,
                    targetProjectId: widget.targetProjectId,
                  ),
          ),
        ),
        Expanded(
          child: visible.isEmpty
              ? const Center(
                  child: Text(
                    'Ninguna persona coincide con la búsqueda o el rol.',
                    textAlign: TextAlign.center,
                  ),
                )
              : Material(
                  type: MaterialType.transparency,
                  child: ListView.separated(
                    itemCount: visible.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final user = visible[index];
                      final name = fullName(user);
                      return CheckboxListTile(
                        key: ValueKey('eligible-${user.id}'),
                        title: Text(name.isEmpty ? user.username : name),
                        subtitle: Text(
                          '${user.username} · '
                          'Rol: ${state.directoryLabel(user, UsersColumn.role)} · '
                          'CI: ${user.document.isEmpty ? '—' : user.document}',
                        ),
                        value: selected.contains(user.id),
                        onChanged: state.busy
                            ? null
                            : (_) => controller.toggleBulk(
                                user.id,
                                targetProjectId: widget.targetProjectId,
                              ),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }

  Widget _filters(UsersState state, String roleId) {
    // Los valores iniciales restauran ambos campos después de que una recarga
    // reemplaza el contenido.
    final search = TextFormField(
      initialValue: query,
      decoration: const InputDecoration(labelText: 'Buscar usuarios elegibles'),
      onChanged: (value) => setState(() => query = value),
    );
    final roles = DropdownButtonFormField<String>(
      key: const Key('picker-role'),
      isExpanded: true,
      initialValue: roleId,
      decoration: const InputDecoration(labelText: 'Rol'),
      items: [
        const DropdownMenuItem(value: '', child: Text('Todos los roles')),
        for (final item in state.orderedRoles)
          DropdownMenuItem(
            value: item.id,
            child: Text(item.name, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (value) => setState(() => role = value ?? ''),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        return constraints.maxWidth >= 480 * scale
            ? Row(
                spacing: 16,
                children: [
                  Expanded(flex: 3, child: search),
                  Expanded(flex: 2, child: roles),
                ],
              )
            : Column(spacing: 16, children: [search, roles]);
      },
    );
  }
}
