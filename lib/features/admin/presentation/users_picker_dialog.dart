import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/app_providers.dart';
import '../../../shared/widgets/confirmation_dialog.dart';
import '../../../shared/widgets/feedback_band.dart';
import '../../../shared/widgets/mosaic_loader.dart';
import '../application/users_controller.dart';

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
  // Until the result is on screen; closing earlier would drop the rest.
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
    // The only list on screen: rows, bulk selection and counts all use it.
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
        title: const Text('Agregar personas'),
        content: SizedBox(
          width: 620,
          height: MediaQuery.sizeOf(context).height * .55,
          child: status ?? SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Destino: ${project?.name ?? 'No disponible'}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 16),
                if (candidates.isNotEmpty) ...[
                  _filters(state, roleId),
                  CheckboxListTile(
                    key: const Key('select-visible'),
                    title: Text(
                      visible.length == 1
                          ? 'Seleccionar 1 visible'
                          : 'Seleccionar los ${visible.length} visibles',
                    ),
                    value:
                        visible.isNotEmpty && selected.containsAll(visibleIds),
                    onChanged: state.busy || visible.isEmpty
                        ? null
                        : (value) => controller.setBulk(
                            visibleIds,
                            selected: value == true,
                            targetProjectId: widget.targetProjectId,
                          ),
                  ),
                  Text(
                    'Seleccionados: ${selected.length}'
                    '${hidden == 0 ? '' : ' · $hidden no ${hidden == 1 ? 'visible' : 'visibles'} con el filtro actual'}',
                  ),
                ],
                FeedbackBand(
                  state.feedback[UsersSurface.picker],
                  onDismiss: () =>
                      controller.dismissFeedback(UsersSurface.picker),
                  padding: 8,
                ),
                SizedBox(
                  height: 200,
                  child: visible.isEmpty
                      ? Center(
                          child: Text(
                            state.census.isEmpty
                                ? 'No hay personas por asignar. Aún no hay '
                                      'cuentas creadas.'
                                : candidates.isEmpty
                                ? 'No hay personas por asignar. Todas las '
                                      'cuentas ya pertenecen a este proyecto.'
                                : 'Ninguna persona coincide con la búsqueda o '
                                      'el rol.',
                            textAlign: TextAlign.center,
                          ),
                        )
                      : ListView.builder(
                          itemCount: visible.length,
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
              ],
            ),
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
                      // Access or session lost: the dialog was already closed.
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

  Widget _filters(UsersState state, String roleId) {
    // Initial values restore both fields after a reload replaces the content.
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
