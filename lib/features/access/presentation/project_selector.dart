import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../shared/data/models.dart';
import '../../../shared/widgets/confirmation_dialog.dart';
import '../../admin/application/admin_controller.dart';
import '../application/active_project.dart';

/// El nombre del proyecto del administrador en un área de trabajo, que además
/// es la forma de cambiarlo: la misma selección que la lista de Proyectos, con
/// el mismo bloqueo.
class ProjectSelector extends ConsumerWidget {
  const ProjectSelector({
    super.key,
    required this.session,
    required this.blocked,
  });
  final SessionKey session;
  final bool blocked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final admin = ref.watch(adminProvider(session));
    final project = ref.watch(activeProjectProvider(session));
    final theme = Theme.of(context);
    final enabled =
        !blocked && !admin.selectionLocked && admin.projects.isNotEmpty;
    return PopupMenuButton<Project>(
      key: const Key('active-project'),
      enabled: enabled,
      tooltip: admin.turnDraft
          ? 'Termina o cancela los cambios de Turnos en Proyectos para cambiar '
                'de proyecto.'
          : admin.projects.isEmpty && !admin.loading
          ? 'No hay proyectos cargados. Revisa Proyectos.'
          : project == null
          ? 'Elegir proyecto'
          : 'Cambiar proyecto',
      position: PopupMenuPosition.under,
      borderRadius: BorderRadius.circular(8),
      constraints: const BoxConstraints(minWidth: 112, maxWidth: 480),
      onSelected: (selected) async {
        if (selected.id == project?.id) return;
        if (admin.projectEdited) {
          final change = await showConfirmationDialog(
            context: context,
            title: 'Cambiar sin guardar',
            content:
                'Hay cambios sin guardar en Proyectos. Si cambias de proyecto, '
                'se perderán.',
            cancelLabel: 'Seguir editando',
            confirmLabel: 'Cambiar sin guardar',
            destructive: true,
          );
          if (change != true || !context.mounted) return;
        }
        ref.read(adminProvider(session).notifier).select(selected);
      },
      itemBuilder: (_) => [
        for (final item in admin.projects)
          CheckedPopupMenuItem(
            value: item,
            checked: item.id == project?.id,
            child: Text(
              item.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                project?.name ?? 'Elige un proyecto',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge,
              ),
            ),
            Icon(
              Icons.arrow_drop_down,
              color: enabled ? theme.colorScheme.primary : theme.disabledColor,
            ),
          ],
        ),
      ),
    );
  }
}
