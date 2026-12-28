import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../shared/widgets/coming_soon.dart';
import '../../../shared/widgets/confirmation_dialog.dart';
import '../../../shared/widgets/logout_button.dart';
import '../../../shared/data/models.dart';
import '../application/access_controller.dart';
import '../application/active_project.dart';
import '../application/navigation_catalog.dart';
import '../../admin/application/admin_controller.dart';
import '../../printing/data/printing_service.dart';
import '../../printing/presentation/printing_page.dart';
import 'navigation_menu.dart';

class WorkInProgressPage extends ConsumerWidget {
  const WorkInProgressPage({
    super.key,
    required this.title,
    required this.session,
    required this.permission,
    required this.routes,
    required this.onNavigate,
    required this.onProfile,
    required this.onLogout,
  });
  final String title;
  final SessionKey session;
  final String permission;
  final List<NavigationRoute> routes;
  final ValueChanged<NavigationRoute> onNavigate;
  final VoidCallback? onProfile;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(accessProvider(session));
    final platform = ref.watch(platformProvider);
    final blocked =
        !access.canNavigate(platform, session.admittedAdmin) ||
        access.snapshot?.accountOnly != false ||
        access.snapshot?.permissionCodes.contains(permission) != true;
    final waiting =
        !access.administrator && access.snapshot?.projectHasBase == false;
    final printing = permission == 'PANTALLA_IMPRESION';
    final project = ref.watch(
      activeProjectProvider(session).select((p) => p?.id),
    );
    return Scaffold(
      appBar: AppBar(
        leading: Builder(
          builder: (context) => IconButton(
            tooltip: 'Navegación',
            icon: const Icon(Icons.menu),
            onPressed: () => Scaffold.of(context).openDrawer(),
          ),
        ),
        title: _WorkTitle(title: title, session: session, blocked: blocked),
        backgroundColor: Theme.of(context).colorScheme.primary,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Mi perfil',
            onPressed: onProfile,
            icon: const Icon(Icons.account_circle_outlined),
          ),
          LogoutButton(
            user: () => ref.read(accessProvider(session)).snapshot?.user,
            onLogout: onLogout,
          ),
        ],
      ),
      drawer: Drawer(
        child: NavigationMenu(
          routes: routes,
          selectedPermission: permission,
          onSelected: blocked ? (_) {} : onNavigate,
        ),
      ),
      body: waiting
          ? const Center(
              child: Text(
                'El proyecto aún no ha iniciado.',
                textAlign: TextAlign.center,
              ),
            )
          : AbsorbPointer(
              key: const Key('operation-content'),
              absorbing: blocked,
              child: printing && project != null && access.snapshot != null
                  ? PrintingPage(
                      key: ValueKey((
                        session,
                        project,
                        access.snapshot!.membership?.id,
                        access.snapshot!.role.id,
                        access.snapshot!.role.name,
                      )),
                      session: session,
                      active: !blocked,
                      service: PrintingService(
                        ref
                            .watch(accessServiceProvider(session))
                            .separateChannel(),
                        project,
                        access.snapshot!.user.id,
                      ),
                    )
                  : printing
                  ? const Center(
                      child: Text(
                        'Selecciona un proyecto en la barra superior.',
                      ),
                    )
                  : const ComingSoon(),
            ),
    );
  }
}

/// `Proyecto · Área`, on two lines when the bar is narrow. For the
/// administrator it is also the project selector.
class _WorkTitle extends ConsumerWidget {
  const _WorkTitle({
    required this.title,
    required this.session,
    required this.blocked,
  });
  final String title;
  final SessionKey session;
  final bool blocked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final project = ref.watch(activeProjectProvider(session));
    if (session.admittedAdmin) {
      return _ProjectSelector(
        title: title,
        session: session,
        project: project,
        blocked: blocked,
      );
    }
    if (project == null) return Text(title);
    return Tooltip(
      message: project.name,
      child: _ProjectAndArea(project: project.name, title: title),
    );
  }
}

class _ProjectAndArea extends StatelessWidget {
  const _ProjectAndArea({
    required this.project,
    required this.title,
    this.trailing,
  });
  final String project, title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final stacked = constraints.maxWidth < 360 * scale;
      Widget line(String text, double size) => Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: stacked ? TextStyle(fontSize: size, height: 1.2) : null,
      );
      final name = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: line(project, 14)),
          ?trailing,
        ],
      );
      final area = line(title, 16);
      if (stacked) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [name, area],
        );
      }
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: name),
          const Text(' · '),
          // The area keeps its width; the project name gives way first.
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth * .6),
            child: area,
          ),
        ],
      );
    },
  );
}

/// Changes the same selection as the Proyectos list, under the same lock.
class _ProjectSelector extends ConsumerWidget {
  const _ProjectSelector({
    required this.title,
    required this.session,
    required this.project,
    required this.blocked,
  });
  final String title;
  final SessionKey session;
  final Project? project;
  final bool blocked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final admin = ref.watch(adminProvider(session));
    final name = project?.name;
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
          : name == null
          ? 'Elegir proyecto'
          : 'Cambiar proyecto (actual: $name)',
      position: PopupMenuPosition.under,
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
        child: Align(
          alignment: Alignment.centerLeft,
          widthFactor: 1,
          heightFactor: 1,
          child: _ProjectAndArea(
            project: name ?? 'Elige un proyecto',
            title: title,
            trailing: Icon(
              Icons.arrow_drop_down,
              size: 20,
              color: enabled ? Colors.white : Colors.white54,
            ),
          ),
        ),
      ),
    );
  }
}
