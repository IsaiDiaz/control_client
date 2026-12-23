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
    final eligible = candidates
        .where(
          (u) =>
              [
                u.username,
                u.document,
                fullName(u),
                state.roleName(u.roleId),
              ].any(
                (text) =>
                    text.toLowerCase().contains(query.trim().toLowerCase()),
              ),
        )
        .toList();
    return AlertDialog(
      key: const Key('users-picker'),
      backgroundColor: colors.surface,
      elevation: 0,
      shape: Theme.of(context).cardTheme.shape,
      title: const Text('Agregar usuarios'),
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
              TextField(
                decoration: const InputDecoration(
                  labelText: 'Buscar usuarios elegibles',
                ),
                onChanged: (value) => setState(() => query = value),
              ),
              CheckboxListTile(
                key: const Key('select-all-eligible'),
                title: const Text('Seleccionar todos'),
                subtitle: const Text(
                  'Incluye también a quienes no aparecen en la búsqueda.',
                ),
                value:
                    candidates.isNotEmpty &&
                    candidates.every((u) => state.bulkSelection.contains(u.id)),
                onChanged: state.busy
                    ? null
                    : (value) => value == true
                          ? controller.selectAllEligible(
                              targetProjectId: widget.targetProjectId,
                            )
                          : controller.clearBulk(),
              ),
              Text('Seleccionados: ${state.bulkSelection.length}'),
              FeedbackBand(
                state.feedback[UsersSurface.picker],
                onDismiss: () =>
                    controller.dismissFeedback(UsersSurface.picker),
                padding: 8,
              ),
              SizedBox(
                height: 200,
                child: ListView.builder(
                  itemCount: eligible.length,
                  itemBuilder: (context, index) {
                    final user = eligible[index];
                    return CheckboxListTile(
                      key: ValueKey('eligible-${user.id}'),
                      title: Text(
                        fullName(user).isEmpty
                            ? user.username
                            : fullName(user),
                      ),
                      subtitle: Text(user.username),
                      value: state.bulkSelection.contains(user.id),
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
          onPressed: state.saving ? null : () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
          onPressed:
              state.busy ||
                  loadError != null ||
                  state.bulkSelection.isEmpty ||
                  !widget.canAct()
              ? null
              : () async {
                  final confirmed = await showConfirmationDialog(
                    context: context,
                    title: 'Confirmar asignación',
                    content:
                        'Usuarios seleccionados: ${state.bulkSelection.length}. '
                        '¿Asignarlos a «${project?.name ?? 'Proyecto seleccionado'}»? Se omitirán quienes ya estén asignados.',
                    cancelLabel: 'Cancelar',
                    confirmLabel: 'Confirmar',
                  );
                  if (confirmed == true && widget.canAct()) {
                    if (await controller.assignSelected(
                          targetProjectId: widget.targetProjectId,
                        ) &&
                        context.mounted) {
                      Navigator.pop(context, true);
                    }
                  }
                },
          child: Text('Confirmar (${state.bulkSelection.length})'),
        ),
      ],
    );
  }
}
