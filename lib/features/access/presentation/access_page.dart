import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../core/notices.dart';
import '../../../shared/widgets/mosaic_loader.dart';
import '../../../shared/widgets/sync_barrier.dart';
import '../../account/application/account_controller.dart';
import '../application/access_controller.dart';
import '../application/navigation_catalog.dart';
import '../../account/presentation/identity_dialog.dart';
import 'work_in_progress_page.dart';
import 'session_page.dart';
import 'access_recovery.dart';

typedef AdminPageBuilder = Widget Function({
  required SessionKey session,
  required VoidCallback onLogout,
  required List<NavigationRoute> operationRoutes,
  required Set<String> adminPermissions,
  required String activePermission,
  required ValueChanged<NavigationRoute> onNavigate,
  required Future<void> Function(String username) rememberUsername,
});

class AccessPage extends ConsumerStatefulWidget {
  const AccessPage({
    super.key,
    required this.session,
    required this.onLogout,
    required this.adminPageBuilder,
    required this.rememberUsername,
  });
  final SessionKey session;
  final VoidCallback onLogout;
  final AdminPageBuilder adminPageBuilder;
  final Future<void> Function(String username) rememberUsername;
  @override
  ConsumerState<AccessPage> createState() => _AccessPageState();
}

class _AccessPageState extends ConsumerState<AccessPage> {
  late final ProviderSubscription<AccessState> _subscription;
  // The one owner of the screen on display: an admin or operation permission
  // code. Null means the default screen (first admin tab, or the session page).
  String? _activePermission;

  @override
  void initState() {
    super.initState();
    _subscription = ref.listenManual(accessProvider(widget.session), (
      previous,
      next,
    ) {
      final controller = ref.read(accessProvider(widget.session).notifier);
      final resetConfirmed =
          mounted &&
          next.known &&
          next.snapshot?.membership == null &&
          controller.takeResetSignal();
      if (resetConfirmed) {
        ref
            .read(noticeProvider.notifier)
            .success('El proyecto se reinició. Volviste a tu perfil.');
      }
      // Unknown/disconnected is not a verified revocation.
      if (mounted &&
          _activePermission != null &&
          next.known &&
          (next.snapshot?.permissionCodes.contains(_activePermission) != true ||
              !next.canNavigate(
                ref.read(platformProvider),
                widget.session.admittedAdmin,
              ))) {
        setState(() => _activePermission = null);
      }
      if (mounted &&
          (previous?.known == true && !next.known ||
              next.known &&
                  previous?.snapshot?.membership != null &&
                  next.snapshot?.membership == null ||
              next.principalAdministrator == false &&
                  widget.session.admittedAdmin ||
              next.known &&
                  !next.canNavigate(
                    ref.read(platformProvider),
                    widget.session.admittedAdmin,
                  ) ||
              resetConfirmed)) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    });
    Future.microtask(() {
      if (mounted) ref.read(accessProvider(widget.session).notifier).start();
    });
  }

