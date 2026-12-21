import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/app_providers.dart';
import '../../../core/app_platform.dart';
import '../../access/application/access_controller.dart';
import '../../account/application/account_controller.dart';
import '../../account/presentation/identity_dialog.dart';
import '../../access/presentation/navigation_menu.dart';
import '../../access/application/navigation_catalog.dart';
import '../../../shared/widgets/mosaic_loader.dart';
import 'workspace_header.dart';
import '../../../shared/widgets/confirmation_dialog.dart';
import '../../../shared/widgets/feedback_band.dart';
import '../../../shared/widgets/logout_button.dart';

import '../application/admin_controller.dart';
import '../application/base_import_messages.dart';
import '../application/users_controller.dart';
import '../data/base_import_service.dart';
import '../data/project_service.dart';
import '../data/turn_service.dart';
import 'turn_section.dart';
import 'base_import_dialog.dart';
import 'users_page.dart';
import 'users_picker_dialog.dart';

class AdminPage extends ConsumerStatefulWidget {
  const AdminPage({
    super.key,
    required this.session,
    required this.onLogout,
    this.operationRoutes = const [],
    this.adminPermissions = const {'PANTALLA_PROYECTOS', 'PANTALLA_USUARIOS'},
    required this.activePermission,
    required this.onNavigate,
    required this.rememberUsername,
    this.pickFile = openFile,
  });

  final Future<XFile?> Function({required List<XTypeGroup> acceptedTypeGroups})
  pickFile;
  final SessionKey session;
  final VoidCallback onLogout;
  final List<NavigationRoute> operationRoutes;
  final Set<String> adminPermissions;
  // Owned by AccessPage: the admin tab on display. Navigation goes through
  // onNavigate so there is a single owner of the current screen.
  final String activePermission;
  final ValueChanged<NavigationRoute> onNavigate;
  final Future<void> Function(String username) rememberUsername;

