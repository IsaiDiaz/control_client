import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../core/notices.dart';
import '../../../shared/widgets/mosaic_loader.dart';
import '../../admin/presentation/admin_page.dart';
import '../../admin/data/user_service.dart';
import '../application/access_controller.dart';
import 'identity_dialog.dart';
import 'session_page.dart';

class AccessPage extends ConsumerStatefulWidget {
  const AccessPage({super.key, required this.session, required this.onLogout});
  final SessionKey session;
  final VoidCallback onLogout;
  @override
  ConsumerState<AccessPage> createState() => _AccessPageState();
}

class _AccessPageState extends ConsumerState<AccessPage> {
  late final ProviderSubscription<AccessState> _subscription;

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
          (next.known &&
                  previous?.snapshot?.membership != null &&
                  next.snapshot?.membership == null ||
              next.principalAdministrator == false &&
                  widget.session.admittedAdmin ||
              next.known &&
                  !next.allows(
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
    final snapshot = access.snapshot;
    final blocked = !access.allows(
      ref.watch(platformProvider),
      widget.session.admittedAdmin,
    );
    final admin = access.administrator && widget.session.admittedAdmin;
    return Stack(
      children: [
        Positioned.fill(
          child: snapshot == null || blocked && !admin
              ? const Center(child: MosaicLoader())
              : ExcludeFocus(
                  excluding: blocked,
                  child: AbsorbPointer(
                    absorbing: blocked,
                    child: admin && access.principalAdministrator != false
                        ? AdminPage(
                            session: widget.session,
                            onLogout: widget.onLogout,
                          )
                        : SessionPage(
                            user: snapshot.user,
                            accountOnly: snapshot.accountOnly,
                            assignedProjects: snapshot.assignedProjects,
                            onSelectProject:
                                access.known &&
                                    controller.canSelectProject &&
                                    snapshot.assignedProjects.isNotEmpty
                                ? controller.selectProject
                                : null,
                            projectName: snapshot.project?.getStringValue(
                              'nombre_proyecto',
                            ),
                            role: snapshot.role.getStringValue('nombre_rol'),
                            permissions: access.known && !snapshot.accountOnly
                                ? snapshot.permissions
                                : null,
                            onLogout: widget.onLogout,
                            onProfile: access.known
                                ? () => showDialog<void>(
                                    context: context,
                                    builder: (_) => IdentityDialog(
                                      service: UserService(
                                        ref.read(authServiceProvider).client,
                                        canWrite: () =>
                                            mounted &&
                                            ref.read(currentSessionProvider) ==
                                                widget.session &&
                                            ref
                                                .read(
                                                  accessProvider(
                                                    widget.session,
                                                  ),
                                                )
                                                .allows(
                                                  ref.read(platformProvider),
                                                  widget.session.admittedAdmin,
                                                ),
                                      ),
                                      user: snapshot.user,
                                      onLogout: widget.onLogout,
                                      onSaved: (changed) {
                                        if (changed) {
                                          widget.onLogout();
                                        } else {
                                          controller.invalidate();
                                        }
                                      },
                                    ),
                                  )
                                : null,
                          ),
                  ),
                ),
        ),
        if (access.refreshing || blocked || access.error != null)
          Positioned(
            top: 8,
            right: 8,
            child: Material(
              elevation: 3,
              borderRadius: BorderRadius.circular(8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (access.refreshing && snapshot != null)
                            const Padding(
                              padding: EdgeInsets.only(right: 8),
                              child: MosaicLoader(),
                            ),
                          Flexible(
                            child: Semantics(
                              liveRegion: true,
                              child: Text(
                                access.error ??
                                    (blocked ? 'Verificando acceso…' : ''),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (blocked)
                        Wrap(
                          alignment: WrapAlignment.end,
                          children: [
                            TextButton(
                              onPressed: controller.resync,
                              child: const Text('Reintentar'),
                            ),
                            TextButton(
                              onPressed: widget.onLogout,
                              child: const Text('Cerrar sesión'),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