  @override
  void dispose() {
    _subscription.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(accessProvider(widget.session));
    final controller = ref.read(accessProvider(widget.session).notifier);
    final platform = ref.watch(platformProvider);
    final snapshot = access.canDisplay(platform, widget.session.admittedAdmin)
        ? access.snapshot
        : null;
    final blocked = !access.known;
    if (snapshot == null) {
      if (blocked && access.error == null) {
        return const Center(child: MosaicLoader());
      }
      final recovery = AccessRecovery(
        message: access.error ?? 'No se pudo confirmar el acceso a esta plataforma. Reintenta o cierra sesión.',
        retry: controller.resync,
        logout: widget.onLogout,
      );
      return access.disconnected
          ? DelayedStatus(
              placeholder: const Center(child: MosaicLoader()),
              child: recovery,
            )
          : recovery;
    }
    // The admin tabs this role may open. The admin workspace exists only when
    // there is at least one, so its default tab below always has a value.
    final adminPermissions = {
      for (final route in authorizedRoutes(
        adminRoutes,
        snapshot.permissionCodes,
      ))
        route.permission,
    };
    final admin = access.administrator && adminPermissions.isNotEmpty;
    final routes = !snapshot.accountOnly
        ? authorizedRoutes([
            ...operationRoutes,
            if (admin) ...adminRoutes,
          ], snapshot.permissionCodes)
        : const <NavigationRoute>[];
    void profile() {
      if (!controller.known || controller.snapshot != snapshot) return;
      showDialog<void>(
        context: context,
        builder: (_) {
          final current = snapshot;
          final membership = current.membership;
          return IdentityDialog(
            controller: ref.read(accountProvider(widget.session)),
            user: current.user,
            roleDescription: membership == null || membership.roleId.isEmpty
                ? '${current.principalRole.name} (principal${membership == null ? '' : ', heredado'})'
                : '${current.role.name} (del proyecto)',
            onLogout: widget.onLogout,
            rememberUsername: widget.rememberUsername,
            onSaved: (changed) {
              if (changed) {
                widget.onLogout();
              } else {
                controller.invalidate();
              }
            },
          );
        },
      );
    }

    void navigate(NavigationRoute route) {
      final currentAccess = ref.read(accessProvider(widget.session));
      if (!mounted ||
          !currentAccess.canNavigate(
            ref.read(platformProvider),
            widget.session.admittedAdmin,
          ) ||
          currentAccess.snapshot?.permissionCodes.contains(route.permission) !=
              true) {
        return;
      }
      setState(() => _activePermission = route.permission);
    }

    final operation = operationRoutes
        .where((route) => route.permission == _activePermission)
        .firstOrNull;
    final adminPage = admin
        ? widget.adminPageBuilder(
            session: widget.session,
            onLogout: widget.onLogout,
            operationRoutes: authorizedRoutes(
              operationRoutes,
              snapshot.permissionCodes,
            ),
            adminPermissions: adminPermissions,
            activePermission: adminPermissions.contains(_activePermission)
                ? _activePermission!
                : adminPermissions.first,
            onNavigate: navigate,
            rememberUsername: widget.rememberUsername,
          )
        : null;
    return SyncBarrier(
      blocked: blocked,
      connectionLost: access.disconnected,
      immediate: access.error != null && !access.disconnected,
      status: blocked && access.error != null
          ? AccessRecovery(
              message: access.error!,
              retry: controller.resync,
              logout: widget.onLogout,
            )
          : blocked || access.error != null
          ? SafeArea(
              child: Align(
                alignment: Alignment.topRight,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 8,
                      children: [
                        if (blocked && (adminPage == null || operation != null))
                          const MosaicLoader(),
                        Flexible(
                          child: Semantics(
                            liveRegion: true,
                            child: Text(access.error ?? 'Verificando acceso…'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            )
          : null,
      child: Stack(
        children: [
          if (adminPage != null)
            Positioned.fill(
              child: Offstage(offstage: operation != null, child: adminPage),
            ),
          Positioned.fill(
            child: operation != null
                ? WorkInProgressPage(
                    title: operation.title,
                    session: widget.session,
                    permission: operation.permission,
                    routes: routes,
                    onNavigate: navigate,
                    onProfile: profile,
                    onLogout: widget.onLogout,
                  )
                : admin
                ? const SizedBox.shrink()
                : SessionPage(
                    user: snapshot.user,
                    accountOnly: snapshot.accountOnly,
                    assignedProjects: snapshot.assignedProjects,
                    onSelectProject:
                        !widget.session.projectChosen &&
                            snapshot.assignedProjects.isNotEmpty
                        ? controller.selectProject
                        : null,
                    projectName: snapshot.project?.name,
                    role: snapshot.role.name,
                    roleDescription: snapshot.membership == null
                        ? 'principal'
                        : snapshot.membership!.roleId.isEmpty
                        ? 'heredado'
                        : 'del proyecto',
                    permissions: !snapshot.accountOnly
                        ? snapshot.permissions
                        : null,
                    routes: routes,
                    onNavigate: navigate,
                    onLogout: widget.onLogout,
                    onProfile: profile,
                  ),
          ),
        ],
      ),
    );
  }
}
