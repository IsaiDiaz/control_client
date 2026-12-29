import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import 'workspace_header.dart';
import '../../../shared/widgets/mosaic_loader.dart';
import '../../../core/app_providers.dart';
import '../../../core/notices.dart';
import '../../../shared/widgets/confirmation_dialog.dart';
import '../../../shared/widgets/feedback_band.dart';

import '../application/users_controller.dart';
import '../application/users_excel_controller.dart';
import '../data/user_service.dart';
import '../data/users_excel_exception.dart';
import '../data/users_export_service.dart';
import '../data/users_import_service.dart';
import '../../../core/app_platform.dart';
import 'user_account_page.dart';
import 'users_directory.dart';
import 'users_import_dialog.dart';
import 'users_summary.dart';
import 'create_user_dialog.dart';
import 'users_picker_dialog.dart';
import 'import_result_dialog.dart';

class UsersPage extends ConsumerStatefulWidget {
  const UsersPage({
    super.key,
    required this.session,
    this.visible = true,
    this.onImportProgress,
    this.onLogout,
    required this.rememberUsername,
  });
  final SessionKey session;
  final bool visible;
  final ValueChanged<bool>? onImportProgress;
  static const importMessage = 'Importando usuarios… No cierres la aplicación.';
  final VoidCallback? onLogout;
  final Future<void> Function(String username) rememberUsername;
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
  bool _accountOpen = false;
  final _excel = UsersExcelController();
  late final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) controller.initialize();
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(usersProvider(widget.session));
    final project = state.statusProject;
    final occupancy = widget.visible && project != null && _canAct
        ? ref.watch(occupancyProvider((widget.session, project)))
        : null;
    final page = Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final minimum =
                500 * MediaQuery.textScalerOf(context).scale(14) / 14;
            final height = (constraints.maxHeight - 420).clamp(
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
                      const WorkspaceHeader(
                        'Usuarios',
                        key: Key('users-header'),
                      ),
                      const SizedBox(height: 16),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: _toolbar(state),
                        ),
                      ),
                      const SizedBox(height: 12),
                      UsersSummary(state: state),
                      FeedbackBand(
                        occupancy?.hasValue == true && occupancy?.value == null
                            ? const AppFeedback.error(
                                'No se pudo consultar la ocupación. Pulsa Recargar.',
                              )
                            : null,
                        padding: 6,
                      ),
                      const SizedBox(height: 12),
                      FeedbackBand(
                        state.listError == null
                            ? null
                            : AppFeedback.error(state.listError!),
                        padding: 6,
                      ),
                      FeedbackBand(
                        state.feedback[UsersSurface.directory],
                        onDismiss: () =>
                            controller.dismissFeedback(UsersSurface.directory),
                        padding: 6,
                      ),
                      // Salir de la cuenta descarta su borrador, así que uno
                      // que sigue aquí quedó por una nueva verificación del
                      // acceso.
                      FeedbackBand(
                        !_accountOpen && state.accountEdited
                            ? AppFeedback.error(
                                'La cuenta de ${fullName(state.selected!)} se cerró al verificar tu acceso. '
                                'Sus cambios sin guardar se conservan, salvo la contraseña si escribiste una. Vuelve a abrirla para guardarlos o descartarlos.',
                              )
                            : null,
                        padding: 6,
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: height,
                        child: UsersDirectory(
                          state: state,
                          occupied: occupancy?.value,
                          showLoader: !_excel.progressOpen,
                          onGroup: controller.showGroup,
                          onSort: controller.sortBy,
                          onOpen: _openUser,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    if (widget.onImportProgress != null) return page;
    return MosaicOverlay(
      active: _excel.progressOpen,
      message: UsersPage.importMessage,
      child: page,
    );
  }

  /// Abre la página de la cuenta cargada. Esta página sigue montada
  /// debajo, con su búsqueda y su filtro.
  Future<void> _openAccount() async {
    if (_accountOpen || !mounted) return;
    _accountOpen = true;
    controller.showMembership();
    try {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => UncontrolledProviderScope(
            container: ProviderScope.containerOf(context),
            child: UserAccountPage(
              session: widget.session,
              canAct: () => _canAct,
              onLogout: widget.onLogout,
              rememberUsername: widget.rememberUsername,
            ),
          ),
        ),
      );
    } finally {
      _accountOpen = false;
      // Los resultados mostrados en la página le pertenecen; no se dejan atrás.
      if (mounted) {
        controller.dismissFeedback(UsersSurface.account);
        controller.dismissFeedback(UsersSurface.membership);
        controller.dismissFeedback(UsersSurface.credentials);
        setState(() {});
      }
    }
  }

  Future<void> _loadUser(User user) async {
    if (!_canAct) return;
    final state = ref.read(usersProvider(widget.session));
    if (state.accountEdited) {
      final discard = await showConfirmationDialog(
        context: context,
        title: 'Descartar cambios sin guardar',
        content:
            'La cuenta de ${fullName(state.selected!)} tiene cambios sin guardar. '
            'Si eliges a otra persona, se perderán.',
        cancelLabel: 'Cancelar',
        confirmLabel: 'Descartar cambios',
        destructive: true,
      );
      if (discard != true || !_canAct) return;
    }
    await controller.select(user);
  }

  Future<void> _openUser(User user) async {
    if (_accountOpen || controller.busy) return;
    final state = ref.read(usersProvider(widget.session));
    if (state.selected?.id != user.id || !state.accountEdited) {
      await _loadUser(user);
    }
    if (mounted && _canAct && controller.selected?.id == user.id) {
      await _openAccount();
    }
  }

  Widget _searchField() => TextField(
    key: const Key('users-search'),
    controller: _search,
    decoration: const InputDecoration(
      labelText: 'Buscar por CI, nombre, usuario o rol',
      prefixIcon: Icon(Icons.search),
    ),
    onChanged: controller.query,
  );

  void _progress(bool active) {
    widget.onImportProgress?.call(active);
    setState(() {});
  }

  Future<bool?> _askImportRetry(
    UsersExcelException error,
    bool retryable,
  ) => showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: Theme.of(context).colorScheme.surface,
      elevation: 0,
      shape: Theme.of(context).cardTheme.shape,
      scrollable: true,
      title: const Text('Importar Excel'),
      content: Text(
        _excel.importUncertain
            ? '${importErrorMessage(error)}\n\n'
                  '${retryable ? 'Usa «Recuperar importación» para continuar con el mismo archivo. ' : ''}'
                  'Si cierras esta pantalla, no podrás recuperar este intento. '
                  'No inicies otra importación sin comprobar el resultado.'
            : importErrorMessage(error),
      ),
      actions: [
        TextButton(
          style: ActionStyles.cancel,
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cerrar'),
        ),
        if (retryable)
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reintentar'),
          ),
      ],
    ),
  );

  Future<void> _import() async {
    final platform = ref.read(platformProvider);
    if (_excel.busy || !_canAct || platform == AppPlatform.unsupported) {
      return;
    }
    if (_excel.pendingImport != null) {
      await _uploadImport();
      return;
    }
    final file = await showDialog<UsersImportFile>(
      context: context,
      builder: (_) => UsersImportDialog(
        canAct: () => _canAct,
        android: platform == AppPlatform.androidMobile,
        saveTemplate: _saveTemplate,
      ),
    );
    if (file == null || !mounted || !_canAct) return;
    _excel.setPendingImport((
      bytes: file.bytes,
      filename: file.filename,
      key: UsersImportService.newIdempotencyKey(),
    ));
    await _uploadImport();
  }

  Future<AppFeedback?> _saveTemplate() async {
    try {
      final users = ref.read(userServiceProvider(widget.session));
      final android = ref.read(platformProvider) == AppPlatform.androidMobile;
      final template = await rootBundle.load(importTemplate);
      final bytes = Uint8List.sublistView(template);
      final name = importTemplate.split('/').last;
      final bool saved;
      if (android) {
        await users.requireAdministrator();
        if (!mounted || !_canAct) return null;
        const channel = MethodChannel('control/users_template');
        saved = await channel.invokeMethod<bool>('save', {
          'name': name,
          'bytes': bytes,
        }) == true;
      } else {
        saved = await UsersExportService(users).save(bytes, suggestedName: name);
      }
      if (saved && mounted && _canAct) {
        ref.read(noticeProvider.notifier).success('Plantilla guardada.');
      }
      return null;
    } on UsersExportSaveException catch (error) {
      return AppFeedback.error(error.message);
    } catch (e) {
      return AppFeedback.error(
        'No se guardó la plantilla. ${e is AppError ? appErrorReason(e) : 'Inténtalo de nuevo.'}',
      );
    }
  }

  Future<void> _uploadImport() async {
    await _excel.uploadImport(
      isActive: () => mounted,
      upload: (attempt) =>
          UsersImportService(ref.read(userServiceProvider(widget.session)))
              .upload(
                bytes: attempt.bytes,
                filename: attempt.filename,
                idempotencyKey: attempt.key,
              ),
      askRetry: _askImportRetry,
      openProgress: () => _progress(true),
      closeProgress: () => _progress(false),
      onChanged: () {
        if (mounted) setState(() {});
      },
      onSuccess: (result) async {
        await controller.load();
        if (!mounted) return;
        final names = {
          for (final user in controller.census) user.id: user.username,
        };
        await showDialog<void>(
          context: context,
          builder: (_) => UncontrolledProviderScope(
            container: ProviderScope.containerOf(context),
            child: ImportResultDialog(
              session: widget.session,
              result: result,
              names: names,
              canAct: () => _canAct,
            ),
          ),
        );
      },
    );
  }

  Future<void> _export(UsersState state) async {
    if (_excel.busy || !_canAct) return;
    var scope = state.statusProject ?? allUsersFilter;
    final chosen = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: Theme.of(context).colorScheme.surface,
          elevation: 0,
          shape: Theme.of(context).cardTheme.shape,
          title: const Text('Exportar Excel'),
          content: SizedBox(
            width: 420,
            child: DropdownButtonFormField<String>(
              key: const Key('export-project'),
              initialValue: scope,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Proyecto'),
              items: [
                const DropdownMenuItem(
                  value: allUsersFilter,
                  child: Text('Todos'),
                ),
                for (final p in state.projects)
                  DropdownMenuItem(
                    value: p.id,
                    child: Text(p.name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (value) => setDialogState(() => scope = value!),
            ),
          ),
          actions: [
            TextButton(
              style: ActionStyles.cancel,
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: () => Navigator.pop(context, scope),
              child: const Text('Exportar'),
            ),
          ],
        ),
      ),
    );
    if (chosen == null || !_canAct) return;
    try {
      final saved = await _excel.export(
        isActive: () => mounted,
        onChanged: () {
          if (mounted) setState(() {});
        },
        perform: () =>
            UsersExportService(ref.read(userServiceProvider(widget.session)))
                .export(projectId: chosen == allUsersFilter ? null : chosen),
      );
      if (mounted && saved == true) {
        ref.read(noticeProvider.notifier).success('Lista exportada.');
      }
    } on UsersExportSaveException catch (error) {
      if (mounted) controller.report(AppFeedback.error(error.message));
    } on UsersExcelException catch (error) {
      if (mounted) {
        controller.report(AppFeedback.error(exportErrorMessage(error)));
      }
    } catch (e) {
      // An export never changes data: any failure is "not exported".
      if (mounted) {
        controller.report(
          AppFeedback.error(
            e is AppError ? 'No se exportó la lista. ${appErrorReason(e)}' : 'No se pudo exportar la lista. Revisa la conexión e inténtalo de nuevo.',
          ),
        );
      }
    }
  }

  Widget _toolbar(UsersState state) {
    final primary = Theme.of(context).colorScheme.primary;
    final platform = ref.watch(platformProvider);
    final excelEnabled =
        !state.busy &&
        !_excel.busy &&
        _canAct &&
        platform != AppPlatform.unsupported;
    final excelStyle =
        OutlinedButton.styleFrom(
          foregroundColor: primary,
          backgroundColor: Colors.white,
        ).copyWith(
          side: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? null
                : BorderSide(color: primary),
          ),
        );
    final selector = DropdownButtonFormField<String>(
      key: const Key('directory-project'),
      isExpanded: true,
      initialValue: state.projectFilter ?? '',
      decoration: const InputDecoration(labelText: 'Proyecto'),
      items: [
        const DropdownMenuItem(
          value: allUsersFilter,
          child: Text('Todos los usuarios'),
        ),
        if (state.projectFilter == null)
          const DropdownMenuItem(value: '', child: Text('Elige un proyecto')),
        for (final p in state.projects)
          DropdownMenuItem(
            value: p.id,
            child: Text(p.name, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: state.busy
          ? null
          : (v) {
              if (v == null || v.isEmpty) return;
              controller.filterProject(v);
            },
    );
    final create = FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: primary,
        foregroundColor: Colors.white,
      ),
      onPressed: state.busy || !state.catalogsReady || !_canAct
          ? null
          : () {
              controller.dismissFeedback(UsersSurface.create);
              showDialog<void>(
                context: context,
                builder: (_) => UncontrolledProviderScope(
                  container: ProviderScope.containerOf(context),
                  child: CreateUserDialog(
                    session: widget.session,
                    canAct: () => _canAct,
                  ),
                ),
              );
            },
      icon: const Icon(Icons.person_add_alt_1_outlined),
      label: const Text('Crear usuario'),
    );
    final targetProject = state.statusProject;
    final assign = Tooltip(
      message: targetProject == null
          ? 'Elige un proyecto para agregar personas.'
          : 'Agregar personas al proyecto elegido',
      child: OutlinedButton.icon(
        style: excelStyle,
        onPressed: targetProject == null || state.busy || !_canAct
            ? null
            : () => showDialog<void>(
                context: context,
                builder: (_) => UncontrolledProviderScope(
                  container: ProviderScope.containerOf(context),
                  child: UsersPickerDialog(
                    session: widget.session,
                    targetProjectId: targetProject,
                    canAct: () => _canAct,
                  ),
                ),
              ),
        icon: const Icon(Icons.group_add_outlined),
        label: const Text('Agregar personas'),
      ),
    );
    final upload = Tooltip(
      message: platform == AppPlatform.unsupported
          ? 'No disponible en esta plataforma'
          : 'Importar usuarios desde Excel',
      child: OutlinedButton.icon(
        style: excelStyle,
        onPressed: excelEnabled ? _import : null,
        icon: const Icon(Icons.upload_file_outlined),
        label: Text(
          _excel.pendingImport == null
              ? 'Importar Excel'
              : 'Recuperar importación',
        ),
      ),
    );
    final download = Tooltip(
      message: switch (platform) {
        AppPlatform.unsupported => 'No disponible en esta plataforma',
        AppPlatform.androidMobile =>
          'Guardar Excel no está disponible en Android',
        _ => 'Exportar Excel',
      },
      child: OutlinedButton.icon(
        style: excelStyle,
        onPressed: excelEnabled && platform != AppPlatform.androidMobile
            ? () => _export(state)
            : null,
        icon: const Icon(Icons.file_download_outlined),
        label: const Text('Exportar Excel'),
      ),
    );
    final search = Row(
      spacing: 8,
      children: [
        Expanded(child: _searchField()),
        IconButton(
          tooltip: 'Recargar',
          constraints: const BoxConstraints.tightFor(width: 48, height: 48),
          onPressed: state.busy ? null : controller.reload,
          icon: const Icon(Icons.refresh),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(
          1.0,
          double.infinity,
        );
        final wide = constraints.maxWidth >= 1024 * scale;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: [
            if (wide)
              Row(
                spacing: 16,
                children: [
                  SizedBox(width: constraints.maxWidth * .35, child: selector),
                  Expanded(child: search),
                ],
              )
            else ...[
              selector,
              search,
              create,
              assign,
            ],
            if (constraints.maxWidth >= 520 * scale)
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    if (wide) ...[
                      Expanded(child: create),
                      Expanded(child: assign),
                    ],
                    Expanded(child: upload),
                    Expanded(child: download),
                  ],
                ),
              )
            else ...[
              upload,
              download,
            ],
          ],
        );
      },
    );
  }
}
