import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../application/users_controller.dart';

class UsersPickerDialog extends ConsumerStatefulWidget {
  const UsersPickerDialog({
    super.key,
    required this.session,
    required this.canAct,
  });
  final SessionKey session;
  final bool Function() canAct;

  @override
  ConsumerState<UsersPickerDialog> createState() => _UsersPickerDialogState();
}

class _UsersPickerDialogState extends ConsumerState<UsersPickerDialog> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(usersProvider(widget.session));
    final controller = ref.read(usersProvider(widget.session).notifier);
    final colors = Theme.of(context).colorScheme;
    final project = state.projects
        .where((p) => p.id == state.projectFilter)
        .firstOrNull;
    final eligible = state.eligibleUsers
        .where(
          (u) =>
              [
                u.getStringValue('nombre_usuario'),
                u.getStringValue('carnet_identidad'),
                fullName(u),
                state.roleName(u.getStringValue('rol')),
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
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Destino: ${project?.getStringValue('nombre_proyecto') ?? 'No disponible'}',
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
                subtitle: const Text('Incluye elegibles fuera de la búsqueda'),
                value:
                    state.eligibleUsers.isNotEmpty &&
                    state.eligibleUsers.every(
                      (u) => state.bulkSelection.contains(u.id),
                    ),
                onChanged: state.busy
                    ? null
                    : (value) => value == true
                          ? controller.selectAllEligible()
                          : controller.clearBulk(),
              ),
              Text('Seleccionados: ${state.bulkSelection.length}'),
              if (state.error != null)
                Text(state.error!, style: TextStyle(color: colors.error)),
              if (state.message != null) Text(state.message!),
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
                            ? user.getStringValue('nombre_usuario')
                            : fullName(user),
                      ),
                      subtitle: Text(user.getStringValue('nombre_usuario')),
                      value: state.bulkSelection.contains(user.id),
                      onChanged: state.busy
                          ? null
                          : (_) => controller.toggleBulk(user.id),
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
          onPressed: state.busy ? null : () => Navigator.pop(context),
          child: Text(
            'Cancelar',
            style: TextStyle(
              color: state.busy
                  ? colors.onSurface.withValues(alpha: .38)
                  : colors.error,
            ),
          ),
        ),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
          onPressed:
              state.busy || state.bulkSelection.isEmpty || !widget.canAct()
              ? null
              : () async {
                  final confirmed = await showDialog<bool>(
                    context: context,
                    builder: (dialogContext) => AlertDialog(
                      backgroundColor: colors.surface,
                      elevation: 0,
                      shape: Theme.of(dialogContext).cardTheme.shape,
                      scrollable: true,
                      title: const Text('Confirmar asignación'),
                      content: Text(
                        'Revisar asignación de ${state.bulkSelection.length} seleccionados a '
                        '${project?.getStringValue('nombre_proyecto')}; los ya asignados se omitirán.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(dialogContext, false),
                          child: Text(
                            'Cancelar',
                            style: TextStyle(color: colors.error),
                          ),
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 48),
                          ),
                          onPressed: () => Navigator.pop(dialogContext, true),
                          child: const Text('Confirmar'),
                        ),
                      ],
                    ),
                  );
                  if (confirmed == true && widget.canAct()) {
                    await controller.assignSelected();
                  }
                },
          child: Text('Confirmar (${state.bulkSelection.length})'),
        ),
      ],
    );
  }
}
