import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../auth/application/access_controller.dart';
import '../../auth/presentation/identity_dialog.dart';
import '../../../shared/widgets/mosaic_loader.dart';
import '../../../shared/widgets/mosaic_mark.dart';

import '../application/admin_controller.dart';
import '../data/project_service.dart';
import 'users_page.dart';

class AdminPage extends ConsumerStatefulWidget {
  const AdminPage({super.key, required this.session, required this.onLogout});

  final SessionKey session;
  final VoidCallback onLogout;

  @override
  ConsumerState<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends ConsumerState<AdminPage> {
  AdminController get _controller =>
      ref.read(adminProvider(widget.session).notifier);
  final _form = GlobalKey<FormState>();
  bool _users = false;
  bool _visitedUsers = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) _controller.reload();
    });
  }

  Future<bool> _confirmChange(String previousName) async {
    if (!mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Cambiar proyecto actual'),
            content: Text(
              'Ya existe un proyecto actual. ¿Deseas cambiarlo por este?'
              '\n\nProyecto actual: $previousName',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(
                  'Cancelar',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(
                  context,
                  ref
                          .read(projectServiceProvider(widget.session))
                          .canWrite
                          ?.call() ??
                      true,
                ),
                child: const Text('Cambiar'),
              ),
            ],
          ),
        ) ??
        false;
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(adminProvider(widget.session));
    final controller = _controller;
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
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
                  service: ref.read(userServiceProvider(widget.session)),
                  user: user,
                  onLogout: widget.onLogout,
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
          IconButton(
            tooltip: 'Cerrar sesión',
            onPressed: widget.onLogout,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      drawer: Drawer(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: Theme.of(context).colorScheme.primary,
                padding: const EdgeInsets.all(24),
                child: Text(
                  'CONTROL / ADMINISTRADOR',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onPrimary,
                  ),
                ),
              ),
              ListTile(
                selected: !_users,
                leading: const Icon(Icons.folder_outlined),
                title: const Text('Proyectos'),
                onTap: () {
                  Navigator.pop(context);
                  setState(() => _users = false);
                },
              ),
              ListTile(
                leading: const Icon(Icons.people_outline),
                title: const Text('Usuarios'),
                selected: _users,
                onTap: () {
                  Navigator.pop(context);
                  setState(() {
                    _users = true;
                    _visitedUsers = true;
                  });
                },
              ),
            ],
          ),
        ),
      ),
      body: IndexedStack(
        index: _users ? 1 : 0,
        children: [
          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        key: const Key('projects-header'),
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
                                    'CONTROL / PROYECTOS',
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelMedium
                                        ?.copyWith(
                                          color: colors.onPrimary,
                                          letterSpacing: 2,
                                        ),
                                  ),
                                  Text(
                                    'Proyectos',
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineMedium
                                        ?.copyWith(color: colors.onPrimary),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (controller.busy) const Center(child: MosaicLoader()),
                      if (controller.error != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Semantics(
                            liveRegion: true,
                            child: Text(
                              controller.error!,
                              style: TextStyle(color: colors.error),
                            ),
                          ),
                        ),
                      if (controller.message != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Semantics(
                            liveRegion: true,
                            child: Text(controller.message!),
                          ),
                        ),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final list = _projectList();
                          final editor = _editor();
                          return constraints.maxWidth >= 800
                              ? Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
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
          if (_visitedUsers)
            UsersPage(session: widget.session, onLogout: widget.onLogout)
          else
            const SizedBox.shrink(),
        ],
      ),
    );
  }

  Widget _projectList() => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton.icon(
                onPressed: _controller.busy ? null : _controller.reload,
                icon: const Icon(Icons.refresh),
                label: const Text('Recargar'),
              ),
              TextButton.icon(
                onPressed: _controller.busy
                    ? null
                    : () => _controller.select(null),
                icon: const Icon(Icons.add),
                label: const Text('Nuevo proyecto'),
              ),
            ],
          ),
          const Divider(),
          if (_controller.projects.isEmpty && !_controller.loading)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('No hay proyectos disponibles. Crea el primero.'),
            ),
          for (final project in _controller.projects)
            ListTile(
              key: ValueKey(project.id),
              enabled: !_controller.busy,
              selected: project.id == _controller.selectedId,
              selectedTileColor: Theme.of(context).colorScheme.primaryContainer,
              leading: Icon(
                project.id == _controller.selectedId
                    ? Icons.radio_button_checked
                    : Icons.radio_button_off,
              ),
              title: Text(project.getStringValue('nombre_proyecto')),
              subtitle: Text(
                '${project.getIntValue('cantidad_impresora')} impresoras · '
                '${project.getIntValue('cantidad_laptops')} laptops'
                '${project.getBoolValue('proyecto_actual') ? ' · Proyecto actual' : ''}',
              ),
              onTap: () => _controller.select(project),
            ),
        ],
      ),
    ),
  );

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
                labelText: 'Color de página de preguntas',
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
            SwitchListTile(
              title: const Text('Proyecto actual'),
              subtitle: const Text('Se aplica al guardar el proyecto.'),
              value: _controller.current,
              onChanged: _controller.busy ? null : _controller.setCurrent,
              contentPadding: EdgeInsets.zero,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _controller.busy
                  ? null
                  : () {
                      if (_form.currentState!.validate()) {
                        _controller.save(
                          confirmChange: (previous) => _confirmChange(
                            previous.getStringValue('nombre_proyecto'),
                          ),
                        );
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
}
