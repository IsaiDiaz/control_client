import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pocketbase/pocketbase.dart';

import '../../../shared/widgets/mosaic_mark.dart';
import '../../../shared/widgets/mosaic_loader.dart';
import '../../../core/app_providers.dart';

import '../application/users_controller.dart';
import '../data/user_service.dart';
import '../data/users_excel_exception.dart';
import '../data/users_export_service.dart';
import '../data/users_import_service.dart';
import '../../../core/app_platform.dart';
import '../../auth/application/login_controller.dart';
import '../../auth/presentation/own_password_dialog.dart';
import 'users_directory.dart';
import 'user_memberships_summary.dart';
import 'users_summary.dart';
import 'users_picker_dialog.dart';
import 'create_user_dialog.dart';
import 'import_result_dialog.dart';

const _tagStyle = ButtonStyle(shape: WidgetStatePropertyAll(StadiumBorder()));

class UsersPage extends ConsumerStatefulWidget {
  const UsersPage({super.key, required this.session, this.onLogout});
  final SessionKey session;
  final VoidCallback? onLogout;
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
  String? project;
  final _permissionsScroll = ScrollController();
  bool _accountOpen = false;
  bool _exporting = false;
  bool _importing = false;
  bool _progressOpen = false;
  bool _importUncertain = false;
  ({Uint8List bytes, String filename, String key})? _pendingImport;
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
    _permissionsScroll.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<bool> confirm(String title, String text) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: Theme.of(context).colorScheme.surface,
          elevation: 0,
          shape: Theme.of(context).cardTheme.shape,
          scrollable: true,
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(
                'Cancelar',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: () => Navigator.pop(context, _canAct),
              child: const Text('Confirmar'),
            ),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(usersProvider(widget.session));
    return Material(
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
                      _header(),
                      const SizedBox(height: 16),
                      UsersSummary(state: state),
                      const SizedBox(height: 16),
                      _searchField(),
                      const SizedBox(height: 12),
                      _toolbar(state),
                      const SizedBox(height: 12),
                      if (state.error != null)
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            state.error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      if (state.message != null)
                        Semantics(
                          liveRegion: true,
                          child: Text(state.message!),
                        ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: height,
                        child: UsersDirectory(
                          state: state,
                          onGroup: controller.showGroup,
                          onSelect: _selectUser,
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
  }

  /// Abre el panel de la cuenta seleccionada; no ocupa espacio en pantalla.
  Future<void> _openAccount() async {
    if (_accountOpen || !mounted) return;
    _accountOpen = true;
    try {
      await showDialog<void>(
        context: context,
        builder: (context) => UncontrolledProviderScope(
          container: ProviderScope.containerOf(this.context),
          child: Consumer(
            builder: (context, ref, _) {
              final c = ref.watch(usersProvider(widget.session));
              return AlertDialog(
                key: const Key('user-account-panel'),
                backgroundColor: Theme.of(context).colorScheme.surface,
                elevation: 0,
                shape: Theme.of(context).cardTheme.shape,
                constraints: const BoxConstraints(maxWidth: 900),
                title: const Text('Cuenta y permisos'),
                content: SizedBox(
                  width: 800,
                  child: c.selected == null
                      ? const Center(child: Text('No se pudo leer la cuenta.'))
                      : SingleChildScrollView(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: _account(),
                          ),
                        ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(
                      'Cerrar',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      );
    } finally {
      _accountOpen = false;
    }
  }

  Future<void> _selectUser(RecordModel user) async {
    if (controller.busy) return;
    if (controller.selected?.id == user.id) return;
    if (!_canAct) return;
    project = null;
    await controller.select(user);
  }

  Future<void> _openUser(RecordModel user) async {
    if (_accountOpen || controller.busy) return;
    if (controller.selected?.id != user.id) await _selectUser(user);
    if (mounted && controller.selected?.id == user.id) await _openAccount();
  }

  Widget _section(String title) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Text(title, style: Theme.of(context).textTheme.titleMedium),
  );

  Widget _header() {
    final colors = Theme.of(context).colorScheme;
    return Container(
      key: const Key('users-header'),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: colors.primary,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const MosaicMark(size: 56),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'CONTROL / DIRECTORIO',
                  style: Theme.of(context).textTheme.labelMedium
                      ?.copyWith(color: colors.onPrimary, letterSpacing: 2),
                ),
                Text(
                  'Usuarios',
                  style: Theme.of(context).textTheme.headlineMedium
                      ?.copyWith(color: colors.onPrimary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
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

  String _importErrorMessage(UsersExcelException error) =>
      switch (error.statusCode) {
        0 =>
          error.message == 'Respuesta inválida del servidor.' ? error.message : 'No se pudo conectar con el servidor. Revisa la conexión e inténtalo de nuevo.',
        400 => 'El archivo no es válido o supera 1000 filas.',
        401 => 'La sesión venció. Vuelve a iniciar sesión.',
        403 => 'No tienes permisos de administrador.',
        409 =>
          error.message.contains('another file')
              ? 'La clave de importación ya se usó con otro archivo.'
              : 'La importación puede estar en curso o requerir recuperación manual; su resultado no está confirmado.',
        429 => 'Ya hay una importación en curso. Inténtalo más tarde.',
        >= 500 => 'La importación se interrumpió. Reintenta con la misma clave; si persiste, requiere recuperación manual.',
        _ => 'No se pudo importar el archivo.',
      };

  String _exportErrorMessage(
    UsersExcelException error,
  ) => switch (error.statusCode) {
    0 when error.message == 'Respuesta inválida del servidor.' =>
      'El servidor devolvió una respuesta inválida para la exportación.',
    400 => 'No hay usuarios para exportar o el alcance no es válido.',
    401 => 'La sesión venció. Vuelve a iniciar sesión.',
    403 => 'No tienes permisos de administrador.',
    409 => 'No se pudo exportar en este momento. Reinténtalo.',
    >= 500 => 'El servidor no pudo generar o entregar la exportación.',
    _ =>
      'No se pudo exportar la lista. Revisa la conexión e inténtalo de nuevo.',
  };

  void _openProgress() {
    _progressOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => PopScope(
        canPop: false,
        child: AlertDialog(
          backgroundColor: Theme.of(context).colorScheme.surface,
          elevation: 0,
          shape: Theme.of(context).cardTheme.shape,
          content: const Row(
            children: [
              MosaicLoader(),
              SizedBox(width: 20),
              Expanded(
                child: Text('Importando usuarios… No cierres la aplicación.'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _closeProgress() {
    if (!_progressOpen) return;
    _progressOpen = false;
    Navigator.of(context, rootNavigator: true).pop();
  }

  Future<bool?> _askImportRetry(UsersExcelException error, bool retryable) =>
      showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: Theme.of(context).colorScheme.surface,
          elevation: 0,
          shape: Theme.of(context).cardTheme.shape,
          scrollable: true,
          title: const Text('Importar Excel'),
          content: Text('${_importErrorMessage(error)}\n\n'
              'Puedes recuperar el intento desde Importar Excel mientras esta pantalla siga abierta. '
              'Al cerrar la pantalla se perderán la clave y el archivo en memoria; consulta el resultado antes de iniciar otro intento.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(
                'Cerrar',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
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
    if (_importing ||
        _exporting ||
        !_canAct ||
        platform == AppPlatform.unsupported) {
      return;
    }
    if (_pendingImport != null) {
      await _uploadImport();
      return;
    }
    final XFile? picked;
    try {
      picked = await openFile(
        acceptedTypeGroups: [
          const XTypeGroup(label: 'Excel', extensions: ['xlsx']),
        ],
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No se pudo abrir el selector de archivos.'),
          ),
        );
      }
      return;
    }
    if (picked == null || !mounted) return;
    if (await picked.length() > maxImportBytes) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('El archivo supera el límite de 100 MB.'),
          ),
        );
      }
      return;
    }
    final bytes = await picked.readAsBytes();
    if (!mounted) return;
    if (!await confirm(
      'Importar Excel',
      'Se crearán cuentas reales con contraseña inicial igual al C.I. '
          'Los usuarios son globales y no se asignan a ningún proyecto. '
          '¿Importar?',
    )) {
      return;
    }
    if (!mounted || !_canAct) return;
    _pendingImport = (
      bytes: bytes,
      filename: picked.name,
      key: UsersImportService.newIdempotencyKey(),
    );
    await _uploadImport();
  }

  Future<void> _uploadImport() async {
    if (_importing || _pendingImport == null || !_canAct) return;
    setState(() => _importing = true);
    try {
      while (true) {
        final attempt = _pendingImport;
        if (attempt == null || !mounted) return;
        _openProgress();
        try {
          final result =
              await UsersImportService(
                ref.read(userServiceProvider(widget.session)),
              ).upload(
                bytes: attempt.bytes,
                filename: attempt.filename,
                idempotencyKey: attempt.key,
              );
          if (!mounted) return;
          _closeProgress();
          _pendingImport = null;
          _importUncertain = false;
          await controller.load();
          if (!mounted) return;
          final names = {
            for (final user in controller.census)
              user.id: user.getStringValue('nombre_usuario'),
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
          return;
        } on UsersExcelException catch (error) {
          if (!mounted) return;
          _closeProgress();
          final otherFile =
              error.statusCode == 409 && error.message.contains('another file');
          final retryable =
              (!otherFile && error.statusCode == 409) ||
              error.statusCode == 0 ||
              error.statusCode == 429 ||
              error.statusCode >= 500;
          _importUncertain = _importUncertain || retryable || error.statusCode == 409;
          final retry = await _askImportRetry(error, retryable);
          if (!mounted || retry != true) {
            if (!_importUncertain) _pendingImport = null;
            return;
          }
        } catch (_) {
          if (!mounted) return;
          _closeProgress();
          _importUncertain = true;
          final retry = await _askImportRetry(
            const UsersExcelException(0, ''),
            true,
          );
          if (!mounted || retry != true) {
            return;
          }
        }
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _export(UsersState state) async {
    if (_exporting || _importing || !_canAct) return;
    String? scope;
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
              initialValue: allUsersFilter,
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
                    child: Text(
                      p.getStringValue('nombre_proyecto'),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (value) => setDialogState(() => scope = value),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(
                'Cancelar',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: () => Navigator.pop(context, scope ?? allUsersFilter),
              child: const Text('Exportar'),
            ),
          ],
        ),
      ),
    );
    if (chosen == null || !_canAct) return;
    setState(() => _exporting = true);
    try {
      final saved = await UsersExportService(
        ref.read(userServiceProvider(widget.session)),
      ).export(projectId: chosen == allUsersFilter ? null : chosen);
      if (mounted && saved) {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            backgroundColor: Theme.of(context).colorScheme.surface,
            elevation: 0,
            shape: Theme.of(context).cardTheme.shape,
            scrollable: true,
            title: const Text('Exportar Excel'),
            content: const Text('Lista exportada con éxito.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(
                  'Cerrar',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ],
          ),
        );
      }
    } on UsersExportSaveException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } on UsersExcelException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_exportErrorMessage(error))));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No se pudo exportar la lista. Revisa la conexión e inténtalo de nuevo.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Widget _toolbar(UsersState state) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      SizedBox(
        width: 260,
        child: DropdownButtonFormField<String>(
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
              const DropdownMenuItem(
                value: '',
                child: Text('Elige un proyecto'),
              ),
            for (final p in state.projects)
              DropdownMenuItem(
                value: p.id,
                child: Row(
                  children: [
                    if (p.id == state.currentProject)
                      const Icon(
                        Icons.star,
                        semanticLabel: 'Proyecto actual',
                        size: 18,
                      ),
                    if (p.id == state.currentProject) const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        '${p.getStringValue('nombre_proyecto')}${p.id == state.currentProject ? ' (actual)' : ''}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
          ],
          onChanged: state.busy
              ? null
              : (v) {
                  if (v == null || v.isEmpty) return;
                  controller.filterProject(v);
                },
        ),
      ),
      FilledButton.icon(
        onPressed: state.busy || state.allUsers || !_canAct
            ? null
            : () => showDialog<void>(
                context: context,
                builder: (_) => UncontrolledProviderScope(
                  container: ProviderScope.containerOf(context),
                  child: UsersPickerDialog(
                    session: widget.session,
                    canAct: () => _canAct,
                  ),
                ),
              ).then((_) => controller.clearBulk()),
        icon: const Icon(Icons.group_add_outlined),
        label: const Text('Agregar usuarios'),
      ),
      OutlinedButton.icon(
        style: _tagStyle,
        onPressed: state.busy || !state.catalogsReady || !_canAct
            ? null
            : () => showDialog<void>(
                context: context,
                builder: (_) => UncontrolledProviderScope(
                  container: ProviderScope.containerOf(context),
                  child: CreateUserDialog(
                    session: widget.session,
                    canAct: () => _canAct,
                  ),
                ),
              ),
        icon: const Icon(Icons.person_add_alt_1_outlined),
        label: const Text('Crear usuario'),
      ),
      Tooltip(
        message: ref.watch(platformProvider) == AppPlatform.unsupported
            ? 'No disponible en esta plataforma'
            : 'Importar usuarios desde Excel',
        child: OutlinedButton.icon(
          style: _tagStyle,
          onPressed:
              !_canAct ||
                  state.busy ||
                  _exporting ||
                  _importing ||
                  ref.watch(platformProvider) == AppPlatform.unsupported
              ? null
              : _import,
          icon: const Icon(Icons.upload_file_outlined),
          label: Text(_pendingImport == null ? 'Importar Excel' : 'Recuperar importación'),
        ),
      ),
      Tooltip(
        message: switch (ref.watch(platformProvider)) {
          AppPlatform.unsupported => 'No disponible en esta plataforma',
          AppPlatform.androidMobile =>
            'Guardar Excel no está disponible en Android',
          _ => 'Exportar Excel',
        },
        child: OutlinedButton.icon(
          style: _tagStyle,
          onPressed:
              state.busy ||
                  _exporting ||
                  _importing ||
                  !_canAct ||
                  ref.watch(platformProvider) == AppPlatform.androidMobile ||
                  ref.watch(platformProvider) == AppPlatform.unsupported
              ? null
              : () => _export(state),
          icon: const Icon(Icons.file_download_outlined),
          label: const Text('Exportar Excel'),
        ),
      ),
      OutlinedButton.icon(
        style: _tagStyle,
        onPressed: state.busy ? null : controller.initialize,
        icon: const Icon(Icons.refresh),
        label: const Text('Recargar'),
      ),
    ],
  );

  /// Estados de la membresía: texto además del interruptor; nulo es «no recibido».
  List<Widget> _membershipStates(UsersController c) {
    Widget state(
      String label,
      bool? value,
      Object? saved,
      String yes,
      String no,
      void Function(bool) set,
    ) {
      final colors = Theme.of(context).colorScheme;
      return SwitchListTile(
        key: ValueKey('membership-$label-${c.revision}'),
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        subtitle: Text(
          value == null
              ? 'No disponible'
              : '${value ? yes : no}${value != saved ? ' · Sin guardar' : ''}',
          style: TextStyle(
            color: value == false
                ? colors.error
                : value == true
                ? const Color(0xFF16522F)
                : colors.onSurface,
            fontWeight: FontWeight.bold,
          ),
        ),
        value: value ?? false,
        // Solo un administrador cambia estados, nunca sobre su propia cuenta.
        onChanged: c.busy || c.own || !_canAct || !c.catalogsReady ||
                !c.roleValid || value == null
            ? null
            : set,
      );
    }

    return [
      const SizedBox(height: 20),
      state(
        'Habilitado en este proyecto',
        c.included,
        c.membership?.data['incluido'],
        'HABILITADO',
        'INHABILITADO',
        (v) => c.setMembershipState(included: v),
      ),
      if (c.fieldErrors['incluido'] != null)
        Text(
          c.fieldErrors['incluido']!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      state(
        'Disponible',
        c.disponible,
        c.membership?.data['disponible'],
        'LIBRE',
        'OCUPADO',
        (v) => c.setMembershipState(disponible: v),
      ),
      if (c.fieldErrors['disponible'] != null)
        Text(
          c.fieldErrors['disponible']!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
    ];
  }

  /// Panel separado: identidad, asignación a proyectos y permisos.
  Widget _account() {
    final c = controller;
    final user = c.selected!;
    final permissionsKnown = c.catalogsReady && c.roleValid;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (c.error != null)
          Semantics(
            liveRegion: true,
            child: Text(
              c.error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (c.message != null)
          Semantics(liveRegion: true, child: Text(c.message!)),
        _section('Datos personales'),
        if (!c.editable || c.own)
          Text(
            'Rol principal: ${c.roles.where((r) => r.id == user.getStringValue('rol')).map((r) => r.getStringValue('nombre_rol')).where((name) => name.isNotEmpty).firstOrNull ?? 'No disponible'}',
          ),
        if (c.editable && !c.own)
          DropdownButtonFormField<String>(
            key: ValueKey('principal-${c.revision}'),
            initialValue: c.draft['rol_principal'],
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Rol principal'),
            items: [
              for (final r in c.roles.where(
                (r) => r.getStringValue('nombre_rol') != 'ADMINISTRADOR',
              ))
                DropdownMenuItem(
                  value: r.id,
                  child: Text(
                    r.getStringValue('nombre_rol'),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: c.busy
                ? null
                : (v) {
                    if (v != null) c.editIdentity('rol_principal', v);
                  },
          ),
        if (!c.editable)
          const Text('Solo lectura: cuenta administradora protegida.'),
        const SizedBox(height: 20),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: c.editable && !c.busy && _canAct
                  ? () => showDialog<void>(
                      context: context,
                      builder: (_) => UncontrolledProviderScope(
                        container: ProviderScope.containerOf(context),
                        child: c.own
                            ? OwnPasswordDialog(
                                service: ref.read(
                                  userServiceProvider(widget.session),
                                ),
                                onChanged: () => widget.onLogout?.call(),
                              )
                            : _PasswordDialog(
                                session: widget.session,
                                user: user,
                                canAct: () => _canAct,
                              ),
                      ),
                    )
                  : null,
              icon: const Icon(Icons.key_outlined),
              label: const Text('Credenciales'),
            ),
          ],
        ),
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, constraints) => Wrap(
            spacing: 20,
            runSpacing: 20,
            children: [
              for (final f in [
                ...identityFields,
                if (c.editable || c.own) 'carnet_identidad',
                'nombre_usuario',
              ])
                SizedBox(
                  width: constraints.maxWidth >= 620
                      ? (constraints.maxWidth - 20) / 2
                      : constraints.maxWidth,
                  child: TextFormField(
                    key: ValueKey('${c.revision}-$f'),
                    initialValue: c.draft[f],
                    enabled: c.editable && !c.busy,
                    decoration: InputDecoration(
                      labelText: const {
                        'primer_nombre': 'Primer nombre',
                        'segundo_nombre': 'Segundo nombre',
                        'primer_apellido': 'Primer apellido',
                        'segundo_apellido': 'Segundo apellido',
                        'carnet_identidad': 'CI',
                        'nombre_usuario': 'Nombre de usuario',
                      }[f],
                      errorText: c.fieldErrors[f],
                    ),
                    onChanged: (v) => c.editIdentity(f, v),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: !c.editable || c.busy
              ? null
              : () async {
                  if (await confirm(
                        'Cambio global',
                        'La identidad y, si corresponde, el rol principal cambiarán en todos los proyectos. Cambiar el CI no cambia la contraseña. ¿Guardar?',
                      ) &&
                      _canAct) {
                    final previous = user.getStringValue('nombre_usuario');
                    await c.saveIdentity();
                    if (mounted &&
                        c.error == null &&
                        c.own &&
                        c.selected?.getStringValue('nombre_usuario') !=
                            previous) {
                      await LoginController.rememberUsername(
                        c.selected!.getStringValue('nombre_usuario'),
                      );
                      widget.onLogout?.call();
                    }
                  }
                },
          child: const Text('Guardar identidad'),
        ),
        const Divider(height: 48),
        _section('Membresías'),
        UserMembershipsSummary(state: ref.read(usersProvider(widget.session))),
        const SizedBox(height: 24),
        DropdownButtonFormField<String>(
          key: ValueKey('project-${user.id}-${c.revision}'),
          initialValue: project,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Proyecto para membresía y permisos',
          ),
          items: [
            for (final p in c.projects)
              DropdownMenuItem(
                value: p.id,
                child: Text(
                  p.getStringValue('nombre_proyecto'),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: c.busy
              ? null
              : (v) async {
                  if (project != null &&
                      !await confirm(
                        'Cambiar proyecto',
                        'Se descartará el borrador de permisos y estados de este proyecto.',
                      )) {
                    if (mounted) setState(() => c.revision++);
                    return;
                  }
                  if (!_canAct || v == null) return;
                  project = v;
                  c.selectMembership(v);
                },
        ),
        if (project != null && c.membership == null)
          const Text('Sin membresía en este proyecto.'),
        if (project != null) ...[
          const SizedBox(height: 24),
          if (c.membership != null)
            Text(
              'Rol en este proyecto: ${ref.read(usersProvider(widget.session)).membershipRoleLabel(c.membership!)}',
            ),
          const SizedBox(height: 12),
          if (!c.catalogsReady || !c.roleValid)
            const Text('Catálogo o rol no disponible: guardado bloqueado.'),
          DropdownButtonFormField<String>(
            key: ValueKey('role-${c.revision}'),
            initialValue: c.role,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'Rol alternativo del proyecto',
              errorText: c.fieldErrors['rol'],
            ),
            items: [
              const DropdownMenuItem(
                value: '',
                child: Text('Heredar rol principal'),
              ),
              if (c.role.isNotEmpty &&
                  !c.roles.any(
                    (r) =>
                        r.id == c.role &&
                        r.getStringValue('nombre_rol') != 'ADMINISTRADOR',
                  ))
                DropdownMenuItem(
                  value: c.role,
                  enabled: false,
                  child: const Text(
                    'Rol actual no asignable; elige herencia u otro rol',
                  ),
                ),
              for (final r in c.roles.where(
                (r) => r.getStringValue('nombre_rol') != 'ADMINISTRADOR',
              ))
                DropdownMenuItem(
                  value: r.id,
                  child: Text(
                    r.getStringValue('nombre_rol'),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: c.busy || c.own || !c.catalogsReady
                ? null
                : (v) => c.changeRole(v!),
          ),
          if (c.membership != null) ..._membershipStates(c),
          if (c.membership == null)
            FilledButton(
              onPressed: c.busy || c.own || !c.catalogsReady || !c.roleValid
                  ? null
                  : () async {
                      final projectId = project!;
                      final projectName = c.projects
                          .firstWhere((p) => p.id == projectId)
                          .getStringValue('nombre_proyecto');
                      final name = fullName(user);
                      if (await confirm(
                            'Asignar usuario al proyecto',
                            '¿Asignar $name (${user.getStringValue('nombre_usuario')}) a $projectName? La cuenta global no cambia.',
                          ) &&
                          _canAct) {
                        await c.assignMembership(projectId);
                      }
                    },
              child: const Text('Asignar a este proyecto'),
            ),
        ],
        if (c.membership != null) ...[
          const SizedBox(height: 24),
          OutlinedButton.icon(
            style:
                OutlinedButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ).copyWith(
                  side: WidgetStateProperty.resolveWith(
                    (states) => BorderSide(
                      color: states.contains(WidgetState.disabled)
                          ? Theme.of(context).colorScheme.onSurface
                                .withValues(alpha: 0.12)
                          : Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            onPressed: c.busy || c.own || !_canAct
                ? null
                : () async {
                    if (!await confirm(
                          'Desasignar de este proyecto',
                          'Se elimina SOLO esta membresía y su rol alternativo, permisos adicionales/revocados y estados de este proyecto. La cuenta global y otros proyectos permanecen. ¿Desasignar?',
                        ) ||
                        !_canAct) {
                      return;
                    }
                    if (await c.unassignMembership() && mounted) {
                      Navigator.of(context).pop();
                      await c.load();
                    }
                  },
            icon: const Icon(Icons.person_remove_outlined),
            label: const Text('Desasignar de este proyecto'),
          ),
          const SizedBox(height: 24),
          _section('Permisos'),
          for (final f in ['permisos_adicionales', 'permisos_revocados'])
            if (c.fieldErrors[f] != null)
              Text(
                '$f: ${c.fieldErrors[f]}',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          Scrollbar(
            controller: _permissionsScroll,
            thumbVisibility: true,
            child: SingleChildScrollView(
              controller: _permissionsScroll,
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowColor: WidgetStatePropertyAll(
                  Theme.of(context).colorScheme.primaryContainer,
                ),
                horizontalMargin: 12,
                columnSpacing: 16,
                dataRowMinHeight: 56,
                dataRowMaxHeight: 72,
                columns: const [
                  DataColumn(
                    label: SizedBox(width: 190, child: Text('Permiso')),
                  ),
                  DataColumn(label: Text('Origen')),
                  DataColumn(label: Text('Excepción')),
                  DataColumn(label: Text('Resultado')),
                ],
                rows: [
                  for (final permission in c.permissions)
                    DataRow(
                      cells: [
                        DataCell(
                          SizedBox(
                            width: 190,
                            child: Tooltip(
                              message: 'ID: ${permission.id}',
                              child: Text(
                                permission.getStringValue('nombre_permiso'),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ),
                        DataCell(
                          Text(
                            !permissionsKnown
                                ? 'No disponible'
                                : c.inherited.contains(permission.id)
                                ? 'Heredado del rol'
                                : 'No heredado',
                          ),
                        ),
                        DataCell(
                          DropdownButton<PermissionOverride>(
                            key: ValueKey(
                              'permission-override-${permission.id}',
                            ),
                            value: c.denials.contains(permission.id)
                                ? PermissionOverride.deny
                                : c.grants.contains(permission.id)
                                ? PermissionOverride.allow
                                : PermissionOverride.inherit,
                            items: const [
                              DropdownMenuItem(
                                value: PermissionOverride.inherit,
                                child: Text('Heredar'),
                              ),
                              DropdownMenuItem(
                                value: PermissionOverride.allow,
                                child: Text('Permitir'),
                              ),
                              DropdownMenuItem(
                                value: PermissionOverride.deny,
                                child: Text('Denegar'),
                              ),
                            ],
                            onChanged: c.busy || c.own || !c.catalogsReady
                                ? null
                                : (v) => c.setOverride(permission.id, v!),
                          ),
                        ),
                        DataCell(
                          Text(
                            !permissionsKnown
                                ? 'No disponible'
                                : c.effective.contains(permission.id)
                                ? 'Permitido'
                                : 'Denegado',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: !permissionsKnown
                                  ? Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant
                                  : c.effective.contains(permission.id)
                                  ? Theme.of(context).colorScheme.primary
                                  : Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          TextButton(
            onPressed: c.busy || c.own
                ? null
                : () async {
                    if (await confirm(
                          'Restaurar herencia',
                          'Se limpiarán permisos adicionales y revocados. Se aplica al guardar.',
                        ) &&
                        _canAct) {
                      c.restore();
                    }
                  },
            child: const Text('Restaurar herencia'),
          ),
          FilledButton(
            onPressed: c.busy || c.own || !_canAct || !c.catalogsReady || !c.roleValid
                ? null
                : c.saveMembership,
            child: const Text('Guardar permisos y estados de esta membresía'),
          ),
        ],
      ],
    );
  }
}

class _PasswordDialog extends ConsumerStatefulWidget {
  const _PasswordDialog({
    required this.session,
    required this.user,
    required this.canAct,
  });
  final SessionKey session;
  final RecordModel user;
  final bool Function() canAct;

  @override
  ConsumerState<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends ConsumerState<_PasswordDialog> {
  final password = TextEditingController();
  final confirm = TextEditingController();
  bool saving = false;
  String? error;

  @override
  void dispose() {
    for (final field in [password, confirm]) {
      field.clear();
      field.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget input(String label, TextEditingController field) => TextField(
      controller: field,
      obscureText: true,
      enableSuggestions: false,
      autocorrect: false,
      maxLength: maxPasswordLength,
      enabled: !saving,
      decoration: InputDecoration(labelText: label),
    );
    return AlertDialog(
      backgroundColor: Theme.of(context).colorScheme.surface,
      elevation: 0,
      shape: Theme.of(context).cardTheme.shape,
      title: const Text('Credenciales'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              input('Nueva contraseña', password),
              const SizedBox(height: 16),
              input('Confirmar contraseña', confirm),
              TextButton(
                onPressed: saving ? null : () => _submit(reset: true),
                child: const Text('Restablecer al CI'),
              ),
              if (error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: Text(
            'Cancelar',
            style: TextStyle(
              color: saving
                  ? Theme.of(context).colorScheme.onSurface.withValues(alpha: .38)
                  : Theme.of(context).colorScheme.error,
            ),
          ),
        ),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
          onPressed: saving ? null : () => _submit(reset: false),
          child: const Text('Guardar'),
        ),
      ],
    );
  }

  Future<void> _submit({required bool reset}) async {
    if (!widget.canAct()) return;
    setState(() {
      saving = true;
      error = null;
    });
    final controller = ref.read(usersProvider(widget.session).notifier);
    if (reset) {
      await controller.resetPassword(widget.user);
    } else {
      await controller.changePassword(widget.user, password.text, confirm.text);
    }
    if (!mounted) return;
    final state = ref.read(usersProvider(widget.session));
    if (state.error != null || state.message == null) {
      setState(() {
        saving = false;
        error = state.error ?? 'No se pudo confirmar el cambio.';
      });
      return;
    }
    Navigator.pop(context);
  }
}