  @override
  ConsumerState<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends ConsumerState<AdminPage> {
  AdminController get _controller =>
      ref.read(adminProvider(widget.session).notifier);
  final _form = GlobalKey<FormState>();
  // Reparent the live draft across PC/tablet and reduced-motion layouts.
  final _turnSection = GlobalKey();
  // Latch: mount UsersPage (which loads the directory) on its first visit.
  bool _visitedUsers = false;
  bool _importingBase = false;
  bool _uploadingUsers = false;
  bool _turnDraft = false;
  int _turnRevision = 0;
  String? _afterImport;
  bool get _projectBusy => _importingBase || _controller.busy || _turnDraft;
  bool get _users => widget.activePermission == 'PANTALLA_USUARIOS';

  @override
  void initState() {
    super.initState();
    _visitedUsers = _users;
    Future.microtask(() {
      if (mounted) _controller.reload();
    });
  }

  @override
  void didUpdateWidget(AdminPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_users) _visitedUsers = true;
    if (!widget.adminPermissions.contains('PANTALLA_USUARIOS')) {
      _uploadingUsers = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(adminProvider(widget.session));
    final controller = _controller;
    final colors = Theme.of(context).colorScheme;
    final page = Scaffold(
      appBar: AppBar(
        leading: Builder(
          builder: (context) => IconButton(
            tooltip: 'Navegación',
            icon: const Icon(Icons.menu),
            onPressed: () => Scaffold.of(context).openDrawer(),
          ),
        ),
        backgroundColor: colors.primary,
        foregroundColor: colors.onPrimary,
        actions: [
          IconButton(
            tooltip: 'Mi perfil',
            onPressed: () {
              final access = ref.read(accessProvider(widget.session));
              final user = access.snapshot?.user;
              if (!access.known || user == null) return;
              showDialog<void>(
                context: context,
                builder: (_) => IdentityDialog(
                  controller: ref.read(accountProvider(widget.session)),
                  user: user,
                  roleDescription: access.snapshot!.membership == null
                      ? '${access.snapshot!.principalRole.name} (principal)'
                      : access.snapshot!.membership!.roleId.isEmpty
                      ? '${access.snapshot!.principalRole.name} (heredado)'
                      : '${access.snapshot!.role.name} (del proyecto)',
                  onLogout: widget.onLogout,
                  rememberUsername: widget.rememberUsername,
                  onSaved: (changed) {
                    if (changed) {
                      widget.onLogout();
                    } else {
                      ref
                          .read(accessProvider(widget.session).notifier)
                          .invalidate();
                    }
                  },
                ),
              );
            },
            icon: const Icon(Icons.account_circle_outlined),
          ),
          LogoutButton(
            user: () => ref.read(accessProvider(widget.session)).snapshot?.user,
            onLogout: widget.onLogout,
          ),
        ],
      ),
      drawer: Drawer(
        child: NavigationMenu(
          routes: [
            ...authorizedRoutes(adminRoutes, widget.adminPermissions),
            ...widget.operationRoutes,
          ],
          selectedPermission: widget.activePermission,
          onSelected: widget.onNavigate,
        ),
      ),
      body: widget.adminPermissions.isEmpty
          ? const Center(
              child: Text('No hay pantallas permitidas para este rol.'),
            )
          : IndexedStack(
              index: _users ? 1 : 0,
              children: [
                SafeArea(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1360),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const WorkspaceHeader(
                              'Proyectos',
                              key: Key('projects-header'),
                            ),
                            const SizedBox(height: 16),
                            if (controller.loading)
                              const Center(child: MosaicLoader()),
                            FeedbackBand(
                              controller.feedback,
                              onDismiss: controller.dismissFeedback,
                              padding: 16,
                            ),
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final wide =
                                    constraints.maxWidth >=
                                    800 *
                                        MediaQuery.textScalerOf(context)
                                            .scale(16) /
                                        16;
                                final list = _projectList(wide);
                                final editor = _editor();
                                return wide
                                    ? Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Expanded(child: list),
                                          const SizedBox(width: 24),
                                          Expanded(child: editor),
                                        ],
                                      )
                                    : Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          list,
                                          const SizedBox(height: 24),
                                          editor,
                                        ],
                                      );
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (_visitedUsers &&
                    widget.adminPermissions.contains('PANTALLA_USUARIOS'))
                  UsersPage(
                    visible:
                        _users &&
                        context.findAncestorWidgetOfExactType<Offstage>()?.offstage != true,
                    session: widget.session,
                    onImportProgress: (active) =>
                        setState(() => _uploadingUsers = active),
                    onLogout: widget.onLogout,
                    rememberUsername: widget.rememberUsername,
                  )
                else
                  const SizedBox.shrink(),
              ],
            ),
    );
    return MosaicOverlay(
      active: _users ? _uploadingUsers : controller.saving,
      message: _users ? UsersPage.importMessage : null,
      child: page,
    );
  }

  Widget _projectList(bool wide) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 16,
            children: [
              TextButton.icon(
                onPressed: _projectBusy ? null : _controller.reload,
                icon: const Icon(Icons.refresh),
                label: const Text('Recargar'),
              ),
              TextButton.icon(
                onPressed: _projectBusy
                    ? null
                    : () {
                        if (_projectBusy) return;
                        _afterImport = null;
                        _controller.select(null);
                      },
                icon: const Icon(Icons.add),
                label: const Text('Nuevo proyecto'),
              ),
            ],
          ),
          const Divider(),
          _projectActions(),
          if (_controller.projects.isEmpty && !_controller.loading)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('No hay proyectos disponibles. Crea el primero.'),
            ),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: (MediaQuery.sizeOf(context).height * (wide ? .55 : .3))
                  .clamp(220, 640),
            ),
            child: SingleChildScrollView(
              primary: false,
              child: Column(
                children: [
                  for (final project in _controller.projects)
                    ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      key: ValueKey(project.id),
                      enabled: !_projectBusy,
                      selected: project.id == _controller.selectedId,
                      selectedTileColor: Theme.of(context)
                          .colorScheme
                          .primaryContainer,
                      leading: Icon(
                        project.id == _controller.selectedId
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                      ),
                      title: Text(project.name),
                      subtitle: Text(
                        '${project.printers} impresoras · '
                        '${project.laptops} laptops',
                      ),
                      trailing: IconButton(
                        tooltip: 'Agregar usuarios al proyecto',
                        icon: const Icon(Icons.group_add_outlined),
                        onPressed: _projectBusy
                            ? null
                            : () => _addProjectUsers(project.id),
                      ),
                      onTap: () {
                        if (_projectBusy) return;
                        _afterImport = null;
                        _controller.select(project);
                      },
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _projectActions() {
    final projectId = _controller.selectedId;
    final visible = projectId != null;
    VoidCallback? guarded(VoidCallback action) {
      if (_projectBusy) return null;
      return () {
        if (!_projectBusy && visible && _controller.selectedId == projectId) {
          action();
        }
      };
    }

    final actions = Column(
      // Drop any in-flight gesture when the target changes, not the animation.
      key: ValueKey(('actions', projectId)),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          onPressed: guarded(() => _importBase('cargar')),
          icon: const Icon(Icons.upload_file),
          label: const Text('Cargar BASE'),
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final add = OutlinedButton.icon(
              onPressed: guarded(() => _importBase('agregar')),
              icon: const Icon(Icons.playlist_add),
              label: const Text('Agregar butacas'),
            );
            final complete = OutlinedButton.icon(
              onPressed: guarded(() => _importBase('completar_recintos')),
              icon: const Icon(Icons.add_location_alt_outlined),
              label: const Text('Completar recintos'),
            );
            if (scale >= 1.5 || constraints.maxWidth < 432 * scale) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 16,
                children: [add, complete],
              );
            }
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  Expanded(child: add),
                  Expanded(child: complete),
                ],
              ),
            );
          },
        ),
        if (widget.session.admittedAdmin)
          KeyedSubtree(
            key: _turnSection,
            child: TurnSection(
              key: ValueKey((widget.session, projectId, _turnRevision)),
              service: TurnService(
                _controller.service.client,
                projectId ?? '',
                _controller.service.canWrite,
              ),
              enabled: visible && !_importingBase && !_controller.busy,
              allowGeneration: switch (ref.watch(platformProvider)) {
                AppPlatform.windowsDesktop ||
                AppPlatform.macosDesktopDev ||
                AppPlatform.linuxDesktopDev => true,
                _ => false,
              },
              afterImport: visible ? _afterImport : null,
              onGenerated: () {
                final route = widget.operationRoutes
                    .where((r) => r.permission == 'PANTALLA_IMPRESION')
                    .firstOrNull;
                if (route != null && _controller.selectedId == projectId) {
                  widget.onNavigate(route);
                }
              },
              onDraft: (value) {
                if (mounted && value != _turnDraft) {
                  setState(() => _turnDraft = value);
                }
              },
            ),
          ),
        const Divider(height: 32),
        OutlinedButton.icon(
          style: ActionStyles.destructiveOutlined,
          onPressed: guarded(_confirmProjectReset),
          icon: const Icon(Icons.delete_outline),
          label: const Text('Reiniciar proyecto'),
        ),
        const Divider(),
      ],
    );
    if (MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context)) {
      return visible ? actions : const SizedBox.shrink();
    }
    return AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeInOut,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: visible ? 1.0 : 0.0),
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
        child: ExcludeFocus(
          excluding: !visible,
          child: ExcludeSemantics(
            excluding: !visible,
            child: IgnorePointer(ignoring: !visible, child: actions),
          ),
        ),
        builder: (context, height, child) => height == 0 && !visible
            ? const SizedBox.shrink()
            : ClipRect(
                child: Align(
                  alignment: Alignment.topCenter,
                  heightFactor: height,
                  child: child,
                ),
              ),
      ),
    );
  }

  Future<void> _addProjectUsers(String projectId) async {
    final users = ref.read(usersProvider(widget.session).notifier);
    if (users.projects.isEmpty) await users.initialize();
    if (!mounted) return;
    users.openPicker();
    final success = await showDialog<bool>(
      context: context,
      builder: (_) => UncontrolledProviderScope(
        container: ProviderScope.containerOf(context),
        child: UsersPickerDialog(
          session: widget.session,
          targetProjectId: projectId,
          canAct: () =>
              mounted &&
              ref
                  .read(accessProvider(widget.session))
                  .allows(
                    ref.read(platformProvider),
                    widget.session.admittedAdmin,
                  ) &&
              (ref.read(userServiceProvider(widget.session)).canWrite?.call() ??
                  true),
        ),
      ),
    );
    if (success == true && mounted) {
      await _controller.reload();
    }
  }

  Widget _editor() => Card(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Form(
        key: _form,
        child: Column(
          key: ValueKey(_controller.formRevision),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _controller.selectedId == null
                  ? 'Nuevo proyecto'
                  : 'Editar proyecto',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 24),
            TextFormField(
              initialValue: _controller.name,
              enabled: !_controller.busy,
              decoration: const InputDecoration(
                labelText: 'Nombre del proyecto',
              ),
              validator: ProjectService.validateName,
              onChanged: (value) => _controller.name = value,
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: ProjectService.colors.contains(_controller.color)
                  ? _controller.color
                  : null,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Color de página de copia',
              ),
              items: [
                for (final color in ProjectService.colors)
                  DropdownMenuItem(value: color, child: Text(color)),
              ],
              validator: ProjectService.validateColor,
              onChanged: _controller.busy
                  ? null
                  : (value) => _controller.color = value!,
            ),
            const SizedBox(height: 16),
            TextFormField(
              initialValue: _controller.printers,
              enabled: !_controller.busy,
              decoration: const InputDecoration(
                labelText: 'Cantidad de impresoras',
              ),
              keyboardType: TextInputType.number,
              validator: ProjectService.validateQuantity,
              onChanged: (value) => _controller.printers = value,
            ),
            const SizedBox(height: 16),
            TextFormField(
              initialValue: _controller.laptops,
              enabled: !_controller.busy,
              decoration: const InputDecoration(
                labelText: 'Cantidad de laptops',
              ),
              keyboardType: TextInputType.number,
              validator: ProjectService.validateQuantity,
              onChanged: (value) => _controller.laptops = value,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _projectBusy
                  ? null
                  : () {
                      if (_form.currentState!.validate()) {
                        _controller.save();
                      }
                    },
              icon: const Icon(Icons.save_outlined),
              label: Text(
                _controller.saving ? 'Guardando…' : 'Guardar proyecto',
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Future<XFile?> _pickBase(String mode, String projectId) async {
    final XFile? file;
    try {
      file = await widget.pickFile(
        acceptedTypeGroups: [
          const XTypeGroup(label: 'Excel', extensions: ['xlsx']),
        ],
      );
    } catch (_) {
      if (mounted) {
        _controller.report(
          const AppFeedback.error('No se pudo abrir el selector de archivos.'),
        );
      }
      return null;
    }
    if (file == null || !mounted) return null;
    if (await file.length() > (100 << 20)) {
      if (mounted) {
        _controller.report(
          const AppFeedback.error('El archivo supera el límite de 100 MB.'),
        );
      }
      return null;
    }
    if (!mounted || _controller.selectedId != projectId) return null;
    final project = _controller.projects.where((item) => item.id == projectId);
    final projectName = project.isEmpty
        ? 'el proyecto seleccionado'
        : project.first.name;
    final (title, content) = switch (mode) {
      'cargar' => (
        'Cargar BASE',
        'Cargar BASE en $projectName. Esta operación requiere que el proyecto no tenga butacas.',
      ),
      'completar_recintos' => (
        'Completar recintos',
        'En «$projectName» solo se completarán los recintos vacíos con la '
            'columna P del Excel, por número de butaca. No se crearán butacas '
            'ni se reemplazarán recintos existentes.',
      ),
      _ => (
        'Agregar butacas',
        'Agregar butacas a $projectName. Las butacas ya existentes se omitirán.',
      ),
    };
    final confirmed = await showConfirmationDialog(
      context: context,
      title: title,
      content: content,
      cancelLabel: 'Cancelar',
      confirmLabel: 'Continuar',
    );
    return confirmed == true ? file : null;
  }

  Future<void> _importBase(String mode) async {
    final controller = _controller;
    final projectId = controller.selectedId;
    if (projectId == null || _projectBusy) return;
    setState(() => _importingBase = true);
    try {
      final file = await _pickBase(mode, projectId);
      if (file == null || !mounted) return;
      final bytes = await file.readAsBytes();
      if (!mounted ||
          controller != _controller ||
          controller.selectedId != projectId) {
        return;
      }
      final result = await controller.importBase(
        mode: mode,
        bytes: bytes,
        filename: file.name,
      );
      if (!mounted) return;
      final details = AdminController.importDetails(
        result.rows,
        successMode: mode,
        message: result.message,
      );
      await showDialog<void>(
        context: context,
        builder: (_) => BaseImportDialog(
          summary: AdminController.importSummary(mode, result),
          details: details,
        ),
      );
      if (mounted &&
          controller == _controller &&
          controller.selectedId == projectId &&
          mode != 'completar_recintos' &&
          result.created > 0) {
        setState(() {
          _afterImport = mode;
          _turnRevision++;
        });
      }
    } on BaseImportException catch (failure) {
      if (!mounted) return;
      final details = AdminController.importDetails(failure.rows);
      await showDialog<void>(
        context: context,
        builder: (_) => BaseImportDialog(
          failed: true,
          summary: baseFailureMessage(failure),
          details: details,
        ),
      );
    } catch (e) {
      if (mounted && controller == _controller) {
        controller.report(
          AppFeedback.failure(
            e,
            notApplied: 'No se importó la BASE.',
            uncertain: baseUnconfirmed,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _importingBase = false);
    }
  }

  Future<void> _confirmProjectReset() async {
    final projectId = _controller.selectedId;
    if (projectId == null || _controller.busy) return;
    // The server compares with the saved name, not the editor draft.
    final projectName = _controller.projects
        .where((project) => project.id == projectId)
        .firstOrNull
        ?.name;
    if (projectName == null) return;
    var enteredName = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          scrollable: true,
          title: const Text('Reiniciar proyecto'),
          content: SizedBox(
            width: 480,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Se eliminarán los bloques, eventos, butacas, turnos, casos especiales, '
                  'comentarios, observaciones, asignaciones de usuarios y mensajes de este proyecto. '
                  'Se conservarán el proyecto y su configuración, las cuentas, los catálogos compartidos y los archivos. '
                  '\n\nEsta acción no se puede deshacer. '
                  'Para confirmar, escribe exactamente: $projectName',
                ),
                const SizedBox(height: 16),
                TextField(
                  autofocus: true,
                  onChanged: (value) =>
                      setDialogState(() => enteredName = value),
                  decoration: InputDecoration(
                    labelText: 'Nombre exacto del proyecto',
                    errorText:
                        enteredName.isNotEmpty && enteredName != projectName
                        ? 'El nombre no coincide.'
                        : null,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              style: ActionStyles.cancel,
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              style: ActionStyles.destructiveFilled,
              onPressed: enteredName == projectName
                  ? () => Navigator.pop(context, true)
                  : null,
              child: const Text('Reiniciar'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted || _controller.selectedId != projectId) {
      return;
    }
    await _controller.resetProject(confirmation: projectName);
    if (mounted && _controller.selectedId == projectId) {
      setState(() {
        _afterImport = null;
        _turnRevision++;
      });
    }
  }
}
